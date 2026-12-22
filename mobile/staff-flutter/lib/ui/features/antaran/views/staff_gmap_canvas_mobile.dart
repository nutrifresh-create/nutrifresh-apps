import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../../../core/motion/nf_motion.dart';
import '../../../../core/theme/nutrifresh_theme.dart';
import '../../../../core/widgets/nf_fruit_loader.dart';

/// Controller peta navigasi modern di dalam aplikasi Staff (Android/iOS):
/// **OpenFreeMap Bright Vector 60 FPS (Rp 0)** atau Google Maps + polyline OSRM gratis!
class StaffGmapController {
  WebViewController? _web;
  bool _ready = false;
  String _engine = 'openfreemap';
  bool get isReady => _ready && _web != null;
  bool get isGoogleEngine => _ready && _engine == 'google';

  void _attach(WebViewController c) => _web = c;
  void _markReady(WebViewController c, {String engine = 'openfreemap'}) {
    if (_web == c) {
      _ready = true;
      _engine = engine;
    }
  }

  void _detach(WebViewController c) {
    if (_web != c) return;
    _web = null;
    _ready = false;
    _engine = 'openfreemap';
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

/// Peta Pengantaran Kurir Dual-Engine (**OpenFreeMap Bright Vector 60 FPS** Rp 0 / Google Maps) + OSRM!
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
    this.onEngineChanged,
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
  final ValueChanged<String>? onEngineChanged;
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
              final eng = '${raw['engine'] ?? 'openfreemap'}';
              widget.controller._markReady(_webCtrl, engine: eng);
              widget.onEngineChanged?.call(eng);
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
    final cleanKey = widget.apiKey.trim();
    final key = Uri.encodeQueryComponent(cleanKey);
    final hasKey = cleanKey.isNotEmpty ? 'true' : 'false';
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
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1,user-scalable=no">
<style>
  html,body,#map{margin:0;padding:0;width:100%;height:100%;overflow:hidden;background:#f3f6f0;font-family:-apple-system,BlinkMacSystemFont,'Segoe UI',Roboto,sans-serif;}
  .nf-pin{display:flex;align-items:center;justify-content:center;border-radius:999px;border:3px solid #fff;box-shadow:0 4px 12px rgba(0,0,0,0.28);user-select:none;}
  .nf-cour-wrap{position:relative;width:44px;height:44px;display:flex;align-items:center;justify-content:center;}
  .nf-cour-pulse{position:absolute;inset:-10px;border-radius:999px;background:rgba(15,118,110,0.22);border:1.5px solid rgba(15,118,110,0.52);animation:nfPulse 2s ease-out infinite;}
  @keyframes nfPulse{0%{transform:scale(0.75);opacity:0.95;}100%{transform:scale(1.45);opacity:0;}}
</style>
</head>
<body>
<div id="map"></div>
<script>
  var INIT = $initData;
  var HAS_GKEY = $hasKey;
  var GKEY_ENC = '$key';
  var engine = 'none', ofmBooted = false, readyPosted = false;
  function post(o){ try{ window.NfNavBridge.postMessage(JSON.stringify(o)); }catch(_){} }

  var map=null, mlMap=null, mlLoaded=false;
  var storeM=null, destM=null, courM=null, halo=null, casing=null, line=null;
  var mlStore=null, mlDest=null, mlCour=null;
  var routePts=[], lastCour=null, animId=null, didFit=false;

  function makeDomPin(bg, emoji, s, pulse){
    if(pulse){
      var w=document.createElement('div'); w.className='nf-cour-wrap';
      var p=document.createElement('div'); p.className='nf-cour-pulse';
      var d=document.createElement('div'); d.className='nf-pin';
      d.style.width=s+'px'; d.style.height=s+'px'; d.style.background=bg; d.style.fontSize=Math.floor(s*0.48)+'px'; d.textContent=emoji;
      w.appendChild(p); w.appendChild(d); return w;
    }
    var el=document.createElement('div'); el.className='nf-pin';
    el.style.width=s+'px'; el.style.height=s+'px'; el.style.background=bg; el.style.fontSize=Math.floor(s*0.48)+'px'; el.textContent=emoji;
    return el;
  }

  function animTo(lat, lng){
    if(engine==='openfreemap' && mlCour){
      if(!lastCour){ lastCour={lat:lat,lng:lng}; mlCour.setLngLat([lng,lat]); return; }
      if(animId) cancelAnimationFrame(animId);
      var fl=lastCour.lat, fn=lastCour.lng, t0=performance.now();
      function stepM(now){
        var t=Math.min(1,(now-t0)/850), e=1-Math.pow(1-t,3);
        lastCour={lat:fl+(lat-fl)*e, lng:fn+(lng-fn)*e};
        mlCour.setLngLat([lastCour.lng, lastCour.lat]);
        if(t<1) animId=requestAnimationFrame(stepM);
      }
      animId=requestAnimationFrame(stepM);
      return;
    }
    if(!courM) return;
    if(!lastCour){ lastCour={lat:lat,lng:lng}; courM.setPosition(lastCour); if(halo) halo.setCenter(lastCour); return; }
    if(animId) cancelAnimationFrame(animId);
    var fl2=lastCour.lat, fn2=lastCour.lng, t1=performance.now();
    function stepG(now){
      var t=Math.min(1,(now-t1)/850), e=1-Math.pow(1-t,3);
      lastCour={lat:fl2+(lat-fl2)*e, lng:fn2+(lng-fn2)*e};
      courM.setPosition(lastCour); if(halo) halo.setCenter(lastCour);
      if(t<1) animId=requestAnimationFrame(stepG);
    }
    animId=requestAnimationFrame(stepG);
  }

  window.__nfNavSetRoute = function(pts){
    routePts = pts || [];
    if(engine==='openfreemap' && mlMap && mlLoaded){
      var coords = routePts.map(function(p){ return [p.lng, p.lat]; });
      var data = { type:'Feature', geometry:{ type:'LineString', coordinates: coords } };
      var src = mlMap.getSource('nf-nav-route');
      if(src){ src.setData(data); }
      else {
        mlMap.addSource('nf-nav-route', { type:'geojson', data: data });
        mlMap.addLayer({ id:'nf-nav-casing', type:'line', source:'nf-nav-route', layout:{'line-join':'round','line-cap':'round'}, paint:{'line-color':'#0F766E','line-width':8.5,'line-opacity':0.88} });
        mlMap.addLayer({ id:'nf-nav-line', type:'line', source:'nf-nav-route', layout:{'line-join':'round','line-cap':'round'}, paint:{'line-color':'#2DD4BF','line-width':4.5,'line-opacity':0.98} });
      }
      if(!didFit && coords.length>=2){ didFit=true; window.__nfNavFitAll(); }
      return;
    }
    if(!map) return;
    if(routePts.length < 2){ if(casing) casing.setMap(null); if(line) line.setMap(null); return; }
    if(!casing) casing = new google.maps.Polyline({map:map, path:routePts, strokeColor:'#0F766E', strokeOpacity:0.88, strokeWeight:8, zIndex:1});
    else { casing.setPath(routePts); casing.setMap(map); }
    if(!line) line = new google.maps.Polyline({map:map, path:routePts, strokeColor:'#2DD4BF', strokeOpacity:0.98, strokeWeight:4.5, zIndex:2});
    else { line.setPath(routePts); line.setMap(map); }
    if(!didFit){ didFit=true; window.__nfNavFitAll(); }
  };

  window.__nfNavUpdate = function(d){
    if(!d) return;
    INIT = Object.assign({}, INIT, d);
    if(engine==='openfreemap' && mlMap && mlLoaded){
      if(!mlStore) mlStore = new maplibregl.Marker({element:makeDomPin('#1B4332','🏪',34,false)}).setLngLat([d.storeLng, d.storeLat]).addTo(mlMap);
      else mlStore.setLngLat([d.storeLng, d.storeLat]);
      if(!mlDest) mlDest = new maplibregl.Marker({element:makeDomPin('#DC2626','🏠',40,false)}).setLngLat([d.destLng, d.destLat]).addTo(mlMap);
      else mlDest.setLngLat([d.destLng, d.destLat]);
      if(typeof d.courLat==='number' && typeof d.courLng==='number'){
        if(!mlCour){
          mlCour = new maplibregl.Marker({element:makeDomPin('#0F766E','🛵',42,true)}).setLngLat([d.courLng, d.courLat]).addTo(mlMap);
          lastCour={lat:d.courLat, lng:d.courLng};
        } else { animTo(d.courLat, d.courLng); }
        if(d.follow){ mlMap.easeTo({center:[d.courLng, d.courLat], zoom:Math.max(16.2, mlMap.getZoom()||15.5), duration:420}); }
      }
      return;
    }
    if(!map) return;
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

  window.__nfNavFocusCourier = function(){
    if(engine==='openfreemap' && mlMap && mlCour){ mlMap.easeTo({center:mlCour.getLngLat(), zoom:16.8, duration:420}); return; }
    if(map && courM){ map.panTo(courM.getPosition()); map.setZoom(17); }
  };

  window.__nfNavFitAll = function(){
    if(engine==='openfreemap' && mlMap && mlLoaded){
      var b = new maplibregl.LngLatBounds(), c=0;
      if(mlCour){ b.extend(mlCour.getLngLat()); c++; }
      if(mlDest){ b.extend(mlDest.getLngLat()); c++; }
      if(c<2 && mlStore){ b.extend(mlStore.getLngLat()); c++; }
      if(routePts.length>=2){
        var st=Math.max(1,Math.floor(routePts.length/14));
        for(var j=0;j<routePts.length;j+=st) b.extend([routePts[j].lng, routePts[j].lat]);
      }
      if(c>=2) mlMap.fitBounds(b, {padding:{top:120, bottom:220, left:44, right:44}, duration:480});
      return;
    }
    if(!map) return;
    var b2 = new google.maps.LatLngBounds(), c2=0;
    if(courM){ b2.extend(courM.getPosition()); c2++; }
    if(destM){ b2.extend(destM.getPosition()); c2++; }
    if(c2<2 && storeM){ b2.extend(storeM.getPosition()); c2++; }
    if(routePts.length>=2){
      var st2=Math.max(1,Math.floor(routePts.length/14));
      for(var i=0;i<routePts.length;i+=st2) b2.extend(routePts[i]);
    }
    if(c2>=2) map.fitBounds(b2, {top:120, bottom:220, left:44, right:44});
  };

  window.__nfNavZoomBy = function(d){
    if(engine==='openfreemap' && mlMap){ mlMap.zoomTo(Math.max(5, Math.min(19.5, (mlMap.getZoom()||15.8)+d)), {duration:240}); return; }
    if(map) map.setZoom(Math.max(5, Math.min(20, (map.getZoom()||16)+d)));
  };

  function bootOfm(){
    if(ofmBooted) return;
    ofmBooted = true; engine = 'openfreemap'; map = null;
    var el=document.getElementById('map'); if(el) el.innerHTML='';
    var lk=document.createElement('link'); lk.rel='stylesheet'; lk.href='https://unpkg.com/maplibre-gl@4.7.1/dist/maplibre-gl.css'; document.head.appendChild(lk);
    function start(){
      try{
        if(!window.maplibregl || (typeof maplibregl.supported==='function' && !maplibregl.supported())){ post({type:'error',reason:'nowebgl'}); return; }
        var cl = (typeof INIT.courLat==='number') ? INIT.courLat : INIT.destLat;
        var cn = (typeof INIT.courLng==='number') ? INIT.courLng : INIT.destLng;
        mlMap = new maplibregl.Map({ container:'map', style:'https://tiles.openfreemap.org/styles/bright', center:[cn,cl], zoom:15.8, maxZoom:19.5, minZoom:5, pitchWithRotate:false, dragRotate:false, attributionControl:false });
        mlMap.touchZoomRotate.disableRotation();
        mlMap.on('dragstart', function(){ post({type:'drag'}); });
        mlMap.on('load', function(){
          mlLoaded = true;
          window.__nfNavUpdate(INIT);
          if(!readyPosted){ readyPosted=true; post({type:'ready', engine:'openfreemap'}); }
        });
        setTimeout(function(){ if(!readyPosted) post({type:'error',reason:'ofm_timeout'}); }, 11000);
      }catch(_){ post({type:'error',reason:'ofm_init'}); }
    }
    var s=document.createElement('script'); s.src='https://unpkg.com/maplibre-gl@4.7.1/dist/maplibre-gl.js'; s.onload=start;
    s.onerror=function(){ var s2=document.createElement('script'); s2.src='https://cdn.jsdelivr.net/npm/maplibre-gl@4.7.1/dist/maplibre-gl.js'; s2.onload=start; s2.onerror=function(){ post({type:'error',reason:'ml_cdn'}); }; document.head.appendChild(s2); };
    document.head.appendChild(s);
  }

  var GRAB_STYLE = [
    {featureType:'landscape.natural',elementType:'geometry.fill',stylers:[{color:'#f5f7f5'}]},
    {featureType:'landscape.man_made',elementType:'geometry.fill',stylers:[{color:'#eef1ef'}]},
    {elementType:'labels.text.fill',stylers:[{color:'#334155'}]},
    {elementType:'labels.text.stroke',stylers:[{color:'#ffffff'},{weight:3}]},
    {featureType:'poi.park',elementType:'geometry.fill',stylers:[{color:'#dff2e2'}]},
    {featureType:'transit',stylers:[{visibility:'off'}]},
    {featureType:'road.local',elementType:'geometry.fill',stylers:[{color:'#ffffff'}]},
    {featureType:'road.arterial',elementType:'geometry.fill',stylers:[{color:'#f1f5f9'}]},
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

  window.gm_authFailure = function(){ bootOfm(); };
  window.__nfNavInit = function(){
    if(ofmBooted) return;
    try{
      engine = 'google';
      var cl = (typeof INIT.courLat==='number') ? INIT.courLat : INIT.destLat;
      var cn = (typeof INIT.courLng==='number') ? INIT.courLng : INIT.destLng;
      map = new google.maps.Map(document.getElementById('map'), { center:{lat:cl, lng:cn}, zoom:16, disableDefaultUI:true, gestureHandling:'greedy', styles:GRAB_STYLE });
      map.addListener('dragstart', function(){ post({type:'drag'}); });
      window.__nfNavUpdate(INIT);
      readyPosted = true;
      post({type:'ready', engine:'google'});
    }catch(_){ bootOfm(); }
  };

  if(HAS_GKEY && GKEY_ENC){
    var gs=document.createElement('script'); gs.async=true; gs.defer=true;
    gs.src='https://maps.googleapis.com/maps/api/js?key='+GKEY_ENC+'&language=id&region=ID&callback=__nfNavInit';
    gs.onerror=function(){ bootOfm(); };
    document.head.appendChild(gs);
    setTimeout(function(){ if(!map && !ofmBooted) bootOfm(); }, 6500);
  } else {
    bootOfm();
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
