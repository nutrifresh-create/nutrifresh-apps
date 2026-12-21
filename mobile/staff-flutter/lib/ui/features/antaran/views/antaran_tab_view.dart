import 'package:flutter/material.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/utils/terbilang.dart';
import '../../../../core/widgets/nf_pull_refresh.dart';
import '../../../../domain/models/staff_models.dart';
import '../../shell/view_models/staff_view_model.dart';
import 'courier_order_detail_page.dart';

/// Tab 2: Antaran Kurir (Siaga Antar Toggle, 3 KPI, 4 Filter Chips, Daftar Order + Mulai Antar 1-Ketuk).
class AntaranTabView extends StatefulWidget {
  const AntaranTabView({super.key, required this.vm});
  final StaffViewModel vm;

  @override
  State<AntaranTabView> createState() => _AntaranTabViewState();
}

class _AntaranTabViewState extends State<AntaranTabView> {
  String _filter = 'active'; // active | cod | done | void
  bool _togglingStandby = false;
  String? _startingId;

  List<CourierOrder> _filteredOrders() {
    final all = widget.vm.courierOrders;
    switch (_filter) {
      case 'cod':
        return all.where((o) => o.isWaitingCodDeposit).toList(growable: false);
      case 'done':
        return all
            .where((o) => o.isDone || o.isCancelledOrVoid)
            .take(40)
            .toList(growable: false);
      case 'void':
        return all
            .where((o) => o.isCancelledOrVoid)
            .take(40)
            .toList(growable: false);
      default:
        return all.where((o) => o.isActiveTab).toList(growable: false);
    }
  }

  String _standbyStatusText() {
    final vm = widget.vm;
    if (vm.isLeadOrOwner) return 'Pantauan Penuh Aktif';
    if (vm.isClockedInToday) return 'Sedang Tugas • Notif Aktif';
    if (vm.isCourierStandby) return 'Siaga Cadangan • Notif Aktif';
    return 'Di Luar Shift • Senyap';
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final vm = widget.vm;
    final cardBg = isDark ? NfColors.cardDark : Colors.white;
    final hairline = isDark ? NfColors.hairlineDark : NfColors.hairlineLight;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    final list = _filteredOrders();

    return NfFruitPullRefresh(
      color: StaffTabMood.antaran.accent,
      onRefresh: () => vm.loadAllData(silent: true),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 118),
        children: [
          // 1. Siaga Antar Bar
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
            decoration: BoxDecoration(
              color: cardBg,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: hairline),
            ),
            child: Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: StaffTabMood.antaran.accent.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    Icons.notifications_active_rounded,
                    color: StaffTabMood.antaran.accent,
                    size: 19,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Mode Siaga Antar', style: TextStyle(fontSize: 12.8, fontWeight: FontWeight.w900)),
                      Text(
                        _standbyStatusText(),
                        style: TextStyle(fontSize: 11, color: muted, fontWeight: FontWeight.w700),
                      ),
                    ],
                  ),
                ),
                Switch.adaptive(
                  value: vm.isCourierStandby,
                  activeTrackColor: StaffTabMood.antaran.accent,
                  onChanged: _togglingStandby
                      ? null
                      : (_) async {
                          NfMotion.tap();
                          setState(() => _togglingStandby = true);
                          try {
                            await vm.toggleCourierStandby();
                            if (context.mounted) {
                              NfToast.show(
                                context,
                                vm.isCourierStandby
                                    ? 'Siaga Antar diaktifkan!'
                                    : 'Siaga Antar dimatikan.',
                              );
                            }
                          } catch (e) {
                            if (context.mounted) {
                              NfToast.show(context, '$e', isError: true);
                            }
                          } finally {
                            if (mounted) setState(() => _togglingStandby = false);
                          }
                        },
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),

          // 2. 3 KPI Cards
          Row(
            children: [
              Expanded(
                child: _KpiMiniCard(
                  label: 'Siap Antar',
                  value: '${vm.readyDeliveryCount}',
                  color: const Color(0xFF6D28D9),
                  cardBg: cardBg,
                  hairline: hairline,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _KpiMiniCard(
                  label: 'Di Jalan',
                  value: '${vm.onWayDeliveryCount}',
                  color: const Color(0xFF0284C7),
                  cardBg: cardBg,
                  hairline: hairline,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _KpiMiniCard(
                  label: 'COD Setor',
                  value: formatStaffRupiah(vm.codToDepositTotal),
                  color: const Color(0xFFD97706),
                  cardBg: cardBg,
                  hairline: hairline,
                  compactValue: true,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // 3. 4 Filter Chips
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _FilterPill('Antaran Aktif (${vm.activeDeliveryCount})', _filter == 'active', () => setState(() => _filter = 'active')),
                const SizedBox(width: 6),
                _FilterPill('Tunggu Setor COD (${vm.waitingCodCount})', _filter == 'cod', () => setState(() => _filter = 'cod')),
                const SizedBox(width: 6),
                _FilterPill('Selesai & Batal', _filter == 'done', () => setState(() => _filter = 'done')),
                const SizedBox(width: 6),
                _FilterPill('Batal / VOID (${vm.cancelledDeliveryCount})', _filter == 'void', () => setState(() => _filter = 'void'), danger: true),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // 4. Daftar Pesanan
          if (list.isEmpty)
            Container(
              padding: const EdgeInsets.all(28),
              decoration: BoxDecoration(
                color: cardBg,
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: hairline),
              ),
              child: Column(
                children: [
                  Icon(Icons.two_wheeler_rounded, size: 38, color: muted),
                  const SizedBox(height: 8),
                  Text(
                    'Belum ada pesanan di daftar ini.',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: muted),
                  ),
                ],
              ),
            )
          else
            for (final ord in list) ...[
              GestureDetector(
                onTap: () {
                  NfMotion.tap();
                  CourierOrderDetailPage.open(context, orderId: ord.id, vm: vm);
                },
                child: Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: cardBg,
                    borderRadius: BorderRadius.circular(22),
                    border: Border.all(
                      color: ord.isCancelledOrVoid
                          ? NfColors.danger.withValues(alpha: 0.4)
                          : (ord.isOnDelivery
                              ? const Color(0xFF0284C7).withValues(alpha: 0.5)
                              : hairline),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          if (ord.isParcel) ...[
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                              decoration: BoxDecoration(
                                color: const Color(0xFF0284C7).withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: const Text(
                                'PO PARSEL',
                                style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w900, color: Color(0xFF0284C7)),
                              ),
                            ),
                            const SizedBox(width: 6),
                          ],
                          Expanded(
                            child: Text(
                              '#${ord.orderCode}',
                              style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w900),
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: (ord.isCancelledOrVoid
                                      ? NfColors.danger
                                      : (ord.isUnpaidCod
                                          ? const Color(0xFFD97706)
                                          : const Color(0xFF15803D)))
                                  .withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(99),
                            ),
                            child: Text(
                              ord.isCancelledOrVoid
                                  ? 'BATAL'
                                  : (ord.isUnpaidCod ? 'TAGIH COD' : 'LUNAS'),
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w900,
                                color: ord.isCancelledOrVoid
                                    ? NfColors.danger
                                    : (ord.isUnpaidCod
                                        ? const Color(0xFFB45309)
                                        : const Color(0xFF15803D)),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        ord.customerName +
                            (ord.institution.isNotEmpty ? ' • ${ord.institution}' : ''),
                        style: const TextStyle(fontSize: 14.2, fontWeight: FontWeight.w900),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        ord.destinations.isNotEmpty
                            ? '${ord.destinations.first.address}${ord.destinations.length > 1 ? ' (+${ord.destinations.length - 1} alamat lain)' : ''}'
                            : (ord.address.isNotEmpty ? ord.address : 'Alamat belum tercantum'),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 11.8, color: muted),
                      ),
                      if (ord.items.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          '${formatOrderItemQty(ord.items.first.qty, ord.items.first.unit)} ${ord.items.first.name}${ord.items.length > 1 ? ' +${ord.items.length - 1} item' : ''}',
                          style: TextStyle(fontSize: 11.2, color: muted, fontWeight: FontWeight.w600),
                        ),
                      ],
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  ord.orderStatus,
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                    color: ord.isCancelledOrVoid
                                        ? NfColors.danger
                                        : StaffTabMood.antaran.accent,
                                  ),
                                ),
                                Text(
                                  formatStaffRupiah(ord.grandTotal),
                                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w900),
                                ),
                              ],
                            ),
                          ),
                          if (ord.isReadyForPickup)
                            FilledButton.icon(
                              onPressed: _startingId == ord.id
                                  ? null
                                  : () async {
                                      NfMotion.tap();
                                      setState(() => _startingId = ord.id);
                                      try {
                                        await vm.startDelivery(ord);
                                        if (context.mounted) {
                                          NfToast.show(context, 'Antaran #${ord.orderCode} dimulai!');
                                          await CourierOrderDetailPage.open(context, orderId: ord.id, vm: vm);
                                        }
                                      } catch (e) {
                                        if (context.mounted) NfToast.show(context, '$e', isError: true);
                                      } finally {
                                        if (mounted) setState(() => _startingId = null);
                                      }
                                    },
                              style: FilledButton.styleFrom(
                                backgroundColor: const Color(0xFF6D28D9),
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                              ),
                              icon: const Icon(Icons.two_wheeler_rounded, size: 16),
                              label: const Text('Mulai Antar', style: TextStyle(fontSize: 11.8, fontWeight: FontWeight.w800)),
                            )
                          else
                            const Icon(Icons.chevron_right_rounded),
                        ],
                      ),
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

class _KpiMiniCard extends StatelessWidget {
  const _KpiMiniCard({
    required this.label,
    required this.value,
    required this.color,
    required this.cardBg,
    required this.hairline,
    this.compactValue = false,
  });

  final String label;
  final String value;
  final Color color;
  final Color cardBg;
  final Color hairline;
  final bool compactValue;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 11),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: NfColors.mutedLight),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: compactValue ? 12.5 : 17,
              fontWeight: FontWeight.w900,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

class _FilterPill extends StatelessWidget {
  const _FilterPill(this.label, this.selected, this.onTap, {this.danger = false});
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final c = danger ? NfColors.danger : StaffTabMood.antaran.accent;
    return ChoiceChip(
      label: Text(
        label,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w800,
          color: selected ? Colors.white : null,
        ),
      ),
      selected: selected,
      selectedColor: c,
      onSelected: (_) {
        NfMotion.tap();
        onTap();
      },
    );
  }
}
