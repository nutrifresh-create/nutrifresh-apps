import 'package:shared_preferences/shared_preferences.dart';

/// Penyimpanan preferensi UI non-sensitif untuk NutriFresh Office.
/// Sesuai standar keamanan `web/office.html`, TIDAK PERNAH menyimpan buku kas, gaji,
/// atau data keuangan sensitif di localStorage/SharedPreferences.
class OfficeStorageService {
  OfficeStorageService._();
  static final OfficeStorageService instance = OfficeStorageService._();

  static const _kDarkMode = 'nf_office_dark_mode';
  static const _kReducedMotion = 'nf_office_reduced_motion';
  static const _kLastBackupAt = 'nf_office_last_backup_ms';
  static const _kBranchFilter = 'nf_office_branch_filter';

  Future<bool> loadDarkMode() async {
    final sp = await SharedPreferences.getInstance();
    return sp.getBool(_kDarkMode) ?? false;
  }

  Future<void> saveDarkMode(bool v) async {
    final sp = await SharedPreferences.getInstance();
    await sp.setBool(_kDarkMode, v);
  }

  Future<bool> loadReducedMotion() async {
    final sp = await SharedPreferences.getInstance();
    return sp.getBool(_kReducedMotion) ?? false;
  }

  Future<void> saveReducedMotion(bool v) async {
    final sp = await SharedPreferences.getInstance();
    await sp.setBool(_kReducedMotion, v);
  }

  Future<DateTime?> loadLastBackupAt() async {
    final sp = await SharedPreferences.getInstance();
    final ms = sp.getInt(_kLastBackupAt);
    return ms != null && ms > 0 ? DateTime.fromMillisecondsSinceEpoch(ms) : null;
  }

  Future<void> saveLastBackupAt(DateTime dt) async {
    final sp = await SharedPreferences.getInstance();
    await sp.setInt(_kLastBackupAt, dt.millisecondsSinceEpoch);
  }

  Future<String> loadBranchFilter() async {
    final sp = await SharedPreferences.getInstance();
    return sp.getString(_kBranchFilter) ?? 'ALL';
  }

  Future<void> saveBranchFilter(String branchId) async {
    final sp = await SharedPreferences.getInstance();
    await sp.setString(_kBranchFilter, branchId);
  }
}
