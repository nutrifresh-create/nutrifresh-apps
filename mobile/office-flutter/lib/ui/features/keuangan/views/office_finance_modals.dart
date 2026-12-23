import 'package:flutter/material.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/utils/office_input_formatters.dart';
import '../../../../core/utils/terbilang.dart';
import '../../../../core/widgets/nf_glass.dart';
import '../../../../core/widgets/office_ui_kit.dart';
import '../../shell/view_models/office_view_model.dart';

/// 1. Modal Cepat Catat Keuangan (4 Mode: Pengeluaran 7 Kategori, Uang Masuk, Pindah Kas, Pintasan Hutang/Aset).
class OfficeQuickFinanceSheet extends StatefulWidget {
  const OfficeQuickFinanceSheet({
    super.key,
    required this.vm,
    this.initialMode = 'out',
    this.onJumpToDebt,
    this.onJumpToAsset,
  });

  final OfficeViewModel vm;
  final String initialMode; // 'out' | 'in' | 'res' | 'more'
  final VoidCallback? onJumpToDebt;
  final VoidCallback? onJumpToAsset;

  static Future<void> show(
    BuildContext context, {
    required OfficeViewModel vm,
    String initialMode = 'out',
    VoidCallback? onJumpToDebt,
    VoidCallback? onJumpToAsset,
  }) {
    return NfMotion.showSmoothSheet<void>(
      context: context,
      builder: (_) => OfficeQuickFinanceSheet(
        vm: vm,
        initialMode: initialMode,
        onJumpToDebt: onJumpToDebt,
        onJumpToAsset: onJumpToAsset,
      ),
    );
  }

  @override
  State<OfficeQuickFinanceSheet> createState() => _OfficeQuickFinanceSheetState();
}

class _OfficeQuickFinanceSheetState extends State<OfficeQuickFinanceSheet> {
  static const List<String> _outCategories = [
    'Listrik & Air',
    'Sewa Toko / Ruko',
    'Internet & Sistem',
    'Operasional & Perawatan',
    'Pajak & Legalitas',
    'Prive / Tarik Untung Owner',
    'Biaya Umum Lainnya',
  ];

  late String _mode;
  String _outCat = 'Operasional & Perawatan';
  String _inType = 'SETORAN'; // 'SETORAN' | 'MODAL'
  String _resDir = 'KE_CADANGAN'; // 'KE_CADANGAN' | 'DARI_CADANGAN'

  final _amtCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();
  late String _dateStr;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _mode = widget.initialMode;
    _dateStr = todayStrWib();
  }

  @override
  void dispose() {
    _amtCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  void _addPreset(int delta) {
    final cur = parseFormattedInt(_amtCtrl.text);
    _amtCtrl.text = formatIntThousands(cur + delta);
    setState(() {});
  }

  Future<void> _pickDate() async {
    final cur = DateTime.tryParse(_dateStr) ?? nowWib();
    final picked = await showDatePicker(
      context: context,
      initialDate: cur,
      firstDate: DateTime(2023),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (picked != null && mounted) {
      setState(() => _dateStr = todayStrWib(picked));
    }
  }

  Future<void> _submit() async {
    final amt = parseFormattedInt(_amtCtrl.text);
    if (amt <= 0) {
      OfficeToast.show(context, 'Masukkan nominal lebih dari Rp 0.', isWarning: true);
      return;
    }
    setState(() => _saving = true);
    try {
      await widget.vm.addQuickFinanceEntry(
        mode: _mode,
        amount: amt,
        date: _dateStr,
        categoryOrType: _mode == 'out'
            ? _outCat
            : (_mode == 'in' ? _inType : _resDir),
        note: _noteCtrl.text.trim(),
      );
      if (mounted) {
        NfMotion.success();
        Navigator.of(context).pop();
        OfficeToast.show(context, 'Mutasi ${formatRupiah(amt)} berhasil dicatat ke Buku Kas!');
      }
    } catch (e) {
      if (mounted) OfficeToast.show(context, '$e'.replaceFirst('Exception: ', ''), isError: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    final bottom = MediaQuery.viewInsetsOf(context).bottom;

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(18, 12, 18, bottom + 24),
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
          OfficeSectionHeader(
            title: 'Catat Mutasi Keuangan Cepat',
            subtitle: 'Cabang aktif: ${widget.vm.branchNameOf(widget.vm.activeWriteBranchId)}',
            color: const Color(0xFF1D4ED8),
          ),
          const SizedBox(height: 12),
          NfSlidingSegment(
            options: const ['out', 'in', 'res', 'more'],
            labels: const ['Keluar', 'Masuk', 'Pindah', 'Lainnya'],
            selected: _mode,
            accentColor: _mode == 'out'
                ? const Color(0xFFDC2626)
                : (_mode == 'in'
                    ? const Color(0xFF15803D)
                    : const Color(0xFF1D4ED8)),
            height: 40,
            fontSize: 11.8,
            onSelect: (v) => setState(() => _mode = v),
          ),
          const SizedBox(height: 14),
          if (_mode == 'more') ...[
            OfficeCard(
              padding: const EdgeInsets.all(14),
              child: Column(
                children: [
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const OfficeSquircleIcon(
                      icon: Icons.receipt_long_rounded,
                      color: Color(0xFFD97706),
                    ),
                    title: const Text('Catat Hutang Tempo / Piutang', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 13.5)),
                    subtitle: Text('Catat tagihan supplier atau piutang mitra usaha', style: TextStyle(fontSize: 11.4, color: muted)),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () {
                      Navigator.of(context).pop();
                      widget.onJumpToDebt?.call();
                    },
                  ),
                  const Divider(),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const OfficeSquircleIcon(
                      icon: Icons.devices_other_rounded,
                      color: Color(0xFF7C3AED),
                    ),
                    title: const Text('Tambah Aset & Penyusutan', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 13.5)),
                    subtitle: Text('Catat beli chiller, timbangan, motor & hitung susut otomatis', style: TextStyle(fontSize: 11.4, color: muted)),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () {
                      Navigator.of(context).pop();
                      widget.onJumpToAsset?.call();
                    },
                  ),
                ],
              ),
            ),
          ] else ...[
            if (_mode == 'out') ...[
              Text('Pilih Kategori Pengeluaran', style: TextStyle(fontSize: 11.4, fontWeight: FontWeight.w800, color: muted)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final c in _outCategories)
                    OfficePillChip(
                      label: c,
                      selected: _outCat == c,
                      compact: true,
                      color: c.contains('Prive') ? const Color(0xFFD97706) : const Color(0xFFDC2626),
                      onTap: () => setState(() => _outCat = c),
                    ),
                ],
              ),
              if (_outCat.contains('Prive'))
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    'Prive Owner otomatis dicatat sebagai Arus Kas Non-Laba (tidak memotong Laba Bersih usaha).',
                    style: TextStyle(fontSize: 11, color: const Color(0xFFD97706), fontWeight: FontWeight.w700),
                  ),
                ),
            ] else if (_mode == 'in') ...[
              NfSlidingSegment(
                options: const ['SETORAN', 'MODAL'],
                labels: const ['Setoran Kas Toko', 'Modal / Suntik Owner'],
                selected: _inType,
                accentColor: const Color(0xFF15803D),
                height: 38,
                fontSize: 11.8,
                onSelect: (v) => setState(() => _inType = v),
              ),
            ] else if (_mode == 'res') ...[
              NfSlidingSegment(
                options: const ['KE_CADANGAN', 'DARI_CADANGAN'],
                labels: const ['Kas Utama → Cadangan', 'Cadangan → Kas Utama'],
                selected: _resDir,
                accentColor: const Color(0xFF1D4ED8),
                height: 38,
                fontSize: 11.8,
                onSelect: (v) => setState(() => _resDir = v),
              ),
            ],
            const SizedBox(height: 14),
            TextField(
              controller: _amtCtrl,
              keyboardType: TextInputType.number,
              inputFormatters: const [NfThousandsInputFormatter()],
              style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w900),
              decoration: const InputDecoration(
                labelText: 'Nominal (Rp) *',
                prefixText: 'Rp ',
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final p in (_mode == 'in' ? const [500000, 1000000, 2000000] : const [50000, 100000, 500000, 1000000]))
                  OfficePillChip(
                    label: '+${formatShortRupiah(p).replaceFirst('Rp ', '')}',
                    selected: false,
                    compact: true,
                    color: const Color(0xFF0F766E),
                    onTap: () => _addPreset(p),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _pickDate,
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(46),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                    icon: const Icon(Icons.event_rounded, size: 17),
                    label: Text(formatDateStrId(_dateStr), style: const TextStyle(fontWeight: FontWeight.w800)),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _noteCtrl,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Keterangan / No. Kwitansi',
                hintText: 'Mis. Token PLN Mei / Setoran Shift Malam',
              ),
            ),
            const SizedBox(height: 16),
            OfficeGradientButton(
              label: _mode == 'out'
                  ? 'Simpan Pengeluaran'
                  : (_mode == 'in' ? 'Simpan Uang Masuk' : 'Simpan Pindah Kas'),
              icon: Icons.check_circle_rounded,
              colors: _mode == 'out'
                  ? const [Color(0xFFDC2626), Color(0xFFEA580C)]
                  : (_mode == 'in'
                      ? const [Color(0xFF15803D), Color(0xFF0F766E)]
                      : const [Color(0xFF1D4ED8), Color(0xFF0284C7)]),
              loading: _saving,
              onTap: _submit,
            ),
          ],
        ],
      ),
    );
  }
}

/// 2. Modal Catat Hutang Tempo Supplier / Piutang Mitra.
class OfficeAddDebtSheet extends StatefulWidget {
  const OfficeAddDebtSheet({super.key, required this.vm});
  final OfficeViewModel vm;

  static Future<void> show(BuildContext context, {required OfficeViewModel vm}) {
    return NfMotion.showSmoothSheet<void>(
      context: context,
      builder: (_) => OfficeAddDebtSheet(vm: vm),
    );
  }

  @override
  State<OfficeAddDebtSheet> createState() => _OfficeAddDebtSheetState();
}

class _OfficeAddDebtSheetState extends State<OfficeAddDebtSheet> {
  String _type = 'HUTANG_SUPPLIER';
  final _partyCtrl = TextEditingController();
  final _amtCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();
  String _dueDate = todayStrWib(DateTime.now().add(const Duration(days: 7)));
  bool _saving = false;

  @override
  void dispose() {
    _partyCtrl.dispose();
    _amtCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() => _saving = true);
    try {
      await widget.vm.addDebtReceivable(
        debtType: _type,
        party: _partyCtrl.text.trim(),
        amount: parseFormattedInt(_amtCtrl.text),
        dueDate: _dueDate,
        note: _noteCtrl.text.trim(),
      );
      if (mounted) {
        NfMotion.success();
        Navigator.of(context).pop();
        OfficeToast.show(context, 'Catatan Hutang/Piutang berhasil disimpan!');
      }
    } catch (e) {
      if (mounted) OfficeToast.show(context, '$e'.replaceFirst('Exception: ', ''), isError: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).brightness == Brightness.dark
        ? NfColors.mutedDark
        : NfColors.mutedLight;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(18, 12, 18, MediaQuery.viewInsetsOf(context).bottom + 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 42,
              height: 4.5,
              decoration: BoxDecoration(color: muted.withValues(alpha: 0.35), borderRadius: BorderRadius.circular(99)),
            ),
          ),
          const SizedBox(height: 12),
          const OfficeSectionHeader(
            title: 'Catat Hutang Tempo / Piutang',
            subtitle: 'Pantau jatuh tempo supplier & tagihan mitra',
            color: Color(0xFFD97706),
          ),
          const SizedBox(height: 12),
          NfSlidingSegment(
            options: const ['HUTANG_SUPPLIER', 'PIUTANG_TAGIHAN'],
            labels: const ['Hutang Supplier', 'Piutang / Tagihan'],
            selected: _type,
            accentColor: _type == 'HUTANG_SUPPLIER' ? NfColors.danger : const Color(0xFF0284C7),
            onSelect: (v) => setState(() => _type = v),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _partyCtrl,
            textCapitalization: TextCapitalization.words,
            decoration: InputDecoration(
              labelText: _type == 'HUTANG_SUPPLIER' ? 'Nama Supplier / Agen *' : 'Nama Mitra / Instansi *',
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _amtCtrl,
            keyboardType: TextInputType.number,
            inputFormatters: const [NfThousandsInputFormatter()],
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900),
            decoration: const InputDecoration(labelText: 'Nominal (Rp) *', prefixText: 'Rp '),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: () async {
              final cur = DateTime.tryParse(_dueDate) ?? nowWib();
              final picked = await showDatePicker(
                context: context,
                initialDate: cur,
                firstDate: DateTime(2023),
                lastDate: DateTime.now().add(const Duration(days: 730)),
              );
              if (picked != null && mounted) setState(() => _dueDate = todayStrWib(picked));
            },
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(46),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            ),
            icon: const Icon(Icons.event_available_rounded, size: 17),
            label: Text('Jatuh Tempo: ${formatDateStrId(_dueDate)}', style: const TextStyle(fontWeight: FontWeight.w800)),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _noteCtrl,
            decoration: const InputDecoration(labelText: 'Catatan / No. Nota (opsional)'),
          ),
          const SizedBox(height: 16),
          OfficeGradientButton(
            label: 'Simpan Catatan',
            icon: Icons.save_rounded,
            colors: const [Color(0xFFD97706), Color(0xFFEA580C)],
            loading: _saving,
            onTap: _submit,
          ),
        ],
      ),
    );
  }
}

/// 3. Modal Tambah Aset Perusahaan & Penyusutan Garis Lurus.
class OfficeAddAssetSheet extends StatefulWidget {
  const OfficeAddAssetSheet({super.key, required this.vm});
  final OfficeViewModel vm;

  static Future<void> show(BuildContext context, {required OfficeViewModel vm}) {
    return NfMotion.showSmoothSheet<void>(
      context: context,
      builder: (_) => OfficeAddAssetSheet(vm: vm),
    );
  }

  @override
  State<OfficeAddAssetSheet> createState() => _OfficeAddAssetSheetState();
}

class _OfficeAddAssetSheetState extends State<OfficeAddAssetSheet> {
  final _nameCtrl = TextEditingController();
  final _costCtrl = TextEditingController();
  final _salvageCtrl = TextEditingController(text: '0');
  final _lifeCtrl = TextEditingController(text: '36');
  String _purchaseDate = todayStrWib();
  bool _autoCashbook = true;
  bool _saving = false;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _costCtrl.dispose();
    _salvageCtrl.dispose();
    _lifeCtrl.dispose();
    super.dispose();
  }

  int get _previewMonthlyDep {
    final c = parseFormattedInt(_costCtrl.text);
    final s = parseFormattedInt(_salvageCtrl.text).clamp(0, c);
    final life = parseFormattedInt(_lifeCtrl.text, 36).clamp(1, 600);
    return ((c - s) / life).round();
  }

  Future<void> _submit() async {
    setState(() => _saving = true);
    try {
      await widget.vm.addAsset(
        name: _nameCtrl.text.trim(),
        purchaseDate: _purchaseDate,
        lifeMonths: parseFormattedInt(_lifeCtrl.text, 36),
        cost: parseFormattedInt(_costCtrl.text),
        salvage: parseFormattedInt(_salvageCtrl.text),
        autoCashbook: _autoCashbook,
      );
      if (mounted) {
        NfMotion.success();
        Navigator.of(context).pop();
        OfficeToast.show(context, 'Aset berhasil ditambahkan & penyusutan aktif!');
      }
    } catch (e) {
      if (mounted) OfficeToast.show(context, '$e'.replaceFirst('Exception: ', ''), isError: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).brightness == Brightness.dark
        ? NfColors.mutedDark
        : NfColors.mutedLight;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(18, 12, 18, MediaQuery.viewInsetsOf(context).bottom + 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 42,
              height: 4.5,
              decoration: BoxDecoration(color: muted.withValues(alpha: 0.35), borderRadius: BorderRadius.circular(99)),
            ),
          ),
          const SizedBox(height: 12),
          const OfficeSectionHeader(
            title: 'Tambah Aset Perusahaan',
            subtitle: 'Hitung penyusutan garis lurus otomatis setiap bulan',
            color: Color(0xFF7C3AED),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _nameCtrl,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(
              labelText: 'Nama Aset *',
              hintText: 'Mis. Showcase Chiller 2 Pintu / Timbangan Digital',
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                flex: 2,
                child: TextField(
                  controller: _costCtrl,
                  keyboardType: TextInputType.number,
                  inputFormatters: const [NfThousandsInputFormatter()],
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(labelText: 'Harga Beli (Rp) *', prefixText: 'Rp '),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: _lifeCtrl,
                  keyboardType: TextInputType.number,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(labelText: 'Umur (Bln)'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _salvageCtrl,
                  keyboardType: TextInputType.number,
                  inputFormatters: const [NfThousandsInputFormatter()],
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(labelText: 'Nilai Sisa (Rp)', prefixText: 'Rp '),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () async {
                    final cur = DateTime.tryParse(_purchaseDate) ?? nowWib();
                    final picked = await showDatePicker(
                      context: context,
                      initialDate: cur,
                      firstDate: DateTime(2018),
                      lastDate: DateTime.now().add(const Duration(days: 365)),
                    );
                    if (picked != null && mounted) setState(() => _purchaseDate = todayStrWib(picked));
                  },
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(50),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  icon: const Icon(Icons.event_rounded, size: 16),
                  label: Text(formatDateStrId(_purchaseDate), style: const TextStyle(fontSize: 11.4, fontWeight: FontWeight.w800)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          OfficeCard(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            radius: 14,
            tintColor: const Color(0xFF7C3AED).withValues(alpha: 0.08),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('Estimasi Penyusutan / Bulan', style: TextStyle(fontSize: 11.6, color: muted, fontWeight: FontWeight.w700)),
                Text(formatRupiah(_previewMonthlyDep), style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w900, color: Color(0xFF7C3AED))),
              ],
            ),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _autoCashbook,
            activeThumbColor: const Color(0xFF7C3AED),
            onChanged: (v) => setState(() => _autoCashbook = v),
            title: const Text('Catat otomatis ke Buku Kas (CAPEX)', style: TextStyle(fontSize: 12.6, fontWeight: FontWeight.w800)),
            subtitle: Text(
              'Memotong saldo Kas Utama tanpa dobel potong Laba Rugi bulan ini.',
              style: TextStyle(fontSize: 11, color: muted),
            ),
          ),
          const SizedBox(height: 10),
          OfficeGradientButton(
            label: 'Simpan Aset & Aktifkan Susut',
            icon: Icons.devices_other_rounded,
            colors: const [Color(0xFF7C3AED), Color(0xFF4F46E5)],
            loading: _saving,
            onTap: _submit,
          ),
        ],
      ),
    );
  }
}
