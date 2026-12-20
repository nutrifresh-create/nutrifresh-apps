import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/utils/qris_engine.dart';
import '../../../../core/widgets/nf_glass.dart';
import '../../../../core/widgets/nf_underline_field.dart';
import '../../../../domain/models/member_account.dart';
import '../view_models/shop_view_model.dart';
import 'address_book_sheet.dart';

/// Menu **Pesan Parsel (Pre-Order)** pengganti tab `Kategori`.
/// Terhubung langsung ke RPC produksi `nf_submit_parcel_order` (sama dengan `web/index.html`).
class ParcelOrderView extends StatefulWidget {
  const ParcelOrderView({
    super.key,
    required this.shopVm,
    required this.mood,
    required this.topPad,
    this.member,
    required this.onOrderSubmitted,
    this.onRequestRelogin,
  });

  final ShopViewModel shopVm;
  final NfCategoryMood mood;
  final double topPad;
  final MemberAccount? member;
  final VoidCallback onOrderSubmitted;
  final VoidCallback? onRequestRelogin;

  @override
  State<ParcelOrderView> createState() => _ParcelOrderViewState();
}

class _ParcelOrderViewState extends State<ParcelOrderView> {
  static const _parcelTypes = [
    'Parcel Keranjang',
    'Box Eksklusif',
    'Hampers Premium',
    'Parcel Besar',
  ];

  static const _budgetPresets = [150000, 250000, 350000, 500000, 750000, 1000000];

  String _parcelType = 'Parcel Keranjang';
  int _unitPrice = 250000;
  int _qty = 1;
  String _fruitMode = 'store_pick'; // 'store_pick' | 'pick_stock'
  String _deliveryMode = 'Diantar'; // 'Diantar' | 'Ambil di Toko'
  String _paymentPlan = 'Konfirmasi WA';
  DateTime _deliveryDate = DateTime.now().add(const Duration(days: 1));
  final List<String> _selectedFruits = [];
  String _fruitSearch = '';
  String? _createdPoCode;

  late final TextEditingController _nameCtrl;
  late final TextEditingController _phoneCtrl;
  final _instCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();
  final _fruitSearchCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.member?.name ?? '');
    _phoneCtrl = TextEditingController(text: widget.member?.phone ?? '');
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _instCtrl.dispose();
    _noteCtrl.dispose();
    _fruitSearchCtrl.dispose();
    super.dispose();
  }

  String _fmtDate(DateTime d) {
    final y = d.year.toString().padLeft(4, '0');
    final m = d.month.toString().padLeft(2, '0');
    final day = d.day.toString().padLeft(2, '0');
    return '$y-$m-$day';
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _deliveryDate,
      firstDate: now,
      lastDate: now.add(const Duration(days: 90)),
    );
    if (picked != null) {
      setState(() => _deliveryDate = picked);
    }
  }

  void _toggleFruit(String name) {
    NfMotion.tap();
    setState(() {
      if (_selectedFruits.contains(name)) {
        _selectedFruits.remove(name);
      } else if (_selectedFruits.length < 5) {
        _selectedFruits.add(name);
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Maksimal pilih 5 jenis buah agar komposisi pas.'),
          ),
        );
      }
    });
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    final name = _nameCtrl.text.trim();
    final phone = _phoneCtrl.text.replaceAll(RegExp(r'\D'), '');
    if (name.length < 2) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Nama pemesan wajib diisi.')),
      );
      return;
    }
    if (phone.length < 10) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Nomor WhatsApp minimal 10 digit.')),
      );
      return;
    }

    String destAddr = 'Diambil di Toko NutriFresh';
    if (_deliveryMode == 'Diantar') {
      final sel = widget.shopVm.selectedAddress;
      if (sel == null) {
        await AddressBookSheet.show(
          context,
          shopVm: widget.shopVm,
          memberPhone: phone,
          onRequestRelogin: widget.onRequestRelogin,
        );
        if (!mounted || widget.shopVm.selectedAddress == null) return;
      }
      destAddr = widget.shopVm.selectedAddress!.fullFormatted;
    }

    final item = <String, dynamic>{
      'itemId': 'POI-${DateTime.now().millisecondsSinceEpoch}',
      'parcelType': _parcelType,
      'unitPrice': _unitPrice,
      'qty': _qty,
      'subtotal': _unitPrice * _qty,
      'addons': const <String>[],
      'fruitChoiceMode':
          _fruitMode == 'pick_stock' && _selectedFruits.isNotEmpty
              ? 'pick_stock'
              : 'store_pick',
      'selectedFruits':
          _fruitMode == 'pick_stock' ? List<String>.from(_selectedFruits) : const <String>[],
      'allowAutoReplace': true,
      'note': _noteCtrl.text.trim(),
      'deliveryDate': _fmtDate(_deliveryDate),
      'deliveryTime': '09:00',
      'deliveryMode': _deliveryMode,
      'destinations': [
        {'address': destAddr, 'qty': _qty, 'delivered': false},
      ],
    };

    try {
      final code = await widget.shopVm.submitParcelOrder(
        customerName: name,
        customerPhone: phone,
        items: [item],
        institution: _instCtrl.text.trim(),
        note: _noteCtrl.text.trim(),
        paymentPlan: _paymentPlan,
      );
      if (!mounted) return;
      NfMotion.success();
      setState(() => _createdPoCode = code);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            e.toString().replaceFirst(RegExp(r'^Exception:\s*'), ''),
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? NfColors.surfaceDark : Colors.white;
    final accent = widget.mood.accent;

    if (_createdPoCode != null) {
      return ListView(
        physics: const BouncingScrollPhysics(),
        padding: EdgeInsets.fromLTRB(20, widget.topPad + 28, 20, 120),
        children: [
          Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: cardBg,
              borderRadius: BorderRadius.circular(26),
              border: Border.all(
                color: isDark ? NfColors.hairlineDark : NfColors.hairlineLight,
              ),
            ),
            child: Column(
              children: [
                Icon(
                  Icons.card_giftcard_rounded,
                  size: 56,
                  color: isDark ? NfColors.mint : accent,
                ),
                const SizedBox(height: 12),
                Text(
                  'Pre-Order Parsel Terkirim',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.headlineMedium,
                ),
                const SizedBox(height: 6),
                Text(
                  'Kode #$_createdPoCode',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: isDark ? NfColors.mint : accent,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  'Tim toko akan menyiapkan $_qty× $_parcelType (${formatRupiah(_unitPrice * _qty)}) sesuai jadwal ${_fmtDate(_deliveryDate)}.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 13,
                    color: isDark ? NfColors.mutedDark : NfColors.mutedLight,
                  ),
                ),
                const SizedBox(height: 20),
                NfPrimaryButton(
                  label: 'Pantau di Tab Pesanan',
                  accentColor: accent,
                  onPressed: widget.onOrderSubmitted,
                ),
                const SizedBox(height: 8),
                TextButton(
                  onPressed: () => setState(() => _createdPoCode = null),
                  child: const Text('Buat Pesanan Parsel Lain'),
                ),
              ],
            ),
          ),
        ],
      );
    }

    final availableFruits = widget.shopVm.allProducts
        .where((p) => !p.isJuice && !p.isParcel && !p.isPromo)
        .where((p) {
          final q = _fruitSearch.trim().toLowerCase();
          if (q.isEmpty) return true;
          return _selectedFruits.contains(p.cleanName) ||
              p.cleanName.toLowerCase().contains(q);
        })
        .toList(growable: false);

    final selAddr = widget.shopVm.selectedAddress;

    return ListView(
      physics: const BouncingScrollPhysics(
        parent: AlwaysScrollableScrollPhysics(),
      ),
      padding: EdgeInsets.fromLTRB(16, widget.topPad + 10, 16, 128),
      children: [
        // Hero card editorial Parsel
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                const Color(0xFF255F6E),
                Color.lerp(const Color(0xFF255F6E), NfColors.forest, 0.55)!,
              ],
            ),
          ),
          child: const Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.card_giftcard_rounded, color: Colors.white, size: 22),
                  SizedBox(width: 8),
                  Text(
                    'PRE-ORDER PARSEL & HAMPERS',
                    style: TextStyle(
                      color: Colors.white70,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.9,
                    ),
                  ),
                ],
              ),
              SizedBox(height: 8),
              Text(
                'Dirakit Segar Sesuai Budget Anda',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 21,
                  height: 1.15,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.5,
                ),
              ),
              SizedBox(height: 4),
              Text(
                'Cocok untuk bingkisan, acara kantor, atau menjenguk kerabat.',
                style: TextStyle(color: Colors.white70, fontSize: 12.5),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // 1. Model Kemasan & Budget
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(
              color: isDark ? NfColors.hairlineDark : NfColors.hairlineLight,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Model Kemasan',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final t in _parcelTypes)
                    ChoiceChip(
                      label: Text(t),
                      selected: _parcelType == t,
                      onSelected: (_) {
                        NfMotion.tap();
                        setState(() => _parcelType = t);
                      },
                    ),
                ],
              ),
              const SizedBox(height: 16),
              Text(
                'Budget per Parsel',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final b in _budgetPresets)
                    ChoiceChip(
                      label: Text(
                        b >= 1000000
                            ? 'Rp ${(b / 1000000).toStringAsFixed(0)} Jt'
                            : 'Rp ${(b / 1000).round()}K',
                      ),
                      selected: _unitPrice == b,
                      onSelected: (_) {
                        NfMotion.tap();
                        setState(() => _unitPrice = b);
                      },
                    ),
                ],
              ),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Jumlah Parsel',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  Row(
                    children: [
                      NfGlassIconButton(
                        size: 36,
                        onTap: _qty > 1 ? () => setState(() => _qty--) : null,
                        child: const Icon(Icons.remove_rounded, size: 18),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        child: Text(
                          '$_qty',
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      NfGlassIconButton(
                        size: 36,
                        onTap: () => setState(() => _qty++),
                        child: const Icon(Icons.add_rounded, size: 18),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // 2. Pilihan Isi Buah
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(
              color: isDark ? NfColors.hairlineDark : NfColors.hairlineLight,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Isi Buah Parsel',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 10),
              NfSlidingSegment(
                options: const ['store_pick', 'pick_stock'],
                labels: const ['Dipilihkan Toko', 'Pilih Buah (maks 5)'],
                selected: _fruitMode,
                accentColor: accent,
                onSelect: (v) => setState(() => _fruitMode = v),
              ),
              if (_fruitMode == 'pick_stock') ...[
                const SizedBox(height: 12),
                NfUnderlineField(
                  controller: _fruitSearchCtrl,
                  label: 'Cari buah (${_selectedFruits.length}/5 dipilih)',
                  icon: Icons.search_rounded,
                  onChanged: (v) => setState(() => _fruitSearch = v),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final p in availableFruits.take(24))
                      FilterChip(
                        label: Text(
                          p.cleanName,
                          style: const TextStyle(fontSize: 11.5),
                        ),
                        selected: _selectedFruits.contains(p.cleanName),
                        onSelected: (_) => _toggleFruit(p.cleanName),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),

        // 3. Pengiriman, Jadwal & Pemesan
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(
              color: isDark ? NfColors.hairlineDark : NfColors.hairlineLight,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              NfSlidingSegment(
                options: const ['Diantar', 'Ambil di Toko'],
                selected: _deliveryMode,
                accentColor: accent,
                onSelect: (v) => setState(() => _deliveryMode = v),
              ),
              const SizedBox(height: 12),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(Icons.calendar_today_rounded, color: accent),
                title: const Text(
                  'Tanggal Kirim / Ambil',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                ),
                subtitle: Text(_fmtDate(_deliveryDate)),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: _pickDate,
              ),
              if (_deliveryMode == 'Diantar')
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.location_on_outlined, color: accent),
                  title: Text(
                    selAddr != null
                        ? selAddr.label
                        : 'Pilih Alamat Pengiriman',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  subtitle: Text(
                    selAddr?.address ?? 'Ketuk untuk memilih dari peta / buku alamat',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12),
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => AddressBookSheet.show(
                    context,
                    shopVm: widget.shopVm,
                    memberPhone: _phoneCtrl.text.trim(),
                    onRequestRelogin: widget.onRequestRelogin,
                  ),
                ),
              const SizedBox(height: 8),
              NfUnderlineField(
                controller: _nameCtrl,
                label: 'Nama Pemesan',
                icon: Icons.person_outline_rounded,
              ),
              const SizedBox(height: 10),
              NfUnderlineField(
                controller: _phoneCtrl,
                label: 'Nomor WhatsApp Aktif',
                icon: Icons.phone_android_rounded,
                keyboardType: TextInputType.phone,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              ),
              const SizedBox(height: 10),
              NfUnderlineField(
                controller: _instCtrl,
                label: 'Instansi / Perusahaan (Opsional)',
                icon: Icons.business_outlined,
              ),
              const SizedBox(height: 10),
              NfUnderlineField(
                controller: _noteCtrl,
                label: 'Ucapan Kartu / Permintaan Khusus',
                icon: Icons.edit_note_rounded,
              ),
              const SizedBox(height: 14),
              NfSlidingSegment(
                options: const ['Konfirmasi WA', 'Transfer / QRIS'],
                selected: _paymentPlan,
                accentColor: accent,
                onSelect: (v) => setState(() => _paymentPlan = v),
              ),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Estimasi Total PO',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  Text(
                    formatRupiah(_unitPrice * _qty),
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                      color: isDark ? NfColors.mint : accent,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              NfPrimaryButton(
                label: 'Kirim Pre-Order Parsel',
                accentColor: accent,
                isLoading: widget.shopVm.isSubmittingOrder,
                onPressed: _submit,
              ),
            ],
          ),
        ),
      ],
    );
  }
}
