import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:ui_web' as ui_web;

import 'package:flutter/material.dart';
import 'package:web/web.dart' as web;

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/widgets/nf_fruit_loader.dart';

/// Hasil saran lokasi langsung dari Google Places SDK (identik dengan versi Android!).
class GooglePlacePrediction {
  const GooglePlacePrediction({
    required this.placeId,
    required this.text,
    this.distanceMeters = 0,
    this.lat,
    this.lng,
    this.shortName = '',
  });

  final String placeId;
  final String text;
  final double distanceMeters;
  final double? lat;
  final double? lng;
  final String shortName;

  String get distanceLabel {
    if (distanceMeters <= 0) return '';
    return distanceMeters < 1000
        ? '${distanceMeters.round()} m'
        : '${(distanceMeters / 1000).toStringAsFixed(1)} km';
  }
}

/// Hasil deteksi alamat/POI terdekat (radius 28 m) dari Google Maps JS SDK saat pin digeser.
class GooglePinResolveResult {
  const GooglePinResolveResult({
    this.name = '',
    this.address = '',
    this.isPoi = false,
  });

  final String name;
  final String address;
  final bool isPoi;

  bool get hasAny => name.isNotEmpty || address.isNotEmpty;
}

/// Informasi rute jalan raya (OSRM gratis unlimited) untuk peta Lacak Kurir Live.
class LiveRouteInfo {
  const LiveRouteInfo({
    required this.distanceMeters,
    required this.durationSeconds,
    this.isRoadRoute = true,
  });

  final double distanceMeters;
  final double durationSeconds;
  final bool isRoadRoute;
}

int _nfFrameCounter = 0;

void _postToIframe(
  web.HTMLIFrameElement? iframe,
  String frameId,
  Map<String, dynamic> msg,
) {
  final win = iframe?.contentWindow;
  if (win == null) return;
  try {
    final payload = jsonEncode({'__nfFrameId': frameId, ...msg});
    win.postMessage(payload.toJS, '*'.toJS);
  } catch (_) {}
}

/// Controller peta modern (OpenFreeMap Bright Vector / Google Maps) untuk Flutter Web / iOS Safari.
class NfGoogleMapController {
  web.HTMLIFrameElement? _iframe;
  String _frameId = '';
  bool _ready = false;
  String _engine = 'openfreemap';
  bool get isReady => _ready && _iframe != null;
  bool get isGoogleEngine => _ready && _engine == 'google';
  String get engine => _engine;

  int _seq = 0;
  final Map<int, Completer<List<GooglePlacePrediction>>> _pendingSearch = {};
  final Map<int, Completer<Map<String, dynamic>?>> _pendingPick = {};
  final Map<int, Completer<GooglePinResolveResult?>> _pendingResolve = {};

  void _attach(web.HTMLIFrameElement iframe, String frameId) {
    _iframe = iframe;
    _frameId = frameId;
  }

  void _markReady(String frameId, {String engine = 'openfreemap'}) {
    if (_frameId == frameId) {
      _ready = true;
      _engine = engine;
    }
  }

  void _setEngine(String frameId, String engine) {
    if (_frameId == frameId) _engine = engine;
  }

  void _detach(String frameId) {
    if (_frameId != frameId) return;
    for (final c in _pendingSearch.values) {
      if (!c.isCompleted) c.complete(const []);
    }
    _pendingSearch.clear();
    for (final c in _pendingPick.values) {
      if (!c.isCompleted) c.complete(null);
    }
    _pendingPick.clear();
    for (final c in _pendingResolve.values) {
      if (!c.isCompleted) c.complete(null);
    }
    _pendingResolve.clear();
    _iframe = null;
    _frameId = '';
    _ready = false;
    _engine = 'openfreemap';
  }

  void _completeSearch(int id, List<GooglePlacePrediction> hits) {
    final c = _pendingSearch.remove(id);
    if (c != null && !c.isCompleted) c.complete(hits);
  }

  void _completePick(int id, Map<String, dynamic>? data) {
    final c = _pendingPick.remove(id);
    if (c != null && !c.isCompleted) c.complete(data);
  }

  void _completeResolve(int id, GooglePinResolveResult? data) {
    final c = _pendingResolve.remove(id);
    if (c != null && !c.isCompleted) c.complete(data);
  }

  Future<List<GooglePlacePrediction>> searchPlaces(
    String query, {
    required double biasLat,
    required double biasLng,
  }) async {
    if (!isGoogleEngine || query.trim().length < 2) return const [];
    final id = ++_seq;
    final completer = Completer<List<GooglePlacePrediction>>();
    _pendingSearch[id] = completer;
    _postToIframe(_iframe, _frameId, {
      'cmd': 'searchPlaces',
      'reqId': id,
      'query': query.trim(),
      'biasLat': biasLat,
      'biasLng': biasLng,
    });
    return completer.future.timeout(
      const Duration(seconds: 6),
      onTimeout: () {
        _pendingSearch.remove(id);
        return const [];
      },
    );
  }

  Future<GooglePinResolveResult?> resolvePin(double lat, double lng) async {
    if (!isGoogleEngine) return null;
    final id = ++_seq;
    final completer = Completer<GooglePinResolveResult?>();
    _pendingResolve[id] = completer;
    _postToIframe(_iframe, _frameId, {
      'cmd': 'resolvePin',
      'reqId': id,
      'lat': lat,
      'lng': lng,
    });
    return completer.future.timeout(
      const Duration(seconds: 5),
      onTimeout: () {
        _pendingResolve.remove(id);
        return null;
      },
    );
  }

  Future<Map<String, dynamic>?> pickPlace(String placeId) async {
    if (!isGoogleEngine || placeId.trim().isEmpty) return null;
    final id = ++_seq;
    final completer = Completer<Map<String, dynamic>?>();
    _pendingPick[id] = completer;
    _postToIframe(_iframe, _frameId, {
      'cmd': 'pickPlace',
      'reqId': id,
      'placeId': placeId.trim(),
    });
    return completer.future.timeout(
      const Duration(seconds: 6),
      onTimeout: () {
        _pendingPick.remove(id);
        return null;
      },
    );
  }

  Future<void> moveTo(double lat, double lng, {double? zoom}) async {
    if (!isReady) return;
    _postToIframe(_iframe, _frameId, {
      'cmd': 'moveTo',
      'lat': lat,
      'lng': lng,
      if (zoom != null) 'zoom': zoom,
    });
  }

  Future<void> zoomBy(double delta) async {
    if (!isReady) return;
    _postToIframe(_iframe, _frameId, {'cmd': 'zoomBy', 'delta': delta});
  }

  Future<void> setStyle(String style) async {
    if (!isReady) return;
    _postToIframe(_iframe, _frameId, {'cmd': 'setStyle', 'style': style});
  }
}

/// Peta Modern Dual-Engine same-origin (`/nf-map-frame?mode=picker`) untuk Flutter Web & Safari iOS.
class NfGoogleMapView extends StatefulWidget {
  const NfGoogleMapView({
    super.key,
    required this.apiKey,
    required this.initialLat,
    required this.initialLng,
    this.mapStyle = 'grab_clean',
    required this.controller,
    required this.onCameraIdle,
    required this.onPoiDetected,
    this.onReady,
    this.onEngineChanged,
    required this.onAuthFailure,
  });

  final String apiKey;
  final double initialLat;
  final double initialLng;
  final String mapStyle;
  final NfGoogleMapController controller;
  final void Function(double lat, double lng) onCameraIdle;
  final void Function(String name, String address, double lat, double lng)
      onPoiDetected;
  final VoidCallback? onReady;
  final ValueChanged<String>? onEngineChanged;
  final VoidCallback onAuthFailure;

  @override
  State<NfGoogleMapView> createState() => _NfGoogleMapViewState();
}

class _NfGoogleMapViewState extends State<NfGoogleMapView> {
  late final String _frameId;
  late final String _viewType;
  late final web.HTMLIFrameElement _iframe;
  late final JSFunction _msgListener;
  bool _loaded = false;
  bool _failed = false;
  bool _initSent = false;

  @override
  void initState() {
    super.initState();
    _frameId = 'nf_picker_${++_nfFrameCounter}_${DateTime.now().millisecondsSinceEpoch}';
    _viewType = 'nf-gmap-picker-$_frameId';
    _iframe = web.HTMLIFrameElement()
      ..src = '/nf-map-frame?mode=picker&id=$_frameId'
      ..style.border = 'none'
      ..style.width = '100%'
      ..style.height = '100%'
      ..allow = 'geolocation';

    ui_web.platformViewRegistry.registerViewFactory(
      _viewType,
      (int _) => _iframe,
    );

    _msgListener = ((web.Event ev) {
      final me = ev as web.MessageEvent;
      final data = me.data;
      if (data == null || !data.isA<JSString>()) return;
      _handleRawMessage((data as JSString).toDart);
    }).toJS;
    web.window.addEventListener('message', _msgListener);
    _iframe.addEventListener('load', ((web.Event _) => _sendInit()).toJS);
    widget.controller._attach(_iframe, _frameId);
  }

  void _sendInit() {
    if (_initSent) return;
    _initSent = true;
    _postToIframe(_iframe, _frameId, {
      'cmd': 'init',
      'apiKey': widget.apiKey,
      'payload': {
        'lat': widget.initialLat,
        'lng': widget.initialLng,
        'style': widget.mapStyle,
      },
    });
  }

  @override
  void didUpdateWidget(covariant NfGoogleMapView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.mapStyle != widget.mapStyle) {
      widget.controller.setStyle(widget.mapStyle);
    }
  }

  @override
  void dispose() {
    web.window.removeEventListener('message', _msgListener);
    widget.controller._detach(_frameId);
    super.dispose();
  }

  void _triggerFallback() {
    if (_failed) return;
    _failed = true;
    widget.onAuthFailure();
  }

  void _handleRawMessage(String rawText) {
    try {
      final raw = jsonDecode(rawText);
      if (raw is! Map) return;
      if ('${raw['__nfFrameId'] ?? ''}' != _frameId) return;
      final type = '${raw['type'] ?? ''}';
      if (type == 'frame_ready') {
        _sendInit();
      } else if (type == 'engine') {
        final eng = '${raw['engine'] ?? 'openfreemap'}';
        widget.controller._setEngine(_frameId, eng);
        widget.onEngineChanged?.call(eng);
      } else if (type == 'ready') {
        final eng = '${raw['engine'] ?? widget.controller.engine}';
        widget.controller._markReady(_frameId, engine: eng);
        widget.onEngineChanged?.call(eng);
        if (!_loaded) widget.onReady?.call();
        if (mounted) setState(() => _loaded = true);
      } else if (type == 'idle') {
        final lat = (raw['lat'] as num?)?.toDouble();
        final lng = (raw['lng'] as num?)?.toDouble();
        if (lat != null && lng != null) {
          widget.onCameraIdle(lat, lng);
        }
      } else if (type == 'poi') {
        final name = '${raw['name'] ?? ''}'.trim();
        final addr = '${raw['address'] ?? ''}'.trim();
        final lat = (raw['lat'] as num?)?.toDouble();
        final lng = (raw['lng'] as num?)?.toDouble();
        if (lat != null && lng != null && (name.isNotEmpty || addr.isNotEmpty)) {
          widget.onPoiDetected(name, addr, lat, lng);
        }
      } else if (type == 'pinResolve') {
        final reqId = (raw['reqId'] as num?)?.toInt() ?? 0;
        final name = '${raw['name'] ?? ''}'.trim();
        final addr = '${raw['address'] ?? ''}'.trim();
        final isPoi = raw['isPoi'] == true;
        widget.controller._completeResolve(
          reqId,
          (name.isNotEmpty || addr.isNotEmpty)
              ? GooglePinResolveResult(name: name, address: addr, isPoi: isPoi)
              : null,
        );
      } else if (type == 'searchResults') {
        final reqId = (raw['reqId'] as num?)?.toInt() ?? 0;
        final list = <GooglePlacePrediction>[];
        if (raw['items'] is List) {
          for (final item in (raw['items'] as List).whereType<Map>()) {
            list.add(
              GooglePlacePrediction(
                placeId: '${item['placeId'] ?? ''}',
                text: '${item['text'] ?? ''}',
                shortName: '${item['shortName'] ?? ''}',
                distanceMeters: (item['distM'] as num?)?.toDouble() ?? 0,
                lat: (item['lat'] as num?)?.toDouble(),
                lng: (item['lng'] as num?)?.toDouble(),
              ),
            );
          }
        }
        widget.controller._completeSearch(reqId, list);
      } else if (type == 'pickResult') {
        final reqId = (raw['reqId'] as num?)?.toInt() ?? 0;
        final ok = raw['ok'] == true;
        widget.controller._completePick(
          reqId,
          ok ? Map<String, dynamic>.from(raw) : null,
        );
      } else if (type == 'error') {
        _triggerFallback();
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        HtmlElementView(viewType: _viewType),
        AnimatedSwitcher(
          duration: NfMotion.d(NfMotion.medium),
          child: _loaded
              ? const SizedBox.shrink(key: ValueKey('gmap_web_ready'))
              : const IgnorePointer(
                  key: ValueKey('gmap_web_loading'),
                  child: ColoredBox(
                    color: Color(0xFFF3F6F0),
                    child: Center(
                      child: NfFruitMorphLoader(
                        size: 38,
                        color: NfColors.forest,
                        label: 'Memuat Peta Modern...',
                      ),
                    ),
                  ),
                ),
        ),
      ],
    );
  }
}

/// Controller Lacak Kurir Live untuk Flutter Web / Safari iOS.
class NfGoogleLiveMapController {
  web.HTMLIFrameElement? _iframe;
  String _frameId = '';
  bool _ready = false;
  String _engine = 'openfreemap';
  bool get isReady => _ready && _iframe != null;
  bool get isGoogleEngine => _ready && _engine == 'google';

  void _attach(web.HTMLIFrameElement iframe, String frameId) {
    _iframe = iframe;
    _frameId = frameId;
  }

  void _markReady(String frameId, {String engine = 'openfreemap'}) {
    if (_frameId == frameId) {
      _ready = true;
      _engine = engine;
    }
  }

  void _setEngine(String frameId, String engine) {
    if (_frameId == frameId) _engine = engine;
  }

  void _detach(String frameId) {
    if (_frameId != frameId) return;
    _iframe = null;
    _frameId = '';
    _ready = false;
    _engine = 'openfreemap';
  }

  Future<void> setStyle(String style) async {
    if (!isReady) return;
    _postToIframe(_iframe, _frameId, {'cmd': 'setStyle', 'style': style});
  }

  Future<void> updateMarkers({
    required double storeLat,
    required double storeLng,
    double? customerLat,
    double? customerLng,
    double? courierLat,
    double? courierLng,
    String courierName = 'Kurir NutriFresh',
  }) async {
    if (!isReady) return;
    _postToIframe(_iframe, _frameId, {
      'cmd': 'liveUpdate',
      'payload': {
        'storeLat': storeLat,
        'storeLng': storeLng,
        'custLat': customerLat,
        'custLng': customerLng,
        'courLat': courierLat,
        'courLng': courierLng,
        'courierName': courierName,
      },
    });
  }

  Future<void> focusCourier() async {
    if (!isReady) return;
    _postToIframe(_iframe, _frameId, {'cmd': 'liveFocusCourier'});
  }

  Future<void> focusDestination() async {
    if (!isReady) return;
    _postToIframe(_iframe, _frameId, {'cmd': 'liveFocusDestination'});
  }

  Future<void> fitAll() async {
    if (!isReady) return;
    _postToIframe(_iframe, _frameId, {'cmd': 'liveFitAll'});
  }

  Future<void> zoomBy(double delta) async {
    if (!isReady) return;
    _postToIframe(_iframe, _frameId, {'cmd': 'zoomBy', 'delta': delta});
  }
}

/// Peta Lacak Kurir Live Dual-Engine same-origin (`/nf-map-frame?mode=live`) untuk Web & Safari iOS.
class NfGoogleLiveTrackingMap extends StatefulWidget {
  const NfGoogleLiveTrackingMap({
    super.key,
    required this.apiKey,
    required this.storeLat,
    required this.storeLng,
    this.customerLat,
    this.customerLng,
    this.courierLat,
    this.courierLng,
    this.courierName = 'Kurir NutriFresh',
    this.mapStyle = 'grab_clean',
    required this.controller,
    this.onRouteInfo,
    this.onReady,
    this.onEngineChanged,
    required this.onAuthFailure,
  });

  final String apiKey;
  final double storeLat;
  final double storeLng;
  final double? customerLat;
  final double? customerLng;
  final double? courierLat;
  final double? courierLng;
  final String courierName;
  final String mapStyle;
  final NfGoogleLiveMapController controller;
  final ValueChanged<LiveRouteInfo>? onRouteInfo;
  final VoidCallback? onReady;
  final ValueChanged<String>? onEngineChanged;
  final VoidCallback onAuthFailure;

  @override
  State<NfGoogleLiveTrackingMap> createState() =>
      _NfGoogleLiveTrackingMapState();
}

class _NfGoogleLiveTrackingMapState extends State<NfGoogleLiveTrackingMap> {
  late final String _frameId;
  late final String _viewType;
  late final web.HTMLIFrameElement _iframe;
  late final JSFunction _msgListener;
  bool _loaded = false;
  bool _failed = false;
  bool _initSent = false;

  @override
  void initState() {
    super.initState();
    _frameId = 'nf_live_${++_nfFrameCounter}_${DateTime.now().millisecondsSinceEpoch}';
    _viewType = 'nf-gmap-live-$_frameId';
    _iframe = web.HTMLIFrameElement()
      ..src = '/nf-map-frame?mode=live&id=$_frameId'
      ..style.border = 'none'
      ..style.width = '100%'
      ..style.height = '100%'
      ..allow = 'geolocation';

    ui_web.platformViewRegistry.registerViewFactory(
      _viewType,
      (int _) => _iframe,
    );

    _msgListener = ((web.Event ev) {
      final me = ev as web.MessageEvent;
      final data = me.data;
      if (data == null || !data.isA<JSString>()) return;
      _handleRawMessage((data as JSString).toDart);
    }).toJS;
    web.window.addEventListener('message', _msgListener);
    _iframe.addEventListener('load', ((web.Event _) => _sendInit()).toJS);
    widget.controller._attach(_iframe, _frameId);
  }

  void _sendInit() {
    if (_initSent) return;
    _initSent = true;
    _postToIframe(_iframe, _frameId, {
      'cmd': 'init',
      'apiKey': widget.apiKey,
      'payload': {
        'storeLat': widget.storeLat,
        'storeLng': widget.storeLng,
        'custLat': widget.customerLat,
        'custLng': widget.customerLng,
        'courLat': widget.courierLat,
        'courLng': widget.courierLng,
        'courierName': widget.courierName,
        'style': widget.mapStyle,
      },
    });
  }

  @override
  void didUpdateWidget(covariant NfGoogleLiveTrackingMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.mapStyle != widget.mapStyle) {
      widget.controller.setStyle(widget.mapStyle);
    }
    if (oldWidget.courierLat != widget.courierLat ||
        oldWidget.courierLng != widget.courierLng ||
        oldWidget.customerLat != widget.customerLat ||
        oldWidget.customerLng != widget.customerLng ||
        oldWidget.storeLat != widget.storeLat ||
        oldWidget.storeLng != widget.storeLng) {
      widget.controller.updateMarkers(
        storeLat: widget.storeLat,
        storeLng: widget.storeLng,
        customerLat: widget.customerLat,
        customerLng: widget.customerLng,
        courierLat: widget.courierLat,
        courierLng: widget.courierLng,
        courierName: widget.courierName,
      );
    }
  }

  @override
  void dispose() {
    web.window.removeEventListener('message', _msgListener);
    widget.controller._detach(_frameId);
    super.dispose();
  }

  void _triggerFallback() {
    if (_failed) return;
    _failed = true;
    widget.onAuthFailure();
  }

  void _handleRawMessage(String rawText) {
    try {
      final raw = jsonDecode(rawText);
      if (raw is! Map) return;
      if ('${raw['__nfFrameId'] ?? ''}' != _frameId) return;
      final type = '${raw['type'] ?? ''}';
      if (type == 'frame_ready') {
        _sendInit();
      } else if (type == 'engine') {
        final eng = '${raw['engine'] ?? 'openfreemap'}';
        widget.controller._setEngine(_frameId, eng);
        widget.onEngineChanged?.call(eng);
      } else if (type == 'ready') {
        final eng = '${raw['engine'] ?? 'openfreemap'}';
        widget.controller._markReady(_frameId, engine: eng);
        widget.onEngineChanged?.call(eng);
        if (!_loaded) widget.onReady?.call();
        if (mounted) setState(() => _loaded = true);
      } else if (type == 'routeInfo') {
        final dist = (raw['distanceM'] as num?)?.toDouble();
        final dur = (raw['durationSec'] as num?)?.toDouble();
        if (dist != null && dist > 0) {
          widget.onRouteInfo?.call(
            LiveRouteInfo(
              distanceMeters: dist,
              durationSeconds: dur ?? (dist / 280.0 * 60.0),
              isRoadRoute: raw['isRoadRoute'] == true,
            ),
          );
        }
      } else if (type == 'error') {
        _triggerFallback();
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        HtmlElementView(viewType: _viewType),
        AnimatedSwitcher(
          duration: NfMotion.d(NfMotion.medium),
          child: _loaded
              ? const SizedBox.shrink(key: ValueKey('glive_web_ready'))
              : const IgnorePointer(
                  key: ValueKey('glive_web_loading'),
                  child: ColoredBox(
                    color: Color(0xFFF3F6F0),
                    child: Center(
                      child: NfFruitMorphLoader(
                        size: 38,
                        color: NfColors.forest,
                        label: 'Memuat Peta Kurir...',
                      ),
                    ),
                  ),
                ),
        ),
      ],
    );
  }
}
