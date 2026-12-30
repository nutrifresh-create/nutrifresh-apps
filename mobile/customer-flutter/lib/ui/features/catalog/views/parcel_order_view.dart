import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/utils/qris_engine.dart';
import '../../../../core/widgets/nf_fruit_image.dart';
import '../../../../core/widgets/nf_glass.dart';
import '../../../../domain/models/member_account.dart';
import '../../../../domain/models/store_models.dart';
import '../../auth/view_models/auth_view_model.dart';
import '../view_models/shop_view_model.dart';
import 'address_book_sheet.dart';

/// Controller ringan agar tombol Kembali sistem (`PopScope`) di `ShopShellView`
/// mundur 1 langkah wizard (`Step 3 -> 2 -> 1`) sebelum kembali ke Beranda!
class ParcelWizardController {
  bool Function()? _onStepBack;
  void attach(bool Function() fn) => _onStepBack = fn;
  void detach() => _onStepBack = null;
  bool stepBack() => _onStepBack?.call() ?? false;
}

/// Form **Pesan Parsel & Paket** bertahap **3 Langkah** (ramah orang awam + auto-save draft!):
/// 1. **Bentuk & Budget** (Grid 2×3 rapat tanpa celah kosong, input `Custom` tepat di bawahnya, preset per jenis).
/// 2. **Isi Buah & Kartu Ucapan** (`Pilihan Toko` vs `Pilih Sendiri`, pita/kartu ucapan, catatan).
/// 3. **Jadwal & Pengantaran** (label jelas di atas setiap kolom, jadwal, alamat + pecah tujuan, bayar, `+ Tambah Parsel Lain`).
class ParcelOrderView extends StatefulWidget {
  const ParcelOrderView({
    super.key,
    required this.shopVm,
    required this.mood,
    required this.topPad,
    this.member,
    this.wizardController,
    required this.onOrderSubmitted,
    this.onRequestRelogin,
    this.onRequireMemberAuth,
  });

  final ShopViewModel shopVm;
  final NfCategoryMood mood;
  final double topPad;
  final MemberAccount? member;
  final ParcelWizardController? wizardController;
  final VoidCallback onOrderSubmitted;
  final VoidCallback? onRequestRelogin;
  final Future<MemberAccount?> Function({
    AuthMode initialMode,
    String? contextTitle,
    String? contextBanner,
    String? fallbackWaLabel,
    VoidCallback? onFallbackWa,
  })? onRequireMemberAuth;

  @override
  State<ParcelOrderView> createState() => _ParcelOrderViewState();
}

class _ParcelOrderViewState extends State<ParcelOrderView> {
  static const _shapes = <(String, String, IconData)>[
    ('Parcel Keranjang', 'Keranjang', Icons.shopping_basket_rounded),
    ('Parcel Piringan', 'Piringan', Icons.rice_bowl_rounded),
    ('Parcel Box', 'Box', Icons.inventory_2_rounded),
    ('Buket Buah', 'Buket Buah', Icons.local_florist_rounded),
    ('Paket Buah Acara', 'Paket Acara', Icons.celebration_rounded),
    ('Custom', 'Custom', Icons.tune_rounded),
  ];

  static const _stepTitles = [
    'Bentuk & Budget',
    'Isi Buah & Ucapan',
    'Jadwal & Antar',
  ];

  static const _timeChips = ['08:00', '09:00', '11:00', '13:00', "Ba'da Maghrib"];
  // Nilai dikirim persis sesuai `supabase/sql/patch_v152_po_integrated_chat_photo.sql`
  static const _payPlans = [
    'Konfirmasi WA',
    'Transfer / QRIS',
    'Bayar Saat Ambil / Antar',
  ];
  static const _payPlanLabels = [
    'Konfirmasi WA',
    'Transfer / QRIS',
    'Bayar di Tempat',
  ];

  ParcelTypeConfig get _activeCfg => ParcelTypeConfig.forKey(_parcelType);

  int _step = 0;
  int _prevStep = 0;
  String _parcelType = 'Parcel Keranjang';
  final _customTypeCtrl = TextEditingController();
  int _unitPrice = 120000;
  int _qty = 1;
  String _fruitMode = 'store_pick';
  bool _allowAutoReplace = true;
  bool _addRibbon = false;
  bool _addCard = false;
  String _deliveryMode = 'Diantar';
  String _deliveryTime = '08:00';
  String _paymentPlan = 'Konfirmasi WA';
  DateTime _deliveryDate = DateTime.now().add(const Duration(days: 1));
  final List<String> _selectedFruits = [];
  String _fruitSearch = '';
  final List<Map<String, dynamic>> _draftItems = [];
  final List<Map<String, dynamic>> _extraDestinations = [];
  String? _createdPoCode;
  String _lastPoSummary = '';
  bool _draftLoaded = false;
  Timer? _saveTimer;

  final _scrollCtrl = ScrollController();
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
    widget.wizardController?.attach(_handleBackStep);
    widget.shopVm.addListener(_consumePrefillIfAny);
    _restoreDraft().then((_) {
      if (mounted) _consumePrefillIfAny();
    });
    for (final c in [
      _customTypeCtrl,
      _priceCtrl,
      _nameCtrl,
      _phoneCtrl,
      _instCtrl,
      _noteCtrl,
    ]) {
      c.addListener(_scheduleSaveDraft);
    }
  }

  @override
  void didUpdateWidget(covariant ParcelOrderView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.wizardController != widget.wizardController) {
      oldWidget.wizardController?.detach();
      widget.wizardController?.attach(_handleBackStep);
    }
    if (_nameCtrl.text.isEmpty && (widget.member?.name.isNotEmpty ?? false)) {
      _nameCtrl.text = widget.member!.name;
    }
    if (_phoneCtrl.text.isEmpty && (widget.member?.phone.isNotEmpty ?? false)) {
      _phoneCtrl.text = widget.member!.phone;
    }
  }

  @override
  void dispose() {
    widget.shopVm.removeListener(_consumePrefillIfAny);
    if (_saveTimer?.isActive == true) {
      _saveTimer?.cancel();
      _persistDraftNow();
    } else {
      _saveTimer?.cancel();
    }
    widget.wizardController?.detach();
    _scrollCtrl.dispose();
    _priceCtrl.dispose();
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _instCtrl.dispose();
    _noteCtrl.dispose();
    _fruitSearchCtrl.dispose();
    _customTypeCtrl.dispose();
    super.dispose();
  }

  String _normalizeDeliveryMode(String raw) {
    final low = raw.trim().toLowerCase();
    if (low == 'diambil' || low.contains('ambil')) return 'Diambil';
    return 'Diantar';
  }

  String _normalizePayPlan(String raw) {
    final low = raw.trim().toLowerCase();
    if (low.contains('tempat') || low.contains('ambil') || low.contains('cod') || low.contains('tunai')) {
      return 'Bayar Saat Ambil / Antar';
    }
    if (low.contains('transfer') || low.contains('qris')) return 'Transfer / QRIS';
    return 'Konfirmasi WA';
  }

  void _consumePrefillIfAny() {
    final pre = widget.shopVm.consumeParcelPrefill();
    if (pre == null || !mounted) return;
    setState(() {
      _createdPoCode = null;
      final rawItems = pre['draftItems'];
      if (rawItems is List && rawItems.isNotEmpty) {
        final first = rawItems.first is Map
            ? Map<String, dynamic>.from(rawItems.first as Map)
            : <String, dynamic>{};
        final pType = '${first['parcelType'] ?? first['parcelName'] ?? 'Parcel Keranjang'}'.trim();
        final isKnown = _shapes.any((s) => s.$1 == pType);
        _parcelType = isKnown ? pType : 'Custom';
        _customTypeCtrl.text = isKnown ? '' : pType;
        final cfg = _activeCfg;
        final pBudget = ((first['unitPrice'] ?? first['budget']) as num?)?.round() ?? cfg.defaultBudget;
        _unitPrice = cfg.snapBudget(pBudget);
        _priceCtrl.text = '$_unitPrice';
        _qty = ((first['qty'] as num?)?.round() ?? 1).clamp(1, 999);
        _noteCtrl.text = '${first['note'] ?? pre['note'] ?? ''}'.trim();
        _deliveryMode = _normalizeDeliveryMode('${first['deliveryMode'] ?? pre['deliveryMode'] ?? 'Diantar'}');
        if (rawItems.length > 1) {
          _draftItems
            ..clear()
            ..addAll(
              rawItems
                  .skip(1)
                  .whereType<Map>()
                  .map((e) => Map<String, dynamic>.from(e)),
            );
        }
      } else if (pre['parcelType'] != null) {
        final pType = '${pre['parcelType']}'.trim();
        final isKnown = _shapes.any((s) => s.$1 == pType);
        _parcelType = isKnown ? pType : 'Custom';
        _customTypeCtrl.text = isKnown ? '' : pType;
        final cfg = _activeCfg;
        final pBudget = (pre['unitPrice'] as num?)?.round() ?? cfg.defaultBudget;
        _unitPrice = cfg.snapBudget(pBudget);
        _priceCtrl.text = '$_unitPrice';
      }
      _prevStep = _step;
      _step = 0;
    });
    NfToast.show(context, 'Formulir PO Parsel terisi otomatis!', isSuccess: true);
    _scheduleSaveDraft();
  }

  bool _handleBackStep() {
    if (_createdPoCode != null) return false;
    if (_step > 0) {
      _goToStep(_step - 1);
      return true;
    }
    return false;
  }

  void _goToStep(int next) {
    final clamped = next.clamp(0, 2);
    if (clamped == _step) return;
    NfMotion.tap();
    FocusScope.of(context).unfocus();
    setState(() {
      _prevStep = _step;
      _step = clamped;
    });
    if (_scrollCtrl.hasClients) {
      _scrollCtrl.animateTo(
        0,
        duration: NfMotion.d(const Duration(milliseconds: 240)),
        curve: NfMotion.glide,
      );
    }
    _scheduleSaveDraft();
  }

  Future<void> _restoreDraft() async {
    final d = await widget.shopVm.readParcelDraft();
    if (!mounted) return;
    if (d.isEmpty) {
      _draftLoaded = true;
      return;
    }
    setState(() {
      _step = (d['step'] is num) ? (d['step'] as num).toInt().clamp(0, 2) : 0;
      _parcelType = '${d['parcelType'] ?? _parcelType}';
      _customTypeCtrl.text = '${d['customType'] ?? ''}';
      _unitPrice = (d['unitPrice'] is num)
          ? (d['unitPrice'] as num).round()
          : _unitPrice;
      _priceCtrl.text = '$_unitPrice';
      _qty = (d['qty'] is num) ? (d['qty'] as num).round().clamp(1, 999) : 1;
      _fruitMode = '${d['fruitMode'] ?? _fruitMode}';
      _allowAutoReplace = d['allowAutoReplace'] != false;
      _addRibbon = d['addRibbon'] == true;
      _addCard = d['addCard'] == true;
      _deliveryMode = _normalizeDeliveryMode('${d['deliveryMode'] ?? _deliveryMode}');
      _deliveryTime = '${d['deliveryTime'] ?? _deliveryTime}';
      _paymentPlan = _normalizePayPlan('${d['paymentPlan'] ?? _paymentPlan}');
      final pd = DateTime.tryParse('${d['deliveryDate'] ?? ''}');
      final today = DateUtils.dateOnly(DateTime.now());
      if (pd != null && !DateUtils.dateOnly(pd).isBefore(today)) {
        _deliveryDate = DateUtils.dateOnly(pd);
      }
      if ((d['name'] ?? '').toString().isNotEmpty && _nameCtrl.text.isEmpty) {
        _nameCtrl.text = '${d['name']}';
      }
      if ((d['phone'] ?? '').toString().isNotEmpty && _phoneCtrl.text.isEmpty) {
        _phoneCtrl.text = '${d['phone']}';
      }
      _instCtrl.text = '${d['institution'] ?? ''}';
      _noteCtrl.text = '${d['note'] ?? ''}';
      if (d['selectedFruits'] is List) {
        _selectedFruits
          ..clear()
          ..addAll((d['selectedFruits'] as List).map((e) => '$e'));
      }
      if (d['extraDestinations'] is List) {
        _extraDestinations
          ..clear()
          ..addAll(
            (d['extraDestinations'] as List)
                .whereType<Map>()
                .map((e) => Map<String, dynamic>.from(e)),
          );
      }
      if (d['draftItems'] is List) {
        _draftItems
          ..clear()
          ..addAll(
            (d['draftItems'] as List)
                .whereType<Map>()
                .map((e) => Map<String, dynamic>.from(e)),
          );
      }
      _draftLoaded = true;
    });
  }

  void _persistDraftNow() {
    if (!_draftLoaded || _createdPoCode != null) return;
    widget.shopVm.saveParcelDraft({
      'step': _step,
      'parcelType': _parcelType,
      'customType': _customTypeCtrl.text,
      'unitPrice': _unitPrice,
      'qty': _qty,
      'fruitMode': _fruitMode,
      'allowAutoReplace': _allowAutoReplace,
      'addRibbon': _addRibbon,
      'addCard': _addCard,
      'deliveryMode': _deliveryMode,
      'deliveryTime': _deliveryTime,
      'paymentPlan': _paymentPlan,
      'deliveryDate': _fmtDate(_deliveryDate),
      'name': _nameCtrl.text,
      'phone': _phoneCtrl.text,
      'institution': _instCtrl.text,
      'note': _noteCtrl.text,
      'selectedFruits': _selectedFruits,
      'extraDestinations': _extraDestinations,
      'draftItems': _draftItems,
    });
  }

  void _scheduleSaveDraft() {
    if (!_draftLoaded || _createdPoCode != null) return;
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 350), _persistDraftNow);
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
    return draftSum + _currentItemSubtotal;
  }

  bool _validateStep1() {
    if (_parcelType == 'Custom' && _customTypeCtrl.text.trim().length < 3) {
      NfToast.show(
        context,
        'Tulis bentuk / konsep parsel custom minimal 3 huruf.',
        isError: true,
      );
      return false;
    }
    final minB = _activeCfg.minBudget;
    if (_activeCfg.fixedTierOnly) {
      _unitPrice = _activeCfg.snapBudget(_unitPrice);
      _priceCtrl.text = '$_unitPrice';
    } else {
      final parsedPrice = int.tryParse(_priceCtrl.text.trim()) ?? 0;
      if (parsedPrice != _unitPrice) {
        _unitPrice = parsedPrice;
      }
    }
    if (_unitPrice < minB) {
      NfToast.show(
        context,
        'Minimal budget untuk $_parcelType adalah ${formatRupiah(minB)}.',
        isError: true,
      );
      return false;
    }
    return true;
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: const TimeOfDay(hour: 8, minute: 0),
    );
    if (picked != null && mounted) {
      final hh = picked.hour.toString().padLeft(2, '0');
      final mm = picked.minute.toString().padLeft(2, '0');
      setState(() => _deliveryTime = '$hh:$mm');
      _scheduleSaveDraft();
    }
  }

  Future<void> _pickDate() async {
    final today = DateUtils.dateOnly(DateTime.now());
    final maxDate = today.add(const Duration(days: 90));
    var init = DateUtils.dateOnly(_deliveryDate);
    if (init.isBefore(today)) init = today;
    if (init.isAfter(maxDate)) init = maxDate;
    final picked = await showDatePicker(
      context: context,
      initialDate: init,
      firstDate: today,
      lastDate: maxDate,
    );
    if (picked != null && mounted) {
      setState(() => _deliveryDate = DateUtils.dateOnly(picked));
      _scheduleSaveDraft();
    }
  }

  void _toggleFruit(String name) {
    NfMotion.tap();
    if (_selectedFruits.contains(name)) {
      setState(() => _selectedFruits.remove(name));
    } else if (_selectedFruits.length < 5) {
      setState(() => _selectedFruits.add(name));
    } else {
      NfToast.show(
        context,
        'Maksimal pilih 5 jenis buah agar komposisi pas.',
      );
      return;
    }
    _scheduleSaveDraft();
  }

  Future<Map<String, dynamic>?> _buildCurrentDraftItem() async {
    if (!_validateStep1()) {
      _goToStep(0);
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
      if (_addRibbon) 'Pita',
      if (_addCard) 'Amplop/Kartu',
    ];
    final effectiveType = _parcelType == 'Custom'
        ? (_customTypeCtrl.text.trim().isNotEmpty
            ? _customTypeCtrl.text.trim()
            : 'Parcel Custom')
        : _parcelType;

    final destinations = <Map<String, dynamic>>[];
    if (_deliveryMode == 'Diantar' && _qty > 1 && _extraDestinations.isNotEmpty) {
      var used = 0;
      for (final d in _extraDestinations) {
        final dq = ((d['qty'] as num?)?.round() ?? 1).clamp(1, _qty);
        final dAddr = '${d['address'] ?? ''}'.trim();
        if (dAddr.isNotEmpty && used < _qty) {
          final take = (used + dq > _qty) ? (_qty - used) : dq;
          destinations.add({'address': dAddr, 'qty': take, 'delivered': false});
          used += take;
        }
      }
      final rem = _qty - used;
      if (rem > 0) {
        destinations.insert(0, {'address': destAddr, 'qty': rem, 'delivered': false});
      }
    } else {
      destinations.add({'address': destAddr, 'qty': _qty, 'delivered': false});
    }

    return {
      'itemId':
          'POI-${DateTime.now().millisecondsSinceEpoch}-${(_draftItems.length + 1)}',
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
      'allowAutoReplace': _allowAutoReplace,
      'note': _noteCtrl.text.trim(),
      'deliveryDate': _fmtDate(_deliveryDate),
      'deliveryTime': _deliveryTime,
      'deliveryMode': _deliveryMode,
      'destinations': destinations,
    };
  }

  void _copyPrevSchedule() {
    if (_draftItems.isEmpty) return;
    final last = _draftItems.last;
    NfMotion.tap();
    setState(() {
      final parsedDate = DateTime.tryParse('${last['deliveryDate'] ?? ''}');
      if (parsedDate != null) _deliveryDate = parsedDate;
      _deliveryTime = '${last['deliveryTime'] ?? '08:00'}';
      _deliveryMode = '${last['deliveryMode'] ?? 'Diantar'}';
    });
    _scheduleSaveDraft();
  }

  void _duplicateNextDay(int idx) {
    final src = Map<String, dynamic>.from(_draftItems[idx]);
    final d = DateTime.tryParse('${src['deliveryDate'] ?? ''}') ??
        DateTime.now().add(const Duration(days: 1));
    src['deliveryDate'] = _fmtDate(d.add(const Duration(days: 1)));
    src['itemId'] = 'POI-${DateTime.now().millisecondsSinceEpoch}-D';
    NfMotion.tap();
    setState(() => _draftItems.add(src));
    _scheduleSaveDraft();
  }

  void _editDraftItem(int idx) {
    final src = _draftItems[idx];
    NfMotion.tap();
    final rawType = '${src['parcelType'] ?? 'Parcel Keranjang'}';
    final isKnown = _shapes.any((s) => s.$1 == rawType);
    setState(() {
      _draftItems.removeAt(idx);
      _parcelType = isKnown ? rawType : 'Custom';
      _customTypeCtrl.text = isKnown ? '' : rawType;
      _unitPrice = (src['unitPrice'] as num?)?.round() ?? 100000;
      _priceCtrl.text = '$_unitPrice';
      _qty = (src['qty'] as num?)?.round() ?? 1;
      _fruitMode = '${src['fruitChoiceMode'] ?? 'store_pick'}';
      _selectedFruits
        ..clear()
        ..addAll((src['selectedFruits'] as List? ?? const []).map((e) => '$e'));
      _allowAutoReplace = src['allowAutoReplace'] != false;
      final addons = (src['addons'] as List? ?? const []).map((e) => '$e').toSet();
      _addRibbon = addons.contains('Pita');
      _addCard = addons.contains('Amplop/Kartu');
      _noteCtrl.text = '${src['note'] ?? ''}';
      final parsedDate = DateTime.tryParse('${src['deliveryDate'] ?? ''}');
      if (parsedDate != null) _deliveryDate = parsedDate;
      _deliveryTime = '${src['deliveryTime'] ?? '08:00'}';
      _deliveryMode = _normalizeDeliveryMode('${src['deliveryMode'] ?? 'Diantar'}');
      _extraDestinations.clear();
      final savedDests = src['destinations'];
      if (savedDests is List && savedDests.length > 1) {
        for (final d in savedDests.skip(1).whereType<Map>()) {
          final a = '${d['address'] ?? ''}'.trim();
          final q = (d['qty'] as num?)?.round() ?? 1;
          if (a.isNotEmpty) _extraDestinations.add({'address': a, 'qty': q});
        }
      }
      _prevStep = _step;
      _step = 0;
    });
    _scheduleSaveDraft();
  }

  int get _extraDestinationsTotalQty => _extraDestinations.fold<int>(
        0,
        (s, d) => s + ((d['qty'] as num?)?.round() ?? 1),
      );

  Future<void> _addExtraDestination() async {
    if (_extraDestinationsTotalQty >= _qty - 1) {
      NfToast.show(
        context,
        'Total tujuan tambahan sudah mencapai batas jumlah parsel ($_qty).',
      );
      return;
    }
    final ctrl = TextEditingController();
    final addr = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text(
          'Tambah Alamat Tujuan Lain',
          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (widget.shopVm.addresses.isNotEmpty) ...[
                const Text(
                  'Pilih dari buku alamat:',
                  style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final a in widget.shopVm.addresses.take(4))
                      ActionChip(
                        label: Text(a.label, style: const TextStyle(fontSize: 11)),
                        onPressed: () => Navigator.of(ctx).pop(a.fullFormatted),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
              ],
              TextField(
                controller: ctrl,
                maxLines: 2,
                decoration: InputDecoration(
                  isDense: true,
                  labelText: 'Alamat Tujuan Tambahan',
                  hintText: 'Contoh: Jl. Ahmad Yani No. 10 (Gedung A)',
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Batal'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: NfColors.forest,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
            child: const Text('Tambah'),
          ),
        ],
      ),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => ctrl.dispose());
    if (addr == null || addr.isEmpty || !mounted) return;
    NfMotion.tap();
    setState(() => _extraDestinations.add({'address': addr, 'qty': 1}));
    _scheduleSaveDraft();
  }

  Future<void> _addAnotherParcel() async {
    final built = await _buildCurrentDraftItem();
    if (built == null || !mounted) return;
    NfMotion.success();
    setState(() {
      _draftItems.add(built);
      _qty = 1;
      _selectedFruits.clear();
      _extraDestinations.clear();
      _noteCtrl.clear();
      _customTypeCtrl.clear();
      _addRibbon = false;
      _addCard = false;
      _prevStep = _step;
      _step = 0;
    });
    _scheduleSaveDraft();
    NfToast.show(
      context,
      '${built['qty']}× ${built['parcelType']} disimpan (${_draftItems.length} item di daftar PO).',
      isSuccess: true,
    );
  }

  Future<void> _submit() async {
    if (widget.shopVm.isSubmittingOrder) return;
    FocusScope.of(context).unfocus();

    // Model 1: Jika Tamu mau kirim PO Parsel, minta Masuk/Daftar cepat 10 detik
    // (tetap ada opsi cadangan Pesan Parsel via WhatsApp Toko!).
    if (widget.member == null && widget.onRequireMemberAuth != null) {
      if (!_validateStep1()) {
        _goToStep(0);
        return;
      }
      final estPts = widget.shopVm.settings.estimateEarnedPoints(_totalEstimated);
      final worthRp = widget.shopVm.settings.worthRpForPoints(estPts);
      final banner = estPts > 0
          ? 'Daftar / Masuk gratis 10 detik agar PO Parsel Anda terlacak live & langsung dapat +$estPts Poin${worthRp > 0 ? ' (senilai ${formatRupiah(worthRp)})' : ''}!'
          : 'Daftar / Masuk gratis 10 detik agar PO Parsel Anda terlacak live & alamat tersimpan otomatis!';
      final waMsg =
          'Halo NutriFresh, saya ingin pesan PO Parsel ($_qty× $_parcelType @ ${formatRupiah(_unitPrice)}, estimasi total ${formatRupiah(_totalEstimated)}). Mohon dibantu ya.';
      final mem = await widget.onRequireMemberAuth!(
        initialMode: AuthMode.register,
        contextTitle: 'Daftar / Masuk untuk PO Parsel',
        contextBanner: banner,
        fallbackWaLabel: 'Atau Pesan Parsel via WhatsApp Toko',
        onFallbackWa: () {
          if (Navigator.of(context).canPop()) {
            Navigator.of(context).pop(false);
          }
          nfOpenExternalUrl(
            context,
            'https://wa.me/${widget.shopVm.settings.cleanWaDigits}?text=${Uri.encodeComponent(waMsg)}',
          );
        },
      );
      if (!mounted || mem == null) return;
      if (_nameCtrl.text.trim().isEmpty) _nameCtrl.text = mem.name;
      if (_phoneCtrl.text.trim().isEmpty) _phoneCtrl.text = mem.phone;
    }

    final name = _nameCtrl.text.trim();
    final phone = _phoneCtrl.text.replaceAll(RegExp(r'\D'), '');
    if (name.length < 2) {
      NfToast.show(context, 'Nama pemesan wajib diisi.', isError: true);
      return;
    }
    if (phone.length < 10) {
      NfToast.show(context, 'Nomor WhatsApp minimal 10 digit.', isError: true);
      return;
    }

    final itemsToSend = List<Map<String, dynamic>>.from(_draftItems);
    final built = await _buildCurrentDraftItem();
    if (built == null) return;
    itemsToSend.add(built);

    final summary = itemsToSend
        .map(
          (e) =>
              '• ${e['qty']}× ${e['parcelType']} @ ${formatRupiah((e['unitPrice'] as num?) ?? 0)} (${e['deliveryDate']} ${e['deliveryTime']})',
        )
        .join('\n');

    try {
      final code = await widget.shopVm.submitParcelOrder(
        customerName: name,
        customerPhone: phone,
        items: itemsToSend,
        institution: _instCtrl.text.trim(),
        note: _noteCtrl.text.trim(),
        paymentPlan: _paymentPlan,
      );
      await widget.shopVm.clearParcelDraft();
      if (!mounted) return;
      NfMotion.success();
      setState(() {
        _createdPoCode = code;
        _lastPoSummary =
            'Halo NutriFresh, saya baru PO Parsel #$code ($name):\n$summary\nRencana bayar: $_paymentPlan';
        _draftItems.clear();
        _extraDestinations.clear();
        _step = 0;
      });
    } catch (e) {
      if (!mounted) return;
      final errMsg = e.toString().replaceFirst(RegExp(r'^Exception:\s*'), '');
      NfToast.show(context, errMsg, isError: true);
      final waFallback =
          'Halo NutriFresh, saya ingin PO Parsel ($name / $phone):\n$summary\nRencana bayar: $_paymentPlan';
      showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
          title: const Text(
            'Gagal Mengirim ke Server',
            style: TextStyle(fontWeight: FontWeight.w800),
          ),
          content: Text(
            '$errMsg\n\nAnda juga bisa langsung meneruskan detail PO ini ke WhatsApp toko agar tetap diproses.',
            style: const TextStyle(fontSize: 12.8, height: 1.4),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Tutup'),
            ),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: NfColors.forest,
                foregroundColor: Colors.white,
              ),
              onPressed: () {
                Navigator.of(ctx).pop();
                nfOpenExternalUrl(
                  context,
                  'https://wa.me/${widget.shopVm.settings.cleanWaDigits}?text=${Uri.encodeComponent(waFallback)}',
                );
              },
              icon: const Icon(Icons.chat_rounded, size: 16),
              label: const Text('Kirim via WA'),
            ),
          ],
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? NfColors.surfaceDark : Colors.white;
    const solidAccent = NfColors.forest;
    final accent = isDark ? NfColors.mint : NfColors.forest;

    if (_createdPoCode != null) {
      return ListView(
        physics: const BouncingScrollPhysics(),
        padding: EdgeInsets.fromLTRB(20, widget.topPad + 24, 20, 130),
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
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(42),
                  ),
                  onPressed: () => nfOpenExternalUrl(
                    context,
                    'https://wa.me/${widget.shopVm.settings.cleanWaDigits}?text=${Uri.encodeComponent(_lastPoSummary)}',
                  ),
                  icon: const Icon(Icons.chat_rounded, size: 17),
                  label: const Text('Buka WhatsApp Konfirmasi'),
                ),
                const SizedBox(height: 6),
                TextButton.icon(
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: _lastPoSummary));
                    NfToast.show(context, 'Ringkasan PO disalin.', isSuccess: true);
                  },
                  icon: const Icon(Icons.copy_rounded, size: 16),
                  label: const Text('Salin Ringkasan Pesanan'),
                ),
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

    final bodyBottomPad = MediaQuery.paddingOf(context).bottom;
    final kbOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
    final dir = _step >= _prevStep ? 1.0 : -1.0;

    return Stack(
      fit: StackFit.expand,
      children: [
        ListView(
          controller: _scrollCtrl,
          physics: const BouncingScrollPhysics(
            parent: AlwaysScrollableScrollPhysics(),
          ),
          padding: EdgeInsets.fromLTRB(
            16,
            widget.topPad + 14,
            16,
            bodyBottomPad + 108,
          ),
          children: [
            Row(
              children: [
                if (_step > 0) ...[
                  NfPressScale(
                    onTap: () => _goToStep(_step - 1),
                    child: Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: cardBg,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: isDark
                              ? NfColors.hairlineDark
                              : NfColors.hairlineLight,
                        ),
                      ),
                      child: const Icon(Icons.arrow_back_rounded, size: 18),
                    ),
                  ),
                  const SizedBox(width: 10),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Pesan Parsel & Paket',
                        style: Theme.of(context).textTheme.headlineMedium,
                      ),
                      Text(
                        'Langkah ${_step + 1} dari 3 • ${_stepTitles[_step]}',
                        style: TextStyle(
                          fontSize: 12.2,
                          fontWeight: FontWeight.w700,
                          color: accent,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            // Progress bar 3 langkah ramping
            Row(
              children: [
                for (var i = 0; i < 3; i++) ...[
                  if (i > 0) const SizedBox(width: 6),
                  Expanded(
                    child: AnimatedContainer(
                      duration: NfMotion.d(NfMotion.medium),
                      height: 4.5,
                      decoration: BoxDecoration(
                        color: i <= _step
                            ? solidAccent
                            : (isDark
                                ? Colors.white.withValues(alpha: 0.14)
                                : NfColors.hairlineLight),
                        borderRadius: BorderRadius.circular(99),
                      ),
                    ),
                  ),
                ],
              ],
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
                    begin: Offset(0.05 * dir, 0),
                    end: Offset.zero,
                  ).animate(anim),
                  child: child,
                ),
              ),
              child: switch (_step) {
                0 => KeyedSubtree(
                    key: const ValueKey('parcel_step_0'),
                    child: _buildStep1Shape(cardBg, isDark, solidAccent, accent),
                  ),
                1 => KeyedSubtree(
                    key: const ValueKey('parcel_step_1'),
                    child: _buildStep2Fruit(cardBg, isDark, solidAccent, accent),
                  ),
                _ => KeyedSubtree(
                    key: const ValueKey('parcel_step_2'),
                    child: _buildStep3Schedule(cardBg, isDark, solidAccent, accent),
                  ),
              },
            ),
          ],
        ),

        // Sticky bar bawah sesuai langkah wizard (selalu rapi di atas dock, otomatis sembunyi saat keyboard muncul)
        Positioned(
          left: 16,
          right: 16,
          bottom: bodyBottomPad + 8,
          child: IgnorePointer(
            ignoring: kbOpen,
            child: AnimatedSlide(
              duration: const Duration(milliseconds: 240),
              curve: NfMotion.glide,
              offset: kbOpen ? const Offset(0, 0.5) : Offset.zero,
              child: AnimatedOpacity(
                duration: const Duration(milliseconds: 200),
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
                            _draftItems.isEmpty
                                ? 'Estimasi'
                                : '${_draftItems.length + 1} Item PO',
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
                          label: _step == 0
                              ? 'Lanjut: Isi Buah →'
                              : (_step == 1
                                  ? 'Lanjut: Jadwal →'
                                  : 'Pesan Parsel'),
                          height: 44,
                          accentColor: solidAccent,
                          isLoading:
                              _step == 2 && widget.shopVm.isSubmittingOrder,
                          onPressed: () {
                            if (_step == 0) {
                              if (_validateStep1()) _goToStep(1);
                            } else if (_step == 1) {
                              _goToStep(2);
                            } else {
                              _submit();
                            }
                          },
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

  Widget _buildStep1Shape(
    Color cardBg,
    bool isDark,
    Color solidAccent,
    Color accent,
  ) {
    return _StepCard(
      step: '1',
      title: 'Pilih Bentuk & Budget',
      cardBg: cardBg,
      isDark: isDark,
      accent: solidAccent,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // WAJIB padding: EdgeInsets.zero agar GridView tidak menyerap top status bar padding (celah kosong di atas Custom!)
          GridView.count(
            padding: EdgeInsets.zero,
            crossAxisCount: 3,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            childAspectRatio: 1.18,
            children: [
              for (final sh in _shapes)
                NfPressScale(
                  onTap: () {
                    NfMotion.tap();
                    final cfg = ParcelTypeConfig.forKey(sh.$1);
                    setState(() {
                      _parcelType = sh.$1;
                      _unitPrice = cfg.snapBudget(_unitPrice);
                      _priceCtrl.text = '$_unitPrice';
                    });
                    _scheduleSaveDraft();
                  },
                  child: AnimatedContainer(
                    duration: NfMotion.fast,
                    decoration: BoxDecoration(
                      color: _parcelType == sh.$1
                          ? const Color(0xFFB45309)
                          : (isDark
                              ? NfColors.elevatedDark
                              : const Color(0xFFF6F8F5)),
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
                          size: 21,
                          color: _parcelType == sh.$1
                              ? Colors.white
                              : const Color(0xFFB45309),
                        ),
                        const SizedBox(height: 5),
                        Text(
                          sh.$2,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.2,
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
            child: _parcelType != 'Custom'
                ? const SizedBox.shrink()
                : Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: _LabeledParcelField(
                      label: 'Bentuk / Konsep Parsel Custom *',
                      controller: _customTypeCtrl,
                      hint: 'Mis. Hantaran Lamaran, Buah + Madu...',
                      isDark: isDark,
                    ),
                  ),
          ),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'Budget per Parsel',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: solidAccent.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  _activeCfg.fixedTierOnly ? '${_activeCfg.presets.length} Pilihan Harga' : 'Min. ${formatRupiah(_activeCfg.minBudget)}',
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
              for (final b in _activeCfg.presets)
                ChoiceChip(
                  label: Text('${(b / 1000).round()}rb'),
                  selected: _unitPrice == b,
                  onSelected: (_) {
                    NfMotion.tap();
                    setState(() {
                      _unitPrice = b;
                      _priceCtrl.text = '$b';
                    });
                    _scheduleSaveDraft();
                  },
                ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _activeCfg.fixedTierOnly
                    ? Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 13,
                          vertical: 11,
                        ),
                        decoration: BoxDecoration(
                          color: isDark
                              ? NfColors.elevatedDark
                              : const Color(0xFFF6F8F5),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: solidAccent.withValues(alpha: 0.35),
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Harga Pilihan',
                              style: TextStyle(
                                fontSize: 10.6,
                                fontWeight: FontWeight.w700,
                                color: isDark
                                    ? NfColors.mutedDark
                                    : NfColors.mutedLight,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              formatRupiah(_unitPrice),
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w900,
                                color: accent,
                              ),
                            ),
                          ],
                        ),
                      )
                    : _LabeledParcelField(
                        label: 'Harga Satuan (Rp)',
                        controller: _priceCtrl,
                        hint: '100000',
                        isDark: isDark,
                        keyboardType: TextInputType.number,
                        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                        onChanged: (v) {
                          final parsed = int.tryParse(v) ?? 0;
                          setState(() => _unitPrice = parsed < 0 ? 0 : parsed);
                        },
                      ),
              ),
              const SizedBox(width: 14),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Jumlah Parsel',
                    style: TextStyle(
                      fontSize: 11.2,
                      fontWeight: FontWeight.w700,
                      color: isDark ? NfColors.mutedDark : NfColors.mutedLight,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      _MiniBtn(
                        icon: Icons.remove_rounded,
                        isDark: isDark,
                        onTap: _qty > 1
                            ? () {
                                setState(() => _qty--);
                                _scheduleSaveDraft();
                              }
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
                        onTap: () {
                          setState(() => _qty++);
                          _scheduleSaveDraft();
                        },
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
          if (_draftItems.isNotEmpty) ...[
            const Divider(height: 22),
            Text(
              'Daftar PO tersimpan (${_draftItems.length} item):',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w800,
                color: accent,
              ),
            ),
            const SizedBox(height: 6),
            for (var i = 0; i < _draftItems.length; i++)
              Text(
                '• ${_draftItems[i]['qty']}× ${_draftItems[i]['parcelType']} (${formatRupiah((_draftItems[i]['subtotal'] as num?) ?? 0)})',
                style: const TextStyle(fontSize: 11.5),
              ),
          ],
        ],
      ),
    );
  }

  Widget _buildStep2Fruit(
    Color cardBg,
    bool isDark,
    Color solidAccent,
    Color accent,
  ) {
    final availableFruits = widget.shopVm.allProducts
        .where((p) => !p.isJuice && !p.isParcel && !p.isPromo)
        .where((p) {
          final q = _fruitSearch.trim().toLowerCase();
          if (q.isEmpty) return true;
          return _selectedFruits.contains(p.cleanName) ||
              p.cleanName.toLowerCase().contains(q);
        })
        .toList(growable: false);

    return _StepCard(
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
            onSelect: (v) {
              setState(() => _fruitMode = v);
              _scheduleSaveDraft();
            },
          ),
          AnimatedSize(
            duration: NfMotion.medium,
            curve: NfMotion.glide,
            alignment: Alignment.topCenter,
            child: _fruitMode != 'pick_stock'
                ? Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Container(
                      padding: const EdgeInsets.all(11),
                      decoration: BoxDecoration(
                        color: solidAccent.withValues(alpha: isDark ? 0.22 : 0.07),
                        borderRadius: BorderRadius.circular(13),
                      ),
                      child: const Text(
                        'Tim NutriFresh akan memilihkan kombinasi buah paling segar & terbaik sesuai budget Anda.',
                        style: TextStyle(fontSize: 12, height: 1.35),
                      ),
                    ),
                  )
                : Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        TextField(
                          controller: _fruitSearchCtrl,
                          onChanged: (v) => setState(() => _fruitSearch = v),
                          decoration: InputDecoration(
                            isDense: true,
                            prefixIcon: const Icon(Icons.search_rounded, size: 18),
                            hintText:
                                'Cari buah (${_selectedFruits.length}/5 dipilih)',
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxHeight: 220),
                          child: SingleChildScrollView(
                            physics: const BouncingScrollPhysics(),
                            child: Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: [
                                for (final p in availableFruits)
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
                                    selected:
                                        _selectedFruits.contains(p.cleanName),
                                    onSelected: (_) =>
                                        _toggleFruit(p.cleanName),
                                  ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            SizedBox(
                              width: 22,
                              height: 22,
                              child: Checkbox(
                                value: _allowAutoReplace,
                                onChanged: (v) {
                                  setState(() => _allowAutoReplace = v ?? true);
                                  _scheduleSaveDraft();
                                },
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Expanded(
                              child: Text(
                                'Boleh ganti buah setara bila stok pilihan kosong',
                                style: TextStyle(fontSize: 11.5),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
          ),
          const SizedBox(height: 14),
          const Text(
            'Tambahan Kemasan (Opsional)',
            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 10,
            runSpacing: 6,
            children: [
              FilterChip(
                avatar: const Icon(Icons.loyalty_rounded, size: 15),
                label: const Text('Tambah Pita'),
                selected: _addRibbon,
                onSelected: (v) {
                  setState(() => _addRibbon = v);
                  _scheduleSaveDraft();
                },
              ),
              FilterChip(
                avatar: const Icon(Icons.mail_outline_rounded, size: 15),
                label: const Text('Kartu Ucapan'),
                selected: _addCard,
                onSelected: (v) {
                  setState(() => _addCard = v);
                  _scheduleSaveDraft();
                },
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            'Catatan / Isi Kartu Ucapan (Opsional)',
            style: TextStyle(
              fontSize: 11.2,
              fontWeight: FontWeight.w700,
              color: isDark ? NfColors.mutedDark : NfColors.mutedLight,
            ),
          ),
          const SizedBox(height: 4),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            decoration: BoxDecoration(
              color: isDark ? NfColors.elevatedDark : const Color(0xFFF6F8F5),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: isDark ? NfColors.hairlineDark : NfColors.hairlineLight,
              ),
            ),
            child: TextField(
              controller: _noteCtrl,
              maxLines: 3,
              decoration: const InputDecoration(
                border: InputBorder.none,
                labelText: 'Ucapan Kartu & Catatan Parsel (opsional)',
                hintText:
                    'Mis. "Semoga lekas sembuh", warna pita hijau, tanpa nanas...',
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStep3Schedule(
    Color cardBg,
    bool isDark,
    Color solidAccent,
    Color accent,
  ) {
    final selAddr = widget.shopVm.selectedAddress;

    return Column(
      children: [
        _StepCard(
          step: '3',
          title: 'Jadwal & Pengantaran',
          trailingBadge:
              widget.member != null ? 'Akun terisi' : null,
          cardBg: cardBg,
          isDark: isDark,
          accent: solidAccent,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              NfSlidingSegment(
                options: const ['Diantar', 'Diambil'],
                labels: const ['Diantar Kurir', 'Ambil di Toko'],
                selected: _deliveryMode,
                accentColor: solidAccent,
                onSelect: (v) {
                  setState(() => _deliveryMode = v);
                  _scheduleSaveDraft();
                },
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Tanggal Kirim / Ambil',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: isDark
                                ? NfColors.mutedDark
                                : NfColors.mutedLight,
                          ),
                        ),
                        const SizedBox(height: 4),
                        InkWell(
                          onTap: _pickDate,
                          borderRadius: BorderRadius.circular(12),
                          child: Container(
                            height: 44,
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            decoration: BoxDecoration(
                              color: isDark
                                  ? NfColors.elevatedDark
                                  : const Color(0xFFF6F8F5),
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
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Jam',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: isDark
                              ? NfColors.mutedDark
                              : NfColors.mutedLight,
                        ),
                      ),
                      const SizedBox(height: 4),
                      InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: _pickTime,
                        child: Container(
                          height: 44,
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          decoration: BoxDecoration(
                            color: isDark
                                ? NfColors.elevatedDark
                                : const Color(0xFFF6F8F5),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: isDark
                                  ? NfColors.hairlineDark
                                  : NfColors.hairlineLight,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                _deliveryTime,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13,
                                ),
                              ),
                              const SizedBox(width: 6),
                              const Icon(Icons.access_time_rounded, size: 15),
                            ],
                          ),
                        ),
                      ),
                    ],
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
                      label: Text(tc, style: const TextStyle(fontSize: 11.2)),
                      selected: _deliveryTime == tc,
                      onSelected: (_) {
                        NfMotion.tap();
                        setState(() => _deliveryTime = tc);
                        _scheduleSaveDraft();
                      },
                    ),
                ],
              ),
              if (_deliveryMode == 'Diantar') ...[
                const SizedBox(height: 12),
                Material(
                  color: isDark
                      ? NfColors.elevatedDark
                      : const Color(0xFFF6F8F5),
                  borderRadius: BorderRadius.circular(14),
                  child: ListTile(
                    dense: true,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                      side: BorderSide(
                        color: isDark
                            ? NfColors.hairlineDark
                            : NfColors.hairlineLight,
                      ),
                    ),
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
                      style: const TextStyle(fontSize: 11.5),
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => AddressBookSheet.show(
                      context,
                      shopVm: widget.shopVm,
                      memberPhone: _phoneCtrl.text.trim(),
                      onRequestRelogin: widget.onRequestRelogin,
                    ),
                  ),
                ),
                if (_qty > 1) ...[
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        visualDensity: VisualDensity.compact,
                      ),
                      onPressed: _addExtraDestination,
                      icon: const Icon(Icons.alt_route_rounded, size: 16),
                      label: Text(
                        _extraDestinations.isEmpty
                            ? '+ Pecah ke Alamat Lain'
                            : '+ Tambah Alamat Tujuan (${_extraDestinations.length})',
                        style: const TextStyle(fontSize: 11.5),
                      ),
                    ),
                  ),
                  for (var dIdx = 0; dIdx < _extraDestinations.length; dIdx++)
                    Container(
                      margin: const EdgeInsets.only(bottom: 6),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: isDark
                            ? NfColors.elevatedDark
                            : const Color(0xFFF6F8F5),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${_extraDestinations[dIdx]['address']}',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 11.5),
                            ),
                          ),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            icon: const Icon(
                              Icons.remove_circle_outline,
                              size: 16,
                            ),
                            onPressed: () => setState(() {
                              final cur =
                                  ((_extraDestinations[dIdx]['qty'] as num?)?.round() ?? 1);
                              if (cur > 1) {
                                _extraDestinations[dIdx]['qty'] = cur - 1;
                                _scheduleSaveDraft();
                              }
                            }),
                          ),
                          Text(
                            '${_extraDestinations[dIdx]['qty']}×',
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 12,
                            ),
                          ),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            icon: const Icon(
                              Icons.add_circle_outline,
                              size: 16,
                            ),
                            onPressed: () => setState(() {
                              final cur =
                                  ((_extraDestinations[dIdx]['qty'] as num?)?.round() ?? 1);
                              if (_extraDestinationsTotalQty < _qty - 1) {
                                _extraDestinations[dIdx]['qty'] = cur + 1;
                                _scheduleSaveDraft();
                              }
                            }),
                          ),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            icon: const Icon(
                              Icons.close_rounded,
                              size: 16,
                              color: NfColors.danger,
                            ),
                            onPressed: () {
                              setState(() => _extraDestinations.removeAt(dIdx));
                              _scheduleSaveDraft();
                            },
                          ),
                        ],
                      ),
                    ),
                ],
              ],
              const SizedBox(height: 12),
              _LabeledParcelField(
                label: 'Nama Pemesan *',
                controller: _nameCtrl,
                hint: 'Mis. Ibu Sari',
                isDark: isDark,
              ),
              const SizedBox(height: 10),
              _LabeledParcelField(
                label: 'Nomor WhatsApp Aktif *',
                controller: _phoneCtrl,
                hint: '0812xxxxxxxx',
                isDark: isDark,
                keyboardType: TextInputType.phone,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              ),
              const SizedBox(height: 10),
              _LabeledParcelField(
                label: 'Nama Instansi / Acara (Opsional)',
                controller: _instCtrl,
                hint: 'Mis. Rapat Kantor, Jenguk Saudara...',
                isDark: isDark,
              ),
              const SizedBox(height: 14),
              const Text(
                'Rencana Pembayaran',
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 8),
              NfSlidingSegment(
                options: _payPlans,
                labels: _payPlanLabels,
                selected: _paymentPlan,
                accentColor: solidAccent,
                fontSize: 10.5,
                onSelect: (v) {
                  setState(() => _paymentPlan = v);
                  _scheduleSaveDraft();
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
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
                          'Item ini: ${formatRupiah(_currentItemSubtotal)}',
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
                TextButton.icon(
                  onPressed: _copyPrevSchedule,
                  icon: const Icon(Icons.event_repeat_rounded, size: 16),
                  label: const Text('Samakan jadwal sebelumnya'),
                ),
                for (var i = 0; i < _draftItems.length; i++)
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${_draftItems[i]['qty']}× ${_draftItems[i]['parcelType']} (${formatRupiah((_draftItems[i]['subtotal'] as num?) ?? 0)}) • ${_draftItems[i]['deliveryDate']}',
                          style: const TextStyle(
                            fontSize: 11.8,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      TextButton(
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        onPressed: () => _editDraftItem(i),
                        child: const Text('Edit', style: TextStyle(fontSize: 11)),
                      ),
                      TextButton(
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        onPressed: () => _duplicateNextDay(i),
                        child: const Text('+1 Hari', style: TextStyle(fontSize: 11)),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(
                          Icons.delete_outline_rounded,
                          size: 18,
                          color: NfColors.danger,
                        ),
                        onPressed: () {
                          setState(() => _draftItems.removeAt(i));
                          _scheduleSaveDraft();
                        },
                      ),
                    ],
                  ),
              ],
            ],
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
          const SizedBox(height: 14),
          child,
        ],
      ),
    );
  }
}

class _LabeledParcelField extends StatelessWidget {
  const _LabeledParcelField({
    required this.label,
    required this.controller,
    required this.hint,
    required this.isDark,
    this.keyboardType,
    this.inputFormatters,
    this.onChanged,
  });

  final String label;
  final TextEditingController controller;
  final String hint;
  final bool isDark;
  final TextInputType? keyboardType;
  final List<TextInputFormatter>? inputFormatters;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 11.2,
            fontWeight: FontWeight.w700,
            color: isDark ? NfColors.mutedDark : NfColors.mutedLight,
          ),
        ),
        const SizedBox(height: 4),
        Container(
          height: 44,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: isDark ? NfColors.elevatedDark : const Color(0xFFF6F8F5),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: isDark ? NfColors.hairlineDark : NfColors.hairlineLight,
            ),
          ),
          alignment: Alignment.center,
          child: TextField(
            controller: controller,
            keyboardType: keyboardType,
            inputFormatters: inputFormatters,
            onChanged: onChanged,
            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
            decoration: InputDecoration(
              border: InputBorder.none,
              hintText: hint,
              isDense: true,
            ),
          ),
        ),
      ],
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
          color: isDark ? NfColors.elevatedDark : const Color(0xFFF6F8F5),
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
