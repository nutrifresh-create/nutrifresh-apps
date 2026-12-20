import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/widgets/nf_fruit_loader.dart';

/// Controller ringan untuk menggerakkan peta Google Maps di dalam WebView.
class NfGoogleMapController {
  WebViewController? _web;
  bool _ready = false;

  void _attach(WebViewController controller) {
    _web = controller;
  }

  void _markReady() {
    _ready = true;
  }

  void _detach() {
    _web = null;
    _ready = false;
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
