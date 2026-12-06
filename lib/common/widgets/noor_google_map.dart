// A drop-in replacement for google_maps_flutter's GoogleMap widget.
//
// The Google project of the apps' Maps key has no billing, so the native
// Google Maps SDK shows a grey map. This widget keeps GoogleMap's parameters
// and controller (screens are unchanged) but draws the map with flutter_map,
// using Google's map tiles served by the Noor backend with its server key
// (GET /api/v1/config/map-tiles/{z}/{x}/{y}). When Google refuses, it falls
// back to OpenStreetMap.
import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart' as fm;
import 'package:geolocator/geolocator.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart' as ll;
import 'package:sixam_mart/util/app_constants.dart';

const String _osmUrl = 'https://tile.openstreetmap.org/{z}/{x}/{y}.png';

/// Whether the backend serves Google tiles (asked once per app run).
class NoorMapTiles {
  static Future<bool>? _status;

  static String get googleUrl => '${AppConstants.baseUrl}/api/v1/config/map-tiles/{z}/{x}/{y}';

  static Future<bool> googleAvailable() {
    return _status ??= http
        .get(Uri.parse('${AppConstants.baseUrl}/api/v1/config/map-tiles/status'))
        .timeout(const Duration(seconds: 8))
        .then((r) => r.statusCode == 200 && jsonDecode(r.body)['ok'] == true)
        .catchError((_) => false);
  }
}

ll.LatLng _ll(LatLng p) => ll.LatLng(p.latitude, p.longitude);
LatLng _gm(ll.LatLng p) => LatLng(p.latitude, p.longitude);

class NoorGoogleMap extends StatefulWidget {
  const NoorGoogleMap({
    super.key,
    required this.initialCameraPosition,
    this.onMapCreated,
    this.style,
    this.compassEnabled = true,
    this.mapToolbarEnabled = true,
    this.cameraTargetBounds = CameraTargetBounds.unbounded,
    this.mapType = MapType.normal,
    this.minMaxZoomPreference = MinMaxZoomPreference.unbounded,
    this.rotateGesturesEnabled = true,
    this.scrollGesturesEnabled = true,
    this.zoomControlsEnabled = true,
    this.zoomGesturesEnabled = true,
    this.liteModeEnabled = false,
    this.tiltGesturesEnabled = true,
    this.myLocationEnabled = false,
    this.myLocationButtonEnabled = true,
    this.padding = EdgeInsets.zero,
    this.indoorViewEnabled = false,
    this.trafficEnabled = false,
    this.buildingsEnabled = true,
    this.markers = const <Marker>{},
    this.polygons = const <Polygon>{},
    this.polylines = const <Polyline>{},
    this.circles = const <Circle>{},
    this.onCameraMoveStarted,
    this.onCameraMove,
    this.onCameraIdle,
    this.onTap,
    this.onLongPress,
    this.gestureRecognizers = const <Factory<OneSequenceGestureRecognizer>>{},
  });

  final CameraPosition initialCameraPosition;
  final MapCreatedCallback? onMapCreated;
  final String? style;
  final bool compassEnabled;
  final bool mapToolbarEnabled;
  final CameraTargetBounds cameraTargetBounds;
  final MapType mapType;
  final MinMaxZoomPreference minMaxZoomPreference;
  final bool rotateGesturesEnabled;
  final bool scrollGesturesEnabled;
  final bool zoomControlsEnabled;
  final bool zoomGesturesEnabled;
  final bool liteModeEnabled;
  final bool tiltGesturesEnabled;
  final bool myLocationEnabled;
  final bool myLocationButtonEnabled;
  final EdgeInsets padding;
  final bool indoorViewEnabled;
  final bool trafficEnabled;
  final bool buildingsEnabled;
  final Set<Marker> markers;
  final Set<Polygon> polygons;
  final Set<Polyline> polylines;
  final Set<Circle> circles;
  final VoidCallback? onCameraMoveStarted;
  final CameraPositionCallback? onCameraMove;
  final VoidCallback? onCameraIdle;
  final ArgumentCallback<LatLng>? onTap;
  final ArgumentCallback<LatLng>? onLongPress;
  final Set<Factory<OneSequenceGestureRecognizer>> gestureRecognizers;

  @override
  State<NoorGoogleMap> createState() => _NoorGoogleMapState();
}

class _NoorGoogleMapState extends State<NoorGoogleMap> {
  final fm.MapController _map = fm.MapController();
  late final NoorMapController _controller = NoorMapController._(this);
  StreamSubscription<fm.MapEvent>? _events;
  Timer? _idle;
  bool _moving = false;
  bool? _google; // null while asking the backend
  int _tileErrors = 0;
  MarkerId? _infoShown;
  ll.LatLng? _me;

  @override
  void initState() {
    super.initState();
    NoorMapTiles.googleAvailable().then((ok) {
      if (mounted) setState(() => _google = ok);
    });
    if (widget.myLocationEnabled) _locate(moveTo: false);
  }

  @override
  void dispose() {
    _events?.cancel();
    _idle?.cancel();
    _controller._stopAnimation();
    super.dispose();
  }

  Future<void> _locate({required bool moveTo}) async {
    try {
      final perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) return;
      final p = await Geolocator.getCurrentPosition();
      if (!mounted) return;
      setState(() => _me = ll.LatLng(p.latitude, p.longitude));
      if (moveTo) _controller.animateCamera(CameraUpdate.newLatLng(LatLng(p.latitude, p.longitude)));
    } catch (_) {}
  }

  int _pointers = 0;
  final List<ScrollableState> _locked = [];

  void _lockScroll(bool down) {
    _pointers = math.max(0, _pointers + (down ? 1 : -1));
    if (down && _pointers == 1) {
      var ctx = context;
      ScrollableState? s;
      while ((s = Scrollable.maybeOf(ctx)) != null) {
        // ignore: invalid_use_of_protected_member
        s!.setCanDrag(false);
        _locked.add(s);
        ctx = s.context;
      }
    } else if (!down && _pointers == 0) {
      for (final s in _locked) {
        if (s.mounted) {
          final pos = s.position;
          // ignore: invalid_use_of_protected_member
          s.setCanDrag(pos.physics.shouldAcceptUserOffset(pos));
        }
      }
      _locked.clear();
    }
  }

  void _showInfo(MarkerId? id) {
    if (mounted) setState(() => _infoShown = id);
  }

  CameraPosition get _position {
    final c = _map.camera;
    return CameraPosition(target: _gm(c.center), zoom: c.zoom, bearing: c.rotation);
  }

  void _onReady() {
    _events = _map.mapEventStream.listen(_onEvent);
    widget.onMapCreated?.call(_controller);
    // Google reports an idle camera once the map is shown.
    _scheduleIdle();
  }

  void _onEvent(fm.MapEvent e) {
    if (e is fm.MapEventMoveStart || e is fm.MapEventFlingAnimationStart || e is fm.MapEventDoubleTapZoomStart) {
      if (!_moving) {
        _moving = true;
        widget.onCameraMoveStarted?.call();
      }
      _idle?.cancel();
      return;
    }
    if (e is fm.MapEventMoveEnd || e is fm.MapEventFlingAnimationEnd || e is fm.MapEventDoubleTapZoomEnd ||
        e is fm.MapEventFlingAnimationNotStarted) {
      _scheduleIdle();
      return;
    }
    if (e is fm.MapEventMove || e is fm.MapEventScrollWheelZoom) {
      widget.onCameraMove?.call(_position);
      // Moves from the controller (and the last frames of a gesture) end here.
      if (e.source != fm.MapEventSource.onDrag && e.source != fm.MapEventSource.onMultiFinger) _scheduleIdle();
    }
  }

  void _scheduleIdle() {
    _idle?.cancel();
    _idle = Timer(const Duration(milliseconds: 300), () {
      _moving = false;
      if (mounted) widget.onCameraIdle?.call();
    });
  }

  int get _flags {
    var f = fm.InteractiveFlag.none;
    if (widget.scrollGesturesEnabled) f |= fm.InteractiveFlag.drag | fm.InteractiveFlag.flingAnimation;
    if (widget.zoomGesturesEnabled) {
      f |= fm.InteractiveFlag.pinchZoom | fm.InteractiveFlag.doubleTapZoom | fm.InteractiveFlag.scrollWheelZoom;
      if (widget.scrollGesturesEnabled) f |= fm.InteractiveFlag.pinchMove;
    }
    return f;
  }

  @override
  Widget build(BuildContext context) {
    final google = _google;
    final ip = widget.initialCameraPosition;
    final map = fm.FlutterMap(
      mapController: _map,
      options: fm.MapOptions(
        initialCenter: _ll(ip.target),
        initialZoom: ip.zoom,
        minZoom: widget.minMaxZoomPreference.minZoom ?? 2,
        maxZoom: widget.minMaxZoomPreference.maxZoom ?? 21,
        interactionOptions: fm.InteractionOptions(flags: _flags),
        backgroundColor: const Color(0xFFF2EFE9),
        onMapReady: _onReady,
        onTap: (_, p) {
          if (_infoShown != null) setState(() => _infoShown = null);
          widget.onTap?.call(_gm(p));
        },
        onLongPress: widget.onLongPress == null ? null : (_, p) => widget.onLongPress!(_gm(p)),
      ),
      children: [
        if (google != null)
          fm.TileLayer(
            key: ValueKey(google && _tileErrors < 8),
            urlTemplate: google && _tileErrors < 8 ? NoorMapTiles.googleUrl : _osmUrl,
            userAgentPackageName: 'sn.noor.app',
            maxNativeZoom: google && _tileErrors < 8 ? 21 : 19,
            errorTileCallback: (_, __, ___) {
              // Many failed Google tiles (quota, network): OpenStreetMap instead.
              if (google && ++_tileErrors == 8 && mounted) setState(() {});
            },
          ),
        if (widget.polygons.isNotEmpty)
          fm.PolygonLayer(
            polygons: [
              for (final p in widget.polygons.where((p) => p.visible && p.points.length > 2))
                fm.Polygon(
                  points: p.points.map(_ll).toList(),
                  holePointsList: p.holes.map((h) => h.map(_ll).toList()).toList(),
                  color: p.fillColor,
                  borderColor: p.strokeColor,
                  borderStrokeWidth: p.strokeWidth.toDouble(),
                ),
            ],
          ),
        if (widget.circles.isNotEmpty)
          fm.CircleLayer(
            circles: [
              for (final c in widget.circles.where((c) => c.visible))
                fm.CircleMarker(
                  point: _ll(c.center),
                  radius: c.radius,
                  useRadiusInMeter: true,
                  color: c.fillColor,
                  borderColor: c.strokeColor,
                  borderStrokeWidth: c.strokeWidth.toDouble(),
                ),
            ],
          ),
        if (widget.polylines.isNotEmpty)
          fm.PolylineLayer(
            polylines: [
              for (final p in widget.polylines.where((p) => p.visible && p.points.length > 1))
                fm.Polyline(points: p.points.map(_ll).toList(), color: p.color, strokeWidth: p.width.toDouble()),
            ],
          ),
        if (_me != null)
          fm.MarkerLayer(markers: [
            fm.Marker(
              point: _me!,
              width: 22,
              height: 22,
              child: Container(
                decoration: BoxDecoration(
                  color: const Color(0xFF4285F4),
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 3),
                  boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 4)],
                ),
              ),
            ),
          ]),
        if (widget.markers.isNotEmpty)
          fm.MarkerLayer(
            markers: [
              for (final m in (widget.markers.where((m) => m.visible).toList()..sort((a, b) => a.zIndexInt.compareTo(b.zIndexInt))))
                _marker(m),
            ],
          ),
        Align(
          alignment: Alignment.bottomLeft,
          child: Padding(
            padding: EdgeInsets.only(left: 6 + widget.padding.left, bottom: 4 + widget.padding.bottom),
            child: Text(
              google == true && _tileErrors < 8 ? 'Google' : '© OpenStreetMap',
              style: const TextStyle(fontSize: 10, color: Colors.black54, fontWeight: FontWeight.w600),
            ),
          ),
        ),
      ],
    );

    final controls = <Widget>[
      if (widget.myLocationEnabled && widget.myLocationButtonEnabled)
        _RoundButton(icon: Icons.my_location, onTap: () => _locate(moveTo: true)),
      if (widget.zoomControlsEnabled && widget.zoomGesturesEnabled) ...[
        _RoundButton(icon: Icons.add, onTap: () => _controller.animateCamera(CameraUpdate.zoomIn())),
        _RoundButton(icon: Icons.remove, onTap: () => _controller.animateCamera(CameraUpdate.zoomOut())),
      ],
    ];

    return Stack(children: [
      Positioned.fill(
        // As GoogleMap's gestureRecognizers did: a map inside a scrolling page
        // takes the drags instead of the page while a finger is on it.
        child: widget.gestureRecognizers.isEmpty
            ? map
            : Listener(
                onPointerDown: (_) => _lockScroll(true),
                onPointerUp: (_) => _lockScroll(false),
                onPointerCancel: (_) => _lockScroll(false),
                child: map,
              ),
      ),
      if (controls.isNotEmpty)
        Positioned(
          right: 10 + widget.padding.right,
          bottom: 24 + widget.padding.bottom,
          child: Column(mainAxisSize: MainAxisSize.min, children: controls),
        ),
    ]);
  }

  fm.Marker _marker(Marker m) {
    final icon = _MarkerIcon.of(m.icon);
    final size = icon.size ?? const Size(40, 40);
    final showInfo = _infoShown == m.markerId && (m.infoWindow.title?.isNotEmpty ?? false);
    final anchor = m.anchor; // (0..1, 0..1), top-left origin
    // flutter_map aligns the marker box around the point: express the anchor as that alignment.
    final align = Alignment(1 - 2 * anchor.dx, 1 - 2 * anchor.dy);
    Widget child = icon.build(size);
    if (m.rotation != 0) child = Transform.rotate(angle: m.rotation * math.pi / 180, child: child);
    child = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        m.onTap?.call();
        if (m.infoWindow.title?.isNotEmpty ?? false) setState(() => _infoShown = showInfo ? null : m.markerId);
      },
      child: child,
    );
    if (showInfo) {
      child = Stack(clipBehavior: Clip.none, alignment: Alignment.center, children: [
        child,
        Positioned(
          bottom: size.height + 4,
          child: _InfoBubble(title: m.infoWindow.title!, snippet: m.infoWindow.snippet),
        ),
      ]);
    }
    if (!icon.ready) {
      icon.resolve().then((_) {
        if (mounted) setState(() {});
      });
    }
    return fm.Marker(point: _ll(m.position), width: size.width, height: size.height, alignment: align, child: child);
  }
}

/// GoogleMapController's interface, driving the flutter_map camera.
class NoorMapController implements GoogleMapController {
  NoorMapController._(this._state);

  final _NoorGoogleMapState _state;
  Timer? _anim;

  fm.MapCamera get _camera => _state._map.camera;

  void _stopAnimation() => _anim?.cancel();

  /// Where the camera goes for [update], from the current camera.
  static ll.LatLng _p(Object? j) {
    final l = j as List;
    return ll.LatLng((l[0] as num).toDouble(), (l[1] as num).toDouble());
  }

  /// Where the camera goes for [update], from the current camera (read from its public JSON form).
  (ll.LatLng, double)? _target(CameraUpdate update) {
    final c = _camera;
    final j = update.toJson() as List;
    final num0 = j.length > 1 && j[1] is num ? (j[1] as num).toDouble() : 0.0;
    switch (j[0]) {
      case 'newLatLng':
        return (_p(j[1]), c.zoom);
      case 'newLatLngZoom':
        return (_p(j[1]), (j[2] as num).toDouble());
      case 'newCameraPosition':
        final m = j[1] as Map;
        return (_p(m['target']), (m['zoom'] as num?)?.toDouble() ?? c.zoom);
      case 'newLatLngBounds':
        final b = j[1] as List;
        final fit = fm.CameraFit.bounds(
          bounds: fm.LatLngBounds(_p(b[0]), _p(b[1])),
          padding: EdgeInsets.all((j[2] as num).toDouble()),
        ).fit(c);
        return (fit.center, fit.zoom);
      case 'zoomTo':
        return (c.center, num0);
      case 'zoomIn':
        return (c.center, c.zoom + 1);
      case 'zoomOut':
        return (c.center, c.zoom - 1);
      case 'zoomBy':
        return (c.center, c.zoom + num0);
      case 'scrollBy':
        final p = c.projectAtZoom(c.center) + Offset((j[1] as num).toDouble(), (j[2] as num).toDouble());
        return (c.unprojectAtZoom(p), c.zoom);
    }
    return null;
  }

  double _clampZoom(double z) {
    final p = _state.widget.minMaxZoomPreference;
    return z.clamp(p.minZoom ?? 2, p.maxZoom ?? 21).toDouble();
  }

  @override
  Future<void> moveCamera(CameraUpdate cameraUpdate) async {
    final t = _target(cameraUpdate);
    if (t == null || !_state.mounted) return;
    _anim?.cancel();
    _state._map.move(t.$1, _clampZoom(t.$2));
  }

  @override
  Future<void> animateCamera(CameraUpdate cameraUpdate, {Duration? duration}) async {
    final t = _target(cameraUpdate);
    if (t == null || !_state.mounted) return;
    _anim?.cancel();
    final from = _camera;
    final to = (t.$1, _clampZoom(t.$2));
    final total = (duration ?? const Duration(milliseconds: 450)).inMilliseconds;
    final start = DateTime.now();
    final done = Completer<void>();
    _anim = Timer.periodic(const Duration(milliseconds: 16), (timer) {
      if (!_state.mounted) {
        timer.cancel();
        if (!done.isCompleted) done.complete();
        return;
      }
      final k = total <= 0 ? 1.0 : math.min(1.0, DateTime.now().difference(start).inMilliseconds / total);
      final e = Curves.easeInOut.transform(k);
      final lat = from.center.latitude + (to.$1.latitude - from.center.latitude) * e;
      final lng = from.center.longitude + (to.$1.longitude - from.center.longitude) * e;
      _state._map.move(ll.LatLng(lat, lng), from.zoom + (to.$2 - from.zoom) * e);
      if (k >= 1) {
        timer.cancel();
        if (!done.isCompleted) done.complete();
      }
    });
    return done.future;
  }

  @override
  Future<LatLngBounds> getVisibleRegion() async {
    final b = _camera.visibleBounds;
    return LatLngBounds(southwest: LatLng(b.south, b.west), northeast: LatLng(b.north, b.east));
  }

  @override
  Future<double> getZoomLevel() async => _camera.zoom;

  @override
  Future<ScreenCoordinate> getScreenCoordinate(LatLng latLng) async {
    final o = _camera.latLngToScreenOffset(_ll(latLng));
    return ScreenCoordinate(x: o.dx.round(), y: o.dy.round());
  }

  @override
  Future<LatLng> getLatLng(ScreenCoordinate screenCoordinate) async =>
      _gm(_camera.screenOffsetToLatLng(Offset(screenCoordinate.x.toDouble(), screenCoordinate.y.toDouble())));

  @override
  Future<void> showMarkerInfoWindow(MarkerId markerId) async => _state._showInfo(markerId);

  @override
  Future<void> hideMarkerInfoWindow(MarkerId markerId) async {
    if (_state._infoShown == markerId) _state._showInfo(null);
  }

  @override
  Future<bool> isMarkerInfoWindowShown(MarkerId markerId) async => _state._infoShown == markerId;

  @override
  Future<void> setMapStyle(String? mapStyle) async {}

  @override
  Future<String?> getStyleError() async => null;

  @override
  Future<Uint8List?> takeSnapshot() async => null;

  @override
  Future<void> clearTileCache(TileOverlayId tileOverlayId) async {}

  @override
  void dispose() => _anim?.cancel();

  @override
  int get mapId => identityHashCode(this);

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

/// A marker's picture, from any kind of BitmapDescriptor, with its size in logical pixels.
class _MarkerIcon {
  _MarkerIcon._(this.key, this.descriptor);

  static final Map<Object, _MarkerIcon> _cache = {};

  final Object key;
  final BitmapDescriptor descriptor;
  Size? size;
  bool ready = false;
  Future<void>? _resolving;
  Uint8List? bytes;
  String? asset;
  double? hue;

  double? _ratio;

  static _MarkerIcon of(BitmapDescriptor d) {
    final j = d.toJson() as List;
    final Object key;
    final a = j.length > 1 ? j[1] : null;
    if (a is Map) {
      key = Object.hash(j[0], a['byteData'] != null ? identityHashCode(a['byteData']) : a['assetName'], a['width'], a['height']);
    } else if (a is Uint8List) {
      key = identityHashCode(a);
    } else {
      key = Object.hashAll(j.whereType<Object>().map((e) => e is List ? e.join(',') : e));
    }
    return _cache.putIfAbsent(key, () => _MarkerIcon._(key, d).._init(j));
  }

  Size? _sizeOf(Map m) {
    final w = (m['width'] as num?)?.toDouble();
    final h = (m['height'] as num?)?.toDouble();
    return (w != null || h != null) ? Size(w ?? h!, h ?? w!) : null;
  }

  void _init(List j) {
    switch (j[0]) {
      case 'bytes': // BytesMapBitmap
        final m = j[1] as Map;
        bytes = m['byteData'] as Uint8List;
        _ratio = (m['imagePixelRatio'] as num?)?.toDouble();
        size = _sizeOf(m);
      case 'asset': // AssetMapBitmap
        final m = j[1] as Map;
        asset = m['assetName'] as String;
        _ratio = (m['imagePixelRatio'] as num?)?.toDouble() ?? 1;
        size = _sizeOf(m);
      case 'fromBytes':
        bytes = j[1] as Uint8List;
        if (j.length > 2 && j[2] is List) size = Size(((j[2] as List)[0] as num).toDouble(), ((j[2] as List)[1] as num).toDouble());
      case 'fromAssetImage':
        asset = j[1] as String;
        _ratio = 1;
        if (j.length > 3 && j[3] is List) size = Size(((j[3] as List)[0] as num).toDouble(), ((j[3] as List)[1] as num).toDouble());
      case 'fromAsset':
        asset = j[1] as String;
        _ratio = 1;
      default: // defaultMarker [hue]
        hue = j.length > 1 && j[1] is num ? (j[1] as num).toDouble() : 0;
        size = const Size(44, 44);
    }
    ready = size != null;
  }

  /// Reads the picture's own size when the descriptor gave none.
  Future<void> resolve() => _resolving ??= () async {
        try {
          final data = bytes ?? (asset != null ? (await rootBundle.load(asset!)).buffer.asUint8List() : null);
          if (data != null) {
            final codec = await ui.instantiateImageCodec(data);
            final frame = await codec.getNextFrame();
            final ratio = _ratio ?? ui.PlatformDispatcher.instance.views.first.devicePixelRatio;
            size = Size(frame.image.width / ratio, frame.image.height / ratio);
            frame.image.dispose();
          }
        } catch (_) {}
        size ??= const Size(40, 40);
        ready = true;
      }();

  Widget build(Size s) {
    if (bytes != null) return Image.memory(bytes!, width: s.width, height: s.height, fit: BoxFit.contain, gaplessPlayback: true);
    if (asset != null) return Image.asset(asset!, width: s.width, height: s.height, fit: BoxFit.contain);
    final color = HSVColor.fromAHSV(1, (hue ?? 0) % 360, 0.85, 0.9).toColor();
    return Icon(Icons.location_on, size: s.height, color: color, shadows: const [Shadow(color: Colors.black38, blurRadius: 3)]);
  }
}

class _InfoBubble extends StatelessWidget {
  const _InfoBubble({required this.title, this.snippet});

  final String title;
  final String? snippet;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(maxWidth: 220),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
        boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 6)],
      ),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: Colors.black87), textAlign: TextAlign.center),
        if (snippet?.isNotEmpty ?? false)
          Text(snippet!, style: const TextStyle(fontSize: 12, color: Colors.black54), textAlign: TextAlign.center),
      ]),
    );
  }
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({required this.icon, required this.onTap});

  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Material(
        color: Colors.white,
        shape: const CircleBorder(),
        elevation: 3,
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(width: 40, height: 40, child: Icon(icon, size: 20, color: Colors.black87)),
        ),
      ),
    );
  }
}
