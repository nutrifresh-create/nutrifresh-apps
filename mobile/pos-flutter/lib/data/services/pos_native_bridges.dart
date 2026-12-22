import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../domain/models/pos_models.dart';

/// Bridge Kotlin Printer Thermal Bluetooth SPP (`id.my.nutrifresh.pos/printer`).
class PosPrinterBridge {
  PosPrinterBridge._();
  static const MethodChannel _ch = MethodChannel('id.my.nutrifresh.pos/printer');

  static bool get isSupported => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static Future<bool> hasPermissions() async {
    if (!isSupported) return false;
    try {
      return await _ch.invokeMethod<bool>('hasBluetoothPermissions') ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> requestPermissions() async {
    if (!isSupported) return false;
    try {
      return await _ch.invokeMethod<bool>('requestBluetoothPermissions') ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> isBluetoothEnabled() async {
    if (!isSupported) return false;
    try {
      return await _ch.invokeMethod<bool>('isBluetoothEnabled') ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<List<PosBluetoothPrinter>> listBondedPrinters() async {
    if (!isSupported) return const [];
    try {
      final raw = await _ch.invokeMethod<String>('listBondedPrinters') ?? '[]';
      final parsed = jsonDecode(raw);
      if (parsed is! List) return const [];
      return parsed
          .whereType<Map>()
          .map((e) => PosBluetoothPrinter.fromJson(Map<String, dynamic>.from(e)))
          .where((p) => p.address.isNotEmpty)
          .toList();
    } catch (_) {
      return const [];
    }
  }

  /// Uji koneksi RFCOMM SPP sungguhan ke printer Bluetooth fisik sebelum menandai "Terhubung".
  static Future<void> testConnection(String address) async {
    if (!isSupported) {
      throw Exception('Koneksi Bluetooth SPP langsung hanya tersedia di Android.');
    }
    final res = await _ch.invokeMethod<String>('testConnect', {'address': address});
    if (res != 'OK') {
      throw Exception(
        res ?? 'Printer tidak merespons. Pastikan printer menyala & berada di dekat perangkat.',
      );
    }
  }

  /// Mengirim byte ESC/POS langsung ke printer Bluetooth di background thread Kotlin.
  static Future<void> printBytes({
    required String address,
    required Uint8List bytes,
  }) async {
    if (!isSupported) {
      throw Exception('Cetak Bluetooth SPP langsung hanya tersedia di Android.');
    }
    final res = await _ch.invokeMethod<String>('printBase64', {
      'address': address,
      'base64': base64Encode(bytes),
    });
    if (res != 'OK') {
      throw Exception(res ?? 'Gagal mengirim data ke printer Bluetooth.');
    }
  }
}

/// Bridge Kotlin Audio Chime Order Masuk & Bunyi Sukses Kasir (`id.my.nutrifresh.pos/audio`).
class PosAudioBridge {
  PosAudioBridge._();
  static const MethodChannel _ch = MethodChannel('id.my.nutrifresh.pos/audio');

  static Future<void> playOrderChime() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _ch.invokeMethod<void>('playOrderChime');
    } catch (_) {}
  }

  static Future<void> playSuccessBeep() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _ch.invokeMethod<void>('playSuccessBeep');
    } catch (_) {}
  }
}

/// Bridge Kotlin Notifikasi & Push Tap (`id.my.nutrifresh.pos/notif`).
class PosNotifBridge {
  PosNotifBridge._();
  static const MethodChannel _ch = MethodChannel('id.my.nutrifresh.pos/notif');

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
    String eventType = 'order',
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
