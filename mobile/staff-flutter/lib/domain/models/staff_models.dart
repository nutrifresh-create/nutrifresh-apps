import 'package:flutter/material.dart';

import '../../core/config/staff_config.dart';

/// Mood warna per tab Staff (selaras identitas `web/staff.html`, Grab-style & Botanical Modern Customer).
class StaffTabMood {
  const StaffTabMood({
    required this.key,
    required this.accent,
    required this.accentDark,
    required this.heroStart,
    required this.heroEnd,
    required this.softBg,
    required this.darkTop,
  });

  final String key;
  final Color accent;
  final Color accentDark;
  final Color heroStart;
  final Color heroEnd;
  final Color softBg;
  final Color darkTop;

  static const absensi = StaffTabMood(
    key: 'absensi',
    accent: Color(0xFF0D7A5F),
    accentDark: Color(0xFF5EEAD4),
    heroStart: Color(0xFF0A4D3C),
    heroEnd: Color(0xFF148A6B),
    softBg: Color(0xFFECFDF7),
    darkTop: Color(0xFF082220),
  );
  static const antaran = StaffTabMood(
    key: 'antaran',
    accent: Color(0xFF6D28D9),
    accentDark: Color(0xFFC4B5FD),
    heroStart: Color(0xFF4C1D95),
    heroEnd: Color(0xFF7C3AED),
    softBg: Color(0xFFF5F3FF),
    darkTop: Color(0xFF181129),
  );
  static const ajuan = StaffTabMood(
    key: 'ajuan',
    accent: Color(0xFFEA580C),
    accentDark: Color(0xFFFDBA74),
    heroStart: Color(0xFFB43C09),
    heroEnd: Color(0xFFEA580C),
    softBg: Color(0xFFFFF7ED),
    darkTop: Color(0xFF22130A),
  );
  static const gaji = StaffTabMood(
    key: 'gaji',
    accent: Color(0xFF15803D),
    accentDark: Color(0xFF86EFAC),
    heroStart: Color(0xFF0F4C28),
    heroEnd: Color(0xFF16A34A),
    softBg: Color(0xFFECFDF3),
    darkTop: Color(0xFF0B2115),
  );
  static const tim = StaffTabMood(
    key: 'tim',
    accent: Color(0xFFB45309),
    accentDark: Color(0xFFFCD34D),
    heroStart: Color(0xFF7C2D12),
    heroEnd: Color(0xFFD97706),
    softBg: Color(0xFFFFFBEB),
    darkTop: Color(0xFF211708),
  );
  static const profil = StaffTabMood(
    key: 'profil',
    accent: Color(0xFF0D7A4B),
    accentDark: Color(0xFF95D5B2),
    heroStart: Color(0xFF0E3B28),
    heroEnd: Color(0xFF1B6B4F),
    softBg: Color(0xFFECF8F1),
    darkTop: Color(0xFF0B1E16),
  );

  /// Variasi warna alami yang berganti halus tiap 10 detik di Beranda Staff (identik Customer!).
  static const List<StaffTabMood> absensiAmbient = [
    absensi,
    StaffTabMood(
      key: 'absensi_garden',
      accent: Color(0xFF15803D),
      accentDark: Color(0xFF86EFAC),
      heroStart: Color(0xFF14532D),
      heroEnd: Color(0xFF16A34A),
      softBg: Color(0xFFECFDF3),
      darkTop: Color(0xFF0B2115),
    ),
    StaffTabMood(
      key: 'absensi_sky',
      accent: Color(0xFF0284C7),
      accentDark: Color(0xFF7DD3FC),
      heroStart: Color(0xFF0C4A6E),
      heroEnd: Color(0xFF0284C7),
      softBg: Color(0xFFF0F9FF),
      darkTop: Color(0xFF0A1D2B),
    ),
    StaffTabMood(
      key: 'absensi_mango',
      accent: Color(0xFFD97706),
      accentDark: Color(0xFFFCD34D),
      heroStart: Color(0xFF92400E),
      heroEnd: Color(0xFFD97706),
      softBg: Color(0xFFFFFBEB),
      darkTop: Color(0xFF211708),
    ),
    StaffTabMood(
      key: 'absensi_forest',
      accent: Color(0xFF1B6B4F),
      accentDark: Color(0xFF95D5B2),
      heroStart: Color(0xFF0E3B28),
      heroEnd: Color(0xFF1E7B59),
      softBg: Color(0xFFEBF7F2),
      darkTop: Color(0xFF0B1D17),
    ),
  ];

  static StaffTabMood forKey(String key) {
    switch (key) {
      case 'antaran':
        return antaran;
      case 'ajuan':
        return ajuan;
      case 'gaji':
        return gaji;
      case 'tim':
        return tim;
      case 'profil':
        return profil;
      default:
        return absensi;
    }
  }
}

Map<String, dynamic> mergeRowData(Map<String, dynamic> row) {
  final out = <String, dynamic>{};
  final inner = row['data'];
  if (inner is Map) {
    out.addAll(Map<String, dynamic>.from(inner));
  }
  for (final e in row.entries) {
    if (e.key == 'data') continue;
    if (e.value != null) out[e.key] = e.value;
  }
  return out;
}

double? _toDouble(dynamic v) {
  if (v is num) return v.toDouble();
  if (v == null) return null;
  return double.tryParse('$v');
}

int _toInt(dynamic v, [int fallback = 0]) {
  if (v is num) return v.round();
  return int.tryParse('${v ?? ''}') ?? fallback;
}

String _toStr(dynamic v, [String fallback = '']) {
  final s = '${v ?? ''}'.trim();
  return s.isEmpty ? fallback : s;
}

String formatStaffRoles(String raw) {
  final parts = raw
      .split(RegExp(r'[,;|•]+'))
      .map((s) => s.trim())
      .where((s) => s.isNotEmpty)
      .toList();
  return parts.isEmpty ? 'Karyawan' : parts.join(' • ');
}

/// Profil terverifikasi dari RPC `nf_get_my_staff_profile`.
class StaffProfile {
  const StaffProfile({
    required this.id,
    required this.email,
    required this.name,
    required this.role,
    required this.isOwner,
    this.status = 'Aktif',
    this.avatarUrl = '',
  });

  final String id;
  final String email;
  final String name;
  final String role;
  final bool isOwner;
  final String status;
  final String avatarUrl;

  bool get isLeadOrOwner {
    final lower = role.toLowerCase();
    return isOwner || lower.contains('kepala toko') || lower.contains('owner');
  }

  String get formattedRole => formatStaffRoles(role);

  Map<String, dynamic> toJson() => {
        'id': id,
        'email': email,
        'name': name,
        'role': role,
        'isOwner': isOwner,
        'status': status,
        'avatarUrl': avatarUrl,
      };

  factory StaffProfile.fromJson(Map<String, dynamic> m) => StaffProfile(
        id: _toStr(m['id'], 'STAFF'),
        email: _toStr(m['email']).toLowerCase(),
        name: _toStr(m['name'], 'Karyawan'),
        role: _toStr(m['role'], 'Karyawan'),
        isOwner: m['isOwner'] == true,
        status: _toStr(m['status'], 'Aktif'),
        avatarUrl: _toStr(m['avatarUrl']),
      );
}

/// Rekaman karyawan dari `nf_employees`.
class StaffEmployee {
  const StaffEmployee({
    required this.id,
    required this.name,
    required this.email,
    required this.phone,
    required this.role,
    required this.branch,
    required this.branchId,
    required this.status,
    this.joinDate = '',
    this.employmentType = '',
    this.courierStandby = false,
    this.isDeviceAccount = false,
  });

  final String id;
  final String name;
  final String email;
  final String phone;
  final String role;
  final String branch;
  final String branchId;
  final String status;
  final String joinDate;
  final String employmentType;
  final bool courierStandby;
  final bool isDeviceAccount;

  bool get isActive => status.toLowerCase() != 'non-aktif';

  bool get isIntern =>
      employmentType.toLowerCase() == 'magang' ||
      RegExp(r'magang|pkl', caseSensitive: false).hasMatch(role);

  bool get isExcludedDeviceAccount =>
      isDeviceAccount ||
      name.toLowerCase().contains('perangkat kasir') ||
      email.toLowerCase().startsWith('kasir.');

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'email': email,
        'phone': phone,
        'role': role,
        'branch': branch,
        'branchId': branchId,
        'status': status,
        'joinDate': joinDate,
        'employmentType': employmentType,
        'courierStandby': courierStandby,
        'isDeviceAccount': isDeviceAccount,
      };

  factory StaffEmployee.fromRow(Map<String, dynamic> row) {
    final m = mergeRowData(row);
    return StaffEmployee(
      id: _toStr(m['id']),
      name: _toStr(m['name'], 'Karyawan'),
      email: _toStr(m['email']).toLowerCase(),
      phone: _toStr(m['phone']),
      role: _toStr(m['role'], 'Karyawan'),
      branch: _toStr(m['branch'], 'Cabang 1 - Cilacap Tengah'),
      branchId: _toStr(m['branch_id'] ?? m['branchId'], 'cabang-1'),
      status: _toStr(m['status'], 'Aktif'),
      joinDate: _toStr(m['joinDate'] ?? m['join_date']),
      employmentType: _toStr(m['employmentType'] ?? m['employment_type']),
      courierStandby: m['courierStandby'] == true,
      isDeviceAccount: m['isDeviceAccount'] == true,
    );
  }
}

class BranchGeoConfig {
  const BranchGeoConfig({
    required this.id,
    required this.name,
    required this.lat,
    required this.lng,
    required this.radiusMeters,
  });

  final String id;
  final String name;
  final double lat;
  final double lng;
  final double radiusMeters;
}

/// Pengaturan toko (`nf_settings/store_settings`).
class StaffStoreSettings {
  const StaffStoreSettings({
    this.storeLat = StaffConfig.defaultStoreLat,
    this.storeLng = StaffConfig.defaultStoreLng,
    this.storeRadiusMeters = StaffConfig.defaultStoreRadiusMeters,
    this.shift1Start = '07:00',
    this.shift1End = '14:30',
    this.shift2Start = '14:00',
    this.shift2End = '21:30',
    this.lateToleranceMinutes = 10,
    this.googleMapsApiKey = '',
    this.qrisPayload = '',
    this.qrisMandiriPayload = '',
    this.qrisBriPayload = '',
    this.qrisActiveBank = 'mandiri',
    this.shopAddress = 'Jl. Rinjani, Kec. Cilacap Tengah, Kab. Cilacap',
    this.branches = const [],
  });

  final double storeLat;
  final double storeLng;
  final double storeRadiusMeters;
  final String shift1Start;
  final String shift1End;
  final String shift2Start;
  final String shift2End;
  final int lateToleranceMinutes;
  final String googleMapsApiKey;
  final String qrisPayload;
  final String qrisMandiriPayload;
  final String qrisBriPayload;
  final String qrisActiveBank;
  final String shopAddress;
  final List<BranchGeoConfig> branches;

  BranchGeoConfig resolveGeoForBranch(String branchId, String branchName) {
    final bid = branchId.trim().toLowerCase();
    final bname = branchName.trim().toLowerCase();
    for (final b in branches) {
      if ((bid.isNotEmpty && b.id.toLowerCase() == bid) ||
          (bname.isNotEmpty && b.name.toLowerCase() == bname)) {
        return b;
      }
    }
    return BranchGeoConfig(
      id: branchId.isEmpty ? 'cabang-1' : branchId,
      name: branchName.isEmpty ? 'Cabang 1 - Cilacap Tengah' : branchName,
      lat: storeLat,
      lng: storeLng,
      radiusMeters: storeRadiusMeters,
    );
  }

  Map<String, dynamic> toJson() => {
        'storeLat': storeLat,
        'storeLng': storeLng,
        'storeRadiusMeters': storeRadiusMeters,
        'shift1Start': shift1Start,
        'shift1End': shift1End,
        'shift2Start': shift2Start,
        'shift2End': shift2End,
        'lateToleranceMinutes': lateToleranceMinutes,
        'googleMapsApiKey': googleMapsApiKey,
        'qrisPayload': qrisPayload,
        'qrisMandiriPayload': qrisMandiriPayload,
        'qrisBriPayload': qrisBriPayload,
        'qrisActiveBank': qrisActiveBank,
        'shopAddress': shopAddress,
      };

  factory StaffStoreSettings.fromMap(Map<String, dynamic> raw) {
    final m = mergeRowData(raw);
    final defLat = _toDouble(m['storeLat'] ?? m['lat']) ?? StaffConfig.defaultStoreLat;
    final defLng = _toDouble(m['storeLng'] ?? m['lng']) ?? StaffConfig.defaultStoreLng;
    final defRad = (_toDouble(m['storeRadiusMeters']) ?? StaffConfig.defaultStoreRadiusMeters)
        .clamp(15.0, 2000.0);

    final parsedBranches = <BranchGeoConfig>[];
    final rawBranches = m['branches'];
    if (rawBranches is List) {
      for (final item in rawBranches.whereType<Map>()) {
        final bm = Map<String, dynamic>.from(item);
        parsedBranches.add(
          BranchGeoConfig(
            id: _toStr(bm['id'], 'cabang-1'),
            name: _toStr(bm['name'], 'Cabang Utama'),
            lat: _toDouble(bm['storeLat'] ?? bm['lat']) ?? defLat,
            lng: _toDouble(bm['storeLng'] ?? bm['lng']) ?? defLng,
            radiusMeters: (_toDouble(bm['storeRadiusMeters'] ?? bm['radius']) ?? defRad)
                .clamp(15.0, 2000.0),
          ),
        );
      }
    } else if (rawBranches is Map) {
      for (final entry in rawBranches.entries) {
        if (entry.value is! Map) continue;
        final bm = Map<String, dynamic>.from(entry.value as Map);
        parsedBranches.add(
          BranchGeoConfig(
            id: _toStr(bm['id'], '${entry.key}'),
            name: _toStr(bm['name'], '${entry.key}'),
            lat: _toDouble(bm['storeLat'] ?? bm['lat']) ?? defLat,
            lng: _toDouble(bm['storeLng'] ?? bm['lng']) ?? defLng,
            radiusMeters: (_toDouble(bm['storeRadiusMeters'] ?? bm['radius']) ?? defRad)
                .clamp(15.0, 2000.0),
          ),
        );
      }
    }

    return StaffStoreSettings(
      storeLat: defLat,
      storeLng: defLng,
      storeRadiusMeters: defRad,
      shift1Start: _toStr(m['shift1Start'], '07:00'),
      shift1End: _toStr(m['shift1End'], '14:30'),
      shift2Start: _toStr(m['shift2Start'], '14:00'),
      shift2End: _toStr(m['shift2End'], '21:30'),
      lateToleranceMinutes: _toInt(m['lateToleranceMinutes'], 10),
      googleMapsApiKey: _toStr(m['googleMapsApiKey']),
      qrisPayload: _toStr(m['qrisPayload']),
      qrisMandiriPayload: _toStr(m['qrisMandiriPayload']),
      qrisBriPayload: _toStr(m['qrisBriPayload']),
      qrisActiveBank: _toStr(m['qrisActiveBank'], 'mandiri').toLowerCase(),
      shopAddress: _toStr(
        m['shopAddress'],
        'Jl. Rinjani, Kec. Cilacap Tengah, Kab. Cilacap',
      ),
      branches: parsedBranches,
    );
  }
}

/// Konfigurasi Office (`nf_office_config/main_config`).
class StaffOfficeConfig {
  const StaffOfficeConfig({
    this.overtimeRate = 15000,
    this.lateDeductionRate = 10000,
  });

  final int overtimeRate;
  final int lateDeductionRate;

  Map<String, dynamic> toJson() => {
        'overtimeRate': overtimeRate,
        'lateDeductionRate': lateDeductionRate,
      };

  factory StaffOfficeConfig.fromMap(Map<String, dynamic> raw) {
    final m = mergeRowData(raw);
    return StaffOfficeConfig(
      overtimeRate: _toInt(m['overtimeRate'], 15000),
      lateDeductionRate: _toInt(m['lateDeductionRate'], 10000),
    );
  }
}

/// Catatan Absensi (`nf_attendance`).
class AttendanceRecord {
  const AttendanceRecord({
    required this.id,
    required this.dateStr,
    required this.employeeId,
    required this.employeeName,
    required this.shiftName,
    required this.clockInTime,
    this.clockOutTime = '',
    this.status = 'Tepat Waktu',
    this.photoInUrl = '',
    this.photoOutUrl = '',
    this.durationMinutes = 0,
    this.durationText = '',
    this.distanceMeters = 0,
    this.note = '',
    this.branchId = 'cabang-1',
  });

  final String id;
  final String dateStr;
  final String employeeId;
  final String employeeName;
  final String shiftName;
  final String clockInTime;
  final String clockOutTime;
  final String status;
  final String photoInUrl;
  final String photoOutUrl;
  final int durationMinutes;
  final String durationText;
  final int distanceMeters;
  final String note;
  final String branchId;

  bool get isLate => status.toLowerCase().contains('terlambat');
  bool get hasClockedOut => clockOutTime.trim().isNotEmpty;

  Map<String, dynamic> toJson() => {
        'id': id,
        'date_str': dateStr,
        'employee_id': employeeId,
        'employee_name': employeeName,
        'shift_name': shiftName,
        'clock_in_time': clockInTime,
        'clock_out_time': clockOutTime,
        'status': status,
        'photo_in_url': photoInUrl,
        'photo_out_url': photoOutUrl,
        'durationMinutes': durationMinutes,
        'durationText': durationText,
        'distanceMeters': distanceMeters,
        'note': note,
        'branch_id': branchId,
      };

  factory AttendanceRecord.fromRow(Map<String, dynamic> row) {
    final m = mergeRowData(row);
    return AttendanceRecord(
      id: _toStr(m['id']),
      dateStr: _toStr(m['date_str'] ?? m['dateStr']),
      employeeId: _toStr(m['employee_id'] ?? m['employeeId']),
      employeeName: _toStr(m['employee_name'] ?? m['employeeName']),
      shiftName: _toStr(m['shift_name'] ?? m['shiftName'], 'Shift 1'),
      clockInTime: _toStr(m['clock_in_time'] ?? m['clockInTime']),
      clockOutTime: _toStr(m['clock_out_time'] ?? m['clockOutTime']),
      status: _toStr(m['status'], 'Tepat Waktu'),
      photoInUrl: _toStr(m['photo_in_url'] ?? m['photoInUrl']),
      photoOutUrl: _toStr(m['photo_out_url'] ?? m['photoOutUrl']),
      durationMinutes: _toInt(m['durationMinutes'] ?? m['duration_minutes']),
      durationText: _toStr(m['durationText'] ?? m['duration_text']),
      distanceMeters: _toInt(m['distanceMeters'] ?? m['distance_meters']),
      note: _toStr(m['note']),
      branchId: _toStr(m['branch_id'] ?? m['branchId'], 'cabang-1'),
    );
  }
}

/// Absen Dzikir (`nf_hr_dzikir`).
class DzikirRecord {
  const DzikirRecord({
    required this.id,
    required this.dateStr,
    required this.employeeId,
    required this.employeeName,
    this.pagiAt = '',
    this.petangAt = '',
  });

  final String id;
  final String dateStr;
  final String employeeId;
  final String employeeName;
  final String pagiAt;
  final String petangAt;

  bool get hasPagi => pagiAt.trim().isNotEmpty;
  bool get hasPetang => petangAt.trim().isNotEmpty;

  factory DzikirRecord.fromRow(Map<String, dynamic> row) {
    final m = mergeRowData(row);
    return DzikirRecord(
      id: _toStr(m['id']),
      dateStr: _toStr(m['date_str'] ?? m['dateStr']),
      employeeId: _toStr(m['employee_id'] ?? m['employeeId']),
      employeeName: _toStr(m['employee_name'] ?? m['employeeName']),
      pagiAt: _toStr(m['pagi_at'] ?? m['pagiAt']),
      petangAt: _toStr(m['petang_at'] ?? m['petangAt']),
    );
  }
}

/// Bacaan Dzikir Pagi/Petang dari `assets/data/dzikir_catalog.json`.
class DzikirItem {
  const DzikirItem({
    required this.id,
    required this.title,
    required this.count,
    required this.arabic,
    required this.latin,
    required this.arti,
    required this.faedah,
    this.note = '',
  });

  final String id;
  final String title;
  final int count;
  final String arabic;
  final String latin;
  final String arti;
  final String faedah;
  final String note;

  factory DzikirItem.fromJson(Map<String, dynamic> m) => DzikirItem(
        id: _toStr(m['id']),
        title: _toStr(m['title']),
        count: _toInt(m['count'], 1),
        arabic: _toStr(m['arabic']),
        latin: _toStr(m['latin']),
        arti: _toStr(m['arti']),
        faedah: _toStr(m['faedah']),
        note: _toStr(m['note']),
      );
}

/// Pengumuman Manajemen (`nf_hr_announcements`).
class AnnouncementItem {
  const AnnouncementItem({
    required this.id,
    required this.title,
    required this.body,
    this.priority = 'info',
    this.active = true,
    this.createdBy = '',
    this.createdAt = '',
  });

  final String id;
  final String title;
  final String body;
  final String priority;
  final bool active;
  final String createdBy;
  final String createdAt;

  bool get isUrgent =>
      priority.toLowerCase() == 'urgent' || priority.toLowerCase() == 'penting';

  factory AnnouncementItem.fromRow(Map<String, dynamic> row) {
    final m = mergeRowData(row);
    return AnnouncementItem(
      id: _toStr(m['id']),
      title: _toStr(m['title']),
      body: _toStr(m['body']),
      priority: _toStr(m['priority'], 'info'),
      active: m['active'] != false,
      createdBy: _toStr(m['created_by'] ?? m['createdBy']),
      createdAt: _toStr(m['created_at'] ?? m['createdAt']),
    );
  }
}

/// Jadwal Shift (`nf_hr_schedules`).
class ScheduleRecord {
  const ScheduleRecord({
    required this.id,
    required this.date,
    required this.employeeId,
    required this.employeeName,
    required this.shiftName,
    this.branch = '',
    this.branchId = 'cabang-1',
    this.note = '',
  });

  final String id;
  final String date;
  final String employeeId;
  final String employeeName;
  final String shiftName;
  final String branch;
  final String branchId;
  final String note;

  bool get isNonWork {
    final s = shiftName.toLowerCase();
    return s == 'libur' || s == 'cuti' || s == 'izin' || s == 'sakit';
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'sched_date': date,
        'employee_id': employeeId,
        'employee_name': employeeName,
        'shift_name': shiftName,
        'branch': branch,
        'branch_id': branchId,
        'note': note,
      };

  factory ScheduleRecord.fromRow(Map<String, dynamic> row) {
    final m = mergeRowData(row);
    return ScheduleRecord(
      id: _toStr(m['id']),
      date: _toStr(m['sched_date'] ?? m['date']),
      employeeId: _toStr(m['employee_id'] ?? m['employeeId']),
      employeeName: _toStr(m['employee_name'] ?? m['employeeName']),
      shiftName: _toStr(m['shift_name'] ?? m['shiftName']),
      branch: _toStr(m['branch']),
      branchId: _toStr(m['branch_id'] ?? m['branchId'], 'cabang-1'),
      note: _toStr(m['note']),
    );
  }
}

/// Pengajuan HR (`nf_office_hr_requests`).
class HrRequest {
  const HrRequest({
    required this.id,
    required this.employeeId,
    required this.empName,
    required this.type,
    required this.date,
    required this.status,
    this.branch = '',
    this.branchId = 'cabang-1',
    this.days = 0,
    this.hours = 0,
    this.cashAmount = 0,
    this.durationLabel = '',
    this.note = '',
    this.swapWithEmpId = '',
    this.swapWithEmpName = '',
    this.approvedBy = '',
    this.approvedByRole = '',
  });

  final String id;
  final String employeeId;
  final String empName;
  final String type;
  final String date;
  final String status;
  final String branch;
  final String branchId;
  final int days;
  final double hours;
  final int cashAmount;
  final String durationLabel;
  final String note;
  final String swapWithEmpId;
  final String swapWithEmpName;
  final String approvedBy;
  final String approvedByRole;

  bool get isPending => status == 'Menunggu';
  bool get isApproved => status == 'Disetujui';
  bool get isRejected => status == 'Ditolak';

  Map<String, dynamic> toJson() => {
        'id': id,
        'employeeId': employeeId,
        'emp_name': empName,
        'req_type': type,
        'req_date': date,
        'status': status,
        'branch': branch,
        'branch_id': branchId,
        'days': days,
        'hours': hours,
        'cash_amount': cashAmount,
        'durationLabel': durationLabel,
        'note': note,
        'swapWithEmpId': swapWithEmpId,
        'swapWithEmpName': swapWithEmpName,
        'approvedBy': approvedBy,
        'approvedByRole': approvedByRole,
      };

  factory HrRequest.fromRow(Map<String, dynamic> row) {
    final m = mergeRowData(row);
    return HrRequest(
      id: _toStr(m['id']),
      employeeId: _toStr(m['employeeId'] ?? m['employee_id']),
      empName: _toStr(m['emp_name'] ?? m['empName']),
      type: _toStr(m['req_type'] ?? m['type'], 'Izin'),
      date: _toStr(m['req_date'] ?? m['date']),
      status: _toStr(m['status'], 'Menunggu'),
      branch: _toStr(m['branch']),
      branchId: _toStr(m['branch_id'] ?? m['branchId'], 'cabang-1'),
      days: _toInt(m['days']),
      hours: _toDouble(m['hours']) ?? 0,
      cashAmount: _toInt(m['cash_amount'] ?? m['cashAmount']),
      durationLabel: _toStr(m['durationLabel']),
      note: _toStr(m['note']),
      swapWithEmpId: _toStr(m['swapWithEmpId']),
      swapWithEmpName: _toStr(m['swapWithEmpName']),
      approvedBy: _toStr(m['approvedBy']),
      approvedByRole: _toStr(m['approvedByRole']),
    );
  }
}

/// Rekaman Slip Gaji (`nf_office_payroll`).
class PayrollRecord {
  const PayrollRecord({
    required this.id,
    required this.ym,
    required this.empName,
    required this.baseSalary,
    required this.allowance,
    required this.isPaid,
    required this.paymentStatus,
  });

  final String id;
  final String ym;
  final String empName;
  final int baseSalary;
  final int allowance;
  final bool isPaid;
  final String paymentStatus;

  Map<String, dynamic> toJson() => {
        'id': id,
        'ym': ym,
        'emp_name': empName,
        'base_salary': baseSalary,
        'allowance': allowance,
        'is_paid': isPaid,
        'payment_status': paymentStatus,
      };

  factory PayrollRecord.fromRow(Map<String, dynamic> row) {
    final m = mergeRowData(row);
    return PayrollRecord(
      id: _toStr(m['id']),
      ym: _toStr(m['ym']),
      empName: _toStr(m['emp_name'] ?? m['empName']),
      baseSalary: _toInt(m['base'] ?? m['base_salary'], 1500000),
      allowance: _toInt(m['allowance']),
      isPaid: m['isPaid'] == true || m['is_paid'] == true,
      paymentStatus: _toStr(m['paymentStatus'] ?? m['payment_status'], 'Draft'),
    );
  }
}

/// Pinjaman / Kasbon aktif (`nf_hr_loans`).
class HrLoan {
  const HrLoan({
    required this.id,
    required this.employeeId,
    required this.employeeName,
    required this.totalAmount,
    required this.paidAmount,
    required this.monthlyInstallment,
    required this.status,
    this.note = '',
  });

  final String id;
  final String employeeId;
  final String employeeName;
  final int totalAmount;
  final int paidAmount;
  final int monthlyInstallment;
  final String status;
  final String note;

  bool get isActive => status.toLowerCase() != 'lunas';
  int get remaining => (totalAmount - paidAmount).clamp(0, totalAmount);

  factory HrLoan.fromRow(Map<String, dynamic> row) {
    final m = mergeRowData(row);
    return HrLoan(
      id: _toStr(m['id']),
      employeeId: _toStr(m['employee_id'] ?? m['employeeId']),
      employeeName: _toStr(m['employee_name'] ?? m['employeeName']),
      totalAmount: _toInt(m['total_amount'] ?? m['totalAmount']),
      paidAmount: _toInt(m['paid_amount'] ?? m['paidAmount']),
      monthlyInstallment: _toInt(m['monthly_installment'] ?? m['monthlyInstallment']),
      status: _toStr(m['status'], 'Aktif'),
      note: _toStr(m['note']),
    );
  }
}

/// Kuota Cuti Tahunan (`nf_hr_leave_quotas`).
class LeaveQuota {
  const LeaveQuota({
    required this.id,
    required this.year,
    required this.employeeId,
    required this.employeeName,
    this.annualQuota = 12,
    this.usedDays = 0,
  });

  final String id;
  final int year;
  final String employeeId;
  final String employeeName;
  final int annualQuota;
  final int usedDays;

  factory LeaveQuota.fromRow(Map<String, dynamic> row) {
    final m = mergeRowData(row);
    return LeaveQuota(
      id: _toStr(m['id']),
      year: _toInt(m['year'], DateTime.now().year),
      employeeId: _toStr(m['employee_id'] ?? m['employeeId']),
      employeeName: _toStr(m['employee_name'] ?? m['employeeName']),
      annualQuota: _toInt(m['annual_quota'] ?? m['annualQuota'], 12),
      usedDays: _toInt(m['used_days'] ?? m['usedDays']),
    );
  }
}

/// Item produk pesanan online.
class OrderLineItem {
  const OrderLineItem({
    required this.name,
    required this.qty,
    required this.unit,
    required this.subtotal,
    this.note = '',
  });

  final String name;
  final double qty;
  final String unit;
  final int subtotal;
  final String note;

  factory OrderLineItem.fromMap(Map<String, dynamic> m) => OrderLineItem(
        name: _toStr(m['name'] ?? m['productName'], 'Produk'),
        qty: _toDouble(m['actualQty'] ?? m['qty'] ?? m['weight']) ?? 1,
        unit: _toStr(m['unit'], 'Pcs'),
        subtotal: _toInt(m['subtotal'] ?? m['total']),
        note: _toStr(m['itemNote'] ?? m['note']),
      );
}

/// Tujuan pengiriman pada pesanan multi-alamat (PO Parsel / kirim banyak titik).
class CourierDest {
  const CourierDest({
    required this.index,
    required this.address,
    required this.qty,
    required this.delivered,
    this.deliveredBy = '',
    this.recipientName = '',
    this.lat,
    this.lng,
  });

  final int index;
  final String address;
  final int qty;
  final bool delivered;
  final String deliveredBy;
  final String recipientName;
  final double? lat;
  final double? lng;

  factory CourierDest.fromMap(Map<String, dynamic> m, int idx) => CourierDest(
        index: _toInt(m['destIdx'], idx),
        address: _toStr(m['address']),
        qty: _toInt(m['qty'], 1),
        delivered: m['delivered'] == true,
        deliveredBy: _toStr(m['deliveredBy']),
        recipientName: _toStr(m['recipientName'] ?? m['name']),
        lat: _toDouble(m['lat']),
        lng: _toDouble(m['lng']),
      );
}

/// Pesan obrolan pesanan (Kurir ↔ Pelanggan / Kasir).
class CourierChatMsg {
  const CourierChatMsg({
    required this.id,
    required this.sender,
    required this.name,
    required this.text,
    this.imageUrl = '',
    this.at = '',
  });

  final String id;
  final String sender;
  final String name;
  final String text;
  final String imageUrl;
  final String at;

  bool get isCourier => sender == 'courier' || sender == 'staff' || sender == 'kasir';

  factory CourierChatMsg.fromMap(Map<String, dynamic> m) => CourierChatMsg(
        id: _toStr(m['id']),
        sender: _toStr(m['sender'], 'customer'),
        name: _toStr(m['name']),
        text: _toStr(m['text']),
        imageUrl: _toStr(m['imageUrl'] ?? m['image_url']),
        at: _toStr(m['at']),
      );
}

/// Pesanan Pengantaran Kurir (`nf_online_orders` + cross-check VOID `nf_transactions`).
class CourierOrder {
  const CourierOrder({
    required this.id,
    required this.orderCode,
    required this.customerName,
    required this.customerPhone,
    required this.deliveryMode,
    required this.address,
    required this.paymentMethod,
    required this.orderStatus,
    required this.estimatedTotal,
    required this.finalTotal,
    required this.shippingFee,
    required this.discountRp,
    required this.dpAmount,
    required this.paymentStatus,
    this.receiptToken = '',
    this.linkedTxId = '',
    this.branchId = 'cabang-1',
    this.courierName = '',
    this.courierEmail = '',
    this.deliveryChannel = '',
    this.ojolProvider = '',
    this.trackingUrl = '',
    this.weighPhotoUrl = '',
    this.parcelPhotoUrl = '',
    this.deliveryProofUrl = '',
    this.institution = '',
    this.deliveryDate = '',
    this.deliveryTime = '',
    this.isParcelOrder = false,
    this.isVoided = false,
    this.wasDeliveredBeforeVoid = false,
    this.voidReason = '',
    this.voidedBy = '',
    this.customerLat,
    this.customerLng,
    this.courierLiveLat,
    this.courierLiveLng,
    this.createdAt = '',
    this.items = const [],
    this.destinations = const [],
    this.chat = const [],
  });

  final String id;
  final String orderCode;
  final String customerName;
  final String customerPhone;
  final String deliveryMode;
  final String address;
  final String paymentMethod;
  final String orderStatus;
  final int estimatedTotal;
  final int finalTotal;
  final int shippingFee;
  final int discountRp;
  final int dpAmount;
  final String paymentStatus;
  final String receiptToken;
  final String linkedTxId;
  final String branchId;
  final String courierName;
  final String courierEmail;
  final String deliveryChannel;
  final String ojolProvider;
  final String trackingUrl;
  final String weighPhotoUrl;
  final String parcelPhotoUrl;
  final String deliveryProofUrl;
  final String institution;
  final String deliveryDate;
  final String deliveryTime;
  final bool isParcelOrder;
  final bool isVoided;
  final bool wasDeliveredBeforeVoid;
  final String voidReason;
  final String voidedBy;
  final double? customerLat;
  final double? customerLng;
  final double? courierLiveLat;
  final double? courierLiveLng;
  final String createdAt;
  final List<OrderLineItem> items;
  final List<CourierDest> destinations;
  final List<CourierChatMsg> chat;

  bool get isPickup => deliveryMode.toLowerCase().contains('ambil di toko');
  bool get isParcel => isParcelOrder || id.startsWith('PO-') || orderCode.startsWith('PO-');

  bool get isCancelledOrVoid {
    final s = orderStatus.toLowerCase();
    return isVoided || s.contains('void') || s.startsWith('dibatalkan') || s == 'batal';
  }

  bool get isReadyForPickup =>
      !isCancelledOrVoid &&
      (orderStatus == 'Siap Diambil Kurir' || orderStatus == 'Siap Kirim');

  bool get isOnDelivery => !isCancelledOrVoid && orderStatus == 'Diantar Kurir';
  bool get isOjolDelivery => !isCancelledOrVoid && orderStatus == 'Diantar Ojol';
  bool get isWaitingCodDeposit =>
      !isCancelledOrVoid && orderStatus == 'Terkirim • Tunggu Setor COD';
  bool get isDone =>
      !isCancelledOrVoid &&
      (orderStatus == 'Terkirim • Lunas' || orderStatus == 'Selesai');

  bool get isActiveTab =>
      !isCancelledOrVoid &&
      (isReadyForPickup ||
          orderStatus == 'Disetujui — Siap Kirim' ||
          isOnDelivery ||
          isOjolDelivery ||
          isWaitingCodDeposit);

  int get effectiveSubtotal => finalTotal > 0 ? finalTotal : estimatedTotal;
  int get grandTotal => (effectiveSubtotal + shippingFee - discountRp).clamp(0, 999999999);
  int get codDueAmount => (grandTotal - dpAmount).clamp(0, grandTotal);

  bool get isCodMethod =>
      RegExp(r'cash|tunai|cod', caseSensitive: false).hasMatch(paymentMethod);
  bool get isUnpaidCod =>
      !isCancelledOrVoid && isCodMethod && paymentStatus.toLowerCase() != 'lunas';

  bool get hasCustomerPin =>
      customerLat != null &&
      customerLng != null &&
      customerLat!.abs() > 0.01 &&
      customerLng!.abs() > 0.01;

  bool isOwnedBy(StaffProfile profile) {
    if (courierEmail.isNotEmpty &&
        courierEmail.toLowerCase() == profile.email.toLowerCase()) {
      return true;
    }
    if (courierName.isNotEmpty &&
        courierName.toLowerCase() == profile.name.toLowerCase()) {
      return true;
    }
    return false;
  }

  String get displayPhotoUrl =>
      parcelPhotoUrl.isNotEmpty ? parcelPhotoUrl : weighPhotoUrl;

  factory CourierOrder.fromRow(
    Map<String, dynamic> row, {
    Map<String, Map<String, dynamic>>? voidTxById,
  }) {
    final m = mergeRowData(row);
    final id = _toStr(m['id']);
    final linkedTxId = _toStr(m['linked_tx_id'] ?? m['linkedTxId']);
    final voidTx = (voidTxById != null && linkedTxId.isNotEmpty)
        ? voidTxById[linkedTxId]
        : (voidTxById != null ? voidTxById['ORD::$id'] : null);

    final rawItems = (m['weighedItems'] is List && (m['weighedItems'] as List).isNotEmpty)
        ? m['weighedItems'] as List
        : (m['items'] is List ? m['items'] as List : const []);
    final items = rawItems
        .whereType<Map>()
        .map((e) => OrderLineItem.fromMap(Map<String, dynamic>.from(e)))
        .toList(growable: false);

    final rawDests = m['destinations'] is List ? m['destinations'] as List : const [];
    final dests = <CourierDest>[];
    for (var i = 0; i < rawDests.length; i++) {
      final d = rawDests[i];
      if (d is Map) dests.add(CourierDest.fromMap(Map<String, dynamic>.from(d), i));
    }

    final rawChat = m['order_chat'] is List
        ? m['order_chat'] as List
        : (m['orderChat'] is List ? m['orderChat'] as List : const []);
    final chat = rawChat
        .whereType<Map>()
        .map((e) => CourierChatMsg.fromMap(Map<String, dynamic>.from(e)))
        .toList(growable: false);

    final st = _toStr(m['order_status'] ?? m['orderStatus'], 'Menunggu Timbang');
    final isVoid = m['isVoided'] == true || voidTx != null;
    final prevStatus = _toStr(m['previousStatus']);
    final wasDeliv = m['wasDeliveredBeforeVoid'] == true ||
        prevStatus.toLowerCase().contains('diantar') ||
        prevStatus.toLowerCase().contains('terkirim');

    return CourierOrder(
      id: id,
      orderCode: _toStr(m['order_code'] ?? m['orderCode'], id),
      customerName: _toStr(m['customer_name'] ?? m['customerName'], 'Pelanggan'),
      customerPhone: _toStr(m['customer_phone'] ?? m['customerPhone']),
      deliveryMode: _toStr(m['delivery_mode'] ?? m['deliveryMode'], 'Kirim ke Rumah'),
      address: _toStr(m['address']),
      paymentMethod: _toStr(m['payment_method'] ?? m['paymentMethod'], 'Tunai / COD'),
      orderStatus: isVoid && !st.toLowerCase().contains('void') && !st.toLowerCase().startsWith('dibatalkan')
          ? 'Dibatalkan (VOID)'
          : st,
      estimatedTotal: _toInt(m['estimated_total'] ?? m['estimatedTotal']),
      finalTotal: _toInt(m['final_total'] ?? m['finalTotal']),
      shippingFee: _toInt(m['shipping_fee'] ?? m['shippingFee']),
      discountRp: _toInt(m['discountRp'] ?? m['voucherDiscount']),
      dpAmount: _toInt(m['dpAmount']),
      paymentStatus: _toStr(m['paymentStatus']),
      receiptToken: _toStr(m['receipt_token'] ?? m['receiptToken']),
      linkedTxId: linkedTxId,
      branchId: _toStr(m['branch_id'] ?? m['branchId'], 'cabang-1'),
      courierName: _toStr(m['courier_name'] ?? m['courierName']),
      courierEmail: _toStr(m['courierEmail'] ?? m['assignedCourierEmail']).toLowerCase(),
      deliveryChannel: _toStr(m['deliveryChannel']),
      ojolProvider: _toStr(m['ojolProvider']),
      trackingUrl: _toStr(m['trackingUrl']),
      weighPhotoUrl: _toStr(m['weigh_photo_url'] ?? m['weighPhotoUrl']),
      parcelPhotoUrl: _toStr(m['parcelPhotoUrl']),
      deliveryProofUrl: _toStr(m['delivery_proof_url'] ?? m['deliveryProofUrl']),
      institution: _toStr(m['institution']),
      deliveryDate: _toStr(m['deliveryDate']),
      deliveryTime: _toStr(m['deliveryTime']),
      isParcelOrder: m['isParcelOrder'] == true,
      isVoided: isVoid,
      wasDeliveredBeforeVoid: wasDeliv,
      voidReason: _toStr(m['voidReason'] ?? voidTx?['voidReason']),
      voidedBy: _toStr(m['voidedBy'] ?? m['cancelledBy'] ?? voidTx?['voidedBy']),
      customerLat: _toDouble(m['customerLat']),
      customerLng: _toDouble(m['customerLng']),
      courierLiveLat: _toDouble(m['courierLiveLat']),
      courierLiveLng: _toDouble(m['courierLiveLng']),
      createdAt: _toStr(m['created_at'] ?? m['createdAt']),
      items: items,
      destinations: dests,
      chat: chat,
    );
  }
}

/// Preferensi Pengingat Dzikir & Shift (Native AlarmManager).
class StaffReminderPrefs {
  const StaffReminderPrefs({
    this.enabled = true,
    this.pagi = '06:00',
    this.petang = '16:30',
    this.shiftLeadMin = 45,
  });

  final bool enabled;
  final String pagi;
  final String petang;
  final int shiftLeadMin;

  StaffReminderPrefs copyWith({
    bool? enabled,
    String? pagi,
    String? petang,
    int? shiftLeadMin,
  }) =>
      StaffReminderPrefs(
        enabled: enabled ?? this.enabled,
        pagi: pagi ?? this.pagi,
        petang: petang ?? this.petang,
        shiftLeadMin: shiftLeadMin ?? this.shiftLeadMin,
      );

  Map<String, dynamic> toJson() => {
        'enabled': enabled,
        'pagi': pagi,
        'petang': petang,
        'shiftLeadMin': shiftLeadMin,
      };

  factory StaffReminderPrefs.fromJson(Map<String, dynamic> m) =>
      StaffReminderPrefs(
        enabled: m['enabled'] != false,
        pagi: _toStr(m['pagi'], '06:00'),
        petang: _toStr(m['petang'], '16:30'),
        shiftLeadMin: _toInt(m['shiftLeadMin'], 45),
      );
}
