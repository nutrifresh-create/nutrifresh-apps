import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../domain/models/member_account.dart';
import '../../domain/models/store_models.dart';

/// Penyimpanan sesi lokal ringan (profil member, keranjang, riwayat kode pesanan, tema).
class SessionStorageService {
  static const String _keyMember = 'nf_flutter_member_v1';
  static const String _keyMemberSession = 'nf_flutter_member_session_v1';
  static const String _keyGuest = 'nf_flutter_guest_v1';
  static const String _keyTheme = 'nf_flutter_theme_v1';
  static const String _keyCart = 'nf_flutter_cart_v1';
  static const String _keyOrderRefs = 'nf_flutter_order_refs_v2';
  static const String _keyAddresses = 'nf_flutter_addresses_v1';
  static const String _keySelectedAddrId = 'nf_flutter_selected_addr_v1';
  static const String _keyReducedMotion = 'nf_flutter_reduced_motion_v1';
  static const String _keyActiveBranch = 'nf_flutter_active_branch_v1';
  static const String _keyGuestDraft = 'nf_flutter_guest_draft_v1';
  static const String _keySeenBroadcast = 'nf_flutter_seen_broadcast_v1';
  static const String _keyParcelDraft = 'nf_flutter_parcel_draft_v1';
  static const String _keyNotifications = 'nf_flutter_notifications_v1';
  static const String _keyReviews = 'nf_flutter_reviews_v1';
  static const String _keyCatalogCache = 'nf_flutter_catalog_cache_v1';
  static const String _keyDismissedTicker = 'nf_flutter_dismissed_ticker_v1';
  static const String _keyGmapQuotaYm = 'nf_cust_gmap_quota_ym_v1';
  static const String _keyGmapQuotaUsed = 'nf_cust_gmap_quota_used_v1';

  /// Batas lembut pemuatan Google Maps JS per perangkat per bulan agar selalu aman di kuota gratis $0 (10.000/bln).
  static const int defaultMonthlyGmapCap = 120;

  Future<void> saveMember(MemberAccount member) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyMember, jsonEncode(member.toMap()));
    await prefs.setBool(_keyGuest, false);
  }

  Future<MemberAccount?> readMember() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_keyMember);
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        return MemberAccount.fromMap(Map<String, dynamic>.from(decoded));
      }
    } catch (_) {
      await prefs.remove(_keyMember);
    }
    return null;
  }

  Future<void> saveSessionToken(String token) async {
    final prefs = await SharedPreferences.getInstance();
    final clean = token.trim();
    if (clean.isEmpty) {
      await prefs.remove(_keyMemberSession);
    } else {
      await prefs.setString(_keyMemberSession, clean);
    }
  }

  Future<String> readSessionToken() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_keyMemberSession) ?? '';
  }

  Future<void> clearSession() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_keyMember);
    await prefs.remove(_keyMemberSession);
    await prefs.setBool(_keyGuest, false);
  }

  /// Hapus seluruh data lokal milik akun sebelumnya saat logout agar tidak bocor ke akun lain!
  Future<void> clearAccountScopedData() async {
    final prefs = await SharedPreferences.getInstance();
    for (final k in const [
      _keyOrderRefs,
      _keyAddresses,
      _keySelectedAddrId,
      _keyNotifications,
      _keyReviews,
      _keyGuestDraft,
      _keyParcelDraft,
      _keyCart,
    ]) {
      await prefs.remove(k);
    }
  }

  Future<void> saveCatalogCache(List<CatalogProduct> products) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _keyCatalogCache,
      jsonEncode(products.take(300).map((p) => p.toCacheMap()).toList()),
    );
  }

  Future<List<CatalogProduct>> readCatalogCache() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_keyCatalogCache);
    if (raw == null || raw.isEmpty) return const [];
    try {
      final d = jsonDecode(raw);
      if (d is List) {
        return d
            .whereType<Map>()
            .map((e) => CatalogProduct.fromMap(Map<String, dynamic>.from(e)))
            .toList(growable: false);
      }
    } catch (_) {}
    return const [];
  }

  Future<void> saveDismissedTicker(String text) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyDismissedTicker, text.trim());
  }

  Future<String> readDismissedTicker() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_keyDismissedTicker) ?? '';
  }

  Future<void> setGuestMode(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyGuest, enabled);
  }

  Future<bool> isGuestMode() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_keyGuest) ?? false;
  }

  Future<void> saveThemeMode(String mode) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyTheme, mode);
  }

  Future<String?> readThemeMode() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_keyTheme);
  }

  Future<void> saveCart(List<CartItem> items) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _keyCart,
      jsonEncode(items.map((e) => e.toMap()).toList()),
    );
  }

  Future<List<CartItem>> readCart() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_keyCart);
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded
            .whereType<Map>()
            .map((m) => CartItem.fromMap(Map<String, dynamic>.from(m)))
            .toList();
      }
    } catch (_) {
      await prefs.remove(_keyCart);
    }
    return const [];
  }

  Future<void> addOrderRef(String code, {String token = ''}) async {
    final clean = code.trim();
    if (clean.isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    final cur = await readOrderRefs();
    final next = <Map<String, String>>[
      {'id': clean, 'token': token.trim()},
      ...cur.where((e) => e['id'] != clean),
    ].take(30).toList();
    await prefs.setString(_keyOrderRefs, jsonEncode(next));
  }

  Future<List<Map<String, String>>> readOrderRefs() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_keyOrderRefs);
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded
            .whereType<Map>()
            .map((m) => {
                  'id': '${m['id'] ?? ''}'.trim(),
                  'token': '${m['token'] ?? ''}'.trim(),
                })
            .where((m) => (m['id'] ?? '').isNotEmpty)
            .toList();
      }
    } catch (_) {}
    return const [];
  }

  Future<void> saveAddresses(List<SavedAddress> addresses) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _keyAddresses,
      jsonEncode(addresses.map((a) => a.toMap()).toList()),
    );
  }

  Future<List<SavedAddress>> readAddresses() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_keyAddresses);
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded
            .whereType<Map>()
            .map((m) => SavedAddress.fromMap(Map<String, dynamic>.from(m)))
            .where((a) => a.address.isNotEmpty)
            .toList();
      }
    } catch (_) {}
    return const [];
  }

  Future<void> saveSelectedAddressId(String id) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keySelectedAddrId, id);
  }

  Future<String?> readSelectedAddressId() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_keySelectedAddrId);
  }

  Future<void> saveReducedMotion(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyReducedMotion, enabled);
  }

  Future<bool> readReducedMotion() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_keyReducedMotion) ?? false;
  }

  Future<void> saveActiveBranchId(String id) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyActiveBranch, id.trim());
  }

  Future<String?> readActiveBranchId() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_keyActiveBranch);
  }

  Future<void> saveGuestDraft({
    required String name,
    required String phone,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _keyGuestDraft,
      jsonEncode({'name': name.trim(), 'phone': phone.trim()}),
    );
  }

  Future<Map<String, String>> readGuestDraft() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_keyGuestDraft);
    if (raw == null || raw.isEmpty) return const {};
    try {
      final d = jsonDecode(raw);
      if (d is Map) {
        return {
          'name': '${d['name'] ?? ''}'.trim(),
          'phone': '${d['phone'] ?? ''}'.trim(),
        };
      }
    } catch (_) {}
    return const {};
  }

  Future<void> saveSeenBroadcastTitle(String title) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keySeenBroadcast, title.trim());
  }

  Future<String> readSeenBroadcastTitle() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_keySeenBroadcast) ?? '';
  }

  Future<void> saveParcelDraft(Map<String, dynamic> draft) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyParcelDraft, jsonEncode(draft));
  }

  Future<Map<String, dynamic>> readParcelDraft() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_keyParcelDraft);
    if (raw == null || raw.isEmpty) return const {};
    try {
      final d = jsonDecode(raw);
      if (d is Map) return Map<String, dynamic>.from(d);
    } catch (_) {}
    return const {};
  }

  Future<void> clearParcelDraft() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_keyParcelDraft);
  }

  Future<void> saveNotifications(List<AppNotificationItem> items) async {
    final prefs = await SharedPreferences.getInstance();
    final capped = items.take(50).map((e) => e.toMap()).toList();
    await prefs.setString(_keyNotifications, jsonEncode(capped));
  }

  Future<List<AppNotificationItem>> readNotifications() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_keyNotifications);
    if (raw == null || raw.isEmpty) return const [];
    try {
      final d = jsonDecode(raw);
      if (d is List) {
        return d
            .whereType<Map>()
            .map((e) => AppNotificationItem.fromMap(Map<String, dynamic>.from(e)))
            .toList();
      }
    } catch (_) {}
    return const [];
  }

  Future<void> saveReviews(List<OrderReview> reviews) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _keyReviews,
      jsonEncode(reviews.take(100).map((e) => e.toMap()).toList()),
    );
  }

  Future<List<OrderReview>> readReviews() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_keyReviews);
    if (raw == null || raw.isEmpty) return const [];
    try {
      final d = jsonDecode(raw);
      if (d is List) {
        return d
            .whereType<Map>()
            .map((e) => OrderReview.fromMap(Map<String, dynamic>.from(e)))
            .toList();
      }
    } catch (_) {}
    return const [];
  }

  String _currentMonthKey() {
    final now = DateTime.now().toUtc().add(const Duration(hours: 7));
    return '${now.year}-${now.month.toString().padLeft(2, '0')}';
  }

  /// Jumlah pemuatan peta Google Maps JS di perangkat ini pada bulan berjalan (reset otomatis tiap awal bulan).
  Future<int> readGoogleMapsUsedThisMonth() async {
    final prefs = await SharedPreferences.getInstance();
    final ym = _currentMonthKey();
    if (prefs.getString(_keyGmapQuotaYm) != ym) return 0;
    return prefs.getInt(_keyGmapQuotaUsed) ?? 0;
  }

  /// Cek apakah perangkat ini masih di bawah batas aman bulanan Google Maps gratis ($0).
  Future<bool> canUseGoogleMapsThisMonth({
    int cap = defaultMonthlyGmapCap,
  }) async {
    if (cap <= 0) return false;
    final used = await readGoogleMapsUsedThisMonth();
    return used < cap;
  }

  /// Catat 1 pemuatan Google Maps JS (dipanggil saat peta benar-benar berhasil termuat).
  Future<int> recordGoogleMapsLoad() async {
    final prefs = await SharedPreferences.getInstance();
    final ym = _currentMonthKey();
    final cur = prefs.getString(_keyGmapQuotaYm) == ym
        ? (prefs.getInt(_keyGmapQuotaUsed) ?? 0)
        : 0;
    final next = cur + 1;
    await prefs.setString(_keyGmapQuotaYm, ym);
    await prefs.setInt(_keyGmapQuotaUsed, next);
    return next;
  }
}
