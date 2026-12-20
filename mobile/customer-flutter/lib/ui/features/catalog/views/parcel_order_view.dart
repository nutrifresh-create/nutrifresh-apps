import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/utils/qris_engine.dart';
import '../../../../core/widgets/nf_fruit_image.dart';
import '../../../../core/widgets/nf_glass.dart';
import '../../../../domain/models/member_account.dart';
import '../view_models/shop_view_model.dart';
import 'address_book_sheet.dart';

/// Menu **Pesan Parsel & Paket** 3-langkah persis seperti `web/index.html`:
/// 1. **Pilih Bentuk & Budget** (6 model visual, preset `100rb–500rb`, input Harga Satuan custom, Jumlah Parsel).
/// 2. **Isi Buah & Kartu Ucapan** (`Pilihan Toko` vs `Pilih Sendiri maks 5`, checkbox `Tambah Pita` & `Kartu Ucapan`).
/// 3. **Jadwal & Pengantaran** (`Diantar Kurir` vs `Ambil di Toko`, Tanggal+Jam+5 quick chips termasuk `Ba'da Maghrib`,
///    Alamat Tersimpan, Nama/WA/Instansi, 3 rencana bayar `Konfirmasi WA | Transfer / QRIS | Bayar di Tempat`).
/// Mendukung **+ Tambah Parsel Lain** (multi-item PO) -> langsung submit ke `nf_submit_parcel_order`.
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
  static const _shapes = <(String, String, IconData)>[
    ('Parcel Keranjang', 'Keranjang', Icons.shopping_basket_rounded),
    ('Parcel Piringan', 'Piringan', Icons.rice_bowl_rounded),
    ('Parcel Box', 'Box', Icons.inventory_2_rounded),
    ('Buket Buah', 'Buket Buah', Icons.local_florist_rounded),
    ('Paket Acara', 'Paket Acara', Icons.celebration_rounded),
    ('Parcel Custom', 'Custom', Icons.tune_rounded),
  ];

  static const _budgetPresets = [100000, 150000, 200000, 250000, 300000, 500000];
  static const _timeChips = ['08:00', '09:00', '11:00', '13:00', "Ba'da Maghrib"];
  static const _payPlans = ['Konfirmasi WA', 'Transfer / QRIS', 'Bayar di Tempat'];

  String _parcelType = 'Parcel Keranjang';
  final _customTypeCtrl = TextEditingController();
  int _unitPrice = 100000;
  int _qty = 1;
  String _fruitMode = 'store_pick';
  bool _addRibbon = false;
  bool _addCard = false;
  String _deliveryMode = 'Diantar';
  String _deliveryTime = '08:00';
  String _paymentPlan = 'Konfirmasi WA';
  DateTime _deliveryDate = DateTime.now().add(const Duration(days: 1));
  final List<String> _selectedFruits = [];
  String _fruitSearch = '';
  final List<Map<String, dynamic>> _draftItems = [];
  String? _createdPoCode;

  late final TextEditingController _priceCtrl;
  late final TextEditingController _nameCtrl;
  late final TextEditingController _phoneCtrl;
  final _instCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();
  final _fruitSearchCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _priceCtrl = TextEditingController(text: '$_unitPrice');
    _nameCtrl = TextEditingController(text: widget.member?.name ?? '');
    _phoneCtrl = TextEditingController(text: widget.member?.phone ?? '');
  }

  @override
  void dispose() {
    _priceCtrl.dispose();
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _instCtrl.dispose();
    _noteCtrl.dispose();
    _fruitSearchCtrl.dispose();
    _customTypeCtrl.dispose();
    super.dispose();
  }

  String _fmtDate(DateTime d) {
    final y = d.year.toString().padLeft(4, '0');
    final m = d.month.toString().padLeft(2, '0');
    final day = d.day.toString().padLeft(2, '0');
    return '$y-$m-$day';
  }

  String _fmtDateShort(DateTime d) {
    final y = d.year.toString().padLeft(4, '0');
    final m = d.month.toString().padLeft(2, '0');
    final day = d.day.toString().padLeft(2, '0');
    return '$day/$m/$y';
  }

  int get _currentItemSubtotal => _unitPrice * _qty;

  int get _totalEstimated {
    final draftSum = _draftItems.fold<int>(
      0,
      (s, it) => s + ((it['subtotal'] as num?)?.round() ?? 0),
    );
    return _draftItems.isEmpty ? _currentItemSubtotal : draftSum;
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _deliveryDate,
      firstDate: now,
      lastDate: now.add(const Duration(days: 90)),
    );
    if (picked != null) setState(() => _deliveryDate = picked);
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

  Future<Map<String, dynamic>?> _buildCurrentDraftItem() async {
    if (_unitPrice < 25000) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Harga satuan parsel minimal Rp 25.000.')),
      );
      return null;
    }
    String destAddr = 'Diambil di Toko NutriFresh';
    if (_deliveryMode == 'Diantar') {
      final sel = widget.shopVm.selectedAddress;
      if (sel == null) {
        await AddressBookSheet.show(
          context,
          shopVm: widget.shopVm,
          memberPhone: _phoneCtrl.text.trim(),
          onRequestRelogin: widget.onRequestRelogin,
        );
        if (!mounted || widget.shopVm.selectedAddress == null) return null;
      }
      destAddr = widget.shopVm.selectedAddress!.fullFormatted;
    }

    final addons = <String>[
      if (_addRibbon) 'Tambah Pita',
      if (_addCard) 'Kartu Ucapan',
    ];

    final effectiveType = _parcelType == 'Parcel Custom'
        ? (_customTypeCtrl.text.trim().isNotEmpty
            ? _customTypeCtrl.text.trim()
            : 'Parcel Custom')
        : _parcelType;

    if (_parcelType == 'Parcel Custom' && _customTypeCtrl.text.trim().length < 3) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Isi nama atau bentuk parsel custom terlebih dahulu.'),
        ),
      );
      return null;
    }

    return {
      'itemId': 'POI-${DateTime.now().millisecondsSinceEpoch}',
      'parcelType': effectiveType,
      'unitPrice': _unitPrice,
      'qty': _qty,
      'subtotal': _unitPrice * _qty,
      'addons': addons,
      'fruitChoiceMode':
          _fruitMode == 'pick_stock' && _selectedFruits.isNotEmpty
              ? 'pick_stock'
              : 'store_pick',
      'selectedFruits': _fruitMode == 'pick_stock'
          ? List<String>.from(_selectedFruits)
          : const <String>[],
      'allowAutoReplace': true,
      'note': _noteCtrl.text.trim(),
      'deliveryDate': _fmtDate(_deliveryDate),
      'deliveryTime': _deliveryTime,
      'deliveryMode': _deliveryMode,
      'destinations': [
        {'address': destAddr, 'qty': _qty, 'delivered': false},
      ],
    };
  }

  Future<void> _addAnotherParcel() async {
    final built = await _buildCurrentDraftItem();
    if (built == null || !mounted) return;
    NfMotion.success();
    setState(() {
      _draftItems.add(built);
      _qty = 1;
      _selectedFruits.clear();
      _noteCtrl.clear();
      _customTypeCtrl.clear();
      _addRibbon = false;
      _addCard = false;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          '${built['qty']}× ${built['parcelType']} masuk daftar PO (${_draftItems.length} item).',
        ),
      ),
    );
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

    final itemsToSend = List<Map<String, dynamic>>.from(_draftItems);
    if (itemsToSend.isEmpty) {
      final built = await _buildCurrentDraftItem();
      if (built == null || !mounted) return;
      itemsToSend.add(built);
    }

    try {
      final code = await widget.shopVm.submitParcelOrder(
        customerName: name,
        customerPhone: phone,
        items: itemsToSend,
        institution: _instCtrl.text.trim(),
        note: _noteCtrl.text.trim(),
        paymentPlan: _paymentPlan,
      );
      if (!mounted) return;
      NfMotion.success();
      setState(() {
        _createdPoCode = code;
        _draftItems.clear();
      });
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
    final accent = isDark ? NfColors.mint : widget.mood.accent;
    final solidAccent = widget.mood.accent;

    if (_createdPoCode != null) {
      return ListView(
        physics: const BouncingScrollPhysics(),
        padding: EdgeInsets.fromLTRB(20, widget.topPad + 28, 20, 130),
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
                Icon(Icons.card_giftcard_rounded, size: 56, color: accent),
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
                    color: accent,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  'Pesanan parsel Anda sudah masuk antrean toko. Status & pembayaran bisa dipantau di tab Pesanan.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 13,
                    color: isDark ? NfColors.mutedDark : NfColors.mutedLight,
                  ),
                ),
                const SizedBox(height: 20),
                NfPrimaryButton(
                  label: 'Pantau di Tab Pesanan',
                  accentColor: solidAccent,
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
    final bodyBottomPad = MediaQuery.paddingOf(context).bottom;
    final kbOpen = MediaQuery.viewInsetsOf(context).bottom > 0;

    return Stack(
      fit: StackFit.expand,
      children: [
        ListView(
          physics: const BouncingScrollPhysics(
            parent: AlwaysScrollableScrollPhysics(),
          ),
          padding: EdgeInsets.fromLTRB(
            16,
            widget.topPad + 12,
            16,
            bodyBottomPad + 98,
          ),
          children: [
            Text(
              'Pesan Parsel & Paket',
              style: Theme.of(context).textTheme.headlineMedium,
            ),
            const SizedBox(height: 2),
            Text(
              'Pilih bentuk, budget & jadwal antar — praktis dalam 1 menit',
              style: TextStyle(
                fontSize: 12.5,
                color: isDark ? NfColors.mutedDark : NfColors.mutedLight,
              ),
            ),
            const SizedBox(height: 14),

            // STEP 1: Pilih Bentuk & Budget
            _StepCard(
              step: '1',
              title: 'Pilih Bentuk & Budget',
              cardBg: cardBg,
              isDark: isDark,
              accent: solidAccent,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  GridView.count(
                    crossAxisCount: 3,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    mainAxisSpacing: 8,
                    crossAxisSpacing: 8,
                    childAspectRatio: 1.25,
                    children: [
                      for (final sh in _shapes)
                        NfPressScale(
                          onTap: () {
                            NfMotion.tap();
                            setState(() => _parcelType = sh.$1);
                          },
                          child: AnimatedContainer(
                            duration: NfMotion.fast,
                            decoration: BoxDecoration(
                              color: _parcelType == sh.$1
                                  ? const Color(0xFFB45309)
                                  : (isDark
                                      ? NfColors.elevatedDark
                                      : const Color(0xFFF8FAFC)),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: _parcelType == sh.$1
                                    ? const Color(0xFFB45309)
                                    : (isDark
                                        ? NfColors.hairlineDark
                                        : NfColors.hairlineLight),
                              ),
                            ),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  sh.$3,
                                  size: 20,
                                  color: _parcelType == sh.$1
                                      ? Colors.white
                                      : const Color(0xFFB45309),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  sh.$2,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w800,
                                    color: _parcelType == sh.$1
                                        ? Colors.white
                                        : (isDark
                                            ? NfColors.inkDark
                                            : NfColors.inkLight),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                  AnimatedSize(
                    duration: NfMotion.medium,
                    curve: NfMotion.glide,
                    alignment: Alignment.topCenter,
                    child: _parcelType != 'Parcel Custom'
                        ? const SizedBox.shrink()
                        : Padding(
                            padding: const EdgeInsets.only(top: 12),
                            child: _BoxField(
                              controller: _customTypeCtrl,
                              label:
                                  'Tulis bentuk / konsep parsel custom (mis. Hantaran Lamaran, Buah + Madu)...',
                              isDark: isDark,
                            ),
                          ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Pilih Budget per Parsel',
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: solidAccent.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(99),
                        ),
                        child: Text(
                          'Min. Rp 100.000',
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                            color: accent,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final b in _budgetPresets)
                        ChoiceChip(
                          label: Text('${(b / 1000).round()}rb'),
                          selected: _unitPrice == b,
                          onSelected: (_) {
                            NfMotion.tap();
                            setState(() {
                              _unitPrice = b;
                              _priceCtrl.text = '$b';
                            });
                          },
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Harga Satuan (Rp)',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: isDark
                                    ? NfColors.mutedDark
                                    : NfColors.mutedLight,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Container(
                              height: 44,
                              padding: const EdgeInsets.symmetric(horizontal: 12),
                              decoration: BoxDecoration(
                                color: isDark
                                    ? NfColors.elevatedDark
                                    : const Color(0xFFF8FAFC),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: isDark
                                      ? NfColors.hairlineDark
                                      : NfColors.hairlineLight,
                                ),
                              ),
                              alignment: Alignment.centerLeft,
                              child: TextField(
                                controller: _priceCtrl,
                                keyboardType: TextInputType.number,
                                inputFormatters: [
                                  FilteringTextInputFormatter.digitsOnly,
                                ],
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 15,
                                ),
                                decoration: const InputDecoration(
                                  border: InputBorder.none,
                                  isDense: true,
                                ),
                                onChanged: (v) {
                                  final parsed = int.tryParse(v);
                                  if (parsed != null && parsed >= 0) {
                                    setState(() => _unitPrice = parsed);
                                  }
                                },
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 14),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Jumlah Parsel',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: isDark
                                  ? NfColors.mutedDark
                                  : NfColors.mutedLight,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Row(
                            children: [
                              _MiniBtn(
                                icon: Icons.remove_rounded,
                                isDark: isDark,
                                onTap: _qty > 1
                                    ? () => setState(() => _qty--)
                                    : null,
                              ),
                              SizedBox(
                                width: 38,
                                child: Text(
                                  '$_qty',
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                              _MiniBtn(
                                icon: Icons.add_rounded,
                                isDark: isDark,
                                onTap: () => setState(() => _qty++),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            // STEP 2: Isi Buah & Kartu Ucapan
            _StepCard(
              step: '2',
              title: 'Isi Buah & Kartu Ucapan',
              cardBg: cardBg,
              isDark: isDark,
              accent: solidAccent,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  NfSlidingSegment(
                    options: const ['store_pick', 'pick_stock'],
                    labels: const ['Pilihan Toko', 'Pilih Sendiri (maks 5)'],
                    selected: _fruitMode,
                    accentColor: solidAccent,
                    fontSize: 11.2,
                    onSelect: (v) => setState(() => _fruitMode = v),
                  ),
                  AnimatedSize(
                    duration: NfMotion.medium,
                    curve: NfMotion.glide,
                    alignment: Alignment.topCenter,
                    child: _fruitMode != 'pick_stock'
                        ? const SizedBox.shrink()
                        : Padding(
                            padding: const EdgeInsets.only(top: 10),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                TextField(
                                  controller: _fruitSearchCtrl,
                                  onChanged: (v) =>
                                      setState(() => _fruitSearch = v),
                                  decoration: InputDecoration(
                                    isDense: true,
                                    prefixIcon: const Icon(
                                      Icons.search_rounded,
                                      size: 18,
                                    ),
                                    hintText:
                                        'Cari buah (${_selectedFruits.length}/5 dipilih)',
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 6,
                                  children: [
                                    for (final p in availableFruits.take(24))
                                      FilterChip(
                                        avatar: ClipOval(
                                          child: SizedBox(
                                            width: 22,
                                            height: 22,
                                            child: NfFruitImage(
                                              url: p.imgUrl,
                                              loaderSize: 12,
                                              fallbackIconSize: 13,
                                            ),
                                          ),
                                        ),
                                        label: Text(
                                          p.cleanName,
                                          style: const TextStyle(fontSize: 11.5),
                                        ),
                                        selected: _selectedFruits
                                            .contains(p.cleanName),
                                        onSelected: (_) =>
                                            _toggleFruit(p.cleanName),
                                      ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 10,
                    runSpacing: 6,
                    children: [
                      FilterChip(
                        avatar: const Icon(Icons.loyalty_rounded, size: 15),
                        label: const Text('Tambah Pita'),
                        selected: _addRibbon,
                        onSelected: (v) => setState(() => _addRibbon = v),
                      ),
                      FilterChip(
                        avatar: const Icon(Icons.mail_outline_rounded, size: 15),
                        label: const Text('Kartu Ucapan'),
                        selected: _addCard,
                        onSelected: (v) => setState(() => _addCard = v),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: isDark
                          ? NfColors.elevatedDark
                          : const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: isDark
                            ? NfColors.hairlineDark
                            : NfColors.hairlineLight,
                      ),
                    ),
                    child: TextField(
                      controller: _noteCtrl,
                      maxLines: 2,
                      decoration: const InputDecoration(
                        border: InputBorder.none,
                        hintText:
                            'Opsional: Tulis kalimat kartu ucapan, warna pita, atau pantangan buah...',
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            // STEP 3: Jadwal & Pengantaran
            _StepCard(
              step: '3',
              title: 'Jadwal & Pengantaran',
              trailingBadge: widget.member != null
                  ? 'Akun Member terisi'
                  : null,
              cardBg: cardBg,
              isDark: isDark,
              accent: solidAccent,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  NfSlidingSegment(
                    options: const ['Diantar', 'Ambil di Toko'],
                    labels: const ['Diantar Kurir', 'Ambil di Toko'],
                    selected: _deliveryMode,
                    accentColor: solidAccent,
                    onSelect: (v) => setState(() => _deliveryMode = v),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: InkWell(
                          onTap: _pickDate,
                          borderRadius: BorderRadius.circular(12),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 11,
                            ),
                            decoration: BoxDecoration(
                              color: isDark
                                  ? NfColors.elevatedDark
                                  : const Color(0xFFF8FAFC),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: isDark
                                    ? NfColors.hairlineDark
                                    : NfColors.hairlineLight,
                              ),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  _fmtDateShort(_deliveryDate),
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 13,
                                  ),
                                ),
                                const Icon(Icons.calendar_today_outlined, size: 16),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 11,
                        ),
                        decoration: BoxDecoration(
                          color: isDark
                              ? NfColors.elevatedDark
                              : const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: isDark
                                ? NfColors.hairlineDark
                                : NfColors.hairlineLight,
                          ),
                        ),
                        child: Text(
                          _deliveryTime,
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 13,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final tc in _timeChips)
                        ChoiceChip(
                          label: Text(tc, style: const TextStyle(fontSize: 11.5)),
                          selected: _deliveryTime == tc,
                          onSelected: (_) {
                            NfMotion.tap();
                            setState(() => _deliveryTime = tc);
                          },
                        ),
                    ],
                  ),
                  if (_deliveryMode == 'Diantar') ...[
                    const SizedBox(height: 12),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(Icons.location_on_outlined, color: accent),
                      title: Text(
                        selAddr != null
                            ? '${selAddr.label}${selAddr.isDefault ? ' (Utama)' : ''}'
                            : 'Pilih Alamat Pengantaran',
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      subtitle: Text(
                        selAddr?.address ??
                            'Ketuk untuk memilih dari peta / buku alamat',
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
                  ],
                  const SizedBox(height: 6),
                  _BoxField(
                    controller: _nameCtrl,
                    label: 'Nama Pemesan *',
                    isDark: isDark,
                  ),
                  const SizedBox(height: 8),
                  _BoxField(
                    controller: _phoneCtrl,
                    label: 'Nomor WhatsApp *',
                    isDark: isDark,
                    keyboardType: TextInputType.phone,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  ),
                  const SizedBox(height: 8),
                  _BoxField(
                    controller: _instCtrl,
                    label: 'Opsional: Nama instansi / acara',
                    isDark: isDark,
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Rencana Pembayaran',
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 8),
                  NfSlidingSegment(
                    options: _payPlans,
                    selected: _paymentPlan,
                    accentColor: solidAccent,
                    fontSize: 10.5,
                    onSelect: (v) => setState(() => _paymentPlan = v),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            // Multi-item PO bar (+ Tambah Parsel Lain)
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: cardBg,
                borderRadius: BorderRadius.circular(18),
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
                            const Text(
                              'Mau pesan lebih dari 1 jenis parsel?',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              'Subtotal item ini: ${formatRupiah(_currentItemSubtotal)}',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w800,
                                color: accent,
                              ),
                            ),
                          ],
                        ),
                      ),
                      OutlinedButton.icon(
                        onPressed: _addAnotherParcel,
                        icon: const Icon(Icons.add_rounded, size: 16),
                        label: const Text('Tambah'),
                      ),
                    ],
                  ),
                  if (_draftItems.isNotEmpty) ...[
                    const Divider(height: 16),
                    for (var i = 0; i < _draftItems.length; i++)
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${_draftItems[i]['qty']}× ${_draftItems[i]['parcelType']} (${formatRupiah(_draftItems[i]['subtotal'] as num)})',
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            icon: const Icon(
                              Icons.delete_outline_rounded,
                              size: 18,
                              color: NfColors.danger,
                            ),
                            onPressed: () =>
                                setState(() => _draftItems.removeAt(i)),
                          ),
                        ],
                      ),
                  ],
                ],
              ),
            ),
          ],
        ),

        // Sticky bar Total Estimasi + Pesan Parsel: tepat di atas floating dock (tanpa double SafeArea!)
        // Otomatis turun & memudar halus saat keyboard sedang terbuka agar tidak menutupi kolom isian.
        Positioned(
          left: 16,
          right: 16,
          bottom: bodyBottomPad + 8,
          child: IgnorePointer(
            ignoring: kbOpen,
            child: AnimatedSlide(
              duration: const Duration(milliseconds: 260),
              curve: NfMotion.glide,
              offset: kbOpen ? const Offset(0, 0.5) : Offset.zero,
              child: AnimatedOpacity(
                duration: const Duration(milliseconds: 220),
                opacity: kbOpen ? 0.0 : 1.0,
                child: NfGlassSurface(
                  borderRadius: BorderRadius.circular(22),
                  blur: 20,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  tintColor: isDark
                      ? NfColors.surfaceDark.withValues(alpha: 0.94)
                      : Colors.white.withValues(alpha: 0.96),
                  child: Row(
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'Total Estimasi',
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w600,
                              color: isDark
                                  ? NfColors.mutedDark
                                  : NfColors.mutedLight,
                            ),
                          ),
                          AnimatedSwitcher(
                            duration: NfMotion.fast,
                            transitionBuilder: (child, anim) => FadeTransition(
                              opacity: anim,
                              child: ScaleTransition(
                                scale: Tween<double>(begin: 0.92, end: 1.0)
                                    .animate(anim),
                                child: child,
                              ),
                            ),
                            child: Text(
                              formatRupiah(_totalEstimated),
                              key: ValueKey('tot_$_totalEstimated'),
                              style: TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w800,
                                color: accent,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: NfPrimaryButton(
                          label: 'Pesan Parsel',
                          height: 44,
                          accentColor: solidAccent,
                          isLoading: widget.shopVm.isSubmittingOrder,
                          onPressed: _submit,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _StepCard extends StatelessWidget {
  const _StepCard({
    required this.step,
    required this.title,
    this.trailingBadge,
    required this.cardBg,
    required this.isDark,
    required this.accent,
    required this.child,
  });

  final String step;
  final String title;
  final String? trailingBadge;
  final Color cardBg;
  final bool isDark;
  final Color accent;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(15),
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
          Row(
            children: [
              Container(
                width: 24,
                height: 24,
                decoration: BoxDecoration(
                  color: accent,
                  borderRadius: BorderRadius.circular(99),
                ),
                alignment: Alignment.center,
                child: Text(
                  step,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              if (trailingBadge != null)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(
                    trailingBadge!,
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      color: isDark ? NfColors.mint : accent,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }
}

class _BoxField extends StatelessWidget {
  const _BoxField({
    required this.controller,
    required this.label,
    required this.isDark,
    this.keyboardType,
    this.inputFormatters,
  });

  final TextEditingController controller;
  final String label;
  final bool isDark;
  final TextInputType? keyboardType;
  final List<TextInputFormatter>? inputFormatters;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: isDark ? NfColors.elevatedDark : const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isDark ? NfColors.hairlineDark : NfColors.hairlineLight,
        ),
      ),
      child: TextField(
        controller: controller,
        keyboardType: keyboardType,
        inputFormatters: inputFormatters,
        decoration: InputDecoration(
          border: InputBorder.none,
          hintText: label,
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(vertical: 11),
        ),
      ),
    );
  }
}

class _MiniBtn extends StatelessWidget {
  const _MiniBtn({
    required this.icon,
    required this.isDark,
    required this.onTap,
  });

  final IconData icon;
  final bool isDark;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return NfPressScale(
      onTap: onTap,
      scale: 0.90,
      child: Container(
        width: 38,
        height: 44,
        decoration: BoxDecoration(
          color: isDark ? NfColors.elevatedDark : const Color(0xFFF8FAFC),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isDark ? NfColors.hairlineDark : NfColors.hairlineLight,
          ),
        ),
        child: Icon(icon, size: 18),
      ),
    );
  }
}
