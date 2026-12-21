import 'package:flutter/material.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../view_models/shop_view_model.dart';

/// Inbox riwayat notifikasi di dalam aplikasi (update status pesanan, promo broadcast, & info toko).
class NotificationInboxSheet extends StatelessWidget {
  const NotificationInboxSheet({
    super.key,
    required this.shopVm,
    this.onTapOrder,
  });

  final ShopViewModel shopVm;
  final ValueChanged<String>? onTapOrder;

  static Future<void> show(
    BuildContext context, {
    required ShopViewModel shopVm,
    ValueChanged<String>? onTapOrder,
  }) {
    return NfMotion.showSmoothSheet<void>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.45),
      builder: (_) => NotificationInboxSheet(
        shopVm: shopVm,
        onTapOrder: onTapOrder,
      ),
    );
  }

  String _fmtTime(String iso) => NfTime.formatDateTime(iso);

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final sheetBg = isDark ? NfColors.surfaceDark : Colors.white;
    final cardBg = isDark ? NfColors.elevatedDark : NfColors.ivory;
    final accent = isDark ? NfColors.mint : NfColors.forest;

    return Padding(
      padding: EdgeInsets.only(
        top: 28,
        bottom: MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Container(
        decoration: BoxDecoration(
          color: sheetBg,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        ),
        child: DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.72,
          minChildSize: 0.45,
          maxChildSize: 0.92,
          builder: (context, scrollCtrl) => ListenableBuilder(
            listenable: shopVm,
            builder: (context, _) {
              final list = shopVm.notifications;
              final unread = shopVm.unreadNotificationCount;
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
                    padding: const EdgeInsets.fromLTRB(18, 10, 10, 8),
                    child: Row(
                      children: [
                        Icon(Icons.notifications_rounded, color: accent),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            unread > 0
                                ? 'Notifikasi ($unread baru)'
                                : 'Notifikasi',
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                        ),
                        if (unread > 0)
                          TextButton(
                            onPressed: () {
                              NfMotion.tap();
                              shopVm.markAllNotificationsRead();
                            },
                            child: const Text(
                              'Baca semua',
                              style: TextStyle(fontSize: 12),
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
                    child: SafeArea(
                      top: false,
                      child: list.isEmpty
                          ? ListView(
                              controller: scrollCtrl,
                              physics: const AlwaysScrollableScrollPhysics(
                                parent: BouncingScrollPhysics(),
                              ),
                              padding: const EdgeInsets.fromLTRB(28, 72, 28, 28),
                              children: [
                                Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.notifications_none_rounded,
                                      size: 52,
                                      color: accent.withValues(alpha: 0.45),
                                    ),
                                    const SizedBox(height: 10),
                                    const Text(
                                      'Belum ada notifikasi',
                                      style: TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      'Info perubahan status pesanan, buah selesai ditimbang, kurir berangkat, & promo toko akan tampil di sini.',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        fontSize: 12.2,
                                        color: isDark
                                            ? NfColors.mutedDark
                                            : NfColors.mutedLight,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            )
                          : ListView.builder(
                              controller: scrollCtrl,
                              physics: const BouncingScrollPhysics(),
                              padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
                              itemCount: list.length + 1,
                            itemBuilder: (_, i) {
                              if (i == list.length) {
                                return Center(
                                  child: TextButton.icon(
                                    onPressed: () {
                                      NfMotion.tap();
                                      shopVm.clearNotifications();
                                    },
                                    icon: const Icon(
                                      Icons.delete_sweep_outlined,
                                      size: 16,
                                      color: NfColors.danger,
                                    ),
                                    label: const Text(
                                      'Bersihkan Riwayat',
                                      style: TextStyle(
                                        color: NfColors.danger,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ),
                                );
                              }
                              final n = list[i];
                              final icon = n.type == 'promo'
                                  ? Icons.campaign_rounded
                                  : Icons.receipt_long_rounded;
                              final tint = n.type == 'promo'
                                  ? NfColors.amber
                                  : NfColors.forest;
                              return Padding(
                                padding: const EdgeInsets.only(bottom: 9),
                                child: Material(
                                  color: n.read
                                      ? cardBg
                                      : tint.withValues(
                                          alpha: isDark ? 0.24 : 0.08,
                                        ),
                                  borderRadius: BorderRadius.circular(18),
                                  child: InkWell(
                                    borderRadius: BorderRadius.circular(18),
                                    onTap: () {
                                      NfMotion.tap();
                                      shopVm.markNotificationRead(n.id);
                                      if (n.refCode.isNotEmpty &&
                                          onTapOrder != null) {
                                        Navigator.of(context).pop();
                                        onTapOrder!(n.refCode);
                                      }
                                    },
                                    child: Container(
                                      padding: const EdgeInsets.all(13),
                                      decoration: BoxDecoration(
                                        borderRadius: BorderRadius.circular(18),
                                        border: Border.all(
                                          color: n.read
                                              ? (isDark
                                                  ? NfColors.hairlineDark
                                                  : NfColors.hairlineLight)
                                              : tint.withValues(alpha: 0.36),
                                        ),
                                      ),
                                      child: Row(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Container(
                                            width: 36,
                                            height: 36,
                                            decoration: BoxDecoration(
                                              color: tint.withValues(alpha: 0.14),
                                              borderRadius:
                                                  BorderRadius.circular(12),
                                            ),
                                            child: Icon(
                                              icon,
                                              size: 19,
                                              color: isDark ? NfColors.mint : tint,
                                            ),
                                          ),
                                          const SizedBox(width: 11),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Row(
                                                  children: [
                                                    Expanded(
                                                      child: Text(
                                                        n.title,
                                                        style: TextStyle(
                                                          fontSize: 13,
                                                          fontWeight: n.read
                                                              ? FontWeight.w700
                                                              : FontWeight.w800,
                                                        ),
                                                      ),
                                                    ),
                                                    if (!n.read)
                                                      Container(
                                                        width: 7,
                                                        height: 7,
                                                        decoration:
                                                            const BoxDecoration(
                                                          color: NfColors.danger,
                                                          shape: BoxShape.circle,
                                                        ),
                                                      ),
                                                  ],
                                                ),
                                                const SizedBox(height: 3),
                                                Text(
                                                  n.body,
                                                  style: TextStyle(
                                                    fontSize: 12,
                                                    height: 1.35,
                                                    color: isDark
                                                        ? NfColors.mutedDark
                                                        : NfColors.mutedLight,
                                                  ),
                                                ),
                                                const SizedBox(height: 4),
                                                Text(
                                                  _fmtTime(n.createdAt),
                                                  style: TextStyle(
                                                    fontSize: 10.5,
                                                    color: isDark
                                                        ? NfColors.mutedDark
                                                        : NfColors.mutedLight,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
