import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:iconsax/iconsax.dart';
import 'package:maplibre_gl/maplibre_gl.dart';

import '../../../../components/atoms/app_icon.dart';
import '../../../../components/atoms/app_avatar.dart';
import '../../../../components/atoms/iconsax_solid_paths.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_typography.dart';
import '../../data/tomtom_palette.dart';
import '../../data/itinerary_entry.dart';
import '../../data/tomtom_service.dart';

/// One pin on an [ItineraryMap].
class ItineraryMapPin {
  final String id;
  final double latitude;
  final double longitude;
  final String? label;
  final ItineraryEntryType? badgeType;
  final Color? color;
  final IconData? icon;
  final bool showLabel;
  final double opacity;
  final bool neobrutalist;
  final bool isMember;
  final String? avatarUrl;

  const ItineraryMapPin({
    required this.id,
    required this.latitude,
    required this.longitude,
    this.label,
    this.badgeType,
    this.color,
    this.icon,
    this.showLabel = false,
    this.opacity = 1,
    this.neobrutalist = false,
    this.isMember = false,
    this.avatarUrl,
  });
}

/// TomTom map with the existing pins, used by location search, Confirm
/// Location and View in Map. The highlighted pin is drawn larger and labelled.
class ItineraryMapRoute {
  const ItineraryMapRoute({
    required this.id,
    required this.points,
    required this.color,
  });
  final String id;
  final List<LatLng> points;
  final Color color;
}

class ItineraryMap extends StatefulWidget {
  static const focusedRouteColor = Color(0xFF0B2D6B);

  /// Set to `false` in widget tests, which can't fetch map tiles.
  static bool showTiles = true;

  final double centerLatitude;
  final double centerLongitude;
  final double zoom;

  /// Move the camera again even if the requested center has not changed.
  final int cameraRevision;
  final EdgeInsets routePadding;
  final List<ItineraryMapPin> pins;
  final String? highlightedId;
  final ItineraryEntryType? entryType;
  final ValueChanged<ItineraryMapPin>? onPinTap;
  final TomTomService? service;

  /// Real route geometry in geographic coordinates; empty removes the overlay.
  final List<LatLng> route;
  final Color routeColor;
  final List<ItineraryMapRoute> memberRoutes;

  const ItineraryMap({
    super.key,
    required this.centerLatitude,
    required this.centerLongitude,
    this.zoom = 14,
    this.cameraRevision = 0,
    this.routePadding = const EdgeInsets.fromLTRB(36, 70, 36, 36),
    this.pins = const [],
    this.highlightedId,
    this.entryType,
    this.onPinTap,
    this.service,
    this.route = const [],
    this.routeColor = focusedRouteColor,
    this.memberRoutes = const [],
  });

  @override
  State<ItineraryMap> createState() => _ItineraryMapState();
}

class _ItineraryMapState extends State<ItineraryMap>
    with WidgetsBindingObserver {
  late final _service = widget.service ?? TomTomService.fromEnvironment();
  late Future<String> _style = _loadStyle();

  Future<String> _loadStyle() {
    final future = _service.mapStyle(
      transform: (style) {
        applyAnoTaraPalette(style);
        filterMapPlaceBadges(style, widget.entryType);
      },
    );
    // A retry starts before the next build attaches FutureBuilder. Handle early
    // failures immediately while retaining the error for its error/retry UI.
    unawaited(
      future.then<void>((_) {}, onError: (Object _, StackTrace stackTrace) {}),
    );
    return future;
  }

  late Future<String> _caption = _safeCaption();
  MapLibreMapController? _controller;
  Map<String, Offset> _positions = {};
  bool _ready = false;
  int _projectionGeneration = 0;
  bool _projectionScheduled = false;
  int _mapGeneration = 0;
  bool _routeSourceReady = false;
  bool _syncingRoute = false;
  bool _routePending = false;
  bool _fitRoutePending = false;

  Future<void> _syncRoute() async {
    _routePending = true;
    if (_syncingRoute || !_ready || _controller == null) return;
    if (!_routeSourceReady &&
        widget.route.isEmpty &&
        widget.memberRoutes.isEmpty) {
      return;
    }
    _syncingRoute = true;
    final controller = _controller!;
    try {
      while (_routePending && mounted && _ready && controller == _controller) {
        _routePending = false;
        final source = <String, dynamic>{
          'type': 'FeatureCollection',
          'features': [
            for (final route in widget.memberRoutes)
              if (route.points.length >= 2)
                {
                  'type': 'Feature',
                  'id': route.id,
                  'properties': {
                    'color':
                        '#${(route.color.toARGB32() & 0xffffff).toRadixString(16).padLeft(6, '0')}',
                  },
                  'geometry': {
                    'type': 'LineString',
                    'coordinates': [
                      for (final p in route.points) [p.longitude, p.latitude],
                    ],
                  },
                },
            // Draw the active directions last so they stay above other routes.
            if (widget.route.length >= 2)
              {
                'type': 'Feature',
                'properties': <String, dynamic>{
                  'color':
                      '#${(widget.routeColor.toARGB32() & 0xffffff).toRadixString(16).padLeft(6, '0')}',
                },
                'geometry': {
                  'type': 'LineString',
                  'coordinates': [
                    for (final p in widget.route) [p.longitude, p.latitude],
                  ],
                },
              },
          ],
        };
        if (!_routeSourceReady) {
          await controller.addGeoJsonSource('trip-meeting-route', source);
          await controller.addLineLayer(
            'trip-meeting-route',
            'trip-meeting-route-line',
            const LineLayerProperties(
              lineColor: ['get', 'color'],
              lineWidth: 5,
              lineOpacity: 0.9,
            ),
          );
          _routeSourceReady = true;
        } else {
          await controller.setGeoJsonSource('trip-meeting-route', source);
        }
        if (_fitRoutePending && widget.route.length >= 2) {
          _fitRoutePending = false;
          final points = widget.route;
          final south = points.map((p) => p.latitude).reduce(math.min);
          final north = points.map((p) => p.latitude).reduce(math.max);
          final west = points.map((p) => p.longitude).reduce(math.min);
          final east = points.map((p) => p.longitude).reduce(math.max);
          await controller.animateCamera(
            CameraUpdate.newLatLngBounds(
              LatLngBounds(
                southwest: LatLng(south - 0.001, west - 0.001),
                northeast: LatLng(north + 0.001, east + 0.001),
              ),
              left: widget.routePadding.left,
              right: widget.routePadding.right,
              top: widget.routePadding.top,
              bottom: widget.routePadding.bottom,
            ),
          );
        }
      }
    } catch (_) {
      // A native map can be replaced/disposed during a style/network recovery.
    } finally {
      _syncingRoute = false;
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  // A successful style fetch proves TomTom is reachable. Android's native map
  // can still retain an offline state after Wi-Fi/network changes; let it make
  // real requests again rather than waiting for an OS connectivity probe.
  Future<void> _resumeRequests(MapLibreMapController controller) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await controller.forceOnlineMode();
    } catch (_) {
      // Recovery is best effort; an older native build may lack this method.
    }
  }

  void _retry() {
    setState(() {
      _ready = false;
      _controller = null;
      _positions = {};
      _projectionGeneration++;
      _mapGeneration++;
      _routeSourceReady = false;
      _style = _loadStyle();
      _caption = _safeCaption();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed || !ItineraryMap.showTiles) return;
    final controller = _controller;
    if (controller != null) {
      unawaited(_resumeRequests(controller));
    } else {
      // Do not leave a failed Future cached after returning from Wi-Fi settings.
      _retry();
    }
  }

  Future<String> _safeCaption() async {
    try {
      return await _service.copyrightCaption();
    } catch (_) {
      return '©TomTom, ©OpenStreetMap';
    }
  }

  @override
  void didUpdateWidget(ItineraryMap old) {
    super.didUpdateWidget(old);
    if (old.entryType != widget.entryType) {
      _ready = false;
      _style = _loadStyle();
    }
    final moved =
        old.centerLatitude != widget.centerLatitude ||
        old.centerLongitude != widget.centerLongitude ||
        old.zoom != widget.zoom ||
        old.cameraRevision != widget.cameraRevision;
    if (moved && _ready && _controller != null) {
      _controller!.moveCamera(
        CameraUpdate.newLatLngZoom(
          LatLng(widget.centerLatitude, widget.centerLongitude),
          widget.zoom,
        ),
      );
    }
    if (_ready && !_samePinLocations(old.pins, widget.pins)) {
      _scheduleProjection();
    }
    if (!_samePoints(old.route, widget.route) ||
        old.routeColor != widget.routeColor ||
        !_sameRoutes(old.memberRoutes, widget.memberRoutes)) {
      if (old.route.isEmpty && widget.route.isNotEmpty) _fitRoutePending = true;
      unawaited(_syncRoute());
    }
  }

  void _scheduleProjection() {
    _projectionGeneration++;
    if (_projectionScheduled || !_ready) return;
    _projectionScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _projectionScheduled = false;
      if (mounted) _projectPins();
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  Future<void> _projectPins() async {
    final controller = _controller;
    if (controller == null || !_ready) return;
    final token = ++_projectionGeneration;
    final pins = List<ItineraryMapPin>.of(widget.pins);
    if (pins.isEmpty) {
      if (_positions.isNotEmpty && mounted) setState(() => _positions = {});
      return;
    }
    try {
      final points = await controller.toScreenLocationBatch(
        pins.map((pin) => LatLng(pin.latitude, pin.longitude)),
      );
      if (!mounted ||
          token != _projectionGeneration ||
          pins.length != points.length) {
        return;
      }
      // Android's native projection returns physical pixels; Flutter uses
      // logical pixels. Web and iOS already report logical coordinates.
      final scale = !kIsWeb && defaultTargetPlatform == TargetPlatform.android
          ? MediaQuery.devicePixelRatioOf(context)
          : 1.0;
      final positions = {
        for (var i = 0; i < pins.length; i++)
          pins[i].id: Offset(
            points[i].x.toDouble() / scale,
            points[i].y.toDouble() / scale,
          ),
      };
      if (!mapEquals(_positions, positions)) {
        setState(() => _positions = positions);
      }
    } catch (_) {
      // A map may be disposed while a projection request is in flight.
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _projectionGeneration++;
    if (widget.service == null) _service.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pins = [...widget.pins]
      // Draw the highlighted pin last so it sits on top.
      ..sort(
        (a, b) => (a.id == widget.highlightedId ? 1 : 0).compareTo(
          b.id == widget.highlightedId ? 1 : 0,
        ),
      );

    if (!ItineraryMap.showTiles) {
      return const ColoredBox(color: AppColors.mapLavender);
    }
    return ColoredBox(
      color: AppColors.mapLavender,
      child: FutureBuilder<String>(
        future: _style,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(
              child: TextButton(
                onPressed: _retry,
                child: Text(tomTomMapErrorMessage(snapshot.error!)),
              ),
            );
          }
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          return Stack(
            children: [
              MapLibreMap(
                key: ValueKey(_mapGeneration),
                styleString: snapshot.data!,
                initialCameraPosition: CameraPosition(
                  target: LatLng(widget.centerLatitude, widget.centerLongitude),
                  zoom: widget.zoom,
                ),
                minMaxZoomPreference: const MinMaxZoomPreference(4, 18),
                trackCameraPosition: true,
                onMapCreated: (controller) {
                  _controller = controller;
                  unawaited(_resumeRequests(controller));
                },
                onStyleLoadedCallback: () {
                  _ready = true;
                  _routeSourceReady = false;
                  // A place may have changed while the initial style loaded.
                  _controller?.moveCamera(
                    CameraUpdate.newLatLngZoom(
                      LatLng(widget.centerLatitude, widget.centerLongitude),
                      widget.zoom,
                    ),
                  );
                  if (widget.route.isNotEmpty) {
                    _fitRoutePending = true;
                  }
                  if (widget.route.isNotEmpty ||
                      widget.memberRoutes.isNotEmpty) {
                    unawaited(_syncRoute());
                  }
                  _scheduleProjection();
                },
                onCameraMove: (_) => _scheduleProjection(),
                onCameraIdle: _scheduleProjection,
              ),
              for (final pin in pins)
                if (_positions[pin.id] case final point?)
                  Positioned(
                    left: point.dx - 80,
                    top: point.dy - (pin.neobrutalist ? 88 : 72),
                    width: 160,
                    height: pin.neobrutalist ? 88 : 72,
                    child: Opacity(
                      opacity: pin.opacity,
                      child: _Pin(
                        pin: pin,
                        highlighted: pin.id == widget.highlightedId,
                        onTap: widget.onPinTap == null
                            ? null
                            : () => widget.onPinTap!(pin),
                      ),
                    ),
                  ),
              Positioned(
                right: 4,
                bottom: 4,
                child: FutureBuilder<String>(
                  future: _caption,
                  builder: (context, caption) => Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    color: const Color(0xCCFFFFFF),
                    child: Text(
                      caption.data ?? '©TomTom, ©OpenStreetMap',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.caption.copyWith(
                        color: AppColors.secondaryDark,
                        fontSize: 9,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

bool _samePinLocations(List<ItineraryMapPin> a, List<ItineraryMapPin> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i].id != b[i].id ||
        a[i].latitude != b[i].latitude ||
        a[i].longitude != b[i].longitude) {
      return false;
    }
  }
  return true;
}

bool _samePoints(List<LatLng> a, List<LatLng> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i].latitude != b[i].latitude || a[i].longitude != b[i].longitude) {
      return false;
    }
  }
  return true;
}

bool _sameRoutes(List<ItineraryMapRoute> a, List<ItineraryMapRoute> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i].id != b[i].id ||
        a[i].color != b[i].color ||
        !_samePoints(a[i].points, b[i].points)) {
      return false;
    }
  }
  return true;
}

class _Pin extends StatelessWidget {
  final ItineraryMapPin pin;
  final bool highlighted;
  final VoidCallback? onTap;

  const _Pin({required this.pin, required this.highlighted, this.onTap});

  @override
  Widget build(BuildContext context) {
    final size = highlighted ? 40.0 : 30.0;
    return GestureDetector(
      onTap: onTap,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          if ((highlighted || pin.showLabel) && pin.label != null)
            Container(
              margin: const EdgeInsets.only(bottom: 2),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: AppColors.white,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: AppColors.secondaryDark, width: 2),
              ),
              child: Text(
                pin.label!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.caption.copyWith(
                  color: AppColors.secondaryDark,
                  fontWeight: FontWeight.w700,
                  fontSize: 10,
                ),
              ),
            ),
          if (pin.neobrutalist)
            Semantics(
              label: pin.label ?? 'Location',
              button: onTap != null,
              child: CustomPaint(
                size: Size.square(size + 4),
                painter: _NeobrutalistPinPainter(
                  color:
                      pin.color ??
                      (highlighted
                          ? AppColors.primaryOrange
                          : AppColors.primaryNavy),
                ),
              ),
            )
          else if (pin.badgeType case final type?)
            Semantics(
              label: pin.label ?? type.label,
              button: onTap != null,
              child: Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: AppColors.white,
                  shape: BoxShape.circle,
                  border: Border.all(color: AppColors.secondaryDark, width: 2),
                  boxShadow: const [
                    BoxShadow(
                      color: Colors.black26,
                      blurRadius: 4,
                      offset: Offset(0, 2),
                    ),
                  ],
                ),
                child: Icon(
                  switch (type) {
                    ItineraryEntryType.dining => Icons.restaurant,
                    ItineraryEntryType.accommodation => Icons.hotel,
                    ItineraryEntryType.activity => Icons.local_activity,
                  },
                  size: 19,
                  color: AppColors.secondaryDark,
                ),
              ),
            )
          else if (pin.isMember)
            AppAvatar(
              imageUrl: pin.avatarUrl,
              size: size,
              hasBorder: true,
              backgroundColor: pin.color ?? AppColors.primaryNavy,
            )
          else if (pin.icon == Icons.warning_rounded)
            Semantics(
              label: pin.label ?? 'Traffic',
              button: onTap != null,
              child: CustomPaint(
                size: Size.square(size),
                painter: _TrafficPinPainter(
                  color: pin.color ?? AppColors.semanticYellow,
                ),
              ),
            )
          else if (pin.icon != null)
            Icon(
              pin.icon,
              size: size,
              color: pin.color ?? AppColors.primaryNavy,
              shadows: const [
                Shadow(color: AppColors.secondaryDark, offset: Offset(0, 3)),
              ],
            )
          else
            AppIcon(
              Iconsax.location5,
              size: size,
              color:
                  pin.color ??
                  (highlighted
                      ? AppColors.primaryOrange
                      : AppColors.primaryNavy),
            ),
        ],
      ),
    );
  }
}

class _TrafficPinPainter extends CustomPainter {
  const _TrafficPinPainter({required this.color});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final centerX = size.width / 2;
    final path = Path()
      ..moveTo(centerX, 2)
      ..lineTo(size.width - 2, size.height - 5)
      ..lineTo(2, size.height - 5)
      ..close();
    canvas.drawPath(
      path.shift(const Offset(0, 3)),
      Paint()..color = AppColors.secondaryDark,
    );
    canvas.drawPath(path, Paint()..color = color);
    canvas.drawPath(
      path,
      Paint()
        ..color = AppColors.secondaryDark
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.drawLine(
      Offset(centerX, size.height * 0.37),
      Offset(centerX, size.height * 0.58),
      Paint()
        ..color = AppColors.secondaryDark
        ..strokeWidth = 2.5
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawCircle(
      Offset(centerX, size.height * 0.72),
      1.3,
      Paint()..color = AppColors.secondaryDark,
    );
  }

  @override
  bool shouldRepaint(covariant _TrafficPinPainter oldDelegate) =>
      oldDelegate.color != color;
}

class _NeobrutalistPinPainter extends CustomPainter {
  const _NeobrutalistPinPainter({required this.color});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    // Keep the exact Iconsax location5 silhouette used by Select Destination.
    final glyphSize = math.min(size.width, size.height) - 4;
    final glyph = buildIconsaxSolidPath(
      Iconsax.location5.codePoint,
      Size.square(glyphSize),
    )!;
    final path = glyph.shift(Offset((size.width - glyphSize) / 2, 0));
    final contour = path.computeMetrics().first;
    final silhouette = contour.extractPath(0, contour.length)..close();
    final outline = Paint()
      ..color = AppColors.secondaryDark
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeJoin = StrokeJoin.round;
    final shadow = silhouette.shift(const Offset(0, 3));
    canvas.drawPath(shadow, Paint()..color = AppColors.secondaryDark);
    canvas.drawPath(shadow, outline);
    // Keep the icon's circular center white and outlined above the hard shadow.
    canvas.drawPath(silhouette, Paint()..color = AppColors.white);
    canvas.drawPath(path, Paint()..color = color);
    canvas.drawPath(path, outline);
  }

  @override
  bool shouldRepaint(covariant _NeobrutalistPinPainter oldDelegate) =>
      oldDelegate.color != color;
}
