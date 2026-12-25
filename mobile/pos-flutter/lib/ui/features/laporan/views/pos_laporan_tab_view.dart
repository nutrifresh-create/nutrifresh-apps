import 'package:flutter/material.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/utils/qris_engine.dart';
import '../../../../core/utils/terbilang.dart';
import '../../../../core/widgets/nf_animations.dart';
import '../../../../core/widgets/nf_fruit_loader.dart';
import '../../../../core/widgets/nf_pull_refresh.dart';
import '../../../../core/widgets/pos_ui_kit.dart';
import '../../../../domain/models/pos_models.dart';
import '../../kasir/views/pos_receipt_modal.dart';
import '../../shell/view_models/pos_view_model.dart';
import '../../shift/views/shift_modals.dart';
import '../../stok/views/pos_product_picker_sheet.dart';
import 'pos_laporan_subtabs.dart';
import 'pos_report_exporter.dart';
import 'pos_tx_action_sheets.dart';

/// Tab 4: Laporan Lengkap 8 Sub-Tab (1:1 Web POS + Staff-Friendly + Ekspor Excel `.xlsx` 14 Sheet)
/// 1. Penjualan & Retur (4 Quick Filter, Mode Pembeli, 1-ketuk Cek QRIS, Foto Bukti, Aksi Inline)
/// 2. Kas & Tutup Shift (+ Catat Kas, VOID multi-item safe, Reprint Shift & Owner VOID Shift)
/// 3. Kulakan & Terlaris (3 KPI, Filter Supplier, 3 Foto, Lunasi Tempo, VOID & Ranking Lengkap)
/// 4. Buah Keluar-Masuk (4 KPI Volume dari Server Range, Net Periode, Kartu Stok & Log Mutasi)
/// 5. Produksi Dapur (Log Jus, Buah Potong, Parsel & Obral + VOID Produksi atomik)
/// 6. Buah Rusak & Bahan (Waste murni bebas Prive/Dapur + VOID Pemakaian Bahan atomik)
/// 7. Durian & Piutang (Rekap Kg+Butir, Varian Durian, Excel Durian & Piutang + Tagih WA)
/// 8. Audit Trail & Excel 14 Sheet (Strict Owner Only!)
class PosLaporanTabView extends StatefulWidget {
  const PosLaporanTabView({super.key, required this.vm});
  final PosViewModel vm;

  @override
  State<PosLaporanTabView> createState() => _PosLaporanTabViewState();
}

class _PosLaporanTabViewState extends State<PosLaporanTabView> {
  String _periodKey = 'today'; // today | yesterday | 7days | month | all | custom
  DateTime? _customStartWib;
  DateTime? _customEndWib;
  int _subTab = 0; // 0..7

  // Sub-Tab 1 filters
  String _txSearch = '';
  final _txSearchCtrl = TextEditingController();
  String _txQuickFilter = 'all'; // all | qris_unverified | piutang | durian
  String _buyerFilter = 'all'; // all | member | reseller | karyawan | reguler
  String _busyQrisTxId = '';

  // Sub-Tab 3 filter
  String _supplierFilter = 'ALL';

  // Sub-Tab 4 filters
  String _sfFilter = 'moved'; // moved | minus | in | all
  String _sfSearch = '';
  final _sfSearchCtrl = TextEditingController();

  // Server range state (akurat 100%, tidak terpotong cache 250 item)
  bool _loadingRange = false;
  String _loadedRangeSig = '';
  List<PosTransaction>? _rangeTxs;
  List<PosExpense>? _rangeExp;
  List<PosWasteLog>? _rangeWaste;
  List<PosSupplyUsage>? _rangeSupplies;
  List<PosPurchase>? _rangePurchases;
  List<PosShiftLog>? _rangeShifts;

  // Server stock movement logs
  bool _loadingServerLogs = false;
  bool _missingServerLogsRpc = false;
  String _loadedLogsSig = '';
  List<PosStockMovement> _serverLogs = const [];

  // Audit reload & export flags
  bool _reloadingAudit = false;
  bool _exporting = false;
  bool _wasOwnerUnlocked = false;

  @override
  void initState() {
    super.initState();
    _wasOwnerUnlocked = widget.vm.isStrictOwner;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _ensureServerRange();
    });
  }

  @override
  void dispose() {
    _txSearchCtrl.dispose();
    _sfSearchCtrl.dispose();
    super.dispose();
  }

  PosReportPeriod get _period => PosReportPeriod.fromKey(
        _periodKey,
        customStartWib: _customStartWib,
        customEndWib: _customEndWib,
      );

  Future<void> _ensureServerRange({bool force = false}) async {
    final p = _period;
    final sig = '${p.key}|${p.startUtc.toIso8601String()}|${p.endUtc.toIso8601String()}|${widget.vm.activeBranchId}';
    if (!force && _loadedRangeSig == sig) return;
    if (mounted) setState(() => _loadingRange = true);
    final res = await widget.vm.fetchServerReportRange(p);
    if (!mounted) return;
    setState(() {
      _loadedRangeSig = sig;
      _rangeTxs = res.txs;
      _rangeExp = res.expenses;
      _rangeWaste = res.wasteLogs;
      _rangeSupplies = res.supplyUsages;
      _rangePurchases = res.purchases;
      _rangeShifts = res.shiftLogs;
      _loadingRange = false;
    });
  }

  Future<void> _ensureServerLogs({bool force = false}) async {
    final p = _period;
    final sig = '${p.key}|${p.startUtc.toIso8601String()}|${p.endUtc.toIso8601String()}|${widget.vm.activeBranchId}';
    if (!force && _loadedLogsSig == sig) return;
    if (mounted) setState(() => _loadingServerLogs = true);
    final res = await widget.vm.loadStockFlowServerLogs(p);
    if (!mounted) return;
    setState(() {
      _loadedLogsSig = sig;
      _serverLogs = res.rows;
      _missingServerLogsRpc = res.missingRpc;
      _loadingServerLogs = false;
    });
  }

  Future<void> _reloadAuditLogs() async {
    if (!widget.vm.isStrictOwner) return;
    setState(() => _reloadingAudit = true);
    try {
      await widget.vm.refreshWave4Data(includeAudit: true);
    } finally {
      if (mounted) setState(() => _reloadingAudit = false);
    }
  }

  Future<void> _pickCustomRange() async {
    final now = nowWib();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2024, 1, 1),
      lastDate: DateTime(now.year, now.month, now.day),
      initialDateRange: DateTimeRange(
        start: _customStartWib ?? now.subtract(const Duration(days: 6)),
        end: _customEndWib ?? now,
      ),
    );
    if (picked != null && mounted) {
      setState(() {
        _periodKey = 'custom';
        _customStartWib = picked.start;
        _customEndWib = picked.end;
      });
      _ensureServerRange(force: true);
      if (_subTab == 3) _ensureServerLogs(force: true);
    }
  }

  Future<void> _exportFull14Sheet({
    required PosFinancialSummary summary,
    required PosStockValuation valuation,
    required List<PosTransaction> pTxs,
    required List<PosExpense> pExp,
    required List<PosShiftLog> pShifts,
    required List<PosPurchase> pPurchases,
    required List<PosStockFlowRow> flowRows,
    required List<PosWasteLog> pWaste,
    required List<PosSupplyUsage> pSupplies,
  }) async {
    if (!widget.vm.canExportReports) {
      PosToast.show(context, 'Jabatan Anda tidak memiliki izin Ekspor Laporan Excel (aktifkan di Office -> Jabatan & Akses).', isWarning: true);
      return;
    }
    setState(() => _exporting = true);
    try {
      final vm = widget.vm;
      final bytes = PosReportExporter.buildFull14SheetWorkbookBytes(
        branchName: vm.activeBranch.name,
        period: _period,
        summary: summary,
        valuation: valuation,
        periodTxs: pTxs,
        periodExpenses: pExp,
        periodShifts: pShifts,
        periodPurchases: pPurchases,
        stockFlowRows: flowRows,
        periodWasteLogs: pWaste,
        periodSupplyUsages: pSupplies,
        products: vm.products,
        members: vm.members,
        includeCost: vm.canSeeHpp,
      );
      final fname = 'NutriFresh_Laporan_Lengkap_${_period.key}_${todayStrWib()}.xlsx';
      final shareText = 'Laporan Lengkap 14 Sheet NutriFresh (${_period.label}) — ${vm.activeBranch.name}';
      final saved = await PosReportExporter.downloadExcelBytes(
        bytes: bytes,
        fileName: fname,
      );
      if (mounted) {
        NfMotion.success();
        await showPosDownloadSuccessSheet(
          context,
          file: saved,
          bytes: bytes,
          shareText: shareText,
          title: 'Excel 14 Sheet Berhasil Diunduh!',
        );
      }
    } catch (e) {
      if (mounted) PosToast.show(context, 'Gagal ekspor Excel: $e', isError: true);
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> _exportDurian(List<PosTransaction> pTxs, List<PosWasteLog> pWaste) async {
    if (!widget.vm.canExportReports) {
      PosToast.show(context, 'Jabatan Anda tidak memiliki izin Ekspor Laporan Excel (aktifkan di Office -> Jabatan & Akses).', isWarning: true);
      return;
    }
    setState(() => _exporting = true);
    try {
      final vm = widget.vm;
      final bytes = PosReportExporter.buildDurianReportBytes(
        branchName: vm.activeBranch.name,
        period: _period,
        periodTxs: pTxs,
        periodWaste: pWaste,
        periodHolds: vm.durianHolds,
        includeCost: vm.canSeeHpp,
      );
      final fname = 'NutriFresh_Durian_${_period.key}_${todayStrWib()}.xlsx';
      final shareText = 'Laporan Khusus Nutri Durian (${_period.label}) — ${vm.activeBranch.name}';
      final saved = await PosReportExporter.downloadExcelBytes(
        bytes: bytes,
        fileName: fname,
      );
      if (mounted) {
        NfMotion.success();
        await showPosDownloadSuccessSheet(
          context,
          file: saved,
          bytes: bytes,
          shareText: shareText,
          title: 'Excel Durian Berhasil Diunduh!',
        );
      }
    } catch (e) {
      if (mounted) PosToast.show(context, 'Gagal ekspor Durian: $e', isError: true);
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> _exportStockFlow(List<PosStockFlowRow> flowRows) async {
    if (!widget.vm.canExportReports) {
      PosToast.show(context, 'Jabatan Anda tidak memiliki izin Ekspor Laporan Excel (aktifkan di Office -> Jabatan & Akses).', isWarning: true);
      return;
    }
    setState(() => _exporting = true);
    try {
      if (_loadedLogsSig.isEmpty) await _ensureServerLogs(force: true);
      final vm = widget.vm;
      final bytes = PosReportExporter.buildStockFlowReportBytes(
        branchName: vm.activeBranch.name,
        period: _period,
        flowRows: flowRows,
        serverLogs: _serverLogs,
      );
      final fname = 'NutriFresh_KeluarMasuk_${_period.key}_${todayStrWib()}.xlsx';
      final shareText = 'Laporan Buah Keluar-Masuk (${_period.label}) — ${vm.activeBranch.name}';
      final saved = await PosReportExporter.downloadExcelBytes(
        bytes: bytes,
        fileName: fname,
      );
      if (mounted) {
        NfMotion.success();
        await showPosDownloadSuccessSheet(
          context,
          file: saved,
          bytes: bytes,
          shareText: shareText,
          title: 'Excel Keluar-Masuk Berhasil Diunduh!',
        );
      }
    } catch (e) {
      if (mounted) PosToast.show(context, 'Gagal ekspor Keluar-Masuk: $e', isError: true);
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> _quickToggleQris(PosTransaction tx) async {
    setState(() => _busyQrisTxId = tx.id);
    try {
      await widget.vm.toggleTxQrisVerified(tx);
      await _ensureServerRange(force: true);
      if (mounted) {
        PosToast.show(
          context,
          tx.qrisVerified ? 'Status cek QRIS dilepas.' : 'Mutasi QRIS ${tx.id} ditandai cocok ✓',
        );
      }
    } catch (e) {
      if (mounted) PosToast.show(context, '$e', isError: true);
    } finally {
      if (mounted) setState(() => _busyQrisTxId = '');
    }
  }

  @override
  Widget build(BuildContext context) {
    final vm = widget.vm;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    final accent = PosTabMood.laporan.accent;
    final period = _period;
    final isTablet = MediaQuery.sizeOf(context).width >= 760;

    // Auto-muat audit logs saat Owner baru membuka kunci PIN
    if (vm.isStrictOwner && !_wasOwnerUnlocked) {
      _wasOwnerUnlocked = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _reloadAuditLogs());
    } else if (!vm.isStrictOwner && _wasOwnerUnlocked) {
      _wasOwnerUnlocked = false;
      if (_subTab == 7) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) setState(() => _subTab = 0);
        });
      }
    }

    // Cek perubahan cabang aktif
    final expectedSig =
        '${period.key}|${period.startUtc.toIso8601String()}|${period.endUtc.toIso8601String()}|${vm.activeBranchId}';
    if (!_loadingRange && _loadedRangeSig.isNotEmpty && _loadedRangeSig != expectedSig) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _ensureServerRange());
    }

    final pTxs = _rangeTxs ?? vm.transactions.where((t) => period.contains(t.date)).toList();
    final pExp = _rangeExp ?? vm.expenses.where((e) => period.contains(e.date)).toList();
    final pWaste = _rangeWaste ?? vm.wasteLogs.where((w) => period.contains(w.date)).toList();
    final pSupplies = _rangeSupplies ?? vm.supplyUsages.where((u) => period.contains(u.date)).toList();
    final pPurchases = _rangePurchases ?? vm.purchases.where((p) => period.contains(p.date)).toList();
    final pShifts = _rangeShifts ?? vm.shiftLogs.where((s) => period.contains(s.closedAt)).toList();
    final pCfd = vm.cfdSessions.where((c) {
      final dt = c.closedAt ?? c.departedAt;
      return dt != null && period.contains(dt);
    }).toList();

    final summary = PosFinancialSummary.compute(
      txs: pTxs,
      expenses: pExp,
      wasteLogs: pWaste,
      cfdSessions: pCfd,
    );
    final valuation = PosStockValuation.compute(vm.products);
    final stockFlowRows = vm.computeStockFlowRowsFromData(
      period: period,
      rangePurchases: pPurchases,
      rangeTxs: pTxs,
      rangeWaste: pWaste,
      rangeSupplies: pSupplies,
    );

    final unverifiedQrisCount = pTxs
        .where((t) => !t.isCancelled && (t.paymentMethod == 'QRIS' || t.splitQris > 0) && !t.qrisVerified)
        .length;
    final unpaidPiutangCount = pTxs.where((t) => t.isUnpaidPiutang).length;
    final durianCount = pTxs.where((t) => !t.isCancelled && t.hasDurian).length;
    final prodCount = pWaste.where((w) => !w.isVoided && w.isKitchenProduction).length;
    final wasteOnlyCount = pWaste.where((w) => w.isTrueWaste).length;

    final tabs = [
      (idx: 0, label: '1. Penjualan (${summary.txCount})', icon: Icons.receipt_long_rounded),
      (idx: 1, label: '2. Kas & Shift', icon: Icons.account_balance_wallet_rounded),
      (idx: 2, label: '3. Kulakan & Terlaris', icon: Icons.local_shipping_rounded),
      (idx: 3, label: '4. Keluar-Masuk', icon: Icons.swap_vert_rounded),
      (idx: 4, label: '5. Produksi ($prodCount)', icon: Icons.blender_rounded),
      (idx: 5, label: '6. Rusak ($wasteOnlyCount) & Bahan', icon: Icons.delete_sweep_rounded),
      (idx: 6, label: '7. Durian & Piutang', icon: Icons.workspace_premium_rounded),
      if (vm.isStrictOwner) (idx: 7, label: '8. Audit Trail', icon: Icons.shield_rounded),
    ];

    return NfFruitPullRefresh(
      color: accent,
      onRefresh: () async {
        await Future.wait([
          vm.refreshAllData(),
          _ensureServerRange(force: true),
          if (_subTab == 3) _ensureServerLogs(force: true),
        ]);
      },
      child: ListView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 118),
        children: [
          // 1. Baris Periode + Status PIN Owner
          Row(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final p in const [
                        (k: 'today', l: 'Hari Ini'),
                        (k: 'yesterday', l: 'Kemarin'),
                        (k: '7days', l: '7 Hari'),
                        (k: 'month', l: 'Bulan Ini'),
                        (k: 'all', l: 'Semua'),
                      ]) ...[
                        PosPillChip(
                          label: p.l,
                          selected: _periodKey == p.k,
                          color: accent,
                          compact: true,
                          onTap: () {
                            setState(() => _periodKey = p.k);
                            _ensureServerRange(force: true);
                            if (_subTab == 3) _ensureServerLogs(force: true);
                          },
                        ),
                        const SizedBox(width: 6),
                      ],
                      PosPillChip(
                        label: _periodKey == 'custom' ? period.label : 'Pilih Tanggal',
                        icon: Icons.date_range_rounded,
                        selected: _periodKey == 'custom',
                        color: const Color(0xFF4F46E5),
                        compact: true,
                        onTap: _pickCustomRange,
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              PosPillChip(
                label: vm.isStrictOwner ? 'Owner' : 'PIN',
                icon: vm.isStrictOwner ? Icons.lock_open_rounded : Icons.lock_outline_rounded,
                selected: vm.isStrictOwner,
                color: vm.isStrictOwner ? const Color(0xFFD97706) : muted,
                compact: true,
                onTap: () => PosShiftModals.showOwnerPinDialog(context, vm),
              ),
            ],
          ),

          if (_loadingRange) ...[
            const SizedBox(height: 8),
            PosCard(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              radius: 14,
              child: Row(
                children: [
                  const NfFruitMorphLoader(size: 18, strokeWidth: 2),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Menarik laporan akurat "${period.label}" dari server Supabase...',
                      style: TextStyle(fontSize: 11.4, fontWeight: FontWeight.w700, color: muted),
                    ),
                  ),
                ],
              ),
            ),
          ] else if (vm.isOfflineSession || vm.offlineQueue.isNotEmpty) ...[
            const SizedBox(height: 8),
            PosCard(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              radius: 14,
              tintColor: const Color(0xFFD97706).withValues(alpha: isDark ? 0.18 : 0.1),
              child: Row(
                children: [
                  const Icon(Icons.cloud_off_rounded, size: 16, color: Color(0xFFD97706)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      vm.offlineQueue.isNotEmpty
                          ? '${vm.offlineQueue.length} nota antrean offline belum tersinkron ke server.'
                          : 'Mode offline aktif — menampilkan data cache lokal.',
                      style: const TextStyle(fontSize: 11.2, fontWeight: FontWeight.w800, color: Color(0xFFD97706)),
                    ),
                  ),
                ],
              ),
            ),
          ],

          const SizedBox(height: 12),

          // 2. 5 KPI Utama (Omset, Laba Kotor [Owner], Buah Rusak, Kas Keluar, Laba Bersih [Owner])
          _buildTopKpiGrid(vm, summary, isDark, isTablet, accent),
          const SizedBox(height: 10),

          // 3. 4 Kartu Metode Pembayaran Permanen (Tunai, QRIS, Transfer/EDC, Piutang)
          _buildPaymentMethodStrip(summary, isDark, muted),
          const SizedBox(height: 10),

          // 4. Kartu Valuasi Aset Stok Real-Time (selaras Web POS!)
          PosCard(
            padding: const EdgeInsets.all(13),
            radius: 18,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.inventory_2_rounded, size: 16, color: Color(0xFF0F766E)),
                    const SizedBox(width: 6),
                    const Expanded(
                      child: Text(
                        'VALUASI ASET STOK SAAT INI',
                        style: TextStyle(fontSize: 11.2, fontWeight: FontWeight.w900, letterSpacing: 0.4),
                      ),
                    ),
                    PosStatusBadge(
                      label: 'REAL-TIME • ${valuation.activeSkuCount} SKU',
                      color: const Color(0xFF0F766E),
                      compact: true,
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    if (vm.canSeeHpp) ...[
                      Expanded(
                        child: Container(
                          padding: const EdgeInsets.all(11),
                          decoration: BoxDecoration(
                            color: const Color(0xFFD97706).withValues(alpha: isDark ? 0.16 : 0.09),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Total Modal Stok', style: TextStyle(fontSize: 10.6, color: muted, fontWeight: FontWeight.w700)),
                              const SizedBox(height: 2),
                              Text(
                                formatRupiah(valuation.totalModalValue),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w900, color: Color(0xFFD97706)),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                    ],
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.all(11),
                        decoration: BoxDecoration(
                          color: const Color(0xFF15803D).withValues(alpha: isDark ? 0.16 : 0.09),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Potensi Omset Jual', style: TextStyle(fontSize: 10.6, color: muted, fontWeight: FontWeight.w700)),
                            const SizedBox(height: 2),
                            Text(
                              formatRupiah(valuation.totalPotentialRevenue),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w900, color: Color(0xFF15803D)),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),

          // 5. Rekap Event CFD (tampil otomatis bila ada sesi CFD pada periode)
          if (pCfd.isNotEmpty) ...[
            const SizedBox(height: 10),
            PosCard(
              padding: const EdgeInsets.all(12),
              radius: 16,
              tintColor: const Color(0xFF0284C7).withValues(alpha: isDark ? 0.16 : 0.07),
              child: Row(
                children: [
                  const PosSquircleIcon(icon: Icons.festival_rounded, color: Color(0xFF0284C7), size: 38, iconSize: 19),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Rekap Event CFD (${pCfd.length} Sesi)', style: const TextStyle(fontSize: 12.6, fontWeight: FontWeight.w900)),
                        Text(
                          'Omset CFD: ${formatRupiah(summary.cfdGross)}${vm.canSeeHpp ? ' • Laba Bersih CFD: ${formatRupiah(summary.cfdNetProfit)}' : ''}',
                          style: TextStyle(fontSize: 11.2, color: muted, fontWeight: FontWeight.w700),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],

          const SizedBox(height: 12),

          // 6. Tombol Utama Unduh Excel Lengkap (.xlsx 14 Sheet)
          PosGradientButton(
            label: 'Unduh Excel Lengkap (.xlsx • 14 Sheet)',
            icon: Icons.table_view_rounded,
            colors: const [Color(0xFF15803D), Color(0xFF0F766E)],
            loading: _exporting,
            onTap: () => _exportFull14Sheet(
              summary: summary,
              valuation: valuation,
              pTxs: pTxs,
              pExp: pExp,
              pShifts: pShifts,
              pPurchases: pPurchases,
              flowRows: stockFlowRows,
              pWaste: pWaste,
              pSupplies: pSupplies,
            ),
          ),

          const SizedBox(height: 14),

          // 7. 8 Sub-Tab Pill Horizontal
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final t in tabs) ...[
                  PosPillChip(
                    label: t.label,
                    icon: t.icon,
                    selected: _subTab == t.idx,
                    color: accent,
                    compact: true,
                    onTap: () {
                      setState(() => _subTab = t.idx);
                      if (t.idx == 3) _ensureServerLogs();
                      if (t.idx == 7 && vm.isStrictOwner) _reloadAuditLogs();
                    },
                  ),
                  const SizedBox(width: 6),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),

          // 8. Isi Sub-Tab Aktif
          if (_subTab == 0)
            _buildSalesSubTab(
              vm: vm,
              pTxs: pTxs,
              unverifiedQrisCount: unverifiedQrisCount,
              unpaidPiutangCount: unpaidPiutangCount,
              durianCount: durianCount,
              isDark: isDark,
              muted: muted,
              accent: accent,
            )
          else if (_subTab == 1)
            PosLaporanSubTabs.buildCashAndShiftSubTab(
              context: context,
              vm: vm,
              pExp: pExp,
              pShifts: pShifts,
              isDark: isDark,
              muted: muted,
              onMutated: () => _ensureServerRange(force: true),
            )
          else if (_subTab == 2)
            PosLaporanSubTabs.buildPurchaseAndTopSubTab(
              context: context,
              vm: vm,
              pPurchases: pPurchases,
              pTxs: pTxs,
              supplierFilter: _supplierFilter,
              onSupplierFilterChanged: (v) => setState(() => _supplierFilter = v),
              isDark: isDark,
              muted: muted,
              onMutated: () => _ensureServerRange(force: true),
            )
          else if (_subTab == 3)
            PosLaporanSubTabs.buildStockFlowSubTab(
              context: context,
              vm: vm,
              allRows: stockFlowRows,
              filter: _sfFilter,
              search: _sfSearch,
              searchController: _sfSearchCtrl,
              onFilterChanged: (v) => setState(() => _sfFilter = v),
              onSearchChanged: (v) => setState(() => _sfSearch = v),
              loadingServerLogs: _loadingServerLogs,
              missingServerLogsRpc: _missingServerLogsRpc,
              serverLogs: _serverLogs,
              exporting: _exporting,
              onReloadServerLogs: () => _ensureServerLogs(force: true),
              onExportStockFlow: () => _exportStockFlow(stockFlowRows),
              isDark: isDark,
              muted: muted,
            )
          else if (_subTab == 4)
            PosLaporanSubTabs.buildKitchenProductionSubTab(
              context: context,
              vm: vm,
              pWaste: pWaste,
              isDark: isDark,
              muted: muted,
              onMutated: () => _ensureServerRange(force: true),
            )
          else if (_subTab == 5)
            PosLaporanSubTabs.buildWasteAndSupplySubTab(
              context: context,
              vm: vm,
              pWaste: pWaste,
              pSupplies: pSupplies,
              isDark: isDark,
              muted: muted,
              onMutated: () => _ensureServerRange(force: true),
            )
          else if (_subTab == 6)
            PosLaporanSubTabs.buildDurianAndPiutangSubTab(
              context: context,
              vm: vm,
              pTxs: pTxs,
              exporting: _exporting,
              onExportDurian: () => _exportDurian(pTxs, pWaste),
              isDark: isDark,
              muted: muted,
              onMutated: () => _ensureServerRange(force: true),
            )
          else if (_subTab == 7 && vm.isStrictOwner)
            PosLaporanSubTabs.buildAuditOwnerSubTab(
              context: context,
              vm: vm,
              exporting: _exporting,
              reloadingAudit: _reloadingAudit,
              onReloadAudit: _reloadAuditLogs,
              onExportFull14Sheet: () => _exportFull14Sheet(
                summary: summary,
                valuation: valuation,
                pTxs: pTxs,
                pExp: pExp,
                pShifts: pShifts,
                pPurchases: pPurchases,
                flowRows: stockFlowRows,
                pWaste: pWaste,
                pSupplies: pSupplies,
              ),
              isDark: isDark,
              muted: muted,
            ),
        ],
      ),
    );
  }

  Widget _buildTopKpiGrid(
    PosViewModel vm,
    PosFinancialSummary summary,
    bool isDark,
    bool isTablet,
    Color accent,
  ) {
    final cards = <Widget>[
      _KpiHeroTile(
        label: 'Omset (${summary.txCount} Nota)',
        amount: summary.omsetGross,
        color: accent,
        icon: Icons.point_of_sale_rounded,
        isDark: isDark,
      ),
      if (vm.canSeeHpp)
        _KpiHeroTile(
          label: 'Laba Kotor',
          amount: summary.grossProfit,
          color: const Color(0xFF0284C7),
          icon: Icons.trending_up_rounded,
          isDark: isDark,
        ),
      _KpiHeroTile(
        label: 'Kas Keluar Toko',
        amount: summary.operatingExpenses,
        color: const Color(0xFFEA580C),
        icon: Icons.outbox_rounded,
        isDark: isDark,
      ),
      if (vm.canSeeHpp)
        _KpiHeroTile(
          label: 'Buah Rusak/Susut',
          amount: summary.wasteLossCost,
          color: NfColors.danger,
          icon: Icons.delete_sweep_rounded,
          isDark: isDark,
        ),
      if (vm.canSeeHpp)
        _KpiHeroTile(
          label: 'Laba Bersih Usaha',
          amount: summary.netProfit,
          color: const Color(0xFF0F766E),
          icon: Icons.savings_rounded,
          isDark: isDark,
          highlight: true,
        ),
    ];

    if (isTablet) {
      return Row(
        children: [
          for (var i = 0; i < cards.length; i++) ...[
            if (i > 0) const SizedBox(width: 8),
            Expanded(child: cards[i]),
          ],
        ],
      );
    }

    // HP: Grid 2 kolom rapi (jika jumlah ganjil, kartu terakhir full-width menonjol!)
    return Column(
      children: [
        for (var i = 0; i < cards.length; i += 2) ...[
          if (i > 0) const SizedBox(height: 8),
          if (i + 1 < cards.length)
            Row(
              children: [
                Expanded(child: cards[i]),
                const SizedBox(width: 8),
                Expanded(child: cards[i + 1]),
              ],
            )
          else
            cards[i],
        ],
      ],
    );
  }

  Widget _buildPaymentMethodStrip(PosFinancialSummary summary, bool isDark, Color muted) {
    final items = [
      (label: 'Tunai', amount: summary.cashSales, color: const Color(0xFF15803D)),
      (label: 'QRIS', amount: summary.qrisSales, color: const Color(0xFF0284C7)),
      (label: 'Transfer/EDC', amount: summary.transferSales, color: const Color(0xFF4F46E5)),
      (label: 'Piutang', amount: summary.piutangUnpaid, color: NfColors.danger),
    ];
    return Row(
      children: [
        for (var i = 0; i < items.length; i++) ...[
          if (i > 0) const SizedBox(width: 6),
          Expanded(
            child: PosCard(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
              radius: 14,
              tintColor: items[i].color.withValues(alpha: isDark ? 0.14 : 0.06),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    items[i].label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: muted),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    formatShortRupiah(items[i].amount),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12.6, fontWeight: FontWeight.w900, color: items[i].color),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }

  // ============================================================================
  // SUB-TAB 1: PENJUALAN & RETUR (WEB-STYLE DETAIL + QUICK FILTER + INLINE ACTIONS)
  // ============================================================================
  Widget _buildSalesSubTab({
    required PosViewModel vm,
    required List<PosTransaction> pTxs,
    required int unverifiedQrisCount,
    required int unpaidPiutangCount,
    required int durianCount,
    required bool isDark,
    required Color muted,
    required Color accent,
  }) {
    final q = _txSearch.trim().toLowerCase();
    final filtered = pTxs.where((t) {
      if (_txQuickFilter == 'qris_unverified' &&
          (t.isCancelled || (t.paymentMethod != 'QRIS' && t.splitQris <= 0) || t.qrisVerified)) {
        return false;
      }
      if (_txQuickFilter == 'piutang' && !t.isUnpaidPiutang) return false;
      if (_txQuickFilter == 'durian' && (t.isCancelled || !t.hasDurian)) return false;
      if (_buyerFilter != 'all' && t.buyerMode.toLowerCase() != _buyerFilter) return false;

      if (q.isNotEmpty) {
        final itemHit = t.items.any((it) => it.name.toLowerCase().contains(q));
        final match = t.customerName.toLowerCase().contains(q) ||
            t.id.toLowerCase().contains(q) ||
            t.cashier.toLowerCase().contains(q) ||
            t.paymentMethod.toLowerCase().contains(q) ||
            t.salesChannel.toLowerCase().contains(q) ||
            itemHit;
        if (!match) return false;
      }
      return true;
    }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 4 Quick Filter Chips dengan Hitungan
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              PosPillChip(
                label: 'Semua (${pTxs.length})',
                selected: _txQuickFilter == 'all',
                color: accent,
                compact: true,
                onTap: () => setState(() => _txQuickFilter = 'all'),
              ),
              const SizedBox(width: 6),
              PosPillChip(
                label: '⏳ Cek QRIS ($unverifiedQrisCount)',
                selected: _txQuickFilter == 'qris_unverified',
                color: const Color(0xFFD97706),
                compact: true,
                onTap: () => setState(() => _txQuickFilter = 'qris_unverified'),
              ),
              const SizedBox(width: 6),
              PosPillChip(
                label: '🔴 Piutang ($unpaidPiutangCount)',
                selected: _txQuickFilter == 'piutang',
                color: NfColors.danger,
                compact: true,
                onTap: () => setState(() => _txQuickFilter = 'piutang'),
              ),
              const SizedBox(width: 6),
              PosPillChip(
                label: '👑 Durian ($durianCount)',
                selected: _txQuickFilter == 'durian',
                color: const Color(0xFFB45309),
                compact: true,
                onTap: () => setState(() => _txQuickFilter = 'durian'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),

        // Pencarian + Filter Mode Pembeli
        Row(
          children: [
            Expanded(
              flex: 3,
              child: TextField(
                controller: _txSearchCtrl,
                onChanged: (v) => setState(() => _txSearch = v),
                decoration: InputDecoration(
                  hintText: 'Cari nota, pembeli, kasir, buah...',
                  prefixIcon: const Icon(Icons.search_rounded, size: 18),
                  suffixIcon: _txSearch.isNotEmpty
                      ? IconButton(
                          visualDensity: VisualDensity.compact,
                          onPressed: () {
                            _txSearchCtrl.clear();
                            setState(() => _txSearch = '');
                          },
                          icon: const Icon(Icons.close_rounded, size: 16),
                        )
                      : null,
                  isDense: true,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              flex: 2,
              child: DropdownButtonFormField<String>(
                key: ValueKey('buyer_$_buyerFilter'),
                initialValue: _buyerFilter,
                isExpanded: true,
                decoration: const InputDecoration(isDense: true, contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 10)),
                items: const [
                  DropdownMenuItem(value: 'all', child: Text('Semua Pembeli', style: TextStyle(fontSize: 12))),
                  DropdownMenuItem(value: 'member', child: Text('Member', style: TextStyle(fontSize: 12))),
                  DropdownMenuItem(value: 'reseller', child: Text('Reseller', style: TextStyle(fontSize: 12))),
                  DropdownMenuItem(value: 'karyawan', child: Text('Karyawan', style: TextStyle(fontSize: 12))),
                  DropdownMenuItem(value: 'reguler', child: Text('Umum', style: TextStyle(fontSize: 12))),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _buyerFilter = v);
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),

        if (filtered.isEmpty)
          PosEmptyCard(
            icon: Icons.receipt_long_outlined,
            title: 'Tidak ada nota penjualan',
            subtitle: 'Coba ubah periode tanggal atau filter pencarian di atas.',
            color: accent,
          )
        else
          for (final tx in filtered)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _buildRichTxCard(vm, tx, isDark, muted, accent),
            ),
      ],
    );
  }

  Widget _buildRichTxCard(
    PosViewModel vm,
    PosTransaction tx,
    bool isDark,
    Color muted,
    Color accent,
  ) {
    final isQris = tx.paymentMethod == 'QRIS' || tx.splitQris > 0;
    final itemsSummary = tx.items
        .map((it) => '${it.name} (${formatQtyUnit(it.qty, it.unit)})')
        .join(', ');
    final buyerBadge = tx.buyerMode == 'member'
        ? (label: '👑 MEMBER', color: const Color(0xFFD97706))
        : (tx.buyerMode == 'reseller'
            ? (label: '🏪 RESELLER', color: const Color(0xFF4F46E5))
            : (tx.buyerMode == 'karyawan'
                ? (label: '👤 KARYAWAN', color: const Color(0xFF0284C7))
                : null));

    return NfPressScale(
      onTap: () async {
        await PosTxDetailActionsSheet.show(context, vm: vm, tx: tx);
        _ensureServerRange(force: true);
      },
      child: PosCard(
        padding: const EdgeInsets.all(13),
        radius: 18,
        borderColor: tx.isCancelled
            ? NfColors.danger.withValues(alpha: 0.4)
            : (tx.isUnpaidPiutang ? NfColors.danger.withValues(alpha: 0.35) : null),
        child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Baris 1: Tanggal/Kasir + Total & Laba Kotor (Owner)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${formatDateTimeId(tx.date)} • ${tx.cashier}',
                      style: TextStyle(fontSize: 10.8, fontWeight: FontWeight.w700, color: muted),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      tx.id,
                      style: TextStyle(
                        fontSize: 12.6,
                        fontWeight: FontWeight.w900,
                        decoration: tx.isCancelled ? TextDecoration.lineThrough : null,
                      ),
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    formatRupiah(tx.total),
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w900,
                      color: tx.isCancelled ? NfColors.danger : accent,
                      decoration: tx.isCancelled ? TextDecoration.lineThrough : null,
                    ),
                  ),
                  if (vm.canSeeHpp)
                    Text(
                      'Laba ${formatRupiah(tx.grossProfit)}',
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF0284C7),
                      ),
                    ),
                ],
              ),
            ],
          ),

          const SizedBox(height: 6),
          // Baris 2: Badge Status, Pembeli, Kanal, Metode Bayar + 1-Ketuk Cek QRIS + Foto Bukti
          Wrap(
            spacing: 5,
            runSpacing: 5,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (tx.isCancelled)
                const PosStatusBadge(label: 'VOID', color: NfColors.danger, compact: true),
              if (tx.hasDurian)
                const PosStatusBadge(label: 'DURIAN', color: Color(0xFFD97706), compact: true),
              if (buyerBadge != null)
                PosStatusBadge(label: buyerBadge.label, color: buyerBadge.color, compact: true),
              if (tx.isOfflinePending)
                const PosStatusBadge(label: 'OFFLINE', color: Color(0xFFEA580C), compact: true),
              if (tx.isUnpaidPiutang)
                const PosStatusBadge(label: 'PIUTANG', color: NfColors.danger, compact: true),
              if (tx.returnLogs.isNotEmpty)
                PosStatusBadge(label: 'RETUR ${tx.returnLogs.length}×', color: const Color(0xFF4F46E5), compact: true),
              PosStatusBadge(
                label: '${tx.paymentMethod} • ${tx.salesChannel}',
                color: const Color(0xFF0F766E),
                compact: true,
              ),
              if (!tx.isCancelled && isQris)
                InkWell(
                  borderRadius: BorderRadius.circular(99),
                  onTap: _busyQrisTxId == tx.id ? null : () => _quickToggleQris(tx),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: (tx.qrisVerified ? const Color(0xFF15803D) : const Color(0xFFD97706))
                          .withValues(alpha: isDark ? 0.25 : 0.14),
                      borderRadius: BorderRadius.circular(99),
                      border: Border.all(
                        color: (tx.qrisVerified ? const Color(0xFF15803D) : const Color(0xFFD97706))
                            .withValues(alpha: 0.4),
                      ),
                    ),
                    child: Text(
                      _busyQrisTxId == tx.id
                          ? '...'
                          : (tx.qrisVerified ? '✓ QRIS OK' : '⏳ Cek QRIS'),
                      style: TextStyle(
                        fontSize: 10.4,
                        fontWeight: FontWeight.w900,
                        color: tx.qrisVerified ? const Color(0xFF15803D) : const Color(0xFFB45309),
                      ),
                    ),
                  ),
                ),
              if (tx.paymentProofImg.isNotEmpty)
                InkWell(
                  borderRadius: BorderRadius.circular(99),
                  onTap: () => PosImageLightbox.show(
                    context,
                    imageUrl: tx.paymentProofImg,
                    title: 'Bukti Bayar ${tx.id}',
                  ),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: const Color(0xFF0284C7).withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: const Text(
                      '📷 Bukti',
                      style: TextStyle(fontSize: 10.4, fontWeight: FontWeight.w900, color: Color(0xFF0284C7)),
                    ),
                  ),
                ),
            ],
          ),

          const SizedBox(height: 6),
          // Baris 3: Pelanggan & Rincian Item
          Text(
            tx.customerName,
            style: const TextStyle(fontSize: 12.8, fontWeight: FontWeight.w900),
          ),
          if (itemsSummary.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              itemsSummary,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11.4, color: muted, height: 1.35),
            ),
          ],
          if (tx.isCancelled && tx.voidReason.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              'Alasan VOID: ${tx.voidReason}',
              style: const TextStyle(fontSize: 11, color: NfColors.danger, fontWeight: FontWeight.w800),
            ),
          ],

          const SizedBox(height: 8),
          // Baris 4: Tombol Aksi Langsung (Cetak, Detail, Retur, Void)
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              PosPillChip(
                label: 'Cetak / Resi',
                icon: Icons.print_rounded,
                selected: false,
                color: const Color(0xFF0F766E),
                compact: true,
                onTap: () => PosReceiptModal.show(context, vm: vm, tx: tx, isReprint: true),
              ),
              if (!tx.isCancelled && vm.canVoidReturn && tx.items.isNotEmpty)
                PosPillChip(
                  label: 'Retur',
                  icon: Icons.assignment_return_rounded,
                  selected: false,
                  color: const Color(0xFF4F46E5),
                  compact: true,
                  onTap: () async {
                    await PosCustomerReturnSheet.show(context, vm: vm, tx: tx);
                    _ensureServerRange(force: true);
                  },
                ),
              if (!tx.isCancelled && vm.canVoidReturn)
                PosPillChip(
                  label: 'Void',
                  icon: Icons.block_rounded,
                  selected: false,
                  color: NfColors.danger,
                  compact: true,
                  onTap: () async {
                    final reason = await showPosVoidReasonDialog(
                      context,
                      title: 'VOID Nota ${tx.id}?',
                      description: 'Stok buah & poin member dari nota ${formatRupiah(tx.total)} akan dikembalikan atomik.',
                    );
                    if (reason == null || !mounted) return;
                    try {
                      await vm.voidTransaction(tx: tx, reason: reason);
                      await _ensureServerRange(force: true);
                      if (mounted) PosToast.show(context, 'Nota ${tx.id} berhasil di-VOID!');
                    } catch (err) {
                      if (mounted) PosToast.show(context, '$err'.replaceFirst('Exception: ', ''), isError: true);
                    }
                  },
                ),
            ],
          ),
        ],
      ),
      ),
    );
  }
}

class _KpiHeroTile extends StatelessWidget {
  const _KpiHeroTile({
    required this.label,
    required this.amount,
    required this.color,
    required this.icon,
    required this.isDark,
    this.highlight = false,
  });

  final String label;
  final int amount;
  final Color color;
  final IconData icon;
  final bool isDark;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    return PosCard(
      padding: const EdgeInsets.all(12),
      radius: 17,
      tintColor: highlight
          ? color.withValues(alpha: isDark ? 0.24 : 0.11)
          : color.withValues(alpha: isDark ? 0.14 : 0.05),
      borderColor: highlight ? color.withValues(alpha: 0.42) : color.withValues(alpha: 0.2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 15, color: color),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 10.8, fontWeight: FontWeight.w800, color: muted),
                ),
              ),
            ],
          ),
          const SizedBox(height: 5),
          NfRollingPrice(
            amount: amount,
            style: TextStyle(fontSize: highlight ? 17.5 : 15.5, fontWeight: FontWeight.w900, color: color),
          ),
        ],
      ),
    );
  }
}
