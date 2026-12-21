import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/widgets/nf_fruit_loader.dart';

/// Hasil saran lokasi langsung dari Google Places SDK (identik dengan web!).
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

/// Controller ringan untuk menggerakkan peta Google Maps & Places Autocomplete di dalam WebView.
class NfGoogleMapController {
  WebViewController? _web;
  bool _ready = false;
  bool get isReady => _ready && _web != null;
  int _seq = 0;
  final Map<int, Completer<List<GooglePlacePrediction>>> _pendingSearch = {};
  final Map<int, Completer<Map<String, dynamic>?>> _pendingPick = {};

  void _attach(WebViewController controller) {
    _web = controller;
  }

  void _markReady() {
    _ready = true;
  }

  void _detach() {
    for (final c in _pendingSearch.values) {
      if (!c.isCompleted) c.complete(const []);
    }
    _pendingSearch.clear();
    for (final c in _pendingPick.values) {
      if (!c.isCompleted) c.complete(null);
    }
    _pendingPick.clear();
    _web = null;
    _ready = false;
  }

  void _completeSearch(int id, List<GooglePlacePrediction> hits) {
    final c = _pendingSearch.remove(id);
    if (c != null && !c.isCompleted) c.complete(hits);
  }

  void _completePick(int id, Map<String, dynamic>? data) {
    final c = _pendingPick.remove(id);
    if (c != null && !c.isCompleted) c.complete(data);
  }

  /// Pencarian saran alamat real-time lewat Google Places JS (sama persis dengan `web/index.html`!).
  Future<List<GooglePlacePrediction>> searchPlaces(
    String query, {
    required double biasLat,
    required double biasLng,
  }) async {
    if (!isReady || query.trim().length < 2) return const [];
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

  Future<Map<String, dynamic>?> pickPlace(String placeId) async {
    if (!isReady || placeId.trim().isEmpty) return null;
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

  Future<void> moveTo(double lat, double lng, {double zoom = 17}) async {
    if (!_ready || _web == null) return;
    await _web!.runJavaScript(
      'window.__nfMoveTo && window.__nfMoveTo($lat, $lng, $zoom);',
    );
  }

  Future<void> zoomBy(double delta) async {
    if (!_ready || _web == null) return;
    await _web!.runJavaScript(
      'window.__nfZoomBy && window.__nfZoomBy($delta);',
    );
  }

  Future<void> setStyle(String style) async {
    if (!_ready || _web == null) return;
    final safe = jsonEncode(style);
    await _web!.runJavaScript(
      'window.__nfSetStyle && window.__nfSetStyle($safe);',
    );
  }
}

/// Peta **Google Maps asli** (JS API) menggunakan `googleMapsApiKey` dinamis dari pengaturan POS
/// (`nf_settings/store_settings`) tanpa menanam API key di Git maupun `AndroidManifest.xml`.
///
/// Gaya `Simpel` / `Bersih` / `Satelit` identik 100% dengan `web/index.html:10830–10870`
/// serta mendukung ketuk tempat terdaftar (POI Google Maps) untuk mengisi alamat otomatis.
class NfGoogleMapView extends StatefulWidget {
  const NfGoogleMapView({
    super.key,
    required this.apiKey,
    required this.initialLat,
    required this.initialLng,
    required this.mapStyle,
    required this.controller,
    required this.onCameraIdle,
    required this.onPoiDetected,
    required this.onAuthFailure,
  });

  final String apiKey;
  final double initialLat;
  final double initialLng;
  final String mapStyle; // 'simpel' | 'bersih' | 'satelit'
  final NfGoogleMapController controller;
  final void Function(double lat, double lng) onCameraIdle;
  final void Function(String name, String address, double lat, double lng)
      onPoiDetected;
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
          onWebResourceError: (_) {
            if (!mounted || _loaded) return;
            _triggerFallback();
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
        // Gunakan origin resmi agar pembatasan HTTP Referrer Google Maps key tetap lolos.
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
    if ((oldWidget.initialLat - widget.initialLat).abs() > 0.0001 ||
        (oldWidget.initialLng - widget.initialLng).abs() > 0.0001) {
      widget.controller.moveTo(widget.initialLat, widget.initialLng);
    }
  }

  @override
  void dispose() {
    widget.controller._detach();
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
      if (type == 'ready') {
        widget.controller._markReady();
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
    final encodedKey = Uri.encodeQueryComponent(apiKey.trim());
    final initialStyle = jsonEncode(style);
    return '''
<!doctype html>
<html lang="id">
<head>
<meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1,user-scalable=no">
<style>
  html,body,#map{margin:0;padding:0;width:100%;height:100%;overflow:hidden;background:#f3f6f0;}
  .gm-style-cc{opacity:.65;}
</style>
</head>
<body>
<div id="map"></div>
<script>
  function post(obj){
    try{ window.NfMapBridge.postMessage(JSON.stringify(obj)); }catch(_){}
  }
  window.gm_authFailure = function(){ post({type:'error',reason:'auth'}); };
  function getStyles(name){
    if(name==='satelit') return null;
    if(name==='bersih'){
      return [
        {elementType:'geometry',stylers:[{color:'#f8fafc'}]},
        {elementType:'labels.text.fill',stylers:[{color:'#475569'}]},
        {elementType:'labels.text.stroke',stylers:[{color:'#ffffff'},{weight:3}]},
        {featureType:'poi.business',stylers:[{visibility:'off'}]},
        {featureType:'poi.attraction',stylers:[{visibility:'off'}]},
        {featureType:'poi.sports_complex',stylers:[{visibility:'off'}]},
        {featureType:'poi.government',stylers:[{visibility:'off'}]},
        {featureType:'poi.park',elementType:'geometry.fill',stylers:[{color:'#e9f5e8'}]},
        {featureType:'transit',stylers:[{visibility:'off'}]},
        {featureType:'road',elementType:'geometry.fill',stylers:[{color:'#ffffff'}]},
        {featureType:'road',elementType:'geometry.stroke',stylers:[{color:'#e2e8f0'}]},
        {featureType:'road.arterial',elementType:'geometry.fill',stylers:[{color:'#f1f5f9'}]},
        {featureType:'road.highway',elementType:'geometry.fill',stylers:[{color:'#e2e8f0'}]},
        {featureType:'water',elementType:'geometry.fill',stylers:[{color:'#dbeafe'}]}
      ];
    }
    return [
      {featureType:'landscape.natural',elementType:'geometry',stylers:[{color:'#f3f6f0'}]},
      {featureType:'landscape.man_made',elementType:'geometry.fill',stylers:[{color:'#eef2ea'}]},
      {featureType:'poi.park',elementType:'geometry.fill',stylers:[{color:'#d7edd2'}]},
      {featureType:'poi.attraction',stylers:[{visibility:'off'}]},
      {featureType:'poi.business',stylers:[{visibility:'on'}]},
      {featureType:'poi.medical',stylers:[{visibility:'on'}]},
      {featureType:'poi.school',stylers:[{visibility:'on'}]},
      {featureType:'poi.place_of_worship',stylers:[{visibility:'on'}]},
      {featureType:'transit.station',stylers:[{visibility:'off'}]},
      {featureType:'road.local',elementType:'geometry.fill',stylers:[{color:'#ffffff'}]},
      {featureType:'road.local',elementType:'geometry.stroke',stylers:[{color:'#e5e9df'}]},
      {featureType:'road.arterial',elementType:'geometry.fill',stylers:[{color:'#fdfaf1'}]},
      {featureType:'road.arterial',elementType:'geometry.stroke',stylers:[{color:'#ebe2cc'}]},
      {featureType:'road.highway',elementType:'geometry.fill',stylers:[{color:'#fce8b2'}]},
      {featureType:'road.highway',elementType:'geometry.stroke',stylers:[{color:'#ebd08a'}]},
      {featureType:'water',elementType:'geometry.fill',stylers:[{color:'#cce4f6'}]}
    ];
  }
  var map = null;
  var places = null;
  var skipIdleOnce = false;
  window.__nfInitMap = function(){
    try{
      var st = $initialStyle;
      map = new google.maps.Map(document.getElementById('map'), {
        center: {lat: $lat, lng: $lng},
        zoom: 16,
        disableDefaultUI: true,
        gestureHandling: 'greedy',
        clickableIcons: true,
        mapTypeId: st==='satelit' ? 'hybrid' : 'roadmap',
        styles: getStyles(st)
      });
      places = new google.maps.places.PlacesService(map);
      map.addListener('idle', function(){
        if(skipIdleOnce){ skipIdleOnce = false; return; }
        var c = map.getCenter();
        if(!c) return;
        post({type:'idle', lat: c.lat(), lng: c.lng()});
      });
      map.addListener('click', function(ev){
        if(!ev || !ev.placeId || !places) return;
        if(typeof ev.stop === 'function') ev.stop();
        places.getDetails({
          placeId: ev.placeId,
          fields: ['name','formatted_address','geometry']
        }, function(place, status){
          if(status !== 'OK' || !place) return;
          var loc = place.geometry && place.geometry.location;
          var la = loc ? loc.lat() : (ev.latLng ? ev.latLng.lat() : $lat);
          var lo = loc ? loc.lng() : (ev.latLng ? ev.latLng.lng() : $lng);
          var addr = String(place.formatted_address || '').replace(/,\\s*Indonesia\$/i,'').trim();
          skipIdleOnce = true;
          map.panTo({lat: la, lng: lo});
          post({type:'poi', name: place.name || '', address: addr, lat: la, lng: lo});
        });
      });
      post({type:'ready'});
    }catch(_){
      post({type:'error', reason:'init'});
    }
  };
  window.__nfMoveTo = function(la, lo, z){
    if(!map) return;
    skipIdleOnce = true;
    map.setCenter({lat: la, lng: lo});
    if(typeof z === 'number') map.setZoom(z);
  };
  window.__nfZoomBy = function(d){
    if(!map) return;
    var z = (map.getZoom() || 16) + d;
    map.setZoom(Math.max(5, Math.min(20, z)));
  };
  window.__nfSetStyle = function(name){
    if(!map) return;
    map.setOptions({
      mapTypeId: name==='satelit' ? 'hybrid' : 'roadmap',
      styles: getStyles(name)
    });
  };
  var __acToken = null;
  var __predMap = {};
  window.__nfSearchPlaces = async function(reqId, q, bLat, bLng){
    try{
      var g = window.google && window.google.maps;
      if(!g){ post({type:'searchResults', reqId:reqId, items:[]}); return; }
      var placesLib = g.importLibrary ? await g.importLibrary('places').catch(function(){ return g.places; }) : g.places;
      // 1. Google Autocomplete (New) — sama persis dengan web!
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
      // 2. Fallback Place.searchByText
      if(placesLib && placesLib.Place && placesLib.Place.searchByText){
        try{
          var r2 = await placesLib.Place.searchByText({
            textQuery: q,
            fields: ['displayName','formattedAddress','location'],
            locationBias: {center:{lat:bLat, lng:bLng}, radius:30000},
            region: 'id',
            language: 'id',
            maxResultCount: 6
          });
          var hits = (r2 && r2.places || []).map(function(pl, idx){
            var la = pl.location && (typeof pl.location.lat === 'function' ? pl.location.lat() : Number(pl.location.lat));
            var lo = pl.location && (typeof pl.location.lng === 'function' ? pl.location.lng() : Number(pl.location.lng));
            var disp = String((pl.displayName && (pl.displayName.text || pl.displayName)) || '').trim();
            var fa = String(pl.formattedAddress || '').replace(/,\\s*Indonesia\$/i,'').trim();
            return { placeId: 'st_' + idx, text: [disp, fa].filter(Boolean).join(' — '), shortName: disp, lat: la, lng: lo, distM: 0 };
          }).filter(function(h){ return h.lat && h.lng; });
          if(hits.length > 0){ post({type:'searchResults', reqId:reqId, items:hits}); return; }
        }catch(_){}
      }
      // 3. Fallback Legacy PlacesService.textSearch
      if(places && places.textSearch){
        places.textSearch({query:q, location:{lat:bLat, lng:bLng}, radius:25000}, function(results, status){
          if(status !== 'OK' || !Array.isArray(results)){
            post({type:'searchResults', reqId:reqId, items:[]});
            return;
          }
          var hits3 = results.slice(0,6).map(function(r){
            var disp = String(r.name || '').trim();
            var fa = String(r.formatted_address || '').replace(/,\\s*Indonesia\$/i,'').trim();
            return {
              placeId: r.place_id || '',
              text: [disp, fa].filter(Boolean).join(' — '),
              shortName: disp,
              lat: r.geometry && r.geometry.location ? r.geometry.location.lat() : null,
              lng: r.geometry && r.geometry.location ? r.geometry.location.lng() : null,
              distM: 0
            };
          }).filter(function(h){ return h.lat && h.lng; });
          post({type:'searchResults', reqId:reqId, items:hits3});
        });
        return;
      }
      post({type:'searchResults', reqId:reqId, items:[]});
    }catch(_){
      post({type:'searchResults', reqId:reqId, items:[]});
    }
  };
  window.__nfPickPlace = async function(reqId, placeId){
    try{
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
      if(places && places.getDetails && placeId){
        places.getDetails({placeId:placeId, fields:['name','formatted_address','geometry']}, function(p, st){
          if(st !== 'OK' || !p || !p.geometry || !p.geometry.location){
            post({type:'pickResult', reqId:reqId, ok:false});
            return;
          }
          var disp = String(p.name || '').trim();
          var fa = String(p.formatted_address || '').replace(/,\\s*Indonesia\$/i,'').trim();
          post({
            type:'pickResult', reqId:reqId, ok:true,
            lat:p.geometry.location.lat(), lng:p.geometry.location.lng(),
            name:disp, address:[disp, fa].filter(Boolean).join(' — ')
          });
        });
        return;
      }
      post({type:'pickResult', reqId:reqId, ok:false});
    }catch(_){
      post({type:'pickResult', reqId:reqId, ok:false});
    }
  };
  setTimeout(function(){ if(!map) post({type:'error', reason:'timeout'}); }, 9000);
</script>
<script async defer src="https://maps.googleapis.com/maps/api/js?key=$encodedKey&libraries=places&language=id&region=ID&callback=__nfInitMap" onerror="post({type:'error',reason:'load'})"></script>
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
        IgnorePointer(
          child: AnimatedOpacity(
            opacity: _loaded ? 0.0 : 1.0,
            duration: NfMotion.medium,
            curve: NfMotion.glide,
            child: const ColoredBox(
              color: Color(0xFFF3F6F0),
              child: Center(
                child: NfFruitMorphLoader(
                  size: 38,
                  color: NfColors.forest,
                  label: 'Memuat Google Maps...',
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Controller untuk peta Lacak Kurir Live berbasis **Google Maps asli** (mengikuti `googleMapsApiKey` POS).
class NfGoogleLiveMapController {
  WebViewController? _web;
  bool _ready = false;
  bool get isReady => _ready && _web != null;

  void _attach(WebViewController controller) => _web = controller;
  void _markReady() => _ready = true;
  void _detach() {
    _web = null;
    _ready = false;
  }

  Future<void> setStyle(String style) async {
    if (!isReady) return;
    await _web!.runJavaScript(
      'window.__nfLiveSetStyle && window.__nfLiveSetStyle(${jsonEncode(style)});',
    );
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
  }

  Future<void> focusCourier() async {
    if (!isReady) return;
    await _web!.runJavaScript(
      'window.__nfLiveFocusCourier && window.__nfLiveFocusCourier();',
    );
  }

  Future<void> fitAll() async {
    if (!isReady) return;
    await _web!.runJavaScript(
      'window.__nfLiveFitAll && window.__nfLiveFitAll();',
    );
  }

  Future<void> zoomBy(double delta) async {
    if (!isReady) return;
    await _web!.runJavaScript(
      'window.__nfLiveZoomBy && window.__nfLiveZoomBy($delta);',
    );
  }
}

/// Peta Lacak Posisi Kurir Live menggunakan **Google Maps JS API** (gaya `Simpel` / `Bersih` / `Satelit`
/// identik dengan web NutriFresh) lengkap dengan marker Toko, Rumah, Kurir berdenyut yang meluncur halus,
/// dan garis rute putus-putus.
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
    required this.mapStyle,
    required this.controller,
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
  final VoidCallback onAuthFailure;

  @override
  State<NfGoogleLiveTrackingMap> createState() => _NfGoogleLiveTrackingMapState();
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
          onWebResourceError: (_) {
            if (!mounted || _loaded) return;
            _triggerFallback();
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
    widget.controller._detach();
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
      if (type == 'ready') {
        widget.controller._markReady();
        if (mounted) setState(() => _loaded = true);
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
    final encodedKey = Uri.encodeQueryComponent(apiKey.trim());
    final initPayload = jsonEncode({
      'storeLat': storeLat,
      'storeLng': storeLng,
      'custLat': custLat,
      'custLng': custLng,
      'courLat': courLat,
      'courLng': courLng,
      'courierName': courierName,
      'style': style,
    });
    return '''
<!doctype html>
<html lang="id">
<head>
<meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1,user-scalable=no">
<style>
  html,body,#map{margin:0;padding:0;width:100%;height:100%;overflow:hidden;background:#f3f6f0;}
  .gm-style-cc{opacity:.65;}
</style>
</head>
<body>
<div id="map"></div>
<script>
  var INIT = $initPayload;
  function post(obj){
    try{ window.NfLiveBridge.postMessage(JSON.stringify(obj)); }catch(_){}
  }
  window.gm_authFailure = function(){ post({type:'error',reason:'auth'}); };
  function getStyles(name){
    if(name==='satelit') return null;
    if(name==='bersih'){
      return [
        {elementType:'geometry',stylers:[{color:'#f8fafc'}]},
        {elementType:'labels.text.fill',stylers:[{color:'#475569'}]},
        {elementType:'labels.text.stroke',stylers:[{color:'#ffffff'},{weight:3}]},
        {featureType:'poi.business',stylers:[{visibility:'off'}]},
        {featureType:'poi.attraction',stylers:[{visibility:'off'}]},
        {featureType:'poi.sports_complex',stylers:[{visibility:'off'}]},
        {featureType:'poi.government',stylers:[{visibility:'off'}]},
        {featureType:'poi.park',elementType:'geometry.fill',stylers:[{color:'#e9f5e8'}]},
        {featureType:'transit',stylers:[{visibility:'off'}]},
        {featureType:'road',elementType:'geometry.fill',stylers:[{color:'#ffffff'}]},
        {featureType:'road',elementType:'geometry.stroke',stylers:[{color:'#e2e8f0'}]},
        {featureType:'road.arterial',elementType:'geometry.fill',stylers:[{color:'#f1f5f9'}]},
        {featureType:'road.highway',elementType:'geometry.fill',stylers:[{color:'#e2e8f0'}]},
        {featureType:'water',elementType:'geometry.fill',stylers:[{color:'#dbeafe'}]}
      ];
    }
    return [
      {featureType:'landscape.natural',elementType:'geometry',stylers:[{color:'#f3f6f0'}]},
      {featureType:'landscape.man_made',elementType:'geometry.fill',stylers:[{color:'#eef2ea'}]},
      {featureType:'poi.park',elementType:'geometry.fill',stylers:[{color:'#d7edd2'}]},
      {featureType:'poi.attraction',stylers:[{visibility:'off'}]},
      {featureType:'poi.business',stylers:[{visibility:'on'}]},
      {featureType:'poi.medical',stylers:[{visibility:'on'}]},
      {featureType:'poi.school',stylers:[{visibility:'on'}]},
      {featureType:'poi.place_of_worship',stylers:[{visibility:'on'}]},
      {featureType:'transit.station',stylers:[{visibility:'off'}]},
      {featureType:'road.local',elementType:'geometry.fill',stylers:[{color:'#ffffff'}]},
      {featureType:'road.local',elementType:'geometry.stroke',stylers:[{color:'#e5e9df'}]},
      {featureType:'road.arterial',elementType:'geometry.fill',stylers:[{color:'#fdfaf1'}]},
      {featureType:'road.arterial',elementType:'geometry.stroke',stylers:[{color:'#ebe2cc'}]},
      {featureType:'road.highway',elementType:'geometry.fill',stylers:[{color:'#fce8b2'}]},
      {featureType:'road.highway',elementType:'geometry.stroke',stylers:[{color:'#ebd08a'}]},
      {featureType:'water',elementType:'geometry.fill',stylers:[{color:'#cce4f6'}]}
    ];
  }
  function makeBadgeIcon(bg, emoji, size){
    var s = size || 40;
    var r = Math.floor(s/2);
    var svg = '<svg xmlns="http://www.w3.org/2000/svg" width="'+s+'" height="'+s+'" viewBox="0 0 '+s+' '+s+'">'
      + '<circle cx="'+r+'" cy="'+r+'" r="'+(r-3)+'" fill="'+bg+'" stroke="#ffffff" stroke-width="3"/>'
      + '<text x="50%" y="54%" dominant-baseline="middle" text-anchor="middle" font-size="'+Math.floor(s*0.46)+'">'+emoji+'</text>'
      + '</svg>';
    return {
      url: 'data:image/svg+xml;charset=UTF-8,' + encodeURIComponent(svg),
      scaledSize: new google.maps.Size(s, s),
      anchor: new google.maps.Point(r, r)
    };
  }
  var map = null;
  var storeMarker = null;
  var custMarker = null;
  var courMarker = null;
  var courHalo = null;
  var routeLine = null;
  var animFrame = null;
  var lastCourPos = null;
  var didFitOnce = false;

  function drawRoute(d){
    if(!map) return;
    var pts = [];
    if(typeof d.courLat === 'number' && typeof d.courLng === 'number'){
      pts.push({lat: d.courLat, lng: d.courLng});
      if(typeof d.custLat === 'number' && typeof d.custLng === 'number'){
        pts.push({lat: d.custLat, lng: d.custLng});
      }
    } else if(typeof d.storeLat === 'number' && typeof d.storeLng === 'number' && typeof d.custLat === 'number' && typeof d.custLng === 'number'){
      pts.push({lat: d.storeLat, lng: d.storeLng});
      pts.push({lat: d.custLat, lng: d.custLng});
    }
    if(pts.length < 2){
      if(routeLine) routeLine.setMap(null);
      return;
    }
    if(!routeLine){
      routeLine = new google.maps.Polyline({
        map: map,
        path: pts,
        strokeOpacity: 0,
        icons: [{
          icon: { path: 'M 0,-1 0,1', strokeOpacity: 0.85, strokeColor: '#0284C7', scale: 3.2 },
          offset: '0',
          repeat: '14px'
        }]
      });
    } else {
      routeLine.setPath(pts);
      routeLine.setMap(map);
    }
  }

  function animateCourierTo(lat, lng){
    if(!courMarker) return;
    if(!lastCourPos){
      lastCourPos = {lat: lat, lng: lng};
      courMarker.setPosition(lastCourPos);
      if(courHalo) courHalo.setCenter(lastCourPos);
      return;
    }
    if(animFrame) cancelAnimationFrame(animFrame);
    var fromLat = lastCourPos.lat, fromLng = lastCourPos.lng;
    var t0 = performance.now();
    var dur = 950;
    function step(now){
      var t = Math.min(1, (now - t0) / dur);
      var ease = 1 - Math.pow(1 - t, 3);
      var curLat = fromLat + (lat - fromLat) * ease;
      var curLng = fromLng + (lng - fromLng) * ease;
      lastCourPos = {lat: curLat, lng: curLng};
      courMarker.setPosition(lastCourPos);
      if(courHalo) courHalo.setCenter(lastCourPos);
      if(t < 1) animFrame = requestAnimationFrame(step);
    }
    animFrame = requestAnimationFrame(step);
  }

  window.__nfLiveUpdate = function(d){
    if(!map || !d) return;
    INIT = Object.assign({}, INIT, d);
    var stPos = {lat: d.storeLat, lng: d.storeLng};
    if(!storeMarker){
      storeMarker = new google.maps.Marker({
        map: map, position: stPos, title: 'Gerai NutriFresh',
        icon: makeBadgeIcon('#1B4332', '🏪', 38), zIndex: 2
      });
    } else {
      storeMarker.setPosition(stPos);
    }

    if(typeof d.custLat === 'number' && typeof d.custLng === 'number'){
      var cPos = {lat: d.custLat, lng: d.custLng};
      if(!custMarker){
        custMarker = new google.maps.Marker({
          map: map, position: cPos, title: 'Lokasi Antar Anda',
          icon: makeBadgeIcon('#D64545', '🏠', 40), zIndex: 3
        });
      } else {
        custMarker.setPosition(cPos);
      }
    }

    if(typeof d.courLat === 'number' && typeof d.courLng === 'number'){
      var kPos = {lat: d.courLat, lng: d.courLng};
      if(!courMarker){
        courHalo = new google.maps.Circle({
          map: map, center: kPos, radius: 42,
          fillColor: '#0284C7', fillOpacity: 0.16,
          strokeColor: '#0284C7', strokeOpacity: 0.45, strokeWeight: 1.5,
          clickable: false
        });
        courMarker = new google.maps.Marker({
          map: map, position: kPos, title: d.courierName || 'Kurir NutriFresh',
          icon: makeBadgeIcon('#0284C7', '🛵', 44), zIndex: 5
        });
        lastCourPos = kPos;
      } else {
        animateCourierTo(d.courLat, d.courLng);
      }
    }
    drawRoute(d);
    if(!didFitOnce){
      didFitOnce = true;
      window.__nfLiveFitAll();
    }
  };

  window.__nfLiveFitAll = function(){
    if(!map) return;
    var bounds = new google.maps.LatLngBounds();
    var count = 0;
    if(courMarker){ bounds.extend(courMarker.getPosition()); count++; }
    if(custMarker){ bounds.extend(custMarker.getPosition()); count++; }
    if(count < 2 && storeMarker){ bounds.extend(storeMarker.getPosition()); count++; }
    if(count >= 2){
      map.fitBounds(bounds, {top: 64, bottom: 38, left: 42, right: 42});
    } else if(courMarker){
      map.panTo(courMarker.getPosition());
      map.setZoom(16);
    } else if(custMarker){
      map.panTo(custMarker.getPosition());
      map.setZoom(16);
    }
  };

  window.__nfLiveFocusCourier = function(){
    if(!map) return;
    if(courMarker){
      map.panTo(courMarker.getPosition());
      map.setZoom(17);
    } else {
      window.__nfLiveFitAll();
    }
  };

  window.__nfLiveZoomBy = function(delta){
    if(!map) return;
    var z = (map.getZoom() || 15) + delta;
    map.setZoom(Math.max(5, Math.min(20, z)));
  };

  window.__nfLiveSetStyle = function(name){
    if(!map) return;
    map.setOptions({
      mapTypeId: name==='satelit' ? 'hybrid' : 'roadmap',
      styles: getStyles(name)
    });
  };

  window.__nfInitLiveMap = function(){
    try{
      var cLat = (typeof INIT.courLat === 'number') ? INIT.courLat : ((typeof INIT.custLat === 'number') ? INIT.custLat : INIT.storeLat);
      var cLng = (typeof INIT.courLng === 'number') ? INIT.courLng : ((typeof INIT.custLng === 'number') ? INIT.custLng : INIT.storeLng);
      var st = INIT.style || 'simpel';
      map = new google.maps.Map(document.getElementById('map'), {
        center: {lat: cLat, lng: cLng},
        zoom: 15,
        disableDefaultUI: true,
        gestureHandling: 'greedy',
        mapTypeId: st==='satelit' ? 'hybrid' : 'roadmap',
        styles: getStyles(st)
      });
      window.__nfLiveUpdate(INIT);
      post({type:'ready'});
    }catch(_){
      post({type:'error', reason:'init'});
    }
  };
  setTimeout(function(){ if(!map) post({type:'error', reason:'timeout'}); }, 9000);
</script>
<script async defer src="https://maps.googleapis.com/maps/api/js?key=$encodedKey&language=id&region=ID&callback=__nfInitLiveMap" onerror="post({type:'error',reason:'load'})"></script>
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
        IgnorePointer(
          child: AnimatedOpacity(
            opacity: _loaded ? 0.0 : 1.0,
            duration: NfMotion.medium,
            curve: NfMotion.glide,
            child: const ColoredBox(
              color: Color(0xFFF3F6F0),
              child: Center(
                child: NfFruitMorphLoader(
                  size: 38,
                  color: NfColors.forest,
                  label: 'Memuat Google Maps...',
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
