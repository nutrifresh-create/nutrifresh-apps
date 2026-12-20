import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/utils/qris_engine.dart';
import '../../../../core/widgets/nf_fruit_image.dart';
import '../../../../core/widgets/nf_fruit_loader.dart';
import '../../../../core/widgets/nf_glass.dart';
import '../../../../core/widgets/nf_pull_refresh.dart';
import '../../../../core/widgets/nf_wave_painter.dart';
import '../../../../domain/models/member_account.dart';
import '../../../../domain/models/store_models.dart';
import '../../auth/view_models/auth_view_model.dart';
import '../view_models/shop_view_model.dart';
import 'address_book_sheet.dart';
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

class _ShopShellViewState extends State<ShopShellView> {
  int _tabIndex = 0;
  int _prevTabIndex = 0;
  int _bannerPage = 0;
  int _ambientMoodIdx = 0;
  String _ordersTab = 'active'; // 'active' | 'done'
  String? _approvingOrderCode;
  bool _scrolledPastHero = false;

  final _searchCtrl = TextEditingController();
  final _searchFocus = FocusNode();
  final _homeScrollCtrl = ScrollController();
  final _bannerCtrl = PageController(viewportFraction: 1.0);
  final _parcelWizardCtrl = ParcelWizardController();

  Timer? _moodTimer;
  Timer? _bannerTimer;
  Timer? _pollTimer;
  Timer? _countdownTimer;
  String _obralCountdown = '';

  @override
  void initState() {
    super.initState();
    _searchFocus.addListener(_handleSearchFocus);
    _homeScrollCtrl.addListener(_handleHomeScroll);
    _updateObralCountdown();
    _bootData();
    _startAmbientTimers();
  }

  void _handleHomeScroll() {
    if (!_homeScrollCtrl.hasClients) return;
    final past = _homeScrollCtrl.offset > 165;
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
    if (next != _obralCountdown && mounted) {
      setState(() => _obralCountdown = next);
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
    if (member != null && tok.isNotEmpty) {
      final synced = await widget.shopViewModel.syncMemberPortal(
        phone: member.phone,
        sessionToken: tok,
      );
      if (mounted && synced != null) {
        await widget.authViewModel.updateMemberFromPortal(synced);
      }
    }
    _maybeShowBroadcastPopup();
  }

  Future<void> _maybeShowBroadcastPopup() async {
    final bc = widget.shopViewModel.settings.latestBroadcastPromo;
    if (bc == null || bc.title.isEmpty || !mounted) return;
    final seen = await widget.shopViewModel.readSeenBroadcastTitle();
    if (seen == bc.title || !mounted) return;
    await widget.shopViewModel.markBroadcastSeen(bc.title);
    await widget.shopViewModel.recordBroadcastNotification(bc);
    if (!mounted) return;
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: Text(bc.title, style: const TextStyle(fontWeight: FontWeight.w800)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (bc.imageUrl.startsWith('http'))
              ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: SizedBox(
                  height: 140,
                  width: double.infinity,
                  child: NfFruitImage(url: bc.imageUrl, fit: BoxFit.cover),
                ),
              ),
            if (bc.imageUrl.startsWith('http')) const SizedBox(height: 10),
            Text(bc.body, style: const TextStyle(fontSize: 13)),
          ],
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Tutup'),
          ),
        ],
      ),
    );
  }

  void _startAmbientTimers() {
    _moodTimer?.cancel();
    _moodTimer = Timer.periodic(const Duration(seconds: 7), (_) {
      if (!mounted || NfMotion.reducedMotion) return;
      if (widget.shopViewModel.activeCategoryKey == 'all' && _tabIndex == 0) {
        const amb = NfCategoryMood.naturalAmbient;
        setState(() {
          _ambientMoodIdx = (_ambientMoodIdx + 1) % amb.length;
        });
      }
    });

    _bannerTimer?.cancel();
    _bannerTimer = Timer.periodic(const Duration(seconds: 6), (_) {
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

    _pollTimer?.cancel();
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

    _countdownTimer?.cancel();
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
    _moodTimer?.cancel();
    _bannerTimer?.cancel();
    _pollTimer?.cancel();
    _countdownTimer?.cancel();
    _homeScrollCtrl.removeListener(_handleHomeScroll);
    _searchFocus.removeListener(_handleSearchFocus);
    _searchFocus.dispose();
    _searchCtrl.dispose();
    _homeScrollCtrl.dispose();
    _bannerCtrl.dispose();
    super.dispose();
  }

  List<PromoBannerSlide> _effectiveSlides(ShopViewModel vm) {
    final active = vm.activePromoSlides;
    if (active.isNotEmpty) return active;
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
        ),
      ),
    );
  }

  void _selectTab(int next) {
    if (next == _tabIndex) return;
    NfMotion.tap();
    FocusScope.of(context).unfocus();
    setState(() {
      _prevTabIndex = _tabIndex;
      _tabIndex = next;
    });
    if (next == 2) {
      widget.shopViewModel.refreshOrders(
        phone: widget.authViewModel.member?.phone ?? '',
        silent: true,
      );
    }
  }

  Future<void> _reloginNow() async {
    await widget.authViewModel.logout();
    if (!mounted) return;
    widget.onLogoutToAuth();
  }

  void _openCartSheet() {
    CartCheckoutSheet.show(
      context,
      shopVm: widget.shopViewModel,
      member: widget.authViewModel.member,
      onOpenOrdersTab: () => _selectTab(2),
      onRequestRelogin: _reloginNow,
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
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text('${item.name} (${item.displayQty}) disimpan.'),
              duration: const Duration(milliseconds: 1500),
            ),
          );
      },
      onRemoveFromCart: () => vm.removeCartItem(product.id),
    );
  }

  void _openProductWa(CatalogProduct product, ShopViewModel vm) {
    final msg =
        'Halo NutriFresh (${vm.activeBranch.shortName}), saya ingin tanya stok & harga ${product.cleanName}.';
    launchUrl(
      Uri.parse(
        'https://wa.me/${vm.settings.cleanWaDigits}?text=${Uri.encodeComponent(msg)}',
      ),
      mode: LaunchMode.externalApplication,
    );
  }

  void _openProductDetail(CatalogProduct product, {String heroPrefix = 'grid'}) {
    NfMotion.light();
    final heroTag = '${heroPrefix}_prod_img_${product.id}';
    Navigator.of(context).push(
      PageRouteBuilder<void>(
        transitionDuration: const Duration(milliseconds: 440),
        reverseTransitionDuration: const Duration(milliseconds: 340),
        pageBuilder: (_, __, ___) => ListenableBuilder(
          listenable: widget.shopViewModel,
          builder: (context, _) => ProductDetailPage(
            product: product,
            mood: NfCategoryMood.fromKey(product.moodKey),
            heroTag: heroTag,
            existingItem: widget.shopViewModel.findInCart(product.id),
            relatedProducts: widget.shopViewModel.relatedProducts(product),
            reviews: widget.shopViewModel.reviewsForProduct(product.cleanName),
            averageRating:
                widget.shopViewModel.averageRatingForProduct(product.cleanName),
            cartCount: widget.shopViewModel.cartItemCount,
            onOpenCart: _openCartSheet,
            onOpenParcel: () => _selectTab(1),
            onOpenWa: (p) => _openProductWa(p, widget.shopViewModel),
            onSelectRelated: (rp) => _openProductDetail(rp, heroPrefix: 'rel'),
            onSaveToCart: (item) {
              widget.shopViewModel.upsertCartItem(item);
              ScaffoldMessenger.of(context)
                ..hideCurrentSnackBar()
                ..showSnackBar(
                  SnackBar(
                    content: Text('${item.name} (${item.displayQty}) ditambahkan.'),
                    duration: const Duration(milliseconds: 1500),
                  ),
                );
            },
          ),
        ),
        transitionsBuilder: (_, animation, __, child) {
          final c = CurvedAnimation(parent: animation, curve: NfMotion.glide);
          return FadeTransition(opacity: c, child: child);
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final member = widget.authViewModel.member;

    return ListenableBuilder(
      listenable: widget.shopViewModel,
      builder: (context, _) {
        final vm = widget.shopViewModel;
        final mood = _displayMood(vm);
        final bgBase = isDark ? mood.darkBg : mood.lightBg;
        final bgAlt = isDark ? NfColors.obsidian : NfColors.ivory;
        final dir = _tabIndex >= _prevTabIndex ? 1.0 : -1.0;

        final activeOrders = vm.orders
            .where((o) => !o.isCancelled && !o.isCompleted)
            .toList(growable: false);
        final activeOrdCount = activeOrders.length;
        final isHomeHeroTop = _tabIndex == 0 &&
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
          final stickyHeaderH = topInset + (_tabIndex == 0 ? 156 : 108);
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

                // Konten tab dengan animasi Slide + Fade + Scale searah perpindahan
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 360),
                  switchInCurve: NfMotion.glide,
                  switchOutCurve: NfMotion.exit,
                  layoutBuilder: (currentChild, previousChildren) => Stack(
                    fit: StackFit.expand,
                    children: [
                      ...previousChildren,
                      if (currentChild != null) currentChild,
                    ],
                  ),
                  transitionBuilder: (child, anim) {
                    final isIncoming = child.key == ValueKey('tab_$_tabIndex');
                    final slideBegin = isIncoming
                        ? Offset(0.06 * dir, 0)
                        : Offset(-0.04 * dir, 0);
                    return FadeTransition(
                      opacity: anim,
                      child: SlideTransition(
                        position: Tween<Offset>(
                          begin: slideBegin,
                          end: Offset.zero,
                        ).animate(anim),
                        child: ScaleTransition(
                          scale: Tween<double>(begin: 0.985, end: 1.0)
                              .animate(anim),
                          child: child,
                        ),
                      ),
                    );
                  },
                  child: KeyedSubtree(
                    key: ValueKey('tab_$_tabIndex'),
                    child: switch (_tabIndex) {
                      0 => _buildHomeTab(vm, mood, isDark, stickyHeaderH),
                      1 => ParcelOrderView(
                          shopVm: vm,
                          mood: mood,
                          topPad: stickyHeaderH,
                          member: member,
                          wizardController: _parcelWizardCtrl,
                          onOrderSubmitted: () => _selectTab(2),
                          onRequestRelogin: _reloginNow,
                        ),
                      2 => _buildOrdersTab(
                          vm,
                          mood,
                          member,
                          isDark,
                          stickyHeaderH,
                        ),
                      _ => _buildMemberTab(
                          vm,
                          mood,
                          member,
                          isDark,
                          stickyHeaderH,
                        ),
                    },
                  ),
                ),

                // Pil Keranjang Belanja <-> Pil Status Pesanan Aktif (selalu terpasang di Tab 0 agar animasi keluar-masuk tidak terpotong!)
                if (_tabIndex == 0)
                  Positioned(
                    left: 14,
                    right: 14,
                    bottom: dockBottomPad + 8,
                    child: NfFloatingStatusPill(
                      cartItemCount: vm.cartItemCount,
                      cartSubtotal: vm.cartSubtotal,
                      freeShippingMinOrder: vm.settings.freeShippingMinOrder,
                      activeOrders: activeOrders,
                      accentColor: mood.accent,
                      onTapCart: _openCartSheet,
                      onTapOrders: () => _selectTab(2),
                    ),
                  ),

                // Header kaca melayang + Search bar sticky
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: SafeArea(
                    bottom: false,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          // Baris 1 (ala Alfagift / Web): Pemilih Gerai aktif & Jam Buka selalu terlihat di depan!
                          NfGlassSurface(
                            borderRadius: BorderRadius.circular(14),
                            blur: 18,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 5,
                            ),
                            tintColor: isDark
                                ? NfColors.surfaceDark.withValues(alpha: 0.84)
                                : Colors.white.withValues(alpha: 0.88),
                            shadowOpacity: 0.04,
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () => BranchPickerSheet.show(context, vm),
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.storefront_rounded,
                                    size: 14,
                                    color: isDark ? NfColors.mint : mood.accent,
                                  ),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Flexible(
                                          child: Text(
                                            vm.activeBranch.name,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 11.2,
                                              fontWeight: FontWeight.w800,
                                              color: isDark
                                                  ? NfColors.inkDark
                                                  : NfColors.forest,
                                            ),
                                          ),
                                        ),
                                        Icon(
                                          Icons.keyboard_arrow_down_rounded,
                                          size: 15,
                                          color: isDark
                                              ? NfColors.mint
                                              : mood.accent,
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Icon(
                                    Icons.schedule_rounded,
                                    size: 12,
                                    color: isDark
                                        ? NfColors.mint
                                        : NfColors.leaf,
                                  ),
                                  const SizedBox(width: 3),
                                  Text(
                                    vm.settings.shopHours,
                                    style: TextStyle(
                                      fontSize: 10.2,
                                      fontWeight: FontWeight.w700,
                                      color: isDark
                                          ? NfColors.mutedDark
                                          : NfColors.mutedLight,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 6),
                          NfGlassSurface(
                            borderRadius: BorderRadius.circular(24),
                            blur: 22,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 7,
                            ),
                            tintColor: isDark
                                ? Color.lerp(
                                    NfColors.surfaceDark,
                                    mood.accent,
                                    0.20,
                                  )!
                                    .withValues(alpha: 0.84)
                                : Color.lerp(Colors.white, mood.accent, 0.05)!
                                    .withValues(alpha: 0.90),
                            child: Row(
                              children: [
                                Container(
                                  width: 34,
                                  height: 34,
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(11),
                                  ),
                                  padding: const EdgeInsets.all(4),
                                  child: Image.asset(
                                    'assets/images/logo.png',
                                    fit: BoxFit.contain,
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        member != null
                                            ? 'Halo, ${member.name}'
                                            : 'NutriFresh',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 14.2,
                                          fontWeight: FontWeight.w800,
                                          letterSpacing: -0.3,
                                        ),
                                      ),
                                      Text(
                                        member != null
                                            ? '${member.points} Poin • ${member.tier}'
                                            : 'Buah segar pilihan tiap hari',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 10.6,
                                          fontWeight: FontWeight.w700,
                                          color: isDark
                                              ? NfColors.mint
                                              : NfColors.leaf,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Stack(
                                  clipBehavior: Clip.none,
                                  children: [
                                    IconButton(
                                      visualDensity: VisualDensity.compact,
                                      tooltip: 'Notifikasi',
                                      onPressed: () =>
                                          NotificationInboxSheet.show(
                                        context,
                                        shopVm: vm,
                                        onTapOrder: _openOrderByCode,
                                      ),
                                      icon: Icon(
                                        Icons.notifications_none_rounded,
                                        size: 20,
                                        color: isDark
                                            ? Colors.white
                                            : mood.accent,
                                      ),
                                    ),
                                    if (vm.unreadNotificationCount > 0)
                                      Positioned(
                                        right: 9,
                                        top: 9,
                                        child: Container(
                                          width: 8,
                                          height: 8,
                                          decoration: const BoxDecoration(
                                            color: NfColors.danger,
                                            shape: BoxShape.circle,
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                                IconButton(
                                  visualDensity: VisualDensity.compact,
                                  tooltip: 'Chat WA Toko',
                                  onPressed: () => launchUrl(
                                    Uri.parse(
                                      'https://wa.me/${vm.settings.cleanWaDigits}',
                                    ),
                                    mode: LaunchMode.externalApplication,
                                  ),
                                  icon: Icon(
                                    Icons.chat_bubble_outline_rounded,
                                    size: 18,
                                    color: isDark ? Colors.white : mood.accent,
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
                                NfPressScale(
                                  onTap: _openCartSheet,
                                  child: Stack(
                                    clipBehavior: Clip.none,
                                    children: [
                                      Container(
                                        width: 38,
                                        height: 38,
                                        decoration: BoxDecoration(
                                          color: Colors.white,
                                          borderRadius:
                                              BorderRadius.circular(99),
                                          boxShadow: [
                                            BoxShadow(
                                              color: Colors.black
                                                  .withValues(alpha: 0.10),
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
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 5.5,
                                              vertical: 2,
                                            ),
                                            decoration: BoxDecoration(
                                              color: mood.accent,
                                              borderRadius:
                                                  BorderRadius.circular(99),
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
                                ),
                              ],
                            ),
                          ),
                          if (_tabIndex == 0) ...[
                            const SizedBox(height: 8),
                            NfGlassSurface(
                              borderRadius: BorderRadius.circular(18),
                              blur: 18,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 1,
                              ),
                              tintColor: isDark
                                  ? NfColors.surfaceDark.withValues(alpha: 0.88)
                                  : Colors.white.withValues(alpha: 0.92),
                              shadowOpacity: 0.06,
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.search_rounded,
                                    size: 20,
                                    color: isDark
                                        ? NfColors.mutedDark
                                        : NfColors.mutedLight,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: TextField(
                                      controller: _searchCtrl,
                                      focusNode: _searchFocus,
                                      onTap: () =>
                                          _scrollHomeToTop(instant: false),
                                      onChanged: (q) {
                                        vm.setSearchQuery(q);
                                        _scrollHomeToTop(instant: true);
                                      },
                                      textInputAction: TextInputAction.search,
                                      decoration: InputDecoration(
                                        isDense: true,
                                        contentPadding:
                                            const EdgeInsets.symmetric(
                                          vertical: 11,
                                        ),
                                        border: InputBorder.none,
                                        hintText:
                                            'Cari mangga, jeruk, alpukat...',
                                        hintStyle: TextStyle(
                                          fontSize: 13.5,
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
                                      icon: const Icon(
                                        Icons.close_rounded,
                                        size: 18,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ],
                        ],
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

  Widget _buildHomeTab(
    ShopViewModel vm,
    NfCategoryMood mood,
    bool isDark,
    double headerH,
  ) {
    final items = vm.filteredProducts;
    final promos = vm.promoProducts;
    final isSearching = vm.searchQuery.trim().isNotEmpty;
    final cats = NfCategoryMood.listForCatalog(hasDurian: vm.hasDurianInStock);
    final member = widget.authViewModel.member;
    final selAddr = vm.selectedAddress;
    final hasActivePill = vm.cartItemCount > 0 ||
        vm.orders.any((o) => !o.isCancelled && !o.isCompleted);

    return NfFruitPullRefresh(
      color: mood.accent,
      edgeOffset: headerH,
      onRefresh: vm.refreshCatalog,
      child: CustomScrollView(
        controller: _homeScrollCtrl,
        physics: const BouncingScrollPhysics(
          parent: AlwaysScrollableScrollPhysics(),
        ),
        slivers: [
          if (isSearching)
            SliverToBoxAdapter(child: SizedBox(height: headerH + 6))
          else ...[
            SliverToBoxAdapter(
              child: _buildFullBleedBanner(vm, mood, headerH),
            ),
            // Kartu Gabungan Sapaan Member + Poin + Alamat Aktif (modern ala web!)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: Container(
                  decoration: BoxDecoration(
                    color: isDark ? NfColors.surfaceDark : Colors.white,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: isDark
                          ? NfColors.hairlineDark
                          : NfColors.hairlineLight,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: isDark ? 0.22 : 0.04),
                        blurRadius: 14,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 13,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: isDark
                              ? NfColors.forest.withValues(alpha: 0.35)
                              : const Color(0xFFFFFBEB),
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 28,
                              height: 28,
                              decoration: const BoxDecoration(
                                color: Color(0xFFF59E0B),
                                shape: BoxShape.circle,
                              ),
                              child: Icon(
                                member != null
                                    ? Icons.workspace_premium_rounded
                                    : Icons.person_outline_rounded,
                                size: 16,
                                color: Colors.white,
                              ),
                            ),
                            const SizedBox(width: 9),
                            Expanded(
                              child: Text(
                                member != null
                                    ? 'Halo, ${member.name} • ${member.points} Poin'
                                    : 'Masuk member untuk poin & voucher',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 12.2,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                            InkWell(
                              onTap: () => member != null
                                  ? _selectTab(3)
                                  : _reloginNow(),
                              child: Text(
                                member != null ? 'Profil ›' : 'Masuk ›',
                                style: TextStyle(
                                  fontSize: 11.8,
                                  fontWeight: FontWeight.w800,
                                  color: isDark
                                      ? NfColors.mint
                                      : const Color(0xFFB45309),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      InkWell(
                        onTap: () => AddressBookSheet.show(
                          context,
                          shopVm: vm,
                          memberPhone: member?.phone ?? '',
                          onRequestRelogin: _reloginNow,
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 13,
                            vertical: 10,
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 32,
                                height: 32,
                                decoration: BoxDecoration(
                                  color: NfColors.leaf.withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Icon(
                                  Icons.location_on_rounded,
                                  size: 17,
                                  color: isDark ? NfColors.mint : NfColors.forest,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Flexible(
                                          child: Text(
                                            selAddr != null
                                                ? 'KIRIM KE ${selAddr.label}'
                                                : 'ALAMAT PENGIRIMAN',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                        ),
                                        if (selAddr != null) ...[
                                          const SizedBox(width: 6),
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 6.5,
                                              vertical: 1.5,
                                            ),
                                            decoration: BoxDecoration(
                                              color: selAddr.hasPin
                                                  ? NfColors.leaf
                                                      .withValues(alpha: 0.16)
                                                  : NfColors.amber
                                                      .withValues(alpha: 0.18),
                                              borderRadius:
                                                  BorderRadius.circular(99),
                                            ),
                                            child: Text(
                                              selAddr.hasPin
                                                  ? 'Pin ✓'
                                                  : 'Atur Pin',
                                              style: TextStyle(
                                                fontSize: 9.5,
                                                fontWeight: FontWeight.w800,
                                                color: selAddr.hasPin
                                                    ? (isDark
                                                        ? NfColors.mint
                                                        : NfColors.forest)
                                                    : const Color(0xFFB45309),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                    const SizedBox(height: 1),
                                    Text(
                                      selAddr?.address ??
                                          'Ketuk untuk atur alamat & pin peta',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 11.2,
                                        color: isDark
                                            ? NfColors.mutedDark
                                            : NfColors.mutedLight,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const Icon(Icons.chevron_right_rounded, size: 18),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            // Teaser Banner Pesan Parsel & Paket Custom (modern amber-tinted card)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                child: NfPressScale(
                  onTap: () => _selectTab(1),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 13,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: isDark
                            ? [
                                const Color(0xFF2B2214),
                                const Color(0xFF1A2820),
                              ]
                            : [
                                const Color(0xFFFFFFFF),
                                const Color(0xFFFFF8EC),
                              ],
                      ),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(
                        color: isDark
                            ? NfColors.hairlineDark
                            : const Color(0xFFF3E2C1),
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.035),
                          blurRadius: 12,
                          offset: const Offset(0, 5),
                        ),
                      ],
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: isDark
                                ? const Color(0xFF423216)
                                : const Color(0xFFFEF3C7),
                            borderRadius: BorderRadius.circular(13),
                          ),
                          child: Icon(
                            Icons.card_giftcard_rounded,
                            color: isDark
                                ? const Color(0xFFFCD34D)
                                : const Color(0xFFB45309),
                            size: 21,
                          ),
                        ),
                        const SizedBox(width: 11),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Pesan Parsel & Paket Custom',
                                style: TextStyle(
                                  fontSize: 12.8,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(height: 1),
                              Text(
                                'Piringan 50rb • Keranjang 100rb • Buket 200rb',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 10.8,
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
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: isDark ? NfColors.mint : NfColors.forest,
                            borderRadius: BorderRadius.circular(99),
                          ),
                          child: Text(
                            'Pesan →',
                            style: TextStyle(
                              fontSize: 10.8,
                              fontWeight: FontWeight.w800,
                              color: isDark ? NfColors.obsidian : Colors.white,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.only(top: 12),
                child: SizedBox(
                  height: 42,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    physics: const BouncingScrollPhysics(),
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    itemCount: cats.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 8),
                    itemBuilder: (context, i) {
                      final cat = cats[i];
                      final active = vm.activeCategoryKey == cat.key;
                      final cnt = vm.countByMood(cat.key);
                      return NfPressScale(
                        onTap: () {
                          vm.selectCategory(cat.key);
                          if (cat.key != 'all') {
                            setState(() => _ambientMoodIdx = i);
                          }
                        },
                        child: AnimatedContainer(
                          duration: NfMotion.d(const Duration(milliseconds: 320)),
                          curve: NfMotion.spring,
                          padding: const EdgeInsets.symmetric(horizontal: 13),
                          decoration: BoxDecoration(
                            color: active
                                ? cat.accent
                                : (isDark
                                    ? Colors.white.withValues(alpha: 0.08)
                                    : Colors.white.withValues(alpha: 0.90)),
                            borderRadius: BorderRadius.circular(99),
                            border: Border.all(
                              color: active
                                  ? cat.accent
                                  : (isDark
                                      ? NfColors.hairlineDark
                                      : NfColors.hairlineLight),
                            ),
                            boxShadow: active
                                ? [
                                    BoxShadow(
                                      color: cat.accent.withValues(alpha: 0.28),
                                      blurRadius: 10,
                                      offset: const Offset(0, 4),
                                    ),
                                  ]
                                : null,
                          ),
                          child: Row(
                            children: [
                              Icon(
                                cat.icon,
                                size: 15,
                                color: active
                                    ? Colors.white
                                    : (isDark ? NfColors.inkDark : cat.accent),
                              ),
                              const SizedBox(width: 5),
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
                                            : NfColors.mutedLight),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
            if (promos.isNotEmpty &&
                vm.settings.showFlashSaleCard &&
                vm.activeCategoryKey == 'all') ...[
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                sliver: SliverToBoxAdapter(
                  child: Row(
                    children: [
                      Text(
                        'Obral Segar Hari Ini',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      if (_obralCountdown.isNotEmpty) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2.5,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFB4322B),
                            borderRadius: BorderRadius.circular(99),
                          ),
                          child: Text(
                            _obralCountdown,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ],
                      const Spacer(),
                      TextButton(
                        onPressed: () => vm.selectCategory('promo'),
                        child: const Text('Lihat semua'),
                      ),
                    ],
                  ),
                ),
              ),
              SliverToBoxAdapter(
                child: SizedBox(
                  height: 224,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    physics: const BouncingScrollPhysics(),
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    itemCount: promos.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 10),
                    itemBuilder: (_, i) {
                      final p = promos[i];
                      return SizedBox(
                        width: 158,
                        child: _ProductGridCard(
                          product: p,
                          cartItem: vm.findInCart(p.id),
                          heroTag: 'promo_prod_img_${p.id}',
                          accent: NfCategoryMood.promo.accent,
                          isDark: isDark,
                          onTap: () =>
                              _openProductDetail(p, heroPrefix: 'promo'),
                          onOpenQuickSheet: () {
                            if (p.isPreOrderParcel) {
                              _selectTab(1);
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
                  ),
                ),
              ),
            ],
          ],

          SliverPadding(
            padding: EdgeInsets.fromLTRB(16, isSearching ? 8 : 18, 16, 10),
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
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  mainAxisSpacing: 12,
                  crossAxisSpacing: 12,
                  childAspectRatio: 0.72,
                ),
                delegate: SliverChildBuilderDelegate(
                  (context, index) {
                    final p = items[index];
                    return TweenAnimationBuilder<double>(
                      duration: Duration(
                        milliseconds: 240 + (index.clamp(0, 6) * 35),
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
                        isDark: isDark,
                        onTap: () => _openProductDetail(p, heroPrefix: 'grid'),
                        onOpenQuickSheet: () {
                          if (p.isPreOrderParcel) {
                            _selectTab(1);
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
                hasActivePill ? 210 : 128,
              ),
            ),
        ],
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
    final br = vm.activeBranch;
    final mapsUrl = vm.settings.gmapsUrl.isNotEmpty
        ? vm.settings.gmapsUrl
        : 'https://www.google.com/maps/search/?api=1&query=${br.lat},${br.lng}';
    final addrText =
        br.address.isNotEmpty ? br.address : vm.settings.shopAddress;
    final accent = isDark ? NfColors.mint : NfColors.forest;

    return Padding(
      padding: EdgeInsets.fromLTRB(16, 14, 16, bottomPad),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        decoration: BoxDecoration(
          color: isDark ? NfColors.surfaceDark : Colors.white,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(
            color: isDark ? NfColors.hairlineDark : NfColors.hairlineLight,
          ),
        ),
        child: Column(
          children: [
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: NfColors.hairlineLight),
              ),
              padding: const EdgeInsets.all(6),
              child: Image.asset('assets/images/logo.png', fit: BoxFit.contain),
            ),
            const SizedBox(height: 10),
            Text(
              'Menyediakan buah-buahan segar, bersih, jus alami dan berkualitas grade premium setiap hari untuk kesehatan keluarga Anda.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12,
                height: 1.45,
                color: isDark ? NfColors.mutedDark : NfColors.mutedLight,
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 10,
              runSpacing: 6,
              children: [
                ActionChip(
                  avatar: const Icon(
                    Icons.camera_alt_outlined,
                    size: 15,
                    color: Color(0xFFE1306C),
                  ),
                  label: const Text(
                    '@nutrifresh.id',
                    style: TextStyle(fontSize: 11.2, fontWeight: FontWeight.w800),
                  ),
                  onPressed: () => launchUrl(
                    Uri.parse('https://instagram.com/nutrifresh.id'),
                    mode: LaunchMode.externalApplication,
                  ),
                ),
                ActionChip(
                  avatar: Icon(Icons.music_note_rounded, size: 15, color: accent),
                  label: const Text(
                    '@nutri.fresh.id',
                    style: TextStyle(fontSize: 11.2, fontWeight: FontWeight.w800),
                  ),
                  onPressed: () => launchUrl(
                    Uri.parse('https://www.tiktok.com/@nutri.fresh.id'),
                    mode: LaunchMode.externalApplication,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.location_on_rounded, size: 16, color: accent),
                const SizedBox(width: 4),
                const Text(
                  'Lokasi Toko Fisik',
                  style: TextStyle(fontSize: 12.2, fontWeight: FontWeight.w800),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              addrText,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 11.6,
                height: 1.38,
                color: isDark ? NfColors.mutedDark : NfColors.mutedLight,
              ),
            ),
            const SizedBox(height: 10),
            FilledButton.tonalIcon(
              style: FilledButton.styleFrom(
                backgroundColor: isDark
                    ? NfColors.forest.withValues(alpha: 0.48)
                    : const Color(0xFFDCFCE7),
                foregroundColor: isDark ? NfColors.mint : NfColors.forest,
              ),
              onPressed: () => launchUrl(
                Uri.parse(mapsUrl),
                mode: LaunchMode.externalApplication,
              ),
              icon: const Icon(Icons.map_rounded, size: 16),
              label: const Text(
                'Buka Petunjuk Arah Google Maps',
                style: TextStyle(fontSize: 11.8, fontWeight: FontWeight.w800),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.schedule_rounded, size: 15, color: accent),
                const SizedBox(width: 4),
                const Text(
                  'Jam Buka Operasional',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
                ),
              ],
            ),
            const SizedBox(height: 2),
            Text(
              vm.settings.shopHours,
              style: TextStyle(
                fontSize: 11.6,
                color: isDark ? NfColors.mutedDark : NfColors.mutedLight,
              ),
            ),
            const Divider(height: 26),
            Text(
              'Gaya Tampilan Aplikasi:',
              style: TextStyle(
                fontSize: 11.2,
                fontWeight: FontWeight.w700,
                color: isDark ? NfColors.mutedDark : NfColors.mutedLight,
              ),
            ),
            const SizedBox(height: 8),
            SizedBox(
              width: 210,
              child: NfSlidingSegment(
                options: const ['natural', 'dark'],
                labels: const ['Natural', 'Dark'],
                selected: isDark ? 'dark' : 'natural',
                height: 36,
                accentColor: NfColors.forest,
                onSelect: (v) {
                  if ((v == 'dark') != isDark) {
                    widget.onToggleTheme();
                  }
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Color _bannerThemeColor(String theme, NfCategoryMood fallback) {
    switch (theme) {
      case 'red':
        return const Color(0xFFB4322B);
      case 'amber':
        return const Color(0xFFB45309);
      case 'brown':
        return const Color(0xFF7C3F23);
      case 'blue':
        return const Color(0xFF1D4ED8);
      case 'berry':
        return const Color(0xFF6D28D9);
      case 'teal':
        return const Color(0xFF0F766E);
      case 'green':
        return NfColors.forest;
      default:
        return fallback.accent;
    }
  }

  void _handleBannerTap(PromoBannerSlide slide, ShopViewModel vm) {
    NfMotion.tap();
    final act = slide.actionType.toLowerCase();
    if (act == 'promo' || act == 'obral') {
      vm.selectCategory('promo');
    } else if (act == 'parcel' || act == 'parsel') {
      _selectTab(1);
    } else if (act == 'whatsapp') {
      final msg = slide.actionTarget.isNotEmpty
          ? slide.actionTarget
          : 'Halo NutriFresh, saya tertarik promo: ${slide.title}';
      launchUrl(
        Uri.parse(
          'https://wa.me/${vm.settings.cleanWaDigits}?text=${Uri.encodeComponent(msg)}',
        ),
        mode: LaunchMode.externalApplication,
      );
    } else if (act == 'member_rewards' || act == 'rewards' || act == 'member') {
      _selectTab(3);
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
    final totalH = headerH + 8 + bannerH;

    return AnimatedContainer(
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
              final hasImg = s.imageUrl.startsWith('http');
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
                        Transform.scale(
                          scale: (s.bgZoom / 100.0).clamp(1.0, 1.8),
                          alignment: Alignment(alignX, alignY),
                          child: NfFruitImage(
                            url: s.imageUrl,
                            fit: BoxFit.cover,
                            alignment: Alignment(alignX, alignY),
                            placeholderColor: gradStart,
                            accentColor: Colors.white,
                            loaderSize: 34,
                            hidePlaceholderOnError: true,
                          ),
                        ),
                        Positioned(
                          top: 0,
                          left: 0,
                          right: 0,
                          height: headerH * 0.65,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [
                                  Colors.black.withValues(alpha: 0.30),
                                  Colors.transparent,
                                ],
                              ),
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
                        // Foto latar menyatu mulus dari y=0 tanpa pita putih horizontal & tanpa sambungan kaku!
                        Positioned(
                          top: 0,
                          bottom: 0,
                          right: 0,
                          width: MediaQuery.sizeOf(context).width * 0.68,
                          child: ShaderMask(
                            blendMode: BlendMode.dstIn,
                            shaderCallback: (rect) => const LinearGradient(
                              begin: Alignment.centerLeft,
                              end: Alignment.centerRight,
                              stops: [0.0, 0.28, 0.62, 1.0],
                              colors: [
                                Colors.transparent,
                                Color(0x88000000),
                                Color(0xF5000000),
                                Colors.black,
                              ],
                            ).createShader(rect),
                            child: Transform.scale(
                              scale: (s.bgZoom / 100.0).clamp(1.0, 1.8),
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
                        Positioned.fill(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                stops: const [0.0, 0.34, 1.0],
                                colors: [
                                  gradStart.withValues(alpha: 0.48),
                                  gradStart.withValues(alpha: 0.08),
                                  gradEnd.withValues(alpha: 0.26),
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
                          hasImg ? MediaQuery.sizeOf(context).width * 0.34 : 20,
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
    );
  }

  Widget _buildOrdersTab(
    ShopViewModel vm,
    NfCategoryMood mood,
    MemberAccount? member,
    bool isDark,
    double topPad,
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
        padding: EdgeInsets.fromLTRB(16, topPad + 12, 16, 120),
        children: [
          Text(
            'Pesanan Saya',
            style: Theme.of(context).textTheme.headlineMedium,
          ),
          const SizedBox(height: 12),
          NfSlidingSegment(
            options: const ['active', 'done'],
            labels: const ['Sedang Berjalan', 'Riwayat'],
            selected: _ordersTab,
            accentColor: mood.accent,
            onSelect: (v) => setState(() => _ordersTab = v),
          ),
          const SizedBox(height: 14),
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
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          '#${ord.orderCode}',
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 14,
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: (ord.isCancelled
                                    ? NfColors.danger
                                    : ord.isCompleted
                                        ? const Color(0xFF0F766E)
                                        : ord.needsPayment
                                            ? NfColors.amber
                                            : mood.accent)
                                .withValues(alpha: isDark ? 0.28 : 0.13),
                            borderRadius: BorderRadius.circular(99),
                          ),
                          child: Text(
                            ord.status,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              color: ord.isCancelled
                                  ? (isDark
                                      ? const Color(0xFFFFB4AB)
                                      : NfColors.danger)
                                  : ord.isCompleted
                                      ? (isDark
                                          ? const Color(0xFF99F6E4)
                                          : const Color(0xFF0F766E))
                                      : ord.needsPayment
                                          ? (isDark
                                              ? const Color(0xFFFDE68A)
                                              : const Color(0xFF92400E))
                                          : (isDark
                                              ? Colors.white
                                              : mood.accent),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '${ord.itemCount} item • ${ord.paymentMethod} • ${ord.deliveryMode}',
                      style: TextStyle(
                        fontSize: 12,
                        color: isDark ? NfColors.mutedDark : NfColors.mutedLight,
                      ),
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
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                            color: isDark ? NfColors.mint : mood.accent,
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
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text(
                                    'Pesanan disetujui! Toko segera menyiapkan buah Anda.',
                                  ),
                                ),
                              );
                            } catch (e) {
                              if (!mounted) return;
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text('Gagal: $e')),
                              );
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
                            );
                          }
                        },
                      ),
                    ] else if (ord.isCompleted) ...[
                      const SizedBox(height: 10),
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
                                backgroundColor: NfColors.forest,
                                minimumSize: const Size.fromHeight(38),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                              onPressed: () async {
                                final (added, skipped) =
                                    await vm.reorderRegularItems(ord);
                                if (!mounted) return;
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      added > 0
                                          ? '$added item ditambahkan ke keranjang${skipped > 0 ? ' ($skipped habis)' : ''}.'
                                          : 'Produk pesanan ini sedang tidak tersedia.',
                                    ),
                                  ),
                                );
                                if (added > 0) _openCartSheet();
                              },
                              icon: const Icon(Icons.refresh_rounded, size: 16),
                              label: const Text(
                                'Pesan Ulang',
                                style: TextStyle(fontSize: 11.8),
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
      mood: mood,
      topPad: topPad,
      member: member,
      onToggleTheme: widget.onToggleTheme,
      onLogoutToAuth: _reloginNow,
      onRequestRelogin: _reloginNow,
      onUseVoucherInCart: (voucher) {
        vm.selectVoucher(voucher);
        _selectTab(0);
        if (vm.cartItemCount > 0) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _openCartSheet();
          });
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                'Voucher ${voucher.voucherCode} dipilih! Tambahkan buah ke keranjang untuk memakainya.',
              ),
            ),
          );
        }
      },
      onMemberUpdated: (synced) {
        widget.authViewModel.updateMemberFromPortal(synced);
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
    required this.isDark,
    required this.onTap,
    required this.onOpenQuickSheet,
    required this.onStepCart,
  });

  final CatalogProduct product;
  final CartItem? cartItem;
  final String heroTag;
  final Color accent;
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
                                  ? NfColors.surfaceDark.withValues(alpha: 0.94)
                                  : Colors.white,
                              borderRadius: BorderRadius.circular(99),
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
                                      color: accent,
                                    ),
                                  ),
                                ),
                                Flexible(
                                  child: InkWell(
                                    onTap: onOpenQuickSheet,
                                    child: Text(
                                      cartItem!.displayQty,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w800,
                                        color: accent,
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
                                      color: accent,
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
                                    ? NfColors.surfaceDark.withValues(alpha: 0.94)
                                    : Colors.white,
                                borderRadius: BorderRadius.circular(99),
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
                                color: accent,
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
                  Text(
                    product.displayCategory,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      color: isDark
                          ? Color.lerp(accent, Colors.white, 0.55)!
                          : accent,
                    ),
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
                    '${product.isDynamicPrice ? 'Mulai ' : ''}${formatRupiah(product.price)}/${product.displayPriceUnit}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                      color: isDark ? NfColors.inkDark : accent,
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
