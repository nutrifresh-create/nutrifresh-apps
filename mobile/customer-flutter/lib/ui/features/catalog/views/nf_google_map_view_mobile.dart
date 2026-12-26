import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/widgets/nf_fruit_loader.dart';

/// Hasil saran lokasi langsung dari Google Places SDK (saat engine Google aktif).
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

/// Controller ringan untuk menggerakkan peta modern (OpenFreeMap Bright Vector / Google Maps)
/// di dalam WebView Android/iOS.
class NfGoogleMapController {
  WebViewController? _web;
  bool _ready = false;
  String _engine = 'openfreemap'; // 'google' | 'openfreemap'
  bool get isReady => _ready && _web != null;
  bool get isGoogleEngine => _ready && _engine == 'google';
  String get engine => _engine;

  int _seq = 0;
  final Map<int, Completer<List<GooglePlacePrediction>>> _pendingSearch = {};
  final Map<int, Completer<Map<String, dynamic>?>> _pendingPick = {};
  final Map<int, Completer<GooglePinResolveResult?>> _pendingResolve = {};

  void _attach(WebViewController controller) {
    _web = controller;
  }

  void _markReady(WebViewController controller, {String engine = 'openfreemap'}) {
    if (_web == controller) {
      _ready = true;
      _engine = engine;
    }
  }

  void _setEngine(WebViewController controller, String engine) {
    if (_web == controller) {
      _engine = engine;
    }
  }

  void _detach(WebViewController controller) {
    if (_web != controller) return;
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
    _web = null;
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

  /// Pencarian saran alamat real-time lewat Google Places JS (aktif bila engine == 'google').
  Future<List<GooglePlacePrediction>> searchPlaces(
    String query, {
    required double biasLat,
    required double biasLng,
  }) async {
    if (!isGoogleEngine || query.trim().length < 2) return const [];
    final id = ++_seq;
    final completer = Completer<List<GooglePlacePrediction>>();
    _pendingSearch[id] = completer;
    final safeQ = jsonEncode(query.trim());
    try {
      await _web!.runJavaScript(
        'window.__nfSearchPlaces && window.__nfSearchPlaces($id, $safeQ, $biasLat, $biasLng);',
      );
      return await completer.future.timeout(
        const Duration(seconds: 6),
        onTimeout: () {
          _pendingSearch.remove(id);
          return const [];
        },
      );
    } catch (_) {
      _pendingSearch.remove(id);
      return const [];
    }
  }

  /// Deteksi tempat/toko terdaftar (radius 28 m) + alamat jalan bersih lewat Google Places/Geocoder JS.
  Future<GooglePinResolveResult?> resolvePin(double lat, double lng) async {
    if (!isGoogleEngine) return null;
    final id = ++_seq;
    final completer = Completer<GooglePinResolveResult?>();
    _pendingResolve[id] = completer;
    try {
      await _web!.runJavaScript(
        'window.__nfResolvePin && window.__nfResolvePin($id, $lat, $lng);',
      );
      return await completer.future.timeout(
        const Duration(seconds: 5),
        onTimeout: () {
          _pendingResolve.remove(id);
          return null;
        },
      );
    } catch (_) {
      _pendingResolve.remove(id);
      return null;
    }
  }

  Future<Map<String, dynamic>?> pickPlace(String placeId) async {
    if (!isGoogleEngine || placeId.trim().isEmpty) return null;
    final id = ++_seq;
    final completer = Completer<Map<String, dynamic>?>();
    _pendingPick[id] = completer;
    final safeId = jsonEncode(placeId.trim());
    try {
      await _web!.runJavaScript(
        'window.__nfPickPlace && window.__nfPickPlace($id, $safeId);',
      );
      return await completer.future.timeout(
        const Duration(seconds: 6),
        onTimeout: () {
          _pendingPick.remove(id);
          return null;
        },
      );
    } catch (_) {
      _pendingPick.remove(id);
      return null;
    }
  }

  Future<void> moveTo(double lat, double lng, {double? zoom}) async {
    if (!isReady) return;
    try {
      final zArg = zoom != null ? '$zoom' : 'null';
      await _web!.runJavaScript(
        'window.__nfMoveTo && window.__nfMoveTo($lat, $lng, $zArg);',
      );
    } catch (_) {}
  }

  Future<void> zoomBy(double delta) async {
    if (!isReady) return;
    try {
      await _web!.runJavaScript(
        'window.__nfZoomBy && window.__nfZoomBy($delta);',
      );
    } catch (_) {}
  }

  Future<void> setStyle(String style) async {
    if (!isReady) return;
    try {
      final safe = jsonEncode(style);
      await _web!.runJavaScript(
        'window.__nfSetStyle && window.__nfSetStyle($safe);',
      );
    } catch (_) {}
  }
}

/// Peta Modern Dual-Engine (Rp 0 **OpenFreeMap Bright Vector 60 FPS** via MapLibre GL JS 4.7.1,
/// atau **Google Maps JS** jika `apiKey` aktif & valid — otomatis beralih mulus ke OpenFreeMap
/// jika Google billing belum aktif tanpa watermark maupun error!).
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
  late final WebViewController _webCtrl;
  bool _loaded = false;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _webCtrl = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(const Color(0xFFF3F6F0))
      ..addJavaScriptChannel(
        'NfMapBridge',
        onMessageReceived: _handleJsMessage,
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          onWebResourceError: (err) {
            if (!mounted || _loaded) return;
            if (err.isForMainFrame == true) {
              _triggerFallback();
            }
          },
        ),
      )
      ..loadHtmlString(
        _buildHtml(
          apiKey: widget.apiKey,
          lat: widget.initialLat,
          lng: widget.initialLng,
          style: widget.mapStyle,
        ),
        baseUrl: 'https://nutrifresh.my.id/',
      );
    widget.controller._attach(_webCtrl);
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
    widget.controller._detach(_webCtrl);
    super.dispose();
  }

  void _triggerFallback() {
    if (_failed) return;
    _failed = true;
    widget.onAuthFailure();
  }

  void _handleJsMessage(JavaScriptMessage msg) {
    try {
      final raw = jsonDecode(msg.message);
      if (raw is! Map) return;
      final type = '${raw['type'] ?? ''}';
      if (type == 'engine') {
        final eng = '${raw['engine'] ?? 'openfreemap'}';
        widget.controller._setEngine(_webCtrl, eng);
        widget.onEngineChanged?.call(eng);
      } else if (type == 'ready') {
        final eng = '${raw['engine'] ?? widget.controller.engine}';
        widget.controller._markReady(_webCtrl, engine: eng);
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

  static String _buildHtml({
    required String apiKey,
    required double lat,
    required double lng,
    required String style,
  }) {
    final cleanKey = apiKey.trim();
    final encodedKey = Uri.encodeQueryComponent(cleanKey);
    final initialStyle = jsonEncode(style);
    final hasKeyJs = cleanKey.isNotEmpty ? 'true' : 'false';
    return '''
<!doctype html>
<html lang="id">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1,user-scalable=no">
<style>
  html,body,#map{margin:0;padding:0;width:100%;height:100%;overflow:hidden;background:#f3f6f0;font-family:-apple-system,BlinkMacSystemFont,'Segoe UI',Roboto,sans-serif;}
  .gm-style-cc{opacity:.65;}
  #ofm-attr{position:fixed;top:10px;right:10px;z-index:20;background:rgba(255,255,255,0.82);backdrop-filter:blur(6px);color:#475569;font-size:9px;font-weight:700;padding:3px 7px;border-radius:99px;pointer-events:none;display:none;box-shadow:0 1px 4px rgba(0,0,0,0.08);}
</style>
</head>
<body>
<div id="map"></div>
<div id="ofm-attr">© OpenFreeMap • OSM</div>
<script>
  var INIT_LAT = $lat;
  var INIT_LNG = $lng;
  var HAS_GKEY = $hasKeyJs;
  var GKEY_ENC = '$encodedKey';
  var INIT_STYLE = $initialStyle;
  var engine = 'none';
  var gmap = null;
  var mlMap = null;
  var places = null;
  var geocoder = null;
  var skipIdleOnce = false;
  var ofmBooted = false;
  var readyPosted = false;

  function post(obj){
    try{ window.NfMapBridge.postMessage(JSON.stringify(obj)); }catch(_){}
  }

  function getStyles(){
    return [
      {featureType:'landscape.natural',elementType:'geometry.fill',stylers:[{color:'#f5f7f5'}]},
      {featureType:'landscape.man_made',elementType:'geometry.fill',stylers:[{color:'#eef1ef'}]},
      {featureType:'landscape.man_made',elementType:'geometry.stroke',stylers:[{color:'#e3e7e5'}]},
      {elementType:'labels.text.fill',stylers:[{color:'#334155'}]},
      {elementType:'labels.text.stroke',stylers:[{color:'#ffffff'},{weight:3}]},
      {featureType:'poi.park',elementType:'geometry.fill',stylers:[{color:'#dff2e2'}]},
      {featureType:'poi.park',elementType:'labels.text.fill',stylers:[{color:'#15803d'}]},
      {featureType:'poi.medical',stylers:[{visibility:'on'}]},
      {featureType:'poi.business',stylers:[{visibility:'on'}]},
      {featureType:'poi.school',stylers:[{visibility:'on'}]},
      {featureType:'poi.place_of_worship',stylers:[{visibility:'on'}]},
      {featureType:'poi.government',stylers:[{visibility:'on'}]},
      {featureType:'poi.attraction',stylers:[{visibility:'off'}]},
      {featureType:'transit',stylers:[{visibility:'off'}]},
      {featureType:'road.local',elementType:'geometry.fill',stylers:[{color:'#ffffff'}]},
      {featureType:'road.local',elementType:'geometry.stroke',stylers:[{color:'#e2e8f0'}]},
      {featureType:'road.arterial',elementType:'geometry.fill',stylers:[{color:'#f1f5f9'}]},
      {featureType:'road.arterial',elementType:'geometry.stroke',stylers:[{color:'#cbd5e1'}]},
      {featureType:'road.highway',elementType:'geometry.fill',stylers:[{color:'#e6edf3'}]},
      {featureType:'road.highway',elementType:'geometry.stroke',stylers:[{color:'#cbd5e1'}]},
      {featureType:'road.highway',elementType:'labels.icon',stylers:[{visibility:'off'}]},
      {featureType:'water',elementType:'geometry.fill',stylers:[{color:'#cae5fb'}]},
      {featureType:'water',elementType:'labels.text.fill',stylers:[{color:'#0284c7'}]}
    ];
  }

  // ==================== OPENFREEMAP BRIGHT VECTOR (RP 0, 60 FPS) ====================
  function bootOpenFreeMap(){
    if(ofmBooted) return;
    ofmBooted = true;
    engine = 'openfreemap';
    gmap = null;
    post({type:'engine', engine:'openfreemap'});
    var el = document.getElementById('map');
    if(el) el.innerHTML = '';

    var link = document.createElement('link');
    link.rel = 'stylesheet';
    link.href = 'https://unpkg.com/maplibre-gl@4.7.1/dist/maplibre-gl.css';
    document.head.appendChild(link);

    function startMapLibre(){
      try{
        if(!window.maplibregl || (typeof maplibregl.supported === 'function' && !maplibregl.supported())){
          post({type:'error', reason:'nowebgl'});
          return;
        }
        mlMap = new maplibregl.Map({
          container: 'map',
          style: 'https://tiles.openfreemap.org/styles/bright',
          center: [INIT_LNG, INIT_LAT],
          zoom: 15.8,
          maxZoom: 19.5,
          minZoom: 5,
          pitchWithRotate: false,
          dragRotate: false,
          attributionControl: false
        });
        mlMap.touchZoomRotate.disableRotation();
        mlMap.on('load', function(){
          var attr = document.getElementById('ofm-attr');
          if(attr) attr.style.display = 'block';
          if(!readyPosted){
            readyPosted = true;
            post({type:'ready', engine:'openfreemap'});
          }
        });
        mlMap.on('moveend', function(){
          if(skipIdleOnce){ skipIdleOnce = false; return; }
          var c = mlMap.getCenter();
          if(!c) return;
          post({type:'idle', lat: c.lat, lng: c.lng});
        });
        mlMap.on('error', function(ev){
          if(!readyPosted && ev && ev.error && String(ev.error).toLowerCase().indexOf('style') >= 0){
            post({type:'error', reason:'ofm_style'});
          }
        });
        setTimeout(function(){
          if(!readyPosted){
            if(mlMap && mlMap.loaded && mlMap.loaded()){
              readyPosted = true;
              post({type:'ready', engine:'openfreemap'});
            } else {
              post({type:'error', reason:'ofm_timeout'});
            }
          }
        }, 11000);
      }catch(_){
        post({type:'error', reason:'ofm_init'});
      }
    }

    var s = document.createElement('script');
    s.src = 'https://unpkg.com/maplibre-gl@4.7.1/dist/maplibre-gl.js';
    s.onload = startMapLibre;
    s.onerror = function(){
      var s2 = document.createElement('script');
      s2.src = 'https://cdn.jsdelivr.net/npm/maplibre-gl@4.7.1/dist/maplibre-gl.js';
      s2.onload = startMapLibre;
      s2.onerror = function(){ post({type:'error', reason:'ml_cdn'}); };
      document.head.appendChild(s2);
    };
    document.head.appendChild(s);
  }

  // Jika Google Maps auth/billing gagal -> langsung pindah mulus ke OpenFreeMap Vector (tanpa watermark!)
  window.gm_authFailure = function(){
    bootOpenFreeMap();
  };

  window.__nfInitMap = function(){
    if(ofmBooted) return;
    try{
      engine = 'google';
      gmap = new google.maps.Map(document.getElementById('map'), {
        center: {lat: INIT_LAT, lng: INIT_LNG},
        zoom: 16,
        disableDefaultUI: true,
        gestureHandling: 'greedy',
        clickableIcons: true,
        mapTypeId: INIT_STYLE==='satelit' ? 'hybrid' : 'roadmap',
        styles: getStyles()
      });
      places = new google.maps.places.PlacesService(gmap);
      geocoder = new google.maps.Geocoder();
      gmap.addListener('idle', function(){
        if(skipIdleOnce){ skipIdleOnce = false; return; }
        var c = gmap.getCenter();
        if(!c) return;
        post({type:'idle', lat: c.lat(), lng: c.lng()});
      });
      gmap.addListener('click', function(ev){
        if(!ev || !ev.placeId || !places) return;
        if(typeof ev.stop === 'function') ev.stop();
        places.getDetails({
          placeId: ev.placeId,
          fields: ['name','formatted_address','geometry']
        }, function(place, status){
          if(status !== 'OK' || !place) return;
          var loc = place.geometry && place.geometry.location;
          var la = loc ? loc.lat() : (ev.latLng ? ev.latLng.lat() : INIT_LAT);
          var lo = loc ? loc.lng() : (ev.latLng ? ev.latLng.lng() : INIT_LNG);
          var addr = String(place.formatted_address || '').replace(/,\\s*Indonesia\$/i,'').trim();
          skipIdleOnce = true;
          gmap.panTo({lat: la, lng: lo});
          post({type:'poi', name: place.name || '', address: addr, lat: la, lng: lo});
        });
      });
      readyPosted = true;
      post({type:'ready', engine:'google'});
    }catch(_){
      bootOpenFreeMap();
    }
  };

  window.__nfMoveTo = function(la, lo, z){
    INIT_LAT = la; INIT_LNG = lo;
    if(engine === 'openfreemap' && mlMap){
      skipIdleOnce = true;
      var opts = { center: [lo, la], duration: 420 };
      if(typeof z === 'number' && !isNaN(z)) opts.zoom = Math.min(19.5, Math.max(5, z));
      mlMap.easeTo(opts);
      return;
    }
    if(gmap){
      skipIdleOnce = true;
      gmap.setCenter({lat: la, lng: lo});
      if(typeof z === 'number' && !isNaN(z)) gmap.setZoom(z);
    }
  };

  window.__nfZoomBy = function(d){
    if(engine === 'openfreemap' && mlMap){
      var mz = (mlMap.getZoom() || 15.8) + d;
      mlMap.zoomTo(Math.max(5, Math.min(19.5, mz)), { duration: 240 });
      return;
    }
    if(gmap){
      var z = (gmap.getZoom() || 16) + d;
      gmap.setZoom(Math.max(5, Math.min(20, z)));
    }
  };

  window.__nfSetStyle = function(name){
    if(gmap){
      gmap.setOptions({
        mapTypeId: name==='satelit' ? 'hybrid' : 'roadmap',
        styles: getStyles()
      });
    }
  };

  window.__nfResolvePin = async function(reqId, la, lo){
    try{
      if(engine !== 'google'){ post({type:'pinResolve', reqId:reqId, name:'', address:'', isPoi:false}); return; }
      var g = window.google && window.google.maps;
      if(!g){ post({type:'pinResolve', reqId:reqId, name:'', address:'', isPoi:false}); return; }
      var poiName = '', poiAddr = '';
      try{
        var placesLib = g.importLibrary ? await g.importLibrary('places').catch(function(){ return g.places; }) : g.places;
        if(placesLib && placesLib.Place && placesLib.Place.searchNearby){
          var near = await placesLib.Place.searchNearby({
            fields: ['displayName','formattedAddress'],
            locationRestriction: { center: {lat: la, lng: lo}, radius: 28 },
            maxResultCount: 1,
            language: 'id'
          });
          var first = near && near.places && near.places[0];
          if(first){
            poiName = String((first.displayName && (first.displayName.text || first.displayName)) || '').trim();
            poiAddr = String(first.formattedAddress || '').replace(/,\\s*Indonesia\$/i,'').trim();
          }
        }
      }catch(_){}
      if(poiName || poiAddr){
        var combined = poiName && poiAddr && !poiAddr.toLowerCase().startsWith(poiName.toLowerCase())
          ? (poiName + ', ' + poiAddr) : (poiAddr || poiName);
        post({type:'pinResolve', reqId:reqId, name:poiName, address:combined, isPoi:true});
        return;
      }
      if(geocoder){
        geocoder.geocode({location: {lat: la, lng: lo}}, function(results, status){
          if(status === 'OK' && Array.isArray(results) && results.length > 0){
            var fmt = String(results[0].formatted_address || '').replace(/,\\s*Indonesia\$/i,'').trim();
            post({type:'pinResolve', reqId:reqId, name:'', address:fmt, isPoi:false});
          } else {
            post({type:'pinResolve', reqId:reqId, name:'', address:'', isPoi:false});
          }
        });
        return;
      }
      post({type:'pinResolve', reqId:reqId, name:'', address:'', isPoi:false});
    }catch(_){
      post({type:'pinResolve', reqId:reqId, name:'', address:'', isPoi:false});
    }
  };

  var __acToken = null;
  var __predMap = {};
  window.__nfSearchPlaces = async function(reqId, q, bLat, bLng){
    try{
      if(engine !== 'google'){ post({type:'searchResults', reqId:reqId, items:[]}); return; }
      var g = window.google && window.google.maps;
      if(!g){ post({type:'searchResults', reqId:reqId, items:[]}); return; }
      var placesLib = g.importLibrary ? await g.importLibrary('places').catch(function(){ return g.places; }) : g.places;
      if(placesLib && placesLib.AutocompleteSuggestion && placesLib.AutocompleteSuggestion.fetchAutocompleteSuggestions){
        try{
          if(!__acToken && placesLib.AutocompleteSessionToken){
            __acToken = new placesLib.AutocompleteSessionToken();
          }
          var req = {
            input: q,
            includedRegionCodes: ['id'],
            origin: {lat: bLat, lng: bLng},
            locationBias: {center: {lat: bLat, lng: bLng}, radius: 30000}
          };
          if(__acToken) req.sessionToken = __acToken;
          var res = await placesLib.AutocompleteSuggestion.fetchAutocompleteSuggestions(req);
          var preds = (res && res.suggestions || []).filter(function(s){ return s && s.placePrediction; }).slice(0, 6);
          if(preds.length > 0){
            __predMap = {};
            var items = preds.map(function(s, i){
              var pp = s.placePrediction;
              var pid = String(pp.placeId || ('ac_' + reqId + '_' + i));
              __predMap[pid] = pp;
              var txt = String((pp.text && (pp.text.toString ? pp.text.toString() : pp.text.text)) || '');
              return { placeId: pid, text: txt, shortName: txt.split(',')[0] || '', distM: Number(pp.distanceMeters) || 0 };
            });
            post({type:'searchResults', reqId:reqId, items:items});
            return;
          }
        }catch(_){}
      }
      post({type:'searchResults', reqId:reqId, items:[]});
    }catch(_){
      post({type:'searchResults', reqId:reqId, items:[]});
    }
  };

  window.__nfPickPlace = async function(reqId, placeId){
    try{
      if(engine !== 'google'){ post({type:'pickResult', reqId:reqId, ok:false}); return; }
      var pp = __predMap[placeId];
      if(pp && typeof pp.toPlace === 'function'){
        var pl = pp.toPlace();
        await pl.fetchFields({fields:['displayName','formattedAddress','location']});
        __acToken = null;
        var la = pl.location && (typeof pl.location.lat === 'function' ? pl.location.lat() : Number(pl.location.lat));
        var lo = pl.location && (typeof pl.location.lng === 'function' ? pl.location.lng() : Number(pl.location.lng));
        var disp = String((pl.displayName && (pl.displayName.text || pl.displayName)) || '').trim();
        var fa = String(pl.formattedAddress || '').replace(/,\\s*Indonesia\$/i,'').trim();
        var full = [disp, fa].filter(Boolean).join(' — ');
        post({type:'pickResult', reqId:reqId, ok:true, lat:la, lng:lo, name:disp, address:full || fa});
        return;
      }
      post({type:'pickResult', reqId:reqId, ok:false});
    }catch(_){
      post({type:'pickResult', reqId:reqId, ok:false});
    }
  };

  if(HAS_GKEY && GKEY_ENC){
    var gs = document.createElement('script');
    gs.async = true;
    gs.defer = true;
    gs.src = 'https://maps.googleapis.com/maps/api/js?key=' + GKEY_ENC + '&libraries=places&language=id&region=ID&callback=__nfInitMap';
    gs.onerror = function(){ bootOpenFreeMap(); };
    document.head.appendChild(gs);
    setTimeout(function(){ if(!gmap && !ofmBooted) bootOpenFreeMap(); }, 6500);
  } else {
    bootOpenFreeMap();
  }
</script>
</body>
</html>
''';
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        WebViewWidget(
          controller: _webCtrl,
          gestureRecognizers: {
            Factory<OneSequenceGestureRecognizer>(
              () => EagerGestureRecognizer(),
            ),
          },
        ),
        AnimatedSwitcher(
          duration: NfMotion.d(NfMotion.medium),
          child: _loaded
              ? const SizedBox.shrink(key: ValueKey('gmap_ready'))
              : const IgnorePointer(
                  key: ValueKey('gmap_loading'),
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

/// Controller untuk peta Lacak Kurir Live (OpenFreeMap Bright Vector / Google Maps + rute jalan OSRM).
class NfGoogleLiveMapController {
  WebViewController? _web;
  bool _ready = false;
  String _engine = 'openfreemap';
  bool get isReady => _ready && _web != null;
  bool get isGoogleEngine => _ready && _engine == 'google';

  void _attach(WebViewController controller) => _web = controller;
  void _markReady(WebViewController controller, {String engine = 'openfreemap'}) {
    if (_web == controller) {
      _ready = true;
      _engine = engine;
    }
  }

  void _setEngine(WebViewController controller, String engine) {
    if (_web == controller) _engine = engine;
  }

  void _detach(WebViewController controller) {
    if (_web != controller) return;
    _web = null;
    _ready = false;
    _engine = 'openfreemap';
  }

  Future<void> setStyle(String style) async {
    if (!isReady) return;
    try {
      await _web!.runJavaScript(
        'window.__nfLiveSetStyle && window.__nfLiveSetStyle(${jsonEncode(style)});',
      );
    } catch (_) {}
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
    try {
      final payload = jsonEncode({
        'storeLat': storeLat,
        'storeLng': storeLng,
        'custLat': customerLat,
        'custLng': customerLng,
        'courLat': courierLat,
        'courLng': courierLng,
        'courierName': courierName,
      });
      await _web!.runJavaScript(
        'window.__nfLiveUpdate && window.__nfLiveUpdate($payload);',
      );
    } catch (_) {}
  }

  Future<void> focusCourier() async {
    if (!isReady) return;
    try {
      await _web!.runJavaScript(
        'window.__nfLiveFocusCourier && window.__nfLiveFocusCourier();',
      );
    } catch (_) {}
  }

  Future<void> focusDestination() async {
    if (!isReady) return;
    try {
      await _web!.runJavaScript(
        'window.__nfLiveFocusDestination && window.__nfLiveFocusDestination();',
      );
    } catch (_) {}
  }

  Future<void> fitAll() async {
    if (!isReady) return;
    try {
      await _web!.runJavaScript(
        'window.__nfLiveFitAll && window.__nfLiveFitAll();',
      );
    } catch (_) {}
  }

  Future<void> zoomBy(double delta) async {
    if (!isReady) return;
    try {
      await _web!.runJavaScript(
        'window.__nfLiveZoomBy && window.__nfLiveZoomBy($delta);',
      );
    } catch (_) {}
  }
}

/// Peta Lacak Posisi Kurir Live Dual-Engine (**OpenFreeMap Bright Vector 60 FPS** Rp 0 / **Google Maps**)
/// dengan rute jalan raya OSRM gratis unlimited & anti-lompat kamera saat pelanggan zoom/geser!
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
  late final WebViewController _webCtrl;
  bool _loaded = false;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _webCtrl = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(const Color(0xFFF3F6F0))
      ..addJavaScriptChannel(
        'NfLiveBridge',
        onMessageReceived: _handleJsMessage,
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          onWebResourceError: (err) {
            if (!mounted || _loaded) return;
            if (err.isForMainFrame == true) {
              _triggerFallback();
            }
          },
        ),
      )
      ..loadHtmlString(
        _buildLiveHtml(
          apiKey: widget.apiKey,
          storeLat: widget.storeLat,
          storeLng: widget.storeLng,
          custLat: widget.customerLat,
          custLng: widget.customerLng,
          courLat: widget.courierLat,
          courLng: widget.courierLng,
          courierName: widget.courierName,
          style: widget.mapStyle,
        ),
        baseUrl: 'https://nutrifresh.my.id/',
      );
    widget.controller._attach(_webCtrl);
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
    widget.controller._detach(_webCtrl);
    super.dispose();
  }

  void _triggerFallback() {
    if (_failed) return;
    _failed = true;
    widget.onAuthFailure();
  }

  void _handleJsMessage(JavaScriptMessage msg) {
    try {
      final raw = jsonDecode(msg.message);
      if (raw is! Map) return;
      final type = '${raw['type'] ?? ''}';
      if (type == 'engine') {
        final eng = '${raw['engine'] ?? 'openfreemap'}';
        widget.controller._setEngine(_webCtrl, eng);
        widget.onEngineChanged?.call(eng);
      } else if (type == 'ready') {
        final eng = '${raw['engine'] ?? 'openfreemap'}';
        widget.controller._markReady(_webCtrl, engine: eng);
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

  static String _buildLiveHtml({
    required String apiKey,
    required double storeLat,
    required double storeLng,
    double? custLat,
    double? custLng,
    double? courLat,
    double? courLng,
    required String courierName,
    required String style,
  }) {
    final cleanKey = apiKey.trim();
    final encodedKey = Uri.encodeQueryComponent(cleanKey);
    final hasKeyJs = cleanKey.isNotEmpty ? 'true' : 'false';
    final initPayload = jsonEncode({
      'storeLat': storeLat,
      'storeLng': storeLng,
      'custLat': custLat,
      'custLng': custLng,
      'courLat': courLat,
      'courLng': courLng,
      'courierName': courierName,
      'style': style,
    }).replaceAll('<', r'\u003c');
    return '''
<!doctype html>
<html lang="id">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1,user-scalable=no">
<style>
  html,body,#map{margin:0;padding:0;width:100%;height:100%;overflow:hidden;background:#f3f6f0;font-family:-apple-system,BlinkMacSystemFont,'Segoe UI',Roboto,sans-serif;}
  .gm-style-cc{opacity:.65;}
  #ofm-attr{position:fixed;top:10px;right:10px;z-index:20;background:rgba(255,255,255,0.82);backdrop-filter:blur(6px);color:#475569;font-size:9px;font-weight:700;padding:3px 7px;border-radius:99px;pointer-events:none;display:none;}
  .nf-pin{display:flex;align-items:center;justify-content:center;border-radius:999px;border:3px solid #fff;box-shadow:0 4px 12px rgba(0,0,0,0.28);user-select:none;}
  .nf-cour-wrap{position:relative;width:44px;height:44px;display:flex;align-items:center;justify-content:center;}
  .nf-cour-pulse{position:absolute;inset:-10px;border-radius:999px;background:rgba(2,132,199,0.22);border:1.5px solid rgba(2,132,199,0.5);animation:nfPulse 2s ease-out infinite;}
  @keyframes nfPulse{0%{transform:scale(0.75);opacity:0.95;}100%{transform:scale(1.45);opacity:0;}}
</style>
</head>
<body>
<div id="map"></div>
<div id="ofm-attr">© OpenFreeMap • OSM</div>
<script>
  var INIT = $initPayload;
  var HAS_GKEY = $hasKeyJs;
  var GKEY_ENC = '$encodedKey';
  var engine = 'none';
  var ofmBooted = false;
  var readyPosted = false;

  function post(obj){
    try{ window.NfLiveBridge.postMessage(JSON.stringify(obj)); }catch(_){}
  }

  function haversineM(a, b){
    var R = 6371000;
    var dLat = (b.lat - a.lat) * Math.PI / 180;
    var dLng = (b.lng - a.lng) * Math.PI / 180;
    var x = Math.sin(dLat/2)*Math.sin(dLat/2) +
      Math.cos(a.lat*Math.PI/180)*Math.cos(b.lat*Math.PI/180)*Math.sin(dLng/2)*Math.sin(dLng/2);
    return R * 2 * Math.atan2(Math.sqrt(x), Math.sqrt(1 - x));
  }

  // Shared state
  var map = null; // Google Maps instance
  var mlMap = null; // MapLibre GL instance
  var mlLoaded = false;
  var storeMarker = null, custMarker = null, courMarker = null, courHalo = null;
  var mlStore = null, mlCust = null, mlCour = null;
  var routeCasing = null, routeLine = null, fallbackDashLine = null;
  var currentRoadPts = [];
  var animFrame = null;
  var lastCourPos = null;
  var didFitOnce = false;
  var userInteracted = false;
  var lastRouteOrig = null, lastRouteDest = null, lastRouteAt = 0, routeSeq = 0;

  function makeDomPin(bg, emoji, size, withPulse){
    if(withPulse){
      var wrap = document.createElement('div');
      wrap.className = 'nf-cour-wrap';
      var pulse = document.createElement('div');
      pulse.className = 'nf-cour-pulse';
      var dot = document.createElement('div');
      dot.className = 'nf-pin';
      dot.style.width = size + 'px';
      dot.style.height = size + 'px';
      dot.style.background = bg;
      dot.style.fontSize = Math.floor(size * 0.48) + 'px';
      dot.textContent = emoji;
      wrap.appendChild(pulse);
      wrap.appendChild(dot);
      return wrap;
    }
    var el = document.createElement('div');
    el.className = 'nf-pin';
    el.style.width = size + 'px';
    el.style.height = size + 'px';
    el.style.background = bg;
    el.style.fontSize = Math.floor(size * 0.48) + 'px';
    el.textContent = emoji;
    return el;
  }

  function setMlRouteGeoJson(coordsLngLat, dashed){
    if(!mlMap || !mlLoaded) return;
    var data = {
      type: 'Feature',
      geometry: { type: 'LineString', coordinates: coordsLngLat || [] }
    };
    var src = mlMap.getSource('nf-route');
    if(src){
      src.setData(data);
    } else {
      mlMap.addSource('nf-route', { type: 'geojson', data: data });
      mlMap.addLayer({
        id: 'nf-route-casing',
        type: 'line',
        source: 'nf-route',
        layout: { 'line-join': 'round', 'line-cap': 'round' },
        paint: { 'line-color': '#0369A1', 'line-width': 8, 'line-opacity': 0.86 }
      });
      mlMap.addLayer({
        id: 'nf-route-line',
        type: 'line',
        source: 'nf-route',
        layout: { 'line-join': 'round', 'line-cap': 'round' },
        paint: { 'line-color': '#38BDF8', 'line-width': 4.5, 'line-opacity': 0.98 }
      });
    }
    try{
      mlMap.setPaintProperty('nf-route-line', 'line-dasharray', dashed ? [2, 2] : [1, 0]);
    }catch(_){}
  }

  function renderRoadPolyline(pts){
    currentRoadPts = pts || [];
    if(engine === 'openfreemap' && mlMap && mlLoaded){
      var coords = currentRoadPts.map(function(p){ return [p.lng, p.lat]; });
      setMlRouteGeoJson(coords, false);
      return;
    }
    if(!map) return;
    if(fallbackDashLine) fallbackDashLine.setMap(null);
    if(!pts || pts.length < 2){
      if(routeCasing) routeCasing.setMap(null);
      if(routeLine) routeLine.setMap(null);
      return;
    }
    if(!routeCasing){
      routeCasing = new google.maps.Polyline({
        map: map, path: pts, strokeColor: '#0369A1', strokeOpacity: 0.85, strokeWeight: 7.5, zIndex: 1
      });
    } else { routeCasing.setPath(pts); routeCasing.setMap(map); }
    if(!routeLine){
      routeLine = new google.maps.Polyline({
        map: map, path: pts, strokeColor: '#38BDF8', strokeOpacity: 0.98, strokeWeight: 4.2, zIndex: 2
      });
    } else { routeLine.setPath(pts); routeLine.setMap(map); }
  }

  function renderFallbackDash(orig, dest){
    if(currentRoadPts.length >= 2) return;
    if(engine === 'openfreemap' && mlMap && mlLoaded){
      setMlRouteGeoJson([[orig.lng, orig.lat], [dest.lng, dest.lat]], true);
      return;
    }
    if(!map) return;
    var pts = [orig, dest];
    if(!fallbackDashLine){
      fallbackDashLine = new google.maps.Polyline({
        map: map, path: pts, strokeOpacity: 0, zIndex: 1,
        icons: [{ icon: { path: 'M 0,-1 0,1', strokeOpacity: 0.82, strokeColor: '#0284C7', scale: 3.0 }, offset: '0', repeat: '14px' }]
      });
    } else { fallbackDashLine.setPath(pts); fallbackDashLine.setMap(map); }
  }

  async function fetchOsrmRoadRoute(orig, dest, seq){
    try{
      var url = 'https://router.project-osrm.org/route/v1/driving/'
        + orig.lng + ',' + orig.lat + ';' + dest.lng + ',' + dest.lat
        + '?overview=full&geometries=geojson';
      var ctrl = typeof AbortController !== 'undefined' ? new AbortController() : null;
      var tmr = ctrl ? setTimeout(function(){ try{ ctrl.abort(); }catch(_){} }, 6500) : null;
      var resp = await fetch(url, ctrl ? {signal: ctrl.signal} : undefined);
      if(tmr) clearTimeout(tmr);
      if(!resp.ok) return false;
      var data = await resp.json();
      if(seq !== routeSeq) return true;
      var r0 = data && data.routes && data.routes[0];
      var coords = r0 && r0.geometry && r0.geometry.coordinates;
      if(!Array.isArray(coords) || coords.length < 2) return false;
      var pts = coords.map(function(c){ return {lat: Number(c[1]), lng: Number(c[0])}; });
      renderRoadPolyline(pts);
      post({
        type: 'routeInfo',
        distanceM: Number(r0.distance) || haversineM(orig, dest) * 1.28,
        durationSec: Number(r0.duration) || 0,
        isRoadRoute: true
      });
      if(!userInteracted && !didFitOnce){
        didFitOnce = true;
        window.__nfLiveFitAll();
      }
      return true;
    }catch(_){
      return false;
    }
  }

  function requestRoadRoute(d){
    var orig = null, dest = null;
    if(typeof d.courLat === 'number' && typeof d.courLng === 'number'){
      orig = {lat: d.courLat, lng: d.courLng};
      if(typeof d.custLat === 'number' && typeof d.custLng === 'number') dest = {lat: d.custLat, lng: d.custLng};
    } else if(typeof d.storeLat === 'number' && typeof d.storeLng === 'number' && typeof d.custLat === 'number' && typeof d.custLng === 'number'){
      orig = {lat: d.storeLat, lng: d.storeLng};
      dest = {lat: d.custLat, lng: d.custLng};
    }
    if(!orig || !dest){
      renderRoadPolyline([]);
      if(fallbackDashLine) fallbackDashLine.setMap(null);
      return;
    }
    var now = Date.now();
    var movedEnough = !lastRouteOrig || !lastRouteDest
      || haversineM(lastRouteOrig, orig) > 45
      || haversineM(lastRouteDest, dest) > 20
      || (now - lastRouteAt) > 14000;
    if(!movedEnough && currentRoadPts.length >= 2) return;
    lastRouteOrig = orig; lastRouteDest = dest; lastRouteAt = now;
    var seq = ++routeSeq;
    fetchOsrmRoadRoute(orig, dest, seq).then(function(ok){
      if(!ok && seq === routeSeq) renderFallbackDash(orig, dest);
    });
  }

  function animateCourierTo(lat, lng){
    if(engine === 'openfreemap' && mlCour){
      if(!lastCourPos){ lastCourPos = {lat: lat, lng: lng}; mlCour.setLngLat([lng, lat]); return; }
      if(animFrame) cancelAnimationFrame(animFrame);
      var fLa = lastCourPos.lat, fLo = lastCourPos.lng, t0 = performance.now();
      function stepMl(now){
        var t = Math.min(1, (now - t0) / 900), e = 1 - Math.pow(1 - t, 3);
        lastCourPos = {lat: fLa + (lat - fLa) * e, lng: fLo + (lng - fLo) * e};
        mlCour.setLngLat([lastCourPos.lng, lastCourPos.lat]);
        if(t < 1) animFrame = requestAnimationFrame(stepMl);
      }
      animFrame = requestAnimationFrame(stepMl);
      return;
    }
    if(!courMarker) return;
    if(!lastCourPos){
      lastCourPos = {lat: lat, lng: lng};
      courMarker.setPosition(lastCourPos);
      if(courHalo) courHalo.setCenter(lastCourPos);
      return;
    }
    if(animFrame) cancelAnimationFrame(animFrame);
    var fromLat = lastCourPos.lat, fromLng = lastCourPos.lng, t1 = performance.now();
    function stepG(now){
      var t = Math.min(1, (now - t1) / 950), ease = 1 - Math.pow(1 - t, 3);
      lastCourPos = {lat: fromLat + (lat - fromLat) * ease, lng: fromLng + (lng - fromLng) * ease};
      courMarker.setPosition(lastCourPos);
      if(courHalo) courHalo.setCenter(lastCourPos);
      if(t < 1) animFrame = requestAnimationFrame(stepG);
    }
    animFrame = requestAnimationFrame(stepG);
  }

  window.__nfLiveUpdate = function(d){
    if(!d) return;
    INIT = Object.assign({}, INIT, d);
    if(engine === 'openfreemap' && mlMap && mlLoaded){
      if(!mlStore){
        mlStore = new maplibregl.Marker({ element: makeDomPin('#1B4332', '🏪', 36, false) })
          .setLngLat([d.storeLng, d.storeLat]).addTo(mlMap);
      } else { mlStore.setLngLat([d.storeLng, d.storeLat]); }
      if(typeof d.custLat === 'number' && typeof d.custLng === 'number'){
        if(!mlCust){
          mlCust = new maplibregl.Marker({ element: makeDomPin('#D64545', '🏠', 38, false) })
            .setLngLat([d.custLng, d.custLat]).addTo(mlMap);
        } else { mlCust.setLngLat([d.custLng, d.custLat]); }
      }
      if(typeof d.courLat === 'number' && typeof d.courLng === 'number'){
        if(!mlCour){
          mlCour = new maplibregl.Marker({ element: makeDomPin('#0284C7', '🛵', 42, true) })
            .setLngLat([d.courLng, d.courLat]).addTo(mlMap);
          lastCourPos = {lat: d.courLat, lng: d.courLng};
        } else { animateCourierTo(d.courLat, d.courLng); }
      }
      requestRoadRoute(d);
      if(!didFitOnce && !userInteracted){ didFitOnce = true; window.__nfLiveFitAll(); }
      return;
    }
    if(!map) return;
    var stPos = {lat: d.storeLat, lng: d.storeLng};
    if(!storeMarker){
      storeMarker = new google.maps.Marker({ map: map, position: stPos, title: 'Gerai NutriFresh', icon: makeBadgeIcon('#1B4332', '🏪', 38), zIndex: 2 });
    } else { storeMarker.setPosition(stPos); }
    if(typeof d.custLat === 'number' && typeof d.custLng === 'number'){
      var cPos = {lat: d.custLat, lng: d.custLng};
      if(!custMarker){
        custMarker = new google.maps.Marker({ map: map, position: cPos, title: 'Alamat Tujuan Pengiriman', icon: makeBadgeIcon('#D64545', '🏠', 40), zIndex: 3 });
      } else { custMarker.setPosition(cPos); }
    }
    if(typeof d.courLat === 'number' && typeof d.courLng === 'number'){
      var kPos = {lat: d.courLat, lng: d.courLng};
      if(!courMarker){
        courHalo = new google.maps.Circle({ map: map, center: kPos, radius: 42, fillColor: '#0284C7', fillOpacity: 0.16, strokeColor: '#0284C7', strokeOpacity: 0.45, strokeWeight: 1.5, clickable: false });
        courMarker = new google.maps.Marker({ map: map, position: kPos, title: d.courierName || 'Kurir NutriFresh', icon: makeBadgeIcon('#0284C7', '🛵', 44), zIndex: 5 });
        lastCourPos = kPos;
      } else { animateCourierTo(d.courLat, d.courLng); }
    }
    requestRoadRoute(d);
    if(!didFitOnce && !userInteracted){ didFitOnce = true; window.__nfLiveFitAll(); }
  };

  window.__nfLiveFitAll = function(){
    if(engine === 'openfreemap' && mlMap && mlLoaded){
      var b = new maplibregl.LngLatBounds(), cnt = 0;
      if(mlCour){ b.extend(mlCour.getLngLat()); cnt++; }
      if(mlCust){ b.extend(mlCust.getLngLat()); cnt++; }
      if(cnt < 2 && mlStore){ b.extend(mlStore.getLngLat()); cnt++; }
      if(currentRoadPts.length >= 2){
        var stp = Math.max(1, Math.floor(currentRoadPts.length / 16));
        for(var j = 0; j < currentRoadPts.length; j += stp) b.extend([currentRoadPts[j].lng, currentRoadPts[j].lat]);
      }
      if(cnt >= 2){ mlMap.fitBounds(b, { padding: {top: 64, bottom: 42, left: 44, right: 44}, duration: 480 }); }
      else if(mlCour){ mlMap.easeTo({ center: mlCour.getLngLat(), zoom: 16, duration: 420 }); }
      else if(mlCust){ mlMap.easeTo({ center: mlCust.getLngLat(), zoom: 16, duration: 420 }); }
      return;
    }
    if(!map) return;
    var bounds = new google.maps.LatLngBounds(), count = 0;
    if(courMarker){ bounds.extend(courMarker.getPosition()); count++; }
    if(custMarker){ bounds.extend(custMarker.getPosition()); count++; }
    if(count < 2 && storeMarker){ bounds.extend(storeMarker.getPosition()); count++; }
    if(currentRoadPts.length >= 2){
      var step = Math.max(1, Math.floor(currentRoadPts.length / 16));
      for(var i = 0; i < currentRoadPts.length; i += step) bounds.extend(currentRoadPts[i]);
    }
    if(count >= 2) map.fitBounds(bounds, {top: 64, bottom: 38, left: 42, right: 42});
    else if(courMarker){ map.panTo(courMarker.getPosition()); map.setZoom(16); }
    else if(custMarker){ map.panTo(custMarker.getPosition()); map.setZoom(16); }
  };

  window.__nfLiveFocusCourier = function(){
    userInteracted = true;
    if(engine === 'openfreemap' && mlMap){
      if(mlCour) mlMap.easeTo({ center: mlCour.getLngLat(), zoom: Math.max(16.2, mlMap.getZoom() || 15), duration: 420 });
      else window.__nfLiveFitAll();
      return;
    }
    if(!map) return;
    if(courMarker){ map.panTo(courMarker.getPosition()); if((map.getZoom() || 15) < 16) map.setZoom(16.5); }
    else window.__nfLiveFitAll();
  };

  window.__nfLiveFocusDestination = function(){
    userInteracted = true;
    if(engine === 'openfreemap' && mlMap){
      if(mlCust) mlMap.easeTo({ center: mlCust.getLngLat(), zoom: Math.max(16.2, mlMap.getZoom() || 15), duration: 420 });
      else window.__nfLiveFitAll();
      return;
    }
    if(!map) return;
    if(custMarker){ map.panTo(custMarker.getPosition()); if((map.getZoom() || 15) < 16) map.setZoom(16.5); }
    else window.__nfLiveFitAll();
  };

  window.__nfLiveZoomBy = function(delta){
    userInteracted = true;
    if(engine === 'openfreemap' && mlMap){
      mlMap.zoomTo(Math.max(5, Math.min(19.5, (mlMap.getZoom() || 15) + delta)), { duration: 240 });
      return;
    }
    if(map) map.setZoom(Math.max(5, Math.min(20, (map.getZoom() || 15) + delta)));
  };

  window.__nfLiveSetStyle = function(name){
    if(map) map.setOptions({ mapTypeId: name==='satelit' ? 'hybrid' : 'roadmap', styles: getStyles() });
  };

  function bootOpenFreeMapLive(){
    if(ofmBooted) return;
    ofmBooted = true;
    engine = 'openfreemap';
    map = null;
    post({type:'engine', engine:'openfreemap'});
    var el = document.getElementById('map');
    if(el) el.innerHTML = '';

    var link = document.createElement('link');
    link.rel = 'stylesheet';
    link.href = 'https://unpkg.com/maplibre-gl@4.7.1/dist/maplibre-gl.css';
    document.head.appendChild(link);

    function startMl(){
      try{
        if(!window.maplibregl || (typeof maplibregl.supported === 'function' && !maplibregl.supported())){
          post({type:'error', reason:'nowebgl'});
          return;
        }
        var cLat = (typeof INIT.courLat === 'number') ? INIT.courLat : ((typeof INIT.custLat === 'number') ? INIT.custLat : INIT.storeLat);
        var cLng = (typeof INIT.courLng === 'number') ? INIT.courLng : ((typeof INIT.custLng === 'number') ? INIT.custLng : INIT.storeLng);
        mlMap = new maplibregl.Map({
          container: 'map',
          style: 'https://tiles.openfreemap.org/styles/bright',
          center: [cLng, cLat],
          zoom: 15.2,
          maxZoom: 19.5,
          minZoom: 5,
          pitchWithRotate: false,
          dragRotate: false,
          attributionControl: false
        });
        mlMap.touchZoomRotate.disableRotation();
        mlMap.on('dragstart', function(){ userInteracted = true; });
        mlMap.on('zoomstart', function(ev){ if(ev && ev.originalEvent) userInteracted = true; });
        mlMap.on('load', function(){
          mlLoaded = true;
          var attr = document.getElementById('ofm-attr');
          if(attr) attr.style.display = 'block';
          window.__nfLiveUpdate(INIT);
          if(!readyPosted){ readyPosted = true; post({type:'ready', engine:'openfreemap'}); }
        });
        setTimeout(function(){
          if(!readyPosted) post({type:'error', reason:'ofm_timeout'});
        }, 11000);
      }catch(_){
        post({type:'error', reason:'ofm_init'});
      }
    }

    var s = document.createElement('script');
    s.src = 'https://unpkg.com/maplibre-gl@4.7.1/dist/maplibre-gl.js';
    s.onload = startMl;
    s.onerror = function(){
      var s2 = document.createElement('script');
      s2.src = 'https://cdn.jsdelivr.net/npm/maplibre-gl@4.7.1/dist/maplibre-gl.js';
      s2.onload = startMl;
      s2.onerror = function(){ post({type:'error', reason:'ml_cdn'}); };
      document.head.appendChild(s2);
    };
    document.head.appendChild(s);
  }

  function getStyles(){
    return [
      {featureType:'landscape.natural',elementType:'geometry.fill',stylers:[{color:'#f5f7f5'}]},
      {featureType:'landscape.man_made',elementType:'geometry.fill',stylers:[{color:'#eef1ef'}]},
      {featureType:'landscape.man_made',elementType:'geometry.stroke',stylers:[{color:'#e3e7e5'}]},
      {elementType:'labels.text.fill',stylers:[{color:'#334155'}]},
      {elementType:'labels.text.stroke',stylers:[{color:'#ffffff'},{weight:3}]},
      {featureType:'poi.park',elementType:'geometry.fill',stylers:[{color:'#dff2e2'}]},
      {featureType:'transit',stylers:[{visibility:'off'}]},
      {featureType:'road.local',elementType:'geometry.fill',stylers:[{color:'#ffffff'}]},
      {featureType:'road.arterial',elementType:'geometry.fill',stylers:[{color:'#f1f5f9'}]},
      {featureType:'road.highway',elementType:'geometry.fill',stylers:[{color:'#e6edf3'}]},
      {featureType:'water',elementType:'geometry.fill',stylers:[{color:'#cae5fb'}]}
    ];
  }

  function makeBadgeIcon(bg, emoji, size){
    var s = size || 40, r = Math.floor(s/2);
    var svg = '<svg xmlns="http://www.w3.org/2000/svg" width="'+s+'" height="'+s+'" viewBox="0 0 '+s+' '+s+'">'
      + '<circle cx="'+r+'" cy="'+r+'" r="'+(r-3)+'" fill="'+bg+'" stroke="#ffffff" stroke-width="3"/>'
      + '<text x="50%" y="54%" dominant-baseline="middle" text-anchor="middle" font-size="'+Math.floor(s*0.46)+'">'+emoji+'</text></svg>';
    return { url: 'data:image/svg+xml;charset=UTF-8,' + encodeURIComponent(svg), scaledSize: new google.maps.Size(s, s), anchor: new google.maps.Point(r, r) };
  }

  window.gm_authFailure = function(){ bootOpenFreeMapLive(); };

  window.__nfInitLiveMap = function(){
    if(ofmBooted) return;
    try{
      engine = 'google';
      var cLat = (typeof INIT.courLat === 'number') ? INIT.courLat : ((typeof INIT.custLat === 'number') ? INIT.custLat : INIT.storeLat);
      var cLng = (typeof INIT.courLng === 'number') ? INIT.courLng : ((typeof INIT.custLng === 'number') ? INIT.custLng : INIT.storeLng);
      map = new google.maps.Map(document.getElementById('map'), {
        center: {lat: cLat, lng: cLng}, zoom: 15, disableDefaultUI: true, gestureHandling: 'greedy', styles: getStyles()
      });
      map.addListener('dragstart', function(){ userInteracted = true; });
      map.addListener('zoom_changed', function(){ if(didFitOnce) userInteracted = true; });
      window.__nfLiveUpdate(INIT);
      readyPosted = true;
      post({type:'ready', engine:'google'});
    }catch(_){ bootOpenFreeMapLive(); }
  };

  if(HAS_GKEY && GKEY_ENC){
    var gs = document.createElement('script');
    gs.async = true;
    gs.defer = true;
    gs.src = 'https://maps.googleapis.com/maps/api/js?key=' + GKEY_ENC + '&language=id&region=ID&callback=__nfInitLiveMap';
    gs.onerror = function(){ bootOpenFreeMapLive(); };
    document.head.appendChild(gs);
    setTimeout(function(){ if(!map && !ofmBooted) bootOpenFreeMapLive(); }, 6500);
  } else {
    bootOpenFreeMapLive();
  }
</script>
</body>
</html>
''';
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        WebViewWidget(
          controller: _webCtrl,
          gestureRecognizers: {
            Factory<OneSequenceGestureRecognizer>(
              () => EagerGestureRecognizer(),
            ),
          },
        ),
        AnimatedSwitcher(
          duration: NfMotion.d(NfMotion.medium),
          child: _loaded
              ? const SizedBox.shrink(key: ValueKey('glive_ready'))
              : const IgnorePointer(
                  key: ValueKey('glive_loading'),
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
