import 'package:flutter/material.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/utils/qris_engine.dart';
import '../../../../core/utils/terbilang.dart';
import '../../../../core/widgets/nf_glass.dart';
import '../../../../core/widgets/pos_ui_kit.dart';
import '../../shell/view_models/pos_view_model.dart';

/// Sheet Pilih Pembeli (Reguler / Member / Karyawan / Reseller) — diakses langsung dari luar (Kasir & Keranjang)
/// sehingga harga buah & poin Member langsung akurat sebelum masuk ke layar Pembayaran!
class PosBuyerSelectorSheet extends StatefulWidget {
  const PosBuyerSelectorSheet({super.key, required this.vm});
  final PosViewModel vm;

  static Future<void> show(BuildContext context, PosViewModel vm) {
    return NfMotion.showSmoothSheet<void>(
      context: context,
      builder: (_) => PosBuyerSelectorSheet(vm: vm),
    );
  }

  @override
  State<PosBuyerSelectorSheet> createState() => _PosBuyerSelectorSheetState();
}

class _PosBuyerSelectorSheetState extends State<PosBuyerSelectorSheet> {
  final _nameCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _memberSearchCtrl = TextEditingController();
  bool _searchingMember = false;

  @override
  void initState() {
    super.initState();
    _nameCtrl.text = widget.vm.customerName;
    _phoneCtrl.text = widget.vm.customerPhone;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _memberSearchCtrl.dispose();
    super.dispose();
  }

  Future<void> _lookupMember() async {
    final q = _memberSearchCtrl.text.trim();
    if (q.isEmpty) return;
    setState(() => _searchingMember = true);
    final found = await widget.vm.lookupMember(q);
    if (!mounted) return;
    setState(() => _searchingMember = false);
    if (found != null) {
      _nameCtrl.text = found.name;
      _phoneCtrl.text = found.phone;
      NfMotion.success();
      PosToast.show(context, 'Member ${found.name} (${found.points} Poin) aktif!');
    } else {
      PosToast.show(context, 'Member tidak ditemukan di database.', isWarning: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    final vm = widget.vm;

    return AnimatedBuilder(
      animation: vm,
      builder: (_, __) {
        final staffList = vm.employees.where((e) => !e.isDummyTerminalAccount).toList();
        final topMembers = vm.members.where((m) => !m.isGuest).take(12).toList();

        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.78,
          maxChildSize: 0.92,
          minChildSize: 0.50,
          builder: (_, scrollCtrl) => Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 12, 18, 10),
                child: Column(
                  children: [
                    Container(
                      width: 42,
                      height: 4.5,
                      decoration: BoxDecoration(
                        color: muted.withValues(alpha: 0.35),
                        borderRadius: BorderRadius.circular(99),
                      ),
                    ),
                    const SizedBox(height: 12),
                    const PosSectionHeader(
                      title: 'Pilih Pembeli',
                      subtitle: 'Harga buah & poin otomatis menyesuaikan tipe pembeli',
                      color: Color(0xFF0F766E),
                    ),
                    const SizedBox(height: 12),
                    // 4 Mode Pembeli: Wrap 2x2 atau Row rapi (tidak pernah terpotong di kiri!)
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final b in const [
                          (id: 'reguler', label: 'Reguler', icon: Icons.person_rounded, c: Color(0xFF0F766E)),
                          (id: 'member', label: 'Member', icon: Icons.card_membership_rounded, c: Color(0xFFD97706)),
                          (id: 'karyawan', label: 'Karyawan', icon: Icons.badge_rounded, c: Color(0xFF0284C7)),
                          (id: 'reseller', label: 'Reseller', icon: Icons.storefront_rounded, c: Color(0xFF7C3AED)),
                        ])
                          PosPillChip(
                            label: b.label,
                            icon: b.icon,
                            selected: vm.buyerMode == b.id,
                            color: b.c,
                            compact: true,
                            onTap: () => vm.setBuyerMode(b.id),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: ListView(
                  controller: scrollCtrl,
                  padding: EdgeInsets.fromLTRB(18, 14, 18, bottom + 18),
                  children: [
                    if (vm.buyerMode == 'reguler') ...[
                      TextField(
                        controller: _nameCtrl,
                        onChanged: (v) => vm.setCustomerInfo(name: v),
                        decoration: const InputDecoration(
                          labelText: 'Nama Pelanggan (opsional)',
                          prefixIcon: Icon(Icons.person_outline_rounded, size: 20),
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _phoneCtrl,
                        keyboardType: TextInputType.phone,
                        onChanged: (v) => vm.setCustomerInfo(phone: v),
                        decoration: const InputDecoration(
                          labelText: 'No. WhatsApp (opsional, untuk kirim resi)',
                          prefixIcon: Icon(Icons.phone_rounded, size: 20),
                        ),
                      ),
                    ] else if (vm.buyerMode == 'member') ...[
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _memberSearchCtrl,
                              decoration: const InputDecoration(
                                labelText: 'Cari WA / Nama / Kode Member',
                                prefixIcon: Icon(Icons.search_rounded, size: 20),
                              ),
                              onSubmitted: (_) => _lookupMember(),
                            ),
                          ),
                          const SizedBox(width: 8),
                          FilledButton(
                            onPressed: _searchingMember ? null : _lookupMember,
                            style: FilledButton.styleFrom(
                              backgroundColor: const Color(0xFFD97706),
                              minimumSize: const Size(68, 52),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                            ),
                            child: Text(
                              _searchingMember ? '...' : 'Cari',
                              style: const TextStyle(fontWeight: FontWeight.w900),
                            ),
                          ),
                        ],
                      ),
                      if (vm.activeMember != null) ...[
                        const SizedBox(height: 12),
                        PosCard(
                          tintColor: const Color(0xFFD97706).withValues(alpha: isDark ? 0.16 : 0.08),
                          borderColor: const Color(0xFFD97706).withValues(alpha: 0.35),
                          padding: const EdgeInsets.all(14),
                          child: Row(
                            children: [
                              const PosSquircleIcon(
                                icon: Icons.verified_rounded,
                                color: Color(0xFFD97706),
                                size: 42,
                                iconSize: 22,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '${vm.activeMember!.name} (${vm.activeMember!.tier})',
                                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w900),
                                    ),
                                    Text(
                                      '${vm.activeMember!.phone} • ${vm.activeMember!.points} Poin Aktif',
                                      style: TextStyle(fontSize: 11.5, color: muted, fontWeight: FontWeight.w700),
                                    ),
                                  ],
                                ),
                              ),
                              PosStatusBadge(
                                label: '${vm.activeMember!.points} pt',
                                color: const Color(0xFFD97706),
                                compact: true,
                              ),
                            ],
                          ),
                        ),
                      ],
                      if (topMembers.isNotEmpty) ...[
                        const SizedBox(height: 14),
                        Text(
                          'Member Sering Belanja',
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: muted),
                        ),
                        const SizedBox(height: 8),
                        PosCard(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Column(
                            children: [
                              for (var i = 0; i < topMembers.length; i++) ...[
                                if (i > 0) const Divider(height: 1, indent: 60),
                                Builder(builder: (_) {
                                  final m = topMembers[i];
                                  final sel = vm.activeMember?.id == m.id;
                                  return ListTile(
                                    dense: true,
                                    leading: PosSquircleIcon(
                                      icon: Icons.card_membership_rounded,
                                      color: sel ? const Color(0xFF15803D) : const Color(0xFFD97706),
                                      size: 36,
                                      iconSize: 18,
                                    ),
                                    title: Text(m.name, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800)),
                                    subtitle: Text('${m.phone} • ${m.points} Poin', style: TextStyle(fontSize: 11, color: muted)),
                                    trailing: sel
                                        ? const Icon(Icons.check_circle_rounded, color: Color(0xFF15803D))
                                        : null,
                                    onTap: () async {
                                      NfMotion.tap();
                                      await vm.lookupMember(m.phone.isNotEmpty ? m.phone : m.name);
                                      if (context.mounted) Navigator.of(context).pop();
                                    },
                                  );
                                }),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ] else if (vm.buyerMode == 'karyawan') ...[
                      if (staffList.isEmpty)
                        const PosEmptyCard(
                          icon: Icons.badge_outlined,
                          title: 'Daftar karyawan belum termuat',
                          subtitle: 'Tarik layar Kasir ke bawah untuk menyegarkan data karyawan.',
                          color: Color(0xFF0284C7),
                        )
                      else
                        PosCard(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Column(
                            children: [
                              for (var i = 0; i < staffList.length; i++) ...[
                                if (i > 0) const Divider(height: 1, indent: 60),
                                Builder(builder: (_) {
                                  final e = staffList[i];
                                  final sel = vm.selectedBuyerEmployee?.id == e.id;
                                  return ListTile(
                                    leading: PosSquircleIcon(
                                      icon: Icons.badge_rounded,
                                      color: sel ? const Color(0xFF15803D) : const Color(0xFF0284C7),
                                      size: 38,
                                      iconSize: 19,
                                    ),
                                    title: Text(e.name, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800)),
                                    subtitle: Text(e.role, style: TextStyle(fontSize: 11.2, color: muted)),
                                    trailing: sel
                                        ? const PosStatusBadge(label: 'Dipilih', color: Color(0xFF15803D), compact: true)
                                        : const Icon(Icons.chevron_right_rounded),
                                    onTap: () {
                                      NfMotion.tap();
                                      vm.selectBuyerEmployee(e);
                                      Navigator.of(context).pop();
                                    },
                                  );
                                }),
                              ],
                            ],
                          ),
                        ),
                    ] else if (vm.buyerMode == 'reseller') ...[
                      if (vm.resellers.isEmpty)
                        const PosEmptyCard(
                          icon: Icons.storefront_outlined,
                          title: 'Belum ada mitra reseller terdaftar',
                          subtitle: 'Tambahkan mitra reseller di menu Kelola.',
                          color: Color(0xFF7C3AED),
                        )
                      else
                        PosCard(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Column(
                            children: [
                              for (var i = 0; i < vm.resellers.length; i++) ...[
                                if (i > 0) const Divider(height: 1, indent: 60),
                                Builder(builder: (_) {
                                  final r = vm.resellers[i];
                                  final sel = vm.selectedBuyerReseller?.id == r.id;
                                  return ListTile(
                                    leading: PosSquircleIcon(
                                      icon: Icons.storefront_rounded,
                                      color: sel ? const Color(0xFF15803D) : const Color(0xFF7C3AED),
                                      size: 38,
                                      iconSize: 19,
                                    ),
                                    title: Text(r.displayLabel, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800)),
                                    subtitle: Text(r.phone.isNotEmpty ? r.phone : 'Mitra Reseller', style: TextStyle(fontSize: 11.2, color: muted)),
                                    trailing: sel
                                        ? const PosStatusBadge(label: 'Dipilih', color: Color(0xFF15803D), compact: true)
                                        : const Icon(Icons.chevron_right_rounded),
                                    onTap: () {
                                      NfMotion.tap();
                                      vm.selectBuyerReseller(r);
                                      Navigator.of(context).pop();
                                    },
                                  );
                                }),
                              ],
                            ],
                          ),
                        ),
                    ],
                  ],
                ),
              ),
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(18, 8, 18, 14),
                  child: PosGradientButton(
                    label: 'Terapkan Pembeli',
                    icon: Icons.check_circle_rounded,
                    colors: const [Color(0xFF0F766E), Color(0xFF15803D)],
                    height: 48,
                    onTap: () {
                      if (vm.buyerMode == 'reguler') {
                        vm.setCustomerInfo(
                          name: _nameCtrl.text.trim(),
                          phone: _phoneCtrl.text.trim(),
                        );
                      }
                      Navigator.of(context).pop();
                    },
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Sheet Pilih Channel Penjualan + Komisi Platform (diakses dari luar di Kasir/Keranjang).
class PosChannelSelectorSheet extends StatefulWidget {
  const PosChannelSelectorSheet({super.key, required this.vm});
  final PosViewModel vm;

  static Future<void> show(BuildContext context, PosViewModel vm) {
    return NfMotion.showSmoothSheet<void>(
      context: context,
      builder: (_) => PosChannelSelectorSheet(vm: vm),
    );
  }

  @override
  State<PosChannelSelectorSheet> createState() => _PosChannelSelectorSheetState();
}

class _PosChannelSelectorSheetState extends State<PosChannelSelectorSheet> {
  late final TextEditingController _feeCtrl;

  static const _channels = [
    (id: 'Offline / Toko', icon: Icons.storefront_rounded, c: Color(0xFF0F766E)),
    (id: 'WhatsApp', icon: Icons.chat_rounded, c: Color(0xFF15803D)),
    (id: 'Instagram', icon: Icons.camera_alt_rounded, c: Color(0xFFDB2777)),
    (id: 'TikTok', icon: Icons.music_note_rounded, c: Color(0xFF1E293B)),
    (id: 'GoFood', icon: Icons.delivery_dining_rounded, c: Color(0xFFDC2626)),
    (id: 'GrabFood', icon: Icons.two_wheeler_rounded, c: Color(0xFF16A34A)),
    (id: 'ShopeeFood', icon: Icons.shopping_bag_rounded, c: Color(0xFFEA580C)),
    (id: 'Marketplace', icon: Icons.public_rounded, c: Color(0xFF0284C7)),
  ];

  @override
  void initState() {
    super.initState();
    _feeCtrl = TextEditingController(
      text: widget.vm.platformFee > 0 ? '${widget.vm.platformFee}' : '',
    );
  }

  @override
  void dispose() {
    _feeCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    final vm = widget.vm;

    return AnimatedBuilder(
      animation: vm,
      builder: (_, __) {
        final needsFee = const {
          'GoFood',
          'GrabFood',
          'ShopeeFood',
          'TikTok',
          'Marketplace',
        }.contains(vm.salesChannel);

        return Padding(
          padding: EdgeInsets.fromLTRB(18, 12, 18, bottom + 22),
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
              const SizedBox(height: 12),
              const PosSectionHeader(
                title: 'Pilih Channel Penjualan',
                subtitle: 'Catat sumber pesanan untuk laporan omzet per channel',
                color: Color(0xFF0284C7),
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final ch in _channels)
                    PosPillChip(
                      label: ch.id,
                      icon: ch.icon,
                      selected: vm.salesChannel == ch.id,
                      color: ch.c,
                      compact: true,
                      onTap: () {
                        vm.setSalesChannel(ch.id);
                        if (!const {'GoFood', 'GrabFood', 'ShopeeFood', 'TikTok', 'Marketplace'}
                            .contains(ch.id)) {
                          Navigator.of(context).pop();
                        }
                      },
                    ),
                ],
              ),
              if (needsFee) ...[
                const SizedBox(height: 14),
                TextField(
                  controller: _feeCtrl,
                  keyboardType: TextInputType.number,
                  onChanged: (v) => vm.setPlatformFee(
                    int.tryParse(v.replaceAll(RegExp(r'\D'), '')) ?? 0,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Komisi / Biaya Platform (Rp, opsional)',
                    prefixText: 'Rp ',
                  ),
                ),
                const SizedBox(height: 12),
                PosGradientButton(
                  label: 'Simpan Channel',
                  icon: Icons.check_circle_rounded,
                  colors: const [Color(0xFF0284C7), Color(0xFF0F766E)],
                  height: 46,
                  onTap: () => Navigator.of(context).pop(),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

/// Sheet Diskon Nota, Kode Voucher Promo & Tukar Poin Member — diakses langsung dari Keranjang!
class PosDiscountVoucherSheet extends StatefulWidget {
  const PosDiscountVoucherSheet({super.key, required this.vm});
  final PosViewModel vm;

  static Future<void> show(BuildContext context, PosViewModel vm) {
    return NfMotion.showSmoothSheet<void>(
      context: context,
      builder: (_) => PosDiscountVoucherSheet(vm: vm),
    );
  }

  @override
  State<PosDiscountVoucherSheet> createState() => _PosDiscountVoucherSheetState();
}

class _PosDiscountVoucherSheetState extends State<PosDiscountVoucherSheet> {
  final _voucherCtrl = TextEditingController();
  final _discCtrl = TextEditingController();
  bool _checkingVoucher = false;

  @override
  void initState() {
    super.initState();
    final vm = widget.vm;
    if (vm.appliedVoucher != null) {
      _voucherCtrl.text = vm.appliedVoucher!.code;
    }
    if (vm.overallDiscInput > 0) {
      _discCtrl.text = '${vm.overallDiscInput.round()}';
    }
  }

  @override
  void dispose() {
    _voucherCtrl.dispose();
    _discCtrl.dispose();
    super.dispose();
  }

  Future<void> _applyPromo() async {
    final code = _voucherCtrl.text.trim();
    if (code.isEmpty) return;
    setState(() => _checkingVoucher = true);
    final err = await widget.vm.applyPromoCode(code);
    if (!mounted) return;
    setState(() => _checkingVoucher = false);
    if (err != null) {
      PosToast.show(context, err, isWarning: true);
    } else {
      NfMotion.success();
      PosToast.show(context, 'Voucher "${code.toUpperCase()}" berhasil dipasang!');
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    final vm = widget.vm;

    return AnimatedBuilder(
      animation: vm,
      builder: (_, __) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.72,
        maxChildSize: 0.90,
        minChildSize: 0.48,
        builder: (_, scrollCtrl) => Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 12, 18, 10),
              child: Column(
                children: [
                  Container(
                    width: 42,
                    height: 4.5,
                    decoration: BoxDecoration(
                      color: muted.withValues(alpha: 0.35),
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
                  const SizedBox(height: 12),
                  PosSectionHeader(
                    title: 'Diskon Nota, Voucher & Poin',
                    subtitle: vm.totalDiscountAmount > 0
                        ? 'Total potongan aktif: -${formatRupiah(vm.totalDiscountAmount)}'
                        : 'Pasang diskon nota, kode promo, atau tukar poin member',
                    color: const Color(0xFF15803D),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: ListView(
                controller: scrollCtrl,
                padding: EdgeInsets.fromLTRB(18, 14, 18, bottom + 18),
                children: [
                  // 1. Kode Voucher Promo
                  Text(
                    'Kode Voucher Promo',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: muted),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _voucherCtrl,
                          textCapitalization: TextCapitalization.characters,
                          decoration: InputDecoration(
                            hintText: 'Masukkan kode promo...',
                            suffixIcon: vm.appliedVoucher != null
                                ? IconButton(
                                    icon: const Icon(Icons.close_rounded, size: 18),
                                    onPressed: () {
                                      vm.setAppliedVoucher(null);
                                      _voucherCtrl.clear();
                                    },
                                  )
                                : null,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(
                        onPressed: _checkingVoucher ? null : _applyPromo,
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFF15803D),
                          minimumSize: const Size(74, 52),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        ),
                        child: Text(
                          _checkingVoucher ? '...' : 'Pakai',
                          style: const TextStyle(fontWeight: FontWeight.w900),
                        ),
                      ),
                    ],
                  ),
                  if (vm.appliedVoucher != null) ...[
                    const SizedBox(height: 8),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: PosStatusBadge(
                        label:
                            'Aktif: ${vm.appliedVoucher!.code} (-${formatRupiah(vm.voucherDiscountAmount)})',
                        color: const Color(0xFF15803D),
                      ),
                    ),
                  ],

                  // 2. Tukar Poin & Voucher Pribadi Member (jika Member aktif)
                  if (vm.buyerMode == 'member' && vm.activeMember != null) ...[
                    if (vm.maxRedeemablePoints >= vm.settings.pointsRedeemUnit) ...[
                      const SizedBox(height: 16),
                      Text(
                        'Tukar Poin ${vm.activeMember!.name} (${vm.activeMember!.points} pt tersedia)',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: muted),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 7,
                        runSpacing: 7,
                        children: [
                          for (final mult in [0, 1, 2, 5, 10])
                            if (mult == 0 ||
                                mult * vm.settings.pointsRedeemUnit <= vm.maxRedeemablePoints)
                              PosPillChip(
                                label: mult == 0
                                    ? 'Tidak Tukar'
                                    : '${mult * vm.settings.pointsRedeemUnit} pt (-${formatShortRupiah(mult * vm.settings.pointsRedeemRp)})',
                                selected: vm.pointsToRedeem == mult * vm.settings.pointsRedeemUnit,
                                color: const Color(0xFFD97706),
                                compact: true,
                                onTap: () => vm.setPointsToRedeem(mult * vm.settings.pointsRedeemUnit),
                              ),
                        ],
                      ),
                    ],
                    if (vm.activeMember!.activeVouchers.isNotEmpty) ...[
                      const SizedBox(height: 14),
                      Text(
                        'Voucher Milik Member',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: muted),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 7,
                        runSpacing: 7,
                        children: [
                          for (final v in vm.activeMember!.activeVouchers)
                            PosPillChip(
                              label: '${v.title} (-${formatShortRupiah(v.discountRp)})',
                              selected: vm.appliedVoucher?.id == v.id,
                              color: const Color(0xFF15803D),
                              compact: true,
                              onTap: () => vm.setAppliedVoucher(
                                vm.appliedVoucher?.id == v.id ? null : v,
                              ),
                            ),
                        ],
                      ),
                    ],
                  ],

                  // 3. Diskon Nota Manual
                  const SizedBox(height: 18),
                  Text(
                    'Diskon Nota Manual',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: muted),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _discCtrl,
                          keyboardType: TextInputType.number,
                          onChanged: (v) {
                            final parsed = double.tryParse(v.replaceAll(',', '.')) ?? 0;
                            vm.setOverallDiscount(type: vm.overallDiscType, value: parsed);
                          },
                          decoration: InputDecoration(
                            labelText: vm.overallDiscType == 'percent'
                                ? 'Diskon (%)'
                                : 'Diskon (Rp)',
                            prefixText: vm.overallDiscType == 'percent' ? null : 'Rp ',
                            suffixText: vm.overallDiscType == 'percent' ? '%' : null,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      SizedBox(
                        width: 104,
                        child: NfSlidingSegment(
                          options: const ['nominal', 'percent'],
                          labels: const ['Rp', '%'],
                          selected: vm.overallDiscType,
                          accentColor: const Color(0xFF15803D),
                          height: 48,
                          onSelect: (t) {
                            vm.setOverallDiscount(
                              type: t,
                              value: double.tryParse(_discCtrl.text) ?? 0,
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 7,
                    runSpacing: 7,
                    children: [
                      for (final qp in const [
                        (label: 'Rp 5rb', type: 'nominal', val: 5000.0),
                        (label: 'Rp 10rb', type: 'nominal', val: 10000.0),
                        (label: 'Rp 20rb', type: 'nominal', val: 20000.0),
                        (label: '5%', type: 'percent', val: 5.0),
                        (label: '10%', type: 'percent', val: 10.0),
                        (label: 'Reset', type: 'nominal', val: 0.0),
                      ])
                        PosPillChip(
                          label: qp.label,
                          selected: vm.overallDiscType == qp.type &&
                              vm.overallDiscInput == qp.val &&
                              qp.val > 0,
                          color: const Color(0xFF15803D),
                          compact: true,
                          onTap: () {
                            _discCtrl.text = qp.val > 0 ? '${qp.val.round()}' : '';
                            vm.setOverallDiscount(type: qp.type, value: qp.val);
                          },
                        ),
                    ],
                  ),
                ],
              ),
            ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 8, 18, 14),
                child: PosGradientButton(
                  label: 'Selesai (${formatRupiah(vm.cartNetDue)})',
                  icon: Icons.check_circle_rounded,
                  colors: const [Color(0xFF0F766E), Color(0xFF15803D)],
                  height: 48,
                  onTap: () => Navigator.of(context).pop(),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
