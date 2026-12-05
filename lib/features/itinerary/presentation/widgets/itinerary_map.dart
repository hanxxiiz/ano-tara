import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:iconsax/iconsax.dart';
import 'package:maplibre_gl/maplibre_gl.dart';

import '../../../../components/atoms/app_icon.dart';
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

  const ItineraryMapPin({
    required this.id,
    required this.latitude,
    required this.longitude,
    this.label,
    this.badgeType,
  });
}

/// TomTom map with the existing pins, used by location search, Confirm
/// Location and View in Map. The highlighted pin is drawn larger and labelled.
class ItineraryMap extends StatefulWidget {
  /// Set to `false` in widget tests, which can't fetch map tiles.
  static bool showTiles = true;

  final double centerLatitude;
  final double centerLongitude;
  final double zoom;
  final List<ItineraryMapPin> pins;
  final String? highlightedId;
  final ItineraryEntryType? entryType;
  final ValueChanged<ItineraryMapPin>? onPinTap;
  final TomTomService? service;

  const ItineraryMap({
    super.key,
    required this.centerLatitude,
    required this.centerLongitude,
    this.zoom = 14,
    this.pins = const [],
    this.highlightedId,
    this.entryType,
    this.onPinTap,
    this.service,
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
        old.zoom != widget.zoom;
    if (moved && _ready && _controller != null) {
      _controller!.moveCamera(
        CameraUpdate.newLatLngZoom(
          LatLng(widget.centerLatitude, widget.centerLongitude),
          widget.zoom,
        ),
      );
    }
    if (_ready) _scheduleProjection();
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
      setState(() {
        _positions = {
          for (var i = 0; i < pins.length; i++)
            pins[i].id: Offset(
              points[i].x.toDouble() / scale,
              points[i].y.toDouble() / scale,
            ),
        };
      });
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
                  _scheduleProjection();
                },
                onCameraMove: (_) => _scheduleProjection(),
                onCameraIdle: _scheduleProjection,
              ),
              for (final pin in pins)
                if (_positions[pin.id] case final point?)
                  Positioned(
                    left: point.dx - 80,
                    top: point.dy - 72,
                    width: 160,
                    height: 72,
                    child: _Pin(
                      pin: pin,
                      highlighted: pin.id == widget.highlightedId,
                      onTap: widget.onPinTap == null
                          ? null
                          : () => widget.onPinTap!(pin),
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
          if (highlighted && pin.label != null)
            Container(
              margin: const EdgeInsets.only(bottom: 2),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: AppColors.white,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: AppColors.secondaryDark, width: 1.5),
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
          if (pin.badgeType case final type?)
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
          else
            AppIcon(
              Iconsax.location5,
              size: size,
              color: highlighted
                  ? AppColors.primaryOrange
                  : AppColors.primaryNavy,
            ),
        ],
      ),
    );
  }
}
