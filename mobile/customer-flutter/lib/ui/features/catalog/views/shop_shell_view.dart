import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/utils/qris_engine.dart';
import '../../../../core/widgets/nf_fruit_loader.dart';
import '../../../../core/widgets/nf_glass.dart';
import '../../../../domain/models/member_account.dart';
import '../../../../domain/models/store_models.dart';
import '../../auth/view_models/auth_view_model.dart';
import '../view_models/shop_view_model.dart';
import 'cart_checkout_sheet.dart';
import 'product_detail_page.dart';

/// Aplikasi Belanja Pelanggan Tahap 2 lengkap:
/// - **Animasi pindah tab** directional Slide + Fade + Scale halus (`0.985 -> 1.0`).
/// - **Header & Floating Glass Dock** yang warnanya berubah lembut sesuai mood kategori (Alan-style).
/// - **Hero Flight** ke halaman Detail Buah, **Keranjang & QRIS Dinamis Mandiri/BRI**,
///   **Pesanan live**, dan **Loader siluet buah morphing** di setiap proses tunggu.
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
  final _searchCtrl = TextEditingController();
  final _bannerCtrl = PageController(viewportFraction: 0.92);
  int _bannerPage = 0;

  @override
  void initState() {
    super.initState();
    widget.shopViewModel.initialize(
      memberPhone: widget.authViewModel.member?.phone ?? '',
    );
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _bannerCtrl.dispose();
    super.dispose();
  }

  void _selectTab(int next) {
    if (next == _tabIndex) return;
    NfMotion.tap();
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
          onSaveToCart: (item) {
            widget.shopViewModel.upsertCartItem(item);
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text('${item.name} (${item.displayQty}) ditambahkan.'),
                duration: const Duration(milliseconds: 1600),
              ),
            );
          },
        ),
        transitionsBuilder: (_, animation, __, child) {
          final c = CurvedAnimation(parent: animation, curve: NfMotion.glide);
          return FadeTransition(
            opacity: c,
            child: child,
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final member = widget.authViewModel.member;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: isDark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      child: ListenableBuilder(
        listenable: widget.shopViewModel,
        builder: (context, _) {
          final vm = widget.shopViewModel;
          final mood = vm.activeMood;
          final bgBase = isDark ? mood.darkBg : mood.lightBg;
          final bgAlt = isDark ? NfColors.obsidian : NfColors.ivory;
          final dir = _tabIndex >= _prevTabIndex ? 1.0 : -1.0;

          final dockItems = [
            const NfDockItem(
              icon: Icons.home_outlined,
              activeIcon: Icons.home_rounded,
              label: 'Beranda',
            ),
            const NfDockItem(
              icon: Icons.grid_view_outlined,
              activeIcon: Icons.grid_view_rounded,
              label: 'Kategori',
            ),
            NfDockItem(
              icon: Icons.receipt_long_outlined,
              activeIcon: Icons.receipt_long_rounded,
              label: 'Pesanan',
              badgeCount: vm.orders.where((o) {
                final st = o.status.toLowerCase();
                return !st.contains('selesai') && !st.contains('batal');
              }).length,
            ),
            const NfDockItem(
              icon: Icons.person_outline_rounded,
              activeIcon: Icons.person_rounded,
              label: 'Member',
            ),
          ];

          return Scaffold(
            extendBody: true,
            body: Stack(
              fit: StackFit.expand,
              children: [
                // Latar dinamis mengikuti mood kategori aktif (halus 500ms)
                AnimatedContainer(
                  duration: const Duration(milliseconds: 520),
                  curve: NfMotion.glide,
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
                  duration: const Duration(milliseconds: 380),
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
                      0 => _buildHomeTab(vm, mood, member, isDark),
                      1 => _buildCategoryTab(vm, mood, isDark),
                      2 => _buildOrdersTab(vm, mood, member, isDark),
                      _ => _buildMemberTab(vm, mood, member, isDark),
                    },
                  ),
                ),

                // Header kaca melayang tinted sesuai mood kategori + tombol keranjang
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: SafeArea(
                    bottom: false,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                      child: NfGlassSurface(
                        borderRadius: BorderRadius.circular(24),
                        blur: 22,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 9,
                        ),
                        tintColor: isDark
                            ? Color.lerp(NfColors.surfaceDark, mood.accent, 0.22)!
                                .withValues(alpha: 0.72)
                            : Color.lerp(Colors.white, mood.accent, 0.08)!
                                .withValues(alpha: 0.74),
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
                                crossAxisAlignment: CrossAxisAlignment.start,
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
                              onTap: () => CartCheckoutSheet.show(
                                context,
                                shopVm: vm,
                                member: member,
                              ),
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
                                          color: Colors.black
                                              .withValues(alpha: 0.08),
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
                    ),
                  ),
                ),
              ],
            ),
            bottomNavigationBar: NfGlassBottomDock(
              items: dockItems,
              currentIndex: _tabIndex,
              accentColor: mood.accent,
              onSelect: _selectTab,
            ),
          );
        },
      ),
    );
  }

  Widget _buildHomeTab(
    ShopViewModel vm,
    NfCategoryMood mood,
    MemberAccount? member,
    bool isDark,
  ) {
    final topPad = MediaQuery.paddingOf(context).top + 76;
    final items = vm.filteredProducts;
    final promos = vm.promoProducts;

    return RefreshIndicator(
      color: mood.accent,
      onRefresh: vm.refreshCatalog,
      child: CustomScrollView(
        physics: const BouncingScrollPhysics(
          parent: AlwaysScrollableScrollPhysics(),
        ),
        slivers: [
          SliverPadding(
            padding: EdgeInsets.fromLTRB(0, topPad, 0, 12),
            sliver: SliverToBoxAdapter(
              child: _buildBannerCarousel(vm, mood, isDark),
            ),
          ),

          // Pencarian bersih
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 2, 16, 12),
            sliver: SliverToBoxAdapter(
              child: NfGlassSurface(
                borderRadius: BorderRadius.circular(18),
                blur: 14,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
                shadowOpacity: 0.04,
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
                        controller: _searchCtrl,
                        onChanged: vm.setSearchQuery,
                        decoration: InputDecoration(
                          border: InputBorder.none,
                          hintText: 'Cari mangga, jeruk, alpukat...',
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
                        onPressed: () {
                          _searchCtrl.clear();
                          vm.setSearchQuery('');
                        },
                        icon: const Icon(Icons.close_rounded, size: 18),
                      ),
                  ],
                ),
              ),
            ),
          ),

          // Strip kategori mood ala Alan (warna header & dock berubah lembut!)
          SliverToBoxAdapter(
            child: SizedBox(
              height: 44,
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
                    onTap: () => vm.selectCategory(cat.key),
                    child: AnimatedContainer(
                      duration: NfMotion.medium,
                      curve: NfMotion.glide,
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      decoration: BoxDecoration(
                        color: active
                            ? cat.accent
                            : (isDark
                                ? Colors.white.withValues(alpha: 0.07)
                                : Colors.white.withValues(alpha: 0.78)),
                        borderRadius: BorderRadius.circular(99),
                        border: Border.all(
                          color: active
                              ? cat.accent
                              : (isDark
                                  ? NfColors.hairlineDark
                                  : Colors.white),
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            cat.icon,
                            size: 15,
                            color: active
                                ? Colors.white
                                : (isDark
                                    ? NfColors.inkDark
                                    : cat.accent),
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

          // Strip Flash Sale / Obral jika ada
          if (promos.isNotEmpty && vm.activeCategoryKey == 'all' && vm.searchQuery.isEmpty) ...[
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
                height: 176,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  physics: const BouncingScrollPhysics(),
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  itemCount: promos.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 10),
                  itemBuilder: (_, i) => SizedBox(
                    width: 146,
                    child: _ProductGridCard(
                      product: promos[i],
                      heroTag: 'promo_prod_img_${promos[i].id}',
                      accent: NfCategoryMood.promo.accent,
                      isDark: isDark,
                      onTap: () => _openProductDetail(
                        promos[i],
                        heroPrefix: 'promo',
                      ),
                      onQuickAdd: () {
                        NfMotion.tap();
                        vm.quickAdd(promos[i]);
                      },
                    ),
                  ),
                ),
              ),
            ),
          ],

          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 18, 16, 10),
            sliver: SliverToBoxAdapter(
              child: Text(
                mood.key == 'all' ? 'Katalog Buah Segar' : 'Pilihan ${mood.label}',
                style: Theme.of(context).textTheme.titleMedium,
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
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 118),
              sliver: SliverGrid(
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  mainAxisSpacing: 12,
                  crossAxisSpacing: 12,
                  childAspectRatio: 0.74,
                ),
                delegate: SliverChildBuilderDelegate(
                  (context, index) {
                    final p = items[index];
                    return TweenAnimationBuilder<double>(
                      duration: Duration(
                        milliseconds: 280 + (index.clamp(0, 6) * 45),
                      ),
                      curve: NfMotion.glide,
                      tween: Tween(begin: 0.0, end: 1.0),
                      builder: (context, t, child) => Opacity(
                        opacity: t,
                        child: Transform.translate(
                          offset: Offset(0, (1 - t) * 18),
                          child: child,
                        ),
                      ),
                      child: _ProductGridCard(
                        product: p,
                        heroTag: 'grid_prod_img_${p.id}',
                        accent: mood.accent,
                        isDark: isDark,
                        onTap: () => _openProductDetail(p, heroPrefix: 'grid'),
                        onQuickAdd: () {
                          NfMotion.tap();
                          vm.quickAdd(p);
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text('${p.cleanName} ditambahkan.'),
                              duration: const Duration(milliseconds: 1200),
                            ),
                          );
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

  Widget _buildBannerCarousel(
    ShopViewModel vm,
    NfCategoryMood mood,
    bool isDark,
  ) {
    final slides = vm.settings.promoSlides.isNotEmpty
        ? vm.settings.promoSlides
        : const [
            PromoBannerSlide(
              badge: 'PANEN HARI INI',
              title: 'Segar Pilihan,\nLangsung Antar',
              subtitle: 'Pesan cepat, bayar QRIS Mandiri / BRI atau COD.',
            ),
            PromoBannerSlide(
              badge: 'MEMBER SETIA',
              title: 'Belanja Buah\nDapat Poin',
              subtitle: 'Tukar poin dengan potongan harga & voucher spesial.',
            ),
          ];

    return Column(
      children: [
        SizedBox(
          height: 158,
          child: PageView.builder(
            controller: _bannerCtrl,
            itemCount: slides.length,
            onPageChanged: (idx) => setState(() => _bannerPage = idx),
            itemBuilder: (_, idx) {
              final s = slides[idx];
              return Padding(
                padding: const EdgeInsets.only(right: 10),
                child: AnimatedContainer(
                  duration: NfMotion.medium,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(26),
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        mood.accent,
                        Color.lerp(mood.accent, NfColors.leaf, 0.52)!,
                      ],
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: mood.accent.withValues(alpha: 0.28),
                        blurRadius: 20,
                        offset: const Offset(0, 10),
                      ),
                    ],
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (s.imageUrl.startsWith('http'))
                        Image.network(
                          s.imageUrl,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                        ),
                      if (s.imageUrl.startsWith('http'))
                        DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.centerLeft,
                              end: Alignment.centerRight,
                              colors: [
                                Colors.black.withValues(alpha: 0.65),
                                Colors.black.withValues(alpha: 0.15),
                              ],
                            ),
                          ),
                        )
                      else
                        Positioned(
                          right: -12,
                          bottom: -8,
                          width: 148,
                          height: 148,
                          child: Image.asset(
                            'assets/images/hero_fruits_3d.png',
                            fit: BoxFit.contain,
                          ),
                        ),
                      Padding(
                        padding: const EdgeInsets.all(18),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 9,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.18),
                                borderRadius: BorderRadius.circular(99),
                              ),
                              child: Text(
                                s.badge,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 0.6,
                                ),
                              ),
                            ),
                            const SizedBox(height: 8),
                            SizedBox(
                              width: 196,
                              child: Text(
                                s.title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 20,
                                  height: 1.12,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -0.5,
                                ),
                              ),
                            ),
                            const SizedBox(height: 4),
                            SizedBox(
                              width: 190,
                              child: Text(
                                s.subtitle,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.85),
                                  fontSize: 11.5,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        if (slides.length > 1) ...[
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (var i = 0; i < slides.length; i++)
                AnimatedContainer(
                  duration: NfMotion.fast,
                  margin: const EdgeInsets.symmetric(horizontal: 3),
                  width: _bannerPage == i ? 18 : 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: _bannerPage == i
                        ? mood.accent
                        : mood.accent.withValues(alpha: 0.25),
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _buildCategoryTab(
    ShopViewModel vm,
    NfCategoryMood mood,
    bool isDark,
  ) {
    final topPad = MediaQuery.paddingOf(context).top + 82;
    return ListView(
      physics: const BouncingScrollPhysics(
        parent: AlwaysScrollableScrollPhysics(),
      ),
      padding: EdgeInsets.fromLTRB(16, topPad, 16, 120),
      children: [
        Text(
          'Jelajahi Kategori',
          style: Theme.of(context).textTheme.headlineMedium,
        ),
        const SizedBox(height: 14),
        GridView.count(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          crossAxisCount: 2,
          mainAxisSpacing: 12,
          crossAxisSpacing: 12,
          childAspectRatio: 1.38,
          children: [
            for (final cat in NfCategoryMood.list)
              NfPressScale(
                onTap: () {
                  vm.selectCategory(cat.key);
                  _selectTab(0);
                },
                child: Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(22),
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        cat.accent,
                        Color.lerp(cat.accent, Colors.black, 0.22)!,
                      ],
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Icon(cat.icon, color: Colors.white, size: 24),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            cat.label,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Text(
                            '${vm.countByMood(cat.key)} item',
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.78),
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }

  Widget _buildOrdersTab(
    ShopViewModel vm,
    NfCategoryMood mood,
    MemberAccount? member,
    bool isDark,
  ) {
    final topPad = MediaQuery.paddingOf(context).top + 82;
    return RefreshIndicator(
      color: mood.accent,
      onRefresh: () => vm.refreshOrders(phone: member?.phone ?? ''),
      child: ListView(
        physics: const BouncingScrollPhysics(
          parent: AlwaysScrollableScrollPhysics(),
        ),
        padding: EdgeInsets.fromLTRB(16, topPad, 16, 120),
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
            NfGlassSurface(
              blur: 18,
              padding: const EdgeInsets.all(24),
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
                    'Pesanan yang Anda kirim dari aplikasi akan tampil real-time di sini.',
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
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: isDark
                        ? NfColors.hairlineDark
                        : NfColors.hairlineLight,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          ord.orderCode,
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
                            color: mood.accent
                                .withValues(alpha: isDark ? 0.28 : 0.12),
                            borderRadius: BorderRadius.circular(99),
                          ),
                          child: Text(
                            ord.status,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              color: isDark ? Colors.white : mood.accent,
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
                        color:
                            isDark ? NfColors.mutedDark : NfColors.mutedLight,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      formatRupiah(ord.total),
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: isDark ? NfColors.mint : mood.accent,
                      ),
                    ),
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
  ) {
    final topPad = MediaQuery.paddingOf(context).top + 82;
    return ListView(
      physics: const BouncingScrollPhysics(
        parent: AlwaysScrollableScrollPhysics(),
      ),
      padding: EdgeInsets.fromLTRB(16, topPad, 16, 120),
      children: [
        NfGlassSurface(
          blur: 20,
          padding: const EdgeInsets.all(22),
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
                if (vm.vouchers.isNotEmpty) ...[
                  const SizedBox(height: 16),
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
              ],
              const SizedBox(height: 22),
              NfPrimaryButton(
                label: member != null ? 'Keluar Akun' : 'Masuk / Daftar Member',
                accentColor: mood.accent,
                onPressed: () async {
                  await widget.authViewModel.logout();
                  if (!mounted) return;
                  widget.onLogoutToAuth();
                },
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
    required this.heroTag,
    required this.accent,
    required this.isDark,
    required this.onTap,
    required this.onQuickAdd,
  });

  final CatalogProduct product;
  final String heroTag;
  final Color accent;
  final bool isDark;
  final VoidCallback onTap;
  final VoidCallback onQuickAdd;

  @override
  Widget build(BuildContext context) {
    return NfPressScale(
      onTap: onTap,
      child: Container(
        decoration: BoxDecoration(
          color: isDark ? NfColors.surfaceDark : Colors.white,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(
            color: isDark ? NfColors.hairlineDark : NfColors.hairlineLight,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.25 : 0.05),
              blurRadius: 16,
              offset: const Offset(0, 8),
            ),
          ],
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
                    child: Container(
                      color: isDark ? NfColors.elevatedDark : NfColors.ivory,
                      child: product.imgUrl.startsWith('http')
                          ? Image.network(
                              product.imgUrl,
                              fit: BoxFit.cover,
                              errorBuilder: (_, __, ___) => const Icon(
                                Icons.eco_rounded,
                                size: 36,
                                color: NfColors.sage,
                              ),
                            )
                          : const Icon(
                              Icons.eco_rounded,
                              size: 36,
                              color: NfColors.sage,
                            ),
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
                  Positioned(
                    right: 8,
                    bottom: 8,
                    child: NfPressScale(
                      onTap: onQuickAdd,
                      scale: 0.88,
                      child: Container(
                        width: 32,
                        height: 32,
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(99),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.14),
                              blurRadius: 10,
                              offset: const Offset(0, 4),
                            ),
                          ],
                        ),
                        child: Icon(
                          Icons.add_rounded,
                          size: 19,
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
