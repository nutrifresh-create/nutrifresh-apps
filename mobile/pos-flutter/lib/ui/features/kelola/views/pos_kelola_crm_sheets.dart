import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/utils/pos_input_formatters.dart';
import '../../../../core/utils/qris_engine.dart';
import '../../../../core/utils/terbilang.dart';
import '../../../../core/widgets/nf_fruit_loader.dart';
import '../../../../core/widgets/pos_ui_kit.dart';
import '../../../../domain/models/pos_models.dart';
import '../../shell/view_models/pos_view_model.dart';
import '../../stok/views/pos_product_picker_sheet.dart';

// ============================================================================
// HELPER BERSAMA (WARNA TIER, HEADER SHEET, DIALOG KONFIRMASI MODERN)
// ============================================================================
String _fmtInt(int value) {
  final isNeg = value < 0;
  final digits = value.abs().toString();
  final buf = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    final posFromEnd = digits.length - i;
    buf.write(digits[i]);
    if (posFromEnd > 1 && posFromEnd % 3 == 1) buf.write('.');
  }
  return '${isNeg ? '-' : ''}$buf';
}

Color _tierColor(String tier) {
  switch (tier.trim().toLowerCase()) {
    case 'vip':
      return const Color(0xFF7C3AED);
    case 'gold':
      return const Color(0xFFD97706);
    case 'silver':
      return const Color(0xFF0284C7);
    default:
      return const Color(0xFF0F766E);
  }
}

Future<bool> _confirmDeleteSheet(
  BuildContext context, {
  required String title,
  required String message,
}) async {
  final res = await NfMotion.showSmoothSheet<bool>(
    context: context,
    builder: (ctx) {
      final isDark = Theme.of(ctx).brightness == Brightness.dark;
      final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
      return Padding(
        padding: EdgeInsets.fromLTRB(20, 14, 20, MediaQuery.paddingOf(ctx).bottom + 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 42,
                height: 4.5,
                decoration: BoxDecoration(
                  color: muted.withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                const PosSquircleIcon(icon: Icons.delete_forever_rounded, color: NfColors.danger),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
                      const SizedBox(height: 2),
                      Text(message, style: TextStyle(fontSize: 12.2, color: muted, height: 1.35)),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.pop(ctx, false),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(46),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                    child: const Text('Batal', style: TextStyle(fontWeight: FontWeight.w800)),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: PosGradientButton(
                    label: 'Ya, Hapus',
                    icon: Icons.delete_outline_rounded,
                    colors: const [Color(0xFFDC2626), Color(0xFFB91C1C)],
                    height: 46,
                    onTap: () => Navigator.pop(ctx, true),
                  ),
                ),
              ],
            ),
          ],
        ),
      );
    },
  );
  return res == true;
}

class _SheetTopHandle extends StatelessWidget {
  const _SheetTopHandle({required this.muted});
  final Color muted;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        width: 44,
        height: 4.5,
        margin: const EdgeInsets.only(bottom: 14),
        decoration: BoxDecoration(
          color: muted.withValues(alpha: 0.35),
          borderRadius: BorderRadius.circular(99),
        ),
      ),
    );
  }
}

class _MiniSummaryBox extends StatelessWidget {
  const _MiniSummaryBox({
    required this.label,
    required this.value,
    required this.color,
    required this.icon,
  });

  final String label;
  final String value;
  final Color color;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 10),
        decoration: BoxDecoration(
          color: color.withValues(alpha: isDark ? 0.16 : 0.08),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: color.withValues(alpha: isDark ? 0.28 : 0.16)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 14, color: color),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: muted),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: color),
            ),
          ],
        ),
      ),
    );
  }
}

class _LabeledActionChip extends StatelessWidget {
  const _LabeledActionChip({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return NfPressScale(
      scale: 0.96,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
        decoration: BoxDecoration(
          color: color.withValues(alpha: isDark ? 0.20 : 0.10),
          borderRadius: BorderRadius.circular(11),
          border: Border.all(color: color.withValues(alpha: 0.28)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15, color: color),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(fontSize: 11.6, fontWeight: FontWeight.w800, color: color),
            ),
          ],
        ),
      ),
    );
  }
}

// ============================================================================
// 1. CRM MEMBER & RESET PIN MEMBER (MODERN, LEGA & MUDAH DIBACA)
// ============================================================================
class PosMembersSheet extends StatefulWidget {
  const PosMembersSheet({super.key, required this.vm});
  final PosViewModel vm;

  static Future<void> show(BuildContext context, {required PosViewModel vm}) =>
      NfMotion.showSmoothSheet<void>(
        context: context,
        builder: (_) => PosMembersSheet(vm: vm),
      );

  @override
  State<PosMembersSheet> createState() => _PosMembersSheetState();
}

class _PosMembersSheetState extends State<PosMembersSheet> {
  String _search = '';
  String _filter = 'ALL'; // ALL | MEMBER | GUEST

  Future<void> _openForm([PosMember? existing]) async {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final phoneCtrl = TextEditingController(text: existing?.phone ?? '');
    final emailCtrl = TextEditingController(text: existing?.email ?? '');
    var tier = existing?.tier.isNotEmpty == true ? existing!.tier : 'Fresh';
    var saving = false;

    await NfMotion.showSmoothSheet<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) {
          final isDark = Theme.of(ctx).brightness == Brightness.dark;
          final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
          final bottomInset = MediaQuery.viewInsetsOf(ctx).bottom;
          final bottomPad = MediaQuery.paddingOf(ctx).bottom;

          return SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(20, 14, 20, bottomInset + bottomPad + 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _SheetTopHandle(muted: muted),
                Row(
                  children: [
                    PosSquircleIcon(
                      icon: existing == null ? Icons.person_add_alt_1_rounded : Icons.edit_rounded,
                      color: _tierColor(tier),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            existing == null ? 'Daftarkan Member Baru' : 'Ubah Data Member',
                            style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w900),
                          ),
                          Text(
                            'Otomatis terhubung ke Katalog Customer & poin kasir',
                            style: TextStyle(fontSize: 11.4, color: muted),
                          ),
                        ],
                      ),
                    ),
                    IconButton(onPressed: () => Navigator.pop(ctx), icon: const Icon(Icons.close_rounded)),
                  ],
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: nameCtrl,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(
                    labelText: 'Nama Lengkap Pelanggan *',
                    prefixIcon: Icon(Icons.person_outline_rounded, size: 19),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: phoneCtrl,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(
                    labelText: 'Nomor WhatsApp (08...) *',
                    prefixIcon: Icon(Icons.phone_outlined, size: 19),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: emailCtrl,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(
                    labelText: 'Email (Opsional)',
                    prefixIcon: Icon(Icons.email_outlined, size: 19),
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  'Pilih Level / Tier Member',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: muted),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    for (final t in const ['Fresh', 'Silver', 'Gold', 'VIP']) ...[
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 3),
                          child: NfPressScale(
                            onTap: () => setS(() => tier = t),
                            child: AnimatedContainer(
                              duration: NfMotion.d(NfMotion.fast),
                              padding: const EdgeInsets.symmetric(vertical: 10),
                              decoration: BoxDecoration(
                                color: tier == t
                                    ? _tierColor(t)
                                    : _tierColor(t).withValues(alpha: isDark ? 0.16 : 0.08),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: _tierColor(t).withValues(alpha: tier == t ? 1 : 0.3),
                                ),
                              ),
                              child: Text(
                                t,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 12.2,
                                  fontWeight: FontWeight.w900,
                                  color: tier == t ? Colors.white : _tierColor(t),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                if (existing != null) ...[
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFD97706).withValues(alpha: isDark ? 0.16 : 0.08),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: const Color(0xFFD97706).withValues(alpha: 0.28),
                      ),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.lock_outline_rounded, size: 20, color: Color(0xFFD97706)),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Saldo Poin: ${_fmtInt(existing.points)} Poin',
                                style: const TextStyle(
                                  fontSize: 13.4,
                                  fontWeight: FontWeight.w900,
                                  color: Color(0xFFB45309),
                                ),
                              ),
                              Text(
                                'Poin terhitung otomatis dari transaksi & penukaran hadiah (tidak dapat diubah manual).',
                                style: TextStyle(fontSize: 11, color: muted, height: 1.3),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 18),
                PosGradientButton(
                  label: existing == null ? 'Daftarkan Member' : 'Simpan Perubahan',
                  icon: Icons.check_circle_rounded,
                  colors: const [Color(0xFF0F766E), Color(0xFF15803D)],
                  loading: saving,
                  onTap: () async {
                    if (nameCtrl.text.trim().isEmpty || phoneCtrl.text.trim().isEmpty) {
                      PosToast.show(ctx, 'Nama dan nomor WhatsApp wajib diisi.', isError: true);
                      return;
                    }
                    setS(() => saving = true);
                    try {
                      await widget.vm.saveMemberItem(
                        id: existing?.id,
                        name: nameCtrl.text.trim(),
                        phone: phoneCtrl.text.trim(),
                        email: emailCtrl.text.trim(),
                        tier: tier,
                        points: existing?.points ?? 0,
                      );
                      if (ctx.mounted) Navigator.pop(ctx);
                      if (mounted) PosToast.show(context, 'Data member tersimpan!');
                    } catch (e) {
                      if (ctx.mounted) {
                        setS(() => saving = false);
                        PosToast.show(ctx, '$e'.replaceFirst('Exception: ', ''), isError: true);
                      }
                    }
                  },
                ),
              ],
            ),
          );
        },
      ),
    );
    nameCtrl.dispose();
    phoneCtrl.dispose();
    emailCtrl.dispose();
  }

  Future<void> _resetPin(PosMember m) async {
    final pinCtrl = TextEditingController();
    var saving = false;

    await NfMotion.showSmoothSheet<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) {
          final isDark = Theme.of(ctx).brightness == Brightness.dark;
          final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
          final bottomInset = MediaQuery.viewInsetsOf(ctx).bottom;
          final bottomPad = MediaQuery.paddingOf(ctx).bottom;
          return SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(20, 14, 20, bottomInset + bottomPad + 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _SheetTopHandle(muted: muted),
                Row(
                  children: [
                    const PosSquircleIcon(icon: Icons.key_rounded, color: Color(0xFFD97706)),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Reset PIN Member', style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w900)),
                          Text('${m.name} • ${m.phone}', style: TextStyle(fontSize: 12, color: muted, fontWeight: FontWeight.w700)),
                        ],
                      ),
                    ),
                    IconButton(onPressed: () => Navigator.pop(ctx), icon: const Icon(Icons.close_rounded)),
                  ],
                ),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFD97706).withValues(alpha: isDark ? 0.16 : 0.08),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Text(
                    'Gunakan fitur ini jika pelanggan lupa PIN login aplikasi Customer. Setelah direset, pelanggan dapat langsung masuk dengan PIN baru.',
                    style: TextStyle(fontSize: 11.8, color: muted, height: 1.4),
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: pinCtrl,
                  keyboardType: TextInputType.number,
                  maxLength: 6,
                  style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900, letterSpacing: 4),
                  textAlign: TextAlign.center,
                  decoration: const InputDecoration(
                    labelText: 'Masukkan PIN Baru (4–6 digit angka)',
                    hintText: '123456',
                  ),
                ),
                const SizedBox(height: 12),
                PosGradientButton(
                  label: 'Simpan PIN Baru',
                  icon: Icons.lock_reset_rounded,
                  colors: const [Color(0xFFD97706), Color(0xFFEA580C)],
                  loading: saving,
                  onTap: () async {
                    final pin = pinCtrl.text.trim();
                    if (pin.length < 4) {
                      PosToast.show(ctx, 'PIN minimal 4 digit angka.', isError: true);
                      return;
                    }
                    setS(() => saving = true);
                    try {
                      await widget.vm.resetMemberPin(member: m, newPin: pin);
                      if (ctx.mounted) Navigator.pop(ctx);
                      if (mounted) PosToast.show(context, 'PIN Member ${m.name} berhasil direset!');
                    } catch (e) {
                      if (ctx.mounted) {
                        setS(() => saving = false);
                        PosToast.show(ctx, '$e'.replaceFirst('Exception: ', ''), isError: true);
                      }
                    }
                  },
                ),
              ],
            ),
          );
        },
      ),
    );
    pinCtrl.dispose();
  }

  void _openWhatsApp(String phone, String name) {
    final clean = phoneToWa62(phone);
    if (clean.isEmpty) return;
    final msg = Uri.encodeComponent('Halo Kak $name, terima kasih sudah menjadi pelanggan NutriFresh!');
    nfOpenExternalUrl(context, 'https://wa.me/$clean?text=$msg');
  }

  @override
  Widget build(BuildContext context) {
    final vm = widget.vm;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    const accent = Color(0xFF0F766E);

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.90,
      maxChildSize: 0.96,
      minChildSize: 0.55,
      builder: (_, scrollCtrl) => AnimatedBuilder(
        animation: vm,
        builder: (_, __) {
          final officialCount = vm.members.where((m) => !m.isGuest).length;
          final guestCount = vm.members.length - officialCount;
          final totalPoints = vm.members.fold<int>(0, (s, m) => s + m.points);

          final ql = _search.trim().toLowerCase();
          final shown = vm.members.where((m) {
            if (_filter == 'MEMBER' && m.isGuest) return false;
            if (_filter == 'GUEST' && !m.isGuest) return false;
            if (ql.isNotEmpty &&
                !m.name.toLowerCase().contains(ql) &&
                !m.phone.contains(ql) &&
                !m.memberCode.toLowerCase().contains(ql)) {
              return false;
            }
            return true;
          }).toList();

          return CustomScrollView(
            controller: scrollCtrl,
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(18, 12, 18, 14),
                sliver: SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _SheetTopHandle(muted: muted),
                      Row(
                        children: [
                          const PosSquircleIcon(icon: Icons.card_membership_rounded, color: accent, size: 44, iconSize: 22),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text('Member & Pelanggan', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
                                Text('Kelola poin, level member & bantu reset PIN', style: TextStyle(fontSize: 11.6, color: muted)),
                              ],
                            ),
                          ),
                          NfPressScale(
                            onTap: () => _openForm(),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
                              decoration: BoxDecoration(
                                gradient: const LinearGradient(colors: [Color(0xFF0F766E), Color(0xFF15803D)]),
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.person_add_alt_1_rounded, color: Colors.white, size: 16),
                                  SizedBox(width: 5),
                                  Text('Baru', style: TextStyle(color: Colors.white, fontSize: 12.2, fontWeight: FontWeight.w900)),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          _MiniSummaryBox(
                            label: 'Member Resmi',
                            value: '$officialCount',
                            color: const Color(0xFF0F766E),
                            icon: Icons.verified_rounded,
                          ),
                          const SizedBox(width: 8),
                          _MiniSummaryBox(
                            label: 'Tamu',
                            value: '$guestCount',
                            color: const Color(0xFF0284C7),
                            icon: Icons.person_outline_rounded,
                          ),
                          const SizedBox(width: 8),
                          _MiniSummaryBox(
                            label: 'Total Poin',
                            value: _fmtInt(totalPoints),
                            color: const Color(0xFFD97706),
                            icon: Icons.stars_rounded,
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        onChanged: (v) => setState(() => _search = v),
                        decoration: InputDecoration(
                          hintText: 'Cari nama, nomor WA, atau kode member...',
                          prefixIcon: const Icon(Icons.search_rounded, size: 20),
                          filled: true,
                          fillColor: isDark ? NfColors.surfaceDark : const Color(0xFFF3F6F4),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(16),
                            borderSide: BorderSide.none,
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            for (final f in [
                              (id: 'ALL', l: 'Semua (${vm.members.length})'),
                              (id: 'MEMBER', l: 'Member Resmi ($officialCount)'),
                              (id: 'GUEST', l: 'Pelanggan Tamu ($guestCount)'),
                            ]) ...[
                              PosPillChip(
                                label: f.l,
                                selected: _filter == f.id,
                                color: accent,
                                compact: true,
                                onTap: () => setState(() => _filter = f.id),
                              ),
                              const SizedBox(width: 6),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (shown.isEmpty)
                const SliverPadding(
                  padding: EdgeInsets.fromLTRB(18, 0, 18, 30),
                  sliver: SliverToBoxAdapter(
                    child: PosEmptyCard(
                      icon: Icons.people_outline_rounded,
                      title: 'Tidak ada data member yang cocok',
                      subtitle: 'Coba ubah kata kunci pencarian atau tambah member baru.',
                      color: accent,
                    ),
                  ),
                )
              else
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(18, 0, 18, 30),
                  sliver: SliverList.builder(
                    itemCount: shown.length,
                    itemBuilder: (_, idx) {
                      final m = shown[idx];
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: _MemberModernCard(
                          member: m,
                          canStoreMgmt: vm.canStoreMgmt,
                          onChatWa: () => _openWhatsApp(m.phone, m.name),
                          onEdit: () => _openForm(m),
                          onResetPin: () => _resetPin(m),
                        ),
                      );
                    },
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _MemberModernCard extends StatelessWidget {
  const _MemberModernCard({
    required this.member,
    required this.canStoreMgmt,
    required this.onChatWa,
    required this.onEdit,
    required this.onResetPin,
  });

  final PosMember member;
  final bool canStoreMgmt;
  final VoidCallback onChatWa;
  final VoidCallback onEdit;
  final VoidCallback onResetPin;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    final tColor = member.isGuest ? const Color(0xFF64748B) : _tierColor(member.tier);
    final initial = member.name.trim().isNotEmpty ? member.name.trim()[0].toUpperCase() : '?';

    return PosCard(
      padding: const EdgeInsets.all(14),
      radius: 20,
      borderColor: tColor.withValues(alpha: isDark ? 0.25 : 0.16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [tColor, tColor.withValues(alpha: 0.72)],
                  ),
                  borderRadius: BorderRadius.circular(15),
                ),
                alignment: Alignment.center,
                child: Text(
                  initial,
                  style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w900),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      member.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w900),
                    ),
                    const SizedBox(height: 2),
                    Row(
                      children: [
                        Icon(Icons.phone_rounded, size: 12.5, color: muted),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            member.phone.isNotEmpty ? member.phone : 'Tanpa nomor',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 12, color: muted, fontWeight: FontWeight.w700),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: (member.isGuest ? muted : const Color(0xFFD97706))
                      .withValues(alpha: isDark ? 0.22 : 0.12),
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      member.isGuest ? Icons.person_outline_rounded : Icons.stars_rounded,
                      size: 14,
                      color: member.isGuest ? muted : const Color(0xFFD97706),
                    ),
                    const SizedBox(width: 4),
                    Text(
                      member.isGuest ? 'TAMU' : '${_fmtInt(member.points)} Poin',
                      style: TextStyle(
                        fontSize: 11.4,
                        fontWeight: FontWeight.w900,
                        color: member.isGuest ? muted : const Color(0xFFB45309),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 11),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
            decoration: BoxDecoration(
              color: isDark ? Colors.white.withValues(alpha: 0.04) : const Color(0xFFF6F8F7),
              borderRadius: BorderRadius.circular(13),
            ),
            child: Row(
              children: [
                PosStatusBadge(
                  label: member.isGuest ? 'Pelanggan Tamu' : 'Tier ${member.tier}',
                  color: tColor,
                  compact: true,
                ),
                const SizedBox(width: 10),
                Icon(Icons.shopping_bag_outlined, size: 14, color: muted),
                const SizedBox(width: 4),
                Text(
                  '${member.visits}x belanja',
                  style: TextStyle(fontSize: 11.6, fontWeight: FontWeight.w700, color: muted),
                ),
                const Spacer(),
                Text(
                  formatShortRupiah(member.totalSpend),
                  style: const TextStyle(
                    fontSize: 12.6,
                    fontWeight: FontWeight.w900,
                    color: Color(0xFF0F766E),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              if (member.phone.isNotEmpty)
                _LabeledActionChip(
                  icon: Icons.chat_rounded,
                  label: 'Chat WA',
                  color: const Color(0xFF15803D),
                  onTap: onChatWa,
                ),
              if (canStoreMgmt)
                _LabeledActionChip(
                  icon: Icons.edit_rounded,
                  label: 'Edit',
                  color: const Color(0xFF0F766E),
                  onTap: onEdit,
                ),
              if (canStoreMgmt && !member.isGuest)
                _LabeledActionChip(
                  icon: Icons.key_rounded,
                  label: 'Reset PIN',
                  color: const Color(0xFFD97706),
                  onTap: onResetPin,
                ),
            ],
          ),
        ],
      ),
    );
  }
}

// ============================================================================
// 2. MITRA RESELLER (LEGA, CARI CEPAT, CHAT WA & FORM SMOOTH SHEET)
// ============================================================================
class PosResellersSheet extends StatefulWidget {
  const PosResellersSheet({super.key, required this.vm});
  final PosViewModel vm;

  static Future<void> show(BuildContext context, {required PosViewModel vm}) =>
      NfMotion.showSmoothSheet<void>(
        context: context,
        builder: (_) => PosResellersSheet(vm: vm),
      );

  @override
  State<PosResellersSheet> createState() => _PosResellersSheetState();
}

class _PosResellersSheetState extends State<PosResellersSheet> {
  String _search = '';

  Future<void> _openForm([PosReseller? existing]) async {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final shopCtrl = TextEditingController(text: existing?.shopName ?? '');
    final phoneCtrl = TextEditingController(text: existing?.phone ?? '');
    final addrCtrl = TextEditingController(text: existing?.address ?? '');
    var status = existing?.status == 'Non-Aktif' ? 'Non-Aktif' : 'Aktif';
    var saving = false;

    await NfMotion.showSmoothSheet<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) {
          final isDark = Theme.of(ctx).brightness == Brightness.dark;
          final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
          final bottomInset = MediaQuery.viewInsetsOf(ctx).bottom;
          final bottomPad = MediaQuery.paddingOf(ctx).bottom;
          return SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(20, 14, 20, bottomInset + bottomPad + 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _SheetTopHandle(muted: muted),
                Row(
                  children: [
                    const PosSquircleIcon(icon: Icons.storefront_rounded, color: Color(0xFF7C3AED)),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            existing == null ? 'Tambah Mitra Reseller' : 'Ubah Mitra Reseller',
                            style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w900),
                          ),
                          Text('Otomatis dapat harga Reseller saat dipilih di Kasir', style: TextStyle(fontSize: 11.4, color: muted)),
                        ],
                      ),
                    ),
                    IconButton(onPressed: () => Navigator.pop(ctx), icon: const Icon(Icons.close_rounded)),
                  ],
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: nameCtrl,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(
                    labelText: 'Nama Reseller *',
                    prefixIcon: Icon(Icons.person_outline_rounded, size: 19),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: shopCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Nama Toko / Lapak',
                    prefixIcon: Icon(Icons.store_outlined, size: 19),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: phoneCtrl,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(
                    labelText: 'Nomor WhatsApp',
                    prefixIcon: Icon(Icons.phone_outlined, size: 19),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: addrCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Alamat',
                    prefixIcon: Icon(Icons.location_on_outlined, size: 19),
                  ),
                ),
                const SizedBox(height: 14),
                Text('Status Kemitraan', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: muted)),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: PosPillChip(
                        label: 'Aktif',
                        icon: Icons.check_circle_outline_rounded,
                        selected: status == 'Aktif',
                        color: const Color(0xFF15803D),
                        onTap: () => setS(() => status = 'Aktif'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: PosPillChip(
                        label: 'Non-Aktif',
                        icon: Icons.pause_circle_outline_rounded,
                        selected: status == 'Non-Aktif',
                        color: NfColors.danger,
                        onTap: () => setS(() => status = 'Non-Aktif'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                PosGradientButton(
                  label: existing == null ? 'Simpan Mitra Reseller' : 'Simpan Perubahan',
                  icon: Icons.check_circle_rounded,
                  colors: const [Color(0xFF7C3AED), Color(0xFF5B21B6)],
                  loading: saving,
                  onTap: () async {
                    if (nameCtrl.text.trim().isEmpty) {
                      PosToast.show(ctx, 'Nama reseller wajib diisi.', isError: true);
                      return;
                    }
                    setS(() => saving = true);
                    try {
                      await widget.vm.saveResellerItem(
                        id: existing?.id,
                        name: nameCtrl.text.trim(),
                        shopName: shopCtrl.text.trim(),
                        phone: phoneCtrl.text.trim(),
                        address: addrCtrl.text.trim(),
                        status: status,
                      );
                      if (ctx.mounted) Navigator.pop(ctx);
                      if (mounted) PosToast.show(context, 'Data reseller tersimpan!');
                    } catch (e) {
                      if (ctx.mounted) {
                        setS(() => saving = false);
                        PosToast.show(ctx, '$e'.replaceFirst('Exception: ', ''), isError: true);
                      }
                    }
                  },
                ),
              ],
            ),
          );
        },
      ),
    );
    nameCtrl.dispose();
    shopCtrl.dispose();
    phoneCtrl.dispose();
    addrCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final vm = widget.vm;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    const accent = Color(0xFF7C3AED);

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.86,
      maxChildSize: 0.95,
      minChildSize: 0.50,
      builder: (_, scrollCtrl) => AnimatedBuilder(
        animation: vm,
        builder: (_, __) {
          final ql = _search.trim().toLowerCase();
          final shown = vm.resellers.where((r) {
            if (ql.isEmpty) return true;
            return r.name.toLowerCase().contains(ql) ||
                r.shopName.toLowerCase().contains(ql) ||
                r.phone.contains(ql);
          }).toList();
          final activeCount = vm.resellers.where((r) => r.status != 'Non-Aktif').length;
          final totalSpend = vm.resellers.fold<int>(0, (s, r) => s + r.totalSpend);

          return ListView(
            controller: scrollCtrl,
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 30),
            children: [
              _SheetTopHandle(muted: muted),
              Row(
                children: [
                  const PosSquircleIcon(icon: Icons.storefront_rounded, color: accent, size: 44, iconSize: 22),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Mitra Reseller', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
                        Text('Otomatis dapat harga Reseller di layar Kasir', style: TextStyle(fontSize: 11.6, color: muted)),
                      ],
                    ),
                  ),
                  if (vm.canStoreMgmt)
                    NfPressScale(
                      onTap: () => _openForm(),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(colors: [Color(0xFF7C3AED), Color(0xFF6D28D9)]),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.add_rounded, color: Colors.white, size: 17),
                            SizedBox(width: 4),
                            Text('Tambah', style: TextStyle(color: Colors.white, fontSize: 12.2, fontWeight: FontWeight.w900)),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  _MiniSummaryBox(
                    label: 'Reseller Aktif',
                    value: '$activeCount',
                    color: accent,
                    icon: Icons.verified_rounded,
                  ),
                  const SizedBox(width: 8),
                  _MiniSummaryBox(
                    label: 'Total Belanja',
                    value: formatShortRupiah(totalSpend),
                    color: const Color(0xFF0F766E),
                    icon: Icons.payments_rounded,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                onChanged: (v) => setState(() => _search = v),
                decoration: InputDecoration(
                  hintText: 'Cari nama reseller, toko, atau nomor WA...',
                  prefixIcon: const Icon(Icons.search_rounded, size: 20),
                  filled: true,
                  fillColor: isDark ? NfColors.surfaceDark : const Color(0xFFF3F6F4),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
              const SizedBox(height: 14),
              if (shown.isEmpty)
                const PosEmptyCard(
                  icon: Icons.storefront_outlined,
                  title: 'Belum ada mitra reseller ditemukan',
                  subtitle: 'Tambahkan agen/lapak buah agar harga reseller otomatis diterapkan di Kasir.',
                  color: accent,
                )
              else
                for (final r in shown)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: PosCard(
                      padding: const EdgeInsets.all(14),
                      radius: 20,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const PosSquircleIcon(icon: Icons.store_mall_directory_rounded, color: accent),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(r.displayLabel, style: const TextStyle(fontSize: 14.4, fontWeight: FontWeight.w900)),
                                    if (r.phone.isNotEmpty)
                                      Text(r.phone, style: TextStyle(fontSize: 12, color: muted, fontWeight: FontWeight.w700)),
                                  ],
                                ),
                              ),
                              PosStatusBadge(
                                label: r.status,
                                color: r.status == 'Non-Aktif' ? NfColors.danger : const Color(0xFF15803D),
                                compact: true,
                              ),
                            ],
                          ),
                          if (r.address.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            Text(r.address, style: TextStyle(fontSize: 11.6, color: muted)),
                          ],
                          const SizedBox(height: 10),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
                            decoration: BoxDecoration(
                              color: isDark ? Colors.white.withValues(alpha: 0.04) : const Color(0xFFF6F5FA),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Row(
                              children: [
                                Text(
                                  '${r.totalOrders} transaksi',
                                  style: TextStyle(fontSize: 11.8, fontWeight: FontWeight.w700, color: muted),
                                ),
                                const Spacer(),
                                Text(
                                  formatRupiah(r.totalSpend),
                                  style: const TextStyle(fontSize: 12.8, fontWeight: FontWeight.w900, color: accent),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 8,
                            children: [
                              if (r.phone.isNotEmpty)
                                _LabeledActionChip(
                                  icon: Icons.chat_rounded,
                                  label: 'Chat WA',
                                  color: const Color(0xFF15803D),
                                  onTap: () {
                                    final clean = phoneToWa62(r.phone);
                                    if (clean.isNotEmpty) {
                                      nfOpenExternalUrl(context, 'https://wa.me/$clean');
                                    }
                                  },
                                ),
                              if (vm.canStoreMgmt)
                                _LabeledActionChip(
                                  icon: Icons.edit_rounded,
                                  label: 'Edit',
                                  color: accent,
                                  onTap: () => _openForm(r),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
            ],
          );
        },
      ),
    );
  }
}

// ============================================================================
// 3. VOUCHER PROMO MANUAL & HADIAH TUKAR POIN (KARTU KUPON MODERN + LIVE PREVIEW)
// ============================================================================
class PosPromoVouchersSheet extends StatefulWidget {
  const PosPromoVouchersSheet({super.key, required this.vm});
  final PosViewModel vm;

  static Future<void> show(BuildContext context, {required PosViewModel vm}) =>
      NfMotion.showSmoothSheet<void>(
        context: context,
        builder: (_) => PosPromoVouchersSheet(vm: vm),
      );

  @override
  State<PosPromoVouchersSheet> createState() => _PosPromoVouchersSheetState();
}

class _PosPromoVouchersSheetState extends State<PosPromoVouchersSheet> {
  int _tab = 0; // 0 = Kode Voucher Promo, 1 = Hadiah Tukar Poin

  Future<void> _openVoucherForm([PosPromoCode? existing]) async {
    final codeCtrl = TextEditingController(text: existing?.code ?? '');
    final titleCtrl = TextEditingController(text: existing?.title ?? '');
    final discCtrl = TextEditingController(
      text: formatIntThousands(existing != null ? existing.discountRp : 10000),
    );
    final minCtrl = TextEditingController(
      text: formatIntThousands(existing != null ? existing.minSpend : 50000),
    );
    final maxCtrl = TextEditingController(text: existing != null ? '${existing.maxUses}' : '100');
    DateTime? expiresDate = (existing != null && existing.expiresAt.trim().isNotEmpty)
        ? DateTime.tryParse(existing.expiresAt.trim())
        : null;
    var saving = false;

    await NfMotion.showSmoothSheet<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) {
          final isDark = Theme.of(ctx).brightness == Brightness.dark;
          final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
          final bottomInset = MediaQuery.viewInsetsOf(ctx).bottom;
          final bottomPad = MediaQuery.paddingOf(ctx).bottom;
          final previewCode = codeCtrl.text.trim().isEmpty ? 'SEGAR10' : codeCtrl.text.trim().toUpperCase();
          final previewTitle = titleCtrl.text.trim().isEmpty ? 'Diskon Buah Segar' : titleCtrl.text.trim();
          final previewDisc = parseFormattedInt(discCtrl.text, 10000);
          final previewMin = parseFormattedInt(minCtrl.text);

          return SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(20, 14, 20, bottomInset + bottomPad + 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _SheetTopHandle(muted: muted),
                Row(
                  children: [
                    const PosSquircleIcon(icon: Icons.confirmation_number_rounded, color: Color(0xFFDB2777)),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            existing == null ? 'Buat Kode Voucher Baru' : 'Ubah Kode Voucher',
                            style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w900),
                          ),
                          Text('Bisa dipakai langsung di checkout Customer & Kasir', style: TextStyle(fontSize: 11.4, color: muted)),
                        ],
                      ),
                    ),
                    IconButton(onPressed: () => Navigator.pop(ctx), icon: const Icon(Icons.close_rounded)),
                  ],
                ),
                const SizedBox(height: 14),
                // Live Preview Kupon
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFFBE185D), Color(0xFFDB2777), Color(0xFFF43F5E)],
                    ),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.22),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                previewCode,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: 1.2,
                                ),
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              previewTitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w900),
                            ),
                            Text(
                              '${previewMin > 0 ? 'Min. belanja ${formatRupiah(previewMin)}' : 'Tanpa minimal belanja'}${expiresDate != null ? ' • s/d ${formatShortDateId(expiresDate!)}' : ''}',
                              style: TextStyle(color: Colors.white.withValues(alpha: 0.85), fontSize: 11),
                            ),
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Column(
                          children: [
                            const Text('POTONGAN', style: TextStyle(fontSize: 9, fontWeight: FontWeight.w900, color: Color(0xFFBE185D))),
                            Text(
                              formatShortRupiah(previewDisc),
                              style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w900, color: Color(0xFFBE185D)),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: codeCtrl,
                  textCapitalization: TextCapitalization.characters,
                  onChanged: (_) => setS(() {}),
                  decoration: const InputDecoration(
                    labelText: 'Kode Voucher *',
                    hintText: 'Contoh: SEGAR10 / RAMADHAN',
                    prefixIcon: Icon(Icons.tag_rounded, size: 19),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: titleCtrl,
                  onChanged: (_) => setS(() {}),
                  decoration: const InputDecoration(
                    labelText: 'Nama Promo',
                    hintText: 'Diskon Buah Segar 10rb',
                    prefixIcon: Icon(Icons.local_offer_outlined, size: 19),
                  ),
                ),
                const SizedBox(height: 12),
                Text('Pilih Cepat Nominal Potongan:', style: TextStyle(fontSize: 11.8, fontWeight: FontWeight.w800, color: muted)),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final amt in const [5000, 10000, 15000, 25000, 50000])
                      PosPillChip(
                        label: formatShortRupiah(amt),
                        selected: parseFormattedInt(discCtrl.text) == amt,
                        color: const Color(0xFFDB2777),
                        compact: true,
                        onTap: () => setS(() => discCtrl.text = formatIntThousands(amt)),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: discCtrl,
                  keyboardType: TextInputType.number,
                  inputFormatters: [NfThousandsInputFormatter()],
                  onChanged: (_) => setS(() {}),
                  decoration: const InputDecoration(labelText: 'Nominal Potongan (Rp) *', prefixText: 'Rp '),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: minCtrl,
                        keyboardType: TextInputType.number,
                        inputFormatters: [NfThousandsInputFormatter()],
                        onChanged: (_) => setS(() {}),
                        decoration: const InputDecoration(labelText: 'Min. Belanja', prefixText: 'Rp '),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: maxCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'Kuota (0 = Bebas)'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          final now = DateTime.now();
                          final picked = await showDatePicker(
                            context: ctx,
                            initialDate: expiresDate ?? now.add(const Duration(days: 14)),
                            firstDate: now,
                            lastDate: now.add(const Duration(days: 730)),
                          );
                          if (picked != null) setS(() => expiresDate = picked);
                        },
                        icon: const Icon(Icons.event_rounded, size: 17),
                        label: Text(
                          expiresDate == null
                              ? 'Masa Berlaku: Tanpa Batas'
                              : 'Berlaku s/d: ${formatShortDateId(expiresDate!)}',
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
                        ),
                      ),
                    ),
                    if (expiresDate != null) ...[
                      const SizedBox(width: 6),
                      IconButton(
                        tooltip: 'Hapus tanggal kadaluwarsa',
                        onPressed: () => setS(() => expiresDate = null),
                        icon: const Icon(Icons.close_rounded, color: NfColors.danger),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 18),
                PosGradientButton(
                  label: existing == null ? 'Aktifkan Kode Voucher' : 'Simpan Perubahan',
                  icon: Icons.check_circle_rounded,
                  colors: const [Color(0xFFDB2777), Color(0xFFBE185D)],
                  loading: saving,
                  onTap: () async {
                    final discVal = parseFormattedInt(discCtrl.text);
                    if (codeCtrl.text.trim().isEmpty || discVal <= 0) {
                      PosToast.show(ctx, 'Kode voucher & nominal potongan wajib diisi.', isError: true);
                      return;
                    }
                    setS(() => saving = true);
                    try {
                      final expIso = expiresDate != null
                          ? DateTime(expiresDate!.year, expiresDate!.month, expiresDate!.day, 23, 59, 59)
                              .toUtc()
                              .toIso8601String()
                          : null;
                      await widget.vm.savePromoCodeItem(
                        id: existing?.id ?? '',
                        code: codeCtrl.text.trim(),
                        title: titleCtrl.text.trim().isEmpty
                            ? 'Promo ${codeCtrl.text.trim().toUpperCase()}'
                            : titleCtrl.text.trim(),
                        discountRp: discVal,
                        minSpend: parseFormattedInt(minCtrl.text),
                        maxUses: parseFormattedInt(maxCtrl.text),
                        expiresAt: expIso,
                        active: existing?.active ?? true,
                      );
                      if (ctx.mounted) Navigator.pop(ctx);
                      if (mounted) PosToast.show(context, 'Kode voucher promo tersimpan!');
                    } catch (e) {
                      if (ctx.mounted) {
                        setS(() => saving = false);
                        PosToast.show(ctx, '$e'.replaceFirst('Exception: ', ''), isError: true);
                      }
                    }
                  },
                ),
              ],
            ),
          );
        },
      ),
    );
    codeCtrl.dispose();
    titleCtrl.dispose();
    discCtrl.dispose();
    minCtrl.dispose();
    maxCtrl.dispose();
  }

  Future<void> _openRewardForm([PosPointReward? existing]) async {
    final titleCtrl = TextEditingController(text: existing?.title ?? '');
    final descCtrl = TextEditingController(text: existing?.description ?? '');
    final ptsCtrl = TextEditingController(text: '${existing?.pointsCost ?? 100}');
    final discCtrl = TextEditingController(
      text: formatIntThousands(existing?.discountRp ?? 10000),
    );
    final minCtrl = TextEditingController(
      text: formatIntThousands(existing?.minSpend ?? 0),
    );
    final daysCtrl = TextEditingController(text: '${existing?.validDays ?? 30}');
    var rewardType = existing?.rewardType == 'free_product' ? 'free_product' : 'voucher_rp';
    PosProduct? pickedProduct = (existing != null && existing.productId.isNotEmpty)
        ? firstOrNullOf(widget.vm.products.where((p) => p.id == existing.productId))
        : null;
    var productId = existing?.productId ?? '';
    var productName = existing?.productName ?? '';
    var saving = false;

    await NfMotion.showSmoothSheet<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) {
          final isDark = Theme.of(ctx).brightness == Brightness.dark;
          final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
          final bottomInset = MediaQuery.viewInsetsOf(ctx).bottom;
          final bottomPad = MediaQuery.paddingOf(ctx).bottom;
          return SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(20, 14, 20, bottomInset + bottomPad + 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _SheetTopHandle(muted: muted),
                Row(
                  children: [
                    const PosSquircleIcon(icon: Icons.redeem_rounded, color: Color(0xFFD97706)),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            existing == null ? 'Tambah Hadiah Tukar Poin' : 'Ubah Hadiah Poin',
                            style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w900),
                          ),
                          Text('Tampil di menu Tukar Poin pada aplikasi Pelanggan', style: TextStyle(fontSize: 11.4, color: muted)),
                        ],
                      ),
                    ),
                    IconButton(onPressed: () => Navigator.pop(ctx), icon: const Icon(Icons.close_rounded)),
                  ],
                ),
                const SizedBox(height: 12),
                // Tipe Hadiah: Potongan Rupiah vs Gratis Produk/Buah
                Row(
                  children: [
                    Expanded(
                      child: PosPillChip(
                        label: 'Voucher Potongan Rp',
                        icon: Icons.confirmation_number_rounded,
                        selected: rewardType == 'voucher_rp',
                        color: const Color(0xFFD97706),
                        compact: true,
                        onTap: () => setS(() => rewardType = 'voucher_rp'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: PosPillChip(
                        label: 'Gratis Produk/Buah',
                        icon: Icons.card_giftcard_rounded,
                        selected: rewardType == 'free_product',
                        color: const Color(0xFF15803D),
                        compact: true,
                        onTap: () => setS(() => rewardType = 'free_product'),
                      ),
                    ),
                  ],
                ),
                if (rewardType == 'free_product') ...[
                  const SizedBox(height: 10),
                  PosProductPickerTrigger(
                    selected: pickedProduct,
                    placeholder: productName.isNotEmpty ? productName : 'Pilih buah/produk gratis hadiah...',
                    accent: const Color(0xFF15803D),
                    onTap: () async {
                      final p = await PosProductPickerSheet.show(
                        ctx,
                        products: widget.vm.products.where((e) => e.active && !e.isHiddenInternal).toList(),
                        selected: pickedProduct,
                        title: 'Pilih Buah / Produk Hadiah',
                        accent: const Color(0xFF15803D),
                      );
                      if (p != null) {
                        setS(() {
                          pickedProduct = p;
                          productId = p.id;
                          productName = p.name;
                          if (titleCtrl.text.trim().isEmpty) {
                            titleCtrl.text = 'Gratis ${p.name}';
                          }
                        });
                      }
                    },
                  ),
                ],
                const SizedBox(height: 12),
                TextField(
                  controller: titleCtrl,
                  decoration: InputDecoration(
                    labelText: 'Nama Hadiah *',
                    hintText: rewardType == 'free_product'
                        ? 'Gratis Jus Jeruk Segar / 1 Pack Buah Potong'
                        : 'Voucher Belanja Rp 10.000',
                    prefixIcon: const Icon(Icons.card_giftcard_rounded, size: 19),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: descCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Keterangan Singkat (Opsional)',
                    hintText: 'Tunjukkan kupon saat bayar di kasir / checkout online',
                    prefixIcon: Icon(Icons.notes_rounded, size: 19),
                  ),
                ),
                const SizedBox(height: 12),
                Text('Pilih Cepat Biaya Poin:', style: TextStyle(fontSize: 11.8, fontWeight: FontWeight.w800, color: muted)),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final pt in const [50, 100, 200, 500, 1000])
                      PosPillChip(
                        label: '$pt Poin',
                        selected: parseFormattedInt(ptsCtrl.text) == pt,
                        color: const Color(0xFFD97706),
                        compact: true,
                        onTap: () => setS(() => ptsCtrl.text = '$pt'),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: ptsCtrl,
                        keyboardType: TextInputType.number,
                        onChanged: (_) => setS(() {}),
                        decoration: const InputDecoration(labelText: 'Biaya Poin *', suffixText: 'Poin'),
                      ),
                    ),
                    if (rewardType == 'voucher_rp') ...[
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: discCtrl,
                          keyboardType: TextInputType.number,
                          inputFormatters: [NfThousandsInputFormatter()],
                          decoration: const InputDecoration(labelText: 'Nilai Voucher', prefixText: 'Rp '),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: minCtrl,
                        keyboardType: TextInputType.number,
                        inputFormatters: [NfThousandsInputFormatter()],
                        decoration: const InputDecoration(labelText: 'Min. Belanja', prefixText: 'Rp '),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: daysCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'Masa Aktif', suffixText: 'Hari'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                PosGradientButton(
                  label: existing == null ? 'Simpan Hadiah Poin' : 'Simpan Perubahan',
                  icon: Icons.check_circle_rounded,
                  colors: const [Color(0xFFD97706), Color(0xFFEA580C)],
                  loading: saving,
                  onTap: () async {
                    if (titleCtrl.text.trim().isEmpty) {
                      PosToast.show(ctx, 'Nama hadiah wajib diisi.', isError: true);
                      return;
                    }
                    if (rewardType == 'free_product' && productId.isEmpty) {
                      PosToast.show(ctx, 'Pilih buah/produk gratis terlebih dahulu.', isWarning: true);
                      return;
                    }
                    setS(() => saving = true);
                    try {
                      await widget.vm.savePointRewardItem(
                        id: existing?.id,
                        title: titleCtrl.text.trim(),
                        description: descCtrl.text.trim(),
                        rewardType: rewardType,
                        pointsCost: parseFormattedInt(ptsCtrl.text, 100),
                        discountRp: rewardType == 'voucher_rp' ? parseFormattedInt(discCtrl.text) : 0,
                        productId: rewardType == 'free_product' ? productId : '',
                        productName: rewardType == 'free_product' ? productName : '',
                        minSpend: parseFormattedInt(minCtrl.text),
                        validDays: parseFormattedInt(daysCtrl.text, 30),
                      );
                      if (ctx.mounted) Navigator.pop(ctx);
                      if (mounted) PosToast.show(context, 'Hadiah tukar poin tersimpan!');
                    } catch (e) {
                      if (ctx.mounted) {
                        setS(() => saving = false);
                        PosToast.show(ctx, '$e'.replaceFirst('Exception: ', ''), isError: true);
                      }
                    }
                  },
                ),
              ],
            ),
          );
        },
      ),
    );
    titleCtrl.dispose();
    descCtrl.dispose();
    ptsCtrl.dispose();
    discCtrl.dispose();
    minCtrl.dispose();
    daysCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final vm = widget.vm;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    const accent = Color(0xFFDB2777);
    const gold = Color(0xFFD97706);

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.88,
      maxChildSize: 0.96,
      minChildSize: 0.55,
      builder: (_, scrollCtrl) => AnimatedBuilder(
        animation: vm,
        builder: (_, __) => ListView(
          controller: scrollCtrl,
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 30),
          children: [
            _SheetTopHandle(muted: muted),
            Row(
              children: [
                PosSquircleIcon(
                  icon: _tab == 0 ? Icons.confirmation_number_rounded : Icons.redeem_rounded,
                  color: _tab == 0 ? accent : gold,
                  size: 44,
                  iconSize: 22,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Voucher & Hadiah Poin', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
                      Text('Langsung aktif di Aplikasi Customer & Kasir POS', style: TextStyle(fontSize: 11.6, color: muted)),
                    ],
                  ),
                ),
                if (vm.canStoreMgmt)
                  NfPressScale(
                    onTap: () => _tab == 0 ? _openVoucherForm() : _openRewardForm(),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: _tab == 0
                              ? const [accent, Color(0xFFBE185D)]
                              : const [gold, Color(0xFFEA580C)],
                        ),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.add_rounded, color: Colors.white, size: 17),
                          SizedBox(width: 4),
                          Text('Buat', style: TextStyle(color: Colors.white, fontSize: 12.2, fontWeight: FontWeight.w900)),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            // Modern Segmented Switcher
            Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: isDark ? Colors.white.withValues(alpha: 0.06) : const Color(0xFFF1F5F3),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: _SegmentPill(
                      label: 'Kode Voucher (${vm.promoCodes.length})',
                      icon: Icons.confirmation_number_rounded,
                      active: _tab == 0,
                      color: accent,
                      onTap: () => setState(() => _tab = 0),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: _SegmentPill(
                      label: 'Hadiah Poin (${vm.pointRewards.length})',
                      icon: Icons.stars_rounded,
                      active: _tab == 1,
                      color: gold,
                      onTap: () => setState(() => _tab = 1),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            if (_tab == 0) ...[
              if (vm.promoCodes.isEmpty)
                const PosEmptyCard(
                  icon: Icons.confirmation_number_outlined,
                  title: 'Belum ada kode voucher promo',
                  subtitle: 'Ketuk "+ Buat" untuk membuat kode voucher musiman / event WA.',
                  color: accent,
                )
              else
                for (final v in vm.promoCodes)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: _VoucherTicketCard(
                      voucher: v,
                      canManage: vm.canStoreMgmt,
                      onCopyCode: () {
                        Clipboard.setData(ClipboardData(text: v.code));
                        PosToast.show(context, 'Kode "${v.code}" disalin! Siap ditempel ke WA.');
                      },
                      onToggle: () => vm.togglePromoCode(v),
                      onEdit: () => _openVoucherForm(v),
                      onDelete: () async {
                        final ok = await _confirmDeleteSheet(
                          context,
                          title: 'Hapus Voucher ${v.code}?',
                          message: 'Pelanggan tidak lagi bisa memakai kode voucher ini saat checkout.',
                        );
                        if (ok) await vm.deletePromoCode(v);
                      },
                    ),
                  ),
            ] else ...[
              if (vm.pointRewards.isEmpty)
                const PosEmptyCard(
                  icon: Icons.redeem_outlined,
                  title: 'Belum ada katalog hadiah tukar poin',
                  subtitle: 'Buat hadiah voucher agar pelanggan semangat mengumpulkan poin.',
                  color: gold,
                )
              else
                for (final r in vm.pointRewards)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: PosCard(
                      padding: const EdgeInsets.all(14),
                      radius: 20,
                      tintColor: isDark
                          ? Color.lerp(NfColors.cardDark, gold, 0.15)
                          : Color.lerp(Colors.white, gold, 0.07),
                      borderColor: gold.withValues(alpha: isDark ? 0.32 : 0.24),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
                                decoration: BoxDecoration(
                                  gradient: const LinearGradient(colors: [Color(0xFFD97706), Color(0xFFEA580C)]),
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                child: Column(
                                  children: [
                                    Text(
                                      '${r.pointsCost}',
                                      style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w900, height: 1),
                                    ),
                                    const Text('POIN', style: TextStyle(color: Colors.white70, fontSize: 9, fontWeight: FontWeight.w900)),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(r.title, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w900)),
                                    const SizedBox(height: 3),
                                    Text(
                                      r.rewardType == 'free_product'
                                          ? '🎁 Gratis: ${r.productName.isNotEmpty ? r.productName : r.title} • Berlaku ${r.validDays} hari${r.minSpend > 0 ? ' • Min. ${formatShortRupiah(r.minSpend)}' : ''}'
                                          : 'Diskon ${formatRupiah(r.discountRp)} • Berlaku ${r.validDays} hari${r.minSpend > 0 ? ' • Min. ${formatShortRupiah(r.minSpend)}' : ''}',
                                      style: TextStyle(fontSize: 11.8, color: muted, fontWeight: FontWeight.w600),
                                    ),
                                    if (r.description.isNotEmpty)
                                      Text(
                                        r.description,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(fontSize: 11, color: muted),
                                      ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          if (vm.canStoreMgmt) ...[
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                _LabeledActionChip(
                                  icon: Icons.edit_rounded,
                                  label: 'Edit',
                                  color: gold,
                                  onTap: () => _openRewardForm(r),
                                ),
                                const SizedBox(width: 8),
                                _LabeledActionChip(
                                  icon: Icons.delete_outline_rounded,
                                  label: 'Hapus',
                                  color: NfColors.danger,
                                  onTap: () async {
                                    final ok = await _confirmDeleteSheet(
                                      context,
                                      title: 'Hapus Hadiah Poin?',
                                      message: '"${r.title}" akan dihapus dari katalog tukar poin pelanggan.',
                                    );
                                    if (ok) await vm.deletePointReward(r.id);
                                  },
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
            ],
          ],
        ),
      ),
    );
  }
}

class _SegmentPill extends StatelessWidget {
  const _SegmentPill({
    required this.label,
    required this.icon,
    required this.active,
    required this.color,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool active;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    return NfPressScale(
      onTap: onTap,
      child: AnimatedContainer(
        duration: NfMotion.d(NfMotion.fast),
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
        decoration: BoxDecoration(
          color: active ? (isDark ? color.withValues(alpha: 0.28) : Colors.white) : Colors.transparent,
          borderRadius: BorderRadius.circular(13),
          boxShadow: active && !isDark
              ? [BoxShadow(color: Colors.black.withValues(alpha: 0.06), blurRadius: 8, offset: const Offset(0, 2))]
              : null,
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 15, color: active ? color : muted),
            const SizedBox(width: 5),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12.2,
                  fontWeight: FontWeight.w900,
                  color: active ? color : muted,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _VoucherTicketCard extends StatelessWidget {
  const _VoucherTicketCard({
    required this.voucher,
    required this.canManage,
    required this.onCopyCode,
    required this.onToggle,
    required this.onEdit,
    required this.onDelete,
  });

  final PosPromoCode voucher;
  final bool canManage;
  final VoidCallback onCopyCode;
  final VoidCallback onToggle;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    final tone = voucher.active ? const Color(0xFFDB2777) : const Color(0xFF64748B);
    final progress = voucher.maxUses > 0 ? (voucher.usedCount / voucher.maxUses).clamp(0.0, 1.0) : 0.0;

    return PosCard(
      padding: EdgeInsets.zero,
      radius: 20,
      borderColor: tone.withValues(alpha: isDark ? 0.30 : 0.22),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
            decoration: BoxDecoration(
              color: tone.withValues(alpha: isDark ? 0.16 : 0.08),
              borderRadius: const BorderRadius.vertical(top: Radius.circular(19)),
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: tone,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    voucher.code,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12.4,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 1.0,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        voucher.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w900),
                      ),
                      Text(
                        'Potongan ${formatRupiah(voucher.discountRp)}',
                        style: TextStyle(fontSize: 12.2, fontWeight: FontWeight.w900, color: tone),
                      ),
                    ],
                  ),
                ),
                if (canManage)
                  Switch.adaptive(
                    value: voucher.active,
                    onChanged: (_) => onToggle(),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      voucher.minSpend > 0
                          ? 'Min. belanja ${formatRupiah(voucher.minSpend)}'
                          : 'Tanpa min. belanja',
                      style: TextStyle(fontSize: 11.6, color: muted, fontWeight: FontWeight.w700),
                    ),
                    const Spacer(),
                    Text(
                      'Terpakai ${voucher.usedCount}${voucher.maxUses > 0 ? ' / ${voucher.maxUses}' : 'x'}',
                      style: TextStyle(fontSize: 11.6, color: muted, fontWeight: FontWeight.w800),
                    ),
                  ],
                ),
                if (voucher.expiresAt.trim().isNotEmpty) ...[
                  const SizedBox(height: 5),
                  Row(
                    children: [
                      const Icon(Icons.event_available_rounded, size: 13, color: Color(0xFFD97706)),
                      const SizedBox(width: 4),
                      Text(
                        'Berlaku s/d ${formatShortDateId(asDateTime(voucher.expiresAt))}',
                        style: const TextStyle(fontSize: 11.2, fontWeight: FontWeight.w800, color: Color(0xFFD97706)),
                      ),
                    ],
                  ),
                ],
                if (voucher.maxUses > 0) ...[
                  const SizedBox(height: 6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(99),
                    child: LinearProgressIndicator(
                      value: progress,
                      minHeight: 5.5,
                      backgroundColor: tone.withValues(alpha: 0.14),
                      valueColor: AlwaysStoppedAnimation(tone),
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    _LabeledActionChip(
                      icon: Icons.copy_rounded,
                      label: 'Salin Kode',
                      color: const Color(0xFF0F766E),
                      onTap: onCopyCode,
                    ),
                    if (canManage) ...[
                      _LabeledActionChip(
                        icon: Icons.edit_rounded,
                        label: 'Edit',
                        color: tone,
                        onTap: onEdit,
                      ),
                      _LabeledActionChip(
                        icon: Icons.delete_outline_rounded,
                        label: 'Hapus',
                        color: NfColors.danger,
                        onTap: onDelete,
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ============================================================================
// 4. WA BROADCAST AUTO-SENDER (CHIP VARIABEL 1-KETUK + PREVIEW CHAT WA NYATA)
// ============================================================================
class PosWaBroadcastSheet extends StatefulWidget {
  const PosWaBroadcastSheet({super.key, required this.vm});
  final PosViewModel vm;

  static Future<void> show(BuildContext context, {required PosViewModel vm}) =>
      NfMotion.showSmoothSheet<void>(
        context: context,
        builder: (_) => PosWaBroadcastSheet(vm: vm),
      );

  @override
  State<PosWaBroadcastSheet> createState() => _PosWaBroadcastSheetState();
}

class _PosWaBroadcastSheetState extends State<PosWaBroadcastSheet> {
  final _msgCtrl = TextEditingController(
    text: 'Halo Kak {nama}! Buah segar & promo spesial baru datang di NutriFresh hari ini. Poin Kakak saat ini: {poin} poin. Yuk mampir atau pesan lewat aplikasi NutriFresh!',
  );
  int _modeTab = 0; // 0 = Estafet Manual HP (1-per-1), 1 = Antrean Auto-Sender PC
  int _batchLimit = 100; // 20 | 50 | 100 | 9999
  String _tierFilter = 'ALL'; // ALL | MEMBER_ONLY | GUEST_ONLY
  int _minSpend = 0;
  String _promoImgUrl = '';
  bool _uploadingImg = false;
  bool _sending = false;
  int _relayIdx = 0;
  final Set<String> _relayDoneIds = {};

  @override
  void dispose() {
    _msgCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickPromoPhoto() async {
    try {
      final x = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 1200,
        imageQuality: 82,
      );
      if (x == null) return;
      setState(() => _uploadingImg = true);
      final url = await widget.vm.uploadBroadcastImage(await x.readAsBytes());
      if (mounted) {
        setState(() {
          _promoImgUrl = url;
          _uploadingImg = false;
        });
        PosToast.show(context, 'Foto promo berhasil diunggah!');
      }
    } catch (e) {
      if (mounted) {
        setState(() => _uploadingImg = false);
        PosToast.show(context, 'Gagal unggah foto: $e', isError: true);
      }
    }
  }

  void _insertToken(String token) {
    final text = _msgCtrl.text;
    final sel = _msgCtrl.selection;
    final idx = sel.isValid && sel.start >= 0 ? sel.start : text.length;
    final next = '${text.substring(0, idx)}$token${text.substring(idx)}';
    _msgCtrl.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: idx + token.length),
    );
    setState(() {});
  }

  String _renderForMember(PosMember m) {
    var txt = _msgCtrl.text
        .replaceAll('{nama}', m.name)
        .replaceAll('{poin}', '${m.points}')
        .replaceAll('{tier}', m.tier);
    if (_promoImgUrl.isNotEmpty) {
      txt = '$txt\n\n📸 Flyer Promo: $_promoImgUrl';
    }
    return txt;
  }

  Future<void> _sendNextRelay(List<PosMember> pool) async {
    if (pool.isEmpty) return;
    final safeIdx = _relayIdx.clamp(0, pool.length - 1);
    final m = pool[safeIdx];
    final wa = phoneToWa62(m.phone);
    final msg = _renderForMember(m);
    setState(() {
      _relayDoneIds.add(m.id);
      if (safeIdx + 1 < pool.length) _relayIdx = safeIdx + 1;
    });
    await nfOpenExternalUrl(
      context,
      'https://wa.me/$wa?text=${Uri.encodeComponent(msg)}',
      fallbackError: 'Gagal membuka WhatsApp untuk ${m.name}.',
    );
  }

  Future<void> _enqueue() async {
    setState(() => _sending = true);
    try {
      final n = await widget.vm.enqueueWaBroadcastCampaign(
        messageTemplate: _msgCtrl.text.trim(),
        maxBatchCount: _batchLimit,
        tierFilter: _tierFilter,
        minSpend: _minSpend,
        imageUrl: _promoImgUrl,
      );
      if (mounted) {
        PosToast.show(context, '$n pesan masuk antrean Auto-Sender WA!');
      }
    } catch (e) {
      if (mounted) PosToast.show(context, '$e'.replaceFirst('Exception: ', ''), isError: true);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final vm = widget.vm;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    const accent = Color(0xFF15803D);

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.90,
      maxChildSize: 0.96,
      minChildSize: 0.55,
      builder: (_, scrollCtrl) => AnimatedBuilder(
        animation: vm,
        builder: (_, __) {
          final pendingCount = vm.pendingWaBroadcastCount;
          final sentCount = vm.waQueue.where((w) => w.isSent).length;
          final failedCount = vm.waQueue.where((w) => w.status == 'failed').length;

          final eligible = vm.members.where((m) {
            if (normalizePhoneId(m.phone).length < 10) return false;
            if (_tierFilter == 'MEMBER_ONLY' && m.isGuest) return false;
            if (_tierFilter == 'GUEST_ONLY' && !m.isGuest) return false;
            if (_minSpend > 0 && m.totalSpend < _minSpend) return false;
            return true;
          }).toList();
          final estCount = eligible.length > _batchLimit ? _batchLimit : eligible.length;
          final safeRelayIdx = eligible.isEmpty ? 0 : _relayIdx.clamp(0, eligible.length - 1);
          final currentTarget = eligible.isNotEmpty ? eligible[safeRelayIdx] : null;
          final sample = currentTarget;
          final previewMsg = _msgCtrl.text
              .replaceAll('{nama}', sample?.name ?? 'Sandi')
              .replaceAll('{poin}', '${sample?.points ?? 250}')
              .replaceAll('{tier}', sample?.tier ?? 'Gold');

          return ListView(
            controller: scrollCtrl,
            padding: EdgeInsets.fromLTRB(
              18,
              12,
              18,
              MediaQuery.viewInsetsOf(context).bottom + 30,
            ),
            children: [
              _SheetTopHandle(muted: muted),
              Row(
                children: [
                  const PosSquircleIcon(icon: Icons.campaign_rounded, color: accent, size: 44, iconSize: 22),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('WA Broadcast Promo', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
                        Text('Mode Estafet Manual HP (1-ketuk) & Antrean Auto-Sender PC', style: TextStyle(fontSize: 11.4, color: muted)),
                      ],
                    ),
                  ),
                  IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close_rounded)),
                ],
              ),
              const SizedBox(height: 12),
              // Switcher Mode: Estafet Manual HP vs Auto-Sender PC
              Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: isDark ? Colors.white.withValues(alpha: 0.06) : const Color(0xFFF1F5F3),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: _SegmentPill(
                        label: 'Estafet HP (1-Ketuk)',
                        icon: Icons.touch_app_rounded,
                        active: _modeTab == 0,
                        color: accent,
                        onTap: () => setState(() => _modeTab = 0),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: _SegmentPill(
                        label: 'Auto-Sender PC ($pendingCount)',
                        icon: Icons.computer_rounded,
                        active: _modeTab == 1,
                        color: const Color(0xFF0284C7),
                        onTap: () => setState(() => _modeTab = 1),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              if (_modeTab == 1) ...[
                Row(
                  children: [
                    _MiniSummaryBox(label: 'Menunggu', value: '$pendingCount', color: const Color(0xFFD97706), icon: Icons.schedule_rounded),
                    const SizedBox(width: 8),
                    _MiniSummaryBox(label: 'Terkirim', value: '$sentCount', color: accent, icon: Icons.done_all_rounded),
                    const SizedBox(width: 8),
                    _MiniSummaryBox(label: 'Gagal', value: '$failedCount', color: NfColors.danger, icon: Icons.error_outline_rounded),
                  ],
                ),
                const SizedBox(height: 12),
              ],
              PosCard(
                padding: const EdgeInsets.all(15),
                radius: 20,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('1. Filter Target (${eligible.length} Kontak Cocok)', style: const TextStyle(fontSize: 13.2, fontWeight: FontWeight.w900)),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final t in const [
                          (id: 'ALL', l: 'Semua Kontak'),
                          (id: 'MEMBER_ONLY', l: 'Member Resmi'),
                          (id: 'GUEST_ONLY', l: 'Pelanggan Tamu'),
                        ])
                          PosPillChip(
                            label: t.l,
                            selected: _tierFilter == t.id,
                            color: accent,
                            compact: true,
                            onTap: () => setState(() {
                              _tierFilter = t.id;
                              _relayIdx = 0;
                            }),
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text('Filter Minimal Total Belanja:', style: TextStyle(fontSize: 11.4, fontWeight: FontWeight.w800, color: muted)),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final ms in const [
                          (v: 0, l: 'Semua'),
                          (v: 50000, l: '≥ 50rb'),
                          (v: 100000, l: '≥ 100rb'),
                          (v: 250000, l: '≥ 250rb'),
                          (v: 500000, l: '≥ 500rb'),
                        ])
                          PosPillChip(
                            label: ms.l,
                            selected: _minSpend == ms.v,
                            color: const Color(0xFFD97706),
                            compact: true,
                            onTap: () => setState(() {
                              _minSpend = ms.v;
                              _relayIdx = 0;
                            }),
                          ),
                      ],
                    ),
                    if (_modeTab == 1) ...[
                      const SizedBox(height: 12),
                      const Text('2. Batas Aman per Sesi PC', style: TextStyle(fontSize: 13.2, fontWeight: FontWeight.w900)),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          for (final b in const [
                            (n: 20, l: '20'),
                            (n: 50, l: '50'),
                            (n: 100, l: '100'),
                            (n: 9999, l: 'Semua'),
                          ])
                            Expanded(
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 2.5),
                                child: PosPillChip(
                                  label: b.l,
                                  selected: _batchLimit == b.n,
                                  color: const Color(0xFF0284C7),
                                  compact: true,
                                  onTap: () => setState(() => _batchLimit = b.n),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 14),
                    const Text('Tulis Pesan & Foto Promo', style: TextStyle(fontSize: 13.2, fontWeight: FontWeight.w900)),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        _LabeledActionChip(icon: Icons.add_rounded, label: 'Nama', color: accent, onTap: () => _insertToken('{nama}')),
                        _LabeledActionChip(icon: Icons.add_rounded, label: 'Poin', color: const Color(0xFFD97706), onTap: () => _insertToken('{poin}')),
                        _LabeledActionChip(icon: Icons.add_rounded, label: 'Tier', color: const Color(0xFF7C3AED), onTap: () => _insertToken('{tier}')),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        if (_promoImgUrl.isNotEmpty) ...[
                          ClipRRect(
                            borderRadius: BorderRadius.circular(10),
                            child: Image.network(
                              _promoImgUrl,
                              width: 44,
                              height: 44,
                              fit: BoxFit.cover,
                              errorBuilder: (_, __, ___) => const Icon(Icons.image_outlined, size: 32),
                            ),
                          ),
                          const SizedBox(width: 8),
                        ],
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: _uploadingImg ? null : _pickPromoPhoto,
                            icon: _uploadingImg
                                ? const NfFruitMorphLoader(size: 15, strokeWidth: 1.8)
                                : const Icon(Icons.add_photo_alternate_rounded, size: 17),
                            label: Text(
                              _promoImgUrl.isEmpty ? 'Unggah Foto / Flyer Promo (Opsional)' : 'Ganti Foto Promo',
                              style: const TextStyle(fontSize: 11.4, fontWeight: FontWeight.w800),
                            ),
                          ),
                        ),
                        if (_promoImgUrl.isNotEmpty)
                          IconButton(
                            onPressed: () => setState(() => _promoImgUrl = ''),
                            icon: const Icon(Icons.delete_outline_rounded, color: NfColors.danger),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _msgCtrl,
                      maxLines: 4,
                      onChanged: (_) => setState(() {}),
                      decoration: const InputDecoration(
                        labelText: 'Isi Pesan Promosi WhatsApp',
                        hintText: 'Contoh: Halo kak, buah segar baru turun hari ini...',
                      ),
                    ),
                    const SizedBox(height: 12),
                    // Live Preview Gelembung Chat WA
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: isDark ? const Color(0xFF0E3A2A) : const Color(0xFFE7F9EE),
                        borderRadius: const BorderRadius.only(
                          topLeft: Radius.circular(4),
                          topRight: Radius.circular(16),
                          bottomLeft: Radius.circular(16),
                          bottomRight: Radius.circular(16),
                        ),
                        border: Border.all(color: accent.withValues(alpha: 0.28)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(Icons.chat_rounded, size: 13, color: accent),
                              const SizedBox(width: 5),
                              Text(
                                'Contoh tampilan di WhatsApp ${sample?.name ?? 'Pelanggan'}',
                                style: const TextStyle(fontSize: 10.6, fontWeight: FontWeight.w900, color: accent),
                              ),
                            ],
                          ),
                          const SizedBox(height: 5),
                          Text(
                            previewMsg,
                            style: const TextStyle(fontSize: 12.2, height: 1.4),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    if (_modeTab == 0) ...[
                      // ESTAFET MANUAL 1-PER-1 DI HP (AMAN ANTI BANNED!)
                      if (currentTarget == null)
                        const PosEmptyCard(
                          icon: Icons.people_outline_rounded,
                          title: 'Tidak ada kontak yang sesuai filter',
                          color: accent,
                        )
                      else ...[
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: accent.withValues(alpha: isDark ? 0.16 : 0.08),
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: accent.withValues(alpha: 0.3)),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      'Estafet #${safeRelayIdx + 1} / ${eligible.length} • Selesai ${_relayDoneIds.length}',
                                      style: const TextStyle(fontSize: 11.4, fontWeight: FontWeight.w900, color: accent),
                                    ),
                                  ),
                                  TextButton(
                                    onPressed: () => setState(() {
                                      _relayIdx = 0;
                                      _relayDoneIds.clear();
                                    }),
                                    style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                                    child: const Text('Reset', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800)),
                                  ),
                                ],
                              ),
                              ClipRRect(
                                borderRadius: BorderRadius.circular(99),
                                child: LinearProgressIndicator(
                                  value: eligible.isEmpty ? 0 : (_relayDoneIds.length / eligible.length).clamp(0.0, 1.0),
                                  minHeight: 6,
                                  backgroundColor: accent.withValues(alpha: 0.15),
                                  valueColor: const AlwaysStoppedAnimation(accent),
                                ),
                              ),
                              const SizedBox(height: 10),
                              Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          currentTarget.name,
                                          style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w900),
                                        ),
                                        Text(
                                          '${currentTarget.phone} • ${currentTarget.tier} • ${currentTarget.points} Poin • Belanja ${formatShortRupiah(currentTarget.totalSpend)}',
                                          style: TextStyle(fontSize: 11, color: muted, fontWeight: FontWeight.w700),
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (_relayDoneIds.contains(currentTarget.id))
                                    const PosStatusBadge(label: 'Terkirim ✓', color: accent, compact: true),
                                ],
                              ),
                              const SizedBox(height: 12),
                              Row(
                                children: [
                                  Expanded(
                                    flex: 3,
                                    child: PosGradientButton(
                                      label: 'Kirim WA & Lanjut',
                                      icon: Icons.send_rounded,
                                      colors: const [accent, Color(0xFF0F766E)],
                                      height: 46,
                                      onTap: () => _sendNextRelay(eligible),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  OutlinedButton(
                                    onPressed: () => setState(() {
                                      _relayIdx = (safeRelayIdx + 1) % eligible.length;
                                    }),
                                    style: OutlinedButton.styleFrom(
                                      minimumSize: const Size(0, 46),
                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                                    ),
                                    child: const Text('Lewati', style: TextStyle(fontWeight: FontWeight.w800)),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ] else ...[
                      PosGradientButton(
                        label: 'Antrekan ke $estCount Kontak WA (PC)',
                        icon: Icons.send_rounded,
                        colors: const [Color(0xFF0284C7), Color(0xFF0F766E)],
                        loading: _sending,
                        onTap: estCount == 0 ? null : _enqueue,
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: PosSectionHeader(
                      title: 'Antrean Terbaru',
                      badge: '$pendingCount Menunggu',
                      color: accent,
                    ),
                  ),
                  if (pendingCount > 0 && vm.canStoreMgmt)
                    _LabeledActionChip(
                      icon: Icons.cancel_outlined,
                      label: 'Batal Pending',
                      color: NfColors.danger,
                      onTap: () async {
                        final ok = await showPosConfirmSheet(
                          context,
                          title: 'Batalkan $pendingCount Antrean Pending?',
                          message: 'Semua pesan WA yang belum terkirim akan dibatalkan dari antrean Auto-Sender PC.',
                          confirmLabel: 'Ya, Batalkan Pending',
                          icon: Icons.cancel_outlined,
                          color: NfColors.danger,
                        );
                        if (!ok || !mounted) return;
                        await vm.cancelPendingWaQueue();
                        if (mounted) PosToast.show(context, 'Semua antrean pending dibatalkan.');
                      },
                    ),
                ],
              ),
              const SizedBox(height: 8),
              if (vm.waQueue.isEmpty)
                const PosEmptyCard(
                  icon: Icons.mark_chat_read_outlined,
                  title: 'Antrean broadcast masih kosong',
                  subtitle: 'Pesan yang Anda antrekan akan muncul di sini dan otomatis dikirim oleh PC.',
                  color: accent,
                )
              else
                for (final w in vm.waQueue.take(30))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 7),
                    child: PosCard(
                      padding: const EdgeInsets.all(12),
                      radius: 16,
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('${w.customerName} • ${w.phone}', style: const TextStyle(fontSize: 12.8, fontWeight: FontWeight.w900)),
                                const SizedBox(height: 2),
                                Text(
                                  w.messageText,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(fontSize: 11.2, color: muted, height: 1.3),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          PosStatusBadge(
                            label: w.isSent ? 'TERKIRIM' : (w.isPending ? 'MENUNGGU' : w.status.toUpperCase()),
                            color: w.isSent
                                ? accent
                                : (w.isPending ? const Color(0xFFD97706) : NfColors.danger),
                            compact: true,
                          ),
                        ],
                      ),
                    ),
                  ),
            ],
          );
        },
      ),
    );
  }
}
