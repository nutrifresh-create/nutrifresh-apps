import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/utils/qris_engine.dart';
import '../../../../core/widgets/nf_glass.dart';
import '../../../../domain/models/member_account.dart';
import '../../../../domain/models/store_models.dart';
import '../view_models/shop_view_model.dart';
import 'address_book_sheet.dart';

/// Portal Member lengkap Tahap 3 (selaras `web/index.html`):
/// - Sub-tab mulus via `NfSlidingSegment`: **Kartu | Poin | Voucher | Profil**.
/// - **Tukar Poin** langsung ke RPC `nf_member_redeem_reward` dengan sinkronisasi otomatis.
/// - **Voucher Saya** (aktif/terpakai/habis) dengan salin kode & tombol **Pakai di Keranjang**.
/// - **Ubah Profil & Ganti PIN 6 Digit** langsung ke RPC `nf_member_update_profile`.
/// - **Riwayat Mutasi Poin** di kartu member.
class MemberPortalView extends StatefulWidget {
  const MemberPortalView({
    super.key,
    required this.shopVm,
    required this.mood,
    required this.topPad,
    this.member,
    required this.onToggleTheme,
    required this.onLogoutToAuth,
    required this.onRequestRelogin,
    required this.onUseVoucherInCart,
    required this.onMemberUpdated,
  });

  final ShopViewModel shopVm;
  final NfCategoryMood mood;
  final double topPad;
  final MemberAccount? member;
  final VoidCallback onToggleTheme;
  final VoidCallback onLogoutToAuth;
  final VoidCallback onRequestRelogin;
  final ValueChanged<MemberVoucher> onUseVoucherInCart;
  final ValueChanged<MemberAccount> onMemberUpdated;

  @override
  State<MemberPortalView> createState() => _MemberPortalViewState();
}

class _MemberPortalViewState extends State<MemberPortalView> {
  String _subTab = 'card'; // 'card' | 'rewards' | 'vouchers' | 'profile'
  String? _redeemingId;
  bool _savingProfile = false;

  final _nameCtrl = TextEditingController();
  final _addrCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();
  final _curPinCtrl = TextEditingController();
  final _newPinCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _syncProfileControllers();
  }

  @override
  void didUpdateWidget(covariant MemberPortalView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.member?.name != widget.member?.name ||
        oldWidget.member?.phone != widget.member?.phone) {
      _syncProfileControllers();
    }
  }

  void _syncProfileControllers() {
    final m = widget.member;
    if (m == null) return;
    _nameCtrl.text = m.name;
    final defAddr = widget.shopVm.selectedAddress;
    _addrCtrl.text = defAddr?.address ?? '';
    _noteCtrl.text = defAddr?.note ?? '';
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _addrCtrl.dispose();
    _noteCtrl.dispose();
    _curPinCtrl.dispose();
    _newPinCtrl.dispose();
    super.dispose();
  }

  Future<void> _openWaCs() async {
    final digits =
        widget.shopVm.settings.waNumber.replaceAll(RegExp(r'\D'), '');
    if (digits.isEmpty) return;
    final norm = digits.startsWith('0') ? '62${digits.substring(1)}' : digits;
    final uri = Uri.parse(
      'https://wa.me/$norm?text=${Uri.encodeComponent('Halo NutriFresh, saya member ${widget.member?.name ?? ''} butuh bantuan.')}',
    );
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  Future<void> _redeem(PointReward reward) async {
    final mem = widget.member;
    if (mem == null) return;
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
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Berhasil menukar "${reward.title}"! Cek tab Voucher.'),
        ),
      );
      setState(() => _subTab = 'vouchers');
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            e.toString().replaceFirst(RegExp(r'^Exception:\s*'), ''),
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _redeemingId = null);
    }
  }

  Future<void> _saveProfile() async {
    final mem = widget.member;
    if (mem == null) return;
    final name = _nameCtrl.text.trim();
    if (name.length < 2) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Nama minimal 2 karakter.')),
      );
      return;
    }
    final curPin = _curPinCtrl.text.trim();
    final newPin = _newPinCtrl.text.trim();
    if (newPin.isNotEmpty) {
      if (!RegExp(r'^[0-9]{6}$').hasMatch(newPin)) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('PIN baru harus tepat 6 digit angka.')),
        );
        return;
      }
      if (!RegExp(r'^[0-9]{6}$').hasMatch(curPin)) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Masukkan PIN lama (6 digit) untuk mengganti PIN.'),
          ),
        );
        return;
      }
    }

    setState(() => _savingProfile = true);
    try {
      final synced = await widget.shopVm.updateMemberProfile(
        phone: mem.phone,
        name: name,
        address: _addrCtrl.text.trim(),
        addressNote: _noteCtrl.text.trim(),
        currentPin: curPin,
        newPin: newPin,
      );
      if (!mounted) return;
      if (synced != null) widget.onMemberUpdated(synced);
      _curPinCtrl.clear();
      _newPinCtrl.clear();
      NfMotion.success();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Profil member berhasil diperbarui.')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            e.toString().replaceFirst(RegExp(r'^Exception:\s*'), ''),
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _savingProfile = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? NfColors.surfaceDark : Colors.white;
    final solidAccent = widget.mood.accent;
    final accent = isDark ? NfColors.mint : solidAccent;
    final vm = widget.shopVm;
    final member = widget.member;
    final bodyBottom = MediaQuery.paddingOf(context).bottom;

    if (member == null) {
      return ListView(
        physics: const BouncingScrollPhysics(
          parent: AlwaysScrollableScrollPhysics(),
        ),
        padding: EdgeInsets.fromLTRB(16, widget.topPad + 14, 16, bodyBottom + 36),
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
                            'Mode Tamu',
                            style: Theme.of(context).textTheme.headlineMedium,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Masuk untuk mengumpulkan poin, tukar hadiah, memakai voucher, & sinkronisasi alamat web.',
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
                      onTap: widget.onToggleTheme,
                      child: Icon(
                        isDark
                            ? Icons.light_mode_rounded
                            : Icons.dark_mode_rounded,
                        size: 19,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                NfPrimaryButton(
                  label: 'Masuk / Daftar Member',
                  accentColor: solidAccent,
                  onPressed: widget.onLogoutToAuth,
                ),
              ],
            ),
          ),
        ],
      );
    }

    return RefreshIndicator(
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
        padding: EdgeInsets.fromLTRB(16, widget.topPad + 12, 16, bodyBottom + 36),
        children: [
          // Header ringkas member + toggle tema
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
                onTap: widget.onToggleTheme,
                child: Icon(
                  isDark ? Icons.light_mode_rounded : Icons.dark_mode_rounded,
                  size: 18,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          NfSlidingSegment(
            options: const ['card', 'rewards', 'vouchers', 'profile'],
            labels: const ['Kartu', 'Poin', 'Voucher', 'Profil'],
            selected: _subTab,
            accentColor: solidAccent,
            fontSize: 11.5,
            onSelect: (v) => setState(() => _subTab = v),
          ),
          const SizedBox(height: 14),

          AnimatedSwitcher(
            duration: const Duration(milliseconds: 300),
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
                  child: _buildRewardsPane(vm, member, isDark, cardBg, solidAccent, accent),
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
    final gradEnd = Color.lerp(solidAccent, NfColors.obsidian, 0.36)!;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Kartu Member hero
        Container(
          padding: const EdgeInsets.all(20),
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
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 3.5,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.20),
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: const Text(
                      'FRESH MEMBER',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 9.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.8,
                      ),
                    ),
                  ),
                  Text(
                    member.phone,
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.88),
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Text(
                member.name,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Saldo Poin',
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.78),
                          fontSize: 11,
                        ),
                      ),
                      Text(
                        '${member.points} pt',
                        style: const TextStyle(
                          color: Color(0xFFFDE047),
                          fontSize: 28,
                          fontWeight: FontWeight.w900,
                          height: 1.05,
                        ),
                      ),
                    ],
                  ),
                  const Spacer(),
                  FilledButton.tonal(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFFFDE047),
                      foregroundColor: const Color(0xFF1F2937),
                    ),
                    onPressed: () => setState(() => _subTab = 'rewards'),
                    child: const Text(
                      'Tukar Poin →',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Container(
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: isDark ? NfColors.hairlineDark : NfColors.hairlineLight,
            ),
          ),
          child: Column(
            children: [
              ListTile(
                leading: Icon(Icons.location_on_outlined, color: accent),
                title: const Text(
                  'Buku Alamat & Peta',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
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
                onTap: () => AddressBookSheet.show(
                  context,
                  shopVm: vm,
                  memberPhone: member.phone,
                  onRequestRelogin: widget.onRequestRelogin,
                ),
              ),
              if (vm.settings.waNumber.isNotEmpty) ...[
                const Divider(height: 1),
                ListTile(
                  leading: Icon(Icons.support_agent_rounded, color: accent),
                  title: const Text(
                    'Hubungi CS Toko (WhatsApp)',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
                  ),
                  trailing: const Icon(Icons.open_in_new_rounded, size: 17),
                  onTap: _openWaCs,
                ),
              ],
            ],
          ),
        ),
        if (vm.pointLedger.isNotEmpty) ...[
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: cardBg,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: isDark ? NfColors.hairlineDark : NfColors.hairlineLight,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Riwayat Mutasi Poin (${vm.pointLedger.length})',
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 8),
                for (final l in vm.pointLedger.take(8))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 7),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            l.reason,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                        Text(
                          '${l.delta >= 0 ? '+' : ''}${l.delta} pt',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: l.delta >= 0
                                ? accent
                                : NfColors.danger,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 14),
        NfPrimaryButton(
          label: 'Keluar Akun',
          accentColor: NfColors.danger,
          height: 46,
          onPressed: widget.onLogoutToAuth,
        ),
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
                          color: r.isFreeProduct ? accent : const Color(0xFFB45309),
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
                      if (r.minSpend > 0)
                        Text(
                          'Min. belanja ${formatRupiah(r.minSpend)} • Berlaku ${r.validDays} hari',
                          style: TextStyle(
                            fontSize: 10.5,
                            color: isDark
                                ? NfColors.mutedDark
                                : NfColors.mutedLight,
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
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w900,
                        color: Color(0xFFB45309),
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
        for (final v in list)
          Opacity(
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
                          color: solidAccent.withValues(alpha: 0.12),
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
                          color: v.isActive ? accent : NfColors.mutedLight,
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
                  if (v.discountRp > 0)
                    Text(
                      'Potongan ${formatRupiah(v.discountRp)}${v.minSpend > 0 ? ' • Min. ${formatRupiah(v.minSpend)}' : ''}',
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
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('Kode voucher disalin.'),
                              ),
                            );
                          },
                          icon: const Icon(Icons.copy_rounded, size: 14),
                          label: const Text('Salin'),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: NfPrimaryButton(
                            label: 'Pakai di Keranjang',
                            height: 36,
                            accentColor: solidAccent,
                            onPressed: () => widget.onUseVoucherInCart(v),
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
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
    InputDecoration dec(String label) => InputDecoration(
          labelText: label,
          isDense: true,
          filled: true,
          fillColor: isDark ? NfColors.elevatedDark : const Color(0xFFF8FAFC),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide(
              color: isDark ? NfColors.hairlineDark : NfColors.hairlineLight,
            ),
          ),
        );

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: isDark ? NfColors.hairlineDark : NfColors.hairlineLight,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _nameCtrl,
            decoration: dec('Nama Lengkap'),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _addrCtrl,
            maxLines: 2,
            decoration: dec('Alamat Utama'),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _noteCtrl,
            decoration: dec('Patokan / Catatan Alamat'),
          ),
          const Divider(height: 24),
          const Text(
            'Ubah PIN (Opsional)',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _curPinCtrl,
            keyboardType: TextInputType.number,
            obscureText: true,
            maxLength: 6,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: dec('PIN Saat Ini (6 digit)').copyWith(counterText: ''),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _newPinCtrl,
            keyboardType: TextInputType.number,
            obscureText: true,
            maxLength: 6,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: dec('PIN Baru (6 digit)').copyWith(counterText: ''),
          ),
          const SizedBox(height: 14),
          NfPrimaryButton(
            label: 'Simpan Perubahan',
            accentColor: solidAccent,
            isLoading: _savingProfile,
            onPressed: _saveProfile,
          ),
        ],
      ),
    );
  }
}
