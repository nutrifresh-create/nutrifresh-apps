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

/// Informasi rute jalan raya (Google Directions / OSRM) untuk peta Lacak Kurir Live.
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

/// Controller ringan untuk menggerakkan peta Google Maps & Places Autocomplete di dalam WebView.
class NfGoogleMapController {
  WebViewController? _web;
  bool _ready = false;
  bool get isReady => _ready && _web != null;
  int _seq = 0;
  final Map<int, Completer<List<GooglePlacePrediction>>> _pendingSearch = {};
  final Map<int, Completer<Map<String, dynamic>?>> _pendingPick = {};
  final Map<int, Completer<GooglePinResolveResult?>> _pendingResolve = {};

  void _attach(WebViewController controller) {
    _web = controller;
  }

  void _markReady(WebViewController controller) {
    if (_web == controller) _ready = true;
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

  /// Deteksi tempat/toko terdaftar (radius 28 m) + alamat jalan bersih lewat Google Places & Geocoder JS.
  Future<GooglePinResolveResult?> resolvePin(double lat, double lng) async {
    if (!isReady) return null;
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

/// Peta **Google Maps asli** (JS API) menggunakan `googleMapsApiKey` dinamis dari pengaturan POS
/// (`nf_settings/store_settings`) tanpa menanam API key di Git maupun `AndroidManifest.xml`.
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
    // Hanya perbarui style saat berubah — JANGAN pernah memanggil moveTo dari initialLat/initialLng
    // karena akan menarik paksa zoom user balik ke 17 tiap kali selesai geser peta!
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
      if (type == 'ready') {
        widget.controller._markReady(_webCtrl);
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
  var geocoder = null;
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
      geocoder = new google.maps.Geocoder();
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
    if(typeof z === 'number' && !isNaN(z)) map.setZoom(z);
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
  // Deteksi tempat/toko terdaftar dalam radius 28 m + alamat jalan bersih (sama seperti web/index.html!)
  window.__nfResolvePin = async function(reqId, la, lo){
    try{
      var g = window.google && window.google.maps;
      if(!g){ post({type:'pinResolve', reqId:reqId, name:'', address:'', isPoi:false}); return; }
      var poiName = '';
      var poiAddr = '';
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
          ? (poiName + ', ' + poiAddr)
          : (poiAddr || poiName);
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

/// Controller untuk peta Lacak Kurir Live berbasis **Google Maps asli** (rute jalan raya real-time).
class NfGoogleLiveMapController {
  WebViewController? _web;
  bool _ready = false;
  bool get isReady => _ready && _web != null;

  void _attach(WebViewController controller) => _web = controller;
  void _markReady(WebViewController controller) {
    if (_web == controller) _ready = true;
  }

  void _detach(WebViewController controller) {
    if (_web != controller) return;
    _web = null;
    _ready = false;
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

/// Peta Lacak Posisi Kurir Live menggunakan **Google Maps JS API** dengan:
/// - **Rute jalan raya asli** (Google Directions API → fallback otomatis OSRM street route → garis putus bila offline).
/// - **Kamera tidak pernah mengambil alih saat pelanggan sedang memperbesar/menggeser peta**.
/// - Marker Toko, Alamat Tujuan, & Kurir berdenyut yang meluncur mulus.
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
    this.onRouteInfo,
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
      if (type == 'ready') {
        widget.controller._markReady(_webCtrl);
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
  function haversineM(a, b){
    var R = 6371000;
    var dLat = (b.lat - a.lat) * Math.PI / 180;
    var dLng = (b.lng - a.lng) * Math.PI / 180;
    var x = Math.sin(dLat/2)*Math.sin(dLat/2) +
      Math.cos(a.lat*Math.PI/180)*Math.cos(b.lat*Math.PI/180)*Math.sin(dLng/2)*Math.sin(dLng/2);
    return R * 2 * Math.atan2(Math.sqrt(x), Math.sqrt(1 - x));
  }

  var map = null;
  var directionsSvc = null;
  var storeMarker = null;
  var custMarker = null;
  var courMarker = null;
  var courHalo = null;
  var routeCasing = null;
  var routeLine = null;
  var fallbackDashLine = null;
  var currentRoadPts = [];
  var animFrame = null;
  var lastCourPos = null;
  var didFitOnce = false;
  var userInteracted = false;
  var lastRouteOrig = null;
  var lastRouteDest = null;
  var lastRouteAt = 0;
  var routeSeq = 0;

  function renderRoadPolyline(pts){
    if(!map) return;
    currentRoadPts = pts || [];
    if(fallbackDashLine) fallbackDashLine.setMap(null);
    if(!pts || pts.length < 2){
      if(routeCasing) routeCasing.setMap(null);
      if(routeLine) routeLine.setMap(null);
      return;
    }
    if(!routeCasing){
      routeCasing = new google.maps.Polyline({
        map: map, path: pts,
        strokeColor: '#0369A1', strokeOpacity: 0.85, strokeWeight: 7.5,
        zIndex: 1
      });
    } else {
      routeCasing.setPath(pts);
      routeCasing.setMap(map);
    }
    if(!routeLine){
      routeLine = new google.maps.Polyline({
        map: map, path: pts,
        strokeColor: '#38BDF8', strokeOpacity: 0.98, strokeWeight: 4.2,
        zIndex: 2
      });
    } else {
      routeLine.setPath(pts);
      routeLine.setMap(map);
    }
  }

  function renderFallbackDash(orig, dest){
    if(!map) return;
    if(currentRoadPts.length >= 2) return; // Pertahankan rute jalan terakhir jika sudah ada
    var pts = [orig, dest];
    if(!fallbackDashLine){
      fallbackDashLine = new google.maps.Polyline({
        map: map, path: pts, strokeOpacity: 0, zIndex: 1,
        icons: [{
          icon: { path: 'M 0,-1 0,1', strokeOpacity: 0.82, strokeColor: '#0284C7', scale: 3.0 },
          offset: '0', repeat: '14px'
        }]
      });
    } else {
      fallbackDashLine.setPath(pts);
      fallbackDashLine.setMap(map);
    }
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
    if(!map) return;
    var orig = null;
    var dest = null;
    if(typeof d.courLat === 'number' && typeof d.courLng === 'number'){
      orig = {lat: d.courLat, lng: d.courLng};
      if(typeof d.custLat === 'number' && typeof d.custLng === 'number'){
        dest = {lat: d.custLat, lng: d.custLng};
      }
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

    lastRouteOrig = orig;
    lastRouteDest = dest;
    lastRouteAt = now;
    var seq = ++routeSeq;

    // Prioritas 1: Google Maps DirectionsService (rute jalan asli Google)
    if(directionsSvc){
      directionsSvc.route({
        origin: orig,
        destination: dest,
        travelMode: google.maps.TravelMode.DRIVING
      }, function(res, status){
        if(seq !== routeSeq) return;
        if(status === 'OK' && res && res.routes && res.routes[0]){
          var r0 = res.routes[0];
          var path = (r0.overview_path || []).map(function(p){ return {lat: p.lat(), lng: p.lng()}; });
          var leg = r0.legs && r0.legs[0];
          if(path.length >= 2){
            renderRoadPolyline(path);
            post({
              type: 'routeInfo',
              distanceM: (leg && leg.distance && leg.distance.value) || haversineM(orig, dest) * 1.28,
              durationSec: (leg && leg.duration && leg.duration.value) || 0,
              isRoadRoute: true
            });
            return;
          }
        }
        // Prioritas 2: OSRM street driving route (gratis & akurat ikuti jalan raya)
        fetchOsrmRoadRoute(orig, dest, seq).then(function(ok){
          if(!ok && seq === routeSeq) renderFallbackDash(orig, dest);
        });
      });
    } else {
      fetchOsrmRoadRoute(orig, dest, seq).then(function(ok){
        if(!ok && seq === routeSeq) renderFallbackDash(orig, dest);
      });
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
          map: map, position: cPos, title: 'Alamat Tujuan Pengiriman',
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
    requestRoadRoute(d);
    if(!didFitOnce && !userInteracted){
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
    if(currentRoadPts.length >= 2){
      var step = Math.max(1, Math.floor(currentRoadPts.length / 16));
      for(var i = 0; i < currentRoadPts.length; i += step){
        bounds.extend(currentRoadPts[i]);
      }
    }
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
    userInteracted = true;
    if(courMarker){
      map.panTo(courMarker.getPosition());
      if((map.getZoom() || 15) < 16) map.setZoom(16.5);
    } else {
      window.__nfLiveFitAll();
    }
  };

  window.__nfLiveFocusDestination = function(){
    if(!map) return;
    userInteracted = true;
    if(custMarker){
      map.panTo(custMarker.getPosition());
      if((map.getZoom() || 15) < 16) map.setZoom(16.5);
    } else {
      window.__nfLiveFitAll();
    }
  };

  window.__nfLiveZoomBy = function(delta){
    if(!map) return;
    userInteracted = true;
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
      directionsSvc = new google.maps.DirectionsService();
      map.addListener('dragstart', function(){ userInteracted = true; });
      map.addListener('zoom_changed', function(){ if(didFitOnce) userInteracted = true; });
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
