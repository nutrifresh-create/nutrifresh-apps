import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../domain/models/member_account.dart';

/// Penyimpanan sesi lokal ringan (profil member terakhir, preferensi tema).
class SessionStorageService {
  static const String _keyMember = 'nf_flutter_member_v1';
  static const String _keyGuest = 'nf_flutter_guest_v1';
  static const String _keyTheme = 'nf_flutter_theme_v1';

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
      if (decoded is Map<String, dynamic>) {
        return MemberAccount.fromMap(decoded);
      }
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
}
