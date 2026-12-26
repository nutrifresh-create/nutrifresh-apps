import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/utils/terbilang.dart';
import '../../../../data/services/staff_native_bridges.dart';
import '../../../../data/services/staff_storage_service.dart';
import '../../../../data/services/staff_supabase_service.dart';
import '../../../../domain/models/staff_models.dart';

class StaffGpsState {
  const StaffGpsState({
    this.checking = false,
    this.lat,
    this.lng,
    this.accuracyMeters,
    this.distanceMeters,
    this.withinRadius = false,
    this.errorMessage = '',
  });

  final bool checking;
  final double? lat;
  final double? lng;
  final double? accuracyMeters;
  final double? distanceMeters;
  final bool withinRadius;
  final String errorMessage;

  bool get hasCoords => lat != null && lng != null;
}

class PayslipSummary {
  const PayslipSummary({
    required this.ym,
    required this.hadir,
    required this.telat,
    required this.lemburJam,
    required this.baseSalary,
    required this.allowance,
    required this.overtimeBonus,
    required this.lateCut,
    required this.kasbonCut,
    required this.netPay,
    required this.isPaid,
    required this.paymentStatus,
    required this.overtimeRate,
    required this.lateRate,
  });

  final String ym;
  final int hadir;
  final int telat;
  final double lemburJam;
  final int baseSalary;
  final int allowance;
  final int overtimeBonus;
  final int lateCut;
  final int kasbonCut;
  final int netPay;
  final bool isPaid;
  final String paymentStatus;
  final int overtimeRate;
  final int lateRate;

  int get bruto => baseSalary + allowance + overtimeBonus;
  int get totalPotongan => lateCut + kasbonCut;
}

/// ViewModel utama tunggal NutriFresh Staff & Kurir (Auth, Absensi, Dzikir, Jadwal, Antaran, Ajuan, Gaji, Tim & Pengaturan).
class StaffViewModel extends ChangeNotifier {
  StaffViewModel({
    required StaffSupabaseService service,
    required StaffStorageService storage,
  })  : _service = service,
        _storage = storage;

  final StaffSupabaseService _service;
  final StaffStorageService _storage;

  StaffProfile? _profile;
  StaffProfile? get profile => _profile;

  StaffEmployee? _empRecord;
  StaffEmployee? get empRecord => _empRecord;

  bool _isAuthenticated = false;
  bool get isAuthenticated => _isAuthenticated;

  bool _isOfflineReadOnly = false;
  bool get isOfflineReadOnly => _isOfflineReadOnly;
  String _offlineSavedAt = '';
  String get offlineSavedAt => _offlineSavedAt;

  bool _loadingAuth = false;
  bool get loadingAuth => _loadingAuth;

  bool _loadingData = false;
  bool get loadingData => _loadingData;

  String? _authError;
  String? get authError => _authError;

  StaffStoreSettings _settings = const StaffStoreSettings();
  StaffStoreSettings get settings => _settings;

  StaffOfficeConfig _officeConfig = const StaffOfficeConfig();
  StaffOfficeConfig get officeConfig => _officeConfig;

  List<StaffEmployee> _employees = const [];
  List<StaffEmployee> get employees => _employees;

  List<AttendanceRecord> _attendance = const [];
  List<AttendanceRecord> get attendance => _attendance;

  List<DzikirRecord> _dzikir = const [];
  List<DzikirRecord> get dzikir => _dzikir;

  List<AnnouncementItem> _announcements = const [];
  List<AnnouncementItem> get announcements => _announcements;

  List<ScheduleRecord> _schedules = const [];
  List<ScheduleRecord> get schedules => _schedules;

  List<HrRequest> _hrRequests = const [];
  List<HrRequest> get hrRequests => _hrRequests;

  List<PayrollRecord> _payroll = const [];
  List<PayrollRecord> get payroll => _payroll;

  List<HrLoan> _loans = const [];
  List<HrLoan> get loans => _loans;

  List<LeaveQuota> _leaveQuotas = const [];
  List<LeaveQuota> get leaveQuotas => _leaveQuotas;

  List<CourierOrder> _courierOrders = const [];
  List<CourierOrder> get courierOrders => _courierOrders;

  StaffGpsState _gps = const StaffGpsState();
  StaffGpsState get gps => _gps;

  StaffReminderPrefs _reminderPrefs = const StaffReminderPrefs();
  StaffReminderPrefs get reminderPrefs => _reminderPrefs;

  List<DzikirItem> _dzikirPagiItems = const [];
  List<DzikirItem> get dzikirPagiItems => _dzikirPagiItems;
  List<DzikirItem> _dzikirPetangItems = const [];
  List<DzikirItem> get dzikirPetangItems => _dzikirPetangItems;

  String _teamBranchFilter = 'ALL';
  String get teamBranchFilter => _teamBranchFilter;

  int _gmapsUsedThisMonth = 0;
  int _gmapsMonthlyCap = 1500;
  int get gmapsUsedThisMonth => _gmapsUsedThisMonth;
  int get gmapsMonthlyCap => _gmapsMonthlyCap;
  bool get canUseGoogleMapsThisMonth =>
      _settings.googleMapsApiKey.trim().isNotEmpty &&
      _gmapsUsedThisMonth < _gmapsMonthlyCap;

  String _deviceId = '';
  RealtimeChannel? _rtChannel;
  Timer? _rtDebounce;
  bool _disposed = false;

  // ==================== COMPUTED PROPERTIES ====================
  String get myBranchName =>
      _empRecord?.branch.isNotEmpty == true
          ? _empRecord!.branch
          : 'Cabang 1 - Cilacap Tengah';

  String get myBranchId =>
      _empRecord?.branchId.isNotEmpty == true ? _empRecord!.branchId : 'cabang-1';

  BranchGeoConfig get myBranchGeo =>
      _settings.resolveGeoForBranch(myBranchId, myBranchName);

  bool get isLeadOrOwner => _profile?.isLeadOrOwner == true;
  bool get isOwner => _profile?.isOwner == true;
  bool get isCourierStandby => _empRecord?.courierStandby == true;

  bool isMyRecord({String empId = '', String empName = ''}) {
    final p = _profile;
    if (p == null) return false;
    if (empId.isNotEmpty &&
        (empId == p.id || (_empRecord != null && empId == _empRecord!.id))) {
      return true;
    }
    if (empName.isNotEmpty && empName.toLowerCase() == p.name.toLowerCase()) {
      return true;
    }
    return false;
  }

  List<AttendanceRecord> get myAttendance => _attendance
      .where((a) => isMyRecord(empId: a.employeeId, empName: a.employeeName))
      .toList(growable: false);

  AttendanceRecord? get todayAttendance {
    final today = todayWibYmd();
    for (final a in myAttendance) {
      if (a.dateStr == today) return a;
    }
    return null;
  }

  bool get isClockedInToday =>
      todayAttendance != null && !todayAttendance!.hasClockedOut;

  DzikirRecord? get todayDzikir {
    final today = todayWibYmd();
    for (final d in _dzikir) {
      if (d.dateStr == today &&
          isMyRecord(empId: d.employeeId, empName: d.employeeName)) {
        return d;
      }
    }
    return null;
  }

  DzikirRecord? dzikirForDate(String ymd) {
    for (final d in _dzikir) {
      if (d.dateStr == ymd &&
          isMyRecord(empId: d.employeeId, empName: d.employeeName)) {
        return d;
      }
    }
    return null;
  }

  List<ScheduleRecord> get mySchedules => _schedules
      .where((s) => isMyRecord(empId: s.employeeId, empName: s.employeeName))
      .toList(growable: false);

  ScheduleRecord? get todaySchedule {
    final today = todayWibYmd();
    for (final s in mySchedules) {
      if (s.date == today) return s;
    }
    return null;
  }

  /// Auto-pilih shift awal (memperbaiki bug `web/staff.html` yang cek `me.employmentType` bukan `empRecord.employmentType`!).
  String computeDefaultShift() {
    final sched = todaySchedule;
    if (sched != null &&
        !sched.isNonWork &&
        sched.shiftName.isNotEmpty &&
        sched.shiftName != 'Full Day') {
      return sched.shiftName;
    }
    final isIntern = _empRecord?.isIntern == true ||
        RegExp(r'magang|pkl', caseSensitive: false).hasMatch(_profile?.role ?? '');
    final hour = nowWib().hour;
    if (isIntern) {
      return hour < 12 ? 'Magang Pagi' : 'Magang Siang';
    }
    return hour < 12 ? 'Shift 1' : 'Shift 2';
  }

  List<HrRequest> get myHrRequests => _hrRequests
      .where((r) => isMyRecord(empId: r.employeeId, empName: r.empName))
      .toList(growable: false);

  int get remainingLeaveDays {
    final year = nowWib().year;
    LeaveQuota? q;
    for (final item in _leaveQuotas) {
      if (item.year == year &&
          isMyRecord(empId: item.employeeId, empName: item.employeeName)) {
        q = item;
        break;
      }
    }
    final quota = q?.annualQuota ?? 12;
    final usedFromReqs = myHrRequests
        .where((r) =>
            r.isApproved &&
            r.type.toLowerCase() == 'cuti' &&
            r.date.startsWith('$year-'))
        .fold<int>(0, (sum, r) => sum + (r.days > 0 ? r.days : 1));
    final used = usedFromReqs > (q?.usedDays ?? 0) ? usedFromReqs : (q?.usedDays ?? 0);
    return (quota - used).clamp(0, quota);
  }

  List<HrLoan> get myActiveLoans => _loans
      .where((l) =>
          l.isActive &&
          isMyRecord(empId: l.employeeId, empName: l.employeeName))
      .toList(growable: false);

  int get myRemainingLoanTotal =>
      myActiveLoans.fold<int>(0, (sum, l) => sum + l.remaining);

  int get myMonthlyLoanInstallment =>
      myActiveLoans.fold<int>(0, (sum, l) => sum + l.monthlyInstallment);

  List<StaffEmployee> get activeBranchCoworkers => _employees
      .where((e) =>
          e.isActive &&
          !e.isExcludedDeviceAccount &&
          !isMyRecord(empId: e.id, empName: e.name) &&
          (e.branch.toLowerCase() == myBranchName.toLowerCase() ||
              e.branchId.toLowerCase() == myBranchId.toLowerCase()))
      .toList(growable: false);

  // ==================== COURIER STATS ====================
  int get readyDeliveryCount =>
      _courierOrders.where((o) => o.isReadyForPickup).length;

  int get onWayDeliveryCount =>
      _courierOrders.where((o) => o.isOnDelivery).length;

  int get waitingCodCount =>
      _courierOrders.where((o) => o.isWaitingCodDeposit).length;

  int get activeDeliveryCount =>
      _courierOrders.where((o) => o.isActiveTab).length;

  int get cancelledDeliveryCount =>
      _courierOrders.where((o) => o.isCancelledOrVoid).length;

  int get codToDepositTotal {
    final p = _profile;
    return _courierOrders
        .where((o) =>
            (o.isOnDelivery || o.isWaitingCodDeposit) &&
            o.isUnpaidCod &&
            (p == null || isOwner || o.isOwnedBy(p)))
        .fold<int>(0, (sum, o) => sum + o.codDueAmount);
  }

  CourierOrder? findOrderById(String idOrCode) {
    for (final o in _courierOrders) {
      if (o.id == idOrCode || o.orderCode == idOrCode) return o;
    }
    return null;
  }

  // ==================== TEAM (OWNER / KEPALA TOKO) ====================
  List<String> get availableBranches {
    final set = <String>{};
    for (final e in _employees) {
      if (e.branch.isNotEmpty) set.add(e.branch);
    }
    if (myBranchName.isNotEmpty) set.add(myBranchName);
    final list = set.toList()..sort();
    return list;
  }

  String get effectiveTeamBranch =>
      isOwner ? _teamBranchFilter : myBranchName;

  void setTeamBranchFilter(String branch) {
    if (_teamBranchFilter == branch) return;
    _teamBranchFilter = branch;
    _safeNotify();
  }

  List<StaffEmployee> get teamEmployees {
    final b = effectiveTeamBranch;
    return _employees
        .where((e) =>
            e.isActive &&
            !e.isExcludedDeviceAccount &&
            (b == 'ALL' || e.branch.toLowerCase() == b.toLowerCase()))
        .toList(growable: false);
  }

  List<HrRequest> get teamReviewRequests {
    final b = effectiveTeamBranch;
    return _hrRequests
        .where((r) {
          if (b != 'ALL' &&
              r.branch.isNotEmpty &&
              r.branch.toLowerCase() != b.toLowerCase()) {
            return false;
          }
          // Kepala Toko tidak melihat Kasbon (hanya Owner)
          if (!isOwner && r.type.toLowerCase() == 'kasbon') return false;
          return true;
        })
        .take(40)
        .toList(growable: false);
  }

  int get pendingTeamApprovalCount => teamReviewRequests
      .where((r) =>
          r.isPending && (isOwner || !isMyRecord(empId: r.employeeId, empName: r.empName)))
      .length;

  // ==================== PAYSLIP CALCULATION ====================
  PayslipSummary computePayslip(String ym) {
    final attMonth = myAttendance.where((a) => a.dateStr.startsWith(ym)).toList();
    final hadir = attMonth.length;
    final telat = attMonth.where((a) => a.isLate).length;

    final reqsMonth = myHrRequests
        .where((r) => r.isApproved && r.date.startsWith(ym))
        .toList();
    final lemburJam = reqsMonth
        .where((r) => r.type.toLowerCase() == 'lembur')
        .fold<double>(0, (s, r) => s + r.hours);
    final kasbonCut = reqsMonth
        .where((r) => r.type.toLowerCase() == 'kasbon')
        .fold<int>(0, (s, r) => s + r.cashAmount);

    PayrollRecord? payRow;
    final nameLower = (_profile?.name ?? '').toLowerCase();
    for (final p in _payroll) {
      if (p.id == '$ym::${_profile?.name ?? ''}' ||
          (p.ym == ym && p.empName.toLowerCase() == nameLower)) {
        payRow = p;
        break;
      }
    }

    final baseSalary = payRow?.baseSalary ?? 1500000;
    final allowance = payRow?.allowance ?? 0;
    final otRate = _officeConfig.overtimeRate;
    final lateRate = _officeConfig.lateDeductionRate;
    final overtimeBonus = (lemburJam * otRate).round();
    final lateCut = telat * lateRate;
    final netPay = (baseSalary + allowance + overtimeBonus - lateCut - kasbonCut)
        .clamp(0, 999999999);

    return PayslipSummary(
      ym: ym,
      hadir: hadir,
      telat: telat,
      lemburJam: lemburJam,
      baseSalary: baseSalary,
      allowance: allowance,
      overtimeBonus: overtimeBonus,
      lateCut: lateCut,
      kasbonCut: kasbonCut,
      netPay: netPay,
      isPaid: payRow?.isPaid == true,
      paymentStatus: payRow?.paymentStatus ?? 'Draft',
      overtimeRate: otRate,
      lateRate: lateRate,
    );
  }

  // ==================== LIFECYCLE & AUTH ====================
  Future<void> boot() async {
    _deviceId = await _storage.getOrCreateDeviceId();
    _reminderPrefs = await _storage.readReminderPrefs();
    final q = await _storage.readGmapsQuotaStatus();
    _gmapsUsedThisMonth = q.used;
    _gmapsMonthlyCap = q.cap;
    await _loadDzikirCatalog();

    if (_service.currentSession != null) {
      try {
        _profile = await _service.verifyStaffProfile();
        _isAuthenticated = true;
        _isOfflineReadOnly = false;
        _safeNotify();
        await loadAllData(silent: true);
        return;
      } catch (e) {
        // Jika error jaringan/offline, coba muat cache read-only lokal
        final cached = await _storage.readOfflineSnapshot();
        if (cached != null && _isNetworkError(e)) {
          _hydrateOfflineSnapshot(cached);
          _isAuthenticated = true;
          _isOfflineReadOnly = true;
          _safeNotify();
          return;
        }
        _authError = e is StaffFriendlyException ? e.message : null;
      }
    }
    _isAuthenticated = false;
    _safeNotify();
  }

  Future<bool> loginWithGoogle() async {
    _loadingAuth = true;
    _authError = null;
    _safeNotify();
    try {
      final completed = await _service.signInWithGoogle();
      if (!completed) {
        _loadingAuth = false;
        _safeNotify();
        return false;
      }
      _profile = await _service.verifyStaffProfile();
      _isAuthenticated = true;
      _isOfflineReadOnly = false;
      _loadingAuth = false;
      _safeNotify();
      await loadAllData(silent: false);
      return true;
    } catch (e) {
      _authError = e is StaffFriendlyException
          ? e.message
          : 'Gagal masuk dengan Google: $e';
      _loadingAuth = false;
      _safeNotify();
      return false;
    }
  }

  /// Dipanggil saat kembali dari OAuth callback deep link.
  Future<bool> completeOAuthCallbackIfReady() async {
    if (_service.currentSession == null) return false;
    try {
      _profile = await _service.verifyStaffProfile();
      _isAuthenticated = true;
      _isOfflineReadOnly = false;
      _authError = null;
      _safeNotify();
      await loadAllData(silent: true);
      return true;
    } catch (e) {
      _authError = e is StaffFriendlyException ? e.message : '$e';
      _safeNotify();
      return false;
    }
  }

  Future<void> logout() async {
    _rtDebounce?.cancel();
    _rtDebounce = null;
    await _service.removeChannel(_rtChannel);
    _rtChannel = null;
    await StaffCourierGpsBridge.instance.stopLiveTracking();
    await _storage.clearSessionSensitiveCache();
    await _service.signOutAll();
    _profile = null;
    _empRecord = null;
    _employees = const [];
    _attendance = const [];
    _dzikir = const [];
    _announcements = const [];
    _schedules = const [];
    _hrRequests = const [];
    _payroll = const [];
    _loans = const [];
    _leaveQuotas = const [];
    _courierOrders = const [];
    _isAuthenticated = false;
    _isOfflineReadOnly = false;
    _safeNotify();
  }

  // ==================== DATA LOADING & REALTIME ====================
  Future<void> loadAllData({bool silent = false}) async {
    if (!_isAuthenticated || _profile == null) return;
    if (!silent) {
      _loadingData = true;
      _safeNotify();
    }
    try {
      final snap = await _service.fetchAllOperationalData();
      _settings = snap.settings;
      _officeConfig = snap.officeConfig;
      _employees = snap.employees;
      _attendance = snap.attendance;
      _dzikir = snap.dzikir;
      _announcements = snap.announcements;
      _schedules = snap.schedules;
      _hrRequests = snap.hrRequests;
      _payroll = snap.payroll;
      _loans = snap.loans;
      _leaveQuotas = snap.leaveQuotas;
      _courierOrders = snap.courierOrders;
      _isOfflineReadOnly = false;

      // Cocokkan record karyawan berdasarkan email
      _empRecord = null;
      for (final e in _employees) {
        if (e.email == _profile!.email || e.id == _profile!.id) {
          _empRecord = e;
          break;
        }
      }

      // Simpan snapshot offline read-only (hanya slip gaji milik karyawan aktif!)
      final myNameLower = _profile!.name.toLowerCase();
      final myPayrollOnly = _payroll
          .where((p) =>
              p.empName.toLowerCase() == myNameLower ||
              p.id.toLowerCase().endsWith('::$myNameLower'))
          .toList(growable: false);
      await _storage.saveOfflineSnapshot(
        profile: _profile!,
        empRecord: _empRecord,
        settings: _settings,
        officeConfig: _officeConfig,
        mySchedules: mySchedules,
        myPayroll: myPayrollOnly,
        myAttendance: myAttendance,
        myHrRequests: myHrRequests,
      );

      // Sinkronkan pengingat alarm shift & dzikir + Live GPS kurir jika sedang mengantar
      unawaited(syncRemindersToNative());
      unawaited(_syncCourierLiveTrackingState());
      _ensureRealtimeBound();
    } catch (_) {
      // Tetap gunakan data terakhir / offline
    } finally {
      _loadingData = false;
      _safeNotify();
    }
  }

  void _ensureRealtimeBound() {
    if (_rtChannel != null || _isOfflineReadOnly) return;
    _rtChannel = _service.subscribeOperationalChanges(() {
      _rtDebounce?.cancel();
      _rtDebounce = Timer(const Duration(milliseconds: 650), () {
        if (!_disposed && _isAuthenticated) {
          loadAllData(silent: true);
        }
      });
    });
  }

  Future<void> _syncCourierLiveTrackingState() async {
    final p = _profile;
    if (p == null) return;
    CourierOrder? myActiveOrder;
    for (final o in _courierOrders) {
      if (o.isOnDelivery && o.isOwnedBy(p)) {
        myActiveOrder = o;
        break;
      }
    }
    if (myActiveOrder != null) {
      final tok = _service.currentSession?.accessToken ?? '';
      await StaffCourierGpsBridge.instance.startLiveTracking(
        orderId: myActiveOrder.id,
        courierName: p.name,
        accessToken: tok,
        onPositionFallback: (lat, lng, acc, spd, hdg) =>
            _service.pushCourierLiveLocation(
          orderId: myActiveOrder!.id,
          courierName: p.name,
          lat: lat,
          lng: lng,
          accuracy: acc,
          speed: spd,
          heading: hdg,
        ),
      );
    } else if (StaffCourierGpsBridge.instance.isTracking) {
      await StaffCourierGpsBridge.instance.stopLiveTracking();
    }
  }

  // ==================== GPS CHECK ====================
  Future<void> refreshGps() async {
    _gps = StaffGpsState(
      checking: true,
      lat: _gps.lat,
      lng: _gps.lng,
      accuracyMeters: _gps.accuracyMeters,
      distanceMeters: _gps.distanceMeters,
      withinRadius: _gps.withinRadius,
    );
    _safeNotify();
    try {
      final enabled = await Geolocator.isLocationServiceEnabled();
      if (!enabled) {
        _gps = const StaffGpsState(
          errorMessage: 'GPS HP mati. Nyalakan Lokasi lalu ketuk Cek GPS.',
        );
        _safeNotify();
        return;
      }
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.denied ||
          perm == LocationPermission.deniedForever) {
        _gps = const StaffGpsState(
          errorMessage: 'Izin lokasi belum diberikan untuk NutriFresh Staff.',
        );
        _safeNotify();
        return;
      }
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 12),
        ),
      );
      final geo = myBranchGeo;
      final dist = haversineMeters(pos.latitude, pos.longitude, geo.lat, geo.lng);
      _gps = StaffGpsState(
        checking: false,
        lat: pos.latitude,
        lng: pos.longitude,
        accuracyMeters: pos.accuracy,
        distanceMeters: dist,
        withinRadius: dist <= geo.radiusMeters,
      );
    } catch (e) {
      _gps = StaffGpsState(
        checking: false,
        errorMessage: 'Gagal membaca GPS: ${e.toString().replaceFirst('Exception: ', '')}',
      );
    }
    _safeNotify();
  }

  // ==================== ABSENSI ACTIONS ====================
  Future<AttendanceRecord> submitClockIn({
    required String shiftName,
    required String note,
    Uint8List? photoBytes,
  }) async {
    final p = _profile;
    if (p == null) throw const StaffFriendlyException('Sesi belum aktif.');
    if (!_gps.hasCoords || !_gps.withinRadius) {
      throw const StaffFriendlyException(
        'Lokasi GPS belum valid atau masih di luar radius toko.',
      );
    }
    final rec = await _service.clockInServer(
      employeeId: _empRecord?.id.isNotEmpty == true ? _empRecord!.id : p.id,
      employeeName: p.name,
      employeeRole: p.role,
      shiftName: shiftName,
      lat: _gps.lat!,
      lng: _gps.lng!,
      note: note,
      deviceId: _deviceId,
      branchId: myBranchId,
    );

    if (photoBytes != null && photoBytes.isNotEmpty) {
      try {
        final stamped = await StaffPhotoWatermark.applyWatermark(
          photoBytes,
          distanceMeters: (_gps.distanceMeters ?? 0).round(),
        );
        final ts = DateTime.now().millisecondsSinceEpoch;
        final url = await _service.uploadMediaBytes(
          stamped,
          'attendance/${rec.id}_in_$ts.jpg',
        );
        await _service.attachAttendancePhoto(
          attendanceId: rec.id,
          kind: 'in',
          photoUrl: url,
        );
      } catch (_) {}
    }

    await loadAllData(silent: true);
    return rec;
  }

  Future<AttendanceRecord> submitClockOut({Uint8List? photoBytes}) async {
    final p = _profile;
    if (p == null) throw const StaffFriendlyException('Sesi belum aktif.');
    if (!_gps.hasCoords || !_gps.withinRadius) {
      throw const StaffFriendlyException(
        'Lokasi GPS belum valid atau masih di luar radius toko.',
      );
    }
    final empId = _empRecord?.id.isNotEmpty == true ? _empRecord!.id : p.id;
    final rec = await _service.clockOutServer(
      employeeId: empId,
      lat: _gps.lat!,
      lng: _gps.lng!,
    );
    if (photoBytes != null && photoBytes.isNotEmpty) {
      try {
        final stamped = await StaffPhotoWatermark.applyWatermark(
          photoBytes,
          distanceMeters: (_gps.distanceMeters ?? 0).round(),
        );
        final ts = DateTime.now().millisecondsSinceEpoch;
        final url = await _service.uploadMediaBytes(
          stamped,
          'attendance/${rec.id}_out_$ts.jpg',
        );
        await _service.attachAttendancePhoto(
          attendanceId: rec.id,
          kind: 'out',
          photoUrl: url,
        );
      } catch (_) {}
    }
    await loadAllData(silent: true);
    return rec;
  }

  // ==================== DZIKIR ACTIONS ====================
  Future<void> _loadDzikirCatalog() async {
    try {
      final raw = await rootBundle.loadString('assets/data/dzikir_catalog.json');
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        final pagi = decoded['pagi'] is List ? decoded['pagi'] as List : const [];
        final petang = decoded['petang'] is List ? decoded['petang'] as List : const [];
        _dzikirPagiItems = pagi
            .whereType<Map>()
            .map((e) => DzikirItem.fromJson(Map<String, dynamic>.from(e)))
            .toList(growable: false);
        _dzikirPetangItems = petang
            .whereType<Map>()
            .map((e) => DzikirItem.fromJson(Map<String, dynamic>.from(e)))
            .toList(growable: false);
      }
    } catch (_) {}
  }

  Future<void> toggleDzikirToday(String period, {bool? forceValue}) async {
    final p = _profile;
    if (p == null) return;
    final today = todayWibYmd();
    final empId = _empRecord?.id.isNotEmpty == true ? _empRecord!.id : p.id;
    final alnum = empId.replaceAll(RegExp(r'[^A-Za-z0-9]'), '');
    final id = 'DZK-$today-${alnum.isEmpty ? 'STAFF' : alnum}';
    final existing = todayDzikir;
    final nowIso = DateTime.now().toUtc().toIso8601String();

    String nextPagi = existing?.pagiAt ?? '';
    String nextPetang = existing?.petangAt ?? '';
    if (period == 'pagi') {
      final shouldMark = forceValue ?? nextPagi.isEmpty;
      nextPagi = shouldMark ? nowIso : '';
    } else {
      final shouldMark = forceValue ?? nextPetang.isEmpty;
      nextPetang = shouldMark ? nowIso : '';
    }

    await _service.upsertDzikir(
      id: id,
      branchId: myBranchId,
      dateStr: today,
      employeeId: empId,
      employeeName: p.name,
      pagiAt: nextPagi,
      petangAt: nextPetang,
    );
    await loadAllData(silent: true);
  }

  // ==================== COURIER ACTIONS ====================
  Future<void> toggleCourierStandby() async {
    final next = !isCourierStandby;
    await _service.toggleCourierStandby(next);
    await loadAllData(silent: true);
  }

  Future<void> startDelivery(CourierOrder order) async {
    final p = _profile;
    if (p == null) return;
    await _service.updateCourierDelivery(
      orderId: order.id,
      newStatus: 'Diantar Kurir',
      courierName: p.name,
    );
    unawaited(_service.dispatchOrderPush({
      'order_id': order.id,
      'order_status': 'Diantar Kurir',
      'courier_name': p.name,
      'receipt_token': order.receiptToken,
      'total_text': formatStaffRupiah(order.grandTotal),
      'target_roles': ['customer', 'pos'],
      'target_phone': order.customerPhone,
      'event_type': 'order_status',
      'title': '🛵 Pesanan Sedang Diantar! #${order.orderCode}',
      'body': 'Kurir ${p.name} sedang menuju alamat Anda. Pantau posisi kurir secara live!',
    }));
    await loadAllData(silent: true);
  }

  Future<void> markMultiDestDelivered(
    CourierOrder order,
    int destIndex, {
    Uint8List? proofBytes,
  }) async {
    final p = _profile;
    if (p == null) return;
    String proofUrl = '';
    if (proofBytes != null && proofBytes.isNotEmpty) {
      final ts = DateTime.now().millisecondsSinceEpoch;
      proofUrl = await _service.uploadMediaBytes(
        proofBytes,
        'proofs/${order.id}_d${destIndex}_$ts.jpg',
      );
    }
    await _service.updateCourierDelivery(
      orderId: order.id,
      newStatus: order.isUnpaidCod
          ? 'Terkirim • Tunggu Setor COD'
          : 'Terkirim • Lunas',
      courierName: p.name,
      proofUrl: proofUrl,
      destIndex: destIndex,
    );
    await loadAllData(silent: true);
  }

  Future<void> markOrderDelivered(
    CourierOrder order, {
    Uint8List? proofBytes,
  }) async {
    final p = _profile;
    if (p == null) return;
    String proofUrl = '';
    if (proofBytes != null && proofBytes.isNotEmpty) {
      final ts = DateTime.now().millisecondsSinceEpoch;
      proofUrl = await _service.uploadMediaBytes(
        proofBytes,
        'proofs/${order.id}_deliv_$ts.jpg',
      );
    }
    final nextStatus = order.isUnpaidCod
        ? 'Terkirim • Tunggu Setor COD'
        : 'Terkirim • Lunas';
    await _service.updateCourierDelivery(
      orderId: order.id,
      newStatus: nextStatus,
      courierName: p.name,
      proofUrl: proofUrl,
    );
    await StaffCourierGpsBridge.instance.stopLiveTracking();
    unawaited(_service.dispatchOrderPush({
      'order_id': order.id,
      'order_status': nextStatus,
      'courier_name': p.name,
      'receipt_token': order.receiptToken,
      'total_text': formatStaffRupiah(order.grandTotal),
      'target_roles': ['customer', 'pos'],
      'target_phone': order.customerPhone,
      'event_type': 'order_status',
      'title': '✅ Pesanan Tiba! #${order.orderCode}',
      'body': 'Pesanan buah segar Anda telah diterima. Terima kasih telah berbelanja di NutriFresh!',
    }));
    await loadAllData(silent: true);
  }

  Future<void> pingCourierArrived(CourierOrder order) async {
    final p = _profile;
    if (p == null) return;
    await _service.pingCourierArrived(orderId: order.id, courierName: p.name);
  }

  Future<void> sendCourierChat(
    CourierOrder order, {
    required String message,
    Uint8List? imageBytes,
  }) async {
    final p = _profile;
    if (p == null) return;
    String imgUrl = '';
    if (imageBytes != null && imageBytes.isNotEmpty) {
      final ts = DateTime.now().millisecondsSinceEpoch;
      imgUrl = await _service.uploadMediaBytes(
        imageBytes,
        'chat_media/${order.id}_kur_${ts}_${ts % 997}.jpg',
      );
    }
    final cleanMsg = message.trim().isEmpty && imgUrl.isNotEmpty
        ? '📷 Foto dari kurir'
        : message.trim();
    if (cleanMsg.isEmpty) return;

    await _service.sendOrderChat(
      orderId: order.id,
      message: cleanMsg,
      senderName: p.name,
      imageUrl: imgUrl,
    );
    unawaited(_service.dispatchOrderPush({
      'order_id': order.id,
      'order_status': order.orderStatus,
      'courier_name': p.name,
      'target_roles': ['customer'],
      'target_phone': order.customerPhone,
      'event_type': 'chat',
      'sender_name': p.name,
      'chat_text': cleanMsg,
      'title': '💬 Pesan dari Kurir ${p.name}',
      'body': cleanMsg,
    }));
    await loadAllData(silent: true);
  }

  // ==================== HR REQUESTS & TEAM ACTIONS ====================
  Future<void> submitHrRequest({
    required String type,
    required String date,
    required String note,
    int days = 0,
    double hours = 0,
    int cashAmount = 0,
    String durationLabel = '',
    String swapWithEmpId = '',
    String swapWithEmpName = '',
  }) async {
    final p = _profile;
    if (p == null) return;
    final ms = DateTime.now().millisecondsSinceEpoch;
    final suffix = (ms % 999).toString().padLeft(3, '0');
    await _service.submitHrRequest(
      id: 'HR-$ms-$suffix',
      employeeId: _empRecord?.id.isNotEmpty == true ? _empRecord!.id : p.id,
      empName: p.name,
      branch: myBranchName,
      branchId: myBranchId,
      type: type,
      date: date,
      note: note,
      days: days,
      hours: hours,
      cashAmount: cashAmount,
      durationLabel: durationLabel,
      swapWithEmpId: swapWithEmpId,
      swapWithEmpName: swapWithEmpName,
    );
    await loadAllData(silent: true);
  }

  Future<void> leadReviewRequest({
    required String requestId,
    required String status,
    double? approvedHours,
  }) async {
    await _service.leadReviewHrRequest(
      requestId: requestId,
      status: status,
      approvedHours: approvedHours,
    );
    await loadAllData(silent: true);
  }

  Future<void> leadAddOvertime({
    required String employeeId,
    required String employeeName,
    required String date,
    required double hours,
    required String note,
  }) async {
    await _service.leadAddOvertime(
      employeeId: employeeId,
      employeeName: employeeName,
      date: date,
      hours: hours,
      note: note,
    );
    await loadAllData(silent: true);
  }

  Future<void> leadSaveScheduleBatch(List<Map<String, dynamic>> changes) async {
    await _service.leadSaveScheduleBatch(changes);
    await loadAllData(silent: true);
  }

  // ==================== REMINDERS, PUSH & GMAPS QUOTA ====================
  Future<void> saveReminderPrefs(StaffReminderPrefs next) async {
    _reminderPrefs = next;
    await _storage.saveReminderPrefs(next);
    await syncRemindersToNative();
    _safeNotify();
  }

  Future<void> syncRemindersToNative() async {
    await StaffReminderBridge.instance.syncPlan(
      prefs: _reminderPrefs,
      upcomingWorkShifts: mySchedules,
      settings: _settings,
    );
  }

  Future<void> recordGoogleMapLoad() async {
    _gmapsUsedThisMonth = await _storage.incrementGmapsUsage();
    _safeNotify();
  }

  Future<void> setGoogleMapMonthlyCap(int cap) async {
    _gmapsMonthlyCap = cap.clamp(100, 9500);
    await _storage.saveGmapsMonthlyCap(_gmapsMonthlyCap);
    _safeNotify();
  }

  Future<void> bindPushNotifications({
    required ValueChanged<StaffIncomingPush> onForeground,
    required ValueChanged<StaffIncomingPush> onTap,
  }) async {
    final p = _profile;
    if (p == null) return;
    await StaffPushBridge.instance.initializeSafely(
      onToken: (tok) => _service.registerPushDevice(
        token: tok,
        userEmail: p.email,
        branchId: myBranchId,
      ),
      onForeground: (push) {
        loadAllData(silent: true);
        onForeground(push);
      },
      onTap: (push) {
        loadAllData(silent: true);
        onTap(push);
      },
    );
  }

  // ==================== OFFLINE SNAPSHOT HYDRATION ====================
  void _hydrateOfflineSnapshot(Map<String, dynamic> snap) {
    _offlineSavedAt = '${snap['savedAt'] ?? ''}';
    if (snap['profile'] is Map) {
      _profile = StaffProfile.fromJson(Map<String, dynamic>.from(snap['profile'] as Map));
    }
    if (snap['empRecord'] is Map) {
      _empRecord = StaffEmployee.fromRow(Map<String, dynamic>.from(snap['empRecord'] as Map));
    }
    if (snap['settings'] is Map) {
      _settings = StaffStoreSettings.fromMap(Map<String, dynamic>.from(snap['settings'] as Map));
    }
    if (snap['officeConfig'] is Map) {
      _officeConfig = StaffOfficeConfig.fromMap(Map<String, dynamic>.from(snap['officeConfig'] as Map));
    }
    if (snap['schedules'] is List) {
      _schedules = (snap['schedules'] as List)
          .whereType<Map>()
          .map((e) => ScheduleRecord.fromRow(Map<String, dynamic>.from(e)))
          .toList(growable: false);
    }
    if (snap['payroll'] is List) {
      _payroll = (snap['payroll'] as List)
          .whereType<Map>()
          .map((e) => PayrollRecord.fromRow(Map<String, dynamic>.from(e)))
          .toList(growable: false);
    }
    if (snap['attendance'] is List) {
      _attendance = (snap['attendance'] as List)
          .whereType<Map>()
          .map((e) => AttendanceRecord.fromRow(Map<String, dynamic>.from(e)))
          .toList(growable: false);
    }
    if (snap['hrRequests'] is List) {
      _hrRequests = (snap['hrRequests'] as List)
          .whereType<Map>()
          .map((e) => HrRequest.fromRow(Map<String, dynamic>.from(e)))
          .toList(growable: false);
    }
  }

  static bool _isNetworkError(Object e) {
    final s = e.toString().toLowerCase();
    return s.contains('socket') ||
        s.contains('clientexception') ||
        s.contains('failed host') ||
        s.contains('network') ||
        s.contains('timeout');
  }

  void _safeNotify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _rtDebounce?.cancel();
    _service.removeChannel(_rtChannel);
    super.dispose();
  }
}
