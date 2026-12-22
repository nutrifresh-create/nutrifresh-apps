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
import '../../shell/view_models/pos_view_model.dart';
import '../../stok/views/pos_smart_purchase_sheet.dart';
import '../../stok/views/pos_stock_ops_sheets.dart';
import 'pos_report_exporter.dart';
import 'pos_tx_action_sheets.dart';

/// Tab 4: Laporan Lengkap 7 Sub-Tab (Gelombang 4)
/// 1. Penjualan & Riwayat Nota (Reprint, Retur, VOID, QRIS Verified)
/// 2. Khusus Nutri Durian (Isolasi proporsional nota campur + Unduh `.xls`)
/// 3. Kas Keluar & Shift (VOID multi-item safe, Prive hanya untuk Owner)
/// 4. Buah Keluar-Masuk (Kartu Stok + Log Server + Unduh `.xls`)
/// 5. Buah Rusak (Waste) & Bahan (VOID dengan pengembalian stok atomik)
/// 6. Piutang & Tagihan (1-ketuk Pelunasan sinkron Office)
/// 7. Audit Trail & Ekspor Keuangan (Strict Owner Only!)
class PosLaporanTabView extends StatefulWidget {
  const PosLaporanTabView({super.key, required this.vm});
  final PosViewModel vm;

  @override
  State<PosLaporanTabView> createState() => _PosLaporanTabViewState();
}

class _PosLaporanTabViewState extends State<PosLaporanTabView> {
  String _periodKey = 'today'; // today | yesterday | 7days | month | custom
  DateTime? _customStartWib;
  DateTime? _customEndWib;
  int _subTab = 0; // 0..6
  String _txSearch = '';
  String _sfFilter = 'moved'; // moved | minus | in | all
  String _sfSearch = '';

  bool _loadingServerLogs = false;
  bool _missingServerLogsRpc = false;
  String _loadedLogsSig = '';
  List<PosStockMovement> _serverLogs = const [];
  bool _exporting = false;

  // Data rentang tanggal akurat langsung dari server (mengatasi batas cache 200 transaksi)
  bool _loadingRange = false;
  String _loadedRangeSig = '';
  List<PosTransaction>? _rangeTxs;
  List<PosExpense>? _rangeExp;
  List<PosWasteLog>? _rangeWaste;
  List<PosSupplyUsage>? _rangeSupplies;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _ensureServerRange();
    });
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
      _loadingRange = false;
    });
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

  Future<void> _ensureServerLogs({bool force = false}) async {
    final p = _period;
    final sig = '${p.key}|${p.startUtc.toIso8601String()}|${p.endUtc.toIso8601String()}|${widget.vm.activeBranchId}';
    if (!force && _loadedLogsSig == sig) return;
    setState(() => _loadingServerLogs = true);
    final res = await widget.vm.loadStockFlowServerLogs(p);
    if (mounted) {
      setState(() {
        _loadedLogsSig = sig;
        _serverLogs = res.rows;
        _missingServerLogsRpc = res.missingRpc;
        _loadingServerLogs = false;
      });
    }
  }

  Future<void> _exportDurian(
    List<PosTransaction> pTxs,
    List<PosWasteLog> pWaste,
    List<PosDurianHold> pHolds,
  ) async {
    setState(() => _exporting = true);
    try {
      final bytes = PosReportExporter.buildDurianReportBytes(
        branchName: widget.vm.activeBranch.name,
        period: _period,
        periodTxs: pTxs,
        periodWaste: pWaste,
        periodHolds: pHolds,
        includeCost: widget.vm.canSeeHpp,
      );
      await PosReportExporter.shareExcelBytes(
        bytes: bytes,
        baseFileName: 'Laporan_Nutri_Durian_${_periodKey}_${todayStrWib()}',
        shareMessage: 'Laporan Khusus Nutri Durian (${_period.label}) — ${widget.vm.activeBranch.name}',
      );
    } catch (e) {
      if (mounted) PosToast.show(context, 'Gagal ekspor Durian: $e', isError: true);
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> _exportStockFlow(List<PosStockFlowRow> rows) async {
    setState(() => _exporting = true);
    try {
      final bytes = PosReportExporter.buildStockFlowReportBytes(
        flowRows: rows,
        serverLogs: _serverLogs,
      );
      await PosReportExporter.shareExcelBytes(
        bytes: bytes,
        baseFileName: 'Laporan_Buah_Keluar_Masuk_${_periodKey}_${todayStrWib()}',
        shareMessage: 'Laporan Pergerakan Buah Keluar-Masuk (${_period.label}) — ${widget.vm.activeBranch.name}',
      );
    } catch (e) {
      if (mounted) PosToast.show(context, 'Gagal ekspor Keluar-Masuk: $e', isError: true);
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> _exportFinancial(
    List<PosTransaction> pTxs,
    List<PosExpense> pExp,
    List<PosWasteLog> pWaste,
    List<PosCfdSession> pCfd,
  ) async {
    setState(() => _exporting = true);
    try {
      final bytes = PosReportExporter.buildFinancialReportBytes(
        branchName: widget.vm.activeBranch.name,
        period: _period,
        txs: pTxs,
        expenses: pExp,
        wasteLogs: pWaste,
        cfdSessions: pCfd,
        includeCost: widget.vm.canSeeHpp,
      );
      await PosReportExporter.shareExcelBytes(
        bytes: bytes,
        baseFileName: 'Laporan_Keuangan_NutriFresh_${_periodKey}_${todayStrWib()}',
        shareMessage: 'Laporan Keuangan NutriFresh (${_period.label}) — ${widget.vm.activeBranch.name}',
      );
    } catch (e) {
      if (mounted) PosToast.show(context, 'Gagal ekspor Keuangan: $e', isError: true);
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final vm = widget.vm;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    final accent = PosTabMood.laporan.accent;
    final period = _period;

    // Jika cabang berganti, tarik ulang data laporan server secara otomatis
    final expectedSig = '${period.key}|${period.startUtc.toIso8601String()}|${period.endUtc.toIso8601String()}|${vm.activeBranchId}';
    if (!_loadingRange && _loadedRangeSig != expectedSig) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _ensureServerRange());
    }

    // Jika owner terkunci saat berada di tab Audit (#6), kembali aman ke Penjualan (#0)
    final safeSubTab = (!vm.isStrictOwner && _subTab == 6) ? 0 : _subTab;

    final pTxs = _rangeTxs ?? vm.transactions.where((t) => period.contains(t.date)).toList();
    final pExp = _rangeExp ?? vm.expenses.where((e) => period.contains(e.date)).toList();
    final pWaste = _rangeWaste ?? vm.wasteLogs.where((w) => period.contains(w.date)).toList();
    final pSupplies = _rangeSupplies ?? vm.supplyUsages.where((u) => period.contains(u.date)).toList();
    final pCfd = vm.cfdSessions.where((c) {
      final dt = c.closedAt ?? c.departedAt;
      return dt != null && period.contains(dt);
    }).toList();
    final pHolds = vm.durianHolds.where((h) => period.contains(h.createdAt)).toList();

    final fin = PosFinancialSummary.compute(
      txs: pTxs,
      expenses: pExp,
      wasteLogs: pWaste,
      cfdSessions: pCfd,
    );
    final unpaidPiutang = vm.transactions.where((t) => t.isUnpaidPiutang).toList();

    final subTabs = [
      (id: 0, label: 'Penjualan', icon: Icons.receipt_long_rounded, c: accent, badge: '${fin.txCount}'),
      (id: 1, label: 'Durian', icon: Icons.workspace_premium_rounded, c: const Color(0xFFD97706), badge: null),
      (id: 2, label: 'Kas & Shift', icon: Icons.account_balance_wallet_rounded, c: const Color(0xFF0F766E), badge: null),
      (id: 3, label: 'Keluar-Masuk', icon: Icons.swap_vert_rounded, c: const Color(0xFF0284C7), badge: null),
      (id: 4, label: 'Rusak & Bahan', icon: Icons.delete_sweep_rounded, c: NfColors.danger, badge: null),
      (
        id: 5,
        label: 'Piutang',
        icon: Icons.pending_actions_rounded,
        c: const Color(0xFFEA580C),
        badge: unpaidPiutang.isNotEmpty ? '${unpaidPiutang.length}' : null,
      ),
      if (vm.isStrictOwner)
        (id: 6, label: 'Audit', icon: Icons.shield_rounded, c: const Color(0xFF4F46E5), badge: null),
    ];

    return NfFruitPullRefresh(
      onRefresh: () async {
        await vm.refreshAllData();
        await _ensureServerRange(force: true);
        if (safeSubTab == 3) await _ensureServerLogs(force: true);
      },
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 120),
        children: [
          // 1. Selector Periode Rapi
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final p in const [
                  (id: 'today', label: 'Hari Ini'),
                  (id: 'yesterday', label: 'Kemarin'),
                  (id: '7days', label: '7 Hari'),
                  (id: 'month', label: 'Bulan Ini'),
                ]) ...[
                  PosPillChip(
                    label: p.label,
                    selected: _periodKey == p.id,
                    color: accent,
                    compact: true,
                    onTap: () {
                      setState(() => _periodKey = p.id);
                      _ensureServerRange(force: true);
                      if (safeSubTab == 3) _ensureServerLogs(force: true);
                    },
                  ),
                  const SizedBox(width: 6),
                ],
                PosPillChip(
                  label: _periodKey == 'custom' ? period.label : 'Custom',
                  icon: Icons.date_range_rounded,
                  selected: _periodKey == 'custom',
                  color: const Color(0xFF0284C7),
                  compact: true,
                  onTap: _pickCustomRange,
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // 2. KPI Header (STRICT RBAC: HPP/Laba 100% tersembunyi untuk Kasir & Kepala Toko!)
          NfStaggeredEntrance(
            index: 0,
            child: Row(
              children: [
                Expanded(
                  child: PosKpiTile(
                    label: 'Omset (${period.label})',
                    value: formatRupiah(fin.omsetGross),
                    priceAmount: fin.omsetGross,
                    icon: Icons.trending_up_rounded,
                    color: accent,
                    subtitle: '${fin.txCount} nota lunas',
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: vm.canSeeHpp
                      ? PosKpiTile(
                          label: 'Laba Bersih (Owner)',
                          value: formatRupiah(fin.netProfit),
                          priceAmount: fin.netProfit,
                          icon: Icons.savings_rounded,
                          color: const Color(0xFF0F766E),
                          subtitle: 'Kotor ${formatShortRupiah(fin.grossProfit)}',
                        )
                      : PosKpiTile(
                          label: 'Tunai + QRIS',
                          value: formatShortRupiah(fin.cashSales + fin.qrisSales),
                          icon: Icons.payments_rounded,
                          color: const Color(0xFF0284C7),
                          subtitle:
                              'Tunai ${formatShortRupiah(fin.cashSales)} • QRIS ${formatShortRupiah(fin.qrisSales)}',
                        ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // 3. Navigasi 7 Sub-Tab Laporan
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final t in subTabs) ...[
                  PosPillChip(
                    label: t.label,
                    icon: t.icon,
                    badge: t.badge,
                    selected: safeSubTab == t.id,
                    color: t.c,
                    compact: true,
                    onTap: () {
                      NfMotion.tap();
                      setState(() => _subTab = t.id);
                      if (t.id == 3) _ensureServerLogs();
                    },
                  ),
                  const SizedBox(width: 6),
                ],
              ],
            ),
          ),
          const SizedBox(height: 14),

          // 4. Konten Sub-Tab Aktif
          AnimatedSwitcher(
            duration: NfMotion.d(NfMotion.medium),
            child: KeyedSubtree(
              key: ValueKey('lap_sub_${safeSubTab}_${period.key}'),
              child: _buildSubTabBody(
                safeSubTab,
                vm: vm,
                period: period,
                fin: fin,
                pTxs: pTxs,
                pExp: pExp,
                pWaste: pWaste,
                pSupplies: pSupplies,
                pCfd: pCfd,
                pHolds: pHolds,
                unpaidPiutang: unpaidPiutang,
                isDark: isDark,
                muted: muted,
                accent: accent,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSubTabBody(
    int tab, {
    required PosViewModel vm,
    required PosReportPeriod period,
    required PosFinancialSummary fin,
    required List<PosTransaction> pTxs,
    required List<PosExpense> pExp,
    required List<PosWasteLog> pWaste,
    required List<PosSupplyUsage> pSupplies,
    required List<PosCfdSession> pCfd,
    required List<PosDurianHold> pHolds,
    required List<PosTransaction> unpaidPiutang,
    required bool isDark,
    required Color muted,
    required Color accent,
  }) {
    switch (tab) {
      case 1:
        return _buildDurianSubTab(vm, period, pTxs, pWaste, pHolds, isDark, muted);
      case 2:
        return _buildKasShiftSubTab(vm, pExp, isDark, muted);
      case 3:
        return _buildStockFlowSubTab(vm, period, isDark, muted);
      case 4:
        return _buildWasteAndSupplySubTab(vm, pWaste, pSupplies, isDark, muted);
      case 5:
        return _buildPiutangSubTab(vm, unpaidPiutang, isDark, muted);
      case 6:
        return _buildAuditOwnerSubTab(vm, pTxs, pExp, pWaste, pCfd, isDark, muted);
      default:
        return _buildPenjualanSubTab(vm, fin, pTxs, pExp, pWaste, pCfd, isDark, muted, accent);
    }
  }

  // === SUB-TAB 1: PENJUALAN & RIWAYAT NOTA ===
  Widget _buildPenjualanSubTab(
    PosViewModel vm,
    PosFinancialSummary fin,
    List<PosTransaction> pTxs,
    List<PosExpense> pExp,
    List<PosWasteLog> pWaste,
    List<PosCfdSession> pCfd,
    bool isDark,
    Color muted,
    Color accent,
  ) {
    // Hitung Top 5 Produk Terlaris di periode aktif
    final prodMap = <String, ({String name, String unit, double qty, int omset})>{};
    for (final tx in pTxs) {
      if (tx.isCancelled) continue;
      for (final it in tx.items) {
        final prev = prodMap[it.name];
        prodMap[it.name] = (
          name: it.name,
          unit: it.unit,
          qty: (prev?.qty ?? 0) + it.qty,
          omset: (prev?.omset ?? 0) + it.subtotal,
        );
      }
    }
    final top5 = prodMap.values.toList()..sort((a, b) => b.omset.compareTo(a.omset));

    final ql = _txSearch.trim().toLowerCase();
    final filteredTxs = pTxs.where((t) {
      if (ql.isEmpty) return true;
      return t.customerName.toLowerCase().contains(ql) ||
          t.id.toLowerCase().contains(ql) ||
          t.paymentMethod.toLowerCase().contains(ql);
    }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Breakdown Metode Bayar
        PosCard(
          padding: const EdgeInsets.all(14),
          radius: 18,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text('Rincian Metode Pembayaran', style: TextStyle(fontSize: 13.2, fontWeight: FontWeight.w900)),
                  ),
                  PosPillChip(
                    label: _exporting ? 'Menyiapkan...' : 'Unduh .xls',
                    icon: Icons.download_rounded,
                    selected: false,
                    color: accent,
                    compact: true,
                    onTap: _exporting ? () {} : () => _exportFinancial(pTxs, pExp, pWaste, pCfd),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              _MetricRow(label: 'Tunai (Laci Kasir)', value: formatRupiah(fin.cashSales), color: const Color(0xFF15803D)),
              _MetricRow(label: 'QRIS Dinamis', value: formatRupiah(fin.qrisSales), color: const Color(0xFF0F766E)),
              _MetricRow(label: 'Transfer / Debit EDC', value: formatRupiah(fin.transferSales), color: const Color(0xFF0284C7)),
              if (fin.piutangUnpaid > 0)
                _MetricRow(label: 'Piutang Belum Lunas', value: formatRupiah(fin.piutangUnpaid), color: NfColors.danger),
              if (fin.cfdGross > 0)
                _MetricRow(label: 'Omset Event CFD', value: formatRupiah(fin.cfdGross), color: const Color(0xFF7C3AED)),
              if (vm.canSeeHpp) ...[
                const Divider(height: 14),
                _MetricRow(label: 'Total HPP Modal (Owner)', value: formatRupiah(fin.totalHpp), color: muted),
                _MetricRow(label: 'Beban Operasional Murni', value: '-${formatRupiah(fin.operatingExpenses)}', color: NfColors.danger),
                _MetricRow(label: 'Kerugian Buah Rusak', value: '-${formatRupiah(fin.wasteLossCost)}', color: NfColors.danger),
                _MetricRow(
                  label: 'LABA BERSIH OPERASIONAL',
                  value: formatRupiah(fin.netProfit),
                  color: fin.netProfit >= 0 ? const Color(0xFF15803D) : NfColors.danger,
                  bold: true,
                ),
                if (fin.priveTotal > 0 || fin.kulakanCashTotal > 0)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      'Info Kas Non-Beban Laba: Kulakan Cash ${formatRupiah(fin.kulakanCashTotal)} • Prive Owner ${formatRupiah(fin.priveTotal)}',
                      style: TextStyle(fontSize: 10.5, color: muted, fontWeight: FontWeight.w600),
                    ),
                  ),
              ],
            ],
          ),
        ),

        if (top5.isNotEmpty) ...[
          const SizedBox(height: 14),
          PosSectionHeader(title: 'Top 5 Buah Terlaris', badge: '${top5.take(5).length}', color: accent),
          const SizedBox(height: 8),
          PosCard(
            padding: const EdgeInsets.all(12),
            radius: 18,
            child: Column(
              children: [
                for (var i = 0; i < top5.take(5).length; i++)
                  Padding(
                    padding: EdgeInsets.only(bottom: i < top5.take(5).length - 1 ? 8 : 0),
                    child: Row(
                      children: [
                        PosStatusBadge(label: '#${i + 1}', color: i == 0 ? const Color(0xFFD97706) : accent, compact: true),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            top5[i].name,
                            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        Text(
                          '${formatQtyUnit(top5[i].qty, top5[i].unit)} • ',
                          style: TextStyle(fontSize: 11, color: muted, fontWeight: FontWeight.w700),
                        ),
                        Text(
                          formatRupiah(top5[i].omset),
                          style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w900, color: accent),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],

        const SizedBox(height: 14),
        PosSectionHeader(
          title: 'Riwayat Nota (Ketuk untuk Aksi)',
          badge: '${filteredTxs.length}',
          color: accent,
        ),
        const SizedBox(height: 8),
        TextField(
          onChanged: (v) => setState(() => _txSearch = v),
          decoration: const InputDecoration(
            hintText: 'Cari nama pelanggan, kode TRX, atau metode...',
            prefixIcon: Icon(Icons.search_rounded, size: 19),
            isDense: true,
          ),
        ),
        const SizedBox(height: 10),
        if (filteredTxs.isEmpty)
          PosEmptyCard(
            icon: Icons.receipt_long_outlined,
            title: 'Belum ada transaksi pada periode ini',
            color: accent,
          )
        else
          for (final tx in filteredTxs.take(60))
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: NfPressScale(
                scale: 0.985,
                onTap: () => PosTxDetailActionsSheet.show(context, vm: vm, tx: tx),
                child: PosCard(
                  padding: const EdgeInsets.all(12),
                  radius: 16,
                  child: Row(
                    children: [
                      PosSquircleIcon(
                        icon: tx.hasDurian ? Icons.workspace_premium_rounded : Icons.receipt_rounded,
                        color: tx.isCancelled
                            ? NfColors.danger
                            : (tx.hasDurian ? const Color(0xFFD97706) : accent),
                        size: 38,
                        iconSize: 19,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    tx.customerName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 13.2, fontWeight: FontWeight.w900),
                                  ),
                                ),
                                if (tx.hasDurian)
                                  const PosStatusBadge(label: 'DURIAN', color: Color(0xFFD97706), compact: true),
                                if (tx.qrisVerified) ...[
                                  const SizedBox(width: 4),
                                  const PosStatusBadge(label: 'QRIS ✓', color: Color(0xFF0F766E), compact: true),
                                ],
                              ],
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${tx.id} • ${formatClockWib(tx.date)} WIB • ${tx.paymentMethod}',
                              style: TextStyle(fontSize: 11, color: muted, fontWeight: FontWeight.w600),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            formatRupiah(tx.total),
                            style: TextStyle(
                              fontSize: 13.2,
                              fontWeight: FontWeight.w900,
                              decoration: tx.isCancelled ? TextDecoration.lineThrough : null,
                              color: tx.isCancelled ? NfColors.danger : accent,
                            ),
                          ),
                          Text(
                            tx.isCancelled ? 'VOID' : '${tx.items.length} item ›',
                            style: TextStyle(
                              fontSize: 10.5,
                              color: tx.isCancelled ? NfColors.danger : muted,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
      ],
    );
  }

  // === SUB-TAB 2: KHUSUS NUTRI DURIAN ===
  Widget _buildDurianSubTab(
    PosViewModel vm,
    PosReportPeriod period,
    List<PosTransaction> pTxs,
    List<PosWasteLog> pWaste,
    List<PosDurianHold> pHolds,
    bool isDark,
    Color muted,
  ) {
    const accent = Color(0xFFD97706);
    final recap = PosDurianRecap.compute(pTxs);
    final durTxs = pTxs.where((t) => !t.isCancelled && t.hasDurian).toList();
    final durWaste = pWaste.where((w) => !w.isVoided && w.isDurian).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        PosCard(
          padding: const EdgeInsets.all(14),
          radius: 20,
          tintColor: accent.withValues(alpha: isDark ? 0.18 : 0.08),
          borderColor: accent.withValues(alpha: 0.30),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const PosSquircleIcon(icon: Icons.workspace_premium_rounded, color: accent),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Rekap Murni Nutri Durian (${period.label})', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w900)),
                        Text(
                          '${recap.txCount} nota (${recap.mixedTxCount} campur buah lain, terpisah otomatis)',
                          style: TextStyle(fontSize: 11.2, color: muted),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              NfRollingPrice(
                amount: recap.totalNet,
                style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: accent),
              ),
              const SizedBox(height: 10),
              _MetricRow(label: 'Tunai Durian', value: formatRupiah(recap.cash), color: const Color(0xFF15803D)),
              _MetricRow(label: 'QRIS Durian', value: formatRupiah(recap.qris), color: const Color(0xFF0F766E)),
              _MetricRow(label: 'Transfer / Debit Durian', value: formatRupiah(recap.transfer), color: const Color(0xFF0284C7)),
              if (recap.piutang > 0)
                _MetricRow(label: 'Piutang Durian', value: formatRupiah(recap.piutang), color: NfColors.danger),
              if (vm.canSeeHpp) ...[
                const Divider(height: 14),
                _MetricRow(label: 'HPP Modal Durian (Owner)', value: formatRupiah(recap.totalCost), color: muted),
                _MetricRow(label: 'Laba Kotor Durian (Owner)', value: formatRupiah(recap.totalProfit), color: const Color(0xFF15803D), bold: true),
              ],
              const SizedBox(height: 12),
              PosGradientButton(
                label: 'Unduh Laporan Khusus Durian (.xls)',
                icon: Icons.file_download_rounded,
                colors: const [accent, Color(0xFFB45309)],
                loading: _exporting,
                onTap: () => _exportDurian(pTxs, pWaste, pHolds),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        PosSectionHeader(
          title: 'Transaksi Durian • ${durWaste.length} Waste • ${pHolds.length} Keep/Garansi',
          badge: '${durTxs.length}',
          color: accent,
        ),
        const SizedBox(height: 8),
        if (durTxs.isEmpty)
          const PosEmptyCard(
            icon: Icons.workspace_premium_outlined,
            title: 'Belum ada penjualan Durian pada periode ini',
            color: accent,
          )
        else
          for (final tx in durTxs.take(40))
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: NfPressScale(
                onTap: () => PosTxDetailActionsSheet.show(context, vm: vm, tx: tx),
                child: PosCard(
                  padding: const EdgeInsets.all(12),
                  radius: 16,
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(tx.customerName, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w900)),
                            Text(
                              tx.items.where((i) => i.isDurian).map((i) => '${i.name} (${formatQtyUnit(i.qty, i.unit)})').join(', '),
                              style: TextStyle(fontSize: 11.2, color: muted),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        formatRupiah(tx.items.where((i) => i.isDurian).fold<int>(0, (s, i) => s + i.subtotal)),
                        style: const TextStyle(fontSize: 13.2, fontWeight: FontWeight.w900, color: accent),
                      ),
                    ],
                  ),
                ),
              ),
            ),
      ],
    );
  }

  // === SUB-TAB 3: KAS KELUAR & RIWAYAT TUTUP SHIFT ===
  Widget _buildKasShiftSubTab(
    PosViewModel vm,
    List<PosExpense> pExp,
    bool isDark,
    Color muted,
  ) {
    const accent = Color(0xFF0F766E);
    // Strict RBAC: Prive Owner disembunyikan penuh dari Kasir & Kepala Toko!
    final visibleExp = pExp.where((e) => vm.canSeeHpp || !e.isPrive).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        PosSectionHeader(title: 'Catatan Kas Keluar & Kas Masuk', badge: '${visibleExp.length}', color: accent),
        const SizedBox(height: 8),
        if (visibleExp.isEmpty)
          const PosEmptyCard(
            icon: Icons.account_balance_wallet_outlined,
            title: 'Tidak ada kas keluar pada periode ini',
            color: accent,
          )
        else
          for (final e in visibleExp.take(50))
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: PosCard(
                padding: const EdgeInsets.all(12),
                radius: 16,
                child: Row(
                  children: [
                    PosSquircleIcon(
                      icon: e.isCashIn ? Icons.south_west_rounded : Icons.north_east_rounded,
                      color: e.isVoided ? muted : (e.isCashIn ? const Color(0xFF15803D) : NfColors.danger),
                      size: 36,
                      iconSize: 18,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            e.description.isEmpty ? e.category : e.description,
                            style: TextStyle(
                              fontSize: 12.6,
                              fontWeight: FontWeight.w800,
                              decoration: e.isVoided ? TextDecoration.lineThrough : null,
                            ),
                          ),
                          Text(
                            '${formatDateTimeId(e.date)} • ${e.cashier} • ${e.category}${e.linkedPurchaseId.isNotEmpty ? ' [${e.linkedPurchaseId}]' : ''}',
                            style: TextStyle(fontSize: 10.6, color: muted),
                          ),
                        ],
                      ),
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          '${e.isCashIn ? '+' : '-'}${formatRupiah(e.amount)}',
                          style: TextStyle(
                            fontSize: 12.6,
                            fontWeight: FontWeight.w900,
                            color: e.isVoided
                                ? muted
                                : (e.isCashIn ? const Color(0xFF15803D) : NfColors.danger),
                          ),
                        ),
                        if (!e.isVoided && vm.canStoreMgmt)
                          GestureDetector(
                            onTap: () async {
                              final reason = await showPosVoidReasonDialog(
                                context,
                                title: 'VOID Kas Keluar?',
                                description: e.linkedPurchaseId.isNotEmpty
                                    ? 'Kas ini terhubung ke Faktur Kulakan ${e.linkedPurchaseId}. Seluruh item faktur kulakan juga akan dibalik stoknya secara atomik.'
                                    : 'Batalkan catatan kas senilai ${formatRupiah(e.amount)}?',
                              );
                              if (reason == null || !mounted) return;
                              try {
                                await vm.voidExpenseRecord(expense: e, reason: reason);
                                if (mounted) PosToast.show(context, 'Kas keluar di-VOID!');
                              } catch (err) {
                                if (mounted) PosToast.show(context, '$err', isError: true);
                              }
                            },
                            child: const Padding(
                              padding: EdgeInsets.only(top: 3),
                              child: Text(
                                'VOID',
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w900,
                                  color: NfColors.danger,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),

        const SizedBox(height: 16),
        PosSectionHeader(title: 'Riwayat Tutup Shift Kasir', badge: '${vm.shiftLogs.length}', color: accent),
        const SizedBox(height: 8),
        if (vm.shiftLogs.isEmpty)
          const PosEmptyCard(
            icon: Icons.lock_clock_outlined,
            title: 'Belum ada riwayat tutup shift',
            color: accent,
          )
        else
          for (final sh in vm.shiftLogs.take(20))
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: PosCard(
                padding: const EdgeInsets.all(12),
                radius: 16,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Shift ${sh.cashier} • ${formatShortDateId(sh.closedAt)}',
                            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w900),
                          ),
                        ),
                        PosStatusBadge(
                          label: sh.status,
                          color: sh.discrepancy == 0
                              ? const Color(0xFF15803D)
                              : (sh.discrepancy < 0 ? NfColors.danger : const Color(0xFF0284C7)),
                          compact: true,
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Tutup ${formatClockWib(sh.closedAt)} WIB • Sistem: ${formatRupiah(sh.expectedCash)} • Fisik: ${formatRupiah(sh.actualCash)}'
                      '${sh.discrepancy != 0 ? ' (Selisih ${sh.discrepancy > 0 ? '+' : ''}${formatRupiah(sh.discrepancy)})' : ''}',
                      style: TextStyle(fontSize: 11.2, color: muted, fontWeight: FontWeight.w700),
                    ),
                    if (sh.depositToOffice > 0)
                      Padding(
                        padding: const EdgeInsets.only(top: 3),
                        child: Text(
                          'Setoran ke Office: ${formatRupiah(sh.depositToOffice)}',
                          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: accent),
                        ),
                      ),
                    const SizedBox(height: 8),
                    Align(
                      alignment: Alignment.centerRight,
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          try {
                            await vm.printShiftReceipt(sh);
                            if (mounted) {
                              PosToast.show(context, 'Struk Tutup Shift dicetak ulang ke printer thermal!');
                            }
                          } catch (e) {
                            if (mounted) {
                              PosToast.show(context, '$e'.replaceFirst('Exception: ', ''), isError: true);
                            }
                          }
                        },
                        icon: const Icon(Icons.print_rounded, size: 15),
                        label: const Text('Cetak Ulang Struk Shift', style: TextStyle(fontSize: 11.2, fontWeight: FontWeight.w800)),
                        style: OutlinedButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
      ],
    );
  }

  // === SUB-TAB 4: BUAH KELUAR-MASUK (KARTU STOK & LOG SERVER) ===
  Widget _buildStockFlowSubTab(
    PosViewModel vm,
    PosReportPeriod period,
    bool isDark,
    Color muted,
  ) {
    const accent = Color(0xFF0284C7);
    final allRows = vm.computeStockFlowRows(period);
    final minusSkus = allRows.where((r) => r.isMinus).length;
    final movedCount = allRows.where((r) => r.hasMove || r.isMinus).length;

    final ql = _sfSearch.trim().toLowerCase();
    final shown = allRows.where((r) {
      if (ql.isNotEmpty && !r.name.toLowerCase().contains(ql) && !r.category.toLowerCase().contains(ql)) {
        return false;
      }
      if (_sfFilter == 'moved') return r.hasMove || r.isMinus;
      if (_sfFilter == 'minus') return r.isMinus;
      if (_sfFilter == 'in') return r.inKulak > 0;
      return true;
    }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        PosCard(
          padding: const EdgeInsets.all(14),
          radius: 18,
          tintColor: accent.withValues(alpha: isDark ? 0.16 : 0.07),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const PosSquircleIcon(icon: Icons.swap_vert_rounded, color: accent),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Pergerakan Buah (${period.label})', style: const TextStyle(fontSize: 13.8, fontWeight: FontWeight.w900)),
                        Text(
                          '$movedCount buah bergerak • $minusSkus stok minus belum kulak',
                          style: TextStyle(fontSize: 11.2, color: muted),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _loadingServerLogs ? null : () => _ensureServerLogs(force: true),
                      icon: const Icon(Icons.sync_rounded, size: 17),
                      label: const Text('Muat Log Server', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: PosGradientButton(
                      label: 'Unduh .xls',
                      icon: Icons.file_download_rounded,
                      colors: const [accent, Color(0xFF0369A1)],
                      height: 40,
                      loading: _exporting,
                      onTap: () => _exportStockFlow(allRows),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        TextField(
          onChanged: (v) => setState(() => _sfSearch = v),
          decoration: const InputDecoration(
            hintText: 'Cari nama buah...',
            prefixIcon: Icon(Icons.search_rounded, size: 19),
            isDense: true,
          ),
        ),
        const SizedBox(height: 8),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final f in [
                (id: 'moved', label: 'Bergerak & Minus ($movedCount)', c: accent),
                (id: 'minus', label: 'Khusus Minus ($minusSkus)', c: NfColors.danger),
                (id: 'in', label: 'Masuk Kulak (+)', c: const Color(0xFF15803D)),
                (id: 'all', label: 'Semua Produk', c: muted),
              ]) ...[
                PosPillChip(
                  label: f.label,
                  selected: _sfFilter == f.id,
                  color: f.c,
                  compact: true,
                  onTap: () => setState(() => _sfFilter = f.id),
                ),
                const SizedBox(width: 6),
              ],
            ],
          ),
        ),
        const SizedBox(height: 10),
        if (shown.isEmpty)
          const PosEmptyCard(
            icon: Icons.swap_vert_rounded,
            title: 'Belum ada pergerakan buah sesuai filter ini',
            color: accent,
          )
        else
          for (final r in shown.take(50))
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Builder(builder: (_) {
                final prod = firstOrNullOf(vm.products.where((p) => p.id == r.productId));
                return PosCard(
                  padding: const EdgeInsets.all(12),
                  radius: 16,
                  borderColor: r.isMinus ? NfColors.danger.withValues(alpha: 0.40) : null,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(r.name, style: const TextStyle(fontSize: 13.2, fontWeight: FontWeight.w900)),
                          ),
                          PosStatusBadge(
                            label: r.isMinus
                                ? 'MINUS ${formatQtyUnit(r.currentStock, r.unit)}'
                                : 'Stok ${formatQtyUnit(r.currentStock, r.unit)}',
                            color: r.isMinus ? NfColors.danger : const Color(0xFF15803D),
                            compact: true,
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 10,
                        runSpacing: 4,
                        children: [
                          Text(
                            'Masuk: +${formatQtyUnit(r.inKulak, r.unit)}',
                            style: const TextStyle(fontSize: 11.2, fontWeight: FontWeight.w800, color: Color(0xFF15803D)),
                          ),
                          Text(
                            'Terjual: -${formatQtyUnit(r.outSold, r.unit)}',
                            style: const TextStyle(fontSize: 11.2, fontWeight: FontWeight.w800, color: accent),
                          ),
                          if (r.outWaste + r.outOther > 0)
                            Text(
                              'Rusak/Lain: -${formatQtyUnit(r.outWaste + r.outOther, r.unit)}',
                              style: const TextStyle(fontSize: 11.2, fontWeight: FontWeight.w800, color: Color(0xFFD97706)),
                            ),
                        ],
                      ),
                      if (prod != null) ...[
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            PosPillChip(
                              label: 'Kartu Stok',
                              icon: Icons.history_rounded,
                              selected: false,
                              color: accent,
                              compact: true,
                              onTap: () => PosStockCardSheet.show(context, vm: vm, product: prod),
                            ),
                            const SizedBox(width: 6),
                            PosPillChip(
                              label: r.isMinus ? '+ Lunasi Minus' : '+ Kulak',
                              icon: Icons.local_shipping_rounded,
                              selected: r.isMinus,
                              color: const Color(0xFFD97706),
                              compact: true,
                              onTap: () => PosSmartPurchaseSheet.show(context, vm: vm, initialProduct: prod),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                );
              }),
            ),

        const SizedBox(height: 14),
        PosSectionHeader(title: 'Log Mutasi Menit-per-Menit (Server)', badge: '${_serverLogs.length}', color: accent),
        const SizedBox(height: 8),
        if (_loadingServerLogs)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 28),
            child: Center(child: NfFruitMorphLoader(size: 32)),
          )
        else if (_missingServerLogsRpc)
          PosCard(
            padding: const EdgeInsets.all(12),
            radius: 14,
            child: Text(
              'Rekap keluar-masuk per produk di atas sudah aktif penuh. Untuk log server rinci, pastikan migrasi RPC `nf_get_stock_movements_report` aktif di Supabase.',
              style: TextStyle(fontSize: 11.5, color: muted),
            ),
          )
        else if (_serverLogs.isEmpty)
          const PosEmptyCard(
            icon: Icons.history_rounded,
            title: 'Belum ada log mutasi server di periode ini',
            color: accent,
          )
        else
          for (final m in _serverLogs.take(40))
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
                          Text(m.productName, style: const TextStyle(fontSize: 12.4, fontWeight: FontWeight.w900)),
                          Text('${m.reason} • ${m.actor} • ${formatClockWib(m.createdAt)} WIB', style: TextStyle(fontSize: 10.6, color: muted)),
                        ],
                      ),
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          '${m.deltaQty >= 0 ? '+' : ''}${formatQtyUnit(m.deltaQty, m.unit)}',
                          style: TextStyle(
                            fontSize: 12.2,
                            fontWeight: FontWeight.w900,
                            color: m.deltaQty >= 0 ? const Color(0xFF15803D) : NfColors.danger,
                          ),
                        ),
                        Text(
                          'Sisa ${formatQtyUnit(m.stockAfter, m.unit)}',
                          style: TextStyle(fontSize: 10.2, color: m.stockAfter < 0 ? NfColors.danger : muted),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
      ],
    );
  }

  // === SUB-TAB 5: BUAH RUSAK (WASTE) & PEMAKAIAN BAHAN ===
  Widget _buildWasteAndSupplySubTab(
    PosViewModel vm,
    List<PosWasteLog> pWaste,
    List<PosSupplyUsage> pSupplies,
    bool isDark,
    Color muted,
  ) {
    final totalLoss = pWaste.where((w) => !w.isVoided).fold<int>(0, (s, w) => s + w.lossCost);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        PosSectionHeader(
          title: 'Catatan Buah Rusak / Susut (Waste)',
          badge: '${pWaste.length}',
          color: NfColors.danger,
          subtitle: vm.canSeeHpp ? 'Total kerugian modal: ${formatRupiah(totalLoss)}' : null,
        ),
        const SizedBox(height: 8),
        if (pWaste.isEmpty)
          const PosEmptyCard(
            icon: Icons.eco_outlined,
            title: 'Tidak ada catatan buah rusak di periode ini',
            color: NfColors.danger,
          )
        else
          for (final w in pWaste.take(40))
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: PosCard(
                padding: const EdgeInsets.all(12),
                radius: 16,
                child: Row(
                  children: [
                    PosSquircleIcon(
                      icon: Icons.delete_sweep_rounded,
                      color: w.isVoided ? muted : NfColors.danger,
                      size: 36,
                      iconSize: 18,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${w.productName} (${formatQtyUnit(w.qty, w.unit)})',
                            style: TextStyle(
                              fontSize: 12.8,
                              fontWeight: FontWeight.w900,
                              decoration: w.isVoided ? TextDecoration.lineThrough : null,
                            ),
                          ),
                          Text(
                            '${w.reason} • ${w.staffName} • ${formatDateTimeId(w.date)}',
                            style: TextStyle(fontSize: 10.8, color: muted),
                          ),
                        ],
                      ),
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        if (vm.canSeeHpp)
                          Text(
                            formatRupiah(w.lossCost),
                            style: TextStyle(
                              fontSize: 12.2,
                              fontWeight: FontWeight.w900,
                              color: w.isVoided ? muted : NfColors.danger,
                            ),
                          ),
                        if (!w.isVoided && vm.canStoreMgmt)
                          GestureDetector(
                            onTap: () async {
                              final reason = await showPosVoidReasonDialog(
                                context,
                                title: 'VOID Catatan Waste?',
                                description:
                                    'Stok ${w.productName} (+${formatQtyUnit(w.qty, w.unit)}) akan dikembalikan ke toko.',
                              );
                              if (reason == null || !mounted) return;
                              try {
                                await vm.voidWasteLog(log: w, reason: reason);
                                if (mounted) PosToast.show(context, 'Waste dibatalkan & stok kembali!');
                              } catch (e) {
                                if (mounted) PosToast.show(context, '$e', isError: true);
                              }
                            },
                            child: const Padding(
                              padding: EdgeInsets.only(top: 3),
                              child: Text(
                                'VOID',
                                style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w900, color: NfColors.danger),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),

        const SizedBox(height: 16),
        PosSectionHeader(
          title: 'Pemakaian Bahan & Perlengkapan',
          badge: '${pSupplies.length}',
          color: const Color(0xFF7C3AED),
        ),
        const SizedBox(height: 8),
        if (pSupplies.isEmpty)
          const PosEmptyCard(
            icon: Icons.category_outlined,
            title: 'Belum ada catatan pemakaian bahan di periode ini',
            color: Color(0xFF7C3AED),
          )
        else
          for (final u in pSupplies.take(30))
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: PosCard(
                padding: const EdgeInsets.all(12),
                radius: 14,
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(u.itemName, style: const TextStyle(fontSize: 12.6, fontWeight: FontWeight.w900)),
                          Text('${u.note} • ${u.staffName} • ${formatDateTimeId(u.date)}', style: TextStyle(fontSize: 10.6, color: muted)),
                        ],
                      ),
                    ),
                    Text(
                      '-${formatQtyUnit(u.qty, u.unit)}',
                      style: const TextStyle(fontSize: 12.6, fontWeight: FontWeight.w900, color: Color(0xFF7C3AED)),
                    ),
                  ],
                ),
              ),
            ),
      ],
    );
  }

  // === SUB-TAB 6: PIUTANG & TAGIHAN ===
  Widget _buildPiutangSubTab(
    PosViewModel vm,
    List<PosTransaction> unpaidPiutang,
    bool isDark,
    Color muted,
  ) {
    const accent = Color(0xFFEA580C);
    final totalDue = unpaidPiutang.fold<int>(0, (s, t) => s + t.netDue);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        PosCard(
          padding: const EdgeInsets.all(14),
          radius: 18,
          tintColor: accent.withValues(alpha: isDark ? 0.16 : 0.08),
          child: Row(
            children: [
              const PosSquircleIcon(icon: Icons.pending_actions_rounded, color: accent),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Total Piutang Aktif (${unpaidPiutang.length} Nota)', style: TextStyle(fontSize: 11.5, color: muted, fontWeight: FontWeight.w700)),
                    NfRollingPrice(
                      amount: totalDue,
                      style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: accent),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (unpaidPiutang.isEmpty)
          const PosEmptyCard(
            icon: Icons.check_circle_outline_rounded,
            title: 'Semua Piutang Sudah Lunas!',
            subtitle: 'Tidak ada tagihan tempo pelanggan yang menggantung saat ini.',
            color: Color(0xFF15803D),
          )
        else
          for (final tx in unpaidPiutang)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: PosCard(
                padding: const EdgeInsets.all(12),
                radius: 16,
                borderColor: accent.withValues(alpha: 0.30),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(tx.customerName, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w900)),
                          Text(
                            '${tx.id} • ${formatShortDateId(tx.date)}${tx.piutangDueDate.isNotEmpty ? ' • Tempo: ${tx.piutangDueDate}' : ''}',
                            style: TextStyle(fontSize: 11, color: muted),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            formatRupiah(tx.netDue),
                            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w900, color: accent),
                          ),
                        ],
                      ),
                    ),
                    PosPillChip(
                      label: 'Lunasi',
                      icon: Icons.payments_rounded,
                      selected: true,
                      color: const Color(0xFF15803D),
                      compact: true,
                      onTap: () => PosSettlePiutangSheet.show(context, vm: vm, tx: tx),
                    ),
                  ],
                ),
              ),
            ),
      ],
    );
  }

  // === SUB-TAB 7: AUDIT TRAIL & EKSPOR LENGKAP (STRICT OWNER ONLY!) ===
  Widget _buildAuditOwnerSubTab(
    PosViewModel vm,
    List<PosTransaction> pTxs,
    List<PosExpense> pExp,
    List<PosWasteLog> pWaste,
    List<PosCfdSession> pCfd,
    bool isDark,
    Color muted,
  ) {
    const accent = Color(0xFF4F46E5);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        PosCard(
          padding: const EdgeInsets.all(14),
          radius: 18,
          tintColor: accent.withValues(alpha: isDark ? 0.16 : 0.08),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  PosSquircleIcon(icon: Icons.shield_rounded, color: accent),
                  SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Jejak Audit & Ekspor Keuangan Owner', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w900)),
                        Text('VOID, Opname, Retur, Edit Harga & Pelunasan Piutang', style: TextStyle(fontSize: 11.2)),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              PosGradientButton(
                label: 'Unduh Laporan Keuangan Lengkap (.xls)',
                icon: Icons.file_download_rounded,
                colors: const [accent, Color(0xFF3730A3)],
                loading: _exporting,
                onTap: () => _exportFinancial(pTxs, pExp, pWaste, pCfd),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        PosSectionHeader(title: 'Log Audit Terbaru', badge: '${vm.auditLogs.length}', color: accent),
        const SizedBox(height: 8),
        if (vm.auditLogs.isEmpty)
          const PosEmptyCard(
            icon: Icons.verified_user_outlined,
            title: 'Belum ada log audit tercatat',
            color: accent,
          )
        else
          for (final a in vm.auditLogs.take(50))
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: PosCard(
                padding: const EdgeInsets.all(12),
                radius: 14,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        PosStatusBadge(
                          label: a.action,
                          color: a.action.contains('VOID') ? NfColors.danger : accent,
                          compact: true,
                        ),
                        const Spacer(),
                        Text(formatDateTimeId(a.createdAt), style: TextStyle(fontSize: 10.5, color: muted)),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(a.summary, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800)),
                    Text(
                      'Oleh: ${a.actorName} (${a.actorRole}) • Alasan: ${a.reason}',
                      style: TextStyle(fontSize: 10.8, color: muted),
                    ),
                  ],
                ),
              ),
            ),
      ],
    );
  }
}

class _MetricRow extends StatelessWidget {
  const _MetricRow({
    required this.label,
    required this.value,
    required this.color,
    this.bold = false,
  });

  final String label;
  final String value;
  final Color color;
  final bool bold;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: bold ? 12.6 : 12,
                fontWeight: bold ? FontWeight.w900 : FontWeight.w700,
              ),
            ),
          ),
          Text(
            value,
            style: TextStyle(
              fontSize: bold ? 13.5 : 12.4,
              fontWeight: FontWeight.w900,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}
