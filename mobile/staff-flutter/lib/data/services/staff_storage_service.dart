import 'dart:convert';
import 'dart:math';

import 'package:shared_preferences/shared_preferences.dart';

import '../../core/utils/terbilang.dart';
import '../../domain/models/staff_models.dart';

/// Penyimpanan lokal Staff (Device ID, Tema, Pengingat, Progres Dzikir, Cache Offline Read-Only, & Meter Kuota GMaps).
class StaffStorageService {
  static const String _kDeviceId = 'nutri_device_id';
  static const String _kTheme = 'nutri_ui_theme';
  static const String _kReducedMotion = 'nutri_reduced_motion';
  static const String _kReminderPrefs = 'nf_staff_remind_prefs';
  static const String _kDzikirPrefs = 'nf_dzikir_reader_prefs';
  static const String _kOfflineCache = 'nf_staff_readonly_cache_v1';
  static const String _kGmapsMonthlyCap = 'nf_staff_gmaps_monthly_cap';

  Future<String> getOrCreateDeviceId() async {
    final sp = await SharedPreferences.getInstance();
    final existing = sp.getString(_kDeviceId);
    if (existing != null && existing.trim().isNotEmpty) return existing;
    const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final rnd = Random.secure();
    final code = List.generate(6, (_) => chars[rnd.nextInt(chars.length)]).join();
    final ts = DateTime.now().millisecondsSinceEpoch.toRadixString(36).toUpperCase();
    final id = 'DEV-$code-$ts';
    await sp.setString(_kDeviceId, id);
    return id;
  }

  Future<String> readThemeMode() async {
    final sp = await SharedPreferences.getInstance();
    return sp.getString(_kTheme) ?? 'natural';
  }

  Future<void> saveThemeMode(String mode) async {
    final sp = await SharedPreferences.getInstance();
    await sp.setString(_kTheme, mode);
  }

  Future<bool> readReducedMotion() async {
    final sp = await SharedPreferences.getInstance();
    return sp.getString(_kReducedMotion) == '1';
  }

  Future<void> saveReducedMotion(bool value) async {
    final sp = await SharedPreferences.getInstance();
    await sp.setString(_kReducedMotion, value ? '1' : '0');
  }

  Future<StaffReminderPrefs> readReminderPrefs() async {
    final sp = await SharedPreferences.getInstance();
    final raw = sp.getString(_kReminderPrefs);
    if (raw == null || raw.isEmpty) return const StaffReminderPrefs();
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        return StaffReminderPrefs.fromJson(Map<String, dynamic>.from(decoded));
      }
    } catch (_) {}
    return const StaffReminderPrefs();
  }

  Future<void> saveReminderPrefs(StaffReminderPrefs prefs) async {
    final sp = await SharedPreferences.getInstance();
    await sp.setString(_kReminderPrefs, jsonEncode(prefs.toJson()));
  }

  Future<Map<String, dynamic>> readDzikirReaderPrefs() async {
    final sp = await SharedPreferences.getInstance();
    final raw = sp.getString(_kDzikirPrefs);
    if (raw != null && raw.isNotEmpty) {
      try {
        final m = jsonDecode(raw);
        if (m is Map) return Map<String, dynamic>.from(m);
      } catch (_) {}
    }
    return {'showLatin': true, 'showArti': true, 'fontSize': 24.0};
  }

  Future<void> saveDzikirReaderPrefs(Map<String, dynamic> prefs) async {
    final sp = await SharedPreferences.getInstance();
    await sp.setString(_kDzikirPrefs, jsonEncode(prefs));
  }

  Future<Map<String, int>> readDzikirProgress(String ymd, String period) async {
    final sp = await SharedPreferences.getInstance();
    final raw = sp.getString('nf_dzikir_prog_${ymd}_$period');
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        return decoded.map(
          (k, v) => MapEntry('$k', v is num ? v.round() : int.tryParse('$v') ?? 0),
        );
      }
    } catch (_) {}
    return {};
  }

  Future<void> saveDzikirProgress(
    String ymd,
    String period,
    Map<String, int> prog,
  ) async {
    final sp = await SharedPreferences.getInstance();
    await sp.setString('nf_dzikir_prog_${ymd}_$period', jsonEncode(prog));
  }

  /// Meter hemat kuota Google Maps bulanan per HP (agar selalu aman di bawah kuota gratis 10.000/bln).
  Future<({int used, int cap})> readGmapsQuotaStatus() async {
    final sp = await SharedPreferences.getInstance();
    final ym = currentWibYm();
    final used = sp.getInt('nf_staff_gmaps_used_$ym') ?? 0;
    final cap = sp.getInt(_kGmapsMonthlyCap) ?? 1500;
    return (used: used, cap: cap);
  }

  Future<int> incrementGmapsUsage() async {
    final sp = await SharedPreferences.getInstance();
    final ym = currentWibYm();
    final next = (sp.getInt('nf_staff_gmaps_used_$ym') ?? 0) + 1;
    await sp.setInt('nf_staff_gmaps_used_$ym', next);
    return next;
  }

  Future<void> saveGmapsMonthlyCap(int cap) async {
    final sp = await SharedPreferences.getInstance();
    await sp.setInt(_kGmapsMonthlyCap, cap.clamp(100, 9500));
  }

  /// Simpan cache Offline Read-Only untuk Jadwal Shift, Slip Gaji & Absensi pribadi.
  Future<void> saveOfflineSnapshot({
    required StaffProfile profile,
    StaffEmployee? empRecord,
    required StaffStoreSettings settings,
    required StaffOfficeConfig officeConfig,
    required List<ScheduleRecord> mySchedules,
    required List<PayrollRecord> myPayroll,
    required List<AttendanceRecord> myAttendance,
    required List<HrRequest> myHrRequests,
  }) async {
    final sp = await SharedPreferences.getInstance();
    final payload = {
      'savedAt': DateTime.now().toUtc().toIso8601String(),
      'profile': profile.toJson(),
      'empRecord': empRecord?.toJson(),
      'settings': settings.toJson(),
      'officeConfig': officeConfig.toJson(),
      'schedules': mySchedules.take(60).map((e) => e.toJson()).toList(),
      'payroll': myPayroll.take(24).map((e) => e.toJson()).toList(),
      'attendance': myAttendance.take(60).map((e) => e.toJson()).toList(),
      'hrRequests': myHrRequests.take(60).map((e) => e.toJson()).toList(),
    };
    await sp.setString(_kOfflineCache, jsonEncode(payload));
  }

  Future<Map<String, dynamic>?> readOfflineSnapshot() async {
    final sp = await SharedPreferences.getInstance();
    final raw = sp.getString(_kOfflineCache);
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      return decoded is Map ? Map<String, dynamic>.from(decoded) : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> clearSessionSensitiveCache() async {
    final sp = await SharedPreferences.getInstance();
    await sp.remove(_kOfflineCache);
  }
}
