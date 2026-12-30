import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/utils/qris_engine.dart';
import '../../../../core/widgets/nf_animations.dart';
import '../../../../core/widgets/nf_glass.dart';
import '../../../../core/widgets/nf_pull_refresh.dart';
import '../../../../core/widgets/nf_underline_field.dart';
import '../../../../data/services/supabase_auth_service.dart';
import '../../../../domain/models/member_account.dart';
import '../../../../domain/models/store_models.dart';
import '../../auth/view_models/auth_view_model.dart';
import '../../auth/views/forgot_pin_sheet.dart';
import '../../auth/views/wa_verify_sheet.dart';
import '../view_models/shop_view_model.dart';
import 'address_book_sheet.dart';
import 'settings_sheet.dart';
import 'store_info_card.dart';

/// Portal Member lengkap v2.0 (selaras `web/index.html`):
/// - `NfFruitPullRefresh` (tanpa spinner lingkaran biasa).
/// - **Kartu Member Hero + QR Code `MEM-...`** untuk scan cepat di kasir!
/// - Tier dinamis, **Total Kunjungan**, **Total Belanja**, **nilai Rp poin**, & riwayat mutasi lengkap ber-tanggal.
/// - **Tukar Poin**, **Voucher Saya** (ber-tanggal kedaluwarsa + salin + pakai), **Profil & Ganti PIN 6 Digit**
///   (toggle lihat PIN + konfirmasi PIN baru + `NfUnderlineField`), serta **Pengaturan & Perizinan**.
class MemberPortalView extends StatefulWidget {
  const MemberPortalView({
    super.key,
    required this.shopVm,
    this.authVm,
    required this.mood,
    required this.topPad,
    this.member,
    this.initialSubTab,
    required this.onToggleTheme,
    required this.onLogoutToAuth,
    this.onOpenGuestAuth,
    required this.onRequestRelogin,
    required this.onUseVoucherInCart,
    required this.onMemberUpdated,
    this.onOpenOrderCode,
    this.onRefreshSessionAfterPinChange,
  });

  final ShopViewModel shopVm;
  final AuthViewModel? authVm;
  final NfCategoryMood mood;
  final double topPad;
  final MemberAccount? member;
  final String? initialSubTab;
  final VoidCallback onToggleTheme;
  final VoidCallback onLogoutToAuth;
  final Future<void> Function(AuthMode initialMode)? onOpenGuestAuth;
  final VoidCallback onRequestRelogin;
  final ValueChanged<MemberVoucher> onUseVoucherInCart;
  final ValueChanged<MemberAccount> onMemberUpdated;
  final ValueChanged<String>? onOpenOrderCode;
  final Future<String> Function(String phone, String newPin)?
      onRefreshSessionAfterPinChange;

  @override
  State<MemberPortalView> createState() => _MemberPortalViewState();
}

class _MemberPortalViewState extends State<MemberPortalView> {
  String _subTab = 'card'; // 'card' | 'rewards' | 'vouchers' | 'profile'
  String? _redeemingId;
  bool _savingProfile = false;
  bool _syncingHero = false;
  bool _showAllLedger = false;
  bool _ledgerOpen = false;

  final _nameCtrl = TextEditingController();
  final _addrCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();
  final _curPinCtrl = TextEditingController();
  final _newPinCtrl = TextEditingController();
  final _confirmPinCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    if (widget.initialSubTab != null && widget.initialSubTab!.isNotEmpty) {
      _subTab = widget.initialSubTab!;
    }
    _syncProfileControllers();
  }

  @override
  void didUpdateWidget(covariant MemberPortalView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialSubTab != null &&
        widget.initialSubTab!.isNotEmpty &&
        widget.initialSubTab != oldWidget.initialSubTab) {
      _subTab = widget.initialSubTab!;
    }
    if (oldWidget.member?.name != widget.member?.name ||
        oldWidget.member?.phone != widget.member?.phone ||
        oldWidget.member?.email != widget.member?.email ||
        oldWidget.shopVm.selectedAddress?.id !=
            widget.shopVm.selectedAddress?.id) {
      _syncProfileControllers();
    }
  }

  void _syncProfileControllers() {
    final m = widget.member;
    if (m == null) return;
    _nameCtrl.text = m.name;
    final defAddr = widget.shopVm.selectedAddress;
    _addrCtrl.text = defAddr?.address ?? m.address;
    _noteCtrl.text = defAddr?.note ?? m.addressNote;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _addrCtrl.dispose();
    _noteCtrl.dispose();
    _curPinCtrl.dispose();
    _newPinCtrl.dispose();
    _confirmPinCtrl.dispose();
    super.dispose();
  }

  Future<void> _confirmLogout() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Keluar Akun?'),
        content: const Text('Anda bisa masuk kembali kapan saja dengan WA & PIN.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Batal'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: NfColors.danger,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Keluar'),
          ),
        ],
      ),
    );
    if (ok == true) widget.onLogoutToAuth();
  }

  Future<void> _redeem(PointReward reward) async {
    final mem = widget.member;
    if (mem == null || _redeemingId != null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Tukar Poin?'),
        content: Text(
          'Tukar ${reward.pointsCost} poin untuk "${reward.title}"?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Batal'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: widget.mood.accent,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Tukar Sekarang'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;

    setState(() => _redeemingId = reward.id);
    try {
      final synced = await widget.shopVm.redeemReward(
        phone: mem.phone,
        rewardId: reward.id,
      );
      if (!mounted) return;
      if (synced != null) widget.onMemberUpdated(synced);
      NfMotion.success();
      NfToast.show(
        context,
        'Berhasil menukar "${reward.title}"! Cek tab Voucher.',
        isSuccess: true,
      );
      setState(() => _subTab = 'vouchers');
    } catch (e) {
      if (!mounted) return;
      NfToast.show(
        context,
        e.toString().replaceFirst(RegExp(r'^Exception:\s*'), ''),
        isError: true,
      );
    } finally {
      if (mounted) setState(() => _redeemingId = null);
    }
  }

  Future<bool> _saveProfile({required bool isPinUpdate}) async {
    final mem = widget.member;
    if (mem == null || _savingProfile) return false;
    final name = _nameCtrl.text.trim().isNotEmpty ? _nameCtrl.text.trim() : mem.name;
    if (!isPinUpdate && name.length < 2) {
      NfToast.show(context, 'Nama minimal 2 karakter.', isError: true);
      return false;
    }
    var curPin = '';
    var newPin = '';
    if (isPinUpdate) {
      curPin = _curPinCtrl.text.trim();
      newPin = _newPinCtrl.text.trim();
      final confirmPin = _confirmPinCtrl.text.trim();
      if (!RegExp(r'^[0-9]{6}$').hasMatch(newPin)) {
        NfToast.show(context, 'PIN baru harus tepat 6 digit angka.', isError: true);
        return false;
      }
      if (newPin != confirmPin) {
        NfToast.show(context, 'Konfirmasi PIN baru tidak cocok.', isError: true);
        return false;
      }
      if (mem.hasPin && !RegExp(r'^[0-9]{6}$').hasMatch(curPin)) {
        NfToast.show(
          context,
          'Masukkan PIN saat ini (6 digit) untuk mengganti PIN.',
          isError: true,
        );
        return false;
      }
    }

    setState(() => _savingProfile = true);
    try {
      final synced = await widget.shopVm.updateMemberProfile(
        phone: mem.phone,
        name: name,
        address: isPinUpdate ? mem.address : _addrCtrl.text.trim(),
        addressNote: isPinUpdate ? mem.addressNote : _noteCtrl.text.trim(),
        currentPin: curPin,
        newPin: newPin,
        onRefreshSession: widget.onRefreshSessionAfterPinChange,
      );
      if (!mounted) return false;
      if (synced != null) widget.onMemberUpdated(synced);
      _curPinCtrl.clear();
      _newPinCtrl.clear();
      _confirmPinCtrl.clear();
      NfMotion.success();
      NfToast.show(
        context,
        isPinUpdate
            ? 'PIN 6 digit berhasil diperbarui.'
            : 'Data member berhasil diperbarui.',
        isSuccess: true,
      );
      return true;
    } catch (e) {
      if (!mounted) return false;
      NfToast.show(
        context,
        e.toString().replaceFirst(RegExp(r'^Exception:\s*'), ''),
        isError: true,
      );
    } finally {
      if (mounted) setState(() => _savingProfile = false);
    }
    return false;
  }

  String _fmtDateShort(String raw) => NfTime.formatDate(raw);

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? NfColors.surfaceDark : Colors.white;
    final solidAccent = widget.mood.accent;
    final accent = isDark ? NfColors.mint : solidAccent;
    final amberFg = isDark ? const Color(0xFFFDE68A) : const Color(0xFFB45309);
    final vm = widget.shopVm;
    final member = widget.member;
    final bodyBottom = MediaQuery.paddingOf(context).bottom;

    if (member == null) {
      return ListView(
        physics: const BouncingScrollPhysics(
          parent: AlwaysScrollableScrollPhysics(),
        ),
        padding: EdgeInsets.fromLTRB(16, widget.topPad + 14, 16, bodyBottom + 116),
        children: [
          Container(
            padding: const EdgeInsets.all(22),
            decoration: BoxDecoration(
              color: cardBg,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(
                color: isDark ? NfColors.hairlineDark : NfColors.hairlineLight,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Gabung Member NutriFresh',
                            style: Theme.of(context).textTheme.headlineMedium,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Daftar gratis 10 detik — langsung nikmati semua keuntungan member:',
                            style: TextStyle(
                              fontSize: 12.5,
                              color: isDark
                                  ? NfColors.mutedDark
                                  : NfColors.mutedLight,
                            ),
                          ),
                        ],
                      ),
                    ),
                    NfGlassIconButton(
                      size: 42,
                      onTap: () => CatalogSettingsSheet.show(
                        context,
                        shopVm: vm,
                        onToggleTheme: widget.onToggleTheme,
                        onOpenOrderCode: widget.onOpenOrderCode,
                      ),
                      child: const Icon(Icons.tune_rounded, size: 19),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(13),
                  decoration: BoxDecoration(
                    color: isDark
                        ? NfColors.elevatedDark
                        : const Color(0xFFF6F8F5),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: isDark
                          ? NfColors.hairlineDark
                          : NfColors.hairlineLight,
                    ),
                  ),
                  child: const Column(
                    children: [
                      _MemberPerkRow(
                        icon: Icons.stars_rounded,
                        text: 'Kumpulkan Poin otomatis setiap belanja & tukar jadi diskon',
                      ),
                      SizedBox(height: 8),
                      _MemberPerkRow(
                        icon: Icons.local_shipping_rounded,
                        text: 'Lacak proses timbang, QRIS & posisi kurir secara real-time',
                      ),
                      SizedBox(height: 8),
                      _MemberPerkRow(
                        icon: Icons.bookmark_added_rounded,
                        text: 'Simpan alamat peta & riwayat pesanan tanpa ketik ulang',
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                NfPrimaryButton(
                  label: 'Daftar Member Gratis',
                  accentColor: solidAccent,
                  onPressed: () {
                    if (widget.onOpenGuestAuth != null) {
                      widget.onOpenGuestAuth!(AuthMode.register);
                    } else {
                      widget.onLogoutToAuth();
                    }
                  },
                ),
                const SizedBox(height: 10),
                SizedBox(
                  height: 46,
                  width: double.infinity,
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      foregroundColor:
                          isDark ? NfColors.mint : NfColors.forest,
                      side: BorderSide(
                        color: isDark
                            ? NfColors.hairlineDark
                            : NfColors.forest.withValues(alpha: 0.35),
                        width: 1.2,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                    onPressed: () {
                      if (widget.onOpenGuestAuth != null) {
                        widget.onOpenGuestAuth!(AuthMode.login);
                      } else {
                        widget.onLogoutToAuth();
                      }
                    },
                    child: const Text(
                      'Sudah Punya Akun? Masuk',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          NfStoreInfoCard(shopVm: vm, accentColor: solidAccent),
        ],
      );
    }

    return NfFruitPullRefresh(
      color: solidAccent,
      edgeOffset: widget.topPad,
      onRefresh: () async {
        final synced = await vm.syncMemberPortal(phone: member.phone);
        if (synced != null) widget.onMemberUpdated(synced);
      },
      child: ListView(
        physics: const BouncingScrollPhysics(
          parent: AlwaysScrollableScrollPhysics(),
        ),
        padding: EdgeInsets.fromLTRB(16, widget.topPad + 12, 16, bodyBottom + 116),
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Akun & Member',
                      style: Theme.of(context).textTheme.headlineMedium,
                    ),
                    Text(
                      '${member.name} • ${member.points} Poin',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: accent,
                      ),
                    ),
                  ],
                ),
              ),
              NfGlassIconButton(
                size: 40,
                onTap: () => CatalogSettingsSheet.show(
                  context,
                  shopVm: vm,
                  onToggleTheme: widget.onToggleTheme,
                  memberPhone: member.phone,
                  onRequestRelogin: widget.onRequestRelogin,
                  onOpenOrderCode: widget.onOpenOrderCode,
                ),
                child: const Icon(Icons.tune_rounded, size: 18),
              ),
              const SizedBox(width: 8),
              NfGlassIconButton(
                size: 40,
                onTap: widget.onToggleTheme,
                child: Icon(
                  isDark ? Icons.light_mode_rounded : Icons.dark_mode_rounded,
                  size: 18,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          _buildHeroCard(vm, member, solidAccent),
          if (vm.needsMemberRelogin) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
              decoration: BoxDecoration(
                color: isDark
                    ? const Color(0xFF3B2808)
                    : const Color(0xFFFFFBEB),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: isDark
                      ? const Color(0xFF854D0E)
                      : const Color(0xFFFCD34D),
                ),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.lock_clock_rounded,
                    size: 18,
                    color: Color(0xFFD97706),
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      'Sesi member habis. Masuk ulang 1× untuk melihat riwayat belanja, voucher & mutasi poin terbaru.',
                      style: TextStyle(
                        fontSize: 11.2,
                        fontWeight: FontWeight.w700,
                        height: 1.3,
                        color: isDark
                            ? const Color(0xFFFDE68A)
                            : const Color(0xFF92400E),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFFD97706),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      minimumSize: Size.zero,
                    ),
                    onPressed: widget.onRequestRelogin,
                    child: const Text(
                      'Masuk',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 12),
          NfSlidingSegment(
            options: const ['card', 'rewards', 'vouchers', 'profile'],
            labels: const ['Kartu QR', 'Tukar Poin', 'Voucher', 'Pengaturan'],
            selected: _subTab,
            accentColor: solidAccent,
            fontSize: 11.2,
            onSelect: (v) => setState(() => _subTab = v),
          ),
          const SizedBox(height: 14),

          AnimatedSwitcher(
            duration: NfMotion.d(const Duration(milliseconds: 300)),
            switchInCurve: NfMotion.glide,
            switchOutCurve: NfMotion.exit,
            transitionBuilder: (child, anim) => FadeTransition(
              opacity: anim,
              child: SlideTransition(
                position: Tween<Offset>(
                  begin: const Offset(0, 0.04),
                  end: Offset.zero,
                ).animate(anim),
                child: child,
              ),
            ),
            child: switch (_subTab) {
              'rewards' => KeyedSubtree(
                  key: const ValueKey('mem_rewards'),
                  child: _buildRewardsPane(vm, member, isDark, cardBg, solidAccent, accent, amberFg),
                ),
              'vouchers' => KeyedSubtree(
                  key: const ValueKey('mem_vouchers'),
                  child: _buildVouchersPane(vm, isDark, cardBg, solidAccent, accent),
                ),
              'profile' => KeyedSubtree(
                  key: const ValueKey('mem_profile'),
                  child: _buildProfilePane(member, isDark, cardBg, solidAccent),
                ),
              _ => KeyedSubtree(
                  key: const ValueKey('mem_card'),
                  child: _buildCardPane(vm, member, isDark, cardBg, solidAccent, accent),
                ),
            },
          ),
        ],
      ),
    );
  }

  Widget _buildCardPane(
    ShopViewModel vm,
    MemberAccount member,
    bool isDark,
    Color cardBg,
    Color solidAccent,
    Color accent,
  ) {
    final selAddr = vm.selectedAddress;
    final memberQr = member.qrCodeData;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // QR Code Kartu Member + Statistik Kunjungan & Total Belanja
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(
              color: solidAccent.withValues(alpha: isDark ? 0.35 : 0.22),
              width: 1.2,
            ),
            boxShadow: [
              BoxShadow(
                color: solidAccent.withValues(alpha: isDark ? 0.20 : 0.08),
                blurRadius: 18,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Column(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3.5),
                decoration: BoxDecoration(
                  color: solidAccent.withValues(alpha: isDark ? 0.24 : 0.10),
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.qr_code_scanner_rounded, size: 13.5, color: accent),
                    const SizedBox(width: 5),
                    Text(
                      'SCAN DI KASIR NUTRIFRESH',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 0.7,
                        color: accent,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: Colors.black12),
                ),
                child: QrImageView(
                  data: memberQr,
                  size: 136,
                  backgroundColor: Colors.white,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                memberQr,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 1.0,
                  color: accent,
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: _StatTile(
                      label: 'Kunjungan',
                      value: '${member.visits}×',
                      isDark: isDark,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _StatTile(
                      label: 'Total Belanja',
                      value: formatRupiah(member.totalSpend),
                      isDark: isDark,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                'Tunjukkan QR di kasir tiap belanja. Setiap ${formatRupiah(vm.settings.pointsRpPerPoint)} mendapatkan 1 poin.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 11,
                  color: isDark ? NfColors.mutedDark : NfColors.mutedLight,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        Container(
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(
              color: isDark ? NfColors.hairlineDark : NfColors.hairlineLight,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              ListTile(
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                leading: Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: const Color(0xFF16A34A)
                        .withValues(alpha: isDark ? 0.22 : 0.12),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: const Icon(
                    Icons.map_rounded,
                    color: Color(0xFF16A34A),
                    size: 21,
                  ),
                ),
                title: const Text(
                  'Buku Alamat & Peta',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13.8),
                ),
                subtitle: Text(
                  selAddr != null
                      ? '${selAddr.label}: ${selAddr.address}'
                      : (!vm.hasCloudSession
                          ? 'Ketuk Masuk Ulang 1× untuk sinkron alamat dari web'
                          : 'Belum ada alamat tersimpan'),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11.8),
                ),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () {
                  NfMotion.tap();
                  AddressBookSheet.show(
                    context,
                    shopVm: vm,
                    memberPhone: member.phone,
                    onRequestRelogin: widget.onRequestRelogin,
                  );
                },
              ),
              const Divider(height: 1, indent: 70, endIndent: 16),
              ListTile(
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                leading: Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: const Color(0xFF2563EB)
                        .withValues(alpha: isDark ? 0.22 : 0.12),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: const Icon(
                    Icons.notifications_active_outlined,
                    color: Color(0xFF2563EB),
                    size: 21,
                  ),
                ),
                title: const Text(
                  'Pengaturan & Notifikasi',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13.8),
                ),
                subtitle: const Text(
                  'Status push server, izin perangkat & tema',
                  style: TextStyle(fontSize: 11.8),
                ),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () {
                  NfMotion.tap();
                  CatalogSettingsSheet.show(
                    context,
                    shopVm: vm,
                    onToggleTheme: widget.onToggleTheme,
                    memberPhone: member.phone,
                    onRequestRelogin: widget.onRequestRelogin,
                    onOpenOrderCode: widget.onOpenOrderCode,
                  );
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        NfStoreInfoCard(shopVm: vm, accentColor: solidAccent),
      ],
    );
  }

  Widget _buildRewardsPane(
    ShopViewModel vm,
    MemberAccount member,
    bool isDark,
    Color cardBg,
    Color solidAccent,
    Color accent,
    Color amberFg,
  ) {
    if (!vm.settings.showPointRewardsCatalog || vm.rewards.isEmpty) {
      return Container(
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isDark ? NfColors.hairlineDark : NfColors.hairlineLight,
          ),
        ),
        child: const Center(
          child: Text(
            'Belum ada katalog hadiah poin aktif saat ini.',
            textAlign: TextAlign.center,
          ),
        ),
      );
    }

    return Column(
      children: [
        for (final r in vm.rewards)
          Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: cardBg,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: member.points >= r.pointsCost
                    ? NfColors.amber
                    : (isDark ? NfColors.hairlineDark : NfColors.hairlineLight),
              ),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        r.isFreeProduct ? 'PROMO PRODUK' : 'VOUCHER RP',
                        style: TextStyle(
                          fontSize: 9.5,
                          fontWeight: FontWeight.w800,
                          color: r.isFreeProduct ? accent : amberFg,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        r.title,
                        style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      if (r.description.isNotEmpty)
                        Text(
                          r.description,
                          style: TextStyle(
                            fontSize: 11.5,
                            color: isDark
                                ? NfColors.mutedDark
                                : NfColors.mutedLight,
                          ),
                        ),
                      Text(
                        [
                          if (r.minSpend > 0)
                            'Min. belanja ${formatRupiah(r.minSpend)}',
                          'Berlaku ${r.validDays} hari',
                        ].join(' • '),
                        style: TextStyle(
                          fontSize: 10.5,
                          color:
                              isDark ? NfColors.mutedDark : NfColors.mutedLight,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      '${r.pointsCost} pt',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w900,
                        color: amberFg,
                      ),
                    ),
                    const SizedBox(height: 6),
                    SizedBox(
                      width: 98,
                      height: 36,
                      child: NfPrimaryButton(
                        label: member.points >= r.pointsCost ? 'Tukar' : 'Kurang',
                        accentColor: solidAccent,
                        height: 36,
                        isLoading: _redeemingId == r.id,
                        onPressed: member.points >= r.pointsCost
                            ? () => _redeem(r)
                            : null,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildVouchersPane(
    ShopViewModel vm,
    bool isDark,
    Color cardBg,
    Color solidAccent,
    Color accent,
  ) {
    final list = vm.allVouchers;
    if (list.isEmpty) {
      return Container(
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isDark ? NfColors.hairlineDark : NfColors.hairlineLight,
          ),
        ),
        child: Column(
          children: [
            const Text('Anda belum memiliki voucher.'),
            TextButton(
              onPressed: () => setState(() => _subTab = 'rewards'),
              child: const Text('Tukar poin sekarang →'),
            ),
          ],
        ),
      );
    }

    return Column(
      children: [
        for (var vi = 0; vi < list.length; vi++)
          Builder(
            builder: (_) {
              final v = list[vi];
              return NfStaggeredEntrance(
                index: vi,
                stepMs: 45,
                maxDelayMs: 220,
                child: Opacity(
            opacity: v.isActive ? 1.0 : 0.62,
            child: Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: cardBg,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: v.isActive
                      ? solidAccent.withValues(alpha: 0.45)
                      : (isDark
                          ? NfColors.hairlineDark
                          : NfColors.hairlineLight),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: solidAccent.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          v.voucherCode,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w900,
                            color: accent,
                          ),
                        ),
                      ),
                      const Spacer(),
                      Text(
                        v.isActive ? 'AKTIF' : v.status.toUpperCase(),
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          color: v.isActive
                              ? accent
                              : (isDark
                                  ? NfColors.mutedDark
                                  : NfColors.mutedLight),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    v.title,
                    style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Text(
                    [
                      if (v.discountRp > 0) 'Potongan ${formatRupiah(v.discountRp)}',
                      if (v.minSpend > 0) 'Min. ${formatRupiah(v.minSpend)}',
                      if (v.expiresAt.isNotEmpty) 's/d ${_fmtDateShort(v.expiresAt)}',
                    ].join(' • '),
                    style: TextStyle(
                      fontSize: 11.5,
                      color: isDark ? NfColors.mutedDark : NfColors.mutedLight,
                    ),
                  ),
                  if (v.isActive) ...[
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        OutlinedButton.icon(
                          onPressed: () {
                            Clipboard.setData(
                              ClipboardData(text: v.voucherCode),
                            );
                            NfToast.show(
                              context,
                              'Kode voucher ${v.voucherCode} disalin.',
                              isSuccess: true,
                            );
                          },
                          icon: const Icon(Icons.copy_rounded, size: 14),
                          label: const Text('Salin'),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Builder(
                            builder: (_) {
                              final applied =
                                  vm.selectedVoucher?.voucherCode == v.voucherCode;
                              return NfPrimaryButton(
                                label: applied
                                    ? 'Dipakai di Keranjang ✓'
                                    : 'Pakai di Keranjang',
                                height: 36,
                                accentColor:
                                    applied ? NfColors.emerald : solidAccent,
                                onPressed: () {
                                  NfMotion.success();
                                  widget.onUseVoucherInCart(v);
                                },
                              );
                            },
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
              );
            },
          ),
      ],
    );
  }

  Widget _buildProfilePane(
    MemberAccount member,
    bool isDark,
    Color cardBg,
    Color solidAccent,
  ) {
    final vm = widget.shopVm;
    final hairline = isDark ? NfColors.hairlineDark : NfColors.hairlineLight;
    final sel = vm.selectedAddress;
    Widget tile(IconData icon, Color c, String title, String sub, VoidCallback onTap) {
      return ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        leading: Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: c.withValues(alpha: isDark ? 0.22 : 0.12),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Icon(icon, color: c, size: 22),
        ),
        title: Text(title, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800)),
        subtitle: Text(sub, style: const TextStyle(fontSize: 12)),
        trailing: const Icon(Icons.chevron_right_rounded),
        onTap: () {
          NfMotion.tap();
          onTap();
        },
      );
    }

    final initials = member.name
        .trim()
        .split(RegExp(r'\s+'))
        .where((s) => s.isNotEmpty)
        .take(2)
        .map((s) => s[0].toUpperCase())
        .join();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Highlight Identitas Akun Member
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: isDark
                  ? [
                      solidAccent.withValues(alpha: 0.30),
                      NfColors.surfaceDark,
                    ]
                  : [
                      solidAccent.withValues(alpha: 0.11),
                      Colors.white,
                    ],
            ),
            borderRadius: BorderRadius.circular(22),
            border: Border.all(
              color: solidAccent.withValues(alpha: isDark ? 0.42 : 0.24),
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      solidAccent,
                      Color.lerp(solidAccent, NfColors.obsidian, 0.35)!,
                    ],
                  ),
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: Text(
                  initials.isNotEmpty ? initials : 'NF',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            member.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFBBF24),
                            borderRadius: BorderRadius.circular(99),
                          ),
                          child: Text(
                            member.tier.toUpperCase(),
                            style: const TextStyle(
                              fontSize: 9,
                              fontWeight: FontWeight.w900,
                              color: Color(0xFF3B2A00),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          member.displayPhone,
                          style: TextStyle(
                            fontSize: 11.4,
                            fontWeight: FontWeight.w700,
                            color: isDark ? NfColors.mutedDark : NfColors.mutedLight,
                          ),
                        ),
                        GestureDetector(
                          onTap: () => _openDataMemberSheet(expandSection: 'wa'),
                          child: _verifyBadgePill(
                            isDark: isDark,
                            verified: member.waVerified,
                            verifiedLabel: 'WA Terverifikasi',
                            unverifiedLabel: 'Verifikasi WA',
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          member.email.isNotEmpty
                              ? member.email
                              : 'Email belum diisi',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.2,
                            fontWeight: FontWeight.w600,
                            color: member.email.isNotEmpty
                                ? (isDark ? NfColors.mutedDark : NfColors.mutedLight)
                                : const Color(0xFFD97706),
                          ),
                        ),
                        GestureDetector(
                          onTap: () =>
                              _openDataMemberSheet(expandSection: 'email'),
                          child: _verifyBadgePill(
                            isDark: isDark,
                            verified: member.email.isNotEmpty &&
                                member.emailVerified,
                            verifiedLabel: 'Email Terverifikasi',
                            unverifiedLabel: member.email.isNotEmpty
                                ? 'Verifikasi Email'
                                : 'Tambah Email',
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 8),
          child: Text(
            'AKUN & KEAMANAN',
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.8,
              color: isDark ? NfColors.mutedDark : NfColors.mutedLight,
            ),
          ),
        ),
        Container(
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: hairline),
          ),
          child: Column(
            children: [
              tile(
                Icons.map_rounded,
                const Color(0xFF16A34A),
                'Alamat Utama & Buku Alamat',
                sel != null
                    ? 'Utama: ${sel.label} \u2022 ${widget.shopVm.addresses.length} tersimpan'
                    : 'Belum ada alamat tersimpan',
                () => AddressBookSheet.show(
                  context,
                  shopVm: vm,
                  memberPhone: member.phone,
                  onRequestRelogin: widget.onRequestRelogin,
                ),
              ),
              const Divider(height: 1, indent: 72, endIndent: 16),
              tile(
                Icons.badge_outlined,
                const Color(0xFF0D9488),
                'Data Member',
                'Nama, Nomor WA (${member.waVerified ? 'Terverifikasi' : 'Belum verifikasi'}), & Email${member.email.isNotEmpty ? (member.emailVerified ? ' (Terverifikasi)' : ' (Belum verifikasi)') : ''}',
                _openDataMemberSheet,
              ),
              const Divider(height: 1, indent: 72, endIndent: 16),
              tile(
                Icons.key_rounded,
                const Color(0xFFB45309),
                'Ganti / Buat PIN 6 Digit',
                member.hasPin
                    ? 'Ubah PIN masuk atau reset cepat via WhatsApp'
                    : 'Buat PIN 6 digit pertama akun member Anda',
                _openPinSheet,
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Container(
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: hairline),
          ),
          child: tile(
            Icons.tune_rounded,
            const Color(0xFF2563EB),
            'Pengaturan Aplikasi',
            'Tema, alamat utama, notifikasi & perangkat',
            () => CatalogSettingsSheet.show(
              context,
              shopVm: vm,
              onToggleTheme: widget.onToggleTheme,
              memberPhone: member.phone,
              onRequestRelogin: widget.onRequestRelogin,
              onOpenOrderCode: widget.onOpenOrderCode,
            ),
          ),
        ),
        const SizedBox(height: 14),
        Container(
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: hairline),
          ),
          child: ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            leading: const Icon(Icons.logout_rounded, color: NfColors.danger),
            title: const Text(
              'Keluar dari Akun',
              style: TextStyle(color: NfColors.danger, fontWeight: FontWeight.w800, fontSize: 14.5),
            ),
            onTap: _confirmLogout,
          ),
        ),
      ],
    );
  }

  Widget _verifyBadgePill({
    required bool isDark,
    required bool verified,
    required String verifiedLabel,
    required String unverifiedLabel,
  }) {
    final baseColor =
        verified ? const Color(0xFF16A34A) : const Color(0xFFD97706);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: baseColor.withValues(alpha: isDark ? 0.26 : 0.14),
        borderRadius: BorderRadius.circular(99),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            verified ? Icons.verified_rounded : Icons.info_outline_rounded,
            size: 11,
            color: verified ? const Color(0xFF15803D) : const Color(0xFFB45309),
          ),
          const SizedBox(width: 3),
          Text(
            verified ? verifiedLabel : unverifiedLabel,
            style: TextStyle(
              fontSize: 9.8,
              fontWeight: FontWeight.w800,
              color: verified
                  ? (isDark
                      ? const Color(0xFF86EFAC)
                      : const Color(0xFF15803D))
                  : (isDark
                      ? const Color(0xFFFDE68A)
                      : const Color(0xFFB45309)),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _openDataMemberSheet({String? expandSection}) async {
    final initMem = widget.member;
    if (initMem == null) return;
    _syncProfileControllers();

    final phoneCtrl = TextEditingController(text: initMem.displayPhone);
    final emailCtrl = TextEditingController(text: initMem.email);
    final otpCtrl = TextEditingController();

    var curMember = initMem;
    var editWaOpen = expandSection == 'wa';
    var editEmailOpen = expandSection == 'email';
    var savingBasic = false;
    var waBusy = false;
    String? waErr;

    var emailBusy = false;
    var otpSent = false;
    var otpSentTo = '';
    String? emailErr;

    await NfMotion.showSmoothSheet<void>(
      context: context,
      builder: (sheetCtx) => StatefulBuilder(
        builder: (ctx, setSheet) {
          final isDark = Theme.of(ctx).brightness == Brightness.dark;
          final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
          final cardBg = isDark
              ? Colors.white.withValues(alpha: 0.05)
              : Colors.white;
          final hairline = (isDark ? Colors.white : Colors.black)
              .withValues(alpha: isDark ? 0.10 : 0.08);
          final authVm = widget.authVm;

          return Padding(
            padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
            child: Container(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(ctx).height * 0.88,
              ),
              padding: const EdgeInsets.fromLTRB(18, 14, 18, 22),
              decoration: BoxDecoration(
                color: isDark ? NfColors.surfaceDark : const Color(0xFFF6F8F5),
                borderRadius:
                    const BorderRadius.vertical(top: Radius.circular(28)),
              ),
              child: SafeArea(
                top: false,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Center(
                        child: Container(
                          width: 42,
                          height: 4,
                          decoration: BoxDecoration(
                            color: (isDark ? Colors.white : Colors.black)
                                .withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(99),
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      Text(
                        'Data Member',
                        style: Theme.of(ctx).textTheme.titleLarge,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Kelola identitas, verifikasi WhatsApp, dan verifikasi email akun Anda di satu tempat.',
                        style: TextStyle(fontSize: 12.2, color: muted),
                      ),
                      const SizedBox(height: 16),

                      // 1. Kartu Nama & Alamat
                      Container(
                        padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
                        decoration: BoxDecoration(
                          color: cardBg,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: hairline),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'IDENTITAS & ALAMAT',
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.7,
                                color: muted,
                              ),
                            ),
                            const SizedBox(height: 6),
                            NfUnderlineField(
                              controller: _nameCtrl,
                              label: 'Nama Lengkap',
                              icon: Icons.person_outline_rounded,
                            ),
                            const SizedBox(height: 10),
                            NfUnderlineField(
                              controller: _addrCtrl,
                              label: 'Alamat Utama',
                              icon: Icons.location_on_outlined,
                            ),
                            const SizedBox(height: 10),
                            NfUnderlineField(
                              controller: _noteCtrl,
                              label: 'Patokan / Catatan Alamat',
                              icon: Icons.signpost_outlined,
                            ),
                            const SizedBox(height: 14),
                            NfPrimaryButton(
                              label: 'Simpan Data Member',
                              accentColor: widget.mood.accent,
                              isLoading: savingBasic,
                              onPressed: savingBasic
                                  ? null
                                  : () async {
                                      setSheet(() => savingBasic = true);
                                      final ok =
                                          await _saveProfile(isPinUpdate: false);
                                      if (!sheetCtx.mounted) return;
                                      setSheet(() {
                                        savingBasic = false;
                                        if (ok && widget.member != null) {
                                          curMember = widget.member!;
                                        }
                                      });
                                    },
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),

                      // 2. Kartu Nomor WhatsApp (Terverifikasi)
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: cardBg,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: hairline),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Container(
                                  width: 36,
                                  height: 36,
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF15803D)
                                        .withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(11),
                                  ),
                                  child: const Icon(
                                    Icons.chat_rounded,
                                    color: Color(0xFF15803D),
                                    size: 18,
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          const Text(
                                            'Nomor WhatsApp',
                                            style: TextStyle(
                                              fontSize: 13.5,
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                          const SizedBox(width: 6),
                                          _verifyBadgePill(
                                            isDark: isDark,
                                            verified: curMember.waVerified,
                                            verifiedLabel: 'Terverifikasi',
                                            unverifiedLabel: 'Belum Verifikasi',
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        curMember.displayPhone,
                                        style: TextStyle(
                                          fontSize: 12.2,
                                          fontWeight: FontWeight.w700,
                                          color: muted,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                TextButton(
                                  onPressed: authVm == null
                                      ? null
                                      : () => setSheet(() {
                                            editWaOpen = !editWaOpen;
                                            waErr = null;
                                            if (editWaOpen) {
                                              phoneCtrl.text =
                                                  curMember.displayPhone;
                                            }
                                          }),
                                  child: Text(
                                    editWaOpen
                                        ? 'Tutup'
                                        : (curMember.waVerified
                                            ? 'Ubah'
                                            : 'Verifikasi'),
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 12.5,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            if (editWaOpen && authVm != null) ...[
                              const SizedBox(height: 10),
                              Text(
                                'Masukkan nomor WA aktif untuk verifikasi atau ganti nomor (poin & voucher tetap aman 100%).',
                                style: TextStyle(fontSize: 11.5, color: muted),
                              ),
                              const SizedBox(height: 8),
                              NfUnderlineField(
                                controller: phoneCtrl,
                                label: 'Nomor WhatsApp Aktif (08xxxxxxxxxx)',
                                icon: Icons.phone_android_rounded,
                                keyboardType: TextInputType.phone,
                                inputFormatters: [
                                  FilteringTextInputFormatter.digitsOnly,
                                ],
                              ),
                              if (waErr != null) ...[
                                const SizedBox(height: 8),
                                Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.all(10),
                                  decoration: BoxDecoration(
                                    color:
                                        NfColors.danger.withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Text(
                                    waErr!,
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: NfColors.danger,
                                    ),
                                  ),
                                ),
                              ],
                              const SizedBox(height: 12),
                              NfPrimaryButton(
                                label: 'Verifikasi via WhatsApp',
                                accentColor: const Color(0xFF15803D),
                                isLoading: waBusy,
                                onPressed: waBusy
                                    ? null
                                    : () async {
                                        final nextPhone = phoneCtrl.text.trim();
                                        if (!SupabaseAuthService
                                            .isValidIndoPhone(nextPhone)) {
                                          setSheet(() => waErr =
                                              'Nomor WhatsApp tidak valid atau terdeteksi palsu.');
                                          return;
                                        }
                                        setSheet(() {
                                          waBusy = true;
                                          waErr = null;
                                        });
                                        try {
                                          final waStart =
                                              await authVm.startWaChangePhone(
                                            currentPhone: curMember.phone,
                                            newPhone: nextPhone,
                                            sessionToken: authVm.sessionToken,
                                          );
                                          if (!sheetCtx.mounted) return;
                                          setSheet(() => waBusy = false);
                                          final verified =
                                              await WaVerifySheet.show(
                                            sheetCtx,
                                            viewModel: authVm,
                                            verificationId:
                                                '${waStart['verification_id'] ?? ''}',
                                            pollSecret:
                                                '${waStart['poll_secret'] ?? ''}',
                                            code: '${waStart['code'] ?? ''}',
                                            waUrl: '${waStart['wa_url'] ?? ''}',
                                            phoneDisplay: nextPhone,
                                            isResetPin: false,
                                            expiresInSec: (waStart[
                                                    'expires_in_sec'] is num)
                                                ? (waStart['expires_in_sec']
                                                        as num)
                                                    .round()
                                                : 600,
                                          );
                                          if (!mounted || verified == null) {
                                            return;
                                          }
                                          final done = await authVm
                                              .completeWaVerifiedSession(
                                                  verified);
                                          if (!mounted) return;
                                          if (done && authVm.member != null) {
                                            widget.shopVm.setSessionToken(
                                                authVm.sessionToken);
                                            widget.onMemberUpdated(
                                                authVm.member!);
                                            if (sheetCtx.mounted) {
                                              setSheet(() {
                                                curMember = authVm.member!;
                                                editWaOpen = false;
                                                waErr = null;
                                              });
                                            }
                                            NfToast.show(
                                              context,
                                              'Nomor WhatsApp berhasil diverifikasi & diperbarui!',
                                              isSuccess: true,
                                            );
                                          }
                                        } catch (e) {
                                          if (sheetCtx.mounted) {
                                            setSheet(() {
                                              waBusy = false;
                                              waErr = e.toString().replaceFirst(
                                                  RegExp(r'^Exception:\s*'),
                                                  '');
                                            });
                                          }
                                        }
                                      },
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),

                      // 3. Kartu Email Pemulihan (Verifikasi OTP Email)
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: cardBg,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: hairline),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Container(
                                  width: 36,
                                  height: 36,
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF0D9488)
                                        .withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(11),
                                  ),
                                  child: const Icon(
                                    Icons.mark_email_read_outlined,
                                    color: Color(0xFF0D9488),
                                    size: 18,
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          const Text(
                                            'Email Akun',
                                            style: TextStyle(
                                              fontSize: 13.5,
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                          const SizedBox(width: 6),
                                          _verifyBadgePill(
                                            isDark: isDark,
                                            verified:
                                                curMember.email.isNotEmpty &&
                                                    curMember.emailVerified,
                                            verifiedLabel: 'Terverifikasi',
                                            unverifiedLabel:
                                                curMember.email.isNotEmpty
                                                    ? 'Belum Verifikasi'
                                                    : 'Belum Diisi',
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        curMember.email.isNotEmpty
                                            ? curMember.email
                                            : 'Tambahkan email untuk pemulihan akun',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                          color: muted,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                TextButton(
                                  onPressed: authVm == null
                                      ? null
                                      : () => setSheet(() {
                                            editEmailOpen = !editEmailOpen;
                                            emailErr = null;
                                            if (editEmailOpen) {
                                              emailCtrl.text = curMember.email;
                                              otpCtrl.clear();
                                              otpSent = false;
                                              otpSentTo = '';
                                            }
                                          }),
                                  child: Text(
                                    editEmailOpen
                                        ? 'Tutup'
                                        : (curMember.email.isEmpty
                                            ? 'Tambah'
                                            : (curMember.emailVerified
                                                ? 'Ubah'
                                                : 'Verifikasi')),
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 12.5,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            if (editEmailOpen && authVm != null) ...[
                              const SizedBox(height: 10),
                              Text(
                                'Kami akan mengirim kode OTP ke email Anda untuk memastikan email aktif dan milik Anda.',
                                style: TextStyle(fontSize: 11.5, color: muted),
                              ),
                              const SizedBox(height: 8),
                              NfUnderlineField(
                                controller: emailCtrl,
                                label: 'Alamat Email Aktif',
                                icon: Icons.mail_outline_rounded,
                                keyboardType: TextInputType.emailAddress,
                              ),
                              if (otpSent) ...[
                                const SizedBox(height: 10),
                                Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.all(10),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF0D9488)
                                        .withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Text(
                                    'Kode OTP sudah dikirim ke $otpSentTo. Cek kotak masuk atau folder Spam email Anda.',
                                    style: TextStyle(
                                      fontSize: 11.8,
                                      fontWeight: FontWeight.w700,
                                      color: isDark
                                          ? const Color(0xFF5EEAD4)
                                          : const Color(0xFF0F766E),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 8),
                                NfUnderlineField(
                                  controller: otpCtrl,
                                  label: 'Kode OTP Email (6–8 digit)',
                                  icon: Icons.pin_outlined,
                                  keyboardType: TextInputType.number,
                                  inputFormatters: [
                                    FilteringTextInputFormatter.digitsOnly,
                                    LengthLimitingTextInputFormatter(8),
                                  ],
                                ),
                              ],
                              if (emailErr != null) ...[
                                const SizedBox(height: 8),
                                Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.all(10),
                                  decoration: BoxDecoration(
                                    color:
                                        NfColors.danger.withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Text(
                                    emailErr!,
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: NfColors.danger,
                                    ),
                                  ),
                                ),
                              ],
                              const SizedBox(height: 12),
                              if (!otpSent)
                                NfPrimaryButton(
                                  label: 'Kirim Kode OTP ke Email',
                                  accentColor: const Color(0xFF0D9488),
                                  isLoading: emailBusy,
                                  onPressed: emailBusy
                                      ? null
                                      : () async {
                                          final targetEmail =
                                              emailCtrl.text.trim().toLowerCase();
                                          if (!RegExp(
                                                  r'^[^@\s]+@[^@\s]+\.[^@\s]+$')
                                              .hasMatch(targetEmail)) {
                                            setSheet(() => emailErr =
                                                'Format alamat email tidak valid.');
                                            return;
                                          }
                                          setSheet(() {
                                            emailBusy = true;
                                            emailErr = null;
                                          });
                                          try {
                                            await authVm
                                                .sendEmailVerificationOtp(
                                                    targetEmail);
                                            if (!sheetCtx.mounted) return;
                                            setSheet(() {
                                              emailBusy = false;
                                              otpSent = true;
                                              otpSentTo = targetEmail;
                                              otpCtrl.clear();
                                            });
                                            NfMotion.tap();
                                          } catch (e) {
                                            if (sheetCtx.mounted) {
                                              setSheet(() {
                                                emailBusy = false;
                                                emailErr = e
                                                    .toString()
                                                    .replaceFirst(
                                                        RegExp(
                                                            r'^Exception:\s*'),
                                                        '');
                                              });
                                            }
                                          }
                                        },
                                )
                              else ...[
                                NfPrimaryButton(
                                  label: 'Verifikasi & Simpan Email',
                                  accentColor: const Color(0xFF0D9488),
                                  isLoading: emailBusy,
                                  onPressed: emailBusy
                                      ? null
                                      : () async {
                                          final targetEmail =
                                              (otpSentTo.isNotEmpty
                                                      ? otpSentTo
                                                      : emailCtrl.text)
                                                  .trim()
                                                  .toLowerCase();
                                          final code = otpCtrl.text
                                              .replaceAll(RegExp(r'\D'), '')
                                              .trim();
                                          if (code.length < 6 ||
                                              code.length > 8) {
                                            setSheet(() => emailErr =
                                                'Masukkan kode OTP 6–8 digit dari email Anda.');
                                            return;
                                          }
                                          setSheet(() {
                                            emailBusy = true;
                                            emailErr = null;
                                          });
                                          try {
                                            final updated = await authVm
                                                .verifyEmailOtpAndLinkMember(
                                              phone: curMember.phone,
                                              email: targetEmail,
                                              otpCode: code,
                                              sessionToken: authVm.sessionToken,
                                            );
                                            if (!mounted) return;
                                            widget.onMemberUpdated(updated);
                                            NfMotion.success();
                                            if (sheetCtx.mounted) {
                                              setSheet(() {
                                                curMember = updated;
                                                emailBusy = false;
                                                otpSent = false;
                                                editEmailOpen = false;
                                                emailErr = null;
                                              });
                                            }
                                            NfToast.show(
                                              context,
                                              'Email berhasil diverifikasi & tersimpan!',
                                              isSuccess: true,
                                            );
                                          } catch (e) {
                                            if (sheetCtx.mounted) {
                                              setSheet(() {
                                                emailBusy = false;
                                                emailErr = e
                                                    .toString()
                                                    .replaceFirst(
                                                        RegExp(
                                                            r'^Exception:\s*'),
                                                        '');
                                              });
                                            }
                                          }
                                        },
                                ),
                                const SizedBox(height: 4),
                                Align(
                                  alignment: Alignment.centerRight,
                                  child: TextButton(
                                    onPressed: emailBusy
                                        ? null
                                        : () async {
                                            final targetEmail = emailCtrl.text
                                                .trim()
                                                .toLowerCase();
                                            setSheet(() {
                                              emailBusy = true;
                                              emailErr = null;
                                            });
                                            try {
                                              await authVm
                                                  .sendEmailVerificationOtp(
                                                      targetEmail);
                                              if (!sheetCtx.mounted) return;
                                              setSheet(() {
                                                emailBusy = false;
                                                otpSentTo = targetEmail;
                                              });
                                              NfToast.show(
                                                context,
                                                'Kode OTP baru dikirim ke $targetEmail.',
                                                isSuccess: true,
                                              );
                                            } catch (e) {
                                              if (sheetCtx.mounted) {
                                                setSheet(() {
                                                  emailBusy = false;
                                                  emailErr = e
                                                      .toString()
                                                      .replaceFirst(
                                                          RegExp(
                                                              r'^Exception:\s*'),
                                                          '');
                                                });
                                              }
                                            }
                                          },
                                    child: const Text(
                                      'Kirim Ulang Kode OTP',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
    phoneCtrl.dispose();
    emailCtrl.dispose();
    otpCtrl.dispose();
  }

  Future<void> _openPinSheet() async {
    _curPinCtrl.clear();
    _newPinCtrl.clear();
    _confirmPinCtrl.clear();
    var hidePin = true;
    final hasPin = widget.member?.hasPin ?? true;
    final fmt = [
      FilteringTextInputFormatter.digitsOnly,
      LengthLimitingTextInputFormatter(6),
    ];
    await _openFormSheet(
      title: hasPin ? 'Ganti PIN 6 Digit' : 'Buat PIN 6 Digit Pertama',
      subtitle: hasPin
          ? 'Masukkan PIN saat ini dan PIN baru Anda'
          : 'Akun Google Anda belum memiliki PIN — buat PIN 6 digit langsung tanpa PIN lama',
      isPinUpdate: true,
      builder: (ctx, setSheet) => [
        if (hasPin) ...[
          NfUnderlineField(
            controller: _curPinCtrl,
            label: 'PIN Saat Ini (6 digit)',
            icon: Icons.lock_outline_rounded,
            obscureText: hidePin,
            keyboardType: TextInputType.number,
            inputFormatters: fmt,
            suffix: IconButton(
              onPressed: () => setSheet(() => hidePin = !hidePin),
              icon: Icon(
                hidePin
                    ? Icons.visibility_outlined
                    : Icons.visibility_off_outlined,
                size: 18,
              ),
            ),
          ),
          const SizedBox(height: 8),
        ],
        NfUnderlineField(
          controller: _newPinCtrl,
          label: 'PIN Baru (6 digit)',
          icon: Icons.password_rounded,
          obscureText: hidePin,
          keyboardType: TextInputType.number,
          inputFormatters: fmt,
          suffix: hasPin
              ? null
              : IconButton(
                  onPressed: () => setSheet(() => hidePin = !hidePin),
                  icon: Icon(
                    hidePin
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                    size: 18,
                  ),
                ),
        ),
        const SizedBox(height: 8),
        NfUnderlineField(
          controller: _confirmPinCtrl,
          label: 'Konfirmasi PIN Baru',
          icon: Icons.check_circle_outline_rounded,
          obscureText: hidePin,
          keyboardType: TextInputType.number,
          inputFormatters: fmt,
        ),
        if (hasPin && widget.authVm != null && widget.member != null) ...[
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: () async {
                Navigator.of(ctx).pop();
                final ok = await ForgotPinSheet.show(
                  context,
                  viewModel: widget.authVm!,
                  initialPhone: widget.member!.displayPhone,
                );
                if (mounted && ok == true && widget.authVm!.member != null) {
                  widget.shopVm.setSessionToken(widget.authVm!.sessionToken);
                  widget.onMemberUpdated(widget.authVm!.member!);
                  NfToast.show(
                    context,
                    'PIN baru berhasil aktif via WhatsApp!',
                    isSuccess: true,
                  );
                }
              },
              icon: const Icon(Icons.chat_rounded, size: 15),
              label: const Text(
                'Lupa PIN lama? Reset via WhatsApp',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
              ),
            ),
          ),
        ],
      ],
    );
  }

  Future<void> _openFormSheet({
    required String title,
    required String subtitle,
    required bool isPinUpdate,
    required List<Widget> Function(BuildContext ctx, StateSetter setSheet) builder,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    var sheetBusy = false;
    return NfMotion.showSmoothSheet<void>(
      context: context,
      builder: (sheetCtx) => StatefulBuilder(
        builder: (ctx, setSheet) => Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
          child: Container(
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 22),
            decoration: BoxDecoration(
              color: isDark ? NfColors.surfaceDark : const Color(0xFFF6F8F5),
              borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
            ),
            child: SafeArea(
              top: false,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 42,
                        height: 4,
                        decoration: BoxDecoration(
                          color: (isDark ? Colors.white : Colors.black)
                              .withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(99),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(title, style: Theme.of(ctx).textTheme.titleLarge),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: TextStyle(
                        fontSize: 12,
                        color: isDark ? NfColors.mutedDark : NfColors.mutedLight,
                      ),
                    ),
                    const SizedBox(height: 14),
                    ...builder(ctx, setSheet),
                    const SizedBox(height: 18),
                    NfPrimaryButton(
                      label: 'Simpan Perubahan',
                      accentColor: widget.mood.accent,
                      isLoading: sheetBusy || _savingProfile,
                      onPressed: sheetBusy
                          ? null
                          : () async {
                              setSheet(() => sheetBusy = true);
                              final ok = await _saveProfile(
                                isPinUpdate: isPinUpdate,
                              );
                              if (ok && sheetCtx.mounted) {
                                Navigator.of(sheetCtx).pop();
                              } else if (sheetCtx.mounted) {
                                setSheet(() => sheetBusy = false);
                              }
                            },
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeroCard(ShopViewModel vm, MemberAccount member, Color solidAccent) {
    final worthRp = vm.settings.worthRpForPoints(member.points);
    final ledger = vm.pointLedger.take(_showAllLedger ? 50 : 6).toList();
    final gradEnd = Color.lerp(solidAccent, NfColors.obsidian, 0.44)!;
    return AnimatedContainer(
      duration: NfMotion.d(const Duration(milliseconds: 900)),
      curve: Curves.easeInOutCubic,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [solidAccent, gradEnd],
        ),
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: solidAccent.withValues(alpha: 0.28),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 11),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: const Color(0xFFFBBF24),
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  member.tier.toUpperCase(),
                  style: const TextStyle(
                    fontSize: 9.5,
                    fontWeight: FontWeight.w900,
                    color: Color(0xFF3B2A00),
                  ),
                ),
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  '${member.name} • ${member.displayPhone}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12.2,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              InkWell(
                borderRadius: BorderRadius.circular(99),
                onTap: _syncingHero
                    ? null
                    : () async {
                        NfMotion.tap();
                        setState(() => _syncingHero = true);
                        try {
                          final synced =
                              await vm.syncMemberPortal(phone: member.phone);
                          if (!mounted) return;
                          if (synced != null) {
                            widget.onMemberUpdated(synced);
                            NfToast.show(
                              context,
                              'Data poin & voucher diperbarui.',
                              isSuccess: true,
                            );
                          }
                        } finally {
                          if (mounted) setState(() => _syncingHero = false);
                        }
                      },
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4.5),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.sync_rounded, size: 13, color: Colors.white),
                      const SizedBox(width: 3.5),
                      Text(
                        _syncingHero ? 'Memuat...' : 'Segarkan',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 9),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            '${member.points}',
                            style: const TextStyle(
                              color: Color(0xFFFDE047),
                              fontSize: 25,
                              fontWeight: FontWeight.w900,
                              height: 1.0,
                            ),
                          ),
                          const SizedBox(width: 4),
                          const Padding(
                            padding: EdgeInsets.only(bottom: 2),
                            child: Text(
                              'Poin',
                              style: TextStyle(
                                color: Color(0xFFFDE047),
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Padding(
                            padding: const EdgeInsets.only(bottom: 2),
                            child: Text(
                              '• ${vm.vouchers.length} Voucher',
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.85),
                                fontSize: 10.8,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        worthRp > 0
                            ? 'Bisa potong ${formatRupiah(worthRp)} di kasir'
                            : 'Kumpulkan poin tiap belanja',
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.82),
                          fontSize: 10.8,
                          height: 1.2,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFFFBBF24),
                    foregroundColor: const Color(0xFF3B2A00),
                    padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
                    minimumSize: Size.zero,
                  ),
                  onPressed: () => setState(() => _subTab = 'rewards'),
                  child: const Text(
                    'Tukar →',
                    style: TextStyle(fontSize: 11.4, fontWeight: FontWeight.w900),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 7),
          InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () {
              NfMotion.tap();
              setState(() => _ledgerOpen = !_ledgerOpen);
            },
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  const Icon(Icons.history_rounded, size: 15, color: Color(0xFFD1FAE5)),
                  const SizedBox(width: 6),
                  const Text(
                    'Riwayat Poin',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 11.6,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6.5, vertical: 1.5),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Text(
                      '${vm.pointLedger.length} mutasi',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 9.8,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  const Spacer(),
                  AnimatedRotation(
                    turns: _ledgerOpen ? 0.5 : 0,
                    duration: NfMotion.d(const Duration(milliseconds: 280)),
                    curve: NfMotion.glide,
                    child: const Icon(Icons.expand_more_rounded, color: Colors.white),
                  ),
                ],
              ),
            ),
          ),
          AnimatedSize(
            duration: NfMotion.d(const Duration(milliseconds: 340)),
            curve: NfMotion.glide,
            alignment: Alignment.topCenter,
            child: !_ledgerOpen
                ? const SizedBox(width: double.infinity)
                : Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: vm.pointLedger.isEmpty
                        ? Padding(
                            padding: const EdgeInsets.all(14),
                            child: Text('Belum ada riwayat poin.',
                                style: TextStyle(color: Colors.white.withValues(alpha: 0.7), fontSize: 12)),
                          )
                        : Column(
                            children: [
                              for (final l in ledger)
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                                  decoration: BoxDecoration(
                                    border: Border(
                                      bottom: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text(l.reason,
                                                maxLines: 2,
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w700)),
                                            if (l.createdAt.isNotEmpty)
                                              Text(
                                                l.balanceAfter != null
                                                    ? '${_fmtDateShort(l.createdAt)} • Saldo: ${l.balanceAfter}'
                                                    : _fmtDateShort(l.createdAt),
                                                style: TextStyle(
                                                  color: Colors.white.withValues(alpha: 0.65),
                                                  fontSize: 10.5,
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                      Text(
                                        '${l.delta >= 0 ? '+' : ''}${l.delta}',
                                        style: TextStyle(
                                          color: l.delta >= 0 ? const Color(0xFFBEF264) : const Color(0xFFFCA5A5),
                                          fontSize: 15,
                                          fontWeight: FontWeight.w900,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              if (vm.pointLedger.length > 6)
                                TextButton(
                                  onPressed: () => setState(() => _showAllLedger = !_showAllLedger),
                                  child: Text(
                                    _showAllLedger ? 'Ringkas' : 'Lihat semua (${vm.pointLedger.length})',
                                    style: const TextStyle(color: Color(0xFFA7F3D0)),
                                  ),
                                ),
                            ],
                          ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _StatTile extends StatelessWidget {
  const _StatTile({
    required this.label,
    required this.value,
    required this.isDark,
  });

  final String label;
  final String value;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: isDark ? NfColors.elevatedDark : NfColors.ivory,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 10.5,
              color: isDark ? NfColors.mutedDark : NfColors.mutedLight,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
          ),
        ],
      ),
    );
  }
}

class _MemberPerkRow extends StatelessWidget {
  const _MemberPerkRow({
    required this.icon,
    required this.text,
  });

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 17, color: NfColors.emerald),
        const SizedBox(width: 9),
        Expanded(
          child: Text(
            text,
            style: const TextStyle(
              fontSize: 12.2,
              fontWeight: FontWeight.w700,
              height: 1.35,
            ),
          ),
        ),
      ],
    );
  }
}
