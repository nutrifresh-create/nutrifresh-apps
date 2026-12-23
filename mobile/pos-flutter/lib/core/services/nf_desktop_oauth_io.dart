import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

bool get nfIsDesktopNative =>
    Platform.isWindows || Platform.isMacOS || Platform.isLinux;

/// Login Google OAuth khusus Desktop (Windows PC & MacBook) via Loopback HTTP `127.0.0.1:43821/auth-callback`.
/// URL `http://127.0.0.1:43821/auth-callback` sudah terdaftar di Supabase Auth Redirect URLs.
Future<bool> nfSignInWithGoogleDesktop({
  required String appTitle,
}) async {
  if (!nfIsDesktopNative) return false;
  final auth = Supabase.instance.client.auth;
  const redirectUrl = 'http://127.0.0.1:43821/auth-callback';

  HttpServer? server;
  try {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 43821, shared: true);
  } catch (e) {
    throw Exception('Port login lokal 43821 sedang digunakan ($e). Tutup jendela login lain lalu coba lagi.');
  }

  final completer = Completer<Uri?>();
  StreamSubscription<HttpRequest>? sub;
  Timer? timeoutTimer;

  try {
    final oauthRes = await auth.getOAuthSignInUrl(
      provider: OAuthProvider.google,
      redirectTo: redirectUrl,
      queryParams: const {'prompt': 'select_account'},
    );
    final authUri = Uri.parse(oauthRes.url);

    sub = server.listen((req) async {
      try {
        final path = req.uri.path;
        if (path == '/auth-callback') {
          if (req.uri.queryParameters.containsKey('code') ||
              req.uri.queryParameters.containsKey('error')) {
            final okHtml = _buildSuccessHtml(appTitle);
            req.response
              ..statusCode = HttpStatus.ok
              ..headers.contentType = ContentType.html
              ..write(okHtml);
            await req.response.close();
            if (!completer.isCompleted) completer.complete(req.uri);
            return;
          }
          // Implicit fragment fallback (#access_token=...)
          req.response
            ..statusCode = HttpStatus.ok
            ..headers.contentType = ContentType.html
            ..write(_buildFragmentBridgeHtml(appTitle));
          await req.response.close();
          return;
        }
        if (path == '/auth-complete' && req.method == 'POST') {
          final body = await utf8.decoder.bind(req).join();
          req.response
            ..statusCode = HttpStatus.ok
            ..headers.contentType = ContentType.text
            ..write('OK');
          await req.response.close();
          final synthetic = Uri.tryParse('$redirectUrl$body');
          if (!completer.isCompleted) completer.complete(synthetic);
          return;
        }
        req.response.statusCode = HttpStatus.notFound;
        await req.response.close();
      } catch (_) {
        try {
          await req.response.close();
        } catch (_) {}
      }
    });

    final launched = await launchUrl(authUri, mode: LaunchMode.externalApplication);
    if (!launched) {
      throw Exception('Gagal membuka browser sistem untuk Login Google.');
    }

    timeoutTimer = Timer(const Duration(minutes: 3), () {
      if (!completer.isCompleted) completer.complete(null);
    });

    final callbackUri = await completer.future;
    if (callbackUri == null) {
      throw Exception('Waktu login Google habis (3 menit). Silakan coba lagi.');
    }
    if (callbackUri.queryParameters['error'] != null) {
      throw Exception(
        callbackUri.queryParameters['error_description'] ??
            callbackUri.queryParameters['error'] ??
            'Login Google dibatalkan.',
      );
    }

    await auth.getSessionFromUrl(callbackUri);
    return auth.currentUser != null;
  } finally {
    timeoutTimer?.cancel();
    await sub?.cancel();
    await server.close(force: true);
  }
}

String _buildSuccessHtml(String appTitle) => '''<!DOCTYPE html>
<html lang="id"><head><meta charset="utf-8"><title>$appTitle — Login Berhasil</title>
<style>body{font-family:-apple-system,BlinkMacSystemFont,"Segoe UI",Roboto,sans-serif;display:flex;align-items:center;justify-content:center;height:100vh;margin:0;background:linear-gradient(155deg,#ECFDF5,#F8FAFC);color:#0F172A;text-align:center;}
.card{background:#fff;padding:34px 40px;border-radius:24px;box-shadow:0 18px 42px rgba(15,23,42,.10);border:1px solid #BBF7D0;max-width:420px;}
.badge{display:inline-flex;width:54px;height:54px;border-radius:16px;background:#0F766E;color:#fff;align-items:center;justify-content:center;font-size:28px;margin-bottom:14px;}
h2{color:#0F766E;margin:0 0 8px;font-size:20px;}p{margin:0;color:#475569;font-size:13.5px;line-height:1.55;}</style></head>
<body><div class="card"><div class="badge">&#10003;</div><h2>Login Google Berhasil!</h2>
<p>Sesi Anda sudah aktif di <strong>$appTitle</strong>.<br>Silakan tutup tab browser ini dan kembali ke aplikasi.</p></div></body></html>''';

String _buildFragmentBridgeHtml(String appTitle) => '''<!DOCTYPE html>
<html lang="id"><head><meta charset="utf-8"><title>$appTitle — Menyelesaikan Login</title>
<style>body{font-family:-apple-system,BlinkMacSystemFont,"Segoe UI",Roboto,sans-serif;display:flex;align-items:center;justify-content:center;height:100vh;margin:0;background:#F8FAFC;color:#0F172A;text-align:center;}
.card{background:#fff;padding:32px 38px;border-radius:24px;box-shadow:0 16px 36px rgba(0,0,0,.09);border:1px solid #BBF7D0;max-width:400px;}
h2{color:#0F766E;margin:0 0 8px;font-size:19px;}p{margin:0;color:#475569;font-size:13px;}</style></head>
<body><div class="card"><h2 id="t">Menyelesaikan Login...</h2><p id="s">Mohon tunggu sebentar.</p></div>
<script>(async function(){
  try {
    var payload = (window.location.search || '') + (window.location.hash || '');
    await fetch('/auth-complete', { method: 'POST', body: payload });
    document.getElementById('t').textContent = 'Login Google Berhasil!';
    document.getElementById('s').innerHTML = 'Silakan tutup tab ini dan kembali ke <strong>$appTitle</strong>.';
  } catch (e) {
    document.getElementById('t').textContent = 'Gagal Mengirim Sesi';
    document.getElementById('s').textContent = String(e);
  }
})();</script></body></html>''';
