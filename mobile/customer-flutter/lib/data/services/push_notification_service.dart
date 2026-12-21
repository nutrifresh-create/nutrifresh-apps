import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Handler background/terminated FCM wajib top-level dengan `@pragma('vm:entry-point')`.
/// Payload `notification` + `android.priority = "high"` ditampilkan langsung oleh Android
/// Google Play Services bahkan saat aplikasi ditutup (tanpa perlu mematikan pembatasan baterai).
@pragma('vm:entry-point')
Future<void> nfFirebaseBackgroundHandler(RemoteMessage message) async {
  try {
    await Firebase.initializeApp();
  } catch (_) {}
}

class NfIncomingPush {
  const NfIncomingPush({
    required this.title,
    required this.body,
    this.orderCode = '',
    this.eventType = '',
  });

  final String title;
  final String body;
  final String orderCode;
  final String eventType;
}

/// Layanan Firebase Cloud Messaging (FCM) aman:
/// - Bila `google-services.json` sudah dipasang oleh workflow CI, push tetap masuk
///   saat aplikasi ditutup seperti WhatsApp / Grab.
/// - Memastikan `NotificationChannel('nutrifresh_alerts', IMPORTANCE_HIGH)` dibuat
///   di Android 8+ dan pesan foreground tampil sebagai heads-up notification + suara.
class PushNotificationService {
  PushNotificationService._();
  static final PushNotificationService instance = PushNotificationService._();

  static const MethodChannel _nativeChannel =
      MethodChannel('id.my.nutrifresh.customer/notif');

  bool _initialized = false;
  bool _firebaseReady = false;
  bool _nativeHandlerBound = false;
  String _lastToken = '';
  StreamSubscription<String>? _tokenSub;
  StreamSubscription<RemoteMessage>? _msgSub;
  StreamSubscription<RemoteMessage>? _openSub;

  bool get isReady => _firebaseReady;
  String get currentToken => _lastToken;

  Future<void> ensureAndroidChannel() async {
    if (defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _nativeChannel.invokeMethod<bool>('ensureChannel');
    } catch (_) {}
  }

  Future<bool> showForegroundNotification(NfIncomingPush push) async {
    if (defaultTargetPlatform != TargetPlatform.android) return false;
    try {
      final ok = await _nativeChannel.invokeMethod<bool>('showLocal', {
        'title': push.title,
        'body': push.body,
        'orderCode': push.orderCode,
      });
      return ok == true;
    } catch (_) {
      return false;
    }
  }

  void _bindNativeTapHandler(ValueChanged<NfIncomingPush> onMessageTap) {
    if (_nativeHandlerBound || defaultTargetPlatform != TargetPlatform.android) {
      return;
    }
    _nativeHandlerBound = true;
    _nativeChannel.setMethodCallHandler((call) async {
      if (call.method == 'onNotifTap') {
        final code = (call.arguments ?? '').toString().trim();
        onMessageTap(
          NfIncomingPush(
            title: 'NutriFresh',
            body: '',
            orderCode: code,
          ),
        );
      }
    });
  }

  Future<void> initializeSafely({
    required Future<bool> Function(String token) onToken,
    required ValueChanged<NfIncomingPush> onForegroundMessage,
    required ValueChanged<NfIncomingPush> onMessageTap,
  }) async {
    _bindNativeTapHandler(onMessageTap);
    await ensureAndroidChannel();

    if (_initialized) {
      if (_firebaseReady && _lastToken.isNotEmpty) {
        await onToken(_lastToken);
      }
      return;
    }
    _initialized = true;

    try {
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp();
      }
      FirebaseMessaging.onBackgroundMessage(nfFirebaseBackgroundHandler);
      _firebaseReady = true;
    } catch (_) {
      // google-services.json belum terpasang — aplikasi tetap berjalan normal.
      _firebaseReady = false;
      return;
    }

    try {
      final messaging = FirebaseMessaging.instance;
      await messaging.setForegroundNotificationPresentationOptions(
        alert: true,
        badge: true,
        sound: true,
      );

      final settings = await messaging.requestPermission(
        alert: true,
        badge: true,
        sound: true,
      );
      if (settings.authorizationStatus == AuthorizationStatus.denied) {
        return;
      }

      final tok = (await messaging.getToken())?.trim() ?? '';
      if (tok.isNotEmpty) {
        _lastToken = tok;
        await onToken(tok);
      }

      _tokenSub = messaging.onTokenRefresh.listen((newTok) async {
        final clean = newTok.trim();
        if (clean.isEmpty) return;
        _lastToken = clean;
        await onToken(clean);
      });

      _msgSub = FirebaseMessaging.onMessage.listen((msg) {
        final parsed = _parseMessage(msg);
        if (parsed != null) onForegroundMessage(parsed);
      });

      _openSub = FirebaseMessaging.onMessageOpenedApp.listen((msg) {
        final parsed = _parseMessage(msg);
        if (parsed != null) onMessageTap(parsed);
      });

      final initial = await messaging.getInitialMessage();
      if (initial != null) {
        final parsed = _parseMessage(initial);
        if (parsed != null) onMessageTap(parsed);
      }
    } catch (_) {}
  }

  Future<void> syncPhoneToken(
    Future<bool> Function(String token) onToken,
  ) async {
    if (!_firebaseReady) return;
    try {
      final tok = _lastToken.isNotEmpty
          ? _lastToken
          : ((await FirebaseMessaging.instance.getToken())?.trim() ?? '');
      if (tok.isNotEmpty) {
        _lastToken = tok;
        await onToken(tok);
      }
    } catch (_) {}
  }

  NfIncomingPush? _parseMessage(RemoteMessage msg) {
    final data = msg.data;
    final title = (msg.notification?.title ?? data['title'] ?? '').toString().trim();
    final body = (msg.notification?.body ?? data['body'] ?? '').toString().trim();
    if (title.isEmpty && body.isEmpty) return null;
    final ref = (data['ref_id'] ?? data['nf_open_order_id'] ?? data['order_id'] ?? '')
        .toString()
        .trim();
    final evt = (data['event_type'] ?? '').toString().trim();
    return NfIncomingPush(
      title: title.isNotEmpty ? title : 'NutriFresh',
      body: body,
      orderCode: ref,
      eventType: evt,
    );
  }

  void dispose() {
    _tokenSub?.cancel();
    _msgSub?.cancel();
    _openSub?.cancel();
  }
}
