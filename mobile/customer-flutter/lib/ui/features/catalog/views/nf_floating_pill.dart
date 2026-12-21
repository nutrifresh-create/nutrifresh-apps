import 'package:flutter/material.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/utils/qris_engine.dart';
import '../../../../core/widgets/nf_animations.dart';
import '../../../../domain/models/store_models.dart';

/// Pil mengambang dinamis persis alur `web/index.html`:
/// - Saat ada barang di keranjang → menampilkan **Keranjang Belanja Pill** hijau/mood dengan jumlah item, progress gratis ongkir, & subtotal.
/// - Saat ada pesanan aktif (ditimbang, siap bayar, diantar, siap diambil, dst.) → berubah halus menjadi **Live Order Pill** gelap dengan titik hijau berdenyut & tombol **Pantau →**.
/// - Bila keranjang terisi **sekaligus** ada pesanan aktif, keduanya bertumpuk lembut (order pill ringkas di atas cart pill) tanpa menutupi dock.
class NfFloatingStatusPill extends StatelessWidget {
  const NfFloatingStatusPill({
    super.key,
    required this.cartItemCount,
    required this.cartSubtotal,
    required this.freeShippingMinOrder,
    required this.activeOrders,
    required this.accentColor,
    required this.onTapCart,
    required this.onTapOrders,
  });

  final int cartItemCount;
  final int cartSubtotal;
  final int freeShippingMinOrder;
  final List<OnlineOrderSummary> activeOrders;
  final Color accentColor;
  final VoidCallback onTapCart;
  final VoidCallback onTapOrders;

  @override
  Widget build(BuildContext context) {
    final hasCart = cartItemCount > 0;
    final hasActive = activeOrders.isNotEmpty;

    return AnimatedSize(
      duration: NfMotion.d(const Duration(milliseconds: 340)),
      curve: NfMotion.glide,
      alignment: Alignment.bottomCenter,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AnimatedSwitcher(
            duration: NfMotion.d(const Duration(milliseconds: 360)),
            switchInCurve: NfMotion.spring,
            switchOutCurve: NfMotion.exit,
            transitionBuilder: (child, anim) => FadeTransition(
              opacity: anim,
              child: SlideTransition(
                position: Tween<Offset>(
                  begin: const Offset(0, 0.35),
                  end: Offset.zero,
                ).animate(anim),
                child: ScaleTransition(
                  scale: Tween<double>(begin: 0.94, end: 1.0).animate(anim),
                  child: child,
                ),
              ),
            ),
            child: hasActive
                ? Padding(
                    key: ValueKey(
                      'ord_${activeOrders.first.orderCode}_${activeOrders.first.status}_${activeOrders.length}',
                    ),
                    padding: EdgeInsets.only(bottom: hasCart ? 8 : 0),
                    child: _LiveOrderPill(
                      orders: activeOrders,
                      compact: hasCart,
                      onTap: onTapOrders,
                    ),
                  )
                : const SizedBox.shrink(key: ValueKey('ord_none')),
          ),
          AnimatedSwitcher(
            duration: NfMotion.d(const Duration(milliseconds: 360)),
            switchInCurve: NfMotion.spring,
            switchOutCurve: NfMotion.exit,
            transitionBuilder: (child, anim) => FadeTransition(
              opacity: anim,
              child: SlideTransition(
                position: Tween<Offset>(
                  begin: const Offset(0, 0.45),
                  end: Offset.zero,
                ).animate(anim),
                child: ScaleTransition(
                  scale: Tween<double>(begin: 0.92, end: 1.0).animate(anim),
                  child: child,
                ),
              ),
            ),
            child: hasCart
                ? _CartPill(
                    key: const ValueKey('cart_visible'),
                    itemCount: cartItemCount,
                    subtotal: cartSubtotal,
                    freeShippingMinOrder: freeShippingMinOrder,
                    accentColor: accentColor,
                    onTap: onTapCart,
                  )
                : const SizedBox.shrink(key: ValueKey('cart_none')),
          ),
        ],
      ),
    );
  }
}

class _CartPill extends StatelessWidget {
  const _CartPill({
    super.key,
    required this.itemCount,
    required this.subtotal,
    required this.freeShippingMinOrder,
    required this.accentColor,
    required this.onTap,
  });

  final int itemCount;
  final int subtotal;
  final int freeShippingMinOrder;
  final Color accentColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final hasFreeShip = freeShippingMinOrder > 0;
    final rem = hasFreeShip ? (freeShippingMinOrder - subtotal) : 0;
    final pct = hasFreeShip
        ? (subtotal / freeShippingMinOrder).clamp(0.0, 1.0)
        : 0.0;
    final subText = !hasFreeShip
        ? 'Ongkir Maxim / Ojol dibayar langsung ke driver'
        : (rem <= 0
            ? 'Gratis ongkir toko aktif!'
            : 'Tambah ${formatRupiah(rem)} untuk gratis ongkir');

    final gradStart = Color.lerp(accentColor, NfColors.obsidian, 0.34)!;
    final gradEnd = accentColor;

    return NfPressScale(
      scale: 0.975,
      onTap: onTap,
      child: AnimatedContainer(
        duration: NfMotion.medium,
        curve: NfMotion.glide,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.centerLeft,
            end: Alignment.centerRight,
            colors: [gradStart, gradEnd],
          ),
          borderRadius: BorderRadius.circular(99),
          border: Border.all(
            color: Colors.white.withValues(alpha: 0.28),
            width: 1,
          ),
          boxShadow: [
            BoxShadow(
              color: gradStart.withValues(alpha: 0.34),
              blurRadius: 20,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Row(
          children: [
            TweenAnimationBuilder<double>(
              key: ValueKey('cnt_$itemCount'),
              tween: Tween(begin: 1.24, end: 1.0),
              duration: const Duration(milliseconds: 280),
              curve: NfMotion.spring,
              builder: (_, sc, child) => Transform.scale(scale: sc, child: child),
              child: Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(11),
                ),
                alignment: Alignment.center,
                child: NfRollingText(
                  text: '$itemCount',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w900,
                    color: gradStart,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'Keranjang Belanja',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                      height: 1.15,
                    ),
                  ),
                  const SizedBox(height: 1),
                  Text(
                    subText,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.86),
                      fontSize: 10.2,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (hasFreeShip) ...[
                    const SizedBox(height: 4),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(99),
                      child: Container(
                        height: 3.5,
                        color: Colors.white.withValues(alpha: 0.25),
                        alignment: Alignment.centerLeft,
                        child: AnimatedFractionallySizedBox(
                          duration: NfMotion.medium,
                          curve: NfMotion.glide,
                          widthFactor: pct,
                          child: Container(
                            decoration: BoxDecoration(
                              color: const Color(0xFFFDE047),
                              borderRadius: BorderRadius.circular(99),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 10),
            NfRollingPrice(
              amount: subtotal,
              style: const TextStyle(
                color: Color(0xFFFDE047),
                fontSize: 13.5,
                fontWeight: FontWeight.w900,
              ),
            ),
            const SizedBox(width: 2),
            const Icon(
              Icons.chevron_right_rounded,
              color: Colors.white,
              size: 18,
            ),
          ],
        ),
      ),
    );
  }
}

class _LiveOrderPill extends StatelessWidget {
  const _LiveOrderPill({
    required this.orders,
    required this.compact,
    required this.onTap,
  });

  final List<OnlineOrderSummary> orders;
  final bool compact;
  final VoidCallback onTap;

  static (String, IconData, Color) _statusMeta(OnlineOrderSummary ord) {
    final s = ord.status.toLowerCase();
    if (s.contains('sedang ditimbang')) {
      return ('Sedang ditimbang toko', Icons.scale_rounded, const Color(0xFFFDE047));
    }
    if (s.contains('timbang')) {
      return ('Menunggu ditimbang toko', Icons.hourglass_top_rounded, const Color(0xFFA3E635));
    }
    if (s.contains('verifikasi')) {
      return ('Menunggu verifikasi bayar', Icons.verified_outlined, const Color(0xFF38BDF8));
    }
    if (s.contains('pembayaran') || s.contains('konfirmasi')) {
      return ('Total final siap — bayar sekarang', Icons.qr_code_2_rounded, const Color(0xFFFBBF24));
    }
    if (s.contains('diantar')) {
      return ('Sedang diantar ke lokasi Anda', Icons.delivery_dining_rounded, const Color(0xFF4ADE80));
    }
    if (s.contains('siap diambil')) {
      return ('Siap diambil di gerai', Icons.shopping_bag_rounded, const Color(0xFF4ADE80));
    }
    if (s.contains('siap kirim') || s.contains('disetujui')) {
      return ('Sedang disiapkan toko', Icons.inventory_2_rounded, const Color(0xFFA3E635));
    }
    return (ord.status, Icons.receipt_long_rounded, const Color(0xFFA3E635));
  }

  @override
  Widget build(BuildContext context) {
    final top = orders.first;
    final (label, icon, dotColor) = _statusMeta(top);
    final title = orders.length > 1
        ? '${orders.length} Pesanan Aktif • #${top.orderCode}'
        : 'Pesanan #${top.orderCode}';

    return NfPressScale(
      scale: 0.975,
      onTap: onTap,
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: 13,
          vertical: compact ? 8 : 10,
        ),
        decoration: BoxDecoration(
          color: const Color(0xFF0F172A).withValues(alpha: 0.93),
          borderRadius: BorderRadius.circular(99),
          border: Border.all(
            color: dotColor.withValues(alpha: 0.55),
            width: 1.1,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.28),
              blurRadius: 18,
              offset: const Offset(0, 7),
            ),
          ],
        ),
        child: Row(
          children: [
            _PulsingStatusDot(color: dotColor),
            const SizedBox(width: 9),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: dotColor,
                      fontSize: compact ? 11.2 : 12.0,
                      fontWeight: FontWeight.w800,
                      height: 1.15,
                    ),
                  ),
                  const SizedBox(height: 1),
                  Row(
                    children: [
                      Icon(
                        icon,
                        size: 11.5,
                        color: Colors.white.withValues(alpha: 0.85),
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          '$label • ${formatRupiah(top.grandTotal)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.90),
                            fontSize: 10.6,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: dotColor,
                borderRadius: BorderRadius.circular(99),
              ),
              child: const Text(
                'Pantau →',
                style: TextStyle(
                  color: Color(0xFF0F172A),
                  fontSize: 10.2,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PulsingStatusDot extends StatefulWidget {
  const _PulsingStatusDot({required this.color});
  final Color color;

  @override
  State<_PulsingStatusDot> createState() => _PulsingStatusDotState();
}

class _PulsingStatusDotState extends State<_PulsingStatusDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    );
    if (!NfMotion.reducedMotion) {
      _ctrl.repeat();
    }
  }

  @override
  void didUpdateWidget(covariant _PulsingStatusDot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (NfMotion.reducedMotion && _ctrl.isAnimating) {
      _ctrl.stop();
      _ctrl.value = 0.0;
    } else if (!NfMotion.reducedMotion && !_ctrl.isAnimating) {
      _ctrl.repeat();
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 14,
      height: 14,
      child: AnimatedBuilder(
        animation: _ctrl,
        builder: (_, __) {
          final t = _ctrl.value;
          return Stack(
            alignment: Alignment.center,
            children: [
              Transform.scale(
                scale: 0.9 + (t * 1.15),
                child: Container(
                  width: 9,
                  height: 9,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: widget.color.withValues(alpha: (1 - t) * 0.65),
                  ),
                ),
              ),
              Container(
                width: 8.5,
                height: 8.5,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: widget.color,
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
