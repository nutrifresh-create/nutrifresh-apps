import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/widgets/nf_fruit_loader.dart';
import '../../../../core/widgets/nf_glass.dart';
import '../../../../core/widgets/nf_underline_field.dart';
import '../../../../data/services/catalog_service.dart';
import '../../../../domain/models/member_account.dart';
import '../view_models/shop_view_model.dart';

/// Buku Alamat Tersimpan dengan pencarian lokasi otomatis (Photon/Nominatim Indonesia),
/// label cepat (`Rumah`, `Kantor`, `Toko`), patokan, dan penanda **Alamat Utama**.
class AddressBookSheet extends StatefulWidget {
  const AddressBookSheet({
    super.key,
    required this.shopVm,
    this.memberPhone = '',
  });

  final ShopViewModel shopVm;
  final String memberPhone;

  static Future<SavedAddress?> show(
    BuildContext context, {
    required ShopViewModel shopVm,
    String memberPhone = '',
  }) {
    NfMotion.light();
    return showModalBottomSheet<SavedAddress>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.48),
      builder: (_) => AddressBookSheet(
        shopVm: shopVm,
        memberPhone: memberPhone,
      ),
    );
  }

  @override
  State<AddressBookSheet> createState() => _AddressBookSheetState();
}

class _AddressBookSheetState extends State<AddressBookSheet> {
  bool _isFormMode = false;
  String? _editingId;
  String _label = 'Rumah';
  bool _isDefault = false;
  double? _lat;
  double? _lng;

  final _searchCtrl = TextEditingController();
  final _addrCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();

  Timer? _debounce;
  bool _searching = false;
  bool _saving = false;
  List<PlaceSuggestion> _suggestions = const [];

  static const _labelPresets = ['Rumah', 'Kantor', 'Toko', 'Lainnya'];

  @override
  void initState() {
    super.initState();
    if (widget.shopVm.addresses.isEmpty) {
      _isFormMode = true;
      _isDefault = true;
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchCtrl.dispose();
    _addrCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  void _openForm({SavedAddress? edit}) {
    setState(() {
      _isFormMode = true;
      _editingId = edit?.id;
      _label = edit?.label ?? 'Rumah';
      _addrCtrl.text = edit?.address ?? '';
      _noteCtrl.text = edit?.note ?? '';
      _searchCtrl.clear();
      _lat = edit?.lat;
      _lng = edit?.lng;
      _isDefault = edit?.isDefault ?? widget.shopVm.addresses.isEmpty;
      _suggestions = const [];
    });
  }

  void _onSearchChanged(String val) {
    _debounce?.cancel();
    if (val.trim().length < 2) {
      setState(() {
        _suggestions = const [];
        _searching = false;
      });
      return;
    }
    setState(() => _searching = true);
    _debounce = Timer(const Duration(milliseconds: 350), () async {
      final hits = await widget.shopVm.searchPlaces(val);
      if (!mounted) return;
      setState(() {
        _suggestions = hits;
        _searching = false;
      });
    });
  }

  void _pickSuggestion(PlaceSuggestion s) {
    NfMotion.tap();
    setState(() {
      _addrCtrl.text = s.name;
      _lat = s.lat;
      _lng = s.lng;
      _suggestions = const [];
      _searchCtrl.text = s.shortName.isNotEmpty ? s.shortName : '';
    });
    FocusScope.of(context).unfocus();
  }

  Future<void> _saveEntry() async {
    final addr = _addrCtrl.text.trim();
    if (addr.length < 5) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Pilih atau tulis alamat lengkap dulu.')),
      );
      return;
    }
    setState(() => _saving = true);
    final entry = SavedAddress(
      id: _editingId ?? 'ADDR-${DateTime.now().millisecondsSinceEpoch}',
      label: _label,
      address: addr,
      note: _noteCtrl.text.trim(),
      lat: _lat,
      lng: _lng,
      isDefault: _isDefault,
    );
    await widget.shopVm.saveAddress(entry, phone: widget.memberPhone);
    if (!mounted) return;
    NfMotion.success();
    setState(() => _saving = false);
    Navigator.of(context).pop(entry);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final sheetBg = isDark ? NfColors.surfaceDark : Colors.white;
    final accent = widget.shopVm.activeMood.accent;

    return Padding(
      padding: EdgeInsets.only(top: 24, bottom: bottomInset),
      child: Container(
        decoration: BoxDecoration(
          color: sheetBg,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.22),
              blurRadius: 28,
              offset: const Offset(0, -6),
            ),
          ],
        ),
        child: DraggableScrollableSheet(
          expand: false,
          initialChildSize: _isFormMode ? 0.86 : 0.68,
          minChildSize: 0.45,
          maxChildSize: 0.94,
          builder: (context, scrollCtrl) {
            return ListenableBuilder(
              listenable: widget.shopVm,
              builder: (context, _) {
                return Column(
                  children: [
                    const SizedBox(height: 10),
                    Container(
                      width: 42,
                      height: 4,
                      decoration: BoxDecoration(
                        color: (isDark ? Colors.white : Colors.black)
                            .withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(99),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 12, 12, 10),
                      child: Row(
                        children: [
                          if (_isFormMode && widget.shopVm.addresses.isNotEmpty)
                            IconButton(
                              onPressed: () => setState(() => _isFormMode = false),
                              icon: const Icon(Icons.arrow_back_rounded),
                            ),
                          Expanded(
                            child: Text(
                              _isFormMode
                                  ? (_editingId != null
                                      ? 'Ubah Alamat'
                                      : 'Tambah Alamat Baru')
                                  : 'Pilih Alamat Pengiriman',
                              style: Theme.of(context).textTheme.titleLarge,
                            ),
                          ),
                          IconButton(
                            onPressed: () => Navigator.of(context).pop(),
                            icon: const Icon(Icons.close_rounded),
                          ),
                        ],
                      ),
                    ),
                    const Divider(height: 1),
                    Expanded(
                      child: _isFormMode
                          ? _buildForm(scrollCtrl, isDark, accent)
                          : _buildList(scrollCtrl, isDark, accent),
                    ),
                  ],
                );
              },
            );
          },
        ),
      ),
    );
  }

  Widget _buildList(
    ScrollController scrollCtrl,
    bool isDark,
    Color accent,
  ) {
    final list = widget.shopVm.addresses;
    final selectedId = widget.shopVm.selectedAddress?.id;

    return ListView(
      controller: scrollCtrl,
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 24),
      children: [
        for (final a in list) ...[
          NfPressScale(
            onTap: () async {
              await widget.shopVm.selectAddress(a.id);
              if (!mounted) return;
              NfMotion.tap();
              Navigator.of(context).pop(a);
            },
            child: Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: a.id == selectedId
                    ? accent.withValues(alpha: isDark ? 0.22 : 0.08)
                    : (isDark ? NfColors.elevatedDark : NfColors.ivory),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  width: a.id == selectedId ? 1.5 : 1,
                  color: a.id == selectedId
                      ? accent
                      : (isDark ? NfColors.hairlineDark : NfColors.hairlineLight),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        a.id == selectedId
                            ? Icons.radio_button_checked_rounded
                            : Icons.location_on_outlined,
                        size: 18,
                        color: a.id == selectedId
                            ? (isDark ? NfColors.mint : accent)
                            : (isDark ? NfColors.mutedDark : NfColors.mutedLight),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        a.label,
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 13.5,
                        ),
                      ),
                      if (a.isDefault) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: accent,
                            borderRadius: BorderRadius.circular(99),
                          ),
                          child: const Text(
                            'Utama',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ],
                      const Spacer(),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        tooltip: 'Ubah',
                        onPressed: () => _openForm(edit: a),
                        icon: const Icon(Icons.edit_outlined, size: 18),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        tooltip: 'Hapus',
                        onPressed: () => widget.shopVm.deleteAddress(
                          a.id,
                          phone: widget.memberPhone,
                        ),
                        icon: const Icon(
                          Icons.delete_outline_rounded,
                          size: 18,
                          color: NfColors.danger,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    a.address,
                    style: const TextStyle(fontSize: 12.5, height: 1.35),
                  ),
                  if (a.note.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(
                      'Patokan: ${a.note}',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: isDark ? NfColors.mutedDark : NfColors.mutedLight,
                      ),
                    ),
                  ],
                  if (!a.isDefault) ...[
                    const SizedBox(height: 6),
                    TextButton(
                      style: TextButton.styleFrom(
                        padding: EdgeInsets.zero,
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      onPressed: () => widget.shopVm.setPrimaryAddress(
                        a.id,
                        phone: widget.memberPhone,
                      ),
                      child: const Text(
                        'Jadikan Alamat Utama',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
        const SizedBox(height: 8),
        NfPrimaryButton(
          label: '+ Tambah Alamat Baru',
          accentColor: accent,
          height: 48,
          onPressed: () => _openForm(),
        ),
      ],
    );
  }

  Widget _buildForm(
    ScrollController scrollCtrl,
    bool isDark,
    Color accent,
  ) {
    return ListView(
      controller: scrollCtrl,
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
      children: [
        Text(
          'Cari Alamat / Jalan Terdekat',
          style: Theme.of(context).textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w800,
              ),
        ),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: isDark ? NfColors.elevatedDark : NfColors.ivory,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: isDark ? NfColors.hairlineDark : NfColors.hairlineLight,
            ),
          ),
          child: Row(
            children: [
              Icon(
                Icons.search_rounded,
                size: 19,
                color: isDark ? NfColors.mutedDark : NfColors.mutedLight,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: _searchCtrl,
                  textInputAction: TextInputAction.search,
                  onChanged: _onSearchChanged,
                  onSubmitted: _onSearchChanged,
                  decoration: const InputDecoration(
                    border: InputBorder.none,
                    hintText: 'Ketik jalan, kelurahan, atau nama tempat...',
                  ),
                ),
              ),
              if (_searching)
                NfFruitMorphLoader(size: 20, strokeWidth: 1.8, color: accent)
              else if (_searchCtrl.text.isNotEmpty)
                IconButton(
                  onPressed: () {
                    _searchCtrl.clear();
                    setState(() => _suggestions = const []);
                  },
                  icon: const Icon(Icons.close_rounded, size: 17),
                ),
            ],
          ),
        ),
        if (_suggestions.isNotEmpty)
          Container(
            margin: const EdgeInsets.only(top: 6),
            decoration: BoxDecoration(
              color: isDark ? NfColors.elevatedDark : Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: isDark ? NfColors.hairlineDark : NfColors.hairlineLight,
              ),
            ),
            child: Column(
              children: [
                for (var i = 0; i < _suggestions.length; i++) ...[
                  if (i > 0) const Divider(height: 1),
                  ListTile(
                    dense: true,
                    leading: Icon(
                      _suggestions[i].isPoi
                          ? Icons.store_rounded
                          : Icons.location_on_rounded,
                      size: 18,
                      color: accent,
                    ),
                    title: Text(
                      _suggestions[i].name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    onTap: () => _pickSuggestion(_suggestions[i]),
                  ),
                ],
              ],
            ),
          ),
        const SizedBox(height: 16),
        Wrap(
          spacing: 8,
          children: [
            for (final lbl in _labelPresets)
              ChoiceChip(
                label: Text(lbl),
                selected: _label == lbl,
                onSelected: (_) => setState(() => _label = lbl),
              ),
          ],
        ),
        const SizedBox(height: 14),
        NfUnderlineField(
          controller: _addrCtrl,
          label: 'Alamat Lengkap',
          icon: Icons.location_on_outlined,
        ),
        const SizedBox(height: 12),
        NfUnderlineField(
          controller: _noteCtrl,
          label: 'Patokan / Nomor Rumah / Pagar',
          icon: Icons.signpost_outlined,
        ),
        const SizedBox(height: 12),
        SwitchListTile.adaptive(
          contentPadding: EdgeInsets.zero,
          value: _isDefault,
          onChanged: (v) => setState(() => _isDefault = v),
          title: const Text(
            'Jadikan Alamat Utama',
            style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
          ),
          subtitle: const Text(
            'Otomatis terpilih setiap kali Anda berbelanja.',
            style: TextStyle(fontSize: 11.5),
          ),
        ),
        const SizedBox(height: 16),
        NfPrimaryButton(
          label: 'Simpan & Pakai Alamat',
          accentColor: accent,
          isLoading: _saving,
          onPressed: _saveEntry,
        ),
      ],
    );
  }
}
