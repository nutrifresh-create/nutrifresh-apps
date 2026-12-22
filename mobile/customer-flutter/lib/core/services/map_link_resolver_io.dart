import 'dart:io';

/// Hasil parsing tautan Google Maps / koordinat GPS yang ditempel pelanggan.
class ResolvedMapLink {
  const ResolvedMapLink({
    this.lat,
    this.lng,
    this.placeName = '',
    this.fallbackQuery = '',
    this.error = '',
  });

  final double? lat;
  final double? lng;
  final String placeName;
  final String fallbackQuery;
  final String error;

  bool get hasCoords => lat != null && lng != null;
  bool get hasQuery => fallbackQuery.trim().isNotEmpty;
}

/// Parser murni & expander shortlink Google Maps (`maps.app.goo.gl` / `goo.gl/maps` /
/// `google.com/maps/...` / koordinat mentah `-7.717, 109.015`) — **Rp 0 tanpa server**.
class MapLinkResolver {
  MapLinkResolver._();

  static final RegExp _urlRe = RegExp(
    r'https?://[^\s<>"]+',
    caseSensitive: false,
  );

  static final RegExp _shortGmapsRe = RegExp(
    r'https?://(maps\.app\.goo\.gl|goo\.gl/maps|g\.co/kgs|maps\.google\.com|www\.google\.[a-z.]+/maps)',
    caseSensitive: false,
  );

  /// Deteksi cepat apakah input terlihat seperti tautan Google Maps atau koordinat mentah.
  static bool looksLikeMapLinkOrCoords(String raw) {
    final s = raw.trim();
    if (s.isEmpty) return false;
    if (_shortGmapsRe.hasMatch(s)) return true;
    return tryParseCoordinatesOnly(s) != null;
  }

  /// Parse koordinat mentah, mis. `-7.71732, 109.01583` atau `-7.71732 109.01583`.
  static ({double lat, double lng})? tryParseCoordinatesOnly(String raw) {
    final clean = raw
        .trim()
        .replaceFirst(RegExp(r'^geo:', caseSensitive: false), '')
        .replaceAll(RegExp(r'[()]'), '');
    final m = RegExp(
      r'^(-?\d{1,2}\.\d{3,})\s*[,\s]\s*(-?\d{1,3}\.\d{3,})$',
    ).firstMatch(clean);
    if (m == null) return null;
    final lat = double.tryParse(m.group(1)!);
    final lng = double.tryParse(m.group(2)!);
    if (lat == null || lng == null) return null;
    if (lat.abs() > 90 || lng.abs() > 180) return null;
    return (lat: lat, lng: lng);
  }

  /// Ekstrak koordinat + nama tempat langsung dari URL Google Maps panjang (tanpa jaringan).
  static ResolvedMapLink parseGoogleMapsUrl(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      return const ResolvedMapLink(error: 'Tautan kosong.');
    }

    // 1. Cek koordinat mentah dulu
    final direct = tryParseCoordinatesOnly(trimmed);
    if (direct != null) {
      return ResolvedMapLink(lat: direct.lat, lng: direct.lng);
    }

    // Ambil URL pertama jika pengguna menempel pesan WhatsApp utuh berisi link
    final urlMatch = _urlRe.firstMatch(trimmed);
    final urlStr = urlMatch != null ? urlMatch.group(0)! : trimmed;

    // Unwrap consent.google.com/?continue=... jika ada
    final uri = Uri.tryParse(urlStr);
    if (uri != null &&
        uri.host.contains('consent.google') &&
        (uri.queryParameters['continue'] ?? '').isNotEmpty) {
      return parseGoogleMapsUrl(uri.queryParameters['continue']!);
    }

    // Nama tempat dari segmen `/place/<Nama+Tempat>/`
    String placeName = '';
    final placeM = RegExp(r'/maps/place/([^/@?#]+)').firstMatch(urlStr);
    if (placeM != null) {
      try {
        placeName = Uri.decodeComponent(placeM.group(1)!.replaceAll('+', ' '))
            .replaceAll(RegExp(r'\s+'), ' ')
            .trim();
      } catch (_) {
        placeName = placeM.group(1)!.replaceAll('+', ' ').trim();
      }
      // Jangan pakai koordinat mentah sebagai nama tempat
      if (tryParseCoordinatesOnly(placeName) != null) placeName = '';
    }

    // Prioritas 1: `!3d<lat>!4d<lng>` (koordinat pin persis di Google Maps!)
    final bangMatches = RegExp(r'!3d(-?\d+\.\d+)!4d(-?\d+\.\d+)').allMatches(urlStr).toList();
    if (bangMatches.isNotEmpty) {
      final last = bangMatches.last;
      final la = double.tryParse(last.group(1)!);
      final lo = double.tryParse(last.group(2)!);
      if (la != null && lo != null && la.abs() <= 90 && lo.abs() <= 180) {
        return ResolvedMapLink(lat: la, lng: lo, placeName: placeName);
      }
    }

    // Prioritas 2: query params `q=lat,lng`, `ll=lat,lng`, `query=lat,lng`, `destination=lat,lng`, `center=lat,lng`
    if (uri != null) {
      for (final k in const ['q', 'query', 'll', 'destination', 'center', 'sll']) {
        final v = (uri.queryParameters[k] ?? '').trim();
        if (v.isEmpty) continue;
        final c = tryParseCoordinatesOnly(v);
        if (c != null) {
          return ResolvedMapLink(
            lat: c.lat,
            lng: c.lng,
            placeName: placeName,
          );
        }
        // Cek pola `loc:-7.717,109.015` atau `Nama (-7.717, 109.015)`
        final embedded = RegExp(r'(-?\d{1,2}\.\d{4,})\s*,\s*(-?\d{1,3}\.\d{4,})').firstMatch(v);
        if (embedded != null) {
          final la = double.tryParse(embedded.group(1)!);
          final lo = double.tryParse(embedded.group(2)!);
          if (la != null && lo != null && la.abs() <= 90 && lo.abs() <= 180) {
            return ResolvedMapLink(lat: la, lng: lo, placeName: placeName);
          }
        }
      }
    }

    // Prioritas 3: `/@<lat>,<lng>,<zoom>z` (pusat kamera Google Maps)
    final atM = RegExp(r'@(-?\d+\.\d+),(-?\d+\.\d+)').firstMatch(urlStr);
    if (atM != null) {
      final la = double.tryParse(atM.group(1)!);
      final lo = double.tryParse(atM.group(2)!);
      if (la != null && lo != null && la.abs() <= 90 && lo.abs() <= 180) {
        return ResolvedMapLink(lat: la, lng: lo, placeName: placeName);
      }
    }

    // Prioritas 4: Bila hanya berisi nama query (`?q=Kantor+Bupati+Cilacap`), kembalikan agar dicari otomatis!
    if (uri != null) {
      final qText = (uri.queryParameters['q'] ?? uri.queryParameters['query'] ?? '')
          .replaceAll('+', ' ')
          .trim();
      if (qText.isNotEmpty) {
        return ResolvedMapLink(placeName: qText, fallbackQuery: qText);
      }
    }
    if (placeName.isNotEmpty) {
      return ResolvedMapLink(placeName: placeName, fallbackQuery: placeName);
    }

    return const ResolvedMapLink(
      error: 'Koordinat belum ditemukan di tautan tersebut.',
    );
  }

  /// Resolve tautan pendek (`https://maps.app.goo.gl/...` / `goo.gl/maps/...`)
  /// secara native lewat `HttpClient` redirect hops (Rp 0 tanpa server!).
  static Future<ResolvedMapLink> resolve(String rawInput) async {
    final trimmed = rawInput.trim();
    if (trimmed.isEmpty) {
      return const ResolvedMapLink(error: 'Tempel tautan Google Maps terlebih dahulu.');
    }

    // 1. Coba parse langsung tanpa jaringan
    final immediate = parseGoogleMapsUrl(trimmed);
    if (immediate.hasCoords) return immediate;

    final urlMatch = _urlRe.firstMatch(trimmed);
    if (urlMatch == null) {
      return const ResolvedMapLink(
        error: 'Format tidak dikenali. Salin link dari tombol "Bagikan" di Google Maps.',
      );
    }

    var currentUrl = urlMatch.group(0)!;
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 7)
      ..userAgent = 'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 Chrome/126.0 Mobile Safari/537.36';

    try {
      for (var hop = 0; hop < 6; hop++) {
        final uri = Uri.tryParse(currentUrl);
        if (uri == null) break;
        final req = await client.getUrl(uri);
        req.followRedirects = false;
        final resp = await req.close().timeout(const Duration(seconds: 7));
        final loc = resp.headers.value(HttpHeaders.locationHeader);
        await resp.drain<void>().catchError((_) {});

        if (loc != null && loc.isNotEmpty) {
          final resolvedUri = uri.resolve(loc);
          currentUrl = resolvedUri.toString();
          final parsed = parseGoogleMapsUrl(currentUrl);
          if (parsed.hasCoords) return parsed;
          if (resp.statusCode >= 300 && resp.statusCode < 400) {
            continue;
          }
        }
        break;
      }
    } catch (_) {
      // Abaikan error jaringan; lanjut cek hasil parsing terakhir.
    } finally {
      client.close(force: true);
    }

    final finalParsed = parseGoogleMapsUrl(currentUrl);
    if (finalParsed.hasCoords || finalParsed.hasQuery) return finalParsed;

    return const ResolvedMapLink(
      error:
          'Link Google Maps gagal dibuka. Pastikan internet aktif atau salin ulang link dari Google Maps.',
    );
  }
}
