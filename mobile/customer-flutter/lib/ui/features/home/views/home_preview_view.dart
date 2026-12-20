import 'package:flutter/material.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/widgets/nf_glass.dart';
import '../../../../data/repositories/member_repository.dart';
import '../../../../domain/models/member_account.dart';
import '../../auth/view_models/auth_view_model.dart';

/// Beranda Pratinjau Tahap 1:
/// Membuktikan kelancaran GPU `BackdropFilter` glass nyata, floating dock, dan koneksi live Supabase `nf_inventory`.
class HomePreviewView extends StatefulWidget {
  const HomePreviewView({
    super.key,
    required this.authViewModel,
    required this.repository,
    required this.onLogoutToAuth,
    required this.onToggleTheme,
    required this.themeMode,
  });

  final AuthViewModel authViewModel;
  final MemberRepository repository;
  final VoidCallback onLogoutToAuth;
  final VoidCallback onToggleTheme;
  final ThemeMode themeMode;

  @override
  State<HomePreviewView> createState() => _HomePreviewViewState();
}

class _HomePreviewViewState extends State<HomePreviewView> {
  int _tabIndex = 0;
  late Future<List<CatalogProduct>> _productsFuture;

  static const _dockItems = [
    NfDockItem(
      icon: Icons.home_outlined,
      activeIcon: Icons.home_rounded,
      label: 'Beranda',
    ),
    NfDockItem(
      icon: Icons.grid_view_outlined,
      activeIcon: Icons.grid_view_rounded,
      label: 'Kategori',
    ),
    NfDockItem(
      icon: Icons.receipt_long_outlined,
      activeIcon: Icons.receipt_long_rounded,
      label: 'Pesanan',
    ),
    NfDockItem(
      icon: Icons.person_outline_rounded,
      activeIcon: Icons.person_rounded,
      label: 'Member',
    ),
  ];

  @override
  void initState() {
    super.initState();
    _productsFuture = widget.repository.fetchCatalogPreview(limit: 24);
  }

  void _reload() {
    setState(() {
      _productsFuture = widget.repository.fetchCatalogPreview(limit: 24);
    });
  }

  String _formatRupiah(double value) {
    final rounded = value.round().toString();
    final buf = StringBuffer();
    for (var i = 0; i < rounded.length; i++) {
      final posFromEnd = rounded.length - i;
      buf.write(rounded[i]);
      if (posFromEnd > 1 && posFromEnd % 3 == 1) buf.write('.');
    }
    return 'Rp $buf';
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final member = widget.authViewModel.member;

    return Scaffold(
      extendBody: true,
      body: Stack(
        fit: StackFit.expand,
        children: [
          // Latar lembut agar efek kaca nyata saat scroll terlihat elegan
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: isDark
                      ? const [
                          Color(0xFF0A1410),
                          Color(0xFF10241C),
                          Color(0xFF0A1410),
                        ]
                      : const [
                          Color(0xFFEAF4EC),
                          Color(0xFFF7F9F6),
                          Color(0xFFE3EFE6),
                        ],
                ),
              ),
            ),
          ),

          // Konten sesuai tab aktif
          RefreshIndicator(
            color: isDark ? NfColors.mint : NfColors.forest,
            onRefresh: () async {
              _reload();
              await _productsFuture;
            },
            child: _tabIndex == 3
                ? _buildMemberTab(isDark, member)
                : _tabIndex == 0
                    ? _buildHomeTab(isDark, member)
                    : _buildPhaseNoticeTab(
                        isDark,
                        _tabIndex == 1 ? 'Kategori' : 'Pesanan',
                      ),
          ),

          // Header kaca melayang di atas konten yang di-scroll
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
                    vertical: 10,
                  ),
                  tintColor: isDark
                      ? NfColors.surfaceDark.withValues(alpha: 0.65)
                      : Colors.white.withValues(alpha: 0.66),
                  shadowOpacity: 0.08,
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
                              member != null ? 'Halo, ${member.name}' : 'NutriFresh',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.3,
                              ),
                            ),
                            Text(
                              member != null
                                  ? '${member.points} Poin Member Aktif'
                                  : 'Mode Pratinjau • Data Live Supabase',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: isDark
                                    ? NfColors.mint
                                    : NfColors.pine,
                              ),
                            ),
                          ],
                        ),
                      ),
                      NfPressScale(
                        onTap: widget.onToggleTheme,
                        child: Padding(
                          padding: const EdgeInsets.all(6),
                          child: Icon(
                            isDark
                                ? Icons.light_mode_rounded
                                : Icons.dark_mode_rounded,
                            size: 20,
                          ),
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
        items: _dockItems,
        currentIndex: _tabIndex,
        onSelect: (idx) {
          NfMotion.tap();
          setState(() => _tabIndex = idx);
        },
      ),
    );
  }

  Widget _buildHomeTab(bool isDark, MemberAccount? member) {
    final topPad = MediaQuery.paddingOf(context).top + 82;
    return CustomScrollView(
      physics: const BouncingScrollPhysics(
        parent: AlwaysScrollableScrollPhysics(),
      ),
      slivers: [
        SliverPadding(
          padding: EdgeInsets.fromLTRB(16, topPad, 16, 12),
          sliver: SliverToBoxAdapter(
            child: Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(28),
                gradient: const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [NfColors.forest, NfColors.pine, NfColors.leaf],
                ),
                boxShadow: [
                  BoxShadow(
                    color: NfColors.forest.withValues(alpha: 0.25),
                    blurRadius: 24,
                    offset: const Offset(0, 12),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: const Text(
                      'TAHAP 1 • FLUTTER NATIVE',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.6,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Buah Segar,\nGlass Halus 120Hz',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 24,
                      fontWeight: FontWeight.w800,
                      height: 1.12,
                      letterSpacing: -0.6,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    member != null
                        ? 'Akun tersambung ke Supabase produksi. Coba scroll daftar buah di bawah untuk melihat kaca GPU bergerak mulus.'
                        : 'Coba scroll daftar buah live di bawah untuk merasakan blur kaca & dock melayang versi native.',
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.84),
                      fontSize: 12.5,
                      height: 1.4,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        FutureBuilder<List<CatalogProduct>>(
          future: _productsFuture,
          builder: (context, snap) {
            if (snap.connectionState == ConnectionState.waiting) {
              return const SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.symmetric(vertical: 60),
                  child: Center(child: CircularProgressIndicator()),
                ),
              );
            }
            if (snap.hasError) {
              return SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    children: [
                      const Text(
                        'Belum bisa memuat katalog dari Supabase.',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 10),
                      NfPrimaryButton(
                        label: 'Coba Lagi',
                        onPressed: _reload,
                        height: 46,
                      ),
                    ],
                  ),
                ),
              );
            }
            final items = snap.data ?? const <CatalogProduct>[];
            if (items.isEmpty) {
              return const SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.all(40),
                  child: Center(child: Text('Belum ada produk aktif.')),
                ),
              );
            }
            return SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 118),
              sliver: SliverGrid(
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  mainAxisSpacing: 12,
                  crossAxisSpacing: 12,
                  childAspectRatio: 0.78,
                ),
                delegate: SliverChildBuilderDelegate(
                  (context, index) => _ProductPreviewCard(
                    product: items[index],
                    priceLabel: _formatRupiah(items[index].price),
                    isDark: isDark,
                  ),
                  childCount: items.length,
                ),
              ),
            );
          },
        ),
      ],
    );
  }

  Widget _buildMemberTab(bool isDark, MemberAccount? member) {
    final topPad = MediaQuery.paddingOf(context).top + 88;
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
              Text(
                member?.name ?? 'Mode Tamu',
                style: Theme.of(context).textTheme.headlineMedium,
              ),
              const SizedBox(height: 6),
              Text(
                member != null
                    ? 'WA: ${member.phone}'
                    : 'Masuk dengan WhatsApp & PIN untuk melihat poin dan riwayat belanja.',
                style: TextStyle(
                  color: isDark ? NfColors.mutedDark : NfColors.mutedLight,
                  fontSize: 13.5,
                ),
              ),
              if (member != null) ...[
                const SizedBox(height: 18),
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: (isDark ? NfColors.mint : NfColors.forest)
                        .withValues(alpha: isDark ? 0.14 : 0.08),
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
                          color: isDark ? NfColors.mint : NfColors.forest,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 22),
              NfPrimaryButton(
                label: member != null ? 'Keluar Akun' : 'Masuk / Daftar Member',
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

  Widget _buildPhaseNoticeTab(bool isDark, String title) {
    final topPad = MediaQuery.paddingOf(context).top + 110;
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(20, topPad, 20, 120),
      children: [
        NfGlassSurface(
          blur: 20,
          padding: const EdgeInsets.all(24),
          child: Column(
            children: [
              Icon(
                Icons.auto_awesome_rounded,
                size: 36,
                color: isDark ? NfColors.mint : NfColors.forest,
              ),
              const SizedBox(height: 12),
              Text(
                'Menu $title',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 8),
              Text(
                'Akan diaktifkan pada Tahap 2 & 3 bersama Detail Buah, Keranjang, Checkout QRIS Mandiri/BRI, Live Chat & Tracking Kurir.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13.5,
                  height: 1.45,
                  color: isDark ? NfColors.mutedDark : NfColors.mutedLight,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ProductPreviewCard extends StatelessWidget {
  const _ProductPreviewCard({
    required this.product,
    required this.priceLabel,
    required this.isDark,
  });

  final CatalogProduct product;
  final String priceLabel;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    return NfPressScale(
      onTap: () {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '${product.name} — halaman detail & keranjang masuk di Tahap 2.',
            ),
            duration: const Duration(milliseconds: 1600),
          ),
        );
      },
      child: Container(
        decoration: BoxDecoration(
          color: isDark ? NfColors.surfaceDark : Colors.white,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(
            color: isDark ? NfColors.hairlineDark : NfColors.hairlineLight,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.28 : 0.05),
              blurRadius: 18,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Container(
                width: double.infinity,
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
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    product.category,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      color: isDark ? NfColors.mint : NfColors.leaf,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    product.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '$priceLabel/${product.displayPriceUnit}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: isDark ? NfColors.inkDark : NfColors.forest,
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
