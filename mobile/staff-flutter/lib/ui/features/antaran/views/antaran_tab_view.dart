import 'package:flutter/material.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/utils/terbilang.dart';
import '../../../../core/widgets/nf_animations.dart';
import '../../../../core/widgets/nf_pull_refresh.dart';
import '../../../../core/widgets/staff_ui_kit.dart';
import '../../../../domain/models/staff_models.dart';
import '../../shell/view_models/staff_view_model.dart';
import 'courier_order_detail_page.dart';

/// Tab 2: Antaran Kurir Grab-Style (Siaga Antar, 3 KPI Odometer, Filter Pill Lembut, Daftar Order + Mulai Antar).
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
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    final list = _filteredOrders();
    final isStandbyLive =
        vm.isLeadOrOwner || vm.isClockedInToday || vm.isCourierStandby;

    return NfFruitPullRefresh(
      color: StaffTabMood.antaran.accent,
      onRefresh: () => vm.loadAllData(silent: true),
      child: ListView(
        physics:
            const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 118),
        children: [
          // 1. Siaga Antar Bar Berwarna Grab-Style
          NfStaggeredEntrance(
            index: 0,
            child: StaffCard(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              borderColor: StaffTabMood.antaran.accent
                  .withValues(alpha: isDark ? 0.30 : 0.20),
              child: Row(
                children: [
                  StaffSquircleIcon(
                    icon: Icons.notifications_active_rounded,
                    color: isStandbyLive
                        ? StaffTabMood.antaran.accent
                        : NfColors.mutedLight,
                    size: 40,
                    iconSize: 21,
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Text(
                              'Mode Siaga Antar',
                              style: TextStyle(
                                fontSize: 13.2,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Container(
                              width: 8,
                              height: 8,
                              decoration: BoxDecoration(
                                color: isStandbyLive
                                    ? const Color(0xFF22C55E)
                                    : const Color(0xFF94A3B8),
                                shape: BoxShape.circle,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 1),
                        Text(
                          _standbyStatusText(),
                          style: TextStyle(
                            fontSize: 11.2,
                            color: muted,
                            fontWeight: FontWeight.w600,
                          ),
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
                                  isSuccess: vm.isCourierStandby,
                                );
                              }
                            } catch (e) {
                              if (context.mounted) {
                                NfToast.show(context, '$e', isError: true);
                              }
                            } finally {
                              if (mounted) {
                                setState(() => _togglingStandby = false);
                              }
                            }
                          },
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),

          // 2. 3 KPI Cards Berwarna Grab + Angka Odometer
          NfStaggeredEntrance(
            index: 1,
            child: Row(
              children: [
                Expanded(
                  child: StaffKpiTile(
                    label: 'Siap Antar',
                    value: '${vm.readyDeliveryCount}',
                    icon: Icons.inventory_2_rounded,
                    color: const Color(0xFF7C3AED),
                    onTap: () => setState(() => _filter = 'active'),
                  ),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: StaffKpiTile(
                    label: 'Di Jalan',
                    value: '${vm.onWayDeliveryCount}',
                    icon: Icons.two_wheeler_rounded,
                    color: const Color(0xFF0284C7),
                    onTap: () => setState(() => _filter = 'active'),
                  ),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: StaffKpiTile(
                    label: 'COD Setor',
                    value: formatStaffRupiah(vm.codToDepositTotal),
                    priceAmount: vm.codToDepositTotal,
                    icon: Icons.payments_rounded,
                    color: const Color(0xFFD97706),
                    onTap: () => setState(() => _filter = 'cod'),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // 3. 4 Filter Pills Lembut Tanpa Border Hitam Kaku
          NfStaggeredEntrance(
            index: 2,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
              padding: const EdgeInsets.only(right: 12),
              child: Row(
                children: [
                  StaffPillChip(
                    label: 'Antaran Aktif',
                    icon: Icons.bolt_rounded,
                    badge: '${vm.activeDeliveryCount}',
                    selected: _filter == 'active',
                    color: const Color(0xFF6D28D9),
                    onTap: () => setState(() => _filter = 'active'),
                  ),
                  const SizedBox(width: 8),
                  StaffPillChip(
                    label: 'Setor COD',
                    icon: Icons.payments_rounded,
                    badge: '${vm.waitingCodCount}',
                    selected: _filter == 'cod',
                    color: const Color(0xFFD97706),
                    onTap: () => setState(() => _filter = 'cod'),
                  ),
                  const SizedBox(width: 8),
                  StaffPillChip(
                    label: 'Selesai',
                    icon: Icons.check_circle_rounded,
                    selected: _filter == 'done',
                    color: const Color(0xFF16A34A),
                    onTap: () => setState(() => _filter = 'done'),
                  ),
                  const SizedBox(width: 8),
                  StaffPillChip(
                    label: 'Batal / VOID',
                    icon: Icons.cancel_rounded,
                    badge: '${vm.cancelledDeliveryCount}',
                    selected: _filter == 'void',
                    color: NfColors.danger,
                    onTap: () => setState(() => _filter = 'void'),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),

          // 4. Daftar Pesanan dengan Animasi Bertahap
          AnimatedSwitcher(
            duration: NfMotion.d(NfMotion.fast),
            child: list.isEmpty
                ? StaffEmptyCard(
                    key: ValueKey('empty_$_filter'),
                    icon: _filter == 'cod'
                        ? Icons.payments_rounded
                        : (_filter == 'void'
                            ? Icons.check_circle_outline_rounded
                            : Icons.two_wheeler_rounded),
                    title: 'Belum ada pesanan di daftar ini',
                    subtitle: _filter == 'active'
                        ? 'Pesanan baru yang siap dikirim dari kasir akan muncul otomatis di sini.'
                        : 'Daftar antaran untuk kategori ini sedang kosong.',
                    color: _filter == 'void'
                        ? NfColors.danger
                        : StaffTabMood.antaran.accent,
                  )
                : Column(
                    key: ValueKey('list_$_filter'),
                    children: [
                      for (var i = 0; i < list.length; i++) ...[
                        NfStaggeredEntrance(
                          index: i,
                          child: _buildOrderCard(context, list[i], vm, isDark, muted),
                        ),
                      ],
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildOrderCard(
    BuildContext context,
    CourierOrder ord,
    StaffViewModel vm,
    bool isDark,
    Color muted,
  ) {
    final badgeColor = ord.isCancelledOrVoid
        ? NfColors.danger
        : (ord.isUnpaidCod ? const Color(0xFFD97706) : const Color(0xFF15803D));
    return Container(
      margin: const EdgeInsets.only(bottom: 11),
      child: NfPressScale(
        onTap: () {
          CourierOrderDetailPage.open(context, orderId: ord.id, vm: vm);
        },
        child: StaffCard(
          padding: const EdgeInsets.all(14),
          borderColor: ord.isCancelledOrVoid
              ? NfColors.danger.withValues(alpha: 0.35)
              : (ord.isOnDelivery
                  ? const Color(0xFF0284C7).withValues(alpha: 0.45)
                  : StaffTabMood.antaran.accent.withValues(alpha: 0.14)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  StaffSquircleIcon(
                    icon: ord.isParcel
                        ? Icons.card_giftcard_rounded
                        : Icons.local_shipping_rounded,
                    color: ord.isCancelledOrVoid
                        ? NfColors.danger
                        : (ord.isOnDelivery
                            ? NfColors.sky
                            : StaffTabMood.antaran.accent),
                    size: 34,
                    iconSize: 17,
                    radius: 10,
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            if (ord.isParcel) ...[
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 1.5,
                                ),
                                decoration: BoxDecoration(
                                  color: NfColors.sky.withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: const Text(
                                  'PO PARSEL',
                                  style: TextStyle(
                                    fontSize: 9,
                                    fontWeight: FontWeight.w900,
                                    color: NfColors.sky,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 5),
                            ],
                            Flexible(
                              child: Text(
                                '#${ord.orderCode}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ),
                          ],
                        ),
                        Text(
                          ord.orderStatus,
                          style: TextStyle(
                            fontSize: 10.6,
                            fontWeight: FontWeight.w800,
                            color: ord.isCancelledOrVoid
                                ? NfColors.danger
                                : StaffTabMood.antaran.accent,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                    decoration: BoxDecoration(
                      color: badgeColor.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Text(
                      ord.isCancelledOrVoid
                          ? 'BATAL'
                          : (ord.isUnpaidCod ? 'TAGIH COD' : 'LUNAS'),
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w900,
                        color: badgeColor,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                ord.customerName +
                    (ord.institution.isNotEmpty ? ' • ${ord.institution}' : ''),
                style: const TextStyle(
                  fontSize: 14.2,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                ord.destinations.isNotEmpty
                    ? '${ord.destinations.first.address}${ord.destinations.length > 1 ? ' (+${ord.destinations.length - 1} alamat lain)' : ''}'
                    : (ord.address.isNotEmpty
                        ? ord.address
                        : 'Alamat belum tercantum'),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11.8, color: muted),
              ),
              if (ord.items.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  '${formatOrderItemQty(ord.items.first.qty, ord.items.first.unit)} ${ord.items.first.name}${ord.items.length > 1 ? ' +${ord.items.length - 1} item' : ''}',
                  style: TextStyle(
                    fontSize: 11.2,
                    color: muted,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: NfRollingPrice(
                      amount: ord.grandTotal,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                  if (ord.isReadyForPickup)
                    SizedBox(
                      width: 140,
                      child: StaffGradientButton(
                        label: 'Mulai Antar',
                        icon: Icons.two_wheeler_rounded,
                        colors: const [Color(0xFF7C3AED), Color(0xFF5B21B6)],
                        height: 38,
                        loading: _startingId == ord.id,
                        onTap: () async {
                          setState(() => _startingId = ord.id);
                          try {
                            await vm.startDelivery(ord);
                            if (context.mounted) {
                              NfToast.show(
                                context,
                                'Antaran #${ord.orderCode} dimulai!',
                                isSuccess: true,
                              );
                              await CourierOrderDetailPage.open(
                                context,
                                orderId: ord.id,
                                vm: vm,
                              );
                            }
                          } catch (e) {
                            if (context.mounted) {
                              NfToast.show(context, '$e', isError: true);
                            }
                          } finally {
                            if (mounted) setState(() => _startingId = null);
                          }
                        },
                      ),
                    )
                  else
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: StaffTabMood.antaran.accent
                            .withValues(alpha: isDark ? 0.20 : 0.10),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'Buka Peta',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              color: isDark
                                  ? StaffTabMood.antaran.accentDark
                                  : StaffTabMood.antaran.accent,
                            ),
                          ),
                          const SizedBox(width: 2),
                          Icon(
                            Icons.chevron_right_rounded,
                            size: 16,
                            color: isDark
                                ? StaffTabMood.antaran.accentDark
                                : StaffTabMood.antaran.accent,
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
