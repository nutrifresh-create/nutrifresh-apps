import 'dart:async';
import 'dart:convert';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Handler background/terminated FCM wajib top-level dengan `@pragma('vm:entry-point')`.
/// Di Android, `NfPushDataReceiver` native langsung menampilkan notifikasi data-only secara instan
/// (bahkan saat aplikasi ditutup/swiped away) dan menyimpannya ke antrean Inbox lokal.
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
    this.createdAt = '',
    this.senderName = '',
    this.chatText = '',
    this.receiptToken = '',
    this.replyApiKey = '',
  });

  final String title;
  final String body;
  final String orderCode;
  final String eventType;
  final String createdAt;
  final String senderName;
  final String chatText;
  final String receiptToken;
  final String replyApiKey;
}

class PushDiagnostics {
  const PushDiagnostics({
    this.firebaseReady = false,
    this.permissionGranted = false,
    this.tokenPreview = '',
    this.syncedToServer = false,
    this.syncedPhone = '',
    this.lastError = '',
  });

  final bool firebaseReady;
  final bool permissionGranted;
  final String tokenPreview;
  final bool syncedToServer;
  final String syncedPhone;
  final String lastError;

  bool get isHealthy => firebaseReady && tokenPreview.isNotEmpty && syncedToServer;

  PushDiagnostics copyWith({
    bool? firebaseReady,
    bool? permissionGranted,
    String? tokenPreview,
    bool? syncedToServer,
    String? syncedPhone,
    String? lastError,
  }) =>
      PushDiagnostics(
        firebaseReady: firebaseReady ?? this.firebaseReady,
        permissionGranted: permissionGranted ?? this.permissionGranted,
        tokenPreview: tokenPreview ?? this.tokenPreview,
        syncedToServer: syncedToServer ?? this.syncedToServer,
        syncedPhone: syncedPhone ?? this.syncedPhone,
        lastError: lastError ?? this.lastError,
      );
}

/// Layanan Firebase Cloud Messaging (FCM) aman:
/// - Menangani notifikasi foreground (heads-up banner + suara + Inbox) & background/terminated
///   (baik payload `notification` maupun `data-only` via native `NfPushDataReceiver`).
/// - Menyediakan diagnostik status koneksi FCM real-time di Pengaturan agar mudah dipantau.
class PushNotificationService {
  PushNotificationService._();
  static final PushNotificationService instance = PushNotificationService._();

  static const MethodChannel _nativeChannel =
      MethodChannel('id.my.nutrifresh.app/notif');

  final ValueNotifier<PushDiagnostics> diagnostics =
      ValueNotifier<PushDiagnostics>(const PushDiagnostics());

  bool _initialized = false;
  bool _firebaseReady = false;
  bool _nativeHandlerBound = false;
  String _lastToken = '';
  String _lastTapSig = '';
  DateTime? _lastTapAt;
  StreamSubscription<String>? _tokenSub;
  StreamSubscription<RemoteMessage>? _msgSub;
  StreamSubscription<RemoteMessage>? _openSub;

  // Callback dinamis yang selalu diperbarui tiap ShopShellView baru dibuat (mis. setelah logout -> login ulang).
  Future<bool> Function(String token)? _onTokenCb;
  ValueChanged<NfIncomingPush>? _onForegroundCb;
  ValueChanged<NfIncomingPush>? _onMessageTapCb;

  bool get isReady => _firebaseReady;
  String get currentToken => _lastToken;

  String _previewToken(String tok) {
    final clean = tok.trim();
    if (clean.length <= 12) return clean;
    return '${clean.substring(0, 12)}…';
  }

  String _friendlyError(Object err) {
    final raw = '$err';
    final up = raw.toUpperCase();
    if (up.contains('FIS_AUTH_ERROR') || up.contains('API_KEY_ANDROID_APP_BLOCKED')) {
      return 'FIS_AUTH_ERROR: Package id.my.nutrifresh.app belum terdaftar di Firebase Console / API Key.';
    }
    if (up.contains('SERVICE_NOT_AVAILABLE') || up.contains('TIMEOUT')) {
      return 'Layanan Google Play Services sementara tidak terjangkau. Cek koneksi internet.';
    }
    if (up.contains('MISSING_INSTANCEID_SERVICE')) {
      return 'Perangkat tidak memiliki Google Play Services aktif.';
    }
    if (raw.length > 140) return '${raw.substring(0, 140)}…';
    return raw;
  }

  Future<void> ensureAndroidChannel() async {
    if (kIsWeb) return;
    if (defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _nativeChannel.invokeMethod<bool>('ensureChannel');
    } catch (_) {}
  }

  Future<bool> showForegroundNotification(NfIncomingPush push) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return false;
    try {
      final ok = await _nativeChannel.invokeMethod<bool>('showLocal', {
        'title': push.title,
        'body': push.body,
        'orderCode': push.orderCode,
        'eventType': push.eventType,
        'senderName': push.senderName,
        'chatText': push.chatText,
        'receiptToken': push.receiptToken,
        'replyApiKey': push.replyApiKey,
      });
      return ok == true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> showTestLocalNotification() {
    return showForegroundNotification(
      const NfIncomingPush(
        title: 'NutriFresh • Notifikasi Aktif',
        body: 'Saluran notifikasi pesanan & chat sudah aktif dengan suara dan banner.',
        eventType: 'test',
      ),
    );
  }

  /// Sinkronkan state pesanan aktif ke kartu Live Order Progress Bar Android
  /// agar otomatis tampil saat pelanggan keluar dari aplikasi (seperti Grab / Gojek / Capacitor).
  Future<void> syncLiveOrderState(Map<String, dynamic> payload) async {
    if (kIsWeb) return;
    if (defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _nativeChannel.invokeMethod<bool>(
        'syncLiveOrder',
        jsonEncode(payload),
      );
    } catch (_) {}
  }

  /// Ambil notifikasi yang sempat masuk di background/terminated agar sinkron ke Inbox in-app.
  Future<List<NfIncomingPush>> drainBackgroundInbox() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return const [];
    try {
      final raw = await _nativeChannel.invokeMethod<String>('drainBgInbox');
      if (raw == null || raw.trim().isEmpty || raw.trim() == '[]') {
        return const [];
      }
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      final out = <NfIncomingPush>[];
      for (final item in decoded) {
        if (item is! Map) continue;
        final title = '${item['title'] ?? ''}'.trim();
        final body = '${item['body'] ?? ''}'.trim();
        if (title.isEmpty && body.isEmpty) continue;
        final ms = item['createdAtMs'];
        final createdAt = ms is num
            ? DateTime.fromMillisecondsSinceEpoch(ms.toInt()).toIso8601String()
            : DateTime.now().toIso8601String();
        out.add(
          NfIncomingPush(
            title: title.isNotEmpty ? title : 'NutriFresh',
            body: body,
            orderCode: '${item['orderCode'] ?? ''}'.trim(),
            eventType: '${item['eventType'] ?? ''}'.trim(),
            createdAt: createdAt,
          ),
        );
      }
      return out;
    } catch (_) {
      return const [];
    }
  }

  Future<NfIncomingPush?> _consumeNativeInitialTap() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return null;
    try {
      final raw = await _nativeChannel.invokeMethod<dynamic>('consumeInitialTap');
      if (raw is Map) {
        final code = '${raw['orderCode'] ?? ''}'.trim();
        final evt = '${raw['eventType'] ?? ''}'.trim();
        if (code.isNotEmpty || evt.isNotEmpty) {
          return NfIncomingPush(
            title: 'NutriFresh',
            body: '',
            orderCode: code,
            eventType: evt,
          );
        }
      }
    } catch (_) {}
    return null;
  }

  void _dispatchTapDeduplicated(NfIncomingPush push) {
    final sig = '${push.orderCode.trim()}|${push.eventType.trim()}';
    final now = DateTime.now();
    if (sig != '|' &&
        _lastTapSig == sig &&
        _lastTapAt != null &&
        now.difference(_lastTapAt!).inMilliseconds < 4000) {
      return;
    }
    _lastTapSig = sig;
    _lastTapAt = now;
    _onMessageTapCb?.call(push);
  }

  Future<void> _bindNativeTapHandler() async {
    if (kIsWeb) return;
    if (defaultTargetPlatform != TargetPlatform.android) return;
    if (!_nativeHandlerBound) {
      _nativeHandlerBound = true;
      _nativeChannel.setMethodCallHandler((call) async {
        if (call.method == 'onNotifTap') {
          final args = call.arguments;
          String code = '';
          String evt = '';
          if (args is Map) {
            code = '${args['orderCode'] ?? ''}'.trim();
            evt = '${args['eventType'] ?? ''}'.trim();
          } else {
            code = (args ?? '').toString().trim();
          }
          _dispatchTapDeduplicated(
            NfIncomingPush(
              title: 'NutriFresh',
              body: '',
              orderCode: code,
              eventType: evt,
            ),
          );
        }
      });
    }
    try {
      await _nativeChannel.invokeMethod<bool>('dartReady');
    } catch (_) {}
  }

  Future<void> initializeSafely({
    required Future<bool> Function(String token) onToken,
    required ValueChanged<NfIncomingPush> onForegroundMessage,
    required ValueChanged<NfIncomingPush> onMessageTap,
    String currentPhone = '',
    bool requestSystemPermission = false,
  }) async {
    // Selalu perbarui referensi callback terbaru agar tidak memanggil ShopShellView yang sudah disposed.
    _onTokenCb = onToken;
    _onForegroundCb = onForegroundMessage;
    _onMessageTapCb = onMessageTap;

    if (kIsWeb) return;

    await _bindNativeTapHandler();
    await ensureAndroidChannel();

    final nativeTap = await _consumeNativeInitialTap();
    if (nativeTap != null) {
      _dispatchTapDeduplicated(nativeTap);
    }

    if (_initialized) {
      if (_firebaseReady) {
        await syncPhoneToken(onToken, phoneLabel: currentPhone);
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
      diagnostics.value = diagnostics.value.copyWith(
        firebaseReady: true,
        lastError: '',
      );
    } catch (e) {
      _firebaseReady = false;
      diagnostics.value = diagnostics.value.copyWith(
        firebaseReady: false,
        lastError: _friendlyError(e),
      );
      return;
    }

    try {
      final messaging = FirebaseMessaging.instance;
      await messaging.setForegroundNotificationPresentationOptions(
        alert: true,
        badge: true,
        sound: true,
      );

      final settings = requestSystemPermission
          ? await messaging.requestPermission(
              alert: true,
              badge: true,
              sound: true,
            )
          : await messaging.getNotificationSettings();
      final granted = settings.authorizationStatus == AuthorizationStatus.authorized ||
          settings.authorizationStatus == AuthorizationStatus.provisional;
      diagnostics.value = diagnostics.value.copyWith(permissionGranted: granted);

      if (!granted) {
        diagnostics.value = diagnostics.value.copyWith(
          lastError: 'Izin notifikasi Android belum diaktifkan.',
        );
      }

      // Tetap ambil & daftarkan token FCM meskipun izin baru diaktifkan belakangan
      final tok = (await messaging.getToken())?.trim() ?? '';
      if (tok.isNotEmpty) {
        _lastToken = tok;
        final ok = await (_onTokenCb?.call(tok) ?? Future.value(false));
        diagnostics.value = diagnostics.value.copyWith(
          tokenPreview: _previewToken(tok),
          syncedToServer: ok,
          syncedPhone: currentPhone.trim(),
          lastError: ok
              ? (granted ? '' : 'Izin notifikasi Android belum diaktifkan.')
              : 'Token FCM didapat, tapi gagal disimpan ke server.',
        );
      } else {
        diagnostics.value = diagnostics.value.copyWith(
          lastError: 'Token FCM kosong dari Firebase.',
        );
      }

      _tokenSub = messaging.onTokenRefresh.listen((newTok) async {
        final clean = newTok.trim();
        if (clean.isEmpty) return;
        _lastToken = clean;
        final ok = await (_onTokenCb?.call(clean) ?? Future.value(false));
        diagnostics.value = diagnostics.value.copyWith(
          tokenPreview: _previewToken(clean),
          syncedToServer: ok,
          lastError: ok ? '' : 'Gagal memperbarui token push di server.',
        );
      });

      _msgSub = FirebaseMessaging.onMessage.listen((msg) {
        final parsed = _parseMessage(msg);
        if (parsed != null) _onForegroundCb?.call(parsed);
      });

      _openSub = FirebaseMessaging.onMessageOpenedApp.listen((msg) {
        final parsed = _parseMessage(msg);
        if (parsed != null) _dispatchTapDeduplicated(parsed);
      });

      final initial = await messaging.getInitialMessage();
      if (initial != null) {
        final parsed = _parseMessage(initial);
        if (parsed != null) _dispatchTapDeduplicated(parsed);
      }
    } catch (e) {
      diagnostics.value = diagnostics.value.copyWith(
        lastError: _friendlyError(e),
      );
    }
  }

  Future<bool> syncPhoneToken(
    Future<bool> Function(String token) onToken, {
    String phoneLabel = '',
    bool forceRefreshToken = false,
  }) async {
    if (!_firebaseReady) {
      try {
        if (Firebase.apps.isEmpty) {
          await Firebase.initializeApp();
        }
        _firebaseReady = true;
        diagnostics.value = diagnostics.value.copyWith(firebaseReady: true);
      } catch (e) {
        diagnostics.value = diagnostics.value.copyWith(
          firebaseReady: false,
          lastError: _friendlyError(e),
        );
        return false;
      }
    }
    try {
      final tok = (!forceRefreshToken && _lastToken.isNotEmpty)
          ? _lastToken
          : ((await FirebaseMessaging.instance.getToken())?.trim() ?? '');
      if (tok.isEmpty) {
        diagnostics.value = diagnostics.value.copyWith(
          lastError: 'Gagal mendapatkan token FCM dari Firebase.',
        );
        return false;
      }
      _lastToken = tok;
      final ok = await onToken(tok);
      diagnostics.value = diagnostics.value.copyWith(
        tokenPreview: _previewToken(tok),
        syncedToServer: ok,
        syncedPhone: phoneLabel.trim(),
        lastError: ok ? '' : 'Gagal mendaftarkan perangkat ke server NutriFresh.',
      );
      return ok;
    } catch (e) {
      diagnostics.value = diagnostics.value.copyWith(
        lastError: _friendlyError(e),
      );
      return false;
    }
  }

  NfIncomingPush? _parseMessage(RemoteMessage msg) {
    final data = msg.data;
    if (data['silent_live_only']?.toString() == '1') return null;
    final title = (msg.notification?.title ?? data['title'] ?? '').toString().trim();
    final body = (msg.notification?.body ?? data['body'] ?? '').toString().trim();
    if (title.isEmpty && body.isEmpty) return null;
    final ref = (data['ref_id'] ??
            data['nf_open_order_id'] ??
            data['order_code'] ??
            data['order_id'] ??
            '')
        .toString()
        .trim();
    final evt = (data['event_type'] ?? '').toString().trim();
    return NfIncomingPush(
      title: title.isNotEmpty ? title : 'NutriFresh',
      body: body,
      orderCode: ref,
      eventType: evt,
      createdAt: DateTime.now().toIso8601String(),
      senderName: (data['sender_name'] ?? '').toString().trim(),
      chatText: (data['chat_text'] ?? '').toString().trim(),
      receiptToken: (data['receipt_token'] ?? '').toString().trim(),
      replyApiKey: (data['reply_apikey'] ?? '').toString().trim(),
    );
  }

  void dispose() {
    _tokenSub?.cancel();
    _msgSub?.cancel();
    _openSub?.cancel();
  }
}
