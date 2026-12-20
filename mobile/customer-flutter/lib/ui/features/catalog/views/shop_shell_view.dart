import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/utils/qris_engine.dart';
import '../../../../core/widgets/nf_fruit_image.dart';
import '../../../../core/widgets/nf_fruit_loader.dart';
import '../../../../core/widgets/nf_glass.dart';
import '../../../../core/widgets/nf_wave_painter.dart';
import '../../../../domain/models/member_account.dart';
import '../../../../domain/models/store_models.dart';
import '../../auth/view_models/auth_view_model.dart';
import '../view_models/shop_view_model.dart';
import 'address_book_sheet.dart';
import 'cart_checkout_sheet.dart';
import 'nf_floating_pill.dart';
import 'order_payment_sheet.dart';
import 'parcel_order_view.dart';
import 'product_detail_page.dart';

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

  final _searchCtrl = TextEditingController();
  final _searchFocus = FocusNode();
  final _homeScrollCtrl = ScrollController();
  final _bannerCtrl = PageController(viewportFraction: 1.0);

  Timer? _moodTimer;
  Timer? _bannerTimer;

  @override
  void initState() {
    super.initState();
    _searchFocus.addListener(_handleSearchFocus);
    _bootData();
    _startAmbientTimers();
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
  }

  void _startAmbientTimers() {
    _moodTimer?.cancel();
    _moodTimer = Timer.periodic(const Duration(seconds: 7), (_) {
      if (!mounted) return;
      if (widget.shopViewModel.activeCategoryKey == 'all' && _tabIndex == 0) {
        setState(() {
          _ambientMoodIdx =
              (_ambientMoodIdx + 1) % NfCategoryMood.list.length;
        });
      }
    });

    _bannerTimer?.cancel();
    _bannerTimer = Timer.periodic(const Duration(seconds: 6), (_) {
      if (!mounted || _tabIndex != 0) return;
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
        duration: const Duration(milliseconds: 280),
        curve: NfMotion.glide,
      );
    }
  }

  @override
  void dispose() {
    _moodTimer?.cancel();
    _bannerTimer?.cancel();
    _searchFocus.removeListener(_handleSearchFocus);
    _searchFocus.dispose();
    _searchCtrl.dispose();
    _homeScrollCtrl.dispose();
    _bannerCtrl.dispose();
    super.dispose();
  }

  List<PromoBannerSlide> _effectiveSlides(ShopViewModel vm) {
    if (vm.settings.promoSlides.isNotEmpty) return vm.settings.promoSlides;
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
    return NfCategoryMood.list[_ambientMoodIdx % NfCategoryMood.list.length];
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

  void _openProductDetail(CatalogProduct product, {String heroPrefix = 'grid'}) {
    NfMotion.light();
    final heroTag = '${heroPrefix}_prod_img_${product.id}';
    Navigator.of(context).push(
      PageRouteBuilder<void>(
        transitionDuration: const Duration(milliseconds: 440),
        reverseTransitionDuration: const Duration(milliseconds: 340),
        pageBuilder: (_, __, ___) => ProductDetailPage(
          product: product,
          mood: NfCategoryMood.fromKey(product.moodKey),
          heroTag: heroTag,
          existingItem: widget.shopViewModel.findInCart(product.id),
          relatedProducts: widget.shopViewModel.relatedProducts(product),
          cartCount: widget.shopViewModel.cartItemCount,
          onOpenCart: _openCartSheet,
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
        final isHomeHeroTop = _tabIndex == 0 && vm.searchQuery.trim().isEmpty;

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
          final stickyHeaderH = topInset + (_tabIndex == 0 ? 124 : 74);

          return AnnotatedRegion<SystemUiOverlayStyle>(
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
                          NfGlassSurface(
                            borderRadius: BorderRadius.circular(24),
                            blur: 22,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 8,
                            ),
                            tintColor: isDark
                                ? Color.lerp(
                                    NfColors.surfaceDark,
                                    mood.accent,
                                    0.24,
                                  )!
                                    .withValues(alpha: 0.80)
                                : Color.lerp(Colors.white, mood.accent, 0.08)!
                                    .withValues(alpha: 0.84),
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
                                          fontSize: 14.5,
                                          fontWeight: FontWeight.w800,
                                          letterSpacing: -0.3,
                                        ),
                                      ),
                                      Text(
                                        vm.settings.shopHours,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w600,
                                          color: isDark
                                              ? Color.lerp(
                                                  mood.accent,
                                                  Colors.white,
                                                  0.55,
                                                )!
                                              : mood.accent,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                NfPressScale(
                                  onTap: _openCartSheet,
                                  child: Stack(
                                    clipBehavior: Clip.none,
                                    children: [
                                      Container(
                                        width: 40,
                                        height: 40,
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
    final hasActivePill = vm.cartItemCount > 0 ||
        vm.orders.any((o) => !o.isCancelled && !o.isCompleted);

    return RefreshIndicator(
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
            // Saat mencari, langsung rapat di bawah sticky search bar!
            SliverToBoxAdapter(child: SizedBox(height: headerH + 6))
          else ...[
            // Banner promo edge-to-edge SAMPAI UJUNG ATAS (y = 0), tapi teks & badge tetap aman DI BAWAH search bar!
            SliverToBoxAdapter(
              child: _buildFullBleedBanner(vm, mood, headerH),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.only(top: 14),
                child: SizedBox(
                  height: 42,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    physics: const BouncingScrollPhysics(),
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    itemCount: NfCategoryMood.list.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 8),
                    itemBuilder: (context, i) {
                      final cat = NfCategoryMood.list[i];
                      final active = vm.activeCategoryKey == cat.key;
                      return NfPressScale(
                        onTap: () {
                          vm.selectCategory(cat.key);
                          if (cat.key != 'all') {
                            setState(() => _ambientMoodIdx = i);
                          }
                        },
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 320),
                          curve: NfMotion.spring,
                          padding: const EdgeInsets.symmetric(horizontal: 14),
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
                              const SizedBox(width: 6),
                              Text(
                                cat.label,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  color: active
                                      ? Colors.white
                                      : (isDark
                                          ? NfColors.inkDark
                                          : NfColors.inkLight),
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
            if (promos.isNotEmpty && vm.activeCategoryKey == 'all') ...[
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 18, 16, 8),
                sliver: SliverToBoxAdapter(
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Obral Segar Hari Ini',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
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
                  height: 186,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    physics: const BouncingScrollPhysics(),
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    itemCount: promos.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 10),
                    itemBuilder: (_, i) {
                      final p = promos[i];
                      return SizedBox(
                        width: 150,
                        child: _ProductGridCard(
                          product: p,
                          cartItem: vm.findInCart(p.id),
                          heroTag: 'promo_prod_img_${p.id}',
                          accent: NfCategoryMood.promo.accent,
                          isDark: isDark,
                          onTap: () =>
                              _openProductDetail(p, heroPrefix: 'promo'),
                          onOpenQuickSheet: () => _openQuickSheet(p),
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
            const SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.all(36),
                child: Center(child: Text('Produk tidak ditemukan.')),
              ),
            )
          else
            SliverPadding(
              padding: EdgeInsets.fromLTRB(
                16,
                0,
                16,
                hasActivePill ? 186 : 118,
              ),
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
                        onOpenQuickSheet: () => _openQuickSheet(p),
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
        ],
      ),
    );
  }

  /// Banner promo full-bleed **sampai ke ujung atas layar (`y = 0`)**:
  /// - Warna gradasi & foto latar mengalir di belakang status bar, header kaca, dan search bar.
  /// - Semua isi banner (badge, judul, deskripsi, tombol CTA, promoChip) tetap aman **di bawah** `headerH`.
  /// - Tinggi area isi banner otomatis mengikuti setting **`bannerSize`** di POS (`compact: 134`, `normal: 174`, `large: 226`).
  Widget _buildFullBleedBanner(
    ShopViewModel vm,
    NfCategoryMood mood,
    double headerH,
  ) {
    final slides = _effectiveSlides(vm);
    final bannerH = vm.settings.bannerHeight;
    final totalH = headerH + 8 + bannerH;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 380),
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
              final isPoster = hasImg && s.visualMode == 'poster' && s.hideTextOverlay;
              final gradStart = mood.accent;
              final gradEnd = Color.lerp(mood.accent, NfColors.obsidian, 0.30)!;
              final alignX = ((s.bgPosX / 50.0) - 1.0).clamp(-1.0, 1.0);
              final alignY = ((s.bgPosY / 50.0) - 1.0).clamp(-1.0, 1.0);

              return AnimatedContainer(
                duration: const Duration(milliseconds: 950),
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
                    if (isPoster)
                      NfFruitImage(
                        url: s.imageUrl,
                        fit: BoxFit.cover,
                        alignment: Alignment(alignX, alignY),
                        placeholderColor: gradStart,
                        accentColor: Colors.white,
                        loaderSize: 34,
                        hidePlaceholderOnError: true,
                      )
                    else if (hasImg) ...[
                      // Foto mengalir ke atas di sisi kanan & menyatu halus lewat gradasi kiri->kanan
                      Positioned(
                        top: 0,
                        bottom: 0,
                        right: 0,
                        width: MediaQuery.sizeOf(context).width * 0.62,
                        child: Transform.scale(
                          scale: s.bgZoom / 100.0,
                          alignment: Alignment(alignX, alignY),
                          child: NfFruitImage(
                            url: s.imageUrl,
                            fit: BoxFit.cover,
                            alignment: Alignment(alignX, alignY),
                            placeholderColor: gradEnd,
                            accentColor: Colors.white,
                            loaderSize: 30,
                            hidePlaceholderOnError: true,
                          ),
                        ),
                      ),
                      DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.centerLeft,
                            end: Alignment.centerRight,
                            stops: const [0.0, 0.42, 0.72, 1.0],
                            colors: [
                              gradStart,
                              gradStart.withValues(alpha: 0.94),
                              gradStart.withValues(alpha: 0.28),
                              Colors.transparent,
                            ],
                          ),
                        ),
                      ),
                      // Scrim lembut di bagian paling atas agar ikon status bar selalu terbaca tajam
                      Positioned(
                        top: 0,
                        left: 0,
                        right: 0,
                        height: headerH * 0.68,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                Colors.black.withValues(alpha: 0.28),
                                Colors.transparent,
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
    return RefreshIndicator(
      color: mood.accent,
      edgeOffset: topPad,
      onRefresh: () => vm.refreshOrders(phone: member?.phone ?? ''),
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
          const SizedBox(height: 14),
          if (vm.isLoadingOrders)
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
          else if (vm.orders.isEmpty)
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
                  const Text(
                    'Belum ada pesanan.',
                    style: TextStyle(fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Pesanan buah & PO parsel Anda akan muncul di sini beserta status timbang dan tombol bayar.',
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
            for (final ord in vm.orders)
              Container(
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
                            color: (ord.needsPayment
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
                              color: ord.needsPayment
                                  ? (isDark
                                      ? const Color(0xFFFDE68A)
                                      : const Color(0xFF92400E))
                                  : (isDark ? Colors.white : mood.accent),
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
                          ord.needsPayment ? 'Total Final' : 'Estimasi Total',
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
                        accentColor:
                            ord.isCod ? mood.accent : const Color(0xFFB45309),
                        onPressed: () async {
                          if (ord.isCod) {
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
                    ],
                  ],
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
    final selAddr = vm.selectedAddress;

    return ListView(
      physics: const BouncingScrollPhysics(
        parent: AlwaysScrollableScrollPhysics(),
      ),
      padding: EdgeInsets.fromLTRB(16, topPad + 12, 16, 120),
      children: [
        Container(
          padding: const EdgeInsets.all(22),
          decoration: BoxDecoration(
            color: isDark ? NfColors.surfaceDark : Colors.white,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(
              color: isDark ? NfColors.hairlineDark : NfColors.hairlineLight,
            ),
          ),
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
                          member?.name ?? 'Mode Tamu',
                          style: Theme.of(context).textTheme.headlineMedium,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          member != null
                              ? 'WA: ${member.phone}'
                              : 'Masuk untuk mengumpulkan poin & memakai voucher.',
                          style: TextStyle(
                            color: isDark
                                ? NfColors.mutedDark
                                : NfColors.mutedLight,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                  ),
                  NfGlassIconButton(
                    size: 42,
                    onTap: widget.onToggleTheme,
                    child: Icon(
                      isDark
                          ? Icons.light_mode_rounded
                          : Icons.dark_mode_rounded,
                      size: 19,
                    ),
                  ),
                ],
              ),
              if (member != null) ...[
                const SizedBox(height: 18),
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: mood.accent.withValues(alpha: isDark ? 0.25 : 0.09),
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Saldo Poin Member',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                      Text(
                        '${member.points} pt',
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w800,
                          color: isDark ? NfColors.mint : mood.accent,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 16),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(Icons.location_on_outlined, color: mood.accent),
                title: const Text(
                  'Buku Alamat & Peta',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                ),
                subtitle: Text(
                  selAddr != null
                      ? '${selAddr.label}: ${selAddr.address}'
                      : (member != null && !vm.hasCloudSession
                          ? 'Ketuk Masuk Ulang 1× untuk sinkron alamat dari web'
                          : 'Belum ada alamat tersimpan'),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12),
                ),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => AddressBookSheet.show(
                  context,
                  shopVm: vm,
                  memberPhone: member?.phone ?? '',
                  onRequestRelogin: _reloginNow,
                ),
              ),
              if (vm.vouchers.isNotEmpty) ...[
                const Divider(),
                const SizedBox(height: 6),
                Text(
                  'Voucher Aktif (${vm.vouchers.length})',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                for (final v in vm.vouchers)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            v.title,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                        ),
                        Text(
                          '-${formatRupiah(v.discountRp)}',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            color: isDark ? NfColors.mint : mood.accent,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
              const SizedBox(height: 20),
              NfPrimaryButton(
                label: member != null ? 'Keluar Akun' : 'Masuk / Daftar Member',
                accentColor: mood.accent,
                onPressed: _reloginNow,
              ),
            ],
          ),
        ),
      ],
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
                  if (product.isPromo && product.discountPercent > 0)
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
                          '-${product.discountPercent}%',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 10,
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
                              color: Colors.white,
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
                                color: Colors.white,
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
                                Icons.add_rounded,
                                size: 20,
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
                  Text(
                    '${formatRupiah(product.price)}/${product.displayPriceUnit}',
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
