import 'dart:async';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/services/app_update_service.dart';
import '../../../../core/services/nf_permission_helper.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/utils/qris_engine.dart';
import '../../../../core/widgets/nf_animations.dart';
import '../../../../core/widgets/nf_fruit_image.dart';
import '../../../../core/widgets/nf_fruit_loader.dart';
import '../../../../core/widgets/nf_glass.dart';
import '../../../../core/widgets/nf_pull_refresh.dart';
import '../../../../core/widgets/nf_wave_painter.dart';
import '../../../../data/services/push_notification_service.dart';
import '../../../../domain/models/member_account.dart';
import '../../../../domain/models/store_models.dart';
import '../../auth/view_models/auth_view_model.dart';
import '../../auth/views/auth_shell_view.dart';
import '../view_models/shop_view_model.dart';
import 'address_book_sheet.dart';
import 'app_update_dialog.dart';
import 'branch_picker_sheet.dart';
import 'cart_checkout_sheet.dart';
import 'member_portal_view.dart';
import 'nf_floating_pill.dart';
import 'notification_inbox_sheet.dart';
import 'order_detail_page.dart';
import 'order_payment_sheet.dart';
import 'parcel_order_view.dart';
import 'product_detail_page.dart';
import 'receipt_sheet.dart';
import 'settings_sheet.dart';

/// Aplikasi Belanja Pelanggan v1.3:
/// - **Full-bleed modern promo banner** mengalir dari tepi atas layar tanpa kotak sempit (auto-slide 6 dtk).
/// - **Mood warna adaptif otomatis** berubah halus tiap 7 detik saat di `Semua` (terkunci saat kategori dipilih).
/// - **Search bar sticky** yang otomatis menggulir katalog ke atas saat disentuh/diketik.
/// - **Tab `Parsel` (Pesan Parsel PO)** menggantikan tab `Kategori`.
/// - **Border kartu terpilih crisp** di atas foto (`foregroundDecoration`).
/// - **Sinkronisasi alamat tersimpan web** lewat `sessionToken` member + peta interaktif.
class ShopShellView extends StatefulWidget {
  const ShopShellView({
    super.key,
    required this.authViewModel,
    required this.shopViewModel,
    required this.onLogoutToAuth,
    required this.onToggleTheme,
  });

  final AuthViewModel authViewModel;
  final ShopViewModel shopViewModel;
  final VoidCallback onLogoutToAuth;
  final VoidCallback onToggleTheme;

  @override
  State<ShopShellView> createState() => _ShopShellViewState();
}

class _ShopShellViewState extends State<ShopShellView>
    with WidgetsBindingObserver {
  int _tabIndex = 0;
  int _bannerPage = 0;
  int _ambientMoodIdx = 0;
  String _ordersTab = 'active'; // 'active' | 'done'
  String? _memberTargetSubTab;
  String? _approvingOrderCode;
  bool _scrolledPastHero = false;
  bool _navigatingProduct = false;

  final _searchCtrl = TextEditingController();
  final _searchFocus = FocusNode();
  final _homeScrollCtrl = ScrollController();
  final ValueNotifier<double> _homeScrollOffset = ValueNotifier<double>(0.0);
  final ValueNotifier<String> _obralCountdown = ValueNotifier<String>('');
  final _bannerCtrl = PageController(viewportFraction: 1.0);
  final _parcelWizardCtrl = ParcelWizardController();

  Timer? _moodTimer;
  Timer? _bannerTimer;
  Timer? _pollTimer;
  Timer? _countdownTimer;
  Timer? _autoUpdateTimer;
  Timer? _notifPromptTimer;
  bool _autoUpdateChecked = false;
  bool _notifGranted = true;
  int _lastBannerAutoplaySec = 5;
  String _lastSyncedPushKey = '';
  String _lastLiveOrderSig = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _searchFocus.addListener(_handleSearchFocus);
    _homeScrollCtrl.addListener(_handleHomeScroll);
    widget.authViewModel.addListener(_handleAuthChanged);
    widget.shopViewModel.addListener(_handleShopChangedForLiveOrder);
    _updateObralCountdown();
    _bootData();
    _startAmbientTimers();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _askNotifOnce();
      _applyInitialWebDeepLink();
    });
    _autoUpdateTimer = Timer(
      const Duration(milliseconds: 2200),
      _checkAutoAppUpdate,
    );
  }

  Future<void> _applyInitialWebDeepLink() async {
    if (!kIsWeb || !mounted) return;
    final qp = Uri.base.queryParameters;
    final resi = (qp['resi'] ?? '').trim();
    final token = (qp['k'] ?? '').trim();
    if (resi.isNotEmpty && token.isNotEmpty) {
      await Future<void>.delayed(const Duration(milliseconds: 350));
      if (!mounted) return;
      final stub = OnlineOrderSummary(
        orderId: resi,
        orderCode: resi,
        receiptToken: token,
        status: 'Lunas',
        total: 0,
        paymentMethod: '',
        deliveryMode: '',
        createdAt: '',
      );
      await DigitalReceiptSheet.show(
        context,
        order: stub,
        settings: widget.shopViewModel.settings,
        shopVm: widget.shopViewModel,
      );
      return;
    }
    if (qp['order'] == 'parsel' || Uri.base.fragment == 'parsel') {
      if (mounted) setState(() => _tabIndex = 1);
      return;
    }
    if (qp['member'] == '1') {
      if (mounted) setState(() => _tabIndex = 3);
      return;
    }
    final rawCat = (qp['cat'] ?? '').trim().toLowerCase();
    if (rawCat.isNotEmpty) {
      const alias = <String, String>{
        'semua': 'all',
        'all': 'all',
        'obral': 'promo',
        'promo': 'promo',
        'durian': 'durian',
        'duren': 'durian',
        'lokal': 'lokal',
        'buah lokal': 'lokal',
        'impor': 'impor',
        'buah impor': 'impor',
        'jus': 'jus',
        'aneka jus': 'jus',
        'potong': 'potong',
        'buah potong': 'potong',
        'parsel': 'parsel',
      };
      widget.shopViewModel.selectCategory(alias[rawCat] ?? rawCat);
    }
    final rawCari = (qp['cari'] ?? qp['q'] ?? '').trim();
    if (rawCari.isNotEmpty) {
      _searchCtrl.text = rawCari;
      widget.shopViewModel.setSearchQuery(rawCari);
    }
  }

  Future<void> _checkAutoAppUpdate() async {
    if (_autoUpdateChecked || !mounted) return;
    _autoUpdateChecked = true;
    try {
      final info = await AppUpdateService.instance.checkForUpdate(
        widget.shopViewModel,
      );
      if (!mounted || !info.hasUpdate) return;
      final shouldShow = await AppUpdateService.instance.shouldAutoPrompt(info);
      if (!mounted || !shouldShow) return;
      await NfUpdateDialog.show(context, info: info);
    } catch (_) {}
  }

  void _handleShopChangedForLiveOrder() {
    final active = widget.shopViewModel.orders
        .where((o) => !o.isCancelled && !o.isCompleted)
        .toList(growable: false);
    if (active.isEmpty) {
      if (_lastLiveOrderSig == 'inactive') return;
      _lastLiveOrderSig = 'inactive';
      PushNotificationService.instance.syncLiveOrderState({'active': false});
      return;
    }
    final top = active.first;
    final step = (top.progressStepIndex + 1).clamp(1, 5);
    final itemsSummary = top.itemSummaries.isNotEmpty
        ? top.itemSummaries.take(3).join(', ')
        : 'Pesanan buah segar NutriFresh';
    final totalText = formatRupiah(top.grandTotal);
    final sig =
        '${top.orderId}|${top.orderCode}|${top.status}|$step|$totalText|${top.courierName}';
    if (sig == _lastLiveOrderSig) return;
    _lastLiveOrderSig = sig;
    PushNotificationService.instance.syncLiveOrderState({
      'active': true,
      'orderId': top.orderId.isNotEmpty ? top.orderId : top.orderCode,
      'orderCode': top.orderCode,
      'receiptToken': top.receiptToken,
      'customerName': widget.authViewModel.member?.name ?? 'Pelanggan',
      'status': top.status,
      'step': step,
      'itemsSummary': itemsSummary,
      'totalText': totalText,
      'courierName': top.courierName,
      'deliveryMode': top.deliveryMode,
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      _startAmbientTimers();
      _drainBackgroundInbox();
      _refreshNotifPermissionState();
      widget.shopViewModel.refreshOrders(
        phone: widget.authViewModel.member?.phone ?? '',
        silent: true,
      );
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.hidden) {
      _stopAmbientTimers();
    }
  }

  Future<void> _refreshNotifPermissionState() async {
    if (kIsWeb) return;
    final ok = await NfPermissionHelper.isNotificationGranted();
    if (!mounted) return;
    final turnedOn = !_notifGranted && ok;
    if (_notifGranted != ok) {
      setState(() => _notifGranted = ok);
    }
    if (turnedOn) {
      PushNotificationService.instance.diagnostics.value =
          PushNotificationService.instance.diagnostics.value
              .copyWith(permissionGranted: true, lastError: '');
      final phone = widget.authViewModel.member?.phone.trim() ?? '';
      final email = widget.authViewModel.member?.email.trim() ?? '';
      unawaited(PushNotificationService.instance.syncPhoneToken(
        (tok) => widget.shopViewModel.registerPushDevice(
          token: tok,
          customerPhone: phone,
          userEmail: email,
        ),
        phoneLabel: phone,
      ));
    }
  }

  void _stopAmbientTimers() {
    _moodTimer?.cancel();
    _bannerTimer?.cancel();
    _pollTimer?.cancel();
    _countdownTimer?.cancel();
    _autoUpdateTimer?.cancel();
    _notifPromptTimer?.cancel();
  }

  Future<void> _drainBackgroundInbox() async {
    final items = await PushNotificationService.instance.drainBackgroundInbox();
    if (!mounted || items.isEmpty) return;
    for (final push in items) {
      await widget.shopViewModel.recordIncomingNotification(
        AppNotificationItem(
          id: 'bg_${push.createdAt}_${push.title.hashCode}_${push.body.hashCode}',
          title: push.title,
          body: push.body,
          createdAt: push.createdAt.isNotEmpty
              ? push.createdAt
              : DateTime.now().toIso8601String(),
          type: push.eventType.contains('promo') ? 'promo' : 'order',
          refCode: push.orderCode,
        ),
      );
    }
  }

  void _handleAuthChanged() {
    _syncPushPhoneIfReady();
  }

  void _syncPushPhoneIfReady({bool force = false}) {
    final phone = widget.authViewModel.member?.phone.trim() ?? '';
    final email = widget.authViewModel.member?.email.trim() ?? '';
    final branchId = widget.shopViewModel.activeBranch.id.trim();
    final key = '$phone|$email|$branchId';
    if (!force && key == _lastSyncedPushKey) return;
    if (!PushNotificationService.instance.isReady) return;
    _lastSyncedPushKey = key;
    PushNotificationService.instance.syncPhoneToken(
      (tok) => widget.shopViewModel.registerPushDevice(
        token: tok,
        customerPhone: phone,
        userEmail: email,
      ),
      phoneLabel: phone,
    );
  }

  Future<void> _handlePushTap(NfIncomingPush push) async {
    if (!mounted) return;
    // Pastikan notif background yang baru ditap langsung masuk inbox & otomatis ditandai terbaca!
    await _drainBackgroundInbox();
    if (!mounted) return;
    Navigator.of(context).popUntil((r) => r.isFirst);
    final ref = push.orderCode.trim();
    final up = ref.toUpperCase();
    if (up.startsWith('PROMO:')) {
      unawaited(widget.shopViewModel.markNotificationsReadByType('promo'));
      final act = up.substring(6).toLowerCase();
      if (act == 'obral') {
        _selectTab(0);
        widget.shopViewModel.selectCategory('promo');
      } else if (act == 'parcel') {
        _selectTab(1);
      } else if (act == 'member_rewards') {
        setState(() => _memberTargetSubTab = 'rewards');
        _selectTab(3);
      } else {
        _selectTab(0);
        await widget.shopViewModel.refreshCatalog();
        if (mounted) _maybeShowBroadcastPopup(force: true);
      }
      return;
    }
    if (ref.isNotEmpty) {
      unawaited(widget.shopViewModel.markNotificationsReadByRef(ref));
      final exists = widget.shopViewModel.orders.any(
        (o) =>
            o.orderCode.toLowerCase() == ref.toLowerCase() ||
            o.orderId.toLowerCase() == ref.toLowerCase(),
      );
      if (!exists) {
        await widget.shopViewModel.refreshOrders(
          phone: widget.authViewModel.member?.phone ?? '',
          silent: true,
        );
      }
      if (!mounted) return;
      _openOrderByCode(ref);
      return;
    }
    if (push.eventType.contains('promo')) {
      unawaited(widget.shopViewModel.markNotificationsReadByType('promo'));
      _selectTab(0);
    } else {
      unawaited(widget.shopViewModel.markNotificationsReadByType('order'));
      _selectTab(2);
    }
  }

  /// Inisialisasi push FCM tanpa langsung menembak popup kaku OS, lalu tampilkan
  /// pop-out pre-permission ramah setelah jeda 2,6 detik (dengan cooldown "Nanti Saja" 3 hari).
  Future<void> _askNotifOnce() async {
    if (kIsWeb) return;
    try {
      await _drainBackgroundInbox();
      await PushNotificationService.instance.initializeSafely(
        currentPhone: widget.authViewModel.member?.phone.trim() ?? '',
        requestSystemPermission: false,
        onToken: (tok) {
          final phone = widget.authViewModel.member?.phone.trim() ?? '';
          final email = widget.authViewModel.member?.email.trim() ?? '';
          final branchId = widget.shopViewModel.activeBranch.id.trim();
          _lastSyncedPushKey = '$phone|$email|$branchId';
          return widget.shopViewModel.registerPushDevice(
            token: tok,
            customerPhone: phone,
            userEmail: email,
          );
        },
        onForegroundMessage: (push) async {
          if (!mounted) return;
          widget.shopViewModel.recordIncomingNotification(
            AppNotificationItem(
              id: 'fcm_${DateTime.now().millisecondsSinceEpoch}',
              title: push.title,
              body: push.body,
              createdAt: DateTime.now().toIso8601String(),
              type: push.eventType.contains('promo') ? 'promo' : 'order',
              refCode: push.orderCode,
            ),
          );
          if (push.orderCode.isNotEmpty &&
              !push.orderCode.toUpperCase().startsWith('PROMO:')) {
            widget.shopViewModel.refreshOrders(
              phone: widget.authViewModel.member?.phone ?? '',
              silent: true,
            );
          }
          final shownNative =
              await PushNotificationService.instance.showForegroundNotification(push);
          if (!mounted || shownNative) return;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('${push.title}: ${push.body}'),
              action: push.orderCode.isNotEmpty
                  ? SnackBarAction(
                      label: 'Lihat',
                      onPressed: () => _handlePushTap(push),
                    )
                  : null,
            ),
          );
        },
        onMessageTap: _handlePushTap,
      );
      _syncPushPhoneIfReady();
      await _refreshNotifPermissionState();
      if (!mounted || _notifGranted) return;
      _notifPromptTimer?.cancel();
      _notifPromptTimer = Timer(const Duration(milliseconds: 2600), () async {
        if (!mounted || _notifGranted) return;
        final ok = await NfPermissionHelper.maybePromptNotification(context);
        if (mounted && ok) {
          await _refreshNotifPermissionState();
        }
      });
    } catch (_) {}
  }

  void _handleHomeScroll() {
    if (!_homeScrollCtrl.hasClients) return;
    // Biarkan nilai negatif saat tarik-reload (BouncingScrollPhysics) agar bar Search+Kategori
    // ikut turun mulus menempel di bawah banner tanpa pernah menimpa teks banner!
    final off = _homeScrollCtrl.offset.clamp(-240.0, 2000.0);
    if ((off - _homeScrollOffset.value).abs() > 0.4) {
      _homeScrollOffset.value = off;
    }
    final past = off > 165;
    if (past != _scrolledPastHero && mounted) {
      setState(() => _scrolledPastHero = past);
    }
  }

  void _updateObralCountdown() {
    final now = DateTime.now();
    var target = DateTime(now.year, now.month, now.day, 21, 0);
    if (now.isAfter(target)) {
      target = DateTime(now.year, now.month, now.day + 1, 0, 0);
    }
    final diff = target.difference(now);
    final h = diff.inHours.toString().padLeft(2, '0');
    final m = (diff.inMinutes % 60).toString().padLeft(2, '0');
    final s = (diff.inSeconds % 60).toString().padLeft(2, '0');
    final next = '$h:$m:$s';
    if (next != _obralCountdown.value) {
      _obralCountdown.value = next;
    }
  }

  Future<void> _bootData() async {
    final member = widget.authViewModel.member;
    final tok = widget.authViewModel.sessionToken;
    await widget.shopViewModel.initialize(
      member: member,
      sessionToken: tok,
    );
    if (!mounted) return;
    final desiredAutoplay = widget.shopViewModel.settings.bannerAutoplaySec;
    if (desiredAutoplay != _lastBannerAutoplaySec) {
      _lastBannerAutoplaySec = desiredAutoplay;
      _startAmbientTimers();
    }
    if (member != null) {
      final synced = await widget.shopViewModel.syncMemberPortal(
        phone: member.phone,
        sessionToken: tok,
      );
      if (mounted && synced != null) {
        await widget.authViewModel.updateMemberFromPortal(synced);
      }
    }
    _syncPushPhoneIfReady(force: true);
    _maybeShowBroadcastPopup();
  }

  Future<void> _maybeShowBroadcastPopup({bool force = false}) async {
    final bc = widget.shopViewModel.settings.latestBroadcastPromo;
    if (bc == null || !bc.isCurrentlyActive || !mounted) return;
    final seenKey = bc.id.isNotEmpty ? bc.id : bc.title;
    if (!force) {
      final seen = await widget.shopViewModel.readSeenBroadcastTitle();
      if (seen == seenKey || seen == bc.title || !mounted) return;
      await widget.shopViewModel.markBroadcastSeen(seenKey);
      await widget.shopViewModel.recordBroadcastNotification(bc);
    }
    if (!mounted) return;
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: Text(bc.title, style: const TextStyle(fontWeight: FontWeight.w800)),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (bc.imageUrl.isNotEmpty)
                ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: SizedBox(
                    height: 150,
                    width: double.infinity,
                    child: NfFruitImage(url: bc.imageUrl, fit: BoxFit.cover),
                  ),
                ),
              if (bc.imageUrl.isNotEmpty) const SizedBox(height: 10),
              Text(bc.body, style: const TextStyle(fontSize: 13, height: 1.4)),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Tutup'),
          ),
          if (widget.shopViewModel.hasObralStock)
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: NfColors.forest,
                foregroundColor: Colors.white,
              ),
              onPressed: () {
                Navigator.of(ctx).pop();
                _selectTab(0);
                widget.shopViewModel.selectCategory('promo');
              },
              child: const Text('Lihat Promo'),
            ),
        ],
      ),
    );
  }

  void _startAmbientTimers() {
    _stopAmbientTimers();
    _moodTimer = Timer.periodic(const Duration(seconds: 10), (_) {
      if (!mounted || NfMotion.reducedMotion) return;
      if (widget.shopViewModel.activeCategoryKey == 'all') {
        const amb = NfCategoryMood.naturalAmbient;
        setState(() {
          _ambientMoodIdx = (_ambientMoodIdx + 1) % amb.length;
        });
      }
    });

    final autoSec = widget.shopViewModel.settings.bannerAutoplaySec.clamp(2, 20);
    _lastBannerAutoplaySec = autoSec;
    _bannerTimer = Timer.periodic(Duration(seconds: autoSec), (_) {
      if (!mounted || _tabIndex != 0 || NfMotion.reducedMotion) return;
      if (widget.shopViewModel.searchQuery.trim().isNotEmpty) return;
      if (!_bannerCtrl.hasClients) return;
      final count = _effectiveSlides(widget.shopViewModel).length;
      if (count <= 1) return;
      final next = (_bannerPage + 1) % count;
      _bannerCtrl.animateToPage(
        next,
        duration: const Duration(milliseconds: 580),
        curve: NfMotion.glide,
      );
    });

    _pollTimer = Timer.periodic(const Duration(seconds: 8), (_) {
      if (!mounted) return;
      final hasActive = widget.shopViewModel.orders
          .any((o) => !o.isCancelled && !o.isCompleted);
      if (_tabIndex == 2 || hasActive) {
        widget.shopViewModel.refreshOrders(
          phone: widget.authViewModel.member?.phone ?? '',
          silent: true,
        );
      }
    });

    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_tabIndex == 0 && widget.shopViewModel.hasObralStock) {
        _updateObralCountdown();
      }
    });
  }

  void _handleSearchFocus() {
    if (_searchFocus.hasFocus) {
      _scrollHomeToTop(instant: false);
    }
  }

  void _scrollHomeToTop({bool instant = true}) {
    if (!_homeScrollCtrl.hasClients) return;
    if (_homeScrollCtrl.offset <= 2) return;
    if (instant) {
      _homeScrollCtrl.jumpTo(0);
    } else {
      _homeScrollCtrl.animateTo(
        0,
        duration: NfMotion.d(const Duration(milliseconds: 280)),
        curve: NfMotion.glide,
      );
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _moodTimer?.cancel();
    _bannerTimer?.cancel();
    _pollTimer?.cancel();
    _countdownTimer?.cancel();
    _autoUpdateTimer?.cancel();
    _homeScrollCtrl.removeListener(_handleHomeScroll);
    _searchFocus.removeListener(_handleSearchFocus);
    widget.authViewModel.removeListener(_handleAuthChanged);
    widget.shopViewModel.removeListener(_handleShopChangedForLiveOrder);
    _searchFocus.dispose();
    _searchCtrl.dispose();
    _homeScrollCtrl.dispose();
    _homeScrollOffset.dispose();
    _obralCountdown.dispose();
    _bannerCtrl.dispose();
    super.dispose();
  }

  List<PromoBannerSlide> _effectiveSlides(ShopViewModel vm) {
    if (!vm.settings.promoActive) return const [];
    final active = vm.activePromoSlides;
    final list = <PromoBannerSlide>[
      if (vm.settings.showFlashSaleCard &&
          vm.hasObralStock &&
          !active.any((s) => s.actionType == 'promo' || s.actionType == 'obral'))
        PromoBannerSlide(
          badge: 'FLASH SALE HARI INI',
          title: 'Obral Buah Segar\nHarga Spesial!',
          subtitle: 'Stok terbatas — klik banner untuk borong buah obral sekarang.',
          theme: 'red',
          ctaText: 'Lihat Obral',
          actionType: 'promo',
          promoChip: '${vm.promoProducts.length} Item',
        ),
      ...active,
    ];
    if (list.isNotEmpty) return list;
    return const [
      PromoBannerSlide(
        badge: 'PANEN HARI INI',
        title: 'Buah Segar Pilihan,\nDitimbang Jujur',
        subtitle: 'Pesan dulu, bayar QRIS / Transfer / COD setelah ditimbang.',
      ),
      PromoBannerSlide(
        badge: 'MEMBER SETIA',
        title: 'Setiap Belanja\nKumpulkan Poin',
        subtitle: 'Tukarkan poin menjadi voucher potongan harga langsung.',
      ),
    ];
  }

  NfCategoryMood _displayMood(ShopViewModel vm) {
    if (vm.activeCategoryKey != 'all') return vm.activeMood;
    const amb = NfCategoryMood.naturalAmbient;
    return amb[_ambientMoodIdx % amb.length];
  }

  void _openOrderByCode(String code) {
    final vm = widget.shopViewModel;
    final member = widget.authViewModel.member;
    final mood = _displayMood(vm);
    _selectTab(2);
    Navigator.of(context).push(
      NfMotion.glideRoute<void>(
        OrderDetailPage(
          orderCode: code,
          shopVm: vm,
          mood: mood,
          memberPhone: member?.phone ?? '',
          senderName: member?.name ?? '',
          onReordered: () {
            _selectTab(0);
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) _openCartSheet();
            });
          },
          onReorderParcel: () => _selectTab(1),
        ),
      ),
    );
  }

  void _selectTab(int next) {
    if (next == _tabIndex) return;
    NfMotion.tap();
    FocusScope.of(context).unfocus();
    setState(() {
      _tabIndex = next;
    });
    if (next == 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_homeScrollCtrl.hasClients) return;
        final curOff = _homeScrollCtrl.offset.clamp(0.0, 2000.0);
        _homeScrollOffset.value = curOff;
        final past = curOff > 165;
        if (past != _scrolledPastHero) {
          setState(() => _scrolledPastHero = past);
        }
      });
    } else if (next == 2) {
      unawaited(widget.shopViewModel.markNotificationsReadByType('order'));
      widget.shopViewModel.refreshOrders(
        phone: widget.authViewModel.member?.phone ?? '',
        silent: true,
      );
    }
  }

  Future<void> _reloginNow() async {
    _lastLiveOrderSig = 'inactive';
    unawaited(
      PushNotificationService.instance.syncLiveOrderState({'active': false}),
    );
    final tok = PushNotificationService.instance.currentToken;
    if (tok.isNotEmpty) {
      unawaited(
        widget.shopViewModel.registerPushDevice(
          token: tok,
          customerPhone: '',
          userEmail: '',
        ),
      );
    }
    await widget.shopViewModel.resetForLogout();
    await widget.authViewModel.logout();
    if (!mounted) return;
    widget.onLogoutToAuth();
  }

  /// Buka halaman Masuk / Daftar Member di atas Katalog (TANPA menghapus keranjang
  /// & TANPA menutup aplikasi saat tekan Back!). Mengembalikan `MemberAccount` jika berhasil masuk.
  Future<MemberAccount?> _openMemberAuth({
    AuthMode initialMode = AuthMode.register,
    String? contextTitle,
    String? contextBanner,
    String? fallbackWaLabel,
    VoidCallback? onFallbackWa,
  }) async {
    if (!mounted) return null;
    final authed = await Navigator.of(context).push<bool>(
      NfMotion.glideRoute<bool>(
        AuthShellView(
          viewModel: widget.authViewModel,
          initialMode: initialMode,
          canPopBack: true,
          contextTitle: contextTitle,
          contextBanner: contextBanner,
          fallbackWaLabel: fallbackWaLabel,
          onFallbackWa: onFallbackWa,
          onToggleTheme: widget.onToggleTheme,
          onAuthenticated: () {
            if (Navigator.of(context).canPop()) {
              Navigator.of(context).pop(true);
            }
          },
        ),
      ),
    );
    if (!mounted || authed != true) return null;
    final mem = widget.authViewModel.member;
    if (mem == null) return null;

    final tok = widget.authViewModel.sessionToken;
    widget.shopViewModel.setSessionToken(tok);
    final synced = await widget.shopViewModel.syncMemberPortal(
      phone: mem.phone,
      sessionToken: tok,
    );
    if (mounted && synced != null) {
      await widget.authViewModel.updateMemberFromPortal(synced);
    }
    unawaited(
      widget.shopViewModel.refreshOrders(
        phone: widget.authViewModel.member?.phone ?? mem.phone,
        silent: true,
      ),
    );
    _syncPushPhoneIfReady(force: true);
    return widget.authViewModel.member ?? mem;
  }

  void _openCartSheet() {
    CartCheckoutSheet.show(
      context,
      shopVm: widget.shopViewModel,
      member: widget.authViewModel.member,
      onOpenOrdersTab: () => _selectTab(2),
      onRequestRelogin: _reloginNow,
      onRequireMemberAuth: _openMemberAuth,
    );
  }

  void _openQuickSheet(CatalogProduct product) {
    final vm = widget.shopViewModel;
    ProductDetailPage.showQuickSheet(
      context,
      product: product,
      mood: _displayMood(vm),
      existingItem: vm.findInCart(product.id),
      onSaveToCart: (item) {
        vm.upsertCartItem(item);
        NfToast.show(
          context,
          '${item.name} (${item.displayQty}) disimpan.',
          isSuccess: true,
          duration: const Duration(milliseconds: 1700),
        );
      },
      onRemoveFromCart: () => vm.removeCartItem(product.id),
    );
  }

  void _openProductWa(CatalogProduct product, ShopViewModel vm) {
    final msg =
        'Halo NutriFresh (${vm.activeBranch.shortName}), saya ingin tanya stok & harga ${product.cleanName}.';
    nfOpenExternalUrl(
      context,
      'https://wa.me/${vm.settings.cleanWaDigits}?text=${Uri.encodeComponent(msg)}',
      fallbackError: 'Tidak dapat membuka WhatsApp di perangkat ini.',
    );
  }

  void _openParcelForProduct(CatalogProduct product, {int? selectedBudget}) {
    final cfg = ParcelTypeConfig.forKey(
      product.parcelParentKey.isNotEmpty ? product.parcelParentKey : product.cleanName,
    );
    final rawPrice = selectedBudget ?? product.effectiveDisplayPrice.round();
    widget.shopViewModel.setParcelPrefill({
      'parcelType': cfg.typeKey,
      'unitPrice': cfg.snapBudget(rawPrice),
    });
    _selectTab(1);
  }

  void _openProductDetail(CatalogProduct product, {String heroPrefix = 'grid'}) {
    if (_navigatingProduct) return;
    _navigatingProduct = true;
    NfMotion.light();
    final heroTag = '${heroPrefix}_prod_img_${product.id}';
    Navigator.of(context)
        .push(
          PageRouteBuilder<void>(
            transitionDuration: NfMotion.d(const Duration(milliseconds: 420)),
            reverseTransitionDuration: NfMotion.d(const Duration(milliseconds: 320)),
            pageBuilder: (_, __, ___) => ListenableBuilder(
              listenable: widget.shopViewModel,
              builder: (context, _) => ProductDetailPage(
                product: product,
                mood: NfCategoryMood.fromKey(product.moodKey),
                shopVm: widget.shopViewModel,
                heroTag: heroTag,
                existingItem: widget.shopViewModel.findInCart(product.id),
                relatedProducts: widget.shopViewModel.relatedProducts(product),
                reviews: widget.shopViewModel.reviewsForProduct(product.cleanName),
                averageRating:
                    widget.shopViewModel.averageRatingForProduct(product.cleanName),
                cartCount: widget.shopViewModel.cartItemCount,
                onOpenCart: _openCartSheet,
                onOpenParcel: (budget) => _openParcelForProduct(product, selectedBudget: budget),
                onOpenWa: (p) => _openProductWa(p, widget.shopViewModel),
                onSelectRelated: (rp) => _openProductDetail(rp, heroPrefix: 'rel'),
                onSaveToCart: (item) {
                  widget.shopViewModel.upsertCartItem(item);
                  NfToast.show(
                    context,
                    '${item.name} (${item.displayQty}) ditambahkan.',
                    isSuccess: true,
                    duration: const Duration(milliseconds: 1700),
                  );
                },
              ),
            ),
            transitionsBuilder: (_, animation, __, child) {
              if (NfMotion.reducedMotion) return child;
              final c = CurvedAnimation(parent: animation, curve: NfMotion.glide);
              return FadeTransition(opacity: c, child: child);
            },
          ),
        )
        .whenComplete(() => _navigatingProduct = false);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return ListenableBuilder(
      listenable: Listenable.merge([widget.shopViewModel, widget.authViewModel]),
      builder: (context, _) {
        final member = widget.authViewModel.member;
        final vm = widget.shopViewModel;
        final mood = _displayMood(vm);
        final bgBase = isDark ? mood.darkBg : mood.lightBg;
        final bgAlt = isDark ? NfColors.obsidian : NfColors.ivory;
        final hasBanner = _effectiveSlides(vm).isNotEmpty;

        final activeOrders = vm.orders
            .where((o) => !o.isCancelled && !o.isCompleted)
            .toList(growable: false);
        final activeOrdCount = activeOrders.length;
        final isHomeHeroTop = _tabIndex == 0 &&
            hasBanner &&
            vm.searchQuery.trim().isEmpty &&
            !_scrolledPastHero;

        final dockItems = [
            const NfDockItem(
              icon: Icons.home_outlined,
              activeIcon: Icons.home_rounded,
              label: 'Beranda',
            ),
            const NfDockItem(
              icon: Icons.card_giftcard_outlined,
              activeIcon: Icons.card_giftcard_rounded,
              label: 'Parsel',
            ),
            NfDockItem(
              icon: Icons.receipt_long_outlined,
              activeIcon: Icons.receipt_long_rounded,
              label: 'Pesanan',
              badgeCount: activeOrdCount,
            ),
            const NfDockItem(
              icon: Icons.person_outline_rounded,
              activeIcon: Icons.person_rounded,
              label: 'Member',
            ),
          ];

          final topInset = MediaQuery.paddingOf(context).top;
          final stickyHeaderH = topInset + 114;
          final homeTopChromeH = topInset + 96;
          final atRootHome = _tabIndex == 0 &&
              vm.searchQuery.trim().isEmpty &&
              vm.activeCategoryKey == 'all';

          return PopScope(
            canPop: atRootHome,
            onPopInvokedWithResult: (didPop, _) {
              if (didPop) return;
              // 1. Jika sedang mencari, bersihkan pencarian dulu
              if (vm.searchQuery.trim().isNotEmpty) {
                NfMotion.tap();
                _searchCtrl.clear();
                vm.setSearchQuery('');
                FocusScope.of(context).unfocus();
                return;
              }
              // 2. Jika di tab Parsel dan langkah wizard > 0, mundur 1 langkah
              if (_tabIndex == 1 && _parcelWizardCtrl.stepBack()) {
                return;
              }
              // 3. Jika sedang filter kategori selain 'all', reset ke 'Semua'
              if (_tabIndex == 0 && vm.activeCategoryKey != 'all') {
                NfMotion.tap();
                vm.selectCategory('all');
                return;
              }
              // 4. Jika di tab selain Beranda, kembali ke Beranda
              if (_tabIndex != 0) {
                _selectTab(0);
              }
            },
            child: AnnotatedRegion<SystemUiOverlayStyle>(
            value: (isDark || isHomeHeroTop)
                ? SystemUiOverlayStyle.light
                : SystemUiOverlayStyle.dark,
            child: Scaffold(
            extendBody: true,
            body: Builder(
              builder: (bodyCtx) {
                final dockBottomPad = MediaQuery.paddingOf(bodyCtx).bottom;
                return Stack(
                  fit: StackFit.expand,
                  children: [
                // Latar dinamis bertransisi sangat halus (950ms) mengikuti mood warna otomatis / kategori
                AnimatedContainer(
                  duration: const Duration(milliseconds: 950),
                  curve: Curves.easeInOutCubic,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [bgBase, bgAlt, bgBase],
                    ),
                  ),
                ),

                // Konten tab pakai IndexedStack agar ScrollController Beranda & state Wizard Parsel
                // tetap awet 100% tanpa crash multi-attach maupun blok putih saat kembali tab!
                IndexedStack(
                  index: _tabIndex,
                  children: [
                    _buildHomeTab(vm, mood, isDark, topInset, homeTopChromeH),
                    ParcelOrderView(
                      shopVm: vm,
                      mood: mood,
                      topPad: stickyHeaderH,
                      member: member,
                      wizardController: _parcelWizardCtrl,
                      onOrderSubmitted: () => _selectTab(2),
                      onRequestRelogin: _reloginNow,
                      onRequireMemberAuth: _openMemberAuth,
                    ),
                    _buildOrdersTab(
                      vm,
                      mood,
                      member,
                      isDark,
                      stickyHeaderH,
                      dockBottomPad,
                    ),
                    _buildMemberTab(
                      vm,
                      mood,
                      member,
                      isDark,
                      stickyHeaderH,
                    ),
                  ],
                ),

                // Pil Keranjang Belanja <-> Pil Status Pesanan Aktif (sembunyi rapi saat keyboard muncul)
                if (_tabIndex == 0 && MediaQuery.viewInsetsOf(bodyCtx).bottom <= 0)
                  Positioned(
                    left: 14,
                    right: 14,
                    bottom: dockBottomPad + 8,
                    child: NfFloatingStatusPill(
                      cartItemCount: vm.cartItemCount,
                      cartSubtotal: vm.cartSubtotal,
                      freeShippingMinOrder: vm.effectiveFreeShippingMinOrder,
                      activeOrders: activeOrders,
                      accentColor: mood.accent,
                      onTapCart: _openCartSheet,
                      onTapOrders: () => _selectTab(2),
                    ),
                  ),

                // SATU header kaca tetap (Gerai + Alamat + Profil):
                // - Di tab Beranda: ikut naik lurus melewati status bar saat katalog di-scroll.
                // - Di tab lain: diam di atas tanpa animasi geser/skala; hanya tombol Keranjang yang muncul/hilang halus!
                ValueListenableBuilder<double>(
                  valueListenable: _homeScrollOffset,
                  builder: (_, off, child) {
                    final positiveOff = off.clamp(0.0, 2000.0);
                    final hideShift = (_tabIndex == 0 && !vm.searchQuery.trim().isNotEmpty)
                        ? -positiveOff
                        : (_tabIndex == 0 ? -(topInset + 140.0) : 0.0);
                    return Positioned(
                      top: hideShift,
                      left: 0,
                      right: 0,
                      child: child!,
                    );
                  },
                  child: SafeArea(
                    bottom: false,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
                      child: _buildFloatingChromeHeader(
                        vm: vm,
                        mood: mood,
                        member: member,
                        isDark: isDark,
                        showCartButton: _tabIndex != 0,
                      ),
                    ),
                  ),
                ),
              ],
            );
              },
            ),
            bottomNavigationBar: NfGlassBottomDock(
              items: dockItems,
              currentIndex: _tabIndex,
              accentColor: mood.accent,
              onSelect: _selectTab,
            ),
          ),
          ),
        );
      },
    );
  }

  Widget _buildFloatingChromeHeader({
    required ShopViewModel vm,
    required NfCategoryMood mood,
    required MemberAccount? member,
    required bool isDark,
    required bool showCartButton,
  }) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(
              child: _buildTopPill(
                isDark: isDark,
                mood: mood,
                icon: Icons.storefront_rounded,
                iconColor: NfColors.emerald,
                label: vm.activeBranch.name,
                onTap: () => BranchPickerSheet.show(context, vm),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _buildTopPill(
                isDark: isDark,
                mood: mood,
                icon: Icons.location_on_rounded,
                iconColor: NfColors.danger,
                label: vm.selectedAddress != null
                    ? 'Kirim ke ${vm.selectedAddress!.label}'
                    : 'Atur alamat kirim',
                badge: vm.selectedAddress == null
                    ? null
                    : (vm.selectedAddress!.hasPin ? 'Pin ✓' : 'Atur Pin'),
                badgeOk: vm.selectedAddress?.hasPin ?? false,
                onTap: () => AddressBookSheet.show(
                  context,
                  shopVm: vm,
                  memberPhone: member?.phone ?? '',
                  onRequestRelogin: _reloginNow,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        NfGlassSurface(
          borderRadius: BorderRadius.circular(24),
          blur: 22,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          tintColor: isDark
              ? Color.lerp(NfColors.surfaceDark, mood.accent, 0.22)!
                  .withValues(alpha: showCartButton ? 0.94 : 0.88)
              : Color.lerp(Colors.white, mood.accent, 0.05)!
                  .withValues(alpha: showCartButton ? 0.97 : 0.94),
          child: Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(11),
                  boxShadow: [
                    BoxShadow(
                      color: mood.accent.withValues(alpha: 0.14),
                      blurRadius: 6,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                padding: const EdgeInsets.all(4),
                child: Image.asset(
                  'assets/images/logo.png',
                  fit: BoxFit.contain,
                  isAntiAlias: true,
                  filterQuality: FilterQuality.medium,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => member != null ? _selectTab(3) : _reloginNow(),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        member != null ? 'Halo, ${member.name}' : 'NutriFresh',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 14.0,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.3,
                        ),
                      ),
                      Row(
                        children: [
                          if (member != null) ...[
                            const Icon(
                              Icons.stars_rounded,
                              size: 12.5,
                              color: NfColors.gold,
                            ),
                            const SizedBox(width: 3),
                          ],
                          Expanded(
                            child: Text(
                              member != null
                                  ? '${member.points} Poin • ${member.tier}'
                                  : 'Buah segar pilihan tiap hari',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 10.6,
                                fontWeight: FontWeight.w700,
                                color: isDark ? NfColors.mint : NfColors.emerald,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              Stack(
                clipBehavior: Clip.none,
                children: [
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: 'Notifikasi',
                    onPressed: () => NotificationInboxSheet.show(
                      context,
                      shopVm: vm,
                      onTapOrder: _openOrderByCode,
                    ),
                    icon: Icon(
                      vm.unreadNotificationCount > 0
                          ? Icons.notifications_active_rounded
                          : Icons.notifications_none_rounded,
                      size: 20,
                      color: vm.unreadNotificationCount > 0
                          ? NfColors.coral
                          : (isDark ? Colors.white : mood.accent),
                    ),
                  ),
                  if (vm.unreadNotificationCount > 0)
                    Positioned(
                      right: 6,
                      top: 6,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 4.5,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          color: NfColors.danger,
                          borderRadius: BorderRadius.circular(99),
                        ),
                        child: Text(
                          vm.unreadNotificationCount > 9
                              ? '9+'
                              : '${vm.unreadNotificationCount}',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 8.5,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: 'Chat WA Toko',
                onPressed: () => nfOpenExternalUrl(
                  context,
                  'https://wa.me/${vm.settings.cleanWaDigits}',
                  fallbackError: 'Tidak dapat membuka WhatsApp di perangkat ini.',
                ),
                icon: Icon(
                  Icons.chat_bubble_outline_rounded,
                  size: 18,
                  color: isDark ? NfColors.mint : NfColors.emerald,
                ),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: 'Pengaturan',
                onPressed: () => CatalogSettingsSheet.show(
                  context,
                  shopVm: vm,
                  onToggleTheme: widget.onToggleTheme,
                  memberPhone: member?.phone ?? '',
                  onRequestRelogin: _reloginNow,
                  onOpenOrderCode: _openOrderByCode,
                ),
                icon: Icon(
                  Icons.tune_rounded,
                  size: 19,
                  color: isDark ? Colors.white : mood.accent,
                ),
              ),
              AnimatedSize(
                duration: NfMotion.d(const Duration(milliseconds: 240)),
                curve: NfMotion.glide,
                alignment: Alignment.centerRight,
                child: showCartButton
                    ? AnimatedScale(
                        scale: 1.0,
                        duration: NfMotion.d(const Duration(milliseconds: 240)),
                        curve: NfMotion.glide,
                        child: AnimatedOpacity(
                          opacity: 1.0,
                          duration: NfMotion.d(const Duration(milliseconds: 200)),
                          child: _buildHeaderCartButton(vm, mood),
                        ),
                      )
                    : const SizedBox.shrink(),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildHeaderCartButton(ShopViewModel vm, NfCategoryMood mood) {
    return NfPressScale(
      onTap: _openCartSheet,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(99),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.10),
                  blurRadius: 10,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Icon(
              Icons.shopping_bag_outlined,
              size: 20,
              color: mood.accent,
            ),
          ),
          if (vm.cartItemCount > 0)
            Positioned(
              right: -2,
              top: -2,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 5.5, vertical: 2),
                decoration: BoxDecoration(
                  color: mood.accent,
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  '${vm.cartItemCount}',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 9.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildHomeTab(
    ShopViewModel vm,
    NfCategoryMood mood,
    bool isDark,
    double topInset,
    double homeTopChromeH,
  ) {
    final items = vm.filteredProducts;
    final promos = vm.promoProducts;
    final isSearching = vm.searchQuery.trim().isNotEmpty;
    final hasBanner = _effectiveSlides(vm).isNotEmpty;
    final cats = NfCategoryMood.listForCatalog(hasDurian: vm.hasDurianInStock);
    final hasActivePill = vm.cartItemCount > 0 ||
        vm.orders.any((o) => !o.isCancelled && !o.isCompleted);

    // Tinggi total banner (header atas + ruang banner) dan tinggi bar sticky (Search+Cart+Kategori)
    final bannerTotalH = hasBanner
        ? (homeTopChromeH + vm.settings.bannerHeight)
        : (homeTopChromeH + 6.0);
    final stickyBarH = isSearching ? 58.0 : 108.0;
    final safeBottom = MediaQuery.paddingOf(context).bottom;

    final stickyBarContent = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(
              child: NfGlassSurface(
                borderRadius: BorderRadius.circular(18),
                blur: 14,
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 1,
                ),
                tintColor: isDark
                    ? NfColors.surfaceDark.withValues(alpha: 0.92)
                    : Colors.white.withValues(alpha: 0.96),
                shadowOpacity: 0.05,
                child: Row(
                  children: [
                    Icon(
                      Icons.search_rounded,
                      size: 20,
                      color: isDark ? NfColors.mutedDark : NfColors.mutedLight,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        key: const ValueKey('home_search_field'),
                        controller: _searchCtrl,
                        focusNode: _searchFocus,
                        onChanged: (q) {
                          vm.setSearchQuery(q);
                          _scrollHomeToTop(instant: true);
                        },
                        textInputAction: TextInputAction.search,
                        decoration: InputDecoration(
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(
                            vertical: 11,
                          ),
                          border: InputBorder.none,
                          hintText: 'Cari mangga, jeruk, alpukat...',
                          hintStyle: TextStyle(
                            fontSize: 13.4,
                            color: isDark
                                ? NfColors.mutedDark
                                : NfColors.mutedLight,
                          ),
                        ),
                      ),
                    ),
                    if (vm.searchQuery.isNotEmpty)
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        onPressed: () {
                          _searchCtrl.clear();
                          vm.setSearchQuery('');
                          _scrollHomeToTop(instant: true);
                          FocusScope.of(context).unfocus();
                        },
                        icon: const Icon(Icons.close_rounded, size: 18),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 8),
            _buildHeaderCartButton(vm, mood),
          ],
        ),
        if (!isSearching) ...[
          const SizedBox(height: 8),
          _buildCategoryChips(vm, cats, isDark),
        ],
      ],
    );

    return NfFruitPullRefresh(
      color: mood.accent,
      edgeOffset: homeTopChromeH + 10,
      onRefresh: vm.refreshCatalog,
      child: Stack(
        children: [
          CustomScrollView(
            controller: _homeScrollCtrl,
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            physics: const BouncingScrollPhysics(
              parent: AlwaysScrollableScrollPhysics(),
            ),
            slivers: [
              if (!isSearching && hasBanner)
                SliverToBoxAdapter(
                  child: _buildFullBleedBanner(vm, mood, homeTopChromeH),
                )
              else if (!isSearching)
                SliverToBoxAdapter(
                  child: SizedBox(height: homeTopChromeH + 6),
                ),
              SliverToBoxAdapter(
                child: SizedBox(
                  height: isSearching ? (topInset + stickyBarH + 6) : stickyBarH,
                ),
              ),
              if (!isSearching && vm.isTickerVisible)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 6, 16, 2),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: NfColors.amber.withValues(
                          alpha: isDark ? 0.22 : 0.12,
                        ),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: NfColors.amber.withValues(alpha: 0.35),
                        ),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.campaign_rounded,
                            size: 16,
                            color: NfColors.amber,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              vm.settings.catalogTicker,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11.4,
                                fontWeight: FontWeight.w700,
                                color: isDark
                                    ? const Color(0xFFFDE68A)
                                    : const Color(0xFF78350F),
                              ),
                            ),
                          ),
                          InkWell(
                            onTap: () => vm.dismissTicker(
                              vm.settings.catalogTicker,
                            ),
                            child: Padding(
                              padding: const EdgeInsets.only(left: 6),
                              child: Icon(
                                Icons.close_rounded,
                                size: 15,
                                color: isDark
                                    ? const Color(0xFFFDE68A)
                                    : const Color(0xFF92400E),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
          if (!isSearching &&
              promos.isNotEmpty &&
              vm.activeCategoryKey == 'all') ...[
            SliverToBoxAdapter(
              child: Container(
                margin: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                padding: const EdgeInsets.fromLTRB(0, 14, 0, 14),
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF231812) : NfColors.peachBg,
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(
                    color: isDark
                        ? const Color(0xFF472C1B)
                        : const Color(0xFFFEE1C7),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 0, 8, 10),
                      child: Row(
                        children: [
                          Container(
                            width: 30,
                            height: 30,
                            decoration: const BoxDecoration(
                              color: NfColors.coral,
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              Icons.local_offer_rounded,
                              size: 16,
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(width: 9),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Text(
                                      'Obral Segar!',
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleMedium
                                          ?.copyWith(fontWeight: FontWeight.w900),
                                    ),
                                    ValueListenableBuilder<String>(
                                      valueListenable: _obralCountdown,
                                      builder: (_, cd, __) {
                                        if (cd.isEmpty) {
                                          return const SizedBox.shrink();
                                        }
                                        return Padding(
                                          padding: const EdgeInsets.only(left: 7),
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 7,
                                              vertical: 2,
                                            ),
                                            decoration: BoxDecoration(
                                              color: const Color(0xFFDC2626),
                                              borderRadius:
                                                  BorderRadius.circular(99),
                                            ),
                                            child: Text(
                                              cd,
                                              style: const TextStyle(
                                                color: Colors.white,
                                                fontSize: 9.8,
                                                fontWeight: FontWeight.w800,
                                              ),
                                            ),
                                          ),
                                        );
                                      },
                                    ),
                                  ],
                                ),
                                Text(
                                  'Harga spesial harian • stok terbatas',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: isDark
                                        ? NfColors.mutedDark
                                        : const Color(0xFF9A5B2F),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          TextButton(
                            onPressed: () => vm.selectCategory('promo'),
                            child: const Text(
                              'Semua ›',
                              style: TextStyle(
                                color: NfColors.coral,
                                fontWeight: FontWeight.w800,
                                fontSize: 12.2,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    SizedBox(
                      height: 224,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        physics: const BouncingScrollPhysics(),
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        itemCount: promos.length,
                        separatorBuilder: (_, __) => const SizedBox(width: 10),
                        itemBuilder: (_, i) {
                          final p = promos[i];
                          return NfStaggeredEntrance(
                            index: i,
                            stepMs: 40,
                            maxDelayMs: 220,
                            child: SizedBox(
                              width: 158,
                              child: _ProductGridCard(
                                product: p,
                                cartItem: vm.findInCart(p.id),
                                heroTag: 'promo_prod_img_${p.id}',
                                accent: NfCategoryMood.promo.accent,
                                categoryAccent: NfCategoryMood.promo.accent,
                                isDark: isDark,
                                onTap: () =>
                                    _openProductDetail(p, heroPrefix: 'promo'),
                                onOpenQuickSheet: () {
                                  if (p.isPreOrderParcel) {
                                    _openParcelForProduct(p);
                                  } else if (p.isDynamicPrice) {
                                    _openProductWa(p, vm);
                                  } else {
                                    _openQuickSheet(p);
                                  }
                                },
                                onStepCart: (delta) {
                                  NfMotion.tap();
                                  vm.stepCartItem(p.id, delta);
                                },
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
          SliverPadding(
            padding: EdgeInsets.fromLTRB(16, isSearching ? 10 : 14, 16, 10),
            sliver: SliverToBoxAdapter(
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      isSearching
                          ? 'Hasil "${vm.searchQuery.trim()}" (${items.length})'
                          : (vm.activeCategoryKey == 'all'
                              ? 'Katalog Buah Segar'
                              : 'Pilihan ${vm.activeMood.label}'),
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  if (isSearching || vm.activeCategoryKey != 'all')
                    TextButton(
                      onPressed: () {
                        _searchCtrl.clear();
                        vm.setSearchQuery('');
                        vm.selectCategory('all');
                        _scrollHomeToTop(instant: true);
                      },
                      child: const Text('Reset'),
                    ),
                ],
              ),
            ),
          ),
          if (vm.isLoadingCatalog)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 56),
                child: Center(
                  child: NfFruitMorphLoader(
                    size: 46,
                    color: mood.accent,
                    label: 'Memuat buah segar...',
                  ),
                ),
              ),
            )
          else if (vm.catalogError != null)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  children: [
                    Text(vm.catalogError!, textAlign: TextAlign.center),
                    const SizedBox(height: 12),
                    NfPrimaryButton(
                      label: 'Muat Ulang',
                      height: 46,
                      accentColor: mood.accent,
                      onPressed: vm.refreshCatalog,
                    ),
                  ],
                ),
              ),
            )
          else if (items.isEmpty)
            SliverToBoxAdapter(
              child: _buildEmptySearchWithBranches(vm, mood, isDark),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 18),
              sliver: SliverGrid(
                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: 220,
                  mainAxisSpacing: 12,
                  crossAxisSpacing: 12,
                  childAspectRatio: 0.72,
                ),
                delegate: SliverChildBuilderDelegate(
                  (context, index) {
                    final p = items[index];
                    return TweenAnimationBuilder<double>(
                      key: ValueKey('grid_${vm.activeCategoryKey}_${p.id}'),
                      duration: NfMotion.d(
                        Duration(
                          milliseconds: 240 + (index.clamp(0, 6) * 35),
                        ),
                      ),
                      curve: NfMotion.glide,
                      tween: Tween(begin: 0.0, end: 1.0),
                      builder: (context, t, child) => Opacity(
                        opacity: t,
                        child: Transform.translate(
                          offset: Offset(0, (1 - t) * 14),
                          child: child,
                        ),
                      ),
                      child: _ProductGridCard(
                        product: p,
                        cartItem: vm.findInCart(p.id),
                        heroTag: 'grid_prod_img_${p.id}',
                        accent: mood.accent,
                        categoryAccent: NfCategoryMood.fromKey(p.moodKey).accent,
                        isDark: isDark,
                        onTap: () => _openProductDetail(p, heroPrefix: 'grid'),
                        onOpenQuickSheet: () {
                          if (p.isPreOrderParcel) {
                            _openParcelForProduct(p);
                          } else if (p.isDynamicPrice) {
                            _openProductWa(p, vm);
                          } else {
                            _openQuickSheet(p);
                          }
                        },
                        onStepCart: (delta) {
                          NfMotion.tap();
                          vm.stepCartItem(p.id, delta);
                        },
                      ),
                    );
                  },
                  childCount: items.length,
                ),
              ),
            ),
          if (!vm.isLoadingCatalog && vm.catalogError == null)
            SliverToBoxAdapter(
              child: _buildStoreFooter(
                vm,
                mood,
                isDark,
                (hasActivePill ? 210 : 128) + safeBottom,
              ),
            ),
        ],
      ),
    // Bar sticky tunggal [Search + Cart] + [Kategori] — child di-hoist agar 0 rebuild saat scroll 60fps,
    // dan BackdropFilter hanya aktif ketika bar benar-benar menempel!
    ValueListenableBuilder<double>(
      valueListenable: _homeScrollOffset,
      child: stickyBarContent,
      builder: (_, off, barChild) {
        final naturalTop = isSearching
            ? 0.0
            : (bannerTotalH - off).clamp(0.0, bannerTotalH + 240.0);
        final pinProgress = isSearching
            ? 1.0
            : (1.0 - (naturalTop / (topInset + 28.0))).clamp(0.0, 1.0);
        final padTop = lerpDouble(8.0, topInset + 6.0, pinProgress)!;
        final isPinned = isSearching || pinProgress > 0.12;
        final inner = Padding(
          padding: EdgeInsets.fromLTRB(16, padTop, 16, 6),
          child: barChild!,
        );
        return Positioned(
          top: naturalTop,
          left: 0,
          right: 0,
          child: Container(
            decoration: BoxDecoration(
              color: (isDark ? NfColors.obsidian : const Color(0xFFF6F8F5))
                  .withValues(alpha: isPinned ? 0.95 * pinProgress : 0.0),
              border: isPinned
                  ? Border(
                      bottom: BorderSide(
                        color: (isDark ? NfColors.hairlineDark : NfColors.hairlineLight)
                            .withValues(alpha: pinProgress),
                      ),
                    )
                  : null,
            ),
            // Pertahankan `inner` di posisi tree yang TETAP (index 1 Stack) agar saat huruf pertama
            // diketik (`isSearching`: false -> true) atau bar menempel (`isPinned` berubah),
            // TextField TIDAK ter-unmount & keyboard tetap terbuka mulus!
            child: Stack(
              children: [
                Positioned.fill(
                  child: (isPinned && !NfMotion.reducedMotion)
                      ? ClipRect(
                          child: BackdropFilter(
                            filter: ImageFilter.blur(
                              sigmaX: 14 * pinProgress,
                              sigmaY: 14 * pinProgress,
                            ),
                            child: const SizedBox.expand(),
                          ),
                        )
                      : const SizedBox.shrink(),
                ),
                inner,
              ],
            ),
          ),
        );
      },
    ),
    ],
    ),
    );
  }

  Widget _buildTopPill({
    required bool isDark,
    required NfCategoryMood mood,
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    Color? iconColor,
    String? badge,
    bool badgeOk = true,
  }) {
    final fg = isDark ? NfColors.inkDark : NfColors.inkLight;
    final icColor = iconColor ?? (isDark ? NfColors.mint : mood.accent);
    return NfGlassSurface(
      borderRadius: BorderRadius.circular(14),
      blur: 18,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      tintColor: isDark
          ? NfColors.surfaceDark.withValues(alpha: 0.86)
          : Colors.white.withValues(alpha: 0.94),
      shadowOpacity: 0.04,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          NfMotion.tap();
          onTap();
        },
        child: Row(
          children: [
            Icon(icon, size: 15, color: icColor),
            const SizedBox(width: 5),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: fg),
              ),
            ),
            if (badge != null) ...[
              const SizedBox(width: 4),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                decoration: BoxDecoration(
                  color: (badgeOk ? NfColors.emerald : NfColors.amber)
                      .withValues(alpha: isDark ? 0.24 : 0.12),
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  badge,
                  style: TextStyle(
                    fontSize: 9.2,
                    fontWeight: FontWeight.w900,
                    color: badgeOk
                        ? (isDark ? NfColors.mint : NfColors.emerald)
                        : (isDark ? const Color(0xFFFDE68A) : const Color(0xFFB45309)),
                  ),
                ),
              ),
            ],
            Icon(Icons.keyboard_arrow_down_rounded, size: 15, color: isDark ? NfColors.mint : mood.accent),
          ],
        ),
      ),
    );
  }

  Widget _buildCategoryChips(
    ShopViewModel vm,
    List<NfCategoryMood> cats,
    bool isDark,
  ) {
    return SizedBox(
                  height: 42,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    physics: const BouncingScrollPhysics(),
                    padding: EdgeInsets.zero,
                    itemCount: cats.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 8),
                    itemBuilder: (context, i) {
                      final cat = cats[i];
                      final active = vm.activeCategoryKey == cat.key;
                      final cnt = vm.countByMood(cat.key);
                      return NfStaggeredEntrance(
                        index: i,
                        stepMs: 32,
                        maxDelayMs: 200,
                        slideY: 8,
                        child: NfPressScale(
                        onTap: () {
                          vm.selectCategory(cat.key);
                          if (cat.key != 'all') {
                            setState(() => _ambientMoodIdx = i);
                          }
                        },
                        child: AnimatedContainer(
                          duration: NfMotion.d(const Duration(milliseconds: 320)),
                          curve: NfMotion.spring,
                          padding: const EdgeInsets.fromLTRB(7, 0, 13, 0),
                          decoration: BoxDecoration(
                            color: active
                                ? cat.accent
                                : (isDark
                                    ? Colors.white.withValues(alpha: 0.09)
                                    : Colors.white.withValues(alpha: 0.96)),
                            borderRadius: BorderRadius.circular(99),
                            border: Border.all(
                              color: active
                                  ? cat.accent
                                  : (isDark
                                      ? NfColors.hairlineDark
                                      : cat.accent.withValues(alpha: 0.22)),
                            ),
                            boxShadow: active
                                ? [
                                    BoxShadow(
                                      color: cat.accent.withValues(alpha: 0.30),
                                      blurRadius: 10,
                                      offset: const Offset(0, 4),
                                    ),
                                  ]
                                : [
                                    BoxShadow(
                                      color: Colors.black.withValues(
                                        alpha: isDark ? 0.14 : 0.04,
                                      ),
                                      blurRadius: 6,
                                      offset: const Offset(0, 2),
                                    ),
                                  ],
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 24,
                                height: 24,
                                decoration: BoxDecoration(
                                  color: active
                                      ? Colors.white.withValues(alpha: 0.22)
                                      : cat.accent.withValues(
                                          alpha: isDark ? 0.24 : 0.13,
                                        ),
                                  shape: BoxShape.circle,
                                ),
                                child: Icon(
                                  cat.icon,
                                  size: 13.5,
                                  color: active
                                      ? Colors.white
                                      : (isDark
                                          ? Color.lerp(cat.accent, Colors.white, 0.45)!
                                          : cat.accent),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Text(
                                cat.label,
                                style: TextStyle(
                                  fontSize: 12.2,
                                  fontWeight: FontWeight.w700,
                                  color: active
                                      ? Colors.white
                                      : (isDark
                                          ? NfColors.inkDark
                                          : NfColors.inkLight),
                                ),
                              ),
                              if (cnt > 0 && cat.key != 'all') ...[
                                const SizedBox(width: 4),
                                Text(
                                  '$cnt',
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w800,
                                    color: active
                                        ? Colors.white70
                                        : (isDark
                                            ? NfColors.mutedDark
                                            : cat.accent.withValues(alpha: 0.78)),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                      );
                    },
                  ),
                );
  }

  Widget _buildEmptySearchWithBranches(
    ShopViewModel vm,
    NfCategoryMood mood,
    bool isDark,
  ) {
    final q = vm.searchQuery.trim();
    final others = q.isEmpty ? const <(StoreBranch, double, int)>[] : vm.otherBranchesWithQuery(q);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 28, 20, 12),
      child: Column(
        children: [
          Icon(
            Icons.search_off_rounded,
            size: 40,
            color: isDark ? NfColors.mutedDark : NfColors.mutedLight,
          ),
          const SizedBox(height: 8),
          Text(
            q.isNotEmpty
                ? '"$q" sedang kosong di ${vm.activeBranch.shortName}.'
                : 'Produk tidak ditemukan di kategori ini.',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
          ),
          if (others.isNotEmpty) ...[
            const SizedBox(height: 14),
            Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'Tersedia di cabang NutriFresh lain:',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: isDark ? NfColors.mint : mood.accent,
                ),
              ),
            ),
            const SizedBox(height: 8),
            for (final entry in others)
              Container(
                margin: const EdgeInsets.only(bottom: 8),
                decoration: BoxDecoration(
                  color: isDark ? NfColors.surfaceDark : Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: isDark ? NfColors.hairlineDark : NfColors.hairlineLight,
                  ),
                ),
                child: ListTile(
                  dense: true,
                  leading: Icon(Icons.storefront_rounded, color: mood.accent),
                  title: Text(
                    entry.$1.name,
                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                  ),
                  subtitle: Text(
                    '${entry.$3} produk cocok${entry.$2 > 0 ? ' • ${entry.$2.toStringAsFixed(1)} km' : ''}',
                    style: const TextStyle(fontSize: 11.5),
                  ),
                  trailing: TextButton(
                    onPressed: () {
                      NfMotion.tap();
                      vm.selectBranch(entry.$1.id);
                    },
                    child: const Text('Pindah'),
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _buildStoreFooter(
    ShopViewModel vm,
    NfCategoryMood mood,
    bool isDark,
    double bottomPad,
  ) {
    final muted = isDark ? NfColors.mutedDark : NfColors.mutedLight;
    final accent = isDark ? NfColors.mint : NfColors.forest;

    return Padding(
      padding: EdgeInsets.fromLTRB(16, 18, 16, bottomPad),
      child: Center(
        child: InkWell(
          borderRadius: BorderRadius.circular(99),
          onTap: () {
            NfMotion.tap();
            CatalogSettingsSheet.show(
              context,
              shopVm: vm,
              onToggleTheme: widget.onToggleTheme,
              memberPhone: widget.authViewModel.member?.phone ?? '',
              onRequestRelogin: _reloginNow,
              onOpenOrderCode: _openOrderByCode,
            );
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'NutriFresh • Segar setiap hari',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 11.4,
                    fontWeight: FontWeight.w700,
                    color: muted,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Profil toko, lokasi & sosmed  ›',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: accent.withValues(alpha: 0.88),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Color _bannerThemeColor(String theme, NfCategoryMood fallback) {
    switch (theme) {
      case 'red':
      case 'rose':
        return const Color(0xFFB4322B);
      case 'amber':
        return const Color(0xFFB45309);
      case 'brown':
        return const Color(0xFF7C3F23);
      case 'blue':
        return const Color(0xFF1D4ED8);
      case 'berry':
      case 'indigo':
        return const Color(0xFF6D28D9);
      case 'teal':
        return const Color(0xFF0F766E);
      case 'green':
      default:
        return fallback.accent;
    }
  }

  void _handleBannerTap(PromoBannerSlide slide, ShopViewModel vm) {
    NfMotion.tap();
    final act = slide.actionType.trim().toLowerCase();
    final tgt = slide.actionTarget.trim();
    if (act == 'product' && tgt.isNotEmpty) {
      final match = vm.allProducts.where((p) => p.id == tgt).toList();
      if (match.isNotEmpty) {
        _openProductDetail(match.first, heroPrefix: 'banner');
        return;
      }
      _searchCtrl.text = tgt;
      vm.setSearchQuery(tgt);
      return;
    }
    if (act == 'category' && tgt.isNotEmpty) {
      final low = tgt.toLowerCase();
      if (low.contains('parsel') || low.contains('parcel') || low.contains('gift')) {
        _selectTab(1);
      } else if (low.contains('obral') || low.contains('promo')) {
        vm.selectCategory('promo');
      } else if (low.contains('jus')) {
        vm.selectCategory('jus');
      } else if (low.contains('durian')) {
        vm.selectCategory('durian');
      } else if (low.contains('impor')) {
        vm.selectCategory('impor');
      } else if (low.contains('lokal')) {
        vm.selectCategory('lokal');
      } else if (low.contains('potong') || low.contains('pack')) {
        vm.selectCategory('potong');
      } else {
        vm.selectCategory('all');
      }
      return;
    }
    if (act == 'search' && tgt.isNotEmpty) {
      _searchCtrl.text = tgt;
      vm.setSearchQuery(tgt);
      return;
    }
    if (act == 'promo' || act == 'obral') {
      vm.selectCategory('promo');
    } else if (act == 'parcel' || act == 'parsel') {
      _selectTab(1);
    } else if (act == 'whatsapp') {
      final msg = tgt.isNotEmpty
          ? tgt
          : 'Halo NutriFresh, saya tertarik promo: ${slide.title}';
      nfOpenExternalUrl(
        context,
        'https://wa.me/${vm.settings.cleanWaDigits}?text=${Uri.encodeComponent(msg)}',
        fallbackError: 'Tidak dapat membuka WhatsApp di perangkat ini.',
      );
    } else if (act == 'member_rewards' || act == 'rewards' || act == 'member') {
      setState(() => _memberTargetSubTab = 'rewards');
      _selectTab(3);
    } else if (act == 'catalog') {
      vm.selectCategory('all');
      _homeScrollCtrl.animateTo(
        vm.settings.bannerHeight,
        duration: const Duration(milliseconds: 360),
        curve: Curves.easeOutCubic,
      );
    } else if (vm.promoProducts.isNotEmpty) {
      vm.selectCategory('promo');
    }
  }

  /// Banner promo full-bleed **sampai ujung atas (`y = 0`) tanpa pita putih kaku**:
  /// - Foto mengalir penuh di sisi kanan dengan 1 `ShaderMask` horizontal lembut (kiri → kanan)
  ///   sehingga tepi atas tidak pernah tampak terpotong pita putih.
  /// - Menghormati `theme` tiap slide, `visualMode` (`poster`, `cutout`, `bg_overlay`), `bgZoom` (`1.0–1.8`),
  ///   `cutoutScale`, `cutoutOffsetY`, dan tinggi dinamis POS (`bannerSize`).
  Widget _buildFullBleedBanner(
    ShopViewModel vm,
    NfCategoryMood mood,
    double headerH,
  ) {
    final slides = _effectiveSlides(vm);
    final bannerH = vm.settings.bannerHeight;
    final totalH = headerH + bannerH;

    return ClipRect(
      child: AnimatedContainer(
        duration: NfMotion.d(const Duration(milliseconds: 380)),
        curve: NfMotion.glide,
        height: totalH,
        width: double.infinity,
        child: Stack(
        fit: StackFit.expand,
        children: [
          PageView.builder(
            controller: _bannerCtrl,
            itemCount: slides.length,
            onPageChanged: (idx) => setState(() => _bannerPage = idx),
            itemBuilder: (_, idx) {
              final s = slides[idx];
              final hasImg = s.imageUrl.trim().isNotEmpty;
              final isPoster = hasImg && s.visualMode == 'poster';
              final isCutout = hasImg && s.visualMode == 'cutout';
              final gradStart = s.theme.isNotEmpty
                  ? _bannerThemeColor(s.theme, mood)
                  : mood.accent;
              final gradEnd = Color.lerp(gradStart, NfColors.obsidian, 0.32)!;
              final alignX = ((s.bgPosX / 50.0) - 1.0).clamp(-1.0, 1.0);
              final alignY = ((s.bgPosY / 50.0) - 1.0).clamp(-1.0, 1.0);

              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => _handleBannerTap(s, vm),
                child: AnimatedContainer(
                  duration: NfMotion.d(const Duration(milliseconds: 780)),
                  curve: Curves.easeInOutCubic,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [gradStart, gradEnd],
                    ),
                  ),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (isPoster) ...[
                        // Opsi 1: latar flyer diburamkan penuh agar tanpa batas kosong,
                        // lalu flyer utama tampil utuh 100% (BoxFit.contain) di bawah bar atas!
                        Positioned.fill(
                          child: ImageFiltered(
                            imageFilter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                            child: Transform.scale(
                              scale: 1.12,
                              child: NfFruitImage(
                                url: s.imageUrl,
                                fit: BoxFit.cover,
                                placeholderColor: gradStart,
                                accentColor: Colors.white,
                                loaderSize: 28,
                                hidePlaceholderOnError: true,
                              ),
                            ),
                          ),
                        ),
                        Positioned.fill(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [
                                  gradStart.withValues(alpha: 0.48),
                                  Colors.black.withValues(alpha: 0.22),
                                  gradEnd.withValues(alpha: 0.42),
                                ],
                              ),
                            ),
                          ),
                        ),
                        Positioned(
                          top: headerH + 6,
                          left: 10,
                          right: 10,
                          bottom: 22,
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(14),
                            child: NfFruitImage(
                              url: s.imageUrl,
                              fit: BoxFit.contain,
                              placeholderColor: Colors.transparent,
                              accentColor: Colors.white,
                              loaderSize: 32,
                              hidePlaceholderOnError: true,
                            ),
                          ),
                        ),
                      ] else if (isCutout) ...[
                        Positioned(
                          top: headerH + 6 + s.cutoutOffsetY,
                          bottom: 6 - s.cutoutOffsetY,
                          right: 8,
                          width: MediaQuery.sizeOf(context).width * 0.42,
                          child: Transform.scale(
                            scale: (s.cutoutScale / 100.0).clamp(0.55, 1.65),
                            child: NfFruitImage(
                              url: s.imageUrl,
                              fit: BoxFit.contain,
                              placeholderColor: Colors.transparent,
                              accentColor: Colors.white,
                              loaderSize: 28,
                              hidePlaceholderOnError: true,
                            ),
                          ),
                        ),
                      ] else if (hasImg) ...[
                        // Foto latar di-clip rapat & diberi fade lembut 3 sisi (kiri, atas, bawah)
                        // agar tidak pernah ada garis/latar putih bocor di tepi atas atau bawah banner!
                        Positioned(
                          top: headerH - 6,
                          bottom: 0,
                          right: 0,
                          width: MediaQuery.sizeOf(context).width * 0.56,
                          child: ClipRect(
                            child: ShaderMask(
                              blendMode: BlendMode.dstIn,
                              shaderCallback: (rect) => const LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                stops: [0.0, 0.24, 0.72, 1.0],
                                colors: [
                                  Colors.transparent,
                                  Colors.black,
                                  Colors.black,
                                  Colors.transparent,
                                ],
                              ).createShader(rect),
                              child: ShaderMask(
                                blendMode: BlendMode.dstIn,
                                shaderCallback: (rect) => const LinearGradient(
                                  begin: Alignment.centerLeft,
                                  end: Alignment.centerRight,
                                  stops: [0.0, 0.30, 0.65, 1.0],
                                  colors: [
                                    Colors.transparent,
                                    Color(0x99000000),
                                    Color(0xF5000000),
                                    Colors.black,
                                  ],
                                ).createShader(rect),
                                child: Transform.scale(
                                  scale: ((s.bgZoom / 100.0) * 1.06).clamp(1.06, 1.85),
                                  alignment: Alignment(alignX, alignY),
                                  child: NfFruitImage(
                                    url: s.imageUrl,
                                    fit: BoxFit.cover,
                                    alignment: Alignment(alignX, alignY),
                                    placeholderColor: Colors.transparent,
                                    accentColor: Colors.white,
                                    loaderSize: 28,
                                    hidePlaceholderOnError: true,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        // Scrim atas & bawah menyatu dengan gradasi banner
                        Positioned.fill(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                stops: const [0.0, 0.42, 0.80, 1.0],
                                colors: [
                                  gradStart.withValues(alpha: 0.85),
                                  gradStart.withValues(alpha: 0.04),
                                  gradEnd.withValues(alpha: 0.16),
                                  gradEnd.withValues(alpha: 0.72),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ] else ...[
                      Positioned(
                        right: -36,
                        top: headerH * 0.4,
                        width: 190,
                        height: 190,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: RadialGradient(
                              colors: [
                                Colors.white.withValues(alpha: 0.22),
                                Colors.white.withValues(alpha: 0.0),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const CustomPaint(
                        painter: NfBotanicalLineArtPainter(opacity: 0.16),
                      ),
                    ],
                    if (!isPoster)
                      Padding(
                        padding: EdgeInsets.fromLTRB(
                          20,
                          headerH + 14,
                          hasImg ? MediaQuery.sizeOf(context).width * 0.40 : 20,
                          24,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            if (s.badge.isNotEmpty)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 9,
                                  vertical: 3.5,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.20),
                                  borderRadius: BorderRadius.circular(99),
                                ),
                                child: Text(
                                  s.badge,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 0.8,
                                  ),
                                ),
                              ),
                            const SizedBox(height: 8),
                            Text(
                              s.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: bannerH < 150 ? 18 : 21,
                                height: 1.12,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.5,
                              ),
                            ),
                            if (s.subtitle.isNotEmpty && bannerH >= 150) ...[
                              const SizedBox(height: 5),
                              Text(
                                s.subtitle,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.88),
                                  fontSize: 11.8,
                                  height: 1.32,
                                ),
                              ),
                            ],
                            if (s.ctaText.isNotEmpty && bannerH >= 170) ...[
                              const SizedBox(height: 10),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 11,
                                  vertical: 5,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(99),
                                ),
                                child: Text(
                                  '${s.ctaText} →',
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w800,
                                    color: mood.accent,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    if (s.promoChip.isNotEmpty)
                      Positioned(
                        top: headerH + 10,
                        right: 14,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3.5,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFACC15),
                            borderRadius: BorderRadius.circular(99),
                          ),
                          child: Text(
                            s.promoChip,
                            style: const TextStyle(
                              color: Color(0xFF1F2937),
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
          if (slides.length > 1)
            Positioned(
              left: 0,
              right: 0,
              bottom: 10,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (var i = 0; i < slides.length; i++)
                    AnimatedContainer(
                      duration: NfMotion.fast,
                      margin: const EdgeInsets.symmetric(horizontal: 3),
                      width: _bannerPage == i ? 20 : 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: _bannerPage == i
                            ? Colors.white
                            : Colors.white.withValues(alpha: 0.44),
                        borderRadius: BorderRadius.circular(99),
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
      ),
    );
  }

  ({IconData icon, Color fg, Color bgLight, Color bgDark}) _orderBadgeVisual(
    OnlineOrderSummary ord,
    NfCategoryMood mood,
  ) {
    final low = ord.status.toLowerCase();
    if (ord.isCancelled) {
      return (
        icon: Icons.cancel_rounded,
        fg: const Color(0xFFDC2626),
        bgLight: const Color(0xFFFEE2E2),
        bgDark: const Color(0xFF3A1616),
      );
    }
    if (ord.isCompleted) {
      return (
        icon: Icons.check_circle_rounded,
        fg: NfColors.emerald,
        bgLight: const Color(0xFFDCFCE7),
        bgDark: const Color(0xFF103020),
      );
    }
    if (low.contains('diantar') || low.contains('kurir')) {
      return (
        icon: Icons.delivery_dining_rounded,
        fg: NfColors.sky,
        bgLight: const Color(0xFFE0F2FE),
        bgDark: const Color(0xFF102A3A),
      );
    }
    if (ord.needsPayment) {
      return (
        icon: Icons.payments_rounded,
        fg: NfColors.amber,
        bgLight: const Color(0xFFFEF3C7),
        bgDark: const Color(0xFF36270B),
      );
    }
    if (ord.isParcelPo) {
      return (
        icon: Icons.card_giftcard_rounded,
        fg: NfColors.berry,
        bgLight: const Color(0xFFEDE9FE),
        bgDark: const Color(0xFF261A3D),
      );
    }
    if (ord.isWaitingWeigh) {
      return (
        icon: Icons.scale_rounded,
        fg: const Color(0xFF0D9488),
        bgLight: const Color(0xFFCCFBF1),
        bgDark: const Color(0xFF0E2F2D),
      );
    }
    return (
      icon: Icons.shopping_bag_rounded,
      fg: mood.accent,
      bgLight: mood.lightBg,
      bgDark: mood.darkBg,
    );
  }

  Future<void> _showQuickReviewSheet(
    ShopViewModel vm,
    OnlineOrderSummary ord,
    MemberAccount? member, {
    int initialStars = 5,
  }) async {
    const tags = ['Manis', 'Segar', 'Timbangan pas', 'Pengiriman cepat', 'Rapi'];
    int stars = initialStars.clamp(1, 5);
    final selectedTags = <String>{'Segar'};
    final commentCtrl = TextEditingController();
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) {
          final isDark = Theme.of(ctx).brightness == Brightness.dark;
          return Padding(
            padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
            child: Container(
              padding: const EdgeInsets.fromLTRB(18, 14, 18, 20),
              decoration: BoxDecoration(
                color: isDark ? NfColors.surfaceDark : Colors.white,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
              ),
              child: SafeArea(
                top: false,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'Beri Rating #${ord.orderCode}',
                        style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          for (var i = 1; i <= 5; i++)
                            IconButton(
                              onPressed: () => setS(() => stars = i),
                              icon: Icon(
                                i <= stars ? Icons.star_rounded : Icons.star_outline_rounded,
                                size: 36,
                                color: NfColors.gold,
                              ),
                            ),
                        ],
                      ),
                      Wrap(
                        spacing: 7,
                        runSpacing: 7,
                        children: [
                          for (final t in tags)
                            FilterChip(
                              label: Text(t, style: const TextStyle(fontSize: 11.5)),
                              selected: selectedTags.contains(t),
                              onSelected: (v) => setS(() {
                                if (v) {
                                  selectedTags.add(t);
                                } else {
                                  selectedTags.remove(t);
                                }
                              }),
                            ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: commentCtrl,
                        maxLines: 2,
                        decoration: InputDecoration(
                          isDense: true,
                          labelText: 'Ulasan Singkat (opsional)',
                          hintText: 'Contoh: Buahnya manis, segar, timbangan pas',
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      NfPrimaryButton(
                        label: 'Kirim Ulasan ($stars ★)',
                        height: 46,
                        accentColor: NfColors.emerald,
                        onPressed: () => Navigator.of(ctx).pop(true),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
    final comment = commentCtrl.text.trim();
    WidgetsBinding.instance.addPostFrameCallback((_) => commentCtrl.dispose());
    if (saved != true || !mounted) return;
    final bonus = await vm.submitOrderReview(
      order: ord,
      rating: stars,
      tags: selectedTags.toList(growable: false),
      comment: comment,
      reviewerName: member?.name ?? 'Pelanggan',
      phone: member?.phone ?? '',
    );
    if (!mounted) return;
    NfMotion.success();
    NfToast.show(
      context,
      bonus > 0
          ? 'Terima kasih! Ulasan tersimpan (+$bonus poin member).'
          : 'Terima kasih! Ulasan Anda sudah tersimpan.',
      isSuccess: true,
    );
  }

  Widget _buildOrdersTab(
    ShopViewModel vm,
    NfCategoryMood mood,
    MemberAccount? member,
    bool isDark,
    double topPad,
    double bottomInset,
  ) {
    final visibleOrders = vm.orders
        .where((o) =>
            _ordersTab == 'active' ? !o.isDoneOrCancelled : o.isDoneOrCancelled)
        .toList(growable: false);

    return NfFruitPullRefresh(
      color: mood.accent,
      edgeOffset: topPad,
      onRefresh: () => vm.refreshOrders(
        phone: member?.phone ?? '',
        silent: true,
      ),
      child: ListView(
        physics: const BouncingScrollPhysics(
          parent: AlwaysScrollableScrollPhysics(),
        ),
        padding: EdgeInsets.fromLTRB(16, topPad + 12, 16, bottomInset + 120),
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Aktivitas & Pesanan',
                  style: Theme.of(context).textTheme.headlineMedium,
                ),
              ),
              NfPressScale(
                onTap: () => NotificationInboxSheet.show(
                  context,
                  shopVm: vm,
                  onTapOrder: _openOrderByCode,
                ),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                  decoration: BoxDecoration(
                    color: isDark ? NfColors.elevatedDark : const Color(0xFFECFDF5),
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.notifications_rounded,
                        size: 14,
                        color: isDark ? NfColors.mint : NfColors.emerald,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        'Inbox',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                          color: isDark ? NfColors.mint : NfColors.emerald,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (!kIsWeb && !_notifGranted) ...[
            NfPressScale(
              scale: 0.985,
              onTap: () async {
                final ok = await NfPermissionHelper.ensureNotification(context);
                if (mounted && ok) await _refreshNotifPermissionState();
              },
              child: Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
                decoration: BoxDecoration(
                  color: isDark
                      ? const Color(0xFF1A2A22)
                      : const Color(0xFFECFDF5),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: NfColors.emerald.withValues(alpha: 0.35),
                  ),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: NfColors.emerald.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(
                        Icons.notifications_active_rounded,
                        size: 18,
                        color: NfColors.emerald,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Notifikasi pesanan belum aktif',
                            style: TextStyle(
                              fontSize: 12.2,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Text(
                            'Aktifkan agar langsung tahu saat buah ditimbang & kurir OTW',
                            style: TextStyle(
                              fontSize: 11,
                              color: isDark
                                  ? NfColors.mutedDark
                                  : NfColors.mutedLight,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: NfColors.emerald,
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: const Text(
                        'Aktifkan',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
          if (member != null) ...[
            NfPressScale(
              scale: 0.985,
              onTap: () {
                setState(() => _memberTargetSubTab = 'rewards');
                _selectTab(3);
              },
              child: Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: isDark ? NfColors.surfaceDark : Colors.white,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: isDark ? NfColors.hairlineDark : const Color(0xFFE5ECE7),
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: isDark ? 0.18 : 0.04),
                      blurRadius: 12,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    Container(
                      width: 46,
                      height: 46,
                      decoration: const BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [Color(0xFF38BDF8), Color(0xFF00A859)],
                        ),
                      ),
                      child: const Icon(
                        Icons.card_giftcard_rounded,
                        color: Color(0xFFFDE047),
                        size: 24,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Kamu punya ${member.points} Poin sekarang',
                            style: const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Tukarkan poin untuk voucher belanja buah segar!',
                            style: TextStyle(
                              fontSize: 11.4,
                              color: isDark ? NfColors.mutedDark : NfColors.mutedLight,
                            ),
                          ),
                          const SizedBox(height: 5),
                          const Text(
                            'Jelajahi & Tukar Poin →',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              color: NfColors.sky,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
          NfSlidingSegment(
            options: const ['active', 'done'],
            labels: const ['Sedang Berjalan', 'Riwayat'],
            selected: _ordersTab,
            accentColor: mood.accent,
            onSelect: (v) => setState(() => _ordersTab = v),
          ),
          const SizedBox(height: 14),
          if (vm.needsMemberRelogin) ...[
            Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
              decoration: BoxDecoration(
                color: isDark
                    ? const Color(0xFF3B2808)
                    : const Color(0xFFFFFBEB),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: isDark
                      ? const Color(0xFF854D0E)
                      : const Color(0xFFFCD34D),
                ),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.lock_clock_rounded,
                    size: 18,
                    color: Color(0xFFD97706),
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      'Sesi member habis. Masuk ulang 1× untuk menampilkan riwayat belanja dari web.',
                      style: TextStyle(
                        fontSize: 11.4,
                        fontWeight: FontWeight.w700,
                        color: isDark
                            ? const Color(0xFFFDE68A)
                            : const Color(0xFF92400E),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFFD97706),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      minimumSize: Size.zero,
                    ),
                    onPressed: _reloginNow,
                    child: const Text(
                      'Masuk',
                      style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800),
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (vm.isLoadingOrders && vm.orders.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 48),
              child: Center(
                child: NfFruitMorphLoader(
                  size: 44,
                  color: mood.accent,
                  label: 'Memuat riwayat pesanan...',
                ),
              ),
            )
          else if (visibleOrders.isEmpty)
            Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: isDark ? NfColors.surfaceDark : Colors.white,
                borderRadius: BorderRadius.circular(22),
                border: Border.all(
                  color: isDark ? NfColors.hairlineDark : NfColors.hairlineLight,
                ),
              ),
              child: Column(
                children: [
                  Icon(
                    Icons.receipt_long_outlined,
                    size: 40,
                    color: mood.accent.withValues(alpha: 0.7),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    _ordersTab == 'active'
                        ? 'Belum ada pesanan berjalan.'
                        : 'Belum ada riwayat pesanan selesai.',
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Pesanan buah & PO parsel Anda akan muncul di sini beserta status timbang, resi, & tombol bayar.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 12.5,
                      color: isDark ? NfColors.mutedDark : NfColors.mutedLight,
                    ),
                  ),
                ],
              ),
            )
          else
            for (final ord in visibleOrders)
              NfPressScale(
                scale: 0.985,
                onTap: () => Navigator.of(context).push(
                  NfMotion.glideRoute<void>(
                    OrderDetailPage(
                      orderCode: ord.orderCode,
                      shopVm: vm,
                      mood: mood,
                      memberPhone: member?.phone ?? '',
                      senderName: member?.name ?? '',
                      onReordered: () {
                        _selectTab(0);
                        WidgetsBinding.instance.addPostFrameCallback((_) {
                          if (mounted) _openCartSheet();
                        });
                      },
                      onReorderParcel: () => _selectTab(1),
                    ),
                  ),
                ),
                child: Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: isDark ? NfColors.surfaceDark : Colors.white,
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(
                    width: ord.needsPayment ? 1.8 : 1,
                    color: ord.needsPayment
                        ? NfColors.amber
                        : (isDark
                            ? NfColors.hairlineDark
                            : NfColors.hairlineLight),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Builder(
                      builder: (_) {
                        final badge = _orderBadgeVisual(ord, mood);
                        return Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              width: 42,
                              height: 42,
                              decoration: BoxDecoration(
                                color: isDark ? badge.bgDark : badge.bgLight,
                                shape: BoxShape.circle,
                              ),
                              child: Icon(
                                badge.icon,
                                size: 21,
                                color: badge.fg,
                              ),
                            ),
                            const SizedBox(width: 11),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          '#${ord.orderCode}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w800,
                                            fontSize: 13.8,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 9,
                                          vertical: 3.5,
                                        ),
                                        decoration: BoxDecoration(
                                          color: badge.fg.withValues(
                                            alpha: isDark ? 0.26 : 0.12,
                                          ),
                                          borderRadius:
                                              BorderRadius.circular(99),
                                        ),
                                        child: Text(
                                          ord.status,
                                          style: TextStyle(
                                            fontSize: 10.6,
                                            fontWeight: FontWeight.w800,
                                            color: isDark
                                                ? Color.lerp(
                                                    badge.fg,
                                                    Colors.white,
                                                    0.45,
                                                  )!
                                                : badge.fg,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    '${ord.createdAt.isNotEmpty ? '${NfTime.formatDateTime(ord.createdAt)} • ' : ''}${ord.itemCount} item • ${ord.paymentMethod}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11.4,
                                      color: isDark
                                          ? NfColors.mutedDark
                                          : NfColors.mutedLight,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                    if (ord.itemSummaries.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      for (final s in ord.itemSummaries.take(3))
                        Text(
                          '• $s',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12),
                        ),
                    ],
                    const SizedBox(height: 10),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          ord.isDoneOrCancelled || ord.needsPayment
                              ? 'Total Akhir'
                              : 'Estimasi Total',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: isDark
                                ? NfColors.mutedDark
                                : NfColors.mutedLight,
                          ),
                        ),
                        Text(
                          formatRupiah(ord.grandTotal),
                          style: TextStyle(
                            fontSize: 16.5,
                            fontWeight: FontWeight.w800,
                            color: isDark ? NfColors.mint : NfColors.inkLight,
                          ),
                        ),
                      ],
                    ),
                    if (ord.isWaitingWeigh) ...[
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: (isDark ? Colors.white : mood.accent)
                              .withValues(alpha: 0.06),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Row(
                          children: [
                            Icon(Icons.scale_outlined, size: 16),
                            SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Menunggu toko menimbang buah. QRIS / rekening transfer muncul setelah total final siap.',
                                style: TextStyle(fontSize: 11.5),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    if (ord.needsPayment) ...[
                      const SizedBox(height: 12),
                      NfPrimaryButton(
                        label: ord.isCod
                            ? 'Setuju & ${ord.deliveryMode == 'Ambil di Toko' ? 'Siapkan di Toko' : 'Kirim (COD)'}'
                            : 'Bayar Sekarang (${formatRupiah(ord.grandTotal)})',
                        height: 46,
                        isLoading: _approvingOrderCode == ord.orderCode,
                        accentColor:
                            ord.isCod ? mood.accent : const Color(0xFFB45309),
                        onPressed: () async {
                          if (ord.isCod) {
                            setState(() => _approvingOrderCode = ord.orderCode);
                            try {
                              await vm.approveCodOrder(
                                ord,
                                phone: member?.phone ?? '',
                              );
                              if (!mounted) return;
                              NfMotion.success();
                              NfToast.show(
                                context,
                                'Pesanan disetujui! Toko segera menyiapkan buah Anda.',
                                isSuccess: true,
                              );
                            } catch (e) {
                              if (!mounted) return;
                              NfToast.show(context, 'Gagal: $e', isError: true);
                            } finally {
                              if (mounted) {
                                setState(() => _approvingOrderCode = null);
                              }
                            }
                          } else {
                            OrderPaymentSheet.show(
                              context,
                              order: ord,
                              settings: vm.settings,
                              shopVm: vm,
                              memberPhone: member?.phone ?? '',
                            );
                          }
                        },
                      ),
                    ] else if (ord.isCompleted) ...[
                      const SizedBox(height: 10),
                      Builder(
                        builder: (_) {
                          final rev = vm.reviewForOrder(ord.orderCode);
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: rev != null
                                ? Row(
                                    children: [
                                      for (var s = 1; s <= 5; s++)
                                        Icon(
                                          s <= rev.rating
                                              ? Icons.star_rounded
                                              : Icons.star_outline_rounded,
                                          size: 18,
                                          color: NfColors.gold,
                                        ),
                                      const SizedBox(width: 6),
                                      Text(
                                        'Sudah diulas',
                                        style: TextStyle(
                                          fontSize: 11.2,
                                          fontWeight: FontWeight.w700,
                                          color: isDark
                                              ? NfColors.mutedDark
                                              : NfColors.mutedLight,
                                        ),
                                      ),
                                    ],
                                  )
                                : Row(
                                    children: [
                                      for (var s = 1; s <= 5; s++)
                                        GestureDetector(
                                          onTap: () {
                                            NfMotion.tap();
                                            _showQuickReviewSheet(
                                              vm,
                                              ord,
                                              member,
                                              initialStars: s,
                                            );
                                          },
                                          child: Padding(
                                            padding: const EdgeInsets.only(
                                              right: 4,
                                            ),
                                            child: Icon(
                                              Icons.star_rounded,
                                              size: 23,
                                              color: isDark
                                                  ? Colors.white.withValues(
                                                      alpha: 0.22,
                                                    )
                                                  : const Color(0xFFD1D5DB),
                                            ),
                                          ),
                                        ),
                                      const SizedBox(width: 4),
                                      Text(
                                        'Beri rating',
                                        style: TextStyle(
                                          fontSize: 11.2,
                                          fontWeight: FontWeight.w700,
                                          color: isDark
                                              ? NfColors.mutedDark
                                              : NfColors.mutedLight,
                                        ),
                                      ),
                                    ],
                                  ),
                          );
                        },
                      ),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                minimumSize: const Size.fromHeight(38),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                              onPressed: () => DigitalReceiptSheet.show(
                                context,
                                order: ord,
                                settings: vm.settings,
                                shopVm: vm,
                              ),
                              icon: const Icon(Icons.receipt_long_rounded, size: 15),
                              label: const Text(
                                'Lihat Resi',
                                style: TextStyle(fontSize: 11.8),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: FilledButton.icon(
                              style: FilledButton.styleFrom(
                                backgroundColor: NfColors.sky,
                                foregroundColor: Colors.white,
                                minimumSize: const Size.fromHeight(38),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                              onPressed: () async {
                                if (ord.isParcelPo) {
                                  vm.reorderParcelOrder(ord);
                                  _selectTab(1);
                                  return;
                                }
                                final (added, skipped) =
                                    await vm.reorderRegularItems(ord);
                                if (!mounted) return;
                                NfToast.show(
                                  context,
                                  added > 0
                                      ? '$added item ditambahkan ke keranjang${skipped > 0 ? ' ($skipped habis)' : ''}.'
                                      : 'Produk pesanan ini sedang tidak tersedia.',
                                  isSuccess: added > 0,
                                  isError: added == 0,
                                );
                                if (added > 0) _openCartSheet();
                              },
                              icon: const Icon(Icons.refresh_rounded, size: 16),
                              label: const Text(
                                'Pesan Ulang →',
                                style: TextStyle(fontSize: 11.8, fontWeight: FontWeight.w800),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              ),
        ],
      ),
    );
  }

  Widget _buildMemberTab(
    ShopViewModel vm,
    NfCategoryMood mood,
    MemberAccount? member,
    bool isDark,
    double topPad,
  ) {
    return MemberPortalView(
      shopVm: vm,
      authVm: widget.authViewModel,
      mood: mood,
      topPad: topPad,
      member: member,
      initialSubTab: _memberTargetSubTab,
      onToggleTheme: widget.onToggleTheme,
      onLogoutToAuth: _reloginNow,
      onOpenGuestAuth: (mode) async {
        await _openMemberAuth(initialMode: mode);
      },
      onRequestRelogin: _reloginNow,
      onOpenOrderCode: _openOrderByCode,
      onRefreshSessionAfterPinChange: (phone, newPin) =>
          widget.authViewModel.refreshSessionAfterPinChange(
        phone: phone,
        newPin: newPin,
      ),
      onUseVoucherInCart: (voucher) {
        vm.selectVoucher(voucher);
        _selectTab(0);
        if (vm.cartItemCount > 0) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _openCartSheet();
          });
        } else {
          NfToast.show(
            context,
            'Voucher ${voucher.voucherCode} dipilih! Tambahkan buah ke keranjang untuk memakainya.',
            isSuccess: true,
          );
        }
      },
      onMemberUpdated: (synced) {
        widget.authViewModel.updateMemberFromPortal(synced);
        _syncPushPhoneIfReady();
      },
    );
  }
}

class _ProductGridCard extends StatelessWidget {
  const _ProductGridCard({
    required this.product,
    required this.cartItem,
    required this.heroTag,
    required this.accent,
    required this.categoryAccent,
    required this.isDark,
    required this.onTap,
    required this.onOpenQuickSheet,
    required this.onStepCart,
  });

  final CatalogProduct product;
  final CartItem? cartItem;
  final String heroTag;
  final Color accent;
  final Color categoryAccent;
  final bool isDark;
  final VoidCallback onTap;
  final VoidCallback onOpenQuickSheet;
  final ValueChanged<int> onStepCart;

  @override
  Widget build(BuildContext context) {
    final inCart = cartItem != null;
    final radius = BorderRadius.circular(22);

    return NfPressScale(
      onTap: onTap,
      child: Container(
        decoration: BoxDecoration(
          color: isDark ? NfColors.surfaceDark : Colors.white,
          borderRadius: radius,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.25 : 0.05),
              blurRadius: 16,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        // Border digambar lewat foregroundDecoration agar SELALU mulus di atas foto (tidak terpotong/hilang sisi)!
        foregroundDecoration: BoxDecoration(
          borderRadius: radius,
          border: Border.all(
            width: inCart ? 2.0 : 1.0,
            color: inCart
                ? (isDark ? NfColors.mint : accent)
                : (isDark ? NfColors.hairlineDark : NfColors.hairlineLight),
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Hero(
                    tag: heroTag,
                    child: NfFruitImage(
                      url: product.imgUrl,
                      fit: BoxFit.cover,
                      placeholderColor:
                          isDark ? NfColors.elevatedDark : NfColors.ivory,
                      accentColor: accent,
                      loaderSize: 28,
                      fallbackIconSize: 34,
                    ),
                  ),
                  if (product.isPromo)
                    Positioned(
                      top: 8,
                      left: 8,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFB4322B),
                          borderRadius: BorderRadius.circular(99),
                        ),
                        child: Text(
                          product.discountPercent > 0
                              ? '-${product.discountPercent}%'
                              : 'OBRAL',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                  if (!product.isPromo &&
                      product.bundleQty >= 2 &&
                      product.bundlePrice > 0)
                    Positioned(
                      top: 8,
                      left: 8,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFF0F766E),
                          borderRadius: BorderRadius.circular(99),
                        ),
                        child: Text(
                          '${product.bundleQty}× ${(product.bundlePrice / 1000).round()}rb',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 9.8,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                  if (product.isPreOrderParcel ||
                      product.isDynamicPrice ||
                      product.isMadeToOrderJuice)
                    Positioned(
                      top: 8,
                      right: 8,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: product.isDynamicPrice
                              ? const Color(0xFFB45309)
                              : NfColors.forest,
                          borderRadius: BorderRadius.circular(99),
                        ),
                        child: Text(
                          product.isPreOrderParcel
                              ? 'Pre-Order'
                              : (product.isDynamicPrice
                                  ? 'Via WA'
                                  : 'Segar'),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 9.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                  // Identik web: `+` membuka Quick-Add sheet; bila sudah di keranjang berubah jadi stepper `− | qty | +`!
                  Positioned(
                    right: 8,
                    left: inCart ? 8 : null,
                    bottom: 8,
                    child: inCart
                        ? Container(
                            height: 34,
                            decoration: BoxDecoration(
                              color: isDark
                                  ? NfColors.elevatedDark.withValues(alpha: 0.96)
                                  : Colors.white,
                              borderRadius: BorderRadius.circular(99),
                              border: isDark
                                  ? Border.all(
                                      color: NfColors.mint.withValues(alpha: 0.32),
                                    )
                                  : null,
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.16),
                                  blurRadius: 10,
                                  offset: const Offset(0, 4),
                                ),
                              ],
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                InkWell(
                                  onTap: () => onStepCart(-1),
                                  borderRadius: BorderRadius.circular(99),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 6,
                                    ),
                                    child: Icon(
                                      Icons.remove_rounded,
                                      size: 16,
                                      color: isDark ? NfColors.mint : accent,
                                    ),
                                  ),
                                ),
                                Flexible(
                                  child: InkWell(
                                    onTap: onOpenQuickSheet,
                                    child: NfRollingText(
                                      text: cartItem!.displayQty,
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w800,
                                        color: isDark ? NfColors.mint : accent,
                                      ),
                                    ),
                                  ),
                                ),
                                InkWell(
                                  onTap: () => onStepCart(1),
                                  borderRadius: BorderRadius.circular(99),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 6,
                                    ),
                                    child: Icon(
                                      Icons.add_rounded,
                                      size: 16,
                                      color: isDark ? NfColors.mint : accent,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          )
                        : NfPressScale(
                            onTap: onOpenQuickSheet,
                            scale: 0.88,
                            child: Container(
                              width: 34,
                              height: 34,
                              decoration: BoxDecoration(
                                color: isDark
                                    ? NfColors.elevatedDark.withValues(alpha: 0.96)
                                    : Colors.white,
                                borderRadius: BorderRadius.circular(99),
                                border: isDark
                                    ? Border.all(
                                        color: NfColors.mint.withValues(alpha: 0.30),
                                      )
                                    : null,
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: 0.16),
                                    blurRadius: 10,
                                    offset: const Offset(0, 4),
                                  ),
                                ],
                              ),
                              child: Icon(
                                product.isPreOrderParcel
                                    ? Icons.card_giftcard_rounded
                                    : (product.isDynamicPrice
                                        ? Icons.chat_rounded
                                        : Icons.add_rounded),
                                size: product.isPreOrderParcel ||
                                        product.isDynamicPrice
                                    ? 17
                                    : 20,
                                color: isDark ? NfColors.mint : accent,
                              ),
                            ),
                          ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(11, 9, 11, 11),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 6,
                        height: 6,
                        decoration: BoxDecoration(
                          color: isDark
                              ? Color.lerp(categoryAccent, Colors.white, 0.45)!
                              : categoryAccent,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          product.displayCategory,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: isDark
                                ? Color.lerp(categoryAccent, Colors.white, 0.50)!
                                : categoryAccent,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 1),
                  Text(
                    product.cleanName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 3),
                  if (product.isPromo && product.origPrice > product.price)
                    Text(
                      formatRupiah(product.origPrice),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 10.5,
                        decoration: TextDecoration.lineThrough,
                        color: isDark ? NfColors.mutedDark : NfColors.mutedLight,
                      ),
                    ),
                  Text(
                    '${product.isDynamicPrice ? 'Mulai ' : ''}${formatRupiah(product.effectiveDisplayPrice)}/${product.displayPriceUnit}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                      color: isDark ? NfColors.mint : accent,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
