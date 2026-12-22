/// Hasil parsing tautan Google Maps / koordinat GPS (implementasi Web tanpa `dart:io`).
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

  static bool looksLikeMapLinkOrCoords(String raw) {
    final s = raw.trim();
    if (s.isEmpty) return false;
    if (_shortGmapsRe.hasMatch(s)) return true;
    return tryParseCoordinatesOnly(s) != null;
  }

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

  static ResolvedMapLink parseGoogleMapsUrl(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      return const ResolvedMapLink(error: 'Tautan kosong.');
    }

    final direct = tryParseCoordinatesOnly(trimmed);
    if (direct != null) {
      return ResolvedMapLink(lat: direct.lat, lng: direct.lng);
    }

    final urlMatch = _urlRe.firstMatch(trimmed);
    final urlStr = urlMatch != null ? urlMatch.group(0)! : trimmed;
    final uri = Uri.tryParse(urlStr);
    if (uri != null &&
        uri.host.contains('consent.google') &&
        (uri.queryParameters['continue'] ?? '').isNotEmpty) {
      return parseGoogleMapsUrl(uri.queryParameters['continue']!);
    }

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
      if (tryParseCoordinatesOnly(placeName) != null) placeName = '';
    }

    final bangMatches =
        RegExp(r'!3d(-?\d+\.\d+)!4d(-?\d+\.\d+)').allMatches(urlStr).toList();
    if (bangMatches.isNotEmpty) {
      final last = bangMatches.last;
      final la = double.tryParse(last.group(1)!);
      final lo = double.tryParse(last.group(2)!);
      if (la != null && lo != null && la.abs() <= 90 && lo.abs() <= 180) {
        return ResolvedMapLink(lat: la, lng: lo, placeName: placeName);
      }
    }

    if (uri != null) {
      for (final k in const ['q', 'query', 'll', 'destination', 'center', 'sll']) {
        final v = (uri.queryParameters[k] ?? '').trim();
        if (v.isEmpty) continue;
        final c = tryParseCoordinatesOnly(v);
        if (c != null) {
          return ResolvedMapLink(lat: c.lat, lng: c.lng, placeName: placeName);
        }
        final embedded =
            RegExp(r'(-?\d{1,2}\.\d{4,})\s*,\s*(-?\d{1,3}\.\d{4,})').firstMatch(v);
        if (embedded != null) {
          final la = double.tryParse(embedded.group(1)!);
          final lo = double.tryParse(embedded.group(2)!);
          if (la != null && lo != null && la.abs() <= 90 && lo.abs() <= 180) {
            return ResolvedMapLink(lat: la, lng: lo, placeName: placeName);
          }
        }
      }
    }

    final atM = RegExp(r'@(-?\d+\.\d+),(-?\d+\.\d+)').firstMatch(urlStr);
    if (atM != null) {
      final la = double.tryParse(atM.group(1)!);
      final lo = double.tryParse(atM.group(2)!);
      if (la != null && lo != null && la.abs() <= 90 && lo.abs() <= 180) {
        return ResolvedMapLink(lat: la, lng: lo, placeName: placeName);
      }
    }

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
      error:
          'Di browser, tempel URL panjang Google Maps (yang ada koordinat @-7.7...) atau tempel angka koordinatnya langsung.',
    );
  }

  static Future<ResolvedMapLink> resolve(String rawInput) async {
    return parseGoogleMapsUrl(rawInput);
  }
}
