import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/utils/terbilang.dart';
import '../../../../core/widgets/nf_animations.dart';
import '../../../../core/widgets/nf_pull_refresh.dart';
import '../../../../core/widgets/office_ui_kit.dart';
import '../../../../domain/models/office_models.dart';
import '../../shell/view_models/office_view_model.dart';
import '../../keuangan/views/office_purchase_verify_sheet.dart';
import 'office_report_exporter.dart';

/// Pilar 1: Beranda Eksekutif NutriFresh Office —
/// 3 Hero Odometer Cards, Antrean ACC Bendahara, Perbandingan Cabang (bug-fixed!),
/// Laba Rugi Lengkap + Visual Ratio Bars, Neraca Mini & Arus Kas Non-Laba,
/// Rekap Khusus Nutri Durian (+ Unduh Excel Durian `.xlsx`), & Daftar Minta Kulakan (+ Salin WA).
class OfficeBerandaTabView extends StatefulWidget {
  const OfficeBerandaTabView({
    super.key,
    required this.vm,
    required this.accentColor,
    required this.onOpenQuickFinance,
    required this.onExportOfficeExcel,
  });

  final OfficeViewModel vm;
  final Color accentColor;
  final VoidCallback onOpenQuickFinance;
  final Future<void> Function() onExportOfficeExcel;

  @override
  State<OfficeBerandaTabView> createState() => _OfficeBerandaTabViewState();
}

class _OfficeBerandaTabViewState extends State<OfficeBerandaTabView> {
  String? _busyQueueId;
  bool _exportingDurian = false;

  Future<void> _handleDisburse(OfficeApprovalQueueItem item) async {
    final transferRef = await showOfficeInputSheet(
      context,
      title: 'ACC & Transfer Dana?',
      subtitle: '${item.title}\nNominal: ${formatRupiah(item.amount)}\n\nOtomatis tercatat di Buku Kas Perusahaan & mengirim notifikasi ke aplikasi Staff.',
      labelText: 'No. Referensi / Keterangan Transfer',
      hintText: 'Mis. TF BCA #1234 / Tunai',
      initialValue: 'Transfer Bank',
      confirmLabel: 'Ya, ACC & Transfer',
      icon: Icons.verified_rounded,
      color: const Color(0xFF15803D),
      requiredValue: false,
    );
    if (transferRef == null || !mounted) return;
    setState(() => _busyQueueId = item.refId);
    try {
      await widget.vm.approveAndDisburseQueueItem(item, transferRef: transferRef);
      if (mounted) {
        NfMotion.success();
        OfficeToast.show(context, '${item.title} berhasil di-ACC & dicatat di Buku Kas!', isSuccess: true);
      }
    } catch (e) {
      if (mounted) OfficeToast.show(context, '$e'.replaceFirst('Exception: ', ''), isError: true);
    } finally {
      if (mounted) setState(() => _busyQueueId = null);
    }
  }

  Future<void> _exportDurianExcel(OfficeMonthlyFinancials fin) async {
    if (_exportingDurian) return;
    final vm = widget.vm;
    if (!vm.canExportFinanceExcel) {
      OfficeToast.show(context, 'Peran Anda tidak memiliki izin ekspor Excel Durian.', isWarning: true);
      return;
    }
    setState(() => _exportingDurian = true);
    try {
      final bytes = OfficeReportExporter.buildDurianWorkbookBytes(
        ym: vm.activeMonth,
        branchLabel: vm.branchNameOf(vm.branchFilter),
        roleLabel: vm.effectiveRole,
        recap: fin.durianRecap,
      );
      final fname = 'NutriFresh_Durian_Office_${vm.activeMonth}_${vm.effectiveRole}.xlsx';
      final saved = await OfficeReportExporter.downloadExcelBytes(bytes: bytes, fileName: fname);
      if (mounted) {
        NfMotion.success();
        await showOfficeDownloadSuccessSheet(
          context,
          file: saved,
          bytes: bytes,
          shareText: 'Laporan Khusus Nutri Durian Office (${formatYearMonthId(vm.activeMonth)})',
          title: 'Excel Nutri Durian Berhasil Diunduh!',
        );
      }
    } catch (e) {
      if (mounted) OfficeToast.show(context, 'Gagal ekspor Durian: $e', isError: true);
    } finally {
      if (mounted) setState(() => _exportingDurian = false);
    }
  }

  void _copyRestockWa(List<OfficePosProduct> items) {
    final buf = StringBuffer('📦 *DAFTAR MINTA KULAKAN NUTRIFRESH*\n');
    buf.writeln('Tanggal: ${formatShortDateId(DateTime.now())}\n');
    for (var i = 0; i < items.length; i++) {
      final p = items[i];
      buf.writeln('${i + 1}. ${p.name} — Sisa ${formatQtyUnit(p.stock, p.unit)}${p.lowStockNote.isNotEmpty ? ' (${p.lowStockNote})' : ''}');
    }
    Clipboard.setData(ClipboardData(text: buf.toString().trim()));
    NfMotion.success();
    OfficeToast.show(context, 'Daftar minta kulakan (${items.length} item) disalin untuk WA!');
  }

  @override
  Widget build(BuildContext context) {
    final vm = widget.vm;
    if (!vm.canAccessBeranda) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(20),
          child: OfficeEmptyCard(
            icon: Icons.lock_rounded,
            title: 'Akses Beranda Keuangan Terbatas',
            subtitle: 'Peran Anda saat ini tidak memiliki izin menu Ringkasan & Laba Rugi.',
          ),
        ),
      );
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    final fin = vm.monthlyFinancials;
    final queue = vm.bendaharaQueue;
    final branches = vm.branchComparisonRows;
    final totalAllBranchesOmset = branches.fold<int>(0, (s, r) => s + r.monthOmset);
    final restockItems = vm.lowStockRequestedProducts;

    final wasteColor = fin.wasteRatioPct <= 3.0
        ? const Color(0xFF15803D)
        : (fin.wasteRatioPct <= 5.0 ? const Color(0xFFD97706) : NfColors.danger);
    final wasteStatus = fin.wasteRatioPct <= 3.0
        ? 'Sangat Sehat'
        : (fin.wasteRatioPct <= 5.0 ? 'Wajar' : 'Waspada Susut!');

    return NfFruitPullRefresh(
      onRefresh: vm.refreshAllData,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isWide = constraints.maxWidth >= 820;
          return ListView(
            physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
            padding: EdgeInsets.fromLTRB(16, 12, 16, isWide ? 36 : 120),
            children: [
              // 2. 3 KARTU HERO EKSEKUTIF (ODOMETER ANIMATED)
              NfStaggeredEntrance(
                index: 0,
                child: isWide
                    ? Row(
                        children: [
                          Expanded(child: _heroNetProfitCard(fin, isDark)),
                          const SizedBox(width: 12),
                          Expanded(child: _heroCashCard(fin, isDark)),
                          const SizedBox(width: 12),
                          Expanded(child: _heroNetWorthCard(fin, isDark)),
                        ],
                      )
                    : Column(
                        children: [
                          _heroNetProfitCard(fin, isDark),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(child: _heroCashCard(fin, isDark)),
                              const SizedBox(width: 10),
                              Expanded(child: _heroNetWorthCard(fin, isDark)),
                            ],
                          ),
                        ],
                      ),
              ),

              // 2B. ANTREAN VERIFIKASI KULAKAN STAF (KHUSUS OWNER)
              if (vm.isStrictOwner && vm.pendingOwnerPurchases.isNotEmpty) ...[
                const SizedBox(height: 16),
                OfficeCard(
                  tintColor: const Color(0xFFD97706).withValues(alpha: isDark ? 0.18 : 0.07),
                  borderColor: const Color(0xFFD97706).withValues(alpha: 0.40),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      OfficeSectionHeader(
                        title: 'Kulakan Staf Menunggu Harga Owner',
                        badge: '${vm.pendingOwnerPurchases.length} Faktur',
                        subtitle: 'Cek foto timbangan, koreksi krat/tare, isi harga beli & langsung update harga jual',
                        color: const Color(0xFFD97706),
                      ),
                      const SizedBox(height: 10),
                      for (final pur in vm.pendingOwnerPurchases.take(6))
                        Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.all(11),
                          decoration: BoxDecoration(
                            color: isDark ? NfColors.cardDark : Colors.white,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: pur.hasUnweighedCrate
                                  ? const Color(0xFFD97706).withValues(alpha: 0.45)
                                  : (isDark ? Colors.white10 : Colors.black.withValues(alpha: 0.06)),
                            ),
                          ),
                          child: Row(
                            children: [
                              const OfficeSquircleIcon(
                                icon: Icons.local_shipping_rounded,
                                color: Color(0xFFD97706),
                                size: 36,
                                iconSize: 18,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      pur.supplierName,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(fontSize: 12.8, fontWeight: FontWeight.w900),
                                    ),
                                    Text(
                                      '${pur.productName} • ${pur.staffName}${pur.hasUnweighedCrate ? " • ⚠️ dgn krat" : ""}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(fontSize: 11, color: muted),
                                    ),
                                    if (pur.cashFromDrawer > 0)
                                      Text(
                                        'Cash Laci Toko: ${formatRupiah(pur.cashFromDrawer)}',
                                        style: const TextStyle(
                                          fontSize: 10.8,
                                          fontWeight: FontWeight.w800,
                                          color: Color(0xFF15803D),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              OfficePillChip(
                                label: 'Isi Harga',
                                selected: true,
                                compact: true,
                                color: const Color(0xFFD97706),
                                onTap: () => OfficePurchaseVerifySheet.show(
                                  context,
                                  vm: vm,
                                  purchase: pur,
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ],

              // 3. ANTREAN ACC & TRANSFER BENDAHARA (GAJI + KASBON + PINJAMAN)
              if (queue.isNotEmpty) ...[
                const SizedBox(height: 16),
                NfStaggeredEntrance(
                  index: 1,
                  child: OfficeCard(
                    tintColor: const Color(0xFF7C3AED).withValues(alpha: isDark ? 0.16 : 0.06),
                    borderColor: const Color(0xFF7C3AED).withValues(alpha: 0.30),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        OfficeSectionHeader(
                          title: 'Antrean ACC & Transfer Bendahara',
                          badge: '${queue.length} Ajuan',
                          subtitle: 'Total dana menunggu pencairan: ${formatRupiah(queue.fold<int>(0, (s, e) => s + e.amount))}',
                          color: const Color(0xFF7C3AED),
                        ),
                        const SizedBox(height: 12),
                        for (final q in queue) ...[
                          Container(
                            margin: const EdgeInsets.only(bottom: 8),
                            padding: const EdgeInsets.all(11),
                            decoration: BoxDecoration(
                              color: isDark ? NfColors.cardDark : Colors.white,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: isDark ? Colors.white10 : Colors.black.withValues(alpha: 0.06),
                              ),
                            ),
                            child: Row(
                              children: [
                                OfficeSquircleIcon(
                                  icon: q.kind == 'payroll'
                                      ? Icons.payments_rounded
                                      : (q.kind == 'kasbon'
                                          ? Icons.request_quote_rounded
                                          : Icons.account_balance_rounded),
                                  color: q.kind == 'payroll'
                                      ? const Color(0xFF7C3AED)
                                      : const Color(0xFFD97706),
                                  size: 36,
                                  iconSize: 18,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(q.title, style: const TextStyle(fontSize: 12.6, fontWeight: FontWeight.w900)),
                                      Text(q.subtitle, style: TextStyle(fontSize: 11, color: muted)),
                                      Text(
                                        formatRupiah(q.amount),
                                        style: const TextStyle(fontSize: 12.4, fontWeight: FontWeight.w900, color: Color(0xFF0F766E)),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                if (vm.canManageFinance)
                                  OfficePillChip(
                                    label: _busyQueueId == q.refId ? 'Proses...' : 'ACC & TF',
                                    selected: true,
                                    compact: true,
                                    color: const Color(0xFF15803D),
                                    onTap: _busyQueueId != null ? () {} : () => _handleDisburse(q),
                                  )
                                else
                                  const OfficeStatusBadge(label: 'Tunggu Bendahara', color: Color(0xFFD97706), compact: true),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ],

              // 4. PERBANDINGAN CABANG & MUTASI STOK (FIX BUG WEB: OMSET PER CABANG AKURAT!)
              if (branches.length >= 2 || vm.stockTransfers.isNotEmpty) ...[
                const SizedBox(height: 16),
                NfStaggeredEntrance(
                  index: 2,
                  child: OfficeCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        OfficeSectionHeader(
                          title: 'Perbandingan Cabang & Mutasi Stok',
                          badge: vm.pendingTransferCount > 0
                              ? '${vm.pendingTransferCount} Transfer Aktif'
                              : '${vm.stockTransfers.length} Mutasi',
                          subtitle: 'Omset bulan ${formatYearMonthId(vm.activeMonth, short: true)} & SKU aktif per gerai',
                          color: const Color(0xFF0284C7),
                        ),
                        const SizedBox(height: 12),
                        for (final row in branches) ...[
                          Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            row.branch.name,
                                            style: const TextStyle(fontSize: 12.6, fontWeight: FontWeight.w900),
                                          ),
                                          Text(
                                            '${row.branch.id} • Laba ${formatRupiah(row.monthNetProfit)}',
                                            style: TextStyle(
                                              fontSize: 10.6,
                                              fontWeight: FontWeight.w700,
                                              color: row.monthNetProfit >= 0 ? muted : NfColors.danger,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    OfficeStatusBadge(
                                      label: '${row.activeSkuCount} SKU',
                                      color: const Color(0xFF0284C7),
                                      compact: true,
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      formatRupiah(row.monthOmset),
                                      style: const TextStyle(fontSize: 12.4, fontWeight: FontWeight.w900, color: Color(0xFF0F766E)),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 5),
                                OfficeRatioBar(
                                  height: 7,
                                  segments: [
                                    (weight: row.monthOmset.toDouble(), color: const Color(0xFF0F766E)),
                                    (
                                      weight: (totalAllBranchesOmset - row.monthOmset)
                                          .clamp(0, totalAllBranchesOmset)
                                          .toDouble(),
                                      color: isDark ? Colors.white12 : Colors.black.withValues(alpha: 0.06),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ],

              // 5. LABA RUGI + NERACA MINI (2 KOLOM DI TABLET/PC, VERTIKAL DI HP)
              const SizedBox(height: 16),
              NfStaggeredEntrance(
                index: 3,
                child: isWide
                    ? Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: _buildProfitLossCard(fin, wasteColor, wasteStatus, muted)),
                          const SizedBox(width: 14),
                          Expanded(child: _buildBalanceSheetCard(fin, muted)),
                        ],
                      )
                    : Column(
                        children: [
                          _buildProfitLossCard(fin, wasteColor, wasteStatus, muted),
                          const SizedBox(height: 14),
                          _buildBalanceSheetCard(fin, muted),
                        ],
                      ),
              ),

              // 6. SOROTAN OPERASIONAL: REKAP NUTRI DURIAN & DAFTAR MINTA KULAKAN
              const SizedBox(height: 16),
              NfStaggeredEntrance(
                index: 4,
                child: isWide
                    ? Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: _buildDurianHighlightCard(fin, muted, isDark)),
                          const SizedBox(width: 14),
                          Expanded(child: _buildRestockRequestCard(restockItems, muted)),
                        ],
                      )
                    : Column(
                        children: [
                          _buildDurianHighlightCard(fin, muted, isDark),
                          const SizedBox(height: 14),
                          _buildRestockRequestCard(restockItems, muted),
                        ],
                      ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _heroNetProfitCard(OfficeMonthlyFinancials fin, bool isDark) {
    final pos = fin.netProfit >= 0;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: pos
              ? const [Color(0xFF0F766E), Color(0xFF15803D)]
              : const [Color(0xFFDC2626), Color(0xFFB91C1C)],
        ),
        borderRadius: BorderRadius.circular(22),
        boxShadow: [
          BoxShadow(
            color: (pos ? const Color(0xFF0F766E) : const Color(0xFFDC2626)).withValues(alpha: 0.28),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.trending_up_rounded, color: Colors.white70, size: 18),
              const SizedBox(width: 6),
              const Expanded(
                child: Text(
                  'Laba Bersih Usaha',
                  style: TextStyle(color: Colors.white70, fontSize: 11.8, fontWeight: FontWeight.w800),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.20),
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  'Margin ${fin.netMarginPct.toStringAsFixed(1)}%',
                  style: const TextStyle(color: Colors.white, fontSize: 10.2, fontWeight: FontWeight.w900),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          NfRollingPrice(
            amount: fin.netProfit,
            style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w900),
          ),
          const SizedBox(height: 4),
          Text(
            '${fin.txCount} nota POS • Omset ${formatShortRupiah(fin.posOmset)}',
            style: TextStyle(color: Colors.white.withValues(alpha: 0.82), fontSize: 11.2, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }

  Widget _heroCashCard(OfficeMonthlyFinancials fin, bool isDark) {
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    return OfficeCard(
      padding: const EdgeInsets.all(15),
      tintColor: const Color(0xFF1D4ED8).withValues(alpha: isDark ? 0.16 : 0.06),
      borderColor: const Color(0xFF1D4ED8).withValues(alpha: 0.22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const OfficeSquircleIcon(
                icon: Icons.account_balance_wallet_rounded,
                color: Color(0xFF1D4ED8),
                size: 32,
                iconSize: 17,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Kas Perusahaan',
                      style: TextStyle(fontSize: 11.4, color: muted, fontWeight: FontWeight.w800),
                    ),
                    Text(
                      widget.vm.serverCash.fromServer && widget.vm.serverCash.branchFilter == widget.vm.branchFilter
                          ? 'Server RPC Live'
                          : 'Kalkulasi Lokal',
                      style: TextStyle(
                        fontSize: 9.6,
                        fontWeight: FontWeight.w800,
                        color: widget.vm.serverCash.fromServer ? const Color(0xFF15803D) : muted,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          NfRollingPrice(
            amount: fin.mainCash,
            style: const TextStyle(fontSize: 17.5, fontWeight: FontWeight.w900, color: Color(0xFF1D4ED8)),
          ),
          const SizedBox(height: 4),
          Text(
            'Cadangan: ${formatShortRupiah(fin.reserveCash)}',
            style: TextStyle(fontSize: 10.8, color: muted, fontWeight: FontWeight.w700),
          ),
          Text(
            'Setoran Bln: ${formatShortRupiah(fin.monthTransferIn)}',
            style: const TextStyle(fontSize: 10.5, color: Color(0xFF15803D), fontWeight: FontWeight.w800),
          ),
        ],
      ),
    );
  }

  Widget _heroNetWorthCard(OfficeMonthlyFinancials fin, bool isDark) {
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    return OfficeCard(
      padding: const EdgeInsets.all(15),
      tintColor: const Color(0xFF7C3AED).withValues(alpha: isDark ? 0.16 : 0.06),
      borderColor: const Color(0xFF7C3AED).withValues(alpha: 0.22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const OfficeSquircleIcon(
                icon: Icons.diamond_rounded,
                color: Color(0xFF7C3AED),
                size: 32,
                iconSize: 17,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Kekayaan Bersih',
                  style: TextStyle(fontSize: 11.4, color: muted, fontWeight: FontWeight.w800),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          NfRollingPrice(
            amount: fin.netWorth,
            style: const TextStyle(fontSize: 17.5, fontWeight: FontWeight.w900, color: Color(0xFF7C3AED)),
          ),
          const SizedBox(height: 4),
          Text(
            'Stok: ${formatShortRupiah(fin.stockCostVal)}',
            style: TextStyle(fontSize: 10.8, color: muted, fontWeight: FontWeight.w700),
          ),
          Text(
            'Aset: ${formatShortRupiah(fin.totalBookVal)}',
            style: TextStyle(fontSize: 10.5, color: muted, fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }

  Widget _buildProfitLossCard(
    OfficeMonthlyFinancials fin,
    Color wasteColor,
    String wasteStatus,
    Color muted,
  ) {
    return OfficeCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          OfficeSectionHeader(
            title: 'Laporan Laba Rugi Toko Buah',
            subtitle: '${formatYearMonthId(fin.ym)} • ${widget.vm.branchNameOf(fin.branchFilter)}',
            badge: '${fin.txCount} Nota',
            color: const Color(0xFF0F766E),
          ),
          const SizedBox(height: 12),
          _finRow('Omset Kotor POS', formatRupiah(fin.posOmset), const Color(0xFF0F766E), bold: true),
          const SizedBox(height: 6),
          OfficeRatioBar(
            height: 8,
            segments: [
              (weight: fin.posOmsetTunai.toDouble(), color: const Color(0xFF15803D)),
              (weight: fin.posOmsetQris.toDouble(), color: const Color(0xFF0284C7)),
              (weight: fin.posOmsetTransfer.toDouble(), color: const Color(0xFF7C3AED)),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              _miniDot('Tunai ${formatRupiah(fin.posOmsetTunai)}', const Color(0xFF15803D)),
              _miniDot('QRIS ${formatRupiah(fin.posOmsetQris)}', const Color(0xFF0284C7)),
              _miniDot('TF/EDC ${formatRupiah(fin.posOmsetTransfer)}', const Color(0xFF7C3AED)),
            ],
          ),
          const Divider(height: 18),
          _finRow('HPP / Modal Buah Terjual', '- ${formatRupiah(fin.posHpp)}', muted),
          Row(
            children: [
              const Expanded(
                child: Text('Kerugian Buah Susut / Busuk', style: TextStyle(fontSize: 12.2, fontWeight: FontWeight.w600)),
              ),
              OfficeStatusBadge(
                label: '${fin.wasteRatioPct.toStringAsFixed(1)}% $wasteStatus',
                color: wasteColor,
                compact: true,
              ),
              const SizedBox(width: 8),
              Text(
                '- ${formatRupiah(fin.posWasteLoss)}',
                style: TextStyle(fontSize: 12.4, fontWeight: FontWeight.w800, color: wasteColor),
              ),
            ],
          ),
          const SizedBox(height: 6),
          _finRow('Laba Kotor (Setelah Susut)', formatRupiah(fin.grossProfitAfterWaste), const Color(0xFF15803D), bold: true),
          const Divider(height: 18),
          _finRow('Biaya Operasional Laci POS & Fee', '- ${formatRupiah(fin.posOpsTotal)}', const Color(0xFFDC2626)),
          _finRow('Beban Operasional Kantor', '- ${formatRupiah(fin.monthOfficeOpExp)}', const Color(0xFFDC2626)),
          _finRow('Penyusutan Aset Bulanan', '- ${formatRupiah(fin.monthDepTotal)}', const Color(0xFFD97706)),
          const Divider(height: 18),
          _finRow(
            'LABA BERSIH USAHA',
            formatRupiah(fin.netProfit),
            fin.netProfit >= 0 ? const Color(0xFF15803D) : NfColors.danger,
            bold: true,
            large: true,
          ),
          const SizedBox(height: 6),
          Text(
            'Catatan akuntansi: Beli Aset (Capex), Modal & Prive Owner tidak memotong Laba (bebas dobel hitung).',
            style: TextStyle(fontSize: 10.6, color: muted, fontStyle: FontStyle.italic),
          ),
        ],
      ),
    );
  }

  Widget _buildBalanceSheetCard(OfficeMonthlyFinancials fin, Color muted) {
    final sortedCats = fin.expenseByCategory.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final totalExp = sortedCats.fold<int>(0, (s, e) => s + e.value);

    return OfficeCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const OfficeSectionHeader(
            title: 'Neraca Mini & Arus Kas Non-Laba',
            subtitle: 'Posisi harta real-time & mutasi modal/aset/prive',
            color: Color(0xFF1D4ED8),
          ),
          const SizedBox(height: 12),
          _finRow('Total Kas (Utama + Cadangan)', formatRupiah(fin.totalCash), const Color(0xFF1D4ED8), bold: true),
          _finRow('Modal Stok di Rak Toko', formatRupiah(fin.stockCostVal), const Color(0xFF0F766E)),
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text(
              'Potensi omset jual stok: ${formatRupiah(fin.stockRevVal)}',
              textAlign: TextAlign.right,
              style: TextStyle(fontSize: 10.6, color: muted, fontStyle: FontStyle.italic),
            ),
          ),
          _finRow('Nilai Buku Aset Perusahaan', formatRupiah(fin.totalBookVal), const Color(0xFF7C3AED)),
          _finRow('Total Piutang (Mitra & Karyawan)', formatRupiah(fin.unpaidRec), const Color(0xFF0284C7)),
          _finRow('Total Hutang Supplier', '- ${formatRupiah(fin.unpaidPay)}', NfColors.danger),
          const Divider(height: 18),
          Text('Arus Kas Non-Laba (${formatYearMonthId(fin.ym, short: true)})', style: TextStyle(fontSize: 11.4, fontWeight: FontWeight.w900, color: muted)),
          const SizedBox(height: 6),
          Wrap(
            spacing: 7,
            runSpacing: 7,
            children: [
              OfficeStatusBadge(label: 'Capex Aset: ${formatRupiah(fin.monthCapex)}', color: const Color(0xFF7C3AED)),
              OfficeStatusBadge(label: 'Modal Owner: ${formatRupiah(fin.monthModalIn)}', color: const Color(0xFF15803D)),
              OfficeStatusBadge(label: 'Prive Owner: ${formatRupiah(fin.monthPrive)}', color: const Color(0xFFD97706)),
            ],
          ),
          if (sortedCats.isNotEmpty) ...[
            const Divider(height: 20),
            Text('Rincian Beban Kantor (${sortedCats.length} kategori)', style: TextStyle(fontSize: 11.4, fontWeight: FontWeight.w900, color: muted)),
            const SizedBox(height: 8),
            for (final e in sortedCats) ...[
              Padding(
                padding: const EdgeInsets.only(bottom: 7),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(e.key, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11.8, fontWeight: FontWeight.w700)),
                        ),
                        Text(formatRupiah(e.value), style: const TextStyle(fontSize: 11.8, fontWeight: FontWeight.w900)),
                      ],
                    ),
                    const SizedBox(height: 3),
                    OfficeRatioBar(
                      height: 5,
                      segments: [
                        (weight: e.value.toDouble(), color: const Color(0xFFEA580C)),
                        (weight: (totalExp - e.value).clamp(0, totalExp).toDouble(), color: Colors.black.withValues(alpha: 0.06)),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _buildDurianHighlightCard(OfficeMonthlyFinancials fin, Color muted, bool isDark) {
    final dur = fin.durianRecap;
    return OfficeCard(
      tintColor: const Color(0xFFD97706).withValues(alpha: isDark ? 0.16 : 0.07),
      borderColor: const Color(0xFFD97706).withValues(alpha: 0.28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          OfficeSectionHeader(
            title: 'Rekap Khusus Nutri Durian',
            subtitle: '${dur.txCount} nota (${dur.mixedTxCount} campur dipisah proporsional)',
            color: const Color(0xFFD97706),
            trailing: widget.vm.canExportFinanceExcel
                ? OfficePillChip(
                    label: _exportingDurian ? 'Proses...' : 'Excel (.xlsx)',
                    icon: Icons.download_rounded,
                    selected: true,
                    compact: true,
                    color: const Color(0xFFD97706),
                    onTap: () => _exportDurianExcel(fin),
                  )
                : null,
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _miniMetricBox('Omset Durian', formatRupiah(dur.totalOmset), const Color(0xFFD97706), isDark),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _miniMetricBox(
                  dur.wasteLoss > 0 ? 'Laba Stlh Susut' : 'Est. Laba Durian',
                  formatRupiah(dur.profitAfterWaste),
                  dur.profitAfterWaste >= 0 ? const Color(0xFF15803D) : NfColors.danger,
                  isDark,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              OfficeStatusBadge(label: 'Tunai ${formatRupiah(dur.cashOmset)}', color: const Color(0xFF15803D), compact: true),
              OfficeStatusBadge(label: 'QRIS ${formatRupiah(dur.qrisOmset)}', color: const Color(0xFF0284C7), compact: true),
              OfficeStatusBadge(label: 'TF/EDC ${formatRupiah(dur.transferOmset)}', color: const Color(0xFF7C3AED), compact: true),
              OfficeStatusBadge(label: 'Piutang ${formatRupiah(dur.piutangOmset)}', color: NfColors.danger, compact: true),
              if (dur.wasteLoss > 0)
                OfficeStatusBadge(label: 'Susut -${formatRupiah(dur.wasteLoss)}', color: NfColors.danger, compact: true),
              if (dur.totalGrams > 0)
                OfficeStatusBadge(label: formatQtyUnit(dur.totalGrams, 'Gram'), color: const Color(0xFFD97706), compact: true),
              if (dur.totalPieces > 0)
                OfficeStatusBadge(label: '${dur.totalPieces.round()} Butir/Pcs', color: const Color(0xFFEA580C), compact: true),
            ],
          ),
          if (dur.topItems.isNotEmpty) ...[
            const SizedBox(height: 10),
            for (final it in dur.topItems.take(6))
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        '${it.name} (${formatQtyUnit(it.qty, it.unit)})',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 11.6, fontWeight: FontWeight.w700),
                      ),
                    ),
                    Text(formatShortRupiah(it.omset), style: const TextStyle(fontSize: 11.8, fontWeight: FontWeight.w900, color: Color(0xFFD97706))),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _buildRestockRequestCard(List<OfficePosProduct> items, Color muted) {
    return OfficeCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          OfficeSectionHeader(
            title: 'Daftar Minta Kulakan Staf',
            badge: '${items.length} Item',
            subtitle: 'Ditandai menipis langsung dari aplikasi POS kasir',
            color: const Color(0xFFDC2626),
            trailing: items.isNotEmpty
                ? OfficePillChip(
                    label: 'Salin WA',
                    icon: Icons.copy_rounded,
                    selected: true,
                    compact: true,
                    color: const Color(0xFF15803D),
                    onTap: () => _copyRestockWa(items),
                  )
                : null,
          ),
          const SizedBox(height: 12),
          if (items.isEmpty)
            Text(
              'Belum ada permintaan kulakan mendesak dari staf kasir hari ini.',
              style: TextStyle(fontSize: 12, color: muted),
            )
          else
            Wrap(
              spacing: 7,
              runSpacing: 7,
              children: [
                for (final p in items.take(14))
                  OfficeStatusBadge(
                    label: '${p.name} (${formatQtyUnit(p.stock, p.unit)})${p.lowStockNote.isNotEmpty ? ' • ${p.lowStockNote}' : ''}',
                    color: const Color(0xFFDC2626),
                  ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _miniMetricBox(String label, String val, Color color, bool isDark) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: isDark ? Colors.black26 : Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(fontSize: 10.6, fontWeight: FontWeight.w700, color: color)),
          const SizedBox(height: 2),
          Text(val, style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w900, color: color)),
        ],
      ),
    );
  }

  Widget _miniDot(String text, Color c) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(width: 8, height: 8, decoration: BoxDecoration(color: c, shape: BoxShape.circle)),
          const SizedBox(width: 4),
          Text(text, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
        ],
      );

  Widget _finRow(String label, String val, Color valColor, {bool bold = false, bool large = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3.5),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: large ? 13.5 : 12.2,
                fontWeight: bold ? FontWeight.w900 : FontWeight.w600,
              ),
            ),
          ),
          Text(
            val,
            style: TextStyle(
              fontSize: large ? 15.5 : 12.6,
              fontWeight: bold ? FontWeight.w900 : FontWeight.w800,
              color: valColor,
            ),
          ),
        ],
      ),
    );
  }
}
