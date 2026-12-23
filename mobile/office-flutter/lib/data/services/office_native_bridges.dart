import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Bridge Kotlin Notifikasi & Push Tap (`id.my.nutrifresh.office/notif`).
class OfficeNotifBridge {
  OfficeNotifBridge._();
  static const MethodChannel _ch = MethodChannel('id.my.nutrifresh.office/notif');

  static Future<void> ensureChannel() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _ch.invokeMethod<void>('ensureChannel');
    } catch (_) {}
  }

  static Future<void> showLocal({
    required String title,
    required String body,
    String refId = '',
    String eventType = 'office',
  }) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _ch.invokeMethod<void>('showLocal', {
        'title': title,
        'body': body,
        'refId': refId,
        'eventType': eventType,
      });
    } catch (_) {}
  }

  static void listenTaps(void Function(Map<String, String> payload) onTap) {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    _ch.setMethodCallHandler((call) async {
      if (call.method == 'onNotifTap' && call.arguments is Map) {
        final raw = Map<String, dynamic>.from(call.arguments as Map);
        onTap(raw.map((k, v) => MapEntry(k, '${v ?? ''}')));
      }
    });
  }

  static Future<Map<String, String>?> consumeInitialTap() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return null;
    try {
      final raw = await _ch.invokeMapMethod<String, dynamic>('consumeInitialTap');
      if (raw == null || raw.isEmpty) return null;
      return raw.map((k, v) => MapEntry(k, '${v ?? ''}'));
    } catch (_) {
      return null;
    }
  }
}
