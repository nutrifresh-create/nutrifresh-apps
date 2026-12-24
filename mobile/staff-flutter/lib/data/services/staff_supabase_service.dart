import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/config/staff_config.dart';
import '../../core/utils/staff_image_compressor.dart';
import '../../domain/models/staff_models.dart';

class StaffFriendlyException implements Exception {
  const StaffFriendlyException(this.message);
  final String message;

  @override
  String toString() => message;
}

class StaffDataSnapshot {
  const StaffDataSnapshot({
    required this.settings,
    required this.officeConfig,
    required this.employees,
    required this.attendance,
    required this.dzikir,
    required this.announcements,
    required this.schedules,
    required this.hrRequests,
    required this.payroll,
    required this.loans,
    required this.leaveQuotas,
    required this.courierOrders,
  });

  final StaffStoreSettings settings;
  final StaffOfficeConfig officeConfig;
  final List<StaffEmployee> employees;
  final List<AttendanceRecord> attendance;
  final List<DzikirRecord> dzikir;
  final List<AnnouncementItem> announcements;
  final List<ScheduleRecord> schedules;
  final List<HrRequest> hrRequests;
  final List<PayrollRecord> payroll;
  final List<HrLoan> loans;
  final List<LeaveQuota> leaveQuotas;
  final List<CourierOrder> courierOrders;
}

/// Service tunggal Supabase untuk NutriFresh Staff & Kurir (Auth Google, 12 tabel, 7 RPC, 7 Edge Actions, Storage & Realtime).
class StaffSupabaseService {
  StaffSupabaseService({SupabaseClient? client}) : _override = client;

  final SupabaseClient? _override;
  SupabaseClient get _client => _override ?? Supabase.instance.client;

  Session? get currentSession => _client.auth.currentSession;
  User? get currentUser => _client.auth.currentUser;

  Future<void> signOutAll() async {
    try {
      await _client.auth.signOut();
    } catch (_) {}
    if (kIsWeb) return;
    try {
      final gs = GoogleSignIn(
        scopes: const ['email', 'profile'],
        serverClientId: StaffConfig.googleWebClientId,
      );
      await gs.signOut();
    } catch (_) {}
  }

  /// Login Google Native (Android Credential Manager / iOS) dengan fallback OAuth browser.
  Future<bool> signInWithGoogle() async {
    if (kIsWeb) {
      await _client.auth.signInWithOAuth(
        OAuthProvider.google,
        redirectTo: '${Uri.base.origin}/staff',
        queryParams: const {'prompt': 'select_account'},
      );
      return false; // Browser akan redirect
    }

    try {
      final gs = GoogleSignIn(
        scopes: const ['email', 'profile'],
        serverClientId: StaffConfig.googleWebClientId,
      );
      final account = await gs.signIn();
      if (account == null) return false;
      final auth = await account.authentication;
      final idToken = auth.idToken;
      if (idToken == null || idToken.isEmpty) {
        throw const StaffFriendlyException(
          'Token Google tidak ditemukan. Pastikan Google Play Services aktif.',
        );
      }
      await _client.auth.signInWithIdToken(
        provider: OAuthProvider.google,
        idToken: idToken,
        accessToken: auth.accessToken,
      );
      return true;
    } on StaffFriendlyException {
      rethrow;
    } catch (e) {
      final msg = e.toString().toLowerCase();
      if (msg.contains('cancel') || msg.contains('sign_in_canceled')) {
        return false;
      }
      // Fallback ke OAuth Chrome Custom Tab jika Credential Manager bermasalah
      await _client.auth.signInWithOAuth(
        OAuthProvider.google,
        redirectTo: StaffConfig.oauthRedirectUrl,
        queryParams: const {'prompt': 'select_account'},
      );
      return false;
    }
  }

  /// Gerbang wajib pasca-login (`nf_get_my_staff_profile`). Menolak email non-staff atau Non-Aktif.
  Future<StaffProfile> verifyStaffProfile() async {
    final user = _client.auth.currentUser;
    if (user == null) {
      throw const StaffFriendlyException('Sesi login belum aktif.');
    }
    final res = await _client.rpc(
      'nf_get_my_staff_profile',
      params: {'p_tenant_id': StaffConfig.tenantId},
    );
    final map = res is Map ? Map<String, dynamic>.from(res) : <String, dynamic>{};
    final isOwner = map['is_owner'] == true;
    final isStaff = map['is_staff'] == true;
    final status = '${map['status'] ?? 'Aktif'}'.trim();

    if (!isOwner && (!isStaff || status.toLowerCase() == 'non-aktif')) {
      await signOutAll();
      throw StaffFriendlyException(
        status.toLowerCase() == 'non-aktif'
            ? 'Akun karyawan Anda berstatus Non-Aktif. Hubungi Owner/HRD NutriFresh.'
            : 'Email ${user.email ?? ''} tidak terdaftar sebagai Staff aktif NutriFresh.',
      );
    }

    final meta = user.userMetadata ?? const <String, dynamic>{};
    return StaffProfile(
      id: isOwner
          ? 'OWNER'
          : ('${map['employee_id'] ?? ''}'.trim().isNotEmpty
              ? '${map['employee_id']}'.trim()
              : user.id),
      email: (user.email ?? '').trim().toLowerCase(),
      name: '${map['name'] ?? meta['full_name'] ?? meta['name'] ?? 'Karyawan'}'.trim(),
      role: isOwner
          ? 'Owner NutriFresh'
          : ('${map['role'] ?? 'Karyawan'}'.trim().isEmpty
              ? 'Karyawan'
              : '${map['role']}'.trim()),
      isOwner: isOwner,
      status: status.isEmpty ? 'Aktif' : status,
      avatarUrl: '${meta['avatar_url'] ?? meta['picture'] ?? ''}'.trim(),
    );
  }

  /// Muat paralel seluruh 12 tabel operasional Staff & Kurir.
  Future<StaffDataSnapshot> fetchAllOperationalData() async {
    const tid = StaffConfig.tenantId;

    Future<List<Map<String, dynamic>>> safeList(
      Future<dynamic> Function() fn,
    ) async {
      try {
        final raw = await fn();
        if (raw is List) {
          return raw
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList(growable: false);
        }
      } catch (_) {}
      return const [];
    }

    Future<Map<String, dynamic>> safeDoc(Future<dynamic> Function() fn) async {
      try {
        final raw = await fn();
        if (raw is Map) return Map<String, dynamic>.from(raw);
      } catch (_) {}
      return const {};
    }

    final results = await Future.wait<dynamic>([
      // 0: store_settings
      safeDoc(() => _client
          .from('nf_settings')
          .select('*')
          .eq('tenant_id', tid)
          .eq('id', 'store_settings')
          .maybeSingle()),
      // 1: office_config
      safeDoc(() => _client
          .from('nf_office_config')
          .select('*')
          .eq('tenant_id', tid)
          .eq('id', 'main_config')
          .maybeSingle()),
      // 2: employees
      safeList(() => _client
          .from('nf_employees')
          .select('*')
          .eq('tenant_id', tid)
          .limit(200)),
      // 3: attendance
      safeList(() => _client
          .from('nf_attendance')
          .select('*')
          .eq('tenant_id', tid)
          .order('clock_in_time', ascending: false)
          .limit(250)),
      // 4: dzikir
      safeList(() => _client
          .from('nf_hr_dzikir')
          .select('*')
          .eq('tenant_id', tid)
          .order('date_str', ascending: false)
          .limit(200)),
      // 5: announcements
      safeList(() => _client
          .from('nf_hr_announcements')
          .select('*')
          .eq('tenant_id', tid)
          .order('created_at', ascending: false)
          .limit(20)),
      // 6: schedules
      safeList(() => _client
          .from('nf_hr_schedules')
          .select('*')
          .eq('tenant_id', tid)
          .order('sched_date', ascending: false)
          .limit(250)),
      // 7: hr requests
      safeList(() => _client
          .from('nf_office_hr_requests')
          .select('*')
          .eq('tenant_id', tid)
          .order('req_date', ascending: false)
          .limit(200)),
      // 8: payroll
      safeList(() => _client
          .from('nf_office_payroll')
          .select('*')
          .eq('tenant_id', tid)
          .limit(300)),
      // 9: loans
      safeList(() => _client
          .from('nf_hr_loans')
          .select('*')
          .eq('tenant_id', tid)
          .limit(100)),
      // 10: leave quotas
      safeList(() => _client
          .from('nf_hr_leave_quotas')
          .select('*')
          .eq('tenant_id', tid)
          .limit(100)),
      // 11: online orders
      safeList(() => _client
          .from('nf_online_orders')
          .select('*')
          .eq('tenant_id', tid)
          .order('created_at', ascending: false)
          .limit(120)),
      // 12: transactions (for VOID cross-check)
      safeList(() => _client
          .from('nf_transactions')
          .select('id, status, data')
          .eq('tenant_id', tid)
          .order('tx_date', ascending: false)
          .limit(150)),
    ]);

    final settings = StaffStoreSettings.fromMap(
      results[0] as Map<String, dynamic>,
    );
    final officeConfig = StaffOfficeConfig.fromMap(
      results[1] as Map<String, dynamic>,
    );
    final employees = (results[2] as List<Map<String, dynamic>>)
        .map(StaffEmployee.fromRow)
        .toList(growable: false);
    final attendance = (results[3] as List<Map<String, dynamic>>)
        .map(AttendanceRecord.fromRow)
        .toList(growable: false);
    final dzikir = (results[4] as List<Map<String, dynamic>>)
        .map(DzikirRecord.fromRow)
        .toList(growable: false);
    final announcements = (results[5] as List<Map<String, dynamic>>)
        .map(AnnouncementItem.fromRow)
        .where((a) => a.active)
        .toList(growable: false);
    final schedules = (results[6] as List<Map<String, dynamic>>)
        .map(ScheduleRecord.fromRow)
        .toList(growable: false);
    final hrRequests = (results[7] as List<Map<String, dynamic>>)
        .map(HrRequest.fromRow)
        .toList(growable: false);
    final payroll = (results[8] as List<Map<String, dynamic>>)
        .map(PayrollRecord.fromRow)
        .toList(growable: false);
    final loans = (results[9] as List<Map<String, dynamic>>)
        .map(HrLoan.fromRow)
        .toList(growable: false);
    final leaveQuotas = (results[10] as List<Map<String, dynamic>>)
        .map(LeaveQuota.fromRow)
        .toList(growable: false);

    // Cross-check VOID transactions
    final voidTxMap = <String, Map<String, dynamic>>{};
    for (final tx in (results[12] as List<Map<String, dynamic>>)) {
      final m = mergeRowData(tx);
      final st = '${m['status'] ?? ''}'.toLowerCase();
      if (st == 'cancelled' || st == 'void') {
        final txId = '${m['id'] ?? ''}'.trim();
        if (txId.isNotEmpty) voidTxMap[txId] = m;
        final linkedOrd = '${m['linkedOnlineOrderId'] ?? ''}'.trim();
        if (linkedOrd.isNotEmpty) voidTxMap['ORD::$linkedOrd'] = m;
      }
    }

    final courierOrders = (results[11] as List<Map<String, dynamic>>)
        .map((r) => CourierOrder.fromRow(r, voidTxById: voidTxMap))
        .where((o) => !o.isPickup)
        .toList(growable: false);

    return StaffDataSnapshot(
      settings: settings,
      officeConfig: officeConfig,
      employees: employees,
      attendance: attendance,
      dzikir: dzikir,
      announcements: announcements,
      schedules: schedules,
      hrRequests: hrRequests,
      payroll: payroll,
      loans: loans,
      leaveQuotas: leaveQuotas,
      courierOrders: courierOrders,
    );
  }

  // ==================== ABSENSI RPCs ====================
  Future<AttendanceRecord> clockInServer({
    required String employeeId,
    required String employeeName,
    required String employeeRole,
    required String shiftName,
    required double lat,
    required double lng,
    required String note,
    required String deviceId,
    required String branchId,
  }) async {
    try {
      final res = await _client.rpc(
        'nf_clock_in_server',
        params: {
          'p_employee_id': employeeId,
          'p_employee_name': employeeName,
          'p_employee_role': employeeRole,
          'p_shift_name': shiftName,
          'p_lat': lat,
          'p_lng': lng,
          'p_note': note.trim().isEmpty ? '-' : note.trim(),
          'p_device_id': deviceId,
          'p_tenant_id': StaffConfig.tenantId,
          'p_branch_id': branchId.isEmpty ? 'cabang-1' : branchId,
        },
      );
      if (res is Map) {
        return AttendanceRecord.fromRow(Map<String, dynamic>.from(res));
      }
      throw const StaffFriendlyException('Respon absen masuk tidak valid.');
    } catch (e) {
      throw StaffFriendlyException(_cleanRpcError(e));
    }
  }

  Future<AttendanceRecord> clockOutServer({
    required String employeeId,
    required double lat,
    required double lng,
  }) async {
    try {
      final res = await _client.rpc(
        'nf_clock_out_server',
        params: {
          'p_employee_id': employeeId,
          'p_lat': lat,
          'p_lng': lng,
          'p_tenant_id': StaffConfig.tenantId,
        },
      );
      if (res is Map) {
        return AttendanceRecord.fromRow(Map<String, dynamic>.from(res));
      }
      throw const StaffFriendlyException('Respon absen pulang tidak valid.');
    } catch (e) {
      throw StaffFriendlyException(_cleanRpcError(e));
    }
  }

  Future<void> attachAttendancePhoto({
    required String attendanceId,
    required String kind, // 'in' | 'out'
    required String photoUrl,
  }) async {
    if (attendanceId.isEmpty || photoUrl.isEmpty) return;
    await _client.rpc(
      'nf_attach_attendance_photo',
      params: {
        'p_attendance_id': attendanceId,
        'p_kind': kind,
        'p_photo_url': photoUrl,
        'p_tenant_id': StaffConfig.tenantId,
      },
    );
  }

  // ==================== DZIKIR & AJUAN HR ====================
  Future<void> upsertDzikir({
    required String id,
    required String branchId,
    required String dateStr,
    required String employeeId,
    required String employeeName,
    String? pagiAt,
    String? petangAt,
  }) async {
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final payload = <String, dynamic>{
      'tenant_id': StaffConfig.tenantId,
      'id': id,
      'branch_id': branchId.isEmpty ? 'cabang-1' : branchId,
      'date_str': dateStr,
      'employee_id': employeeId,
      'employee_name': employeeName,
      'pagi_at': pagiAt ?? '',
      'petang_at': petangAt ?? '',
      'data': {
        'id': id,
        'dateStr': dateStr,
        'employeeId': employeeId,
        'employeeName': employeeName,
        'pagiAt': pagiAt ?? '',
        'petangAt': petangAt ?? '',
      },
      'updated_at': nowIso,
    };
    await _client
        .from('nf_hr_dzikir')
        .upsert(payload, onConflict: 'tenant_id,id');
  }

  Future<void> submitHrRequest({
    required String id,
    required String employeeId,
    required String empName,
    required String branch,
    required String branchId,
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
    final nowIso = DateTime.now().toUtc().toIso8601String();
    await _client.from('nf_office_hr_requests').upsert(
      {
        'tenant_id': StaffConfig.tenantId,
        'id': id,
        'branch_id': branchId.isEmpty ? 'cabang-1' : branchId,
        'emp_name': empName,
        'req_type': type,
        'req_date': date,
        'status': 'Menunggu',
        'hours': hours,
        'cash_amount': cashAmount,
        'note': note.trim(),
        'data': {
          'id': id,
          'employeeId': employeeId,
          'empName': empName,
          'branch': branch,
          'branchId': branchId.isEmpty ? 'cabang-1' : branchId,
          'type': type,
          'date': date,
          'days': days,
          'hours': hours,
          'cashAmount': cashAmount,
          'durationLabel': durationLabel,
          'note': note.trim(),
          'status': 'Menunggu',
          if (swapWithEmpId.isNotEmpty) 'swapWithEmpId': swapWithEmpId,
          if (swapWithEmpName.isNotEmpty) 'swapWithEmpName': swapWithEmpName,
          'createdAt': nowIso,
        },
        'updated_at': nowIso,
      },
      onConflict: 'tenant_id,id',
    );
  }

  // ==================== KURIR & CHAT RPCs ====================
  Future<Map<String, dynamic>> updateCourierDelivery({
    required String orderId,
    required String newStatus,
    required String courierName,
    String proofUrl = '',
    String note = '',
    int destIndex = -1,
  }) async {
    try {
      final res = await _client.rpc(
        'nf_courier_update_delivery',
        params: {
          'p_order_id': orderId,
          'p_new_status': newStatus,
          'p_courier_name': courierName,
          'p_proof_url': proofUrl,
          'p_note': note,
          'p_tenant_id': StaffConfig.tenantId,
          'p_dest_index': destIndex,
        },
      );
      return res is Map ? Map<String, dynamic>.from(res) : const {'ok': true};
    } catch (e) {
      throw StaffFriendlyException(_cleanRpcError(e));
    }
  }

  Future<List<CourierChatMsg>> sendOrderChat({
    required String orderId,
    required String message,
    required String senderName,
    String imageUrl = '',
  }) async {
    try {
      final res = await _client.rpc(
        'nf_staff_send_order_chat',
        params: {
          'p_order_id': orderId,
          'p_message': message.trim(),
          'p_sender_name': senderName,
          'p_sender_role': 'courier',
          'p_tenant_id': StaffConfig.tenantId,
          'p_image_url': imageUrl,
        },
      );
      if (res is Map && res['orderChat'] is List) {
        return (res['orderChat'] as List)
            .whereType<Map>()
            .map((e) => CourierChatMsg.fromMap(Map<String, dynamic>.from(e)))
            .toList(growable: false);
      }
      return const [];
    } catch (e) {
      throw StaffFriendlyException(_cleanRpcError(e));
    }
  }

  // ==================== STORAGE UPLOAD ====================
  Future<String> uploadMediaBytes(Uint8List bytes, String objectPath) async {
    final isSelfie = objectPath.toLowerCase().contains('attendance');
    final compressed = await StaffImageCompressor.compressToJpeg(
      bytes,
      maxDimension: isSelfie ? 640 : 960,
      initialQuality: 76,
      maxBytes: isSelfie ? 150 * 1024 : 200 * 1024,
    );
    final cleanPath = objectPath.startsWith('nutrifresh/')
        ? objectPath
        : 'nutrifresh/$objectPath';
    await _client.storage.from(StaffConfig.storageBucket).uploadBinary(
          cleanPath,
          compressed,
          fileOptions: const FileOptions(
            contentType: 'image/jpeg',
            upsert: true,
          ),
        );
    return _client.storage
        .from(StaffConfig.storageBucket)
        .getPublicUrl(cleanPath);
  }

  // ==================== PUSH & EDGE FUNCTION `send-push` ====================
  Future<bool> registerPushDevice({
    required String token,
    required String userEmail,
    required String branchId,
  }) async {
    if (token.trim().isEmpty) return false;
    final platform = kIsWeb
        ? 'web'
        : (defaultTargetPlatform == TargetPlatform.iOS
            ? 'ios_flutter'
            : 'android');
    try {
      await _client.rpc(
        'nf_register_push_device',
        params: {
          'p_token': token.trim(),
          'p_app_role': 'staff',
          'p_user_email': userEmail.trim().toLowerCase(),
          'p_customer_phone': '',
          'p_platform': platform,
          'p_tenant_id': StaffConfig.tenantId,
          'p_branch_id': branchId.isEmpty ? 'cabang-1' : branchId,
        },
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<Map<String, dynamic>> callSendPush(Map<String, dynamic> body) async {
    final res = await _client.functions.invoke(
      'send-push',
      body: {
        'tenant_id': StaffConfig.tenantId,
        ...body,
      },
    );
    final data = res.data;
    if (data is Map) {
      final map = Map<String, dynamic>.from(data);
      if (map['ok'] == false && '${map['error'] ?? ''}'.isNotEmpty) {
        throw StaffFriendlyException('${map['error']}');
      }
      return map;
    }
    return const {'ok': true};
  }

  Future<void> toggleCourierStandby(bool standby) async {
    await callSendPush({
      'action': 'toggle_courier_standby',
      'standby': standby,
    });
  }

  Future<Map<String, dynamic>> pushCourierLiveLocation({
    required String orderId,
    required String courierName,
    required double lat,
    required double lng,
    double? accuracy,
    double? speed,
    double? heading,
  }) async {
    try {
      return await callSendPush({
        'action': 'courier_live_location',
        'order_id': orderId,
        'courier_name': courierName,
        'lat': lat,
        'lng': lng,
        if (accuracy != null) 'accuracy': accuracy,
        if (speed != null) 'speed': speed,
        if (heading != null) 'heading': heading,
      });
    } catch (_) {
      return const {'ok': false};
    }
  }

  Future<void> pingCourierArrived({
    required String orderId,
    required String courierName,
  }) async {
    await callSendPush({
      'action': 'courier_arrived_ping',
      'order_id': orderId,
      'courier_name': courierName,
    });
  }

  Future<void> dispatchOrderPush(Map<String, dynamic> payload) async {
    try {
      await callSendPush({
        'action': 'dispatch_order_push',
        ...payload,
      });
    } catch (_) {}
  }

  Future<void> leadReviewHrRequest({
    required String requestId,
    required String status,
    double? approvedHours,
  }) async {
    await callSendPush({
      'action': 'hr_lead_review_request',
      'request_id': requestId,
      'status': status,
      if (approvedHours != null) 'approved_hours': approvedHours,
    });
  }

  Future<void> leadAddOvertime({
    required String employeeId,
    required String employeeName,
    required String date,
    required double hours,
    required String note,
  }) async {
    await callSendPush({
      'action': 'hr_lead_add_overtime',
      'employee_id': employeeId,
      'employee_name': employeeName,
      'date': date,
      'hours': hours,
      'note': note.trim(),
    });
  }

  Future<void> leadSaveScheduleBatch(List<Map<String, dynamic>> changes) async {
    await callSendPush({
      'action': 'hr_save_schedule_batch',
      'changes': changes,
    });
  }

  // ==================== REALTIME ====================
  RealtimeChannel subscribeOperationalChanges(VoidCallback onChanged) {
    final ch = _client.channel('nf-staff-ops-${DateTime.now().millisecondsSinceEpoch}');
    for (final tbl in const [
      'nf_online_orders',
      'nf_attendance',
      'nf_hr_schedules',
      'nf_office_hr_requests',
      'nf_hr_announcements',
      'nf_hr_dzikir',
    ]) {
      ch.onPostgresChanges(
        event: PostgresChangeEvent.all,
        schema: 'public',
        table: tbl,
        callback: (_) => onChanged(),
      );
    }
    ch.subscribe();
    return ch;
  }

  Future<void> removeChannel(RealtimeChannel? ch) async {
    if (ch == null) return;
    try {
      await _client.removeChannel(ch);
    } catch (_) {}
  }

  static String _cleanRpcError(Object err) {
    final raw = '$err';
    if (raw.contains('WAJIB_ALASAN')) {
      return 'Anda melewati batas toleransi keterlambatan. Wajib isi alasan terlebih dahulu.';
    }
    if (raw.contains('OUT_OF_RANGE') || raw.contains('RADIUS')) {
      return 'Lokasi GPS Anda di luar radius toko. Mendekat ke gerai lalu tekan Cek GPS.';
    }
    if (raw.contains('ALREADY_CLOCKED_IN')) {
      return 'Anda sudah tercatat Absen Masuk hari ini.';
    }
    final m = RegExp(r'message:\s*([^,\)]+)').firstMatch(raw);
    if (m != null) return m.group(1)!.trim();
    return raw.replaceFirst('Exception: ', '').trim();
  }
}
