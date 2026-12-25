import 'package:flutter/material.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/utils/terbilang.dart';
import '../../../../core/widgets/nf_animations.dart';
import '../../../../core/widgets/nf_glass.dart';
import '../../../../core/widgets/nf_pull_refresh.dart';
import '../../../../core/widgets/office_ui_kit.dart';
import '../../../../domain/models/office_models.dart';
import '../../shell/view_models/office_view_model.dart';
import 'office_finance_modals.dart';
import 'office_purchase_verify_sheet.dart';

/// Pilar 2: Keuangan Penuh — 3 Sub-Tab:
/// 1. Buku Kas Perusahaan (+ Catat Cepat 4-Mode, Scope Bulan/Semua, Search, VOID Audit Trail)
/// 2. Hutang & Piutang (+ Catat Hutang/Piutang, Tandai Lunas atomik POS Tempo)
/// 3. Aset & Penyusutan (+ Tambah Aset auto-CAPEX, Progress Umur Manfaat, VOID berantai)
class OfficeKeuanganTabView extends StatefulWidget {
  const OfficeKeuanganTabView({
    super.key,
    required this.vm,
    required this.accentColor,
    this.initialSubTab = 'cashbook',
  });

  final OfficeViewModel vm;
  final Color accentColor;
  final String initialSubTab; // 'cashbook' | 'debts' | 'assets'

  @override
  State<OfficeKeuanganTabView> createState() => _OfficeKeuanganTabViewState();
}

class _OfficeKeuanganTabViewState extends State<OfficeKeuanganTabView> {
  late String _subTab;
  late final TextEditingController _searchCtrl;
  String? _busyId;

  @override
  void initState() {
    super.initState();
    _subTab = widget.initialSubTab;
    _searchCtrl = TextEditingController(text: widget.vm.cashbookSearch);
  }

  @override
  void didUpdateWidget(covariant OfficeKeuanganTabView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialSubTab != oldWidget.initialSubTab) {
      _subTab = widget.initialSubTab;
    }
    if (_searchCtrl.text != widget.vm.cashbookSearch) {
      _searchCtrl.value = TextEditingValue(
        text: widget.vm.cashbookSearch,
        selection: TextSelection.collapsed(offset: widget.vm.cashbookSearch.length),
      );
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _openQuickFin(String mode) {
    return OfficeQuickFinanceSheet.show(
      context,
      vm: widget.vm,
      initialMode: mode,
      onJumpToDebt: () {
        setState(() => _subTab = 'debts');
        OfficeAddDebtSheet.show(context, vm: widget.vm);
      },
      onJumpToAsset: () {
        setState(() => _subTab = 'assets');
        OfficeAddAssetSheet.show(context, vm: widget.vm);
      },
    );
  }

  Future<void> _voidCashbook(OfficeCashbookEntry entry) async {
    final reason = await showOfficeInputSheet(
      context,
      title: 'VOID Mutasi Buku Kas?',
      subtitle: '${entry.category} • ${formatRupiah(entry.amount)}',
      labelText: 'Alasan VOID (wajib, tercatat di Audit Trail)',
      hintText: 'Mis. Salah nominal / dobel input',
      confirmLabel: 'Konfirmasi VOID',
      icon: Icons.block_rounded,
      color: NfColors.danger,
      requiredValue: true,
    );
    if (reason == null || !mounted) return;
    setState(() => _busyId = entry.id);
    try {
      await widget.vm.voidCashbookEntry(entry, reason);
      if (mounted) {
        NfMotion.success();
        OfficeToast.show(context, 'Mutasi ${entry.id} berhasil di-VOID & tercatat di Audit Trail.');
      }
    } catch (e) {
      if (mounted) OfficeToast.show(context, '$e'.replaceFirst('Exception: ', ''), isError: true);
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  Future<void> _settleDebt(OfficeDebt debt) async {
    final ok = await showOfficeConfirmSheet(
      context,
      title: 'Tandai Tagihan Lunas?',
      message: '${debt.party} — ${formatRupiah(debt.amount)}\n\n'
          '${debt.isFromPosPurchase ? 'Terhubung dengan kulakan tempo POS: status nota di POS ikut otomatis LUNAS & dicatat di Buku Kas!' : 'Pelunasan akan langsung tercatat di Buku Kas Perusahaan & Audit Trail.'}',
      confirmLabel: 'Ya, Tandai Lunas',
      icon: Icons.check_circle_rounded,
      color: const Color(0xFF15803D),
    );
    if (!ok || !mounted) return;
    setState(() => _busyId = debt.id);
    try {
      await widget.vm.settleDebtReceivable(debt);
      if (mounted) {
        NfMotion.success();
        OfficeToast.show(context, 'Tagihan ${debt.party} berhasil dilunasi!');
      }
    } catch (e) {
      if (mounted) OfficeToast.show(context, '$e'.replaceFirst('Exception: ', ''), isError: true);
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  Future<void> _voidAsset(OfficeAsset asset) async {
    final reason = await showOfficeInputSheet(
      context,
      title: 'VOID Aset Perusahaan?',
      subtitle: '${asset.name} (${formatRupiah(asset.cost)}) — entri Buku Kas CAPEX terkait ikut otomatis di-VOID.',
      labelText: 'Alasan VOID (wajib)',
      hintText: 'Mis. Salah input aset / batal beli',
      confirmLabel: 'VOID Aset',
      icon: Icons.delete_forever_rounded,
      color: NfColors.danger,
      requiredValue: true,
    );
    if (reason == null || !mounted) return;
    setState(() => _busyId = asset.id);
    try {
      await widget.vm.voidAsset(asset, reason);
      if (mounted) {
        NfMotion.success();
        OfficeToast.show(context, 'Aset ${asset.name} berhasil di-VOID.');
      }
    } catch (e) {
      if (mounted) OfficeToast.show(context, '$e'.replaceFirst('Exception: ', ''), isError: true);
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final vm = widget.vm;
    final pendingPurCnt = vm.pendingOwnerPurchasesCount;
    final options = <String>[
      if (vm.canAccessMenu('ringkasan')) 'cashbook',
      if (vm.canAccessMenu('kewajiban')) 'debts',
      if (vm.isStrictOwner) 'purchases',
      if (vm.canAccessMenu('aset')) 'assets',
    ];
    final labels = <String>[
      if (vm.canAccessMenu('ringkasan')) 'Buku Kas',
      if (vm.canAccessMenu('kewajiban')) 'Hutang',
      if (vm.isStrictOwner) (pendingPurCnt > 0 ? 'Kulakan ($pendingPurCnt)' : 'Kulakan'),
      if (vm.canAccessMenu('aset')) 'Aset',
    ];
    if (options.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(20),
          child: OfficeEmptyCard(
            icon: Icons.lock_rounded,
            title: 'Akses Keuangan Terbatas',
            subtitle: 'Peran Anda saat ini tidak memiliki izin menu Keuangan.',
          ),
        ),
      );
    }
    if (!options.contains(_subTab)) {
      _subTab = options.first;
    }

    return Column(
      children: [
        if (options.length > 1)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
            child: NfSlidingSegment(
              options: options,
              labels: labels,
              selected: _subTab,
              accentColor: widget.accentColor,
              height: 40,
              fontSize: 11.8,
              onSelect: (v) => setState(() => _subTab = v),
            ),
          ),
        Expanded(
          child: AnimatedSwitcher(
            duration: NfMotion.d(const Duration(milliseconds: 220)),
            switchInCurve: NfMotion.glide,
            child: KeyedSubtree(
              key: ValueKey('fin_sub_$_subTab'),
              child: _subTab == 'debts'
                  ? _buildDebtsPane(context)
                  : (_subTab == 'purchases'
                      ? _buildPurchasesPane(context)
                      : (_subTab == 'assets'
                          ? _buildAssetsPane(context)
                          : _buildCashbookPane(context))),
            ),
          ),
        ),
      ],
    );
  }

  // =========================================================================
  // SUB-TAB 1: BUKU KAS PERUSAHAAN
  // =========================================================================

  Widget _buildCashbookPane(BuildContext context) {
    final vm = widget.vm;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    final fin = vm.monthlyFinancials;
    final rows = vm.filteredCashbook;

    return NfFruitPullRefresh(
      onRefresh: vm.refreshAllData,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 120),
        children: [
          // Ringkasan Saldo Kas Utama & Cadangan
          Row(
            children: [
              Expanded(
                child: OfficeCard(
                  padding: const EdgeInsets.all(13),
                  radius: 18,
                  tintColor: const Color(0xFF1D4ED8).withValues(alpha: isDark ? 0.16 : 0.06),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Kas Utama', style: TextStyle(fontSize: 11, color: muted, fontWeight: FontWeight.w800)),
                      const SizedBox(height: 3),
                      NfRollingPrice(
                        amount: fin.mainCash,
                        style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w900, color: Color(0xFF1D4ED8)),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OfficeCard(
                  padding: const EdgeInsets.all(13),
                  radius: 18,
                  tintColor: const Color(0xFF0F766E).withValues(alpha: isDark ? 0.16 : 0.06),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Kas Cadangan', style: TextStyle(fontSize: 11, color: muted, fontWeight: FontWeight.w800)),
                      const SizedBox(height: 3),
                      NfRollingPrice(
                        amount: fin.reserveCash,
                        style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w900, color: Color(0xFF0F766E)),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),

          // Quick Action Strip (Pengeluaran / Uang Masuk / Pindah Kas)
          if (vm.canManageFinance) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: OfficePillChip(
                    label: '− Keluar',
                    selected: true,
                    color: const Color(0xFFDC2626),
                    onTap: () => _openQuickFin('out'),
                  ),
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: OfficePillChip(
                    label: '+ Masuk',
                    selected: true,
                    color: const Color(0xFF15803D),
                    onTap: () => _openQuickFin('in'),
                  ),
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: OfficePillChip(
                    label: '⇄ Pindah',
                    selected: true,
                    color: const Color(0xFF1D4ED8),
                    onTap: () => _openQuickFin('res'),
                  ),
                ),
              ],
            ),
          ],

          // Scope & Search Bar
          const SizedBox(height: 12),
          Row(
            children: [
              OfficePillChip(
                label: 'Bulan Ini',
                selected: vm.cashbookScope == 'month',
                compact: true,
                color: widget.accentColor,
                onTap: () => vm.setCashbookScope('month'),
              ),
              const SizedBox(width: 6),
              OfficePillChip(
                label: 'Semua Waktu',
                selected: vm.cashbookScope == 'all',
                compact: true,
                color: widget.accentColor,
                onTap: () => vm.setCashbookScope('all'),
              ),
              const Spacer(),
              Text('${rows.length} mutasi', style: TextStyle(fontSize: 11.4, color: muted, fontWeight: FontWeight.w800)),
            ],
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _searchCtrl,
            onChanged: vm.setCashbookSearch,
            decoration: InputDecoration(
              hintText: 'Cari kategori, keterangan, atau tanggal...',
              prefixIcon: const Icon(Icons.search_rounded, size: 19),
              suffixIcon: (_searchCtrl.text.isNotEmpty || vm.cashbookSearch.isNotEmpty)
                  ? IconButton(
                      icon: const Icon(Icons.close_rounded, size: 18),
                      onPressed: () {
                        _searchCtrl.clear();
                        vm.setCashbookSearch('');
                      },
                    )
                  : null,
              isDense: true,
            ),
          ),

          if (vm.cashbookScope == 'month' && vm.otherMonthsActiveCashbookCount > 0) ...[
            const SizedBox(height: 8),
            OfficeCard(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              radius: 14,
              tintColor: const Color(0xFF0284C7).withValues(alpha: isDark ? 0.16 : 0.08),
              child: Row(
                children: [
                  const Icon(Icons.info_outline_rounded, size: 16, color: Color(0xFF0284C7)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Ada ${vm.otherMonthsActiveCashbookCount} mutasi aktif di bulan lain yang memengaruhi Saldo Kas Utama (${formatRupiah(fin.mainCash)}).',
                      style: const TextStyle(fontSize: 11.4, fontWeight: FontWeight.w700),
                    ),
                  ),
                  TextButton(
                    onPressed: () => vm.setCashbookScope('all'),
                    style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                    child: const Text('Lihat Semua →', style: TextStyle(fontSize: 11.4, fontWeight: FontWeight.w900)),
                  ),
                ],
              ),
            ),
          ],

          const SizedBox(height: 10),
          if (rows.isEmpty)
            const OfficeEmptyCard(
              icon: Icons.account_balance_wallet_outlined,
              title: 'Belum Ada Mutasi Buku Kas',
              subtitle: 'Catat pengeluaran kantor, setoran toko, atau pindah kas lewat tombol cepat di atas.',
              color: Color(0xFF1D4ED8),
            )
          else
            for (var i = 0; i < rows.length; i++) ...[
              _buildCashbookCard(rows[i], muted),
              const SizedBox(height: 8),
            ],
        ],
      ),
    );
  }

  Widget _buildCashbookCard(OfficeCashbookEntry e, Color muted) {
    final isIn = e.isInflowToMainCash;
    final color = e.isVoided
        ? muted
        : (isIn ? const Color(0xFF15803D) : const Color(0xFFDC2626));

    return OfficeCard(
      padding: const EdgeInsets.all(13),
      radius: 18,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          OfficeSquircleIcon(
            icon: e.isVoided
                ? Icons.block_rounded
                : (isIn ? Icons.south_west_rounded : Icons.north_east_rounded),
            color: color,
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
                        e.category.isNotEmpty ? e.category : e.kind,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w900,
                          decoration: e.isVoided ? TextDecoration.lineThrough : null,
                          color: e.isVoided ? muted : null,
                        ),
                      ),
                    ),
                    Text(
                      '${isIn ? '+' : '-'} ${formatRupiah(e.amount)}',
                      style: TextStyle(
                        fontSize: 13.2,
                        fontWeight: FontWeight.w900,
                        color: color,
                        decoration: e.isVoided ? TextDecoration.lineThrough : null,
                      ),
                    ),
                  ],
                ),
                if (e.note.isNotEmpty)
                  Text(
                    e.note,
                    style: TextStyle(fontSize: 11.6, color: muted, height: 1.3),
                  ),
                const SizedBox(height: 5),
                Wrap(
                  spacing: 5,
                  runSpacing: 5,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      '${formatDateStrId(e.date)} • ${widget.vm.branchNameOf(e.branchId)}',
                      style: TextStyle(fontSize: 10.6, color: muted, fontWeight: FontWeight.w700),
                    ),
                    if (e.isFromPos)
                      const OfficeStatusBadge(label: 'POS', color: Color(0xFF0F766E), compact: true),
                    if (e.isCapex)
                      const OfficeStatusBadge(label: 'ASET (NON-BEBAN)', color: Color(0xFF7C3AED), compact: true),
                    if (e.isModalOwner)
                      const OfficeStatusBadge(label: 'MODAL', color: Color(0xFF15803D), compact: true),
                    if (e.isPrive)
                      const OfficeStatusBadge(label: 'PRIVE', color: Color(0xFFD97706), compact: true),
                    if (e.kind == 'PIUTANG_KARYAWAN')
                      const OfficeStatusBadge(label: 'PIUTANG KARYAWAN', color: Color(0xFF0284C7), compact: true),
                    if (e.isDebtSettlement)
                      const OfficeStatusBadge(label: 'PELUNASAN', color: Color(0xFF15803D), compact: true),
                    if (e.isVoided)
                      OfficeStatusBadge(
                        label: 'VOID${e.voidReason.isNotEmpty ? ': ${e.voidReason}' : ''}',
                        color: NfColors.danger,
                        compact: true,
                      ),
                  ],
                ),
              ],
            ),
          ),
          if (!e.isVoided && widget.vm.isStrictOwner) ...[
            const SizedBox(width: 4),
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: 'VOID (Khusus Owner)',
              onPressed: _busyId != null ? null : () => _voidCashbook(e),
              icon: const Icon(Icons.block_rounded, size: 18, color: NfColors.danger),
            ),
          ],
        ],
      ),
    );
  }

  // =========================================================================
  // SUB-TAB 2: HUTANG & PIUTANG
  // =========================================================================

  Widget _buildDebtsPane(BuildContext context) {
    final vm = widget.vm;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    final rows = vm.filteredDebts;
    final totalHutang = rows.where((d) => d.isUnpaidActive && d.isPayable).fold<int>(0, (s, d) => s + d.amount);
    final totalPiutang = rows.where((d) => d.isUnpaidActive && d.isReceivable).fold<int>(0, (s, d) => s + d.amount);

    return NfFruitPullRefresh(
      onRefresh: vm.refreshAllData,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 120),
        children: [
          Row(
            children: [
              Expanded(
                child: OfficeCard(
                  padding: const EdgeInsets.all(13),
                  radius: 18,
                  tintColor: NfColors.danger.withValues(alpha: isDark ? 0.16 : 0.06),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Hutang Belum Lunas', style: TextStyle(fontSize: 10.8, color: muted, fontWeight: FontWeight.w800)),
                      const SizedBox(height: 3),
                      Text(formatRupiah(totalHutang), style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w900, color: NfColors.danger)),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OfficeCard(
                  padding: const EdgeInsets.all(13),
                  radius: 18,
                  tintColor: const Color(0xFF0284C7).withValues(alpha: isDark ? 0.16 : 0.06),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Piutang Belum Lunas', style: TextStyle(fontSize: 10.8, color: muted, fontWeight: FontWeight.w800)),
                      const SizedBox(height: 3),
                      Text(formatRupiah(totalPiutang), style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w900, color: Color(0xFF0284C7))),
                    ],
                  ),
                ),
              ),
            ],
          ),
          if (vm.canManageFinance) ...[
            const SizedBox(height: 12),
            OfficeGradientButton(
              label: '+ Catat Hutang Tempo / Piutang',
              icon: Icons.add_card_rounded,
              colors: const [Color(0xFFD97706), Color(0xFFEA580C)],
              height: 46,
              onTap: () => OfficeAddDebtSheet.show(context, vm: vm),
            ),
          ],
          const SizedBox(height: 12),
          if (rows.isEmpty)
            const OfficeEmptyCard(
              icon: Icons.receipt_long_rounded,
              title: 'Tidak Ada Catatan Hutang/Piutang',
              subtitle: 'Hutang tempo kulakan dari POS atau catatan mitra akan muncul otomatis di sini.',
              color: Color(0xFFD97706),
            )
          else
            for (final d in rows) ...[
              Opacity(
                opacity: d.isVoided ? 0.55 : 1.0,
                child: OfficeCard(
                  padding: const EdgeInsets.all(13),
                  radius: 18,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      OfficeSquircleIcon(
                        icon: d.isVoided
                            ? Icons.block_rounded
                            : (d.isReceivable ? Icons.call_received_rounded : Icons.call_made_rounded),
                        color: d.isVoided
                            ? muted
                            : (d.isPaid
                                ? const Color(0xFF15803D)
                                : (d.isReceivable ? const Color(0xFF0284C7) : NfColors.danger)),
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
                                    d.party,
                                    style: TextStyle(
                                      fontSize: 13.2,
                                      fontWeight: FontWeight.w900,
                                      decoration: d.isVoided ? TextDecoration.lineThrough : null,
                                      color: d.isVoided ? muted : null,
                                    ),
                                  ),
                                ),
                                Text(
                                  formatRupiah(d.amount),
                                  style: TextStyle(
                                    fontSize: 13.4,
                                    fontWeight: FontWeight.w900,
                                    decoration: d.isVoided ? TextDecoration.lineThrough : null,
                                    color: d.isVoided
                                        ? muted
                                        : (d.isPaid
                                            ? const Color(0xFF15803D)
                                            : (d.isReceivable ? const Color(0xFF0284C7) : NfColors.danger)),
                                  ),
                                ),
                              ],
                            ),
                            if (d.note.isNotEmpty)
                              Text(d.note, style: TextStyle(fontSize: 11.4, color: muted)),
                            const SizedBox(height: 5),
                            Wrap(
                              spacing: 5,
                              runSpacing: 5,
                              children: [
                                OfficeStatusBadge(
                                  label: d.isReceivable ? 'PIUTANG' : 'HUTANG',
                                  color: d.isReceivable ? const Color(0xFF0284C7) : NfColors.danger,
                                  compact: true,
                                ),
                                if (d.isFromPosPurchase)
                                  const OfficeStatusBadge(label: 'POS TEMPO', color: Color(0xFF0F766E), compact: true),
                                OfficeStatusBadge(
                                  label: d.isVoided
                                      ? 'VOID${d.voidReason.isNotEmpty ? ': ${d.voidReason}' : ''}'
                                      : d.status,
                                  color: d.isVoided
                                      ? NfColors.danger
                                      : (d.isPaid ? const Color(0xFF15803D) : const Color(0xFFD97706)),
                                  compact: true,
                                ),
                                if (d.dueDate.isNotEmpty)
                                  Text(
                                    'JT: ${formatDateStrId(d.dueDate)}',
                                    style: TextStyle(fontSize: 10.6, color: muted, fontWeight: FontWeight.w700),
                                  ),
                              ],
                            ),
                            if (d.isUnpaidActive && vm.canManageFinance) ...[
                              const SizedBox(height: 8),
                              Align(
                                alignment: Alignment.centerRight,
                                child: OfficePillChip(
                                  label: _busyId == d.id ? 'Melunasi...' : 'Tandai Lunas',
                                  icon: Icons.check_circle_outline_rounded,
                                  selected: true,
                                  compact: true,
                                  color: const Color(0xFF15803D),
                                  onTap: _busyId != null ? () {} : () => _settleDebt(d),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 8),
            ],
        ],
      ),
    );
  }

  // =========================================================================
  // SUB-TAB 3: ASET & PENYUSUTAN
  // =========================================================================

  Widget _buildAssetsPane(BuildContext context) {
    final vm = widget.vm;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    final rows = vm.filteredAssets;
    final fin = vm.monthlyFinancials;

    return NfFruitPullRefresh(
      onRefresh: vm.refreshAllData,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 120),
        children: [
          Row(
            children: [
              Expanded(
                child: OfficeCard(
                  padding: const EdgeInsets.all(13),
                  radius: 18,
                  tintColor: const Color(0xFF7C3AED).withValues(alpha: isDark ? 0.16 : 0.06),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Susut / Bulan (${formatYearMonthId(vm.activeMonth, short: true)})', style: TextStyle(fontSize: 10.5, color: muted, fontWeight: FontWeight.w800)),
                      const SizedBox(height: 3),
                      Text(formatRupiah(fin.monthDepTotal), style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w900, color: Color(0xFF7C3AED))),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OfficeCard(
                  padding: const EdgeInsets.all(13),
                  radius: 18,
                  tintColor: const Color(0xFF0F766E).withValues(alpha: isDark ? 0.16 : 0.06),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Total Nilai Buku', style: TextStyle(fontSize: 10.5, color: muted, fontWeight: FontWeight.w800)),
                      const SizedBox(height: 3),
                      Text(formatRupiah(fin.totalBookVal), style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w900, color: Color(0xFF0F766E))),
                    ],
                  ),
                ),
              ),
            ],
          ),
          if (vm.canManageFinance) ...[
            const SizedBox(height: 12),
            OfficeGradientButton(
              label: '+ Tambah Aset Perusahaan',
              icon: Icons.devices_other_rounded,
              colors: const [Color(0xFF7C3AED), Color(0xFF4F46E5)],
              height: 46,
              onTap: () => OfficeAddAssetSheet.show(context, vm: vm),
            ),
          ],
          const SizedBox(height: 12),
          if (rows.isEmpty)
            const OfficeEmptyCard(
              icon: Icons.devices_other_rounded,
              title: 'Belum Ada Aset Terdaftar',
              subtitle: 'Tambahkan chiller, showcase, timbangan, atau kendaraan agar penyusutan bulanan otomatis masuk Laba Rugi.',
              color: Color(0xFF7C3AED),
            )
          else
            for (final a in rows) ...[
              Builder(builder: (_) {
                final dep = a.calcDepreciationForMonth(vm.activeMonth);
                return OfficeCard(
                  padding: const EdgeInsets.all(14),
                  radius: 18,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const OfficeSquircleIcon(
                            icon: Icons.inventory_rounded,
                            color: Color(0xFF7C3AED),
                            size: 36,
                            iconSize: 18,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(a.name, style: const TextStyle(fontSize: 13.4, fontWeight: FontWeight.w900)),
                                Text(
                                  'Beli ${formatDateStrId(a.purchaseDate)} • Umur ${a.lifeMonths} bln (${dep.activeMonths}/${dep.lifeMonths})',
                                  style: TextStyle(fontSize: 11, color: muted),
                                ),
                              ],
                            ),
                          ),
                          if (vm.isStrictOwner)
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              tooltip: 'VOID Aset',
                              onPressed: _busyId != null ? null : () => _voidAsset(a),
                              icon: const Icon(Icons.delete_outline_rounded, size: 19, color: NfColors.danger),
                            ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      OfficeRatioBar(
                        height: 6,
                        segments: [
                          (weight: dep.progressRatio, color: const Color(0xFF7C3AED)),
                          (weight: (1.0 - dep.progressRatio).clamp(0.0, 1.0), color: Colors.black.withValues(alpha: 0.08)),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          OfficeStatusBadge(label: 'Beli: ${formatRupiah(a.cost)}', color: const Color(0xFF0284C7), compact: true),
                          OfficeStatusBadge(label: 'Susut/Bln: ${formatRupiah(dep.monthly)}', color: const Color(0xFFD97706), compact: true),
                          OfficeStatusBadge(label: 'Akum: ${formatRupiah(dep.accumulated)}', color: muted, compact: true),
                          OfficeStatusBadge(label: 'Nilai Buku: ${formatRupiah(dep.bookValue)}', color: const Color(0xFF15803D), compact: true),
                        ],
                      ),
                    ],
                  ),
                );
              }),
              const SizedBox(height: 8),
            ],
        ],
      ),
    );
  }

  // =========================================================================
  // SUB-TAB KULAKAN & VERIFIKASI HARGA OWNER
  // =========================================================================

  Widget _buildPurchasesPane(BuildContext context) {
    final vm = widget.vm;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    final allRows = vm.filteredPurchases;
    final pendingRows = allRows.where((p) => p.isPendingOwner).toList();
    final verifiedRows = allRows.where((p) => !p.isPendingOwner).toList();

    return NfFruitPullRefresh(
      onRefresh: vm.refreshAllData,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 120),
        children: [
          Row(
            children: [
              Expanded(
                child: OfficeCard(
                  padding: const EdgeInsets.all(13),
                  radius: 18,
                  tintColor: const Color(0xFFD97706).withValues(alpha: isDark ? 0.18 : 0.08),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Menunggu Harga', style: TextStyle(fontSize: 11, color: muted, fontWeight: FontWeight.w700)),
                      const SizedBox(height: 3),
                      Text(
                        '${pendingRows.length} Faktur',
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: Color(0xFFD97706)),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OfficeCard(
                  padding: const EdgeInsets.all(13),
                  radius: 18,
                  tintColor: const Color(0xFF0F766E).withValues(alpha: isDark ? 0.18 : 0.08),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Terverifikasi', style: TextStyle(fontSize: 11, color: muted, fontWeight: FontWeight.w700)),
                      const SizedBox(height: 3),
                      Text(
                        '${verifiedRows.length} Faktur',
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: Color(0xFF0F766E)),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (allRows.isEmpty)
            const OfficeEmptyCard(
              icon: Icons.local_shipping_outlined,
              title: 'Belum ada faktur kulakan',
              subtitle: 'Begitu staf input bongkaran barang di POS, faktur akan muncul real-time di sini.',
            )
          else ...[
            for (final pur in [...pendingRows, ...verifiedRows.take(40)])
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: OfficeCard(
                  padding: const EdgeInsets.all(12),
                  radius: 16,
                  borderColor: pur.isPendingOwner
                      ? const Color(0xFFD97706).withValues(alpha: 0.55)
                      : null,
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
                                  pur.supplierName,
                                  style: const TextStyle(fontSize: 13.4, fontWeight: FontWeight.w900),
                                ),
                                Text(
                                  '${formatDateTimeStrId(pur.dateIso)} • ${pur.staffName}${pur.invoiceNo != '-' ? ' • ${pur.invoiceNo}' : ''}',
                                  style: TextStyle(fontSize: 10.6, color: muted),
                                ),
                              ],
                            ),
                          ),
                          OfficeStatusBadge(
                            label: pur.isVoided
                                ? 'VOID'
                                : (pur.isPendingOwner ? 'Tunggu Harga' : pur.paymentStatus),
                            color: pur.isVoided
                                ? const Color(0xFF64748B)
                                : (pur.isPendingOwner
                                    ? const Color(0xFFD97706)
                                    : (pur.paymentStatus.toLowerCase() == 'tempo'
                                        ? NfColors.danger
                                        : const Color(0xFF15803D))),
                            compact: true,
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      for (final it in pur.effectiveItems)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 2),
                          child: Text(
                            '• ${it.productName} (${formatQtyUnit(it.baseQty, it.unit)})${it.includesCrate ? " ⚠️ dgn krat" : ""}${!pur.isPendingOwner && it.subtotal > 0 ? " • ${formatRupiah(it.subtotal)}" : ""}',
                            style: const TextStyle(fontSize: 11.8, fontWeight: FontWeight.w700),
                          ),
                        ),
                      if (pur.cashFromDrawer > 0)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text(
                            '💵 Cash Laci Toko: ${formatRupiah(pur.cashFromDrawer)}',
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF15803D),
                            ),
                          ),
                        ),
                      if (!pur.isPendingOwner && !pur.isVoided)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text(
                            'Total: ${formatRupiah(pur.totalCost)}${pur.transferByOwner > 0 ? " • TF ${formatRupiah(pur.transferByOwner)}" : ""}${pur.tempoAmount > 0 ? " • Tempo ${formatRupiah(pur.tempoAmount)}" : ""}',
                            style: TextStyle(fontSize: 11.2, fontWeight: FontWeight.w800, color: muted),
                          ),
                        ),
                      if (pur.isPendingOwner && vm.isStrictOwner) ...[
                        const SizedBox(height: 8),
                        OfficePillChip(
                          label: 'Verifikasi Harga, Tare & Harga Jual',
                          icon: Icons.price_check_rounded,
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
                    ],
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}
