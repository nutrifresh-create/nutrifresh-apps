import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/widgets/nf_fruit_loader.dart';

/// Controller peta navigasi Google Maps di dalam aplikasi Staff (Android/iOS).
/// Rute jalan raya digambar langsung dari titik OSRM gratis ($0 Google Directions API!).
class StaffGmapController {
  WebViewController? _web;
  bool _ready = false;
  bool get isReady => _ready && _web != null;

  void _attach(WebViewController c) => _web = c;
  void _markReady(WebViewController c) {
    if (_web == c) _ready = true;
  }

  void _detach(WebViewController c) {
    if (_web != c) return;
    _web = null;
    _ready = false;
  }

  Future<void> updatePositions({
    required double storeLat,
    required double storeLng,
    required double destLat,
    required double destLng,
    double? courierLat,
    double? courierLng,
    bool followCourier = false,
  }) async {
    if (!isReady) return;
    final payload = jsonEncode({
      'storeLat': storeLat,
      'storeLng': storeLng,
      'destLat': destLat,
      'destLng': destLng,
      'courLat': courierLat,
      'courLng': courierLng,
      'follow': followCourier,
    });
    try {
      await _web!.runJavaScript('window.__nfNavUpdate && window.__nfNavUpdate($payload);');
    } catch (_) {}
  }

  Future<void> setRoadRoute(List<LatLng> points) async {
    if (!isReady) return;
    final arr = points
        .map((p) => {'lat': p.latitude, 'lng': p.longitude})
        .toList(growable: false);
    try {
      await _web!.runJavaScript(
        'window.__nfNavSetRoute && window.__nfNavSetRoute(${jsonEncode(arr)});',
      );
    } catch (_) {}
  }

  Future<void> focusCourier() async {
    if (!isReady) return;
    try {
      await _web!.runJavaScript('window.__nfNavFocusCourier && window.__nfNavFocusCourier();');
    } catch (_) {}
  }

  Future<void> fitAll() async {
    if (!isReady) return;
    try {
      await _web!.runJavaScript('window.__nfNavFitAll && window.__nfNavFitAll();');
    } catch (_) {}
  }

  Future<void> zoomBy(double delta) async {
    if (!isReady) return;
    try {
      await _web!.runJavaScript('window.__nfNavZoomBy && window.__nfNavZoomBy($delta);');
    } catch (_) {}
  }
}

/// Peta Google Maps Grab-style ringan khusus kurir — 1 load per sesi antar + polyline OSRM $0!
class StaffGmapCanvas extends StatefulWidget {
  const StaffGmapCanvas({
    super.key,
    required this.apiKey,
    required this.storeLat,
    required this.storeLng,
    required this.destLat,
    required this.destLng,
    this.courierLat,
    this.courierLng,
    this.routePoints = const [],
    this.followCourier = true,
    required this.controller,
    required this.onUserDrag,
    required this.onReady,
    required this.onFailure,
  });

  final String apiKey;
  final double storeLat;
  final double storeLng;
  final double destLat;
  final double destLng;
  final double? courierLat;
  final double? courierLng;
  final List<LatLng> routePoints;
  final bool followCourier;
  final StaffGmapController controller;
  final VoidCallback onUserDrag;
  final VoidCallback onReady;
  final VoidCallback onFailure;

  @override
  State<StaffGmapCanvas> createState() => _StaffGmapCanvasState();
}

class _StaffGmapCanvasState extends State<StaffGmapCanvas> {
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
        'NfNavBridge',
        onMessageReceived: (msg) {
          try {
            final raw = jsonDecode(msg.message);
            if (raw is! Map) return;
            final type = '${raw['type'] ?? ''}';
            if (type == 'ready') {
              widget.controller._markReady(_webCtrl);
              if (mounted) setState(() => _loaded = true);
              widget.onReady();
              if (widget.routePoints.length >= 2) {
                widget.controller.setRoadRoute(widget.routePoints);
              }
            } else if (type == 'drag') {
              widget.onUserDrag();
            } else if (type == 'error') {
              _failOnce();
            }
          } catch (_) {}
        },
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          onWebResourceError: (err) {
            if (!mounted || _loaded) return;
            if (err.isForMainFrame == true) _failOnce();
          },
        ),
      )
      ..loadHtmlString(_buildHtml(), baseUrl: 'https://nutrifresh.my.id/');
    widget.controller._attach(_webCtrl);
  }

  void _failOnce() {
    if (_failed) return;
    _failed = true;
    widget.onFailure();
  }

  @override
  void didUpdateWidget(covariant StaffGmapCanvas oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.courierLat != widget.courierLat ||
        oldWidget.courierLng != widget.courierLng ||
        oldWidget.destLat != widget.destLat ||
        oldWidget.destLng != widget.destLng ||
        oldWidget.followCourier != widget.followCourier) {
      widget.controller.updatePositions(
        storeLat: widget.storeLat,
        storeLng: widget.storeLng,
        destLat: widget.destLat,
        destLng: widget.destLng,
        courierLat: widget.courierLat,
        courierLng: widget.courierLng,
        followCourier: widget.followCourier,
      );
    }
    if (!identical(oldWidget.routePoints, widget.routePoints) &&
        widget.routePoints.length >= 2) {
      widget.controller.setRoadRoute(widget.routePoints);
    }
  }

  @override
  void dispose() {
    widget.controller._detach(_webCtrl);
    super.dispose();
  }

  String _buildHtml() {
    final key = Uri.encodeQueryComponent(widget.apiKey.trim());
    final initData = jsonEncode({
      'storeLat': widget.storeLat,
      'storeLng': widget.storeLng,
      'destLat': widget.destLat,
      'destLng': widget.destLng,
      'courLat': widget.courierLat,
      'courLng': widget.courierLng,
      'follow': widget.followCourier,
    });
    return '''
<!doctype html>
<html lang="id">
<head>
<meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1,user-scalable=no">
<style>html,body,#map{margin:0;padding:0;width:100%;height:100%;overflow:hidden;background:#f3f6f0;}</style>
</head>
<body>
<div id="map"></div>
<script>
  var INIT = $initData;
  function post(o){ try{ window.NfNavBridge.postMessage(JSON.stringify(o)); }catch(_){} }
  window.gm_authFailure = function(){ post({type:'error',reason:'auth'}); };
  var GRAB_STYLE = [
    {featureType:'landscape.natural',elementType:'geometry.fill',stylers:[{color:'#f5f7f5'}]},
    {featureType:'landscape.man_made',elementType:'geometry.fill',stylers:[{color:'#eef1ef'}]},
    {elementType:'labels.text.fill',stylers:[{color:'#334155'}]},
    {elementType:'labels.text.stroke',stylers:[{color:'#ffffff'},{weight:3}]},
    {featureType:'poi.park',elementType:'geometry.fill',stylers:[{color:'#dff2e2'}]},
    {featureType:'transit',stylers:[{visibility:'off'}]},
    {featureType:'road.local',elementType:'geometry.fill',stylers:[{color:'#ffffff'}]},
    {featureType:'road.local',elementType:'geometry.stroke',stylers:[{color:'#e2e8f0'}]},
    {featureType:'road.arterial',elementType:'geometry.fill',stylers:[{color:'#f1f5f9'}]},
    {featureType:'road.arterial',elementType:'geometry.stroke',stylers:[{color:'#cbd5e1'}]},
    {featureType:'road.highway',elementType:'geometry.fill',stylers:[{color:'#e6edf3'}]},
    {featureType:'water',elementType:'geometry.fill',stylers:[{color:'#cae5fb'}]}
  ];
  function badge(bg, emoji, s){
    var r = Math.floor(s/2);
    var svg = '<svg xmlns="http://www.w3.org/2000/svg" width="'+s+'" height="'+s+'" viewBox="0 0 '+s+' '+s+'">'
      +'<circle cx="'+r+'" cy="'+r+'" r="'+(r-3)+'" fill="'+bg+'" stroke="#ffffff" stroke-width="3"/>'
      +'<text x="50%" y="54%" dominant-baseline="middle" text-anchor="middle" font-size="'+Math.floor(s*0.46)+'">'+emoji+'</text></svg>';
    return { url:'data:image/svg+xml;charset=UTF-8,'+encodeURIComponent(svg), scaledSize:new google.maps.Size(s,s), anchor:new google.maps.Point(r,r) };
  }
  var map=null, storeM=null, destM=null, courM=null, halo=null, casing=null, line=null, routePts=[], lastCour=null, animId=null, didFit=false;
  function animTo(lat, lng){
    if(!courM) return;
    if(!lastCour){ lastCour={lat:lat,lng:lng}; courM.setPosition(lastCour); if(halo) halo.setCenter(lastCour); return; }
    if(animId) cancelAnimationFrame(animId);
    var fl=lastCour.lat, fn=lastCour.lng, t0=performance.now();
    function step(now){
      var t=Math.min(1,(now-t0)/850), e=1-Math.pow(1-t,3);
      lastCour={lat:fl+(lat-fl)*e, lng:fn+(lng-fn)*e};
      courM.setPosition(lastCour); if(halo) halo.setCenter(lastCour);
      if(t<1) animId=requestAnimationFrame(step);
    }
    animId=requestAnimationFrame(step);
  }
  window.__nfNavSetRoute = function(pts){
    if(!map) return;
    routePts = pts || [];
    if(routePts.length < 2){ if(casing) casing.setMap(null); if(line) line.setMap(null); return; }
    if(!casing) casing = new google.maps.Polyline({map:map, path:routePts, strokeColor:'#0F766E', strokeOpacity:0.88, strokeWeight:8, zIndex:1});
    else { casing.setPath(routePts); casing.setMap(map); }
    if(!line) line = new google.maps.Polyline({map:map, path:routePts, strokeColor:'#2DD4BF', strokeOpacity:0.98, strokeWeight:4.5, zIndex:2});
    else { line.setPath(routePts); line.setMap(map); }
    if(!didFit){ didFit=true; window.__nfNavFitAll(); }
  };
  window.__nfNavUpdate = function(d){
    if(!map || !d) return;
    INIT = Object.assign({}, INIT, d);
    var sp = {lat:d.storeLat, lng:d.storeLng};
    if(!storeM) storeM = new google.maps.Marker({map:map, position:sp, icon:badge('#1B4332','🏪',36), zIndex:2});
    else storeM.setPosition(sp);
    var dp = {lat:d.destLat, lng:d.destLng};
    if(!destM) destM = new google.maps.Marker({map:map, position:dp, icon:badge('#DC2626','🏠',42), zIndex:4});
    else destM.setPosition(dp);
    if(typeof d.courLat==='number' && typeof d.courLng==='number'){
      var cp = {lat:d.courLat, lng:d.courLng};
      if(!courM){
        halo = new google.maps.Circle({map:map, center:cp, radius:36, fillColor:'#0F766E', fillOpacity:0.18, strokeColor:'#0F766E', strokeOpacity:0.45, strokeWeight:1.5, clickable:false});
        courM = new google.maps.Marker({map:map, position:cp, icon:badge('#0F766E','🛵',44), zIndex:6});
        lastCour = cp;
      } else { animTo(d.courLat, d.courLng); }
      if(d.follow){ map.panTo(cp); if((map.getZoom()||15)<16) map.setZoom(16.5); }
    }
  };
  window.__nfNavFocusCourier = function(){ if(map && courM){ map.panTo(courM.getPosition()); map.setZoom(17); } };
  window.__nfNavFitAll = function(){
    if(!map) return;
    var b = new google.maps.LatLngBounds(), c=0;
    if(courM){ b.extend(courM.getPosition()); c++; }
    if(destM){ b.extend(destM.getPosition()); c++; }
    if(c<2 && storeM){ b.extend(storeM.getPosition()); c++; }
    if(routePts.length>=2){
      var st=Math.max(1,Math.floor(routePts.length/14));
      for(var i=0;i<routePts.length;i+=st) b.extend(routePts[i]);
    }
    if(c>=2) map.fitBounds(b, {top:120, bottom:220, left:44, right:44});
  };
  window.__nfNavZoomBy = function(d){ if(map) map.setZoom(Math.max(5, Math.min(20, (map.getZoom()||16)+d))); };
  window.__nfNavInit = function(){
    try{
      var cl = (typeof INIT.courLat==='number') ? INIT.courLat : INIT.destLat;
      var cn = (typeof INIT.courLng==='number') ? INIT.courLng : INIT.destLng;
      map = new google.maps.Map(document.getElementById('map'), {
        center:{lat:cl, lng:cn}, zoom:16, disableDefaultUI:true, gestureHandling:'greedy', styles:GRAB_STYLE
      });
      map.addListener('dragstart', function(){ post({type:'drag'}); });
      window.__nfNavUpdate(INIT);
      post({type:'ready'});
    }catch(_){ post({type:'error', reason:'init'}); }
  };
  setTimeout(function(){ if(!map) post({type:'error',reason:'timeout'}); }, 9000);
</script>
<script async defer src="https://maps.googleapis.com/maps/api/js?key=$key&language=id&region=ID&callback=__nfNavInit" onerror="post({type:'error',reason:'load'})"></script>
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
              ? const SizedBox.shrink(key: ValueKey('staff_gmap_ok'))
              : const IgnorePointer(
                  key: ValueKey('staff_gmap_load'),
                  child: ColoredBox(
                    color: Color(0xFFF3F6F0),
                    child: Center(
                      child: NfFruitMorphLoader(
                        size: 38,
                        color: NfColors.forest,
                        label: 'Memuat Peta Pengantaran...',
                      ),
                    ),
                  ),
                ),
        ),
      ],
    );
  }
}
