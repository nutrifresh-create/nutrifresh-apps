import 'package:flutter/material.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../domain/models/store_models.dart';
import '../view_models/shop_view_model.dart';

/// Inbox riwayat notifikasi ala Kotak Masuk modern:
/// - Otomatis menandai semua notifikasi sebagai **dibaca** begitu inbox dibuka.
/// - Ikon bulat berwarna sesuai jenis (promo oranye, kurir biru langit, selesai hijau cerah,
///   menunggu bayar/timbang kuning emas, dibatalkan merah koral, chat teal).
class NotificationInboxSheet extends StatefulWidget {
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

  @override
  State<NotificationInboxSheet> createState() => _NotificationInboxSheetState();
}

class _NotificationInboxSheetState extends State<NotificationInboxSheet> {
  late final Set<String> _freshUnreadIds;

  @override
  void initState() {
    super.initState();
    // Simpan ID yang baru saja masuk agar tetap diberi highlight "Baru" selama sesi buka ini,
    // lalu langsung tandai dibaca di ViewModel agar badge lonceng otomatis hilang!
    _freshUnreadIds = widget.shopVm.notifications
        .where((n) => !n.read)
        .map((n) => n.id)
        .toSet();
    if (_freshUnreadIds.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.shopVm.markAllNotificationsRead();
      });
    }
  }

  String _fmtShortTime(String iso) {
    final dt = DateTime.tryParse(iso)?.toLocal();
    if (dt == null) return NfTime.formatDateTime(iso);
    final now = DateTime.now();
    if (dt.year == now.year && dt.month == now.month && dt.day == now.day) {
      return '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
    }
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'Mei',
      'Jun',
      'Jul',
      'Agu',
      'Sep',
      'Okt',
      'Nov',
      'Des',
    ];
    return '${dt.day} ${months[(dt.month - 1).clamp(0, 11)]}';
  }

  ({IconData icon, Color fg, Color bgLight, Color bgDark, String tag})
      _visualFor(AppNotificationItem n) {
    final low = '${n.title} ${n.body}'.toLowerCase();
    if (n.type == 'promo' ||
        low.contains('promo') ||
        low.contains('obral') ||
        low.contains('diskon') ||
        low.contains('voucher')) {
      return (
        icon: Icons.local_offer_rounded,
        fg: NfColors.coral,
        bgLight: const Color(0xFFE0F2FE),
        bgDark: const Color(0xFF172C3D),
        tag: 'Promo',
      );
    }
    if (low.contains('batal') || low.contains('void') || low.contains('❌')) {
      return (
        icon: Icons.cancel_rounded,
        fg: const Color(0xFFDC2626),
        bgLight: const Color(0xFFFEE2E2),
        bgDark: const Color(0xFF3A1616),
        tag: 'Dibatalkan',
      );
    }
    if (low.contains('kurir') ||
        low.contains('diantar') ||
        low.contains('menuju') ||
        low.contains('🛵')) {
      return (
        icon: Icons.delivery_dining_rounded,
        fg: NfColors.sky,
        bgLight: const Color(0xFFE0F2FE),
        bgDark: const Color(0xFF102A3A),
        tag: 'Pengiriman',
      );
    }
    if (low.contains('selesai') ||
        low.contains('siap') ||
        low.contains('berhasil') ||
        low.contains('dikemas') ||
        low.contains('📦')) {
      return (
        icon: Icons.check_circle_rounded,
        fg: NfColors.emerald,
        bgLight: const Color(0xFFDCFCE7),
        bgDark: const Color(0xFF103020),
        tag: 'Siap',
      );
    }
    if (low.contains('bayar') ||
        low.contains('timbang') ||
        low.contains('qris') ||
        low.contains('transfer') ||
        low.contains('verifikasi')) {
      return (
        icon: Icons.payments_rounded,
        fg: NfColors.amber,
        bgLight: const Color(0xFFFEF3C7),
        bgDark: const Color(0xFF36270B),
        tag: 'Pembayaran',
      );
    }
    if (low.contains('chat') || low.contains('pesan dari') || low.contains('💬')) {
      return (
        icon: Icons.chat_bubble_rounded,
        fg: const Color(0xFF0D9488),
        bgLight: const Color(0xFFCCFBF1),
        bgDark: const Color(0xFF0E2F2D),
        tag: 'Chat',
      );
    }
    if (low.contains('poin') || low.contains('ulasan') || low.contains('bintang')) {
      return (
        icon: Icons.star_rounded,
        fg: const Color(0xFFCA8A04),
        bgLight: const Color(0xFFFEF9C3),
        bgDark: const Color(0xFF342B0B),
        tag: 'Poin',
      );
    }
    return (
      icon: Icons.notifications_active_rounded,
      fg: NfColors.emerald,
      bgLight: const Color(0xFFECFDF5),
      bgDark: const Color(0xFF102B20),
      tag: 'Info',
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final sheetBg = isDark ? NfColors.surfaceDark : Colors.white;
    final accent = isDark ? NfColors.mint : NfColors.emerald;
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;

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
          initialChildSize: 0.76,
          minChildSize: 0.45,
          maxChildSize: 0.94,
          builder: (context, scrollCtrl) => ListenableBuilder(
            listenable: widget.shopVm,
            builder: (context, _) {
              final list = widget.shopVm.notifications;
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
                    padding: const EdgeInsets.fromLTRB(20, 12, 12, 10),
                    child: Row(
                      children: [
                        Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            color: isDark
                                ? const Color(0xFF143326)
                                : const Color(0xFFDCFCE7),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            Icons.notifications_rounded,
                            color: accent,
                            size: 18,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                'Kotak Masuk',
                                style: Theme.of(context).textTheme.titleLarge,
                              ),
                              if (_freshUnreadIds.isNotEmpty)
                                Text(
                                  '${_freshUnreadIds.length} notifikasi baru ditandai terbaca',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: accent,
                                  ),
                                ),
                            ],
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
                                    Container(
                                      width: 68,
                                      height: 68,
                                      decoration: BoxDecoration(
                                        color: isDark
                                            ? NfColors.elevatedDark
                                            : const Color(0xFFECFDF5),
                                        shape: BoxShape.circle,
                                      ),
                                      child: Icon(
                                        Icons.notifications_none_rounded,
                                        size: 36,
                                        color: accent,
                                      ),
                                    ),
                                    const SizedBox(height: 12),
                                    const Text(
                                      'Belum ada notifikasi',
                                      style: TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      'Update timbangan buah, kurir berangkat, chat kasir, & promo spesial akan tampil di sini.',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        fontSize: 12.2,
                                        color: muted,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            )
                          : ListView.separated(
                              controller: scrollCtrl,
                              physics: const BouncingScrollPhysics(),
                              padding: const EdgeInsets.fromLTRB(0, 6, 0, 22),
                              itemCount: list.length + 1,
                              separatorBuilder: (_, idx) => idx < list.length - 1
                                  ? Divider(
                                      height: 1,
                                      indent: 74,
                                      endIndent: 18,
                                      color: isDark
                                          ? NfColors.hairlineDark
                                          : const Color(0xFFEFF2F0),
                                    )
                                  : const SizedBox.shrink(),
                              itemBuilder: (_, i) {
                                if (i == list.length) {
                                  return Padding(
                                    padding: const EdgeInsets.only(top: 12),
                                    child: Center(
                                      child: TextButton.icon(
                                        onPressed: () {
                                          NfMotion.tap();
                                          widget.shopVm.clearNotifications();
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
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                    ),
                                  );
                                }
                                final n = list[i];
                                final vis = _visualFor(n);
                                final isFresh = _freshUnreadIds.contains(n.id);
                                return Material(
                                  color: isFresh
                                      ? vis.fg.withValues(
                                          alpha: isDark ? 0.12 : 0.05,
                                        )
                                      : Colors.transparent,
                                  child: InkWell(
                                    onTap: () {
                                      NfMotion.tap();
                                      widget.shopVm.markNotificationRead(n.id);
                                      if (n.refCode.isNotEmpty &&
                                          widget.onTapOrder != null) {
                                        Navigator.of(context).pop();
                                        widget.onTapOrder!(n.refCode);
                                      }
                                    },
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 18,
                                        vertical: 13,
                                      ),
                                      child: Row(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Container(
                                            width: 44,
                                            height: 44,
                                            decoration: BoxDecoration(
                                              color: isDark
                                                  ? vis.bgDark
                                                  : vis.bgLight,
                                              shape: BoxShape.circle,
                                            ),
                                            child: Icon(
                                              vis.icon,
                                              size: 22,
                                              color: vis.fg,
                                            ),
                                          ),
                                          const SizedBox(width: 13),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Row(
                                                  crossAxisAlignment:
                                                      CrossAxisAlignment.start,
                                                  children: [
                                                    Expanded(
                                                      child: Text(
                                                        n.title,
                                                        maxLines: 2,
                                                        overflow: TextOverflow
                                                            .ellipsis,
                                                        style: TextStyle(
                                                          fontSize: 13.5,
                                                          fontWeight: isFresh
                                                              ? FontWeight.w800
                                                              : FontWeight.w700,
                                                          height: 1.25,
                                                        ),
                                                      ),
                                                    ),
                                                    const SizedBox(width: 8),
                                                    Text(
                                                      _fmtShortTime(n.createdAt),
                                                      style: TextStyle(
                                                        fontSize: 11,
                                                        fontWeight:
                                                            FontWeight.w600,
                                                        color: muted,
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                                const SizedBox(height: 4),
                                                Row(
                                                  crossAxisAlignment:
                                                      CrossAxisAlignment.end,
                                                  children: [
                                                    Expanded(
                                                      child: Text(
                                                        n.body,
                                                        maxLines: 3,
                                                        overflow: TextOverflow
                                                            .ellipsis,
                                                        style: TextStyle(
                                                          fontSize: 12.2,
                                                          height: 1.36,
                                                          color: muted,
                                                        ),
                                                      ),
                                                    ),
                                                    if (isFresh) ...[
                                                      const SizedBox(width: 8),
                                                      Container(
                                                        padding:
                                                            const EdgeInsets
                                                                .symmetric(
                                                          horizontal: 7,
                                                          vertical: 2,
                                                        ),
                                                        decoration:
                                                            BoxDecoration(
                                                          color: NfColors
                                                              .emerald,
                                                          borderRadius:
                                                              BorderRadius
                                                                  .circular(99),
                                                        ),
                                                        child: const Text(
                                                          'Baru',
                                                          style: TextStyle(
                                                            color: Colors.white,
                                                            fontSize: 9.5,
                                                            fontWeight:
                                                                FontWeight.w800,
                                                          ),
                                                        ),
                                                      ),
                                                    ],
                                                  ],
                                                ),
                                              ],
                                            ),
                                          ),
                                        ],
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
