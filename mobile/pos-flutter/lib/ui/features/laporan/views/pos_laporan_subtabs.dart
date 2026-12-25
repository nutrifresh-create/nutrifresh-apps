import 'package:flutter/material.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/utils/qris_engine.dart';
import '../../../../core/utils/terbilang.dart';
import '../../../../core/widgets/nf_animations.dart';
import '../../../../core/widgets/nf_fruit_loader.dart';
import '../../../../core/widgets/pos_ui_kit.dart';
import '../../../../domain/models/pos_models.dart';
import '../../shell/view_models/pos_view_model.dart';
import '../../shift/views/shift_modals.dart';
import '../../stok/views/pos_product_picker_sheet.dart';
import '../../stok/views/pos_smart_purchase_sheet.dart';
import '../../stok/views/pos_stock_ops_sheets.dart';
import 'pos_tx_action_sheets.dart';

/// Builder modular untuk Sub-Tab 2..8 di Tab Laporan POS (setara penuh Web POS + staff-friendly).
class PosLaporanSubTabs {
  PosLaporanSubTabs._();

  // ============================================================================
  // SUB-TAB 2: KAS KELUAR/MASUK & RIWAYAT TUTUP SHIFT
  // ============================================================================
  static Widget buildCashAndShiftSubTab({
    required BuildContext context,
    required PosViewModel vm,
    required List<PosExpense> pExp,
    required List<PosShiftLog> pShifts,
    required bool isDark,
    required Color muted,
    required VoidCallback onMutated,
  }) {
    final visibleExp = pExp.where((e) => vm.isStrictOwner || !e.isPrive).toList();
    final opTotal = visibleExp.where((e) => e.isOperatingExpense).fold<int>(0, (s, e) => s + e.amount);
    final cashInTotal = visibleExp.where((e) => !e.isVoided && e.isCashIn).fold<int>(0, (s, e) => s + e.amount);
    final kulakCash = visibleExp.where((e) => !e.isVoided && e.isKulakanCash).fold<int>(0, (s, e) => s + e.amount);
    final priveTotal = visibleExp.where((e) => !e.isVoided && e.isPrive).fold<int>(0, (s, e) => s + e.amount);

    ({String label, Color color}) catMeta(String cat) {
      switch (cat) {
        case 'kas_masuk':
          return (label: 'Kas Masuk', color: const Color(0xFF15803D));
        case 'ongkir_maxim':
          return (label: 'Ongkir Maxim', color: const Color(0xFFD97706));
        case 'belanja_darurat':
          return (label: 'Belanja Darurat', color: const Color(0xFFEA580C));
        case 'kulakan_cash':
          return (label: 'Kulakan Cash', color: const Color(0xFF0284C7));
        case 'prive':
          return (label: 'Prive Owner', color: const Color(0xFF7C3AED));
        default:
          return (label: 'Operasional', color: NfColors.danger);
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Ringkasan Kas & Tombol Tambah Cepat
        PosCard(
          padding: const EdgeInsets.all(14),
          radius: 18,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const PosSquircleIcon(
                    icon: Icons.account_balance_wallet_rounded,
                    color: Color(0xFF0F766E),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Arus Kas Laci Periode Ini',
                          style: TextStyle(fontSize: 13.8, fontWeight: FontWeight.w900),
                        ),
                        Text(
                          'Beban operasional: ${formatRupiah(opTotal)} • Kas masuk: ${formatRupiah(cashInTotal)}',
                          style: TextStyle(fontSize: 11.2, color: muted),
                        ),
                      ],
                    ),
                  ),
                  PosPillChip(
                    label: '+ Kas',
                    icon: Icons.add_rounded,
                    selected: true,
                    color: const Color(0xFF0F766E),
                    compact: true,
                    onTap: () async {
                      await PosShiftModals.showCashMovement(context, vm);
                      onMutated();
                    },
                  ),
                ],
              ),
              if (kulakCash > 0 || (vm.isStrictOwner && priveTotal > 0)) ...[
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    if (kulakCash > 0)
                      PosStatusBadge(
                        label: 'Kulakan Cash Laci: ${formatRupiah(kulakCash)}',
                        color: const Color(0xFF0284C7),
                        compact: true,
                      ),
                    if (vm.isStrictOwner && priveTotal > 0)
                      PosStatusBadge(
                        label: 'Prive Owner: ${formatRupiah(priveTotal)}',
                        color: const Color(0xFF7C3AED),
                        compact: true,
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),

        PosSectionHeader(
          title: 'Catatan Kas Keluar & Masuk',
          badge: '${visibleExp.length}',
          color: NfColors.danger,
        ),
        const SizedBox(height: 8),
        if (visibleExp.isEmpty)
          const PosEmptyCard(
            icon: Icons.payments_outlined,
            title: 'Tidak ada catatan kas di periode ini',
            color: Color(0xFF0F766E),
          )
        else
          for (final e in visibleExp)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: PosCard(
                padding: const EdgeInsets.all(12),
                radius: 16,
                borderColor: e.isVoided ? NfColors.danger.withValues(alpha: 0.35) : null,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        PosStatusBadge(
                          label: catMeta(e.category).label,
                          color: catMeta(e.category).color,
                          compact: true,
                        ),
                        const SizedBox(width: 6),
                        if (e.isVoided)
                          const PosStatusBadge(label: 'VOID', color: NfColors.danger, compact: true),
                        if (e.linkedPurchaseId.isNotEmpty) ...[
                          const SizedBox(width: 6),
                          PosStatusBadge(
                            label: e.linkedPurchaseId,
                            color: const Color(0xFF0284C7),
                            compact: true,
                          ),
                        ],
                        const Spacer(),
                        Text(
                          '${e.isCashIn ? '+' : '-'}${formatRupiah(e.amount)}',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w900,
                            color: e.isVoided
                                ? muted
                                : (e.isCashIn ? const Color(0xFF15803D) : NfColors.danger),
                            decoration: e.isVoided ? TextDecoration.lineThrough : null,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      e.description,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        decoration: e.isVoided ? TextDecoration.lineThrough : null,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${formatDateTimeId(e.date)} • ${e.cashier}',
                            style: TextStyle(fontSize: 10.8, color: muted),
                          ),
                        ),
                        if (!e.isVoided && vm.canVoidReturn)
                          PosPillChip(
                            label: 'VOID',
                            icon: Icons.delete_outline_rounded,
                            selected: false,
                            color: NfColors.danger,
                            compact: true,
                            onTap: () async {
                              final reason = await showPosVoidReasonDialog(
                                context,
                                title: 'VOID Kas "${e.description}"?',
                                description: e.linkedPurchaseId.isNotEmpty
                                    ? 'Kas ini tertaut ke faktur kulakan ${e.linkedPurchaseId}. Seluruh item kulakan ikut dibatalkan stoknya secara atomik.'
                                    : 'Saldo kas laci akan otomatis dikembalikan dan dicatat di Audit Trail.',
                              );
                              if (reason == null || !context.mounted) return;
                              try {
                                await vm.voidExpenseRecord(expense: e, reason: reason);
                                onMutated();
                                if (context.mounted) {
                                  PosToast.show(context, 'Kas berhasil di-VOID.');
                                }
                              } catch (err) {
                                if (context.mounted) {
                                  PosToast.show(context, '$err'.replaceFirst('Exception: ', ''), isError: true);
                                }
                              }
                            },
                          ),
                      ],
                    ),
                    if (e.isVoided && e.voidReason.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        'Alasan VOID: ${e.voidReason}',
                        style: const TextStyle(fontSize: 10.8, color: NfColors.danger, fontWeight: FontWeight.w800),
                      ),
                    ],
                  ],
                ),
              ),
            ),

        const SizedBox(height: 16),
        PosSectionHeader(
          title: 'Riwayat Tutup Shift (Periode Ini)',
          badge: '${pShifts.length}',
          color: const Color(0xFF0F766E),
        ),
        const SizedBox(height: 8),
        if (pShifts.isEmpty)
          const PosEmptyCard(
            icon: Icons.history_toggle_off_rounded,
            title: 'Belum ada riwayat tutup shift di periode ini',
            color: Color(0xFF0F766E),
          )
        else
          for (final s in pShifts)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: PosCard(
                padding: const EdgeInsets.all(13),
                radius: 18,
                borderColor: s.isVoided
                    ? NfColors.danger.withValues(alpha: 0.4)
                    : (s.discrepancy < 0 ? NfColors.danger.withValues(alpha: 0.35) : null),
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
                                '${s.cashier} • ${formatDateTimeId(s.closedAt)}',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w900,
                                  decoration: s.isVoided ? TextDecoration.lineThrough : null,
                                ),
                              ),
                              Text(
                                'Buka: ${formatDateTimeId(s.openedAt)} • ID ${s.id}',
                                style: TextStyle(fontSize: 10.6, color: muted),
                              ),
                            ],
                          ),
                        ),
                        PosStatusBadge(
                          label: s.isVoided
                              ? 'VOID'
                              : (s.discrepancy == 0
                                  ? 'Klop'
                                  : (s.discrepancy > 0
                                      ? '+${formatRupiah(s.discrepancy)}'
                                      : formatRupiah(s.discrepancy))),
                          color: s.isVoided
                              ? NfColors.danger
                              : (s.discrepancy == 0
                                  ? const Color(0xFF15803D)
                                  : (s.discrepancy > 0 ? const Color(0xFF0284C7) : NfColors.danger)),
                          compact: true,
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        _MiniChip(label: 'Modal ${formatRupiah(s.initialCash)}', color: muted),
                        _MiniChip(label: '+Tunai ${formatRupiah(s.cashSales)}', color: const Color(0xFF15803D)),
                        if (s.cashInManual > 0)
                          _MiniChip(label: '+Masuk ${formatRupiah(s.cashInManual)}', color: const Color(0xFF0F766E)),
                        if (s.cashExpenses > 0)
                          _MiniChip(label: '-Keluar ${formatRupiah(s.cashExpenses)}', color: NfColors.danger),
                        _MiniChip(label: 'Wajib ${formatRupiah(s.expectedCash)}', color: const Color(0xFF0284C7)),
                        _MiniChip(label: 'Fisik ${formatRupiah(s.actualCash)}', color: const Color(0xFF0F766E)),
                        if (s.qrisSales > 0)
                          _MiniChip(label: 'QRIS ${formatRupiah(s.qrisSales)}', color: const Color(0xFF4F46E5)),
                        if (s.transferSales > 0)
                          _MiniChip(label: 'Transfer ${formatRupiah(s.transferSales)}', color: const Color(0xFF0369A1)),
                        if (s.depositToOffice > 0)
                          _MiniChip(label: 'Setor Office ${formatRupiah(s.depositToOffice)}', color: const Color(0xFF7C3AED)),
                        if (s.checklist.isNotEmpty)
                          _MiniChip(label: 'SOP ${s.checklist.length} poin ✓', color: const Color(0xFF15803D)),
                      ],
                    ),
                    if (s.durianRecap != null && s.durianRecap!.txCount > 0) ...[
                      const SizedBox(height: 6),
                      Text(
                        '👑 Durian Shift: ${s.durianRecap!.txCount} nota • ${formatRupiah(s.durianRecap!.totalNet)}',
                        style: const TextStyle(fontSize: 11.2, fontWeight: FontWeight.w800, color: Color(0xFFD97706)),
                      ),
                    ],
                    if (s.note.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text('Catatan: ${s.note}', style: TextStyle(fontSize: 11.2, color: muted)),
                    ],
                    if (s.isVoided && s.voidReason.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        'Alasan VOID: ${s.voidReason}',
                        style: const TextStyle(fontSize: 11, color: NfColors.danger, fontWeight: FontWeight.w800),
                      ),
                    ],
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        PosPillChip(
                          label: 'Cetak Ulang',
                          icon: Icons.print_rounded,
                          selected: false,
                          color: const Color(0xFF0F766E),
                          compact: true,
                          onTap: () async {
                            try {
                              await vm.printShiftReceipt(s);
                              if (context.mounted) PosToast.show(context, 'Laporan shift dicetak ke printer!');
                            } catch (err) {
                              if (context.mounted) {
                                PosToast.show(context, '$err'.replaceFirst('Exception: ', ''), isError: true);
                              }
                            }
                          },
                        ),
                        if (!s.isVoided && vm.isStrictOwner)
                          PosPillChip(
                            label: 'VOID Shift',
                            icon: Icons.delete_forever_rounded,
                            selected: false,
                            color: NfColors.danger,
                            compact: true,
                            onTap: () async {
                              final reason = await showPosVoidReasonDialog(
                                context,
                                title: 'VOID Laporan Shift ${s.id}?',
                                description: s.depositToOffice > 0
                                    ? 'Setoran Office senilai ${formatRupiah(s.depositToOffice)} di Buku Kas Office (CB-SHF-${s.id}) juga akan otomatis ditandai VOID.'
                                    : 'Catatan shift ditandai VOID tanpa dihapus permanen demi jejak audit.',
                              );
                              if (reason == null || !context.mounted) return;
                              try {
                                final offVoid = await vm.voidShiftLogRecord(log: s, reason: reason);
                                onMutated();
                                if (context.mounted) {
                                  PosToast.show(
                                    context,
                                    offVoid
                                        ? 'Shift di-VOID & setoran Buku Kas Office ikut di-VOID!'
                                        : 'Laporan shift berhasil di-VOID.',
                                  );
                                }
                              } catch (err) {
                                if (context.mounted) {
                                  PosToast.show(context, '$err'.replaceFirst('Exception: ', ''), isError: true);
                                }
                              }
                            },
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

  // ============================================================================
  // SUB-TAB 3: KULAKAN SUPPLIER & PRODUK TERLARIS LENGKAP
  // ============================================================================
  static Widget buildPurchaseAndTopSubTab({
    required BuildContext context,
    required PosViewModel vm,
    required List<PosPurchase> pPurchases,
    required List<PosTransaction> pTxs,
    required String supplierFilter,
    required ValueChanged<String> onSupplierFilterChanged,
    required bool isDark,
    required Color muted,
    required VoidCallback onMutated,
  }) {
    const accent = Color(0xFF0284C7);
    final activePurchases = pPurchases.where((p) => !p.isVoided).toList();
    final totalModal = activePurchases.fold<int>(0, (s, p) => s + p.totalCost);
    final totalTempo = activePurchases
        .where((p) => p.paymentStatus.toLowerCase() == 'tempo')
        .fold<int>(0, (s, p) => s + (p.tempoAmount > 0 ? p.tempoAmount : p.totalCost));
    final totalLunas = activePurchases
        .where((p) => !p.isPendingOwner && p.paymentStatus.toLowerCase() != 'tempo')
        .fold<int>(0, (s, p) => s + p.totalCost);

    final supplierNames = <String>{
      for (final p in pPurchases)
        if (p.supplierName.trim().isNotEmpty) p.supplierName.trim(),
    }.toList()
      ..sort();

    final filteredPurchases = supplierFilter == 'ALL'
        ? pPurchases
        : pPurchases.where((p) => p.supplierName.trim() == supplierFilter).toList();

    // Agregasi penuh Produk Terlaris (TIDAK dipotong 5 saja!)
    final topMap = <String, ({
      String name,
      String category,
      String unit,
      double qty,
      int txCount,
      int omset,
      int hpp,
    })>{};
    for (final tx in pTxs) {
      if (tx.isCancelled) continue;
      for (final it in tx.items) {
        if (it.isShippingItem) continue;
        final key = '${it.id}|${it.name}';
        final prev = topMap[key];
        topMap[key] = (
          name: it.name,
          category: it.category,
          unit: it.unit,
          qty: (prev?.qty ?? 0) + it.qty,
          txCount: (prev?.txCount ?? 0) + 1,
          omset: (prev?.omset ?? 0) + it.subtotal,
          hpp: (prev?.hpp ?? 0) + it.totalLineCost.round(),
        );
      }
    }
    final topList = topMap.values.toList()..sort((a, b) => b.omset.compareTo(a.omset));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 3 KPI Kulakan
        Row(
          children: [
            Expanded(
              child: _KpiMiniBox(
                label: vm.canSeeHpp ? 'Total Modal Kulakan' : 'Faktur Kulakan',
                value: vm.canSeeHpp ? formatShortRupiah(totalModal) : '${activePurchases.length} Faktur',
                color: accent,
                isDark: isDark,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _KpiMiniBox(
                label: 'Tempo / Hutang',
                value: vm.canSeeHpp
                    ? formatShortRupiah(totalTempo)
                    : '${activePurchases.where((p) => p.paymentStatus.toLowerCase() == 'tempo').length} Faktur',
                color: NfColors.danger,
                isDark: isDark,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _KpiMiniBox(
                label: 'Sudah Lunas',
                value: vm.canSeeHpp
                    ? formatShortRupiah(totalLunas)
                    : '${activePurchases.where((p) => p.paymentStatus.toLowerCase() != 'tempo').length} Faktur',
                color: const Color(0xFF15803D),
                isDark: isDark,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: PosSectionHeader(
                title: 'Faktur Kulakan Periode Ini',
                badge: '${filteredPurchases.length}',
                color: accent,
              ),
            ),
            PosPillChip(
              label: 'Semua Riwayat',
              icon: Icons.open_in_new_rounded,
              selected: false,
              color: accent,
              compact: true,
              onTap: () async {
                await PosPurchaseHistorySheet.show(context, vm: vm);
                onMutated();
              },
            ),
          ],
        ),
        if (supplierNames.length > 1) ...[
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                PosPillChip(
                  label: 'Semua Supplier',
                  selected: supplierFilter == 'ALL',
                  color: accent,
                  compact: true,
                  onTap: () => onSupplierFilterChanged('ALL'),
                ),
                const SizedBox(width: 6),
                for (final sup in supplierNames) ...[
                  PosPillChip(
                    label: sup,
                    selected: supplierFilter == sup,
                    color: accent,
                    compact: true,
                    onTap: () => onSupplierFilterChanged(sup),
                  ),
                  const SizedBox(width: 6),
                ],
              ],
            ),
          ),
        ],
        const SizedBox(height: 8),
        if (filteredPurchases.isEmpty)
          const PosEmptyCard(
            icon: Icons.local_shipping_outlined,
            title: 'Tidak ada faktur kulakan di periode ini',
            color: accent,
          )
        else
          for (final p in filteredPurchases)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: PosCard(
                padding: const EdgeInsets.all(12),
                radius: 16,
                borderColor: p.isVoided
                    ? NfColors.danger.withValues(alpha: 0.35)
                    : (p.paymentStatus.toLowerCase() == 'tempo'
                        ? const Color(0xFFD97706).withValues(alpha: 0.4)
                        : null),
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
                                p.supplierName,
                                style: TextStyle(
                                  fontSize: 13.4,
                                  fontWeight: FontWeight.w900,
                                  decoration: p.isVoided ? TextDecoration.lineThrough : null,
                                ),
                              ),
                              Text(
                                '${formatDateTimeId(p.date)} • ${p.staffName}${p.invoiceNo != '-' ? ' • Nota ${p.invoiceNo}' : ''}',
                                style: TextStyle(fontSize: 10.6, color: muted),
                              ),
                            ],
                          ),
                        ),
                        PosStatusBadge(
                          label: p.isVoided ? 'VOID' : p.paymentStatus,
                          color: p.isVoided
                              ? NfColors.danger
                              : (p.paymentStatus.toLowerCase() == 'tempo'
                                  ? const Color(0xFFD97706)
                                  : const Color(0xFF15803D)),
                          compact: true,
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    for (final it in p.effectiveItems)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 2),
                        child: Text(
                          '• ${it.productName} (${formatQtyUnit(it.baseQty, it.unit)})${vm.canSeeHpp ? ' • ${formatRupiah(it.subtotal)}' : ''}',
                          style: TextStyle(fontSize: 11.6, fontWeight: FontWeight.w700, color: muted),
                        ),
                      ),
                    if (vm.canSeeHpp) ...[
                      const SizedBox(height: 5),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          _MiniChip(label: 'Total ${formatRupiah(p.totalCost)}', color: accent),
                          if (p.cashFromDrawer > 0)
                            _MiniChip(label: 'Cash Laci ${formatRupiah(p.cashFromDrawer)}', color: const Color(0xFF15803D)),
                          if (p.transferByOwner > 0)
                            _MiniChip(label: 'TF Owner ${formatRupiah(p.transferByOwner)}', color: const Color(0xFF4F46E5)),
                          if (p.tempoAmount > 0)
                            _MiniChip(label: 'Tempo ${formatRupiah(p.tempoAmount)} (${p.dueDate})', color: const Color(0xFFD97706)),
                        ],
                      ),
                    ],
                    if (p.isVoided && p.voidReason.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        'Alasan VOID: ${p.voidReason}',
                        style: const TextStyle(fontSize: 10.8, color: NfColors.danger, fontWeight: FontWeight.w800),
                      ),
                    ],
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        if (p.invoicePhotoUrl.isNotEmpty)
                          PosPillChip(
                            label: 'Foto Nota',
                            icon: Icons.receipt_rounded,
                            selected: false,
                            color: accent,
                            compact: true,
                            onTap: () => PosImageLightbox.show(context, imageUrl: p.invoicePhotoUrl, title: 'Foto Nota ${p.supplierName}'),
                          ),
                        if (p.paymentProofUrl.isNotEmpty)
                          PosPillChip(
                            label: 'Bukti TF',
                            icon: Icons.verified_rounded,
                            selected: false,
                            color: const Color(0xFF15803D),
                            compact: true,
                            onTap: () => PosImageLightbox.show(context, imageUrl: p.paymentProofUrl, title: 'Bukti Bayar ${p.supplierName}'),
                          ),
                        if (p.rejectPhotoUrl.isNotEmpty)
                          PosPillChip(
                            label: 'Foto Rijek',
                            icon: Icons.report_problem_rounded,
                            selected: false,
                            color: const Color(0xFFD97706),
                            compact: true,
                            onTap: () => PosImageLightbox.show(context, imageUrl: p.rejectPhotoUrl, title: 'Foto Rijek ${p.supplierName}'),
                          ),
                        if (p.isPendingOwner && vm.isStrictOwner)
                          PosPillChip(
                            label: 'Lengkapi Harga',
                            icon: Icons.price_check_rounded,
                            selected: true,
                            color: const Color(0xFFD97706),
                            compact: true,
                            onTap: () async {
                              final ok = await PosVerifyPendingPurchaseSheet.show(
                                context,
                                vm: vm,
                                purchase: p,
                              );
                              if (ok == true) onMutated();
                            },
                          ),
                        if (!p.isVoided && !p.isPendingOwner && vm.isStrictOwner && p.paymentStatus.toLowerCase() == 'tempo')
                          PosPillChip(
                            label: 'Lunasi Tempo',
                            icon: Icons.payments_rounded,
                            selected: true,
                            color: const Color(0xFF15803D),
                            compact: true,
                            onTap: () async {
                              final ok = await showPosConfirmSheet(
                                context,
                                title: 'Lunasi Tempo ${p.supplierName}?',
                                message: 'Hutang supplier ${formatRupiah(p.tempoAmount > 0 ? p.tempoAmount : p.totalCost)} otomatis disinkronkan LUNAS ke NutriFresh Office.',
                                confirmLabel: 'Tandai Lunas',
                                icon: Icons.check_circle_rounded,
                                color: const Color(0xFF15803D),
                              );
                              if (!ok || !context.mounted) return;
                              try {
                                await vm.settleTempoPurchase(p);
                                onMutated();
                                if (context.mounted) PosToast.show(context, 'Tagihan tempo ditandai LUNAS!');
                              } catch (err) {
                                if (context.mounted) {
                                  PosToast.show(context, '$err'.replaceFirst('Exception: ', ''), isError: true);
                                }
                              }
                            },
                          ),
                        if (!p.isVoided && vm.isStrictOwner)
                          PosPillChip(
                            label: 'VOID',
                            icon: Icons.delete_outline_rounded,
                            selected: false,
                            color: NfColors.danger,
                            compact: true,
                            onTap: () async {
                              final reason = await showPosVoidReasonDialog(
                                context,
                                title: 'VOID Faktur Kulakan ${p.id}?',
                                description: 'Stok seluruh item kulakan dibalik & hutang/pelunasan di Office ikut ditandai VOID.',
                              );
                              if (reason == null || !context.mounted) return;
                              try {
                                await vm.voidPurchaseRecord(p, reason: reason);
                                onMutated();
                                if (context.mounted) PosToast.show(context, 'Faktur kulakan berhasil di-VOID.');
                              } catch (err) {
                                if (context.mounted) {
                                  PosToast.show(context, '$err'.replaceFirst('Exception: ', ''), isError: true);
                                }
                              }
                            },
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),

        const SizedBox(height: 18),
        PosSectionHeader(
          title: 'Peringkat Produk Terlaris Lengkap',
          badge: '${topList.length} SKU',
          color: const Color(0xFF15803D),
        ),
        const SizedBox(height: 8),
        if (topList.isEmpty)
          const PosEmptyCard(
            icon: Icons.leaderboard_outlined,
            title: 'Belum ada penjualan produk di periode ini',
            color: Color(0xFF15803D),
          )
        else
          for (var i = 0; i < topList.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 7),
              child: PosCard(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                radius: 14,
                child: Row(
                  children: [
                    Container(
                      width: 28,
                      height: 28,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: (i < 3 ? const Color(0xFFD97706) : const Color(0xFF0F766E))
                            .withValues(alpha: isDark ? 0.25 : 0.12),
                        borderRadius: BorderRadius.circular(9),
                      ),
                      child: Text(
                        '#${i + 1}',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w900,
                          color: i < 3 ? const Color(0xFFD97706) : const Color(0xFF0F766E),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            topList[i].name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 12.8, fontWeight: FontWeight.w900),
                          ),
                          Text(
                            '${formatQtyUnit(topList[i].qty, topList[i].unit)} • ${topList[i].txCount} nota • ${topList[i].category}',
                            style: TextStyle(fontSize: 10.8, color: muted),
                          ),
                        ],
                      ),
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          formatRupiah(topList[i].omset),
                          style: const TextStyle(
                            fontSize: 12.8,
                            fontWeight: FontWeight.w900,
                            color: Color(0xFF15803D),
                          ),
                        ),
                        if (vm.canSeeHpp)
                          Text(
                            'Laba ${formatRupiah(topList[i].omset - topList[i].hpp)}',
                            style: TextStyle(fontSize: 10.2, fontWeight: FontWeight.w800, color: muted),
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

  // ============================================================================
  // SUB-TAB 4: BUAH KELUAR-MASUK (DARI DATA SERVER PENUH + 4 KPI VOLUME + REF ID)
  // ============================================================================
  static Widget buildStockFlowSubTab({
    required BuildContext context,
    required PosViewModel vm,
    required List<PosStockFlowRow> allRows,
    required String filter,
    required String search,
    TextEditingController? searchController,
    required ValueChanged<String> onFilterChanged,
    required ValueChanged<String> onSearchChanged,
    required bool loadingServerLogs,
    required bool missingServerLogsRpc,
    required List<PosStockMovement> serverLogs,
    required bool exporting,
    required VoidCallback onReloadServerLogs,
    required VoidCallback onExportStockFlow,
    required bool isDark,
    required Color muted,
  }) {
    const accent = Color(0xFF0284C7);
    final q = search.trim().toLowerCase();
    final filtered = allRows.where((r) {
      if (q.isNotEmpty &&
          !r.name.toLowerCase().contains(q) &&
          !r.category.toLowerCase().contains(q)) {
        return false;
      }
      if (filter == 'minus') return r.isMinus;
      if (filter == 'in') return r.inKulak > 0;
      if (filter == 'moved') return r.hasMove || r.isMinus;
      return true;
    }).toList();

    final movedCount = allRows.where((r) => r.hasMove).length;
    final minusCount = allRows.where((r) => r.isMinus).length;
    final inSkuCount = allRows.where((r) => r.inKulak > 0).length;
    final soldSkuCount = allRows.where((r) => r.outSold > 0).length;
    final wasteOtherCount = allRows.where((r) => r.outWaste > 0 || r.outOther > 0).length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 4 KPI Volume Pergerakan
        Row(
          children: [
            Expanded(
              child: _KpiMiniBox(label: 'SKU Masuk', value: '$inSkuCount', color: const Color(0xFF15803D), isDark: isDark),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: _KpiMiniBox(label: 'SKU Terjual', value: '$soldSkuCount', color: accent, isDark: isDark),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: _KpiMiniBox(label: 'Rusak/Dapur', value: '$wasteOtherCount', color: const Color(0xFFD97706), isDark: isDark),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: _KpiMiniBox(label: 'Stok Minus', value: '$minusCount', color: NfColors.danger, isDark: isDark),
            ),
          ],
        ),
        const SizedBox(height: 10),
        PosGradientButton(
          label: 'Unduh Excel Buah Keluar-Masuk (.xlsx)',
          icon: Icons.file_download_rounded,
          colors: const [accent, Color(0xFF0369A1)],
          loading: exporting,
          onTap: onExportStockFlow,
        ),
        const SizedBox(height: 10),
        TextField(
          controller: searchController,
          onChanged: onSearchChanged,
          decoration: InputDecoration(
            hintText: 'Cari nama buah atau kategori...',
            prefixIcon: const Icon(Icons.search_rounded, size: 19),
            suffixIcon: search.isNotEmpty
                ? IconButton(
                    visualDensity: VisualDensity.compact,
                    onPressed: () {
                      searchController?.clear();
                      onSearchChanged('');
                    },
                    icon: const Icon(Icons.close_rounded, size: 16),
                  )
                : null,
            isDense: true,
          ),
        ),
        const SizedBox(height: 8),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final f in [
                (k: 'moved', l: 'Bergerak ($movedCount)'),
                (k: 'minus', l: 'Stok Minus ($minusCount)'),
                (k: 'in', l: 'Ada Masuk ($inSkuCount)'),
                (k: 'all', l: 'Semua (${allRows.length})'),
              ]) ...[
                PosPillChip(
                  label: f.l,
                  selected: filter == f.k,
                  color: f.k == 'minus' ? NfColors.danger : accent,
                  compact: true,
                  onTap: () => onFilterChanged(f.k),
                ),
                const SizedBox(width: 6),
              ],
            ],
          ),
        ),
        const SizedBox(height: 10),
        if (filtered.isEmpty)
          const PosEmptyCard(
            icon: Icons.inventory_2_outlined,
            title: 'Tidak ada pergerakan buah untuk filter ini',
            color: accent,
          )
        else
          for (final r in filtered)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: NfPressScale(
                onTap: () {
                  final prod = firstOrNullOf(vm.products.where((p) => p.id == r.productId));
                  if (prod != null) PosStockCardSheet.show(context, vm: vm, product: prod);
                },
                child: PosCard(
                  padding: const EdgeInsets.all(12),
                  radius: 16,
                  borderColor: r.isMinus ? NfColors.danger.withValues(alpha: 0.45) : null,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(r.name, style: const TextStyle(fontSize: 13.2, fontWeight: FontWeight.w900)),
                                Text(r.category, style: TextStyle(fontSize: 10.6, color: muted)),
                              ],
                            ),
                          ),
                          PosStatusBadge(
                            label: 'Stok: ${formatQtyUnit(r.currentStock, r.unit)}',
                            color: r.isMinus ? NfColors.danger : const Color(0xFF0F766E),
                            compact: true,
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 5,
                        children: [
                          if (r.inKulak > 0)
                            _MiniChip(label: '+Masuk ${formatQtyUnit(r.inKulak, r.unit)}', color: const Color(0xFF15803D)),
                          if (r.outSold > 0)
                            _MiniChip(label: '-Jual ${formatQtyUnit(r.outSold, r.unit)}', color: accent),
                          if (r.outWaste > 0)
                            _MiniChip(label: '-Rusak ${formatQtyUnit(r.outWaste, r.unit)}', color: NfColors.danger),
                          if (r.outOther > 0)
                            _MiniChip(label: '-Dapur/Lain ${formatQtyUnit(r.outOther, r.unit)}', color: const Color(0xFFD97706)),
                          _MiniChip(
                            label: 'Net ${r.netPeriod >= 0 ? '+' : ''}${formatQtyUnit(r.netPeriod, r.unit)}',
                            color: r.netPeriod >= 0 ? const Color(0xFF0F766E) : const Color(0xFF7C3AED),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: PosSectionHeader(
                title: 'Log Mutasi Stok Server',
                badge: '${serverLogs.length}',
                color: accent,
              ),
            ),
            IconButton(
              onPressed: onReloadServerLogs,
              icon: const Icon(Icons.refresh_rounded, size: 18),
            ),
          ],
        ),
        if (loadingServerLogs)
          const Padding(
            padding: EdgeInsets.all(20),
            child: Center(child: NfFruitMorphLoader(size: 30, label: 'Memuat log mutasi server...')),
          )
        else if (missingServerLogsRpc)
          PosCard(
            padding: const EdgeInsets.all(12),
            radius: 14,
            child: Text(
              'RPC nf_get_stock_movements_report belum aktif di server. Rekap di atas tetap dihitung akurat dari data transaksi & kulakan server.',
              style: TextStyle(fontSize: 11.4, color: muted),
            ),
          )
        else if (serverLogs.isEmpty)
          const PosEmptyCard(
            icon: Icons.swap_vert_rounded,
            title: 'Belum ada log mutasi server di periode ini',
            color: accent,
          )
        else
          for (final m in serverLogs.take(60))
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: PosCard(
                padding: const EdgeInsets.all(10),
                radius: 13,
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(m.productName, style: const TextStyle(fontSize: 12.2, fontWeight: FontWeight.w800)),
                          Text(
                            '${m.reason}${m.refId.isNotEmpty ? ' • Ref: ${m.refId}' : ''}',
                            style: TextStyle(fontSize: 10.6, color: muted),
                          ),
                          Text(
                            '${formatDateTimeId(m.createdAt)} • ${m.actor}',
                            style: TextStyle(fontSize: 10.2, color: muted),
                          ),
                        ],
                      ),
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          '${m.deltaQty >= 0 ? '+' : ''}${formatQtyUnit(m.deltaQty, m.unit)}',
                          style: TextStyle(
                            fontSize: 12.4,
                            fontWeight: FontWeight.w900,
                            color: m.deltaQty >= 0 ? const Color(0xFF15803D) : NfColors.danger,
                          ),
                        ),
                        Text(
                          '→ ${formatQtyUnit(m.stockAfter, m.unit)}',
                          style: TextStyle(fontSize: 10.2, color: muted),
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

  // ============================================================================
  // SUB-TAB 5: PRODUKSI DAPUR (JUS, BUAH POTONG, RAKIT PARSEL & OBRAL)
  // ============================================================================
  static Widget buildKitchenProductionSubTab({
    required BuildContext context,
    required PosViewModel vm,
    required List<PosWasteLog> pWaste,
    required bool isDark,
    required Color muted,
    required VoidCallback onMutated,
  }) {
    const accent = Color(0xFF7C3AED);
    final prodLogs = pWaste.where((w) => w.isKitchenProduction).toList();
    final activeCount = prodLogs.where((w) => !w.isVoided).length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        PosCard(
          padding: const EdgeInsets.all(14),
          radius: 18,
          tintColor: accent.withValues(alpha: isDark ? 0.16 : 0.07),
          child: Row(
            children: [
              const PosSquircleIcon(icon: Icons.blender_rounded, color: accent),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Riwayat Produksi Dapur ($activeCount Aktif)',
                      style: const TextStyle(fontSize: 13.8, fontWeight: FontWeight.w900),
                    ),
                    Text(
                      'Produksi Jus, Buah Potong Mika, Rakit Parsel & Obral. VOID mengembalikan bahan baku otomatis.',
                      style: TextStyle(fontSize: 11.2, color: muted),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (prodLogs.isEmpty)
          const PosEmptyCard(
            icon: Icons.blender_outlined,
            title: 'Belum ada produksi dapur di periode ini',
            subtitle: 'Log dari Buat Jus, Buah Potong & Rakit Parsel akan otomatis muncul di sini.',
            color: accent,
          )
        else
          for (final w in prodLogs)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: PosCard(
                padding: const EdgeInsets.all(12),
                radius: 16,
                borderColor: w.isVoided ? NfColors.danger.withValues(alpha: 0.4) : null,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            w.productName,
                            style: TextStyle(
                              fontSize: 13.4,
                              fontWeight: FontWeight.w900,
                              decoration: w.isVoided ? TextDecoration.lineThrough : null,
                            ),
                          ),
                        ),
                        PosStatusBadge(
                          label: w.isVoided ? 'VOID' : '+${formatQtyUnit(w.qty, w.unit)}',
                          color: w.isVoided ? NfColors.danger : accent,
                          compact: true,
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(w.displayReason, style: TextStyle(fontSize: 11.6, fontWeight: FontWeight.w700, color: muted)),
                    if (w.recipeSnapshot.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 5,
                        runSpacing: 5,
                        children: [
                          for (final ing in w.recipeSnapshot)
                            _MiniChip(
                              label: '${ing.name.isNotEmpty ? ing.name : ing.id} × ${ing.qty.round()}',
                              color: const Color(0xFF0F766E),
                            ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${formatDateTimeId(w.date)} • ${w.staffName} • ${w.id}',
                            style: TextStyle(fontSize: 10.6, color: muted),
                          ),
                        ),
                        if (!w.isVoided && vm.canVoidReturn)
                          PosPillChip(
                            label: 'VOID Produksi',
                            icon: Icons.undo_rounded,
                            selected: false,
                            color: NfColors.danger,
                            compact: true,
                            onTap: () async {
                              final reason = await showPosVoidReasonDialog(
                                context,
                                title: 'VOID Produksi "${w.productName}"?',
                                description:
                                    'Stok produk jadi dikurangi kembali & seluruh ${w.recipeSnapshot.length} bahan baku resep otomatis dikembalikan.',
                              );
                              if (reason == null || !context.mounted) return;
                              try {
                                await vm.voidKitchenProductionLog(log: w, reason: reason);
                                onMutated();
                                if (context.mounted) {
                                  PosToast.show(context, 'Produksi di-VOID & seluruh bahan baku dikembalikan!');
                                }
                              } catch (err) {
                                if (context.mounted) {
                                  PosToast.show(context, '$err'.replaceFirst('Exception: ', ''), isError: true);
                                }
                              }
                            },
                          ),
                      ],
                    ),
                    if (w.isVoided && w.voidReason.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        'Alasan VOID: ${w.voidReason}',
                        style: const TextStyle(fontSize: 10.8, color: NfColors.danger, fontWeight: FontWeight.w800),
                      ),
                    ],
                  ],
                ),
              ),
            ),
      ],
    );
  }

  // ============================================================================
  // SUB-TAB 6: BUAH RUSAK (WASTE MURNI) & PEMAKAIAN BAHAN
  // ============================================================================
  static Widget buildWasteAndSupplySubTab({
    required BuildContext context,
    required PosViewModel vm,
    required List<PosWasteLog> pWaste,
    required List<PosSupplyUsage> pSupplies,
    required bool isDark,
    required Color muted,
    required VoidCallback onMutated,
  }) {
    // Hanya Waste murni (bersih dari Prive Owner & Produksi Dapur)
    final wasteOnly = pWaste.where((w) => !w.isPriveOwner && !w.isKitchenProduction).toList();
    final totalLoss = wasteOnly.where((w) => !w.isVoided).fold<int>(0, (s, w) => s + w.lossCost);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (vm.canSeeHpp)
          PosCard(
            padding: const EdgeInsets.all(13),
            radius: 16,
            tintColor: NfColors.danger.withValues(alpha: isDark ? 0.16 : 0.07),
            child: Row(
              children: [
                const PosSquircleIcon(icon: Icons.delete_sweep_rounded, color: NfColors.danger),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Estimasi Kerugian Buah Rusak / Susut', style: TextStyle(fontSize: 11.4, color: muted)),
                      NfRollingPrice(
                        amount: totalLoss,
                        style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w900, color: NfColors.danger),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        if (vm.canSeeHpp) const SizedBox(height: 12),

        PosSectionHeader(
          title: 'Buah Rusak & Susut',
          badge: '${wasteOnly.length}',
          color: NfColors.danger,
        ),
        const SizedBox(height: 8),
        if (wasteOnly.isEmpty)
          const PosEmptyCard(
            icon: Icons.eco_outlined,
            title: 'Nihil buah rusak pada periode ini',
            color: Color(0xFF15803D),
          )
        else
          for (final w in wasteOnly)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: PosCard(
                padding: const EdgeInsets.all(12),
                radius: 15,
                borderColor: w.isVoided ? NfColors.danger.withValues(alpha: 0.35) : null,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${w.productName} • ${formatQtyUnit(w.qty, w.unit)}',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w900,
                              decoration: w.isVoided ? TextDecoration.lineThrough : null,
                            ),
                          ),
                        ),
                        if (w.isVoided)
                          const PosStatusBadge(label: 'VOID', color: NfColors.danger, compact: true)
                        else if (vm.canSeeHpp && w.lossCost > 0)
                          Text(
                            formatRupiah(w.lossCost),
                            style: const TextStyle(fontSize: 12.6, fontWeight: FontWeight.w900, color: NfColors.danger),
                          ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(w.displayReason, style: TextStyle(fontSize: 11.5, color: muted, fontWeight: FontWeight.w600)),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Expanded(
                          child: Text('${formatDateTimeId(w.date)} • ${w.staffName}', style: TextStyle(fontSize: 10.6, color: muted)),
                        ),
                        if (!w.isVoided && vm.canVoidReturn)
                          PosPillChip(
                            label: 'VOID',
                            icon: Icons.undo_rounded,
                            selected: false,
                            color: NfColors.danger,
                            compact: true,
                            onTap: () async {
                              final reason = await showPosVoidReasonDialog(
                                context,
                                title: 'VOID Buah Rusak "${w.productName}"?',
                                description: 'Stok sebesar ${formatQtyUnit(w.qty, w.unit)} akan dikembalikan secara atomik.',
                              );
                              if (reason == null || !context.mounted) return;
                              try {
                                await vm.voidWasteLog(log: w, reason: reason);
                                onMutated();
                                if (context.mounted) PosToast.show(context, 'Catatan buah rusak di-VOID & stok kembali.');
                              } catch (err) {
                                if (context.mounted) {
                                  PosToast.show(context, '$err'.replaceFirst('Exception: ', ''), isError: true);
                                }
                              }
                            },
                          ),
                      ],
                    ),
                    if (w.isVoided && w.voidReason.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        'Alasan VOID: ${w.voidReason}',
                        style: const TextStyle(fontSize: 10.8, color: NfColors.danger, fontWeight: FontWeight.w800),
                      ),
                    ],
                  ],
                ),
              ),
            ),

        const SizedBox(height: 16),
        PosSectionHeader(
          title: 'Pemakaian Bahan & Perlengkapan',
          badge: '${pSupplies.length}',
          color: const Color(0xFF0284C7),
        ),
        const SizedBox(height: 8),
        if (pSupplies.isEmpty)
          const PosEmptyCard(
            icon: Icons.inventory_outlined,
            title: 'Tidak ada catatan pemakaian bahan',
            color: Color(0xFF0284C7),
          )
        else
          for (final u in pSupplies)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: PosCard(
                padding: const EdgeInsets.all(12),
                radius: 15,
                borderColor: u.isVoided ? NfColors.danger.withValues(alpha: 0.35) : null,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${u.itemName} • ${formatQtyUnit(u.qty, u.unit)}',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w900,
                              decoration: u.isVoided ? TextDecoration.lineThrough : null,
                            ),
                          ),
                        ),
                        if (u.isVoided)
                          const PosStatusBadge(label: 'VOID', color: NfColors.danger, compact: true),
                      ],
                    ),
                    if (u.note.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(u.note, style: TextStyle(fontSize: 11.4, color: muted)),
                    ],
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Expanded(
                          child: Text('${formatDateTimeId(u.date)} • ${u.staffName}', style: TextStyle(fontSize: 10.6, color: muted)),
                        ),
                        if (!u.isVoided && vm.canVoidReturn)
                          PosPillChip(
                            label: 'VOID Bahan',
                            icon: Icons.undo_rounded,
                            selected: false,
                            color: NfColors.danger,
                            compact: true,
                            onTap: () async {
                              final reason = await showPosVoidReasonDialog(
                                context,
                                title: 'VOID Pemakaian "${u.itemName}"?',
                                description: 'Stok ${formatQtyUnit(u.qty, u.unit)} akan dikembalikan secara atomik ke inventori.',
                              );
                              if (reason == null || !context.mounted) return;
                              try {
                                await vm.voidSupplyUsageRecord(usage: u, reason: reason);
                                onMutated();
                                if (context.mounted) PosToast.show(context, 'Pemakaian bahan di-VOID & stok dikembalikan!');
                              } catch (err) {
                                if (context.mounted) {
                                  PosToast.show(context, '$err'.replaceFirst('Exception: ', ''), isError: true);
                                }
                              }
                            },
                          ),
                      ],
                    ),
                    if (u.isVoided && u.voidReason.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        'Alasan VOID: ${u.voidReason}',
                        style: const TextStyle(fontSize: 10.8, color: NfColors.danger, fontWeight: FontWeight.w800),
                      ),
                    ],
                  ],
                ),
              ),
            ),
      ],
    );
  }

  // ============================================================================
  // SUB-TAB 7: KHUSUS NUTRI DURIAN (VOLUME KG+BUTIR & VARIAN) + PIUTANG & TAGIH WA
  // ============================================================================
  static Widget buildDurianAndPiutangSubTab({
    required BuildContext context,
    required PosViewModel vm,
    required List<PosTransaction> pTxs,
    required bool exporting,
    required VoidCallback onExportDurian,
    required bool isDark,
    required Color muted,
    required VoidCallback onMutated,
  }) {
    const gold = Color(0xFFD97706);
    final recap = PosDurianRecap.compute(pTxs);

    // Hitung volume Kg + Butir & breakdown per varian durian
    var totalGram = 0.0;
    var totalPcs = 0.0;
    final variantQty = <String, ({double qty, String unit, int omset})>{};
    final durianTxs = <PosTransaction>[];
    for (final tx in pTxs) {
      if (tx.isCancelled) continue;
      final dItems = tx.items.where((i) => i.isDurian).toList();
      if (dItems.isEmpty) continue;
      durianTxs.add(tx);
      for (final it in dItems) {
        if (it.unit.toLowerCase() == 'gram') {
          totalGram += it.qty;
        } else {
          totalPcs += it.qty;
        }
        final prev = variantQty[it.name];
        variantQty[it.name] = (
          qty: (prev?.qty ?? 0) + it.qty,
          unit: it.unit,
          omset: (prev?.omset ?? 0) + it.subtotal,
        );
      }
    }
    final volumeParts = <String>[
      if (totalGram > 0) '${(totalGram / 1000).toStringAsFixed(2).replaceAll('.', ',')} Kg',
      if (totalPcs > 0) '${totalPcs.round()} Butir/Pack',
    ];
    final volumeStr = volumeParts.isEmpty ? '0' : volumeParts.join(' + ');

    // Gabungkan Piutang dari server range + piutang aktif cache lokal agar tidak ada tagihan terlewat
    final piutangById = <String, PosTransaction>{};
    for (final tx in pTxs) {
      if (!tx.isCancelled && tx.paymentMethod == 'Piutang') piutangById[tx.id] = tx;
    }
    for (final tx in vm.transactions) {
      if (tx.isUnpaidPiutang) piutangById[tx.id] = tx;
    }
    final allPiutang = piutangById.values.toList()
      ..sort((a, b) {
        if (a.isUnpaidPiutang != b.isUnpaidPiutang) return a.isUnpaidPiutang ? -1 : 1;
        return b.date.compareTo(a.date);
      });
    final unpaidList = allPiutang.where((t) => t.isUnpaidPiutang).toList();
    final totalUnpaid = unpaidList.fold<int>(0, (s, t) => s + t.netDue);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Kartu Utama Nutri Durian
        PosCard(
          padding: const EdgeInsets.all(14),
          radius: 18,
          tintColor: gold.withValues(alpha: isDark ? 0.18 : 0.08),
          borderColor: gold.withValues(alpha: 0.35),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const PosSquircleIcon(icon: Icons.workspace_premium_rounded, color: gold),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Rekap Khusus Nutri Durian', style: TextStyle(fontSize: 14.2, fontWeight: FontWeight.w900)),
                        Text(
                          '${recap.txCount} nota (${recap.mixedTxCount} nota campur dipisah proporsional) • Vol: $volumeStr',
                          style: TextStyle(fontSize: 11, color: muted, fontWeight: FontWeight.w700),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: _KpiMiniBox(label: 'Omset Durian', value: formatShortRupiah(recap.totalNet), color: gold, isDark: isDark),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _KpiMiniBox(
                      label: vm.canSeeHpp ? 'Laba Durian' : 'Volume Terjual',
                      value: vm.canSeeHpp ? formatShortRupiah(recap.totalProfit) : volumeStr,
                      color: const Color(0xFF15803D),
                      isDark: isDark,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 5,
                children: [
                  _MiniChip(label: 'Tunai ${formatRupiah(recap.cash)}', color: const Color(0xFF15803D)),
                  _MiniChip(label: 'QRIS ${formatRupiah(recap.qris)}', color: const Color(0xFF0284C7)),
                  _MiniChip(label: 'Transfer ${formatRupiah(recap.transfer)}', color: const Color(0xFF4F46E5)),
                  if (recap.piutang > 0)
                    _MiniChip(label: 'Piutang ${formatRupiah(recap.piutang)}', color: NfColors.danger),
                ],
              ),
              if (variantQty.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text('Rincian Per Varian:', style: TextStyle(fontSize: 11.2, fontWeight: FontWeight.w800, color: muted)),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final e in variantQty.entries)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                        decoration: BoxDecoration(
                          color: isDark ? Colors.white.withValues(alpha: 0.08) : Colors.white,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: gold.withValues(alpha: 0.3)),
                        ),
                        child: Text(
                          '${e.key}: ${formatQtyUnit(e.value.qty, e.value.unit)} (${formatShortRupiah(e.value.omset)})',
                          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800),
                        ),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 12),
              PosGradientButton(
                label: 'Unduh Excel Khusus Durian (.xlsx)',
                icon: Icons.file_download_rounded,
                colors: const [gold, Color(0xFFB45309)],
                loading: exporting,
                onTap: onExportDurian,
              ),
            ],
          ),
        ),
        if (durianTxs.isNotEmpty) ...[
          const SizedBox(height: 10),
          PosSectionHeader(title: 'Daftar Nota Durian', badge: '${durianTxs.length}', color: gold),
          const SizedBox(height: 6),
          for (final tx in durianTxs.take(25))
            Padding(
              padding: const EdgeInsets.only(bottom: 7),
              child: NfPressScale(
                onTap: () async {
                  await PosTxDetailActionsSheet.show(context, vm: vm, tx: tx);
                  onMutated();
                },
                child: PosCard(
                  padding: const EdgeInsets.all(11),
                  radius: 14,
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${tx.customerName} • ${tx.items.where((i) => i.isDurian).map((i) => '${i.name} (${formatQtyUnit(i.qty, i.unit)})').join(', ')}',
                              style: const TextStyle(fontSize: 12.2, fontWeight: FontWeight.w800),
                            ),
                            Text(
                              '${formatDateTimeId(tx.date)} • ${tx.paymentMethod}${tx.items.any((i) => !i.isDurian) ? ' • Nota Campur' : ' • Durian Murni'}',
                              style: TextStyle(fontSize: 10.6, color: muted),
                            ),
                          ],
                        ),
                      ),
                      Text(
                        formatRupiah(tx.total),
                        style: const TextStyle(fontSize: 12.8, fontWeight: FontWeight.w900, color: gold),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],

        const SizedBox(height: 18),
        // Bagian Piutang Pelanggan + Kirim Tagihan WA
        PosCard(
          padding: const EdgeInsets.all(14),
          radius: 18,
          tintColor: NfColors.danger.withValues(alpha: isDark ? 0.16 : 0.07),
          child: Row(
            children: [
              const PosSquircleIcon(icon: Icons.pending_actions_rounded, color: NfColors.danger),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Total Piutang Belum Lunas (${unpaidList.length} Nota)',
                      style: TextStyle(fontSize: 11.4, color: muted, fontWeight: FontWeight.w700),
                    ),
                    NfRollingPrice(
                      amount: totalUnpaid,
                      style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: NfColors.danger),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        if (allPiutang.isEmpty)
          const PosEmptyCard(
            icon: Icons.check_circle_outline_rounded,
            title: 'Semua Piutang Sudah Lunas!',
            subtitle: 'Tidak ada tagihan tempo pelanggan yang menggantung.',
            color: Color(0xFF15803D),
          )
        else
          for (final tx in allPiutang)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: PosCard(
                padding: const EdgeInsets.all(12),
                radius: 16,
                borderColor: tx.isUnpaidPiutang ? NfColors.danger.withValues(alpha: 0.35) : null,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(tx.customerName, style: const TextStyle(fontSize: 13.4, fontWeight: FontWeight.w900)),
                              Text(
                                '${tx.id} • ${formatDateTimeId(tx.date)}${tx.piutangDueDate.isNotEmpty ? ' • Tempo: ${tx.piutangDueDate}' : ''}',
                                style: TextStyle(fontSize: 10.6, color: muted),
                              ),
                            ],
                          ),
                        ),
                        PosStatusBadge(
                          label: tx.isUnpaidPiutang ? 'BELUM LUNAS' : 'LUNAS (${tx.piutangPaidMethod})',
                          color: tx.isUnpaidPiutang ? NfColors.danger : const Color(0xFF15803D),
                          compact: true,
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Text(
                          formatRupiah(tx.netDue),
                          style: TextStyle(
                            fontSize: 14.2,
                            fontWeight: FontWeight.w900,
                            color: tx.isUnpaidPiutang ? NfColors.danger : const Color(0xFF15803D),
                          ),
                        ),
                        const Spacer(),
                        if (tx.isUnpaidPiutang && tx.customerPhone.length >= 10) ...[
                          PosPillChip(
                            label: 'Tagih WA',
                            icon: Icons.chat_rounded,
                            selected: false,
                            color: const Color(0xFF15803D),
                            compact: true,
                            onTap: () {
                              final wa = phoneToWa62(tx.customerPhone);
                              final msg = 'Halo Kak ${tx.customerName}, kami dari ${vm.settings.storeName} '
                                  'mengingatkan tagihan nota *${tx.id}* (${formatShortDateId(tx.date)}) '
                                  'sebesar *${formatRupiah(tx.netDue)}*'
                                  '${tx.piutangDueDate.isNotEmpty ? ' (jatuh tempo ${tx.piutangDueDate})' : ''}. '
                                  'Terima kasih ya Kak 🙏';
                              nfOpenExternalUrl(
                                context,
                                'https://wa.me/$wa?text=${Uri.encodeComponent(msg)}',
                              );
                            },
                          ),
                          const SizedBox(width: 6),
                        ],
                        if (tx.isUnpaidPiutang)
                          PosPillChip(
                            label: 'Lunasi',
                            icon: Icons.payments_rounded,
                            selected: true,
                            color: const Color(0xFF15803D),
                            compact: true,
                            onTap: () async {
                              await PosSettlePiutangSheet.show(context, vm: vm, tx: tx);
                              onMutated();
                            },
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

  // ============================================================================
  // SUB-TAB 8: AUDIT TRAIL & EKSPOR 14 SHEET (STRICT OWNER ONLY!)
  // ============================================================================
  static Widget buildAuditOwnerSubTab({
    required BuildContext context,
    required PosViewModel vm,
    required bool exporting,
    required bool reloadingAudit,
    required VoidCallback onReloadAudit,
    required VoidCallback onExportFull14Sheet,
    required bool isDark,
    required Color muted,
  }) {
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
                        Text('Jejak Audit & Ekspor Excel 14 Sheet', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w900)),
                        Text('Ringkasan, Penjualan, Item, Terlaris, Kas, Shift, Kulakan, Keluar-Masuk, Dapur, Waste, Bahan, Aset Stok, Member & Catatan VOID', style: TextStyle(fontSize: 10.8)),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              PosGradientButton(
                label: 'Unduh Excel Lengkap (.xlsx 14 Sheet)',
                icon: Icons.file_download_rounded,
                colors: const [accent, Color(0xFF3730A3)],
                loading: exporting,
                onTap: onExportFull14Sheet,
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: PosSectionHeader(title: 'Log Audit Terbaru', badge: '${vm.auditLogs.length}', color: accent),
            ),
            PosPillChip(
              label: reloadingAudit ? 'Memuat...' : 'Muat Ulang',
              icon: Icons.refresh_rounded,
              selected: false,
              color: accent,
              compact: true,
              onTap: reloadingAudit ? () {} : onReloadAudit,
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (reloadingAudit && vm.auditLogs.isEmpty)
          const Padding(
            padding: EdgeInsets.all(20),
            child: Center(child: NfFruitMorphLoader(size: 30, label: 'Memuat log audit...')),
          )
        else if (vm.auditLogs.isEmpty)
          const PosEmptyCard(
            icon: Icons.verified_user_outlined,
            title: 'Belum ada log audit tercatat',
            color: accent,
          )
        else
          for (final a in vm.auditLogs.take(80))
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
                          color: a.action.contains('VOID') || a.action.contains('DELETE') ? NfColors.danger : accent,
                          compact: true,
                        ),
                        if (a.entityId.isNotEmpty) ...[
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              '${a.entityType}:${a.entityId}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 10.2, fontWeight: FontWeight.w700, color: muted),
                            ),
                          ),
                        ],
                        const SizedBox(width: 6),
                        Text(formatDateTimeId(a.createdAt), style: TextStyle(fontSize: 10.2, color: muted)),
                      ],
                    ),
                    const SizedBox(height: 5),
                    Text(a.summary, style: const TextStyle(fontSize: 12.4, fontWeight: FontWeight.w800)),
                    const SizedBox(height: 2),
                    Text(
                      'Oleh: ${a.actorName} (${a.actorRole}${a.actorEmail.isNotEmpty ? ' • ${a.actorEmail}' : ''}) • Alasan: ${a.reason}',
                      style: TextStyle(fontSize: 10.6, color: muted),
                    ),
                  ],
                ),
              ),
            ),
      ],
    );
  }
}

class _KpiMiniBox extends StatelessWidget {
  const _KpiMiniBox({
    required this.label,
    required this.value,
    required this.color,
    required this.isDark,
  });

  final String label;
  final String value;
  final Color color;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: isDark ? 0.16 : 0.08),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.22)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 10.2, fontWeight: FontWeight.w700, color: muted),
          ),
          const SizedBox(height: 3),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 13.8, fontWeight: FontWeight.w900, color: color),
          ),
        ],
      ),
    );
  }
}

class _MiniChip extends StatelessWidget {
  const _MiniChip({required this.label, required this.color});
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.11),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        label,
        style: TextStyle(fontSize: 10.4, fontWeight: FontWeight.w800, color: color),
      ),
    );
  }
}
