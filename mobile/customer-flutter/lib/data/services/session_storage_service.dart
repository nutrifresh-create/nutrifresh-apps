import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../domain/models/member_account.dart';
import '../../domain/models/store_models.dart';

/// Penyimpanan sesi lokal ringan (profil member, keranjang, riwayat kode pesanan, tema).
class SessionStorageService {
  static const String _keyMember = 'nf_flutter_member_v1';
  static const String _keyGuest = 'nf_flutter_guest_v1';
  static const String _keyTheme = 'nf_flutter_theme_v1';
  static const String _keyCart = 'nf_flutter_cart_v1';
  static const String _keyOrderRefs = 'nf_flutter_order_refs_v1';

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

  Future<void> clearSession() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_keyMember);
    await prefs.setBool(_keyGuest, false);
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

  Future<void> addOrderRef(String code) async {
    final clean = code.trim();
    if (clean.isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    final cur = prefs.getStringList(_keyOrderRefs) ?? const <String>[];
    final next = [clean, ...cur.where((e) => e != clean)].take(30).toList();
    await prefs.setStringList(_keyOrderRefs, next);
  }

  Future<List<String>> readOrderRefs() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getStringList(_keyOrderRefs) ?? const [];
  }
}
