import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/config/pos_config.dart';
import '../../domain/models/pos_models.dart';

/// Penyimpanan lokal terstruktur NutriFresh POS (tema, cabang aktif, mode terminal,
/// cache PIN offline, keranjang draft, parkir bill, antrean offline & preferensi printer).
class PosStorageService {
  PosStorageService._();
  static final PosStorageService instance = PosStorageService._();

  static const _kDarkMode = 'nf_pos_dark_mode';
  static const _kReducedMotion = 'nf_pos_reduced_motion';
  static const _kActiveBranch = 'nf_pos_active_branch_id';
  static const _kTerminalMode = 'nf_pos_store_terminal_mode';
  static const _kTerminalActiveEmp = 'nf_pos_terminal_active_emp';
  static const _kTerminalActiveTs = 'nf_pos_terminal_active_ts';
  static const _kTerminalPinHashes = 'nf_pos_terminal_pin_hashes';
  static const _kCachedEmployees = 'nf_pos_cached_employees';
  static const _kCachedProfile = 'nf_pos_cached_profile';
  static const _kCachedProfileTs = 'nf_pos_cached_profile_ts';
  static const _kCachedInventory = 'nf_pos_cached_inventory';
  static const _kCartDraft = 'nf_pos_cart_draft';
  static const _kHeldBills = 'nf_pos_held_bills';
  static const _kOfflineQueue = 'nf_pos_offline_queue';
  static const _kPrinterJson = 'nf_pos_bt_printer_json';
  static const _kAutoPrint = 'nf_pos_auto_print';
  static const _kAlarmMuted = 'nf_pos_alarm_muted';
  static const _kThermalWidth = 'nf_pos_thermal_width';
  static const _kViewMode = 'nf_pos_view_mode';
  static const _kShiftCache = 'nf_pos_shift_cache';
  static const _kLastBackupAt = 'nf_pos_last_backup_at';
  static const _kPendingParcels = 'nf_pos_pending_parcels';

  Future<bool> loadDarkMode() async =>
      (await SharedPreferences.getInstance()).getBool(_kDarkMode) ?? false;

  Future<void> saveDarkMode(bool v) async =>
      (await SharedPreferences.getInstance()).setBool(_kDarkMode, v);

  Future<bool> loadReducedMotion() async =>
      (await SharedPreferences.getInstance()).getBool(_kReducedMotion) ?? false;

  Future<void> saveReducedMotion(bool v) async =>
      (await SharedPreferences.getInstance()).setBool(_kReducedMotion, v);

  Future<String> loadActiveBranchId() async =>
      (await SharedPreferences.getInstance()).getString(_kActiveBranch) ??
      PosConfig.defaultBranchId;

  Future<void> saveActiveBranchId(String id) async =>
      (await SharedPreferences.getInstance()).setString(_kActiveBranch, id);

  Future<bool> loadTerminalMode() async =>
      (await SharedPreferences.getInstance()).getBool(_kTerminalMode) ?? false;

  Future<void> saveTerminalMode(bool v) async =>
      (await SharedPreferences.getInstance()).setBool(_kTerminalMode, v);

  Future<String> loadViewMode() async =>
      (await SharedPreferences.getInstance()).getString(_kViewMode) ?? 'grid';

  Future<void> saveViewMode(String m) async =>
      (await SharedPreferences.getInstance()).setString(_kViewMode, m);

  Future<bool> loadAutoPrint() async =>
      (await SharedPreferences.getInstance()).getBool(_kAutoPrint) ?? true;

  Future<void> saveAutoPrint(bool v) async =>
      (await SharedPreferences.getInstance()).setBool(_kAutoPrint, v);

  Future<bool> loadAlarmMuted() async =>
      (await SharedPreferences.getInstance()).getBool(_kAlarmMuted) ?? false;

  Future<void> saveAlarmMuted(bool v) async =>
      (await SharedPreferences.getInstance()).setBool(_kAlarmMuted, v);

  Future<String> loadThermalWidth() async =>
      (await SharedPreferences.getInstance()).getString(_kThermalWidth) ?? '58mm';

  Future<void> saveThermalWidth(String w) async =>
      (await SharedPreferences.getInstance()).setString(_kThermalWidth, w);

  Future<PosBluetoothPrinter?> loadPrinter() async {
    final raw = (await SharedPreferences.getInstance()).getString(_kPrinterJson);
    if (raw == null || raw.isEmpty) return null;
    try {
      final m = jsonDecode(raw);
      if (m is Map) return PosBluetoothPrinter.fromJson(Map<String, dynamic>.from(m));
    } catch (_) {}
    return null;
  }

  Future<void> savePrinter(PosBluetoothPrinter? p) async {
    final sp = await SharedPreferences.getInstance();
    if (p == null) {
      await sp.remove(_kPrinterJson);
    } else {
      await sp.setString(_kPrinterJson, jsonEncode(p.toJson()));
    }
  }

  static String hashPinOffline(String employeeId, String pin) {
    final raw = '${PosConfig.pinSalt}$employeeId::${pin.trim()}';
    return sha256.convert(utf8.encode(raw)).toString();
  }

  Future<void> saveOfflinePinHash(String employeeId, String pin) async {
    final sp = await SharedPreferences.getInstance();
    final map = await _loadPinHashMap(sp);
    map[employeeId] = hashPinOffline(employeeId, pin);
    await sp.setString(_kTerminalPinHashes, jsonEncode(map));
  }

  Future<bool> verifyOfflinePinHash(String employeeId, String pin) async {
    final sp = await SharedPreferences.getInstance();
    final map = await _loadPinHashMap(sp);
    final saved = map[employeeId];
    if (saved == null || saved.isEmpty) return false;
    return saved == hashPinOffline(employeeId, pin);
  }

  Future<Map<String, String>> _loadPinHashMap(SharedPreferences sp) async {
    final raw = sp.getString(_kTerminalPinHashes);
    if (raw == null || raw.isEmpty) return {};
    try {
      final parsed = jsonDecode(raw);
      if (parsed is Map) {
        return parsed.map((k, v) => MapEntry('$k', '$v'));
      }
    } catch (_) {}
    return {};
  }

  Future<void> saveTerminalSession(PosUserProfile p) async {
    final sp = await SharedPreferences.getInstance();
    await sp.setString(_kTerminalActiveEmp, jsonEncode(p.toJson()));
    await sp.setInt(_kTerminalActiveTs, DateTime.now().millisecondsSinceEpoch);
  }

  /// Memulihkan sesi PIN Terminal (masa berlaku 16 jam).
  Future<PosUserProfile?> loadTerminalSession() async {
    final sp = await SharedPreferences.getInstance();
    final raw = sp.getString(_kTerminalActiveEmp);
    final ts = sp.getInt(_kTerminalActiveTs) ?? 0;
    if (raw == null || raw.isEmpty) return null;
    if (DateTime.now().millisecondsSinceEpoch - ts >
        const Duration(hours: 16).inMilliseconds) {
      await sp.remove(_kTerminalActiveEmp);
      return null;
    }
    try {
      final m = jsonDecode(raw);
      if (m is Map) return PosUserProfile.fromJson(Map<String, dynamic>.from(m));
    } catch (_) {}
    return null;
  }

  Future<void> clearTerminalSession() async {
    final sp = await SharedPreferences.getInstance();
    await sp.remove(_kTerminalActiveEmp);
    await sp.remove(_kTerminalActiveTs);
  }

  Future<void> saveCachedProfile(PosUserProfile p) async {
    final sp = await SharedPreferences.getInstance();
    await sp.setString(_kCachedProfile, jsonEncode(p.toJson()));
    await sp.setInt(_kCachedProfileTs, DateTime.now().millisecondsSinceEpoch);
  }

  /// Cache profil offline (berlaku 7 hari, selalu tanpa hak Owner).
  Future<PosUserProfile?> loadCachedProfile() async {
    final sp = await SharedPreferences.getInstance();
    final raw = sp.getString(_kCachedProfile);
    final ts = sp.getInt(_kCachedProfileTs) ?? 0;
    if (raw == null || raw.isEmpty) return null;
    if (DateTime.now().millisecondsSinceEpoch - ts >
        const Duration(days: 7).inMilliseconds) {
      return null;
    }
    try {
      final m = jsonDecode(raw);
      if (m is Map) return PosUserProfile.fromJson(Map<String, dynamic>.from(m));
    } catch (_) {}
    return null;
  }

  Future<void> clearSensitiveSession() async {
    final sp = await SharedPreferences.getInstance();
    await sp.remove(_kCachedProfile);
    await sp.remove(_kCachedProfileTs);
    await sp.remove(_kTerminalActiveEmp);
    await sp.remove(_kTerminalActiveTs);
    await sp.remove(_kTerminalPinHashes);
    await sp.remove(_kCachedEmployees);
    await sp.remove(_kCachedInventory);
    await sp.remove(_kCartDraft);
    await sp.remove(_kHeldBills);
    await sp.remove(_kShiftCache);
  }

  Future<void> saveCachedEmployees(List<PosEmployee> list) async {
    final sp = await SharedPreferences.getInstance();
    await sp.setString(
      _kCachedEmployees,
      jsonEncode(list.map((e) => e.toJson()).toList()),
    );
  }

  Future<List<PosEmployee>> loadCachedEmployees() async {
    final raw = (await SharedPreferences.getInstance()).getString(_kCachedEmployees);
    if (raw == null || raw.isEmpty) return <PosEmployee>[];
    try {
      final list = jsonDecode(raw);
      if (list is List) {
        return list
            .whereType<Map>()
            .map((e) => PosEmployee.fromRow(Map<String, dynamic>.from(e)))
            .toList();
      }
    } catch (_) {}
    return <PosEmployee>[];
  }

  Future<void> saveCachedInventory(List<PosProduct> list) async {
    final sp = await SharedPreferences.getInstance();
    await sp.setString(
      _kCachedInventory,
      jsonEncode(list.map((e) => e.toCacheJson()).toList()),
    );
  }

  Future<List<PosProduct>> loadCachedInventory() async {
    final raw = (await SharedPreferences.getInstance()).getString(_kCachedInventory);
    if (raw == null || raw.isEmpty) return <PosProduct>[];
    try {
      final list = jsonDecode(raw);
      if (list is List) {
        return list
            .whereType<Map>()
            .map((e) => PosProduct.fromRow(Map<String, dynamic>.from(e)))
            .toList();
      }
    } catch (_) {}
    return <PosProduct>[];
  }

  Future<void> saveCartDraft(List<PosCartItem> items) async {
    final sp = await SharedPreferences.getInstance();
    await sp.setString(
      _kCartDraft,
      jsonEncode(items.map((e) => e.toStorageJson()).toList()),
    );
  }

  Future<List<PosCartItem>> loadCartDraft() async {
    final raw = (await SharedPreferences.getInstance()).getString(_kCartDraft);
    if (raw == null || raw.isEmpty) return <PosCartItem>[];
    try {
      final list = jsonDecode(raw);
      if (list is List) {
        return list
            .whereType<Map>()
            .map((e) => PosCartItem.fromStorageJson(Map<String, dynamic>.from(e)))
            .toList();
      }
    } catch (_) {}
    return <PosCartItem>[];
  }

  Future<void> saveHeldBills(List<PosHeldBill> bills) async {
    final sp = await SharedPreferences.getInstance();
    await sp.setString(
      _kHeldBills,
      jsonEncode(bills.map((e) => e.toJson()).toList()),
    );
  }

  Future<List<PosHeldBill>> loadHeldBills() async {
    final raw = (await SharedPreferences.getInstance()).getString(_kHeldBills);
    if (raw == null || raw.isEmpty) return <PosHeldBill>[];
    try {
      final list = jsonDecode(raw);
      if (list is List) {
        return list
            .whereType<Map>()
            .map((e) => PosHeldBill.fromJson(Map<String, dynamic>.from(e)))
            .toList();
      }
    } catch (_) {}
    return <PosHeldBill>[];
  }

  Future<void> saveOfflineQueue(List<PosOfflineQueueEntry> list) async {
    final sp = await SharedPreferences.getInstance();
    await sp.setString(
      _kOfflineQueue,
      jsonEncode(list.map((e) => e.toJson()).toList()),
    );
  }

  Future<List<PosOfflineQueueEntry>> loadOfflineQueue() async {
    final raw = (await SharedPreferences.getInstance()).getString(_kOfflineQueue);
    if (raw == null || raw.isEmpty) return <PosOfflineQueueEntry>[];
    try {
      final list = jsonDecode(raw);
      if (list is List) {
        return list
            .whereType<Map>()
            .map((e) => PosOfflineQueueEntry.fromJson(Map<String, dynamic>.from(e)))
            .toList();
      }
    } catch (_) {}
    return <PosOfflineQueueEntry>[];
  }

  Future<void> saveShiftCache(PosShiftState shift) async {
    final sp = await SharedPreferences.getInstance();
    await sp.setString(_kShiftCache, jsonEncode(shift.toJson()));
  }

  Future<PosShiftState?> loadShiftCache() async {
    final raw = (await SharedPreferences.getInstance()).getString(_kShiftCache);
    if (raw == null || raw.isEmpty) return null;
    try {
      final m = jsonDecode(raw);
      if (m is Map) return PosShiftState.fromRow(Map<String, dynamic>.from(m));
    } catch (_) {}
    return null;
  }

  Future<DateTime?> loadLastBackupAt() async {
    final ms = (await SharedPreferences.getInstance()).getInt(_kLastBackupAt);
    if (ms == null || ms <= 0) return null;
    return DateTime.fromMillisecondsSinceEpoch(ms);
  }

  Future<void> saveLastBackupAt(DateTime dt) async {
    final sp = await SharedPreferences.getInstance();
    await sp.setInt(_kLastBackupAt, dt.millisecondsSinceEpoch);
  }

  Future<void> savePendingParcels(List<PosPendingParcelTask> list) async {
    final sp = await SharedPreferences.getInstance();
    await sp.setString(
      _kPendingParcels,
      jsonEncode(list.map((e) => e.toJson()).toList()),
    );
  }

  Future<List<PosPendingParcelTask>> loadPendingParcels() async {
    final raw = (await SharedPreferences.getInstance()).getString(_kPendingParcels);
    if (raw == null || raw.isEmpty) return <PosPendingParcelTask>[];
    try {
      final list = jsonDecode(raw);
      if (list is List) {
        return list
            .whereType<Map>()
            .map((e) => PosPendingParcelTask.fromJson(Map<String, dynamic>.from(e)))
            .where((t) => t.id.isNotEmpty)
            .toList();
      }
    } catch (_) {}
    return <PosPendingParcelTask>[];
  }
}
