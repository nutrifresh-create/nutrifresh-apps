import 'package:flutter/material.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/utils/qris_engine.dart';
import '../../../../core/utils/terbilang.dart';
import '../../../../core/widgets/pos_ui_kit.dart';
import '../../../../domain/models/pos_models.dart';
import '../../shell/view_models/pos_view_model.dart';

// ============================================================================
// 1. CRM MEMBER & RESET PIN MEMBER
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
    final ptsCtrl = TextEditingController(text: '${existing?.points ?? 0}');
    var tier = existing?.tier.isNotEmpty == true ? existing!.tier : 'Fresh';

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(existing == null ? 'Daftarkan Member Baru' : 'Edit Member', style: const TextStyle(fontWeight: FontWeight.w900)),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'Nama Lengkap *')),
                const SizedBox(height: 8),
                TextField(controller: phoneCtrl, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'No. WhatsApp (08...) *')),
                const SizedBox(height: 8),
                TextField(controller: emailCtrl, keyboardType: TextInputType.emailAddress, decoration: const InputDecoration(labelText: 'Email (opsional)')),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        initialValue: const ['Fresh', 'Silver', 'Gold', 'VIP'].contains(tier) ? tier : 'Fresh',
                        decoration: const InputDecoration(labelText: 'Tier'),
                        items: const ['Fresh', 'Silver', 'Gold', 'VIP']
                            .map((t) => DropdownMenuItem(value: t, child: Text(t)))
                            .toList(),
                        onChanged: (v) {
                          if (v != null) setD(() => tier = v);
                        },
                      ),
                    ),
                    if (widget.vm.canStoreMgmt) ...[
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: ptsCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(labelText: 'Poin'),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Simpan')),
          ],
        ),
      ),
    );
    if (ok == true && mounted) {
      try {
        await widget.vm.saveMemberItem(
          id: existing?.id,
          name: nameCtrl.text.trim(),
          phone: phoneCtrl.text.trim(),
          email: emailCtrl.text.trim(),
          tier: tier,
          points: widget.vm.canStoreMgmt ? asInt(ptsCtrl.text) : (existing?.points ?? 0),
        );
        if (mounted) PosToast.show(context, 'Data member tersimpan!');
      } catch (e) {
        if (mounted) PosToast.show(context, '$e'.replaceFirst('Exception: ', ''), isError: true);
      }
    }
    nameCtrl.dispose();
    phoneCtrl.dispose();
    emailCtrl.dispose();
    ptsCtrl.dispose();
  }

  Future<void> _resetPin(PosMember m) async {
    final pinCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Reset PIN • ${m.name}', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
        content: TextField(
          controller: pinCtrl,
          keyboardType: TextInputType.number,
          maxLength: 6,
          decoration: const InputDecoration(
            labelText: 'PIN Baru (4–6 digit angka)',
            hintText: 'Contoh: 123456',
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Reset PIN')),
        ],
      ),
    );
    if (ok == true && mounted) {
      try {
        await widget.vm.resetMemberPin(member: m, newPin: pinCtrl.text.trim());
        if (mounted) PosToast.show(context, 'PIN Member ${m.name} berhasil direset!');
      } catch (e) {
        if (mounted) PosToast.show(context, '$e'.replaceFirst('Exception: ', ''), isError: true);
      }
    }
    pinCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final vm = widget.vm;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    const accent = Color(0xFF0F766E);

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.88,
      maxChildSize: 0.95,
      minChildSize: 0.55,
      builder: (_, scrollCtrl) => AnimatedBuilder(
        animation: vm,
        builder: (_, __) {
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

          return ListView(
            controller: scrollCtrl,
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 28),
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
              const SizedBox(height: 12),
              Row(
                children: [
                  const PosSquircleIcon(icon: Icons.card_membership_rounded, color: accent),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Member & CRM (${vm.members.length})', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
                        Text('Daftar member, poin, total belanja & reset PIN', style: TextStyle(fontSize: 11.2, color: muted)),
                      ],
                    ),
                  ),
                  PosPillChip(
                    label: 'Baru',
                    icon: Icons.person_add_alt_1_rounded,
                    selected: true,
                    color: accent,
                    compact: true,
                    onTap: () => _openForm(),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                onChanged: (v) => setState(() => _search = v),
                decoration: const InputDecoration(
                  hintText: 'Cari nama, nomor WA, atau kode member...',
                  prefixIcon: Icon(Icons.search_rounded, size: 19),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  for (final f in const [
                    (id: 'ALL', l: 'Semua'),
                    (id: 'MEMBER', l: 'Member Resmi'),
                    (id: 'GUEST', l: 'Pelanggan Tamu'),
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
              const SizedBox(height: 10),
              if (shown.isEmpty)
                const PosEmptyCard(
                  icon: Icons.people_outline_rounded,
                  title: 'Tidak ada data member yang cocok',
                  color: accent,
                )
              else
                for (final m in shown.take(80))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: PosCard(
                      padding: const EdgeInsets.all(12),
                      radius: 16,
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        m.name,
                                        style: const TextStyle(fontSize: 13.2, fontWeight: FontWeight.w900),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    PosStatusBadge(
                                      label: m.isGuest ? 'TAMU' : '${m.points} Poin',
                                      color: m.isGuest ? muted : const Color(0xFFD97706),
                                      compact: true,
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '${m.phone} • ${m.tier} • ${m.visits}x • Belanja ${formatShortRupiah(m.totalSpend)}',
                                  style: TextStyle(fontSize: 11, color: muted, fontWeight: FontWeight.w600),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            onPressed: () => _openForm(m),
                            icon: const Icon(Icons.edit_rounded, size: 18, color: accent),
                            tooltip: 'Edit Member',
                          ),
                          if (vm.canStoreMgmt && !m.isGuest)
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              onPressed: () => _resetPin(m),
                              icon: const Icon(Icons.key_rounded, size: 18, color: Color(0xFFD97706)),
                              tooltip: 'Reset PIN',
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
// 2. DATA RESELLER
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
  Future<void> _openForm([PosReseller? existing]) async {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final shopCtrl = TextEditingController(text: existing?.shopName ?? '');
    final phoneCtrl = TextEditingController(text: existing?.phone ?? '');
    final addrCtrl = TextEditingController(text: existing?.address ?? '');
    var status = existing?.status ?? 'Aktif';

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(existing == null ? 'Tambah Reseller' : 'Edit Reseller', style: const TextStyle(fontWeight: FontWeight.w900)),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'Nama Reseller *')),
                const SizedBox(height: 8),
                TextField(controller: shopCtrl, decoration: const InputDecoration(labelText: 'Nama Toko / Lapak')),
                const SizedBox(height: 8),
                TextField(controller: phoneCtrl, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'No. WhatsApp')),
                const SizedBox(height: 8),
                TextField(controller: addrCtrl, decoration: const InputDecoration(labelText: 'Alamat')),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  initialValue: status == 'Non-Aktif' ? 'Non-Aktif' : 'Aktif',
                  decoration: const InputDecoration(labelText: 'Status'),
                  items: const [
                    DropdownMenuItem(value: 'Aktif', child: Text('Aktif')),
                    DropdownMenuItem(value: 'Non-Aktif', child: Text('Non-Aktif')),
                  ],
                  onChanged: (v) {
                    if (v != null) setD(() => status = v);
                  },
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Simpan')),
          ],
        ),
      ),
    );
    if (ok == true && mounted) {
      try {
        await widget.vm.saveResellerItem(
          id: existing?.id,
          name: nameCtrl.text.trim(),
          shopName: shopCtrl.text.trim(),
          phone: phoneCtrl.text.trim(),
          address: addrCtrl.text.trim(),
          status: status,
        );
        if (mounted) PosToast.show(context, 'Data reseller tersimpan!');
      } catch (e) {
        if (mounted) PosToast.show(context, '$e'.replaceFirst('Exception: ', ''), isError: true);
      }
    }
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
      initialChildSize: 0.80,
      maxChildSize: 0.94,
      minChildSize: 0.50,
      builder: (_, scrollCtrl) => AnimatedBuilder(
        animation: vm,
        builder: (_, __) => ListView(
          controller: scrollCtrl,
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 28),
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
            const SizedBox(height: 12),
            Row(
              children: [
                const PosSquircleIcon(icon: Icons.storefront_rounded, color: accent),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Mitra Reseller (${vm.resellers.length})', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
                      Text('Otomatis dapat harga Reseller di layar Kasir', style: TextStyle(fontSize: 11.2, color: muted)),
                    ],
                  ),
                ),
                if (vm.canStoreMgmt)
                  PosPillChip(
                    label: 'Tambah',
                    icon: Icons.add_rounded,
                    selected: true,
                    color: accent,
                    compact: true,
                    onTap: () => _openForm(),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            if (vm.resellers.isEmpty)
              const PosEmptyCard(
                icon: Icons.storefront_outlined,
                title: 'Belum ada mitra reseller terdaftar',
                color: accent,
              )
            else
              for (final r in vm.resellers)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: PosCard(
                    padding: const EdgeInsets.all(12),
                    radius: 16,
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(r.displayLabel, style: const TextStyle(fontSize: 13.4, fontWeight: FontWeight.w900)),
                              Text(
                                '${r.phone} • ${r.totalOrders} order • ${formatShortRupiah(r.totalSpend)}',
                                style: TextStyle(fontSize: 11.2, color: muted),
                              ),
                            ],
                          ),
                        ),
                        if (vm.canStoreMgmt)
                          IconButton(
                            onPressed: () => _openForm(r),
                            icon: const Icon(Icons.edit_rounded, size: 19, color: accent),
                          ),
                      ],
                    ),
                  ),
                ),
          ],
        ),
      ),
    );
  }
}

// ============================================================================
// 3. VOUCHER PROMO MANUAL & HADIAH TUKAR POIN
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
    final discCtrl = TextEditingController(text: existing != null ? '${existing.discountRp}' : '10000');
    final minCtrl = TextEditingController(text: existing != null ? '${existing.minSpend}' : '50000');
    final maxCtrl = TextEditingController(text: existing != null ? '${existing.maxUses}' : '100');

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(existing == null ? 'Buat Kode Voucher Promo' : 'Edit Kode Voucher', style: const TextStyle(fontWeight: FontWeight.w900)),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: codeCtrl,
                textCapitalization: TextCapitalization.characters,
                decoration: const InputDecoration(labelText: 'Kode Voucher *', hintText: 'Mis. SEGAR10'),
              ),
              const SizedBox(height: 8),
              TextField(controller: titleCtrl, decoration: const InputDecoration(labelText: 'Nama Promo', hintText: 'Diskon Buah Segar 10rb')),
              const SizedBox(height: 8),
              TextField(controller: discCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Potongan (Rp) *', prefixText: 'Rp ')),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(child: TextField(controller: minCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Min. Belanja', prefixText: 'Rp '))),
                  const SizedBox(width: 8),
                  Expanded(child: TextField(controller: maxCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Kuota (0=∞)'))),
                ],
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Simpan')),
        ],
      ),
    );
    if (ok == true && mounted) {
      try {
        await widget.vm.savePromoCodeItem(
          id: existing?.id ?? '',
          code: codeCtrl.text.trim(),
          title: titleCtrl.text.trim(),
          discountRp: asInt(discCtrl.text),
          minSpend: asInt(minCtrl.text),
          maxUses: asInt(maxCtrl.text),
          active: existing?.active ?? true,
        );
        if (mounted) PosToast.show(context, 'Kode voucher promo tersimpan!');
      } catch (e) {
        if (mounted) PosToast.show(context, '$e'.replaceFirst('Exception: ', ''), isError: true);
      }
    }
    codeCtrl.dispose();
    titleCtrl.dispose();
    discCtrl.dispose();
    minCtrl.dispose();
    maxCtrl.dispose();
  }

  Future<void> _openRewardForm([PosPointReward? existing]) async {
    final titleCtrl = TextEditingController(text: existing?.title ?? '');
    final ptsCtrl = TextEditingController(text: '${existing?.pointsCost ?? 100}');
    final discCtrl = TextEditingController(text: '${existing?.discountRp ?? 10000}');
    final minCtrl = TextEditingController(text: '${existing?.minSpend ?? 0}');
    final daysCtrl = TextEditingController(text: '${existing?.validDays ?? 30}');

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(existing == null ? 'Tambah Hadiah Tukar Poin' : 'Edit Hadiah Poin', style: const TextStyle(fontWeight: FontWeight.w900)),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: titleCtrl, decoration: const InputDecoration(labelText: 'Nama Hadiah *', hintText: 'Voucher Belanja Rp 10.000')),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(child: TextField(controller: ptsCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Biaya Poin *'))),
                  const SizedBox(width: 8),
                  Expanded(child: TextField(controller: discCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Nilai Voucher', prefixText: 'Rp '))),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(child: TextField(controller: minCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Min. Belanja', prefixText: 'Rp '))),
                  const SizedBox(width: 8),
                  Expanded(child: TextField(controller: daysCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Masa Aktif (Hari)'))),
                ],
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Simpan')),
        ],
      ),
    );
    if (ok == true && mounted) {
      try {
        await widget.vm.savePointRewardItem(
          id: existing?.id,
          title: titleCtrl.text.trim(),
          rewardType: 'voucher_rp',
          pointsCost: asInt(ptsCtrl.text, 100),
          discountRp: asInt(discCtrl.text),
          minSpend: asInt(minCtrl.text),
          validDays: asInt(daysCtrl.text, 30),
        );
        if (mounted) PosToast.show(context, 'Hadiah tukar poin tersimpan!');
      } catch (e) {
        if (mounted) PosToast.show(context, '$e'.replaceFirst('Exception: ', ''), isError: true);
      }
    }
    titleCtrl.dispose();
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

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.86,
      maxChildSize: 0.94,
      minChildSize: 0.55,
      builder: (_, scrollCtrl) => AnimatedBuilder(
        animation: vm,
        builder: (_, __) => ListView(
          controller: scrollCtrl,
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 28),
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
            const SizedBox(height: 12),
            Row(
              children: [
                const PosSquircleIcon(icon: Icons.confirmation_number_rounded, color: accent),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Voucher Promo & Hadiah Poin', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
                      Text('Langsung aktif di Aplikasi Customer & Kasir POS', style: TextStyle(fontSize: 11.2, color: muted)),
                    ],
                  ),
                ),
                if (vm.canStoreMgmt)
                  PosPillChip(
                    label: 'Buat',
                    icon: Icons.add_rounded,
                    selected: true,
                    color: accent,
                    compact: true,
                    onTap: () => _tab == 0 ? _openVoucherForm() : _openRewardForm(),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: PosPillChip(
                    label: 'Kode Voucher (${vm.promoCodes.length})',
                    selected: _tab == 0,
                    color: accent,
                    compact: true,
                    onTap: () => setState(() => _tab = 0),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: PosPillChip(
                    label: 'Hadiah Poin (${vm.pointRewards.length})',
                    selected: _tab == 1,
                    color: const Color(0xFFD97706),
                    compact: true,
                    onTap: () => setState(() => _tab = 1),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (_tab == 0) ...[
              if (vm.promoCodes.isEmpty)
                const PosEmptyCard(
                  icon: Icons.confirmation_number_outlined,
                  title: 'Belum ada kode voucher promo',
                  subtitle: 'Ketuk "+ Buat" untuk membuat kode voucher event WA / musiman.',
                  color: accent,
                )
              else
                for (final v in vm.promoCodes)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: PosCard(
                      padding: const EdgeInsets.all(12),
                      radius: 16,
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    PosStatusBadge(
                                      label: v.code,
                                      color: v.active ? accent : muted,
                                      compact: true,
                                    ),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: Text(v.title, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w900), overflow: TextOverflow.ellipsis),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  'Potongan ${formatRupiah(v.discountRp)} • Min. ${formatRupiah(v.minSpend)} • Terpakai ${v.usedCount}${v.maxUses > 0 ? '/${v.maxUses}' : ''}',
                                  style: TextStyle(fontSize: 11, color: muted, fontWeight: FontWeight.w600),
                                ),
                              ],
                            ),
                          ),
                          if (vm.canStoreMgmt) ...[
                            Switch.adaptive(
                              value: v.active,
                              onChanged: (_) => vm.togglePromoCode(v),
                            ),
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              onPressed: () => vm.deletePromoCode(v),
                              icon: const Icon(Icons.delete_outline_rounded, size: 18, color: NfColors.danger),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
            ] else ...[
              if (vm.pointRewards.isEmpty)
                const PosEmptyCard(
                  icon: Icons.redeem_outlined,
                  title: 'Belum ada katalog hadiah tukar poin',
                  color: Color(0xFFD97706),
                )
              else
                for (final r in vm.pointRewards)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: PosCard(
                      padding: const EdgeInsets.all(12),
                      radius: 16,
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(r.title, style: const TextStyle(fontSize: 13.2, fontWeight: FontWeight.w900)),
                                Text(
                                  '${r.pointsCost} Poin -> Diskon ${formatRupiah(r.discountRp)} • Berlaku ${r.validDays} hari',
                                  style: TextStyle(fontSize: 11, color: muted),
                                ),
                              ],
                            ),
                          ),
                          if (vm.canStoreMgmt) ...[
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              onPressed: () => _openRewardForm(r),
                              icon: const Icon(Icons.edit_rounded, size: 18, color: Color(0xFFD97706)),
                            ),
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              onPressed: () => vm.deletePointReward(r.id),
                              icon: const Icon(Icons.delete_outline_rounded, size: 18, color: NfColors.danger),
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

// ============================================================================
// 4. WA BROADCAST AUTO-SENDER (OPSI 20 / 50 / 100 / SEMUA)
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
  int _batchLimit = 100; // 20 | 50 | 100 | 9999
  String _tierFilter = 'ALL'; // ALL | MEMBER_ONLY | GUEST_ONLY
  bool _sending = false;

  @override
  void dispose() {
    _msgCtrl.dispose();
    super.dispose();
  }

  Future<void> _enqueue() async {
    setState(() => _sending = true);
    try {
      final n = await widget.vm.enqueueWaBroadcastCampaign(
        messageTemplate: _msgCtrl.text.trim(),
        maxBatchCount: _batchLimit,
        tierFilter: _tierFilter,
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
      initialChildSize: 0.88,
      maxChildSize: 0.95,
      minChildSize: 0.55,
      builder: (_, scrollCtrl) => AnimatedBuilder(
        animation: vm,
        builder: (_, __) {
          final pendingCount = vm.pendingWaBroadcastCount;
          final sentCount = vm.waQueue.where((w) => w.isSent).length;
          return ListView(
            controller: scrollCtrl,
            padding: EdgeInsets.fromLTRB(
              18,
              12,
              18,
              MediaQuery.viewInsetsOf(context).bottom + 28,
            ),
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
              const SizedBox(height: 12),
              Row(
                children: [
                  const PosSquircleIcon(icon: Icons.campaign_rounded, color: accent),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('WA Broadcast Auto-Sender', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
                        Text('Antrean aman untuk dikirim otomatis oleh Auto-Sender PC', style: TextStyle(fontSize: 11.2, color: muted)),
                      ],
                    ),
                  ),
                  IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close_rounded)),
                ],
              ),
              const SizedBox(height: 12),
              PosCard(
                padding: const EdgeInsets.all(12),
                radius: 16,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Target Penerima:', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final t in const [
                          (id: 'ALL', l: 'Semua Kontak'),
                          (id: 'MEMBER_ONLY', l: 'Member Resmi'),
                          (id: 'GUEST_ONLY', l: 'Tamu'),
                        ])
                          PosPillChip(
                            label: t.l,
                            selected: _tierFilter == t.id,
                            color: accent,
                            compact: true,
                            onTap: () => setState(() => _tierFilter = t.id),
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    const Text('Batas Aman per Sesi:', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final b in const [
                          (n: 20, l: '20 Pesan'),
                          (n: 50, l: '50 Pesan'),
                          (n: 100, l: '100 Pesan'),
                          (n: 9999, l: 'Semua'),
                        ])
                          PosPillChip(
                            label: b.l,
                            selected: _batchLimit == b.n,
                            color: const Color(0xFF0284C7),
                            compact: true,
                            onTap: () => setState(() => _batchLimit = b.n),
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _msgCtrl,
                      maxLines: 4,
                      decoration: const InputDecoration(
                        labelText: 'Template Pesan (bisa pakai {nama}, {poin}, {tier})',
                      ),
                    ),
                    const SizedBox(height: 12),
                    PosGradientButton(
                      label: 'Masukkan ke Antrean Auto-Sender',
                      icon: Icons.send_rounded,
                      colors: const [accent, Color(0xFF0F766E)],
                      loading: _sending,
                      onTap: _enqueue,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: PosSectionHeader(
                      title: 'Antrean Terbaru',
                      badge: '$pendingCount Pending • $sentCount Terkirim',
                      color: accent,
                    ),
                  ),
                  if (pendingCount > 0 && vm.canStoreMgmt)
                    PosPillChip(
                      label: 'Batalkan Pending',
                      selected: false,
                      color: NfColors.danger,
                      compact: true,
                      onTap: () async {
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
                  color: accent,
                )
              else
                for (final w in vm.waQueue.take(30))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: PosCard(
                      padding: const EdgeInsets.all(10),
                      radius: 14,
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('${w.customerName} (${w.phone})', style: const TextStyle(fontSize: 12.4, fontWeight: FontWeight.w900)),
                                Text(
                                  w.messageText,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(fontSize: 10.8, color: muted),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          PosStatusBadge(
                            label: w.status.toUpperCase(),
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
