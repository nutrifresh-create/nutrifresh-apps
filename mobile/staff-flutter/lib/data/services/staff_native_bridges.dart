import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';

import '../../core/config/staff_config.dart';
import '../../core/utils/staff_image_compressor.dart';
import '../../core/utils/terbilang.dart';
import '../../domain/models/staff_models.dart';

@pragma('vm:entry-point')
Future<void> nfStaffFirebaseBgHandler(RemoteMessage message) async {
  try {
    await Firebase.initializeApp();
  } catch (_) {}
}

class StaffIncomingPush {
  const StaffIncomingPush({
    required this.title,
    required this.body,
    this.refId = '',
    this.eventType = '',
  });

  final String title;
  final String body;
  final String refId;
  final String eventType;
}

/// Jembatan Push FCM Staff (`id.my.nutrifresh.staff/notif`, channel `nutrifresh_staff_alerts`).
class StaffPushBridge {
  StaffPushBridge._();
  static final StaffPushBridge instance = StaffPushBridge._();

  static const MethodChannel _ch = MethodChannel('id.my.nutrifresh.staff/notif');

  bool _initialized = false;
  bool _handlerBound = false;
  String _lastToken = '';
  Future<bool> Function(String token)? _onToken;
  ValueChanged<StaffIncomingPush>? _onForeground;
  ValueChanged<StaffIncomingPush>? _onTap;

  String get currentToken => _lastToken;

  Future<void> initializeSafely({
    required Future<bool> Function(String token) onToken,
    required ValueChanged<StaffIncomingPush> onForeground,
    required ValueChanged<StaffIncomingPush> onTap,
  }) async {
    _onToken = onToken;
    _onForeground = onForeground;
    _onTap = onTap;
    if (kIsWeb) return;

    if (defaultTargetPlatform == TargetPlatform.android && !_handlerBound) {
      _handlerBound = true;
      _ch.setMethodCallHandler((call) async {
        if (call.method == 'onNotifTap') {
          final args = call.arguments;
          final ref = args is Map ? '${args['orderId'] ?? args['refId'] ?? ''}' : '$args';
          final evt = args is Map ? '${args['eventType'] ?? ''}' : '';
          _onTap?.call(StaffIncomingPush(title: 'NutriFresh Staff', body: '', refId: ref.trim(), eventType: evt.trim()));
        }
      });
      try {
        await _ch.invokeMethod<bool>('ensureChannel');
        final initial = await _ch.invokeMapMethod<String, dynamic>('consumeInitialTap');
        if (initial != null) {
          final ref = '${initial['orderId'] ?? initial['refId'] ?? ''}'.trim();
          final evt = '${initial['eventType'] ?? ''}'.trim();
          if (ref.isNotEmpty || evt.isNotEmpty) {
            _onTap?.call(StaffIncomingPush(title: 'NutriFresh Staff', body: '', refId: ref, eventType: evt));
          }
        }
      } catch (_) {}
    }

    if (_initialized) {
      if (_lastToken.isNotEmpty) await _onToken?.call(_lastToken);
      return;
    }
    _initialized = true;

    try {
      if (Firebase.apps.isEmpty) await Firebase.initializeApp();
      FirebaseMessaging.onBackgroundMessage(nfStaffFirebaseBgHandler);
      final fm = FirebaseMessaging.instance;
      await fm.requestPermission(alert: true, badge: true, sound: true);
      final tok = await fm.getToken();
      if (tok != null && tok.isNotEmpty) {
        _lastToken = tok;
        await _onToken?.call(tok);
      }
      fm.onTokenRefresh.listen((newTok) {
        _lastToken = newTok;
        _onToken?.call(newTok);
      });
      FirebaseMessaging.onMessage.listen((msg) {
        final d = msg.data;
        final push = StaffIncomingPush(
          title: '${d['title'] ?? msg.notification?.title ?? 'NutriFresh Staff'}',
          body: '${d['body'] ?? msg.notification?.body ?? ''}',
          refId: '${d['order_id'] ?? d['ref_id'] ?? d['order_code'] ?? ''}'.trim(),
          eventType: '${d['event_type'] ?? ''}'.trim(),
        );
        _onForeground?.call(push);
        if (defaultTargetPlatform == TargetPlatform.android) {
          _ch.invokeMethod('showLocal', {
            'title': push.title,
            'body': push.body,
            'refId': push.refId,
            'eventType': push.eventType,
          }).catchError((_) {});
        }
      });
      FirebaseMessaging.onMessageOpenedApp.listen((msg) {
        final d = msg.data;
        _onTap?.call(StaffIncomingPush(
          title: '${d['title'] ?? ''}',
          body: '${d['body'] ?? ''}',
          refId: '${d['order_id'] ?? d['ref_id'] ?? d['order_code'] ?? ''}'.trim(),
          eventType: '${d['event_type'] ?? ''}'.trim(),
        ));
      });
    } catch (_) {}
  }
}

/// Jembatan Foreground Live GPS Service (`NfCourierLocationService`) di Android + fallback Dart stream di iOS/Web.
class StaffCourierGpsBridge {
  StaffCourierGpsBridge._();
  static final StaffCourierGpsBridge instance = StaffCourierGpsBridge._();

  static const MethodChannel _ch =
      MethodChannel('id.my.nutrifresh.staff/courier_gps');

  String _activeOrderId = '';
  StreamSubscription<Position>? _fallbackSub;
  DateTime? _lastSentAt;
  double? _lastLat;
  double? _lastLng;

  String get activeOrderId => _activeOrderId;
  bool get isTracking => _activeOrderId.isNotEmpty;

  Future<void> startLiveTracking({
    required String orderId,
    required String courierName,
    required String accessToken,
    required Future<Map<String, dynamic>> Function(
      double lat,
      double lng,
      double? accuracy,
      double? speed,
      double? heading,
    ) onPositionFallback,
  }) async {
    if (_activeOrderId == orderId) return;
    await stopLiveTracking();
    _activeOrderId = orderId;

    // 1. Android: nyalakan Foreground Service native agar tetap berjalan saat layar HP mati
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      try {
        final ok = await _ch.invokeMethod<bool>('startLiveTracking', {
          'orderId': orderId,
          'courierName': courierName,
          'supabaseUrl': StaffConfig.supabaseUrl,
          'anonKey': StaffConfig.supabaseAnonKey,
          'accessToken': accessToken,
          'tenantId': StaffConfig.tenantId,
        });
        if (ok == true) return;
      } catch (_) {}
    }

    // 2. Fallback Dart Geolocator stream (iOS / Web / saat service native tidak tersedia)
    try {
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.denied ||
          perm == LocationPermission.deniedForever) {
        return;
      }
      _fallbackSub = Geolocator.getPositionStream(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          distanceFilter: 5,
        ),
      ).listen((pos) async {
        final now = DateTime.now();
        final movedM = (_lastLat != null && _lastLng != null)
            ? haversineMeters(_lastLat!, _lastLng!, pos.latitude, pos.longitude)
            : 999.0;
        final elapsedSec = _lastSentAt == null
            ? 999
            : now.difference(_lastSentAt!).inSeconds;
        if (movedM < 5 && elapsedSec < 25) return;
        if (elapsedSec < 3 && movedM < 25) return;

        _lastSentAt = now;
        _lastLat = pos.latitude;
        _lastLng = pos.longitude;
        final res = await onPositionFallback(
          pos.latitude,
          pos.longitude,
          pos.accuracy,
          pos.speed,
          pos.heading,
        );
        if (res['stopped'] == true) {
          await stopLiveTracking();
        }
      });
    } catch (_) {}
  }

  Future<void> stopLiveTracking() async {
    _activeOrderId = '';
    _lastSentAt = null;
    _lastLat = null;
    _lastLng = null;
    await _fallbackSub?.cancel();
    _fallbackSub = null;
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      try {
        await _ch.invokeMethod<bool>('stopLiveTracking');
      } catch (_) {}
    }
  }
}

/// Jembatan Pengingat Native AlarmManager (`id.my.nutrifresh.staff/reminders`):
/// Dzikir Pagi (1101), Dzikir Petang (1102), & hingga 30 jadwal Shift mendatang (2000..2030).
class StaffReminderBridge {
  StaffReminderBridge._();
  static final StaffReminderBridge instance = StaffReminderBridge._();

  static const MethodChannel _ch =
      MethodChannel('id.my.nutrifresh.staff/reminders');

  Future<void> syncPlan({
    required StaffReminderPrefs prefs,
    required List<ScheduleRecord> upcomingWorkShifts,
    required StaffStoreSettings settings,
  }) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    final shiftAlarms = <Map<String, dynamic>>[];
    final today = todayWibYmd();
    for (final s in upcomingWorkShifts) {
      if (s.isNonWork || s.date.compareTo(today) < 0) continue;
      final startHm = _shiftStartHm(s.shiftName, settings);
      final parts = s.date.split('-');
      final hm = startHm.split(':');
      if (parts.length != 3 || hm.length < 2) continue;
      final y = int.tryParse(parts[0]);
      final m = int.tryParse(parts[1]);
      final d = int.tryParse(parts[2]);
      final hh = int.tryParse(hm[0]);
      final mm = int.tryParse(hm[1]);
      if (y == null || m == null || d == null || hh == null || mm == null) continue;
      // Konversi WIB (UTC+7) ke epoch UTC ms
      final shiftUtc = DateTime.utc(y, m, d, hh, mm)
          .subtract(const Duration(hours: 7))
          .subtract(Duration(minutes: prefs.shiftLeadMin));
      if (shiftUtc.isBefore(DateTime.now().toUtc())) continue;
      shiftAlarms.add({
        'triggerAtMs': shiftUtc.millisecondsSinceEpoch,
        'title': '⏰ Persiapan Berangkat ${s.shiftName}',
        'body':
            'Shift Anda mulai pukul $startHm WIB (${prefs.shiftLeadMin} menit lagi). Jangan lupa siapkan absen GPS!',
      });
      if (shiftAlarms.length >= 30) break;
    }

    final planJson = jsonEncode({
      'enabled': prefs.enabled,
      'pagi': prefs.pagi,
      'petang': prefs.petang,
      'shiftLeadMin': prefs.shiftLeadMin,
      'shifts': shiftAlarms,
    });
    try {
      await _ch.invokeMethod<bool>('schedulePlan', {'planJson': planJson});
    } catch (_) {}
  }

  Future<void> sendTestReminder() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _ch.invokeMethod<bool>('showTestReminder');
    } catch (_) {}
  }

  static String _shiftStartHm(String shiftName, StaffStoreSettings s) {
    final l = shiftName.toLowerCase();
    if (l.contains('shift 2')) return s.shift2Start;
    if (l.contains('magang siang')) return '13:00';
    if (l.contains('magang pagi')) return '07:00';
    return s.shift1Start;
  }
}

/// Pembubuh watermark teks resmi pada foto selfie Absensi (`NutriFresh Staff • DD/MM/YY HH:mm • Xm`).
class StaffPhotoWatermark {
  StaffPhotoWatermark._();

  static Future<Uint8List> applyWatermark(
    Uint8List rawBytes, {
    required int distanceMeters,
  }) async {
    try {
      final codec = await ui.instantiateImageCodec(
        rawBytes,
        targetWidth: 540,
      );
      final frame = await codec.getNextFrame();
      final img = frame.image;
      final w = img.width.toDouble();
      final h = img.height.toDouble();

      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      canvas.drawImage(img, Offset.zero, Paint());

      final barH = max(34.0, h * 0.085);
      canvas.drawRect(
        Rect.fromLTWH(0, h - barH, w, barH),
        Paint()..color = const Color(0xBF0B1813),
      );

      final wib = nowWib();
      final stamp =
          'NutriFresh Staff • ${wib.day.toString().padLeft(2, '0')}/${wib.month.toString().padLeft(2, '0')}/${(wib.year % 100).toString().padLeft(2, '0')} ${wib.hour.toString().padLeft(2, '0')}:${wib.minute.toString().padLeft(2, '0')} • ${distanceMeters}m';

      final tp = TextPainter(
        text: TextSpan(
          text: stamp,
          style: TextStyle(
            color: Colors.white,
            fontSize: max(11.5, barH * 0.36),
            fontWeight: FontWeight.w700,
          ),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 1,
      )..layout(maxWidth: w - 20);

      tp.paint(canvas, Offset(10, h - barH + (barH - tp.height) / 2));

      final picture = recorder.endRecording();
      final outImg = await picture.toImage(img.width, img.height);
      final byteData = await outImg.toByteData(format: ui.ImageByteFormat.png);
      img.dispose();
      outImg.dispose();
      if (byteData != null) {
        return await StaffImageCompressor.compressToJpeg(
          byteData.buffer.asUint8List(),
          maxDimension: 640,
          initialQuality: 76,
          maxBytes: 150 * 1024,
        );
      }
    } catch (_) {}
    return StaffImageCompressor.compressToJpeg(
      rawBytes,
      maxDimension: 640,
      initialQuality: 76,
      maxBytes: 150 * 1024,
    );
  }
}
