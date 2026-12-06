import 'dart:async';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;
import '../../../../components/atoms/app_icon.dart';
import '../../../../components/atoms/app_avatar.dart';
import '../../../../components/atoms/app_switch.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../itinerary/presentation/widgets/itinerary_map.dart';
import '../../../itinerary/presentation/widgets/itinerary_widgets.dart';
import '../../data/live_trip_map_controller.dart';
import '../../data/live_trip_map_repository.dart';
import '../../domain/trip_view_models.dart';
import '../widgets/trip_card_widgets.dart';

/// Shared TomTom map with authenticated geographic pins and meetup routing.
class TripMapScreen extends StatefulWidget {
  const TripMapScreen({
    super.key,
    required this.trip,
    this.locationSharingAvailable = true,
    this.controller,
  });
  final TripDetailData trip;
  final bool locationSharingAvailable;
  final LiveTripMapController? controller;
  @override
  State<TripMapScreen> createState() => _TripMapScreenState();
}

class _TripMapScreenState extends State<TripMapScreen>
    with WidgetsBindingObserver {
  LiveTripMapController? _live;
  String? _initialError, _selected;
  LatLng? _focus;
  int _recenter = 0;
  bool _memberPickerOpen = false;
  final _memberPickerScroll = ScrollController();
  String? _focusedMemberId;
  double? _sheetExtent;
  final _sheetHeaderKey = GlobalKey();
  final _sheetBodyKey = GlobalKey();
  double? _sheetHeaderHeight;
  double? _sheetBodyHeight;
  final _sheetController = DraggableScrollableController();
  final _sheetExpansion = ValueNotifier<double>(1);
  double _sheetDragDistance = 0;
  bool _expandSheetOnLayout = false;

  @override
  void initState() {
    super.initState();
    tzdata.initializeTimeZones();
    WidgetsBinding.instance.addObserver(this);
    try {
      _live =
          widget.controller ??
          LiveTripMapController(
            tripId: widget.trip.id,
            repository: SupabaseLiveTripMapRepository(Supabase.instance.client),
          );
      _live!.addListener(_changed);
      unawaited(_live!.start());
    } catch (_) {
      _initialError = 'Sign in to view this trip’s live map.';
    }
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _live?.setActive(true);
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      _live?.setActive(false);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _live?.removeListener(_changed);
    if (widget.controller == null) _live?.dispose();
    _memberPickerScroll.dispose();
    _sheetController.dispose();
    _sheetExpansion.dispose();
    super.dispose();
  }

  LatLng? _coordinate(Map? value) {
    final lat = value?['latitude'], lon = value?['longitude'];
    if (lat is! num ||
        lon is! num ||
        !lat.isFinite ||
        !lon.isFinite ||
        lat.abs() > 90 ||
        lon.abs() > 180) {
      return null;
    }
    return LatLng(lat.toDouble(), lon.toDouble());
  }

  String _memberName(Map m) {
    if (m['user_id'] == _live?.accountId) return 'You';
    final name = (m['name'] as String?)?.trim();
    return name?.isNotEmpty == true
        ? name!
        : 'Member ${(m['user_id'] as String).substring(0, 6)}';
  }

  Color _memberColor(String userId) {
    if (userId == _live?.accountId) return AppColors.primaryNavy;
    const colors = [
      Color(0xFF1869B7),
      Color(0xFF29834A),
      Color(0xFF8051B8),
      Color(0xFFAD4C73),
    ];
    return colors[userId.codeUnits.fold<int>(0, (sum, v) => sum + v) %
        colors.length];
  }

  List<ItineraryMapRoute> _memberLines() => [
    for (final entry
        in _live?.memberRoutes.entries ??
            <MapEntry<String, Map<String, dynamic>>>[])
      if (_focusedMemberId == null || _focusedMemberId == entry.key)
        ItineraryMapRoute(
          id: entry.key,
          color: _memberRouteColor(entry.key),
          points: [
            for (final p
                in entry.value['route']?['geometry']?['coordinates'] as List? ??
                    [])
              LatLng((p[1] as num).toDouble(), (p[0] as num).toDouble()),
          ],
        ),
  ];

  Color _memberRouteColor(String userId) {
    if (userId == _focusedMemberId) return ItineraryMap.focusedRouteColor;
    const colors = [
      AppColors.primaryOrange,
      Color(0xFF29834A),
      Color(0xFF8051B8),
      Color(0xFFAD4C73),
    ];
    return colors[userId.codeUnits.fold<int>(0, (sum, v) => sum + v) %
        colors.length];
  }

  List<LatLng> _routePoints() => [
    for (final p
        in (_live?.route?['geometry'] as Map?)?['coordinates'] as List? ?? [])
      if (p is List && p.length >= 2 && p[0] is num && p[1] is num)
        LatLng((p[1] as num).toDouble(), (p[0] as num).toDouble()),
  ];

  List<Map<String, dynamic>> _mapMembers() {
    final live = _live;
    final position = live?.viewerPosition;
    return [
      for (final member in live?.members ?? <Map<String, dynamic>>[])
        if (position == null || member['user_id'] != live?.accountId) member,
      if (position != null)
        <String, dynamic>{
          'user_id': live!.accountId,
          'name': 'You',
          'latitude': position.latitude,
          'longitude': position.longitude,
          'avatar_url': live.data?['viewer_avatar_url'],
        },
    ];
  }

  List<ItineraryMapPin> _pins() {
    final live = _live;
    final result = <ItineraryMapPin>[];
    final meeting = live?.data?['meeting_point'] as Map?;
    for (final m in _mapMembers()) {
      final p = _coordinate(m);
      if (p != null) {
        result.add(
          ItineraryMapPin(
            id: 'member:${m['user_id']}',
            opacity:
                _focusedMemberId == null || _focusedMemberId == m['user_id']
                ? 1
                : 0.25,
            latitude: p.latitude,
            longitude: p.longitude,
            label: _memberName(m),
            isMember: true,
            avatarUrl: m['avatar_url'] as String?,
            showLabel: true,
            icon: Icons.account_circle,
            color: _memberColor(m['user_id'] as String),
          ),
        );
      }
    }
    final activityVenues = <Map>[];
    final activityPins =
        (live?.data?['activity_pins'] as List? ?? []).whereType<Map>().toList()
          ..sort(
            (a, b) => (a['id'] == live?.activity?['id'] ? 0 : 1).compareTo(
              b['id'] == live?.activity?['id'] ? 0 : 1,
            ),
          );
    for (final a in activityPins) {
      final p = _coordinate(a);
      if (p != null &&
          (meeting == null || !_sameVenue(a, meeting)) &&
          !activityVenues.any((venue) => _sameVenue(a, venue))) {
        activityVenues.add(a);
        result.add(
          ItineraryMapPin(
            id: 'activity:${a['id']}',
            opacity:
                _focusedMemberId == null || a['id'] == live?.activity?['id']
                ? 1
                : 0.3,
            latitude: p.latitude,
            longitude: p.longitude,
            label: _venueName(a),
            neobrutalist: true,
            color: a['id'] == live?.activity?['id']
                ? AppColors.primaryOrange
                : null,
          ),
        );
      }
    }
    final p = _coordinate(meeting);
    if (p != null) {
      final activity = live?.activity;
      final venue = activity != null && _sameVenue(activity, meeting!)
          ? _venueName(activity) ?? _venueName(meeting)
          : _venueName(meeting!);
      result.add(
        ItineraryMapPin(
          id: 'meeting',
          opacity: 1,
          latitude: p.latitude,
          longitude: p.longitude,
          label: venue,
          neobrutalist: true,
          color: AppColors.primaryOrange,
          icon: Icons.flag,
        ),
      );
    }
    if (live?.routingAllowed == true) {
      for (final (i, traffic) in (live?.traffic ?? []).indexed) {
        final coords = (traffic['point'] as Map?)?['coordinates'] as List?;
        if (coords == null || coords.length < 2) continue;
        result.add(
          ItineraryMapPin(
            id: 'traffic:$i',
            latitude: (coords[1] as num).toDouble(),
            longitude: (coords[0] as num).toDouble(),
            label: traffic['category']?.toString().toUpperCase() == 'JAM'
                ? 'Traffic jam'
                : traffic['category'] as String? ?? 'Traffic',
            icon: Icons.warning_rounded,
            color: AppColors.semanticYellow,
          ),
        );
      }
    }
    return result;
  }

  String? _venueName(Map place) {
    final current = _live?.activity;
    final entry = widget.trip.itineraryEntries
        .where((entry) => entry.id == place['id'])
        .firstOrNull;
    for (final value in [
      place['location_name'],
      if (place['id'] == current?['id']) current?['location_name'],
      entry?.placeName,
    ]) {
      if (value is String && value.trim().isNotEmpty) return value.trim();
    }
    return null;
  }

  bool _sameVenue(Map first, Map second) {
    if (first['id'] != null && first['id'] == second['id']) return true;
    final a = _coordinate(first);
    final b = _coordinate(second);
    if (a == null || b == null) return false;
    final latitudeDifference = (a.latitude - b.latitude).abs();
    final longitudeDifference = (a.longitude - b.longitude).abs();
    if (latitudeDifference <= 0.00002 && longitudeDifference <= 0.00002) {
      return true;
    }
    final name = _venueName(first)?.toLowerCase();
    return name != null &&
        name == _venueName(second)?.toLowerCase() &&
        latitudeDifference <= 0.001 &&
        longitudeDifference <= 0.001;
  }

  String _timeLabel(Map<String, dynamic> activity) {
    final start = DateTime.tryParse(activity['starts_at']?.toString() ?? '');
    final end = DateTime.tryParse(activity['ends_at']?.toString() ?? '');
    if (start == null || end == null) return '';
    final name = _live?.data?['timezone_name'] as String? ?? 'UTC';
    tz.Location zone;
    try {
      zone = tz.getLocation(name);
    } catch (_) {
      zone = tz.UTC;
    }
    String format(DateTime v, {bool includePeriod = true}) {
      final local = tz.TZDateTime.from(v, zone);
      final hour = local.hour % 12 == 0 ? 12 : local.hour % 12;
      final period = includePeriod ? (local.hour < 12 ? ' AM' : ' PM') : '';
      return '$hour:${local.minute.toString().padLeft(2, '0')}$period';
    }

    final samePeriod =
        (tz.TZDateTime.from(start, zone).hour < 12) ==
        (tz.TZDateTime.from(end, zone).hour < 12);
    return '${format(start, includePeriod: !samePeriod)} – ${format(end)}';
  }

  Widget _activityHeader(Map<String, dynamic>? activity) {
    final entry = widget.trip.itineraryEntries
        .where((entry) => entry.id == activity?['id'])
        .firstOrNull;
    final category =
        activity?['category'] as String? ?? entry?.type.label ?? 'Activity';
    final iconCategory = switch (category.trim().toLowerCase()) {
      'stay' || 'check-in' => 'Accommodation',
      final value => value,
    };
    final day =
        activity?['day_number'] as num? ??
        entry?.dayNumber ??
        widget.trip.currentDay;
    final time = activity == null ? '' : _timeLabel(activity);
    Widget badge(String text, {bool yellow = false, bool clock = false}) =>
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
          decoration: BoxDecoration(
            color: yellow ? AppColors.semanticYellow : AppColors.white,
            borderRadius: BorderRadius.circular(9),
            border: Border.all(color: AppColors.secondaryDark, width: 1.5),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (clock) ...[
                const Icon(
                  Icons.watch_later_rounded,
                  size: 13,
                  color: AppColors.secondaryDark,
                ),
                const SizedBox(width: 5),
              ],
              Text(
                text,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: AppColors.secondaryDark,
                ),
              ),
            ],
          ),
        );
    return Row(
      key: const Key('trip_map_activity_header'),
      children: [
        Container(
          width: 60,
          height: 60,
          decoration: _panelDecoration(
            radius: 16,
          ).copyWith(color: AppColors.primaryNavy),
          child: Center(
            child: AppIcon(
              itineraryCategoryIcon(iconCategory),
              key: const Key('trip_map_activity_icon'),
              color: AppColors.white,
              size: 28,
            ),
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                activity?['title'] as String? ??
                    (widget.trip.isReadOnly
                        ? 'Trip itinerary'
                        : 'No activity scheduled right now'),
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  color: AppColors.secondaryDark,
                  height: 1.15,
                ),
              ),
              if (activity != null) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    badge('Day $day', yellow: true),
                    if (time.isNotEmpty) badge(time, clock: true),
                  ],
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _activityLocation(Map<String, dynamic>? activity) {
    final place = (activity?['location_name'] as String?)?.trim();
    final address = (activity?['address'] as String?)?.trim();
    return Column(
      children: [
        if (place?.isNotEmpty == true || address?.isNotEmpty == true) ...[
          const SizedBox(height: 20),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: _panelDecoration(radius: 16),
            child: Row(
              children: [
                Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                    color: AppColors.primaryOrangeLight,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: AppColors.secondaryDark,
                      width: 2,
                    ),
                  ),
                  child: const Icon(
                    Icons.location_on,
                    color: AppColors.primaryOrange,
                    size: 25,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        place?.isNotEmpty == true ? place! : address!,
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          color: AppColors.secondaryDark,
                        ),
                      ),
                      if (place?.isNotEmpty == true &&
                          address?.isNotEmpty == true) ...[
                        const SizedBox(height: 3),
                        Text(
                          address!,
                          style: const TextStyle(
                            fontSize: 12,
                            color: AppColors.carla,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  String _memberLocationLabel(Map member, Map? destination) {
    final origin = _coordinate(member);
    final target = _coordinate(destination);
    final venue = destination == null ? null : _venueName(destination);
    if (origin == null || target == null || venue == null) {
      return 'Live location shared';
    }
    final memberRoute = _live?.data?['phase'] == 'meetup'
        ? (_live?.memberRoutes[member['user_id']]?['route'] as Map?)
        : null;
    final routeMeters = memberRoute?['distance_meters'] as num?;
    final meters =
        routeMeters != null && routeMeters.isFinite && routeMeters >= 0
        ? routeMeters.toDouble()
        : Geolocator.distanceBetween(
            origin.latitude,
            origin.longitude,
            target.latitude,
            target.longitude,
          );
    final distance = meters >= 1000
        ? '${(meters / 1000).toStringAsFixed(1)} km'
        : '${meters.round()} m';
    return '$distance from $venue';
  }

  Widget _memberHeader(Map<String, dynamic>? member, Map? destination) => Row(
    key: const Key('trip_map_member_header'),
    children: [
      AppAvatar(
        key: const Key('trip_map_selected_member_avatar'),
        size: 76,
        hasBorder: true,
        imageUrl: member?['avatar_url'] as String?,
        backgroundColor: member == null
            ? AppColors.primaryNavy
            : _memberColor(member['user_id'] as String),
      ),
      const SizedBox(width: 18),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              member == null ? 'Location unavailable' : _memberName(member),
              style: const TextStyle(
                fontSize: 24,
                height: 1.15,
                fontWeight: FontWeight.w800,
                color: AppColors.secondaryDark,
              ),
            ),
            const SizedBox(height: 6),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(
                  Icons.location_on,
                  size: 15,
                  color: AppColors.primaryOrange,
                ),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(
                    member == null
                        ? 'This member is no longer sharing a live location.'
                        : _memberLocationLabel(member, destination),
                    style: const TextStyle(
                      fontSize: 12,
                      height: 1.3,
                      fontWeight: FontWeight.w700,
                      color: AppColors.slate,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    ],
  );

  void _recordSheetExtent(double height, double extent) {
    _sheetExtent = extent;
    final minimum = _minimumSheetSize(height);
    final range = _initialSheetSize(height) - minimum;
    _sheetExpansion.value = range <= 0
        ? 0
        : ((extent - minimum) / range).clamp(0.0, 1.0);
  }

  void _measureSheetHeader(double availableHeight) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final height = _sheetHeaderKey.currentContext?.size?.height;
      final bodyHeight = _sheetBodyKey.currentContext?.size?.height;
      if (height != null &&
          bodyHeight != null &&
          (_sheetHeaderHeight == null ||
              _sheetBodyHeight == null ||
              (height - _sheetHeaderHeight!).abs() > 0.5 ||
              (bodyHeight - _sheetBodyHeight!).abs() > 0.5)) {
        setState(() {
          _sheetHeaderHeight = height;
          _sheetBodyHeight = bodyHeight;
        });
        return;
      }
      if (_expandSheetOnLayout && _sheetController.isAttached) {
        _expandSheetOnLayout = false;
        _recordSheetExtent(availableHeight, _sheetController.size);
        final target = _initialSheetSize(availableHeight);
        if (MediaQuery.disableAnimationsOf(context)) {
          _sheetController.jumpTo(target);
        } else {
          unawaited(
            _sheetController.animateTo(
              target,
              duration: const Duration(milliseconds: 360),
              curve: Curves.easeOutCubic,
            ),
          );
        }
      }
    });
  }

  double _minimumSheetSize(double height) =>
      (((_sheetHeaderHeight ?? 110) +
                  26 +
                  MediaQuery.paddingOf(context).bottom) /
              height)
          .clamp(0.1, 0.9);

  double _expandedSheetSize(double height) =>
      (((_sheetHeaderHeight ?? 110) +
                  (_sheetBodyHeight ?? 260) +
                  26 +
                  MediaQuery.paddingOf(context).bottom) /
              height)
          .clamp(_minimumSheetSize(height), 0.9);

  double _initialSheetSize(double height) => _expandedSheetSize(
    height,
  ).clamp(0.0, 0.55).clamp(_minimumSheetSize(height), 0.9);

  void _dragSheet(DragUpdateDetails details, double height) {
    if (!_sheetController.isAttached) return;
    final delta = details.primaryDelta ?? 0;
    _sheetDragDistance += delta;
    _sheetController.jumpTo(
      (_sheetController.size - delta / height).clamp(
        _minimumSheetSize(height),
        _expandedSheetSize(height),
      ),
    );
  }

  void _settleSheet(
    double height, {
    double velocity = 0,
    bool cancelled = false,
  }) {
    if (!_sheetController.isAttached) return;
    final minimum = _minimumSheetSize(height);
    final initial = _initialSheetSize(height);
    final current = _sheetController.size;
    final maximum = _expandedSheetSize(height);
    final stops = [minimum, initial, maximum];
    var target = stops.reduce(
      (a, b) => (a - current).abs() < (b - current).abs() ? a : b,
    );
    if (!cancelled &&
        (_sheetDragDistance.abs() >= 24 || velocity.abs() >= 350)) {
      final movingDown = velocity.abs() >= 350
          ? velocity > 0
          : _sheetDragDistance > 0;
      target = movingDown
          ? minimum
          : (current > initial + 0.03 ? maximum : initial);
    }
    if (MediaQuery.disableAnimationsOf(context)) {
      _sheetController.jumpTo(target);
      setState(() {});
    } else {
      unawaited(
        _sheetController
            .animateTo(
              target,
              duration: const Duration(milliseconds: 360),
              curve: Curves.easeOutCubic,
            )
            .then((_) {
              if (mounted) setState(() {});
            }),
      );
    }
  }

  void _selectMember(Map<String, dynamic> member) {
    if (_focusedMemberId == member['user_id']) {
      _showAll();
      return;
    }
    if (_live?.destinationMemberId != member['user_id']) {
      _live?.stopDirections();
    }
    setState(() {
      _expandSheetOnLayout = true;
      _focusedMemberId = member['user_id'] as String;
      _selected = 'member:$_focusedMemberId';
      _focus = _coordinate(member);
      _recenter++;
    });
  }

  void _showAll() {
    _live?.stopDirections();
    setState(() {
      _expandSheetOnLayout = true;
      _focusedMemberId = null;
      _selected = null;
      _focus = null;
      _recenter++;
    });
  }

  Widget _roundControl({
    required String tooltip,
    required Widget child,
    required VoidCallback onTap,
    bool selected = false,
    bool outlined = true,
    Color? backgroundColor,
  }) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Semantics(
      selected: selected,
      button: true,
      child: Tooltip(
        message: tooltip,
        child: InkWell(
          onTap: onTap,
          customBorder: const CircleBorder(),
          child: Container(
            width: 44,
            height: 44,
            alignment: Alignment.center,
            decoration: outlined
                ? BoxDecoration(
                    shape: BoxShape.circle,
                    color:
                        backgroundColor ??
                        (selected
                            ? AppColors.highlightYellow
                            : AppColors.white),
                    border: Border.all(
                      color: AppColors.secondaryDark,
                      width: 1.5,
                    ),
                  )
                : null,
            child: child,
          ),
        ),
      ),
    ),
  );

  Widget _picker(
    List<Map<String, dynamic>> members, {
    required double maxHeight,
  }) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    const rowHeight = 50.0;
    const headerHeight = rowHeight * 2;
    // The viewport retains five member rows as its two top controls scroll away.
    final memberHeight = members.length.clamp(1, 5) * rowHeight;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: _memberPickerOpen ? 1 : 0),
      duration: reduceMotion
          ? Duration.zero
          : const Duration(milliseconds: 300),
      curve: const Cubic(0.2, 0.9, 0.3, 1.05),
      builder: (context, expansion, child) => AnimatedBuilder(
        animation: _memberPickerScroll,
        child: child,
        builder: (context, scrollable) {
          final offset = _memberPickerScroll.hasClients
              ? _memberPickerScroll.offset
              : 0.0;
          final visibleHeader = (headerHeight - offset).clamp(
            0.0,
            headerHeight,
          );
          final expandedHeight = (11 + visibleHeader + memberHeight).clamp(
            58.0,
            maxHeight,
          );
          final height = 58 + (expandedHeight - 58) * expansion;
          return Container(
            key: const Key('trip_map_member_picker'),
            width: 58,
            height: height.clamp(50.0, maxHeight),
            padding: const EdgeInsets.symmetric(vertical: 4),
            decoration: _panelDecoration(radius: 30).copyWith(
              color: _memberPickerOpen
                  ? AppColors.white
                  : AppColors.secondaryDark,
            ),
            clipBehavior: Clip.antiAlias,
            child: scrollable,
          );
        },
      ),
      child: ListView.builder(
        key: const Key('trip_map_member_scroll'),
        controller: _memberPickerScroll,
        padding: EdgeInsets.zero,
        cacheExtent: 0,
        itemExtent: rowHeight,
        physics: _memberPickerOpen
            ? const ClampingScrollPhysics()
            : const NeverScrollableScrollPhysics(),
        itemCount: 2 + (members.isEmpty ? 1 : members.length),
        itemBuilder: (context, index) {
          if (index == 0) {
            return _roundControl(
              outlined: false,
              tooltip: _memberPickerOpen
                  ? 'Close member picker'
                  : 'Filter members',
              child: Icon(
                _memberPickerOpen ? Icons.close : Icons.people_alt,
                size: 20,
                color: _memberPickerOpen
                    ? AppColors.primaryNavy
                    : AppColors.white,
              ),
              onTap: () {
                if (_memberPickerScroll.hasClients) {
                  _memberPickerScroll.jumpTo(0);
                }
                setState(() => _memberPickerOpen = !_memberPickerOpen);
              },
            );
          }
          if (index == 1) {
            return _roundControl(
              tooltip: 'Show all members',
              selected: _focusedMemberId == null,
              backgroundColor: AppColors.secondaryDark,
              child: const Icon(
                Icons.center_focus_strong,
                size: 20,
                color: AppColors.white,
              ),
              onTap: _showAll,
            );
          }
          if (members.isEmpty) {
            return const Center(
              child: Icon(Icons.location_off_outlined, color: AppColors.shayne),
            );
          }
          final member = members[index - 2];
          return KeyedSubtree(
            key: ValueKey('member-control:${member['user_id']}'),
            child: _roundControl(
              outlined: false,
              tooltip: 'Focus ${_memberName(member)}',
              selected: _focusedMemberId == member['user_id'],
              onTap: () => _selectMember(member),
              child: AppAvatar(
                size: 40,
                hasBorder: true,
                showShadow: false,
                borderWidth: _focusedMemberId == member['user_id'] ? 3.5 : 1.5,
                imageUrl: member['avatar_url'] as String?,
                backgroundColor: _memberColor(member['user_id'] as String),
              ),
            ),
          );
        },
      ),
    );
  }

  BoxDecoration _panelDecoration({double radius = 18}) => BoxDecoration(
    color: AppColors.white,
    borderRadius: BorderRadius.circular(radius),
    border: Border.all(color: AppColors.secondaryDark, width: 1.5),
    boxShadow: kTripSmallHardShadow,
  );

  Widget _routeButton(
    String label,
    VoidCallback? onPressed, {
    bool busy = false,
  }) => FilledButton.icon(
    style:
        FilledButton.styleFrom(
          backgroundColor: AppColors.primaryOrange,
          foregroundColor: Colors.white,
          disabledBackgroundColor: const Color(0xFFEAA697),
          disabledForegroundColor: Colors.white,
          minimumSize: const Size(0, 54),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: const BorderSide(color: AppColors.secondaryDark, width: 2),
          ),
        ).copyWith(
          backgroundColor: WidgetStateProperty.resolveWith(
            (states) =>
                busy ||
                    states.contains(WidgetState.disabled) ||
                    states.contains(WidgetState.pressed)
                ? const Color(0xFFEAA697)
                : AppColors.primaryOrange,
          ),
          overlayColor: const WidgetStatePropertyAll(Colors.transparent),
        ),
    onPressed: onPressed,
    icon: busy
        ? const SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: Colors.white,
            ),
          )
        : const Icon(Icons.near_me, size: 18),
    label: Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
  );

  @override
  Widget build(BuildContext context) {
    final live = _live;
    final pins = _pins();
    final members = _mapMembers();
    final selectedMember = members
        .where((m) => m['user_id'] == _focusedMemberId)
        .firstOrNull;
    final meeting = live?.data?['meeting_point'] as Map?;
    final activity = live?.activity;
    final center =
        _focus ??
        _coordinate(activity) ??
        _coordinate(meeting) ??
        (pins.isEmpty
            ? null
            : LatLng(pins.first.latitude, pins.first.longitude));
    final error = _initialError ?? live?.loadError;
    final canShare =
        widget.locationSharingAvailable &&
        !widget.trip.isReadOnly &&
        live?.open == true;
    final isSelf =
        selectedMember != null && selectedMember['user_id'] == live?.accountId;
    final showMemberCard = _focusedMemberId != null && !isSelf;
    final destination = live?.data?['phase'] == 'meetup'
        ? meeting
        : activity ?? meeting;
    final routingToSelection =
        selectedMember != null &&
        (isSelf
            ? live?.destinationMemberId == null
            : live?.destinationMemberId == selectedMember['user_id']);
    return Scaffold(
      backgroundColor: AppColors.white,
      appBar: const TripSubTopBar(title: 'Trip Map'),
      body: LayoutBuilder(
        builder: (context, constraints) {
          _measureSheetHeader(constraints.maxHeight);
          return Stack(
            children: [
              Positioned.fill(
                child: center == null
                    ? Center(
                        child: live?.loading == true
                            ? const CircularProgressIndicator()
                            : const Text(
                                'No map locations available for this trip.',
                              ),
                      )
                    : ItineraryMap(
                        cameraRevision: _recenter,
                        routePadding: EdgeInsets.fromLTRB(
                          36,
                          80,
                          90,
                          constraints.maxHeight *
                                  (_sheetExtent ??
                                      _initialSheetSize(
                                        constraints.maxHeight,
                                      )) +
                              30,
                        ),
                        centerLatitude: center.latitude,
                        centerLongitude: center.longitude,
                        pins: pins,
                        route: _routePoints(),
                        memberRoutes: routingToSelection
                            ? const []
                            : _memberLines(),
                        highlightedId:
                            _selected ??
                            (activity != null &&
                                    pins.any(
                                      (pin) =>
                                          pin.id ==
                                          'activity:${activity['id']}',
                                    )
                                ? 'activity:${activity['id']}'
                                : 'meeting'),
                        onPinTap: (pin) {
                          final member = members
                              .where((m) => pin.id == 'member:${m['user_id']}')
                              .firstOrNull;
                          if (member != null) {
                            _selectMember(member);
                          } else {
                            setState(() => _selected = pin.id);
                          }
                        },
                      ),
              ),
              Positioned(
                top: 12,
                left: 12,
                child: SizedBox(
                  height: 58,
                  child: Center(
                    child: Semantics(
                      liveRegion: true,
                      child: Container(
                        key: const Key('trip_map_sharing_count'),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        decoration: _panelDecoration(
                          radius: 10,
                        ).copyWith(color: AppColors.semanticYellow),
                        child: Text(
                          '${live?.members.length ?? 0} sharing',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: AppColors.secondaryDark,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              if (error != null)
                Positioned(
                  top: 82,
                  left: 12,
                  right: 82,
                  child: Container(
                    decoration: _panelDecoration(),
                    child: ListTile(
                      dense: true,
                      title: Text(error),
                      trailing: IconButton(
                        icon: const Icon(Icons.refresh),
                        onPressed: live?.refresh,
                      ),
                    ),
                  ),
                ),
              NotificationListener<DraggableScrollableNotification>(
                onNotification: (notification) {
                  _recordSheetExtent(
                    constraints.maxHeight,
                    notification.extent,
                  );
                  return false;
                },
                child: DraggableScrollableSheet(
                  controller: _sheetController,
                  initialChildSize: _initialSheetSize(constraints.maxHeight),
                  minChildSize: _minimumSheetSize(constraints.maxHeight),
                  maxChildSize: _expandedSheetSize(constraints.maxHeight),
                  snap: true,
                  snapAnimationDuration: const Duration(milliseconds: 360),
                  snapSizes: [_initialSheetSize(constraints.maxHeight)],
                  builder: (context, scrollController) => Container(
                    key: const Key('trip_map_sheet'),
                    decoration: BoxDecoration(
                      color: AppColors.white,
                      borderRadius: showMemberCard
                          ? BorderRadius.circular(28)
                          : const BorderRadius.vertical(
                              top: Radius.circular(28),
                            ),
                      border: Border.all(
                        color: AppColors.secondaryDark,
                        width: 2,
                      ),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(18, 10, 18, 0),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          GestureDetector(
                            key: const Key('trip_map_sheet_drag_area'),
                            behavior: HitTestBehavior.opaque,
                            onVerticalDragStart: (_) {
                              _expandSheetOnLayout = false;
                              _sheetDragDistance = 0;
                              if (_sheetController.isAttached) {
                                _sheetController.jumpTo(_sheetController.size);
                              }
                            },
                            onVerticalDragUpdate: (details) =>
                                _dragSheet(details, constraints.maxHeight),
                            onVerticalDragEnd: (details) => _settleSheet(
                              constraints.maxHeight,
                              velocity: details.primaryVelocity ?? 0,
                            ),
                            onVerticalDragCancel: () => _settleSheet(
                              constraints.maxHeight,
                              cancelled: true,
                            ),
                            child: Column(
                              key: _sheetHeaderKey,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Center(
                                  child: Container(
                                    key: const Key('trip_map_sheet_handle'),
                                    width: 46,
                                    height: 5,
                                    decoration: BoxDecoration(
                                      color: AppColors.secondaryDark,
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 22),
                                if (showMemberCard)
                                  _memberHeader(selectedMember, destination)
                                else
                                  _activityHeader(activity),
                              ],
                            ),
                          ),
                          Expanded(
                            child: ValueListenableBuilder<double>(
                              valueListenable: _sheetExpansion,
                              builder: (context, expansion, child) => Offstage(
                                offstage: expansion <= 0.001,
                                child: IgnorePointer(
                                  ignoring: expansion < 0.05,
                                  child: child,
                                ),
                              ),
                              child: RepaintBoundary(
                                child: SingleChildScrollView(
                                  controller: scrollController,
                                  physics: const ClampingScrollPhysics(),
                                  padding: EdgeInsets.only(
                                    bottom:
                                        12 +
                                        MediaQuery.paddingOf(context).bottom,
                                  ),
                                  child: Column(
                                    key: _sheetBodyKey,
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      if (showMemberCard) ...[
                                        const SizedBox(height: 18),
                                        Container(
                                          key: const Key(
                                            'trip_map_member_route_button',
                                          ),
                                          width: double.infinity,
                                          decoration: BoxDecoration(
                                            borderRadius: BorderRadius.circular(
                                              16,
                                            ),
                                            boxShadow: kTripHardShadow,
                                          ),
                                          child: _routeButton(
                                            live?.routingBusy == true
                                                ? 'Loading route...'
                                                : routingToSelection &&
                                                      live?.navigating == true
                                                ? 'Stop route'
                                                : 'Get route',
                                            selectedMember == null ||
                                                    live?.open != true ||
                                                    live?.routingBusy == true
                                                ? null
                                                : () {
                                                    if (routingToSelection &&
                                                        live!.navigating) {
                                                      live.stopDirections();
                                                    } else {
                                                      unawaited(
                                                        live!.directions(
                                                          targetMemberId:
                                                              selectedMember['user_id']
                                                                  as String,
                                                        ),
                                                      );
                                                    }
                                                  },
                                            busy: live?.routingBusy == true,
                                          ),
                                        ),
                                      ] else ...[
                                        _activityLocation(activity),
                                        const SizedBox(height: 18),
                                        if (live?.placeRoutingAllowed == true)
                                          Container(
                                            width: double.infinity,
                                            decoration: BoxDecoration(
                                              borderRadius:
                                                  BorderRadius.circular(16),
                                              boxShadow: kTripHardShadow,
                                            ),
                                            child: _routeButton(
                                              live!.routingBusy
                                                  ? 'Loading directions...'
                                                  : live.navigating
                                                  ? 'Hide Directions'
                                                  : 'View Directions',
                                              live.routingBusy
                                                  ? null
                                                  : live.navigating
                                                  ? live.stopDirections
                                                  : () => live.directions(),
                                              busy: live.routingBusy,
                                            ),
                                          ),
                                      ],
                                      if (live?.routeError != null)
                                        Text(
                                          live!.routeError!,
                                          style: const TextStyle(
                                            color: AppColors.semanticRed,
                                            fontSize: 12,
                                          ),
                                        ),
                                      if (!showMemberCard) ...[
                                        const SizedBox(height: 22),
                                        Container(
                                          key: const Key(
                                            'trip_map_sharing_panel',
                                          ),
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 16,
                                            vertical: 12,
                                          ),
                                          decoration: BoxDecoration(
                                            color: AppColors.secondaryLight,
                                            borderRadius: BorderRadius.circular(
                                              18,
                                            ),
                                            border: Border.all(
                                              color: AppColors.secondaryDark,
                                              width: 2,
                                            ),
                                          ),
                                          child: Row(
                                            children: [
                                              const Expanded(
                                                child: Column(
                                                  crossAxisAlignment:
                                                      CrossAxisAlignment.start,
                                                  children: [
                                                    Text(
                                                      'Share my live location',
                                                      style: TextStyle(
                                                        fontSize: 16,
                                                        fontWeight:
                                                            FontWeight.w800,
                                                        color: AppColors
                                                            .secondaryDark,
                                                      ),
                                                    ),
                                                    SizedBox(height: 3),
                                                    Text(
                                                      'Visible to participants in this trip',
                                                      style: TextStyle(
                                                        fontSize: 12,
                                                        color: AppColors.carla,
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                              const SizedBox(width: 10),
                                              Semantics(
                                                label: 'Share my live location',
                                                toggled:
                                                    live?.sharingEnabled ==
                                                    true,
                                                child: AppSwitch(
                                                  activeColor:
                                                      AppColors.secondaryDark,
                                                  inactiveColor:
                                                      AppColors.white,
                                                  inactiveThumbColor:
                                                      AppColors.secondaryDark,
                                                  value:
                                                      live?.sharingEnabled ==
                                                      true,
                                                  isDisabled:
                                                      (!canShare &&
                                                      live?.sharingEnabled !=
                                                          true),
                                                  onChanged: (enabled) {
                                                    if (live != null) {
                                                      unawaited(
                                                        live.setSharing(
                                                          enabled,
                                                        ),
                                                      );
                                                    }
                                                  },
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        if (live?.locationError != null)
                                          Text(
                                            live!.locationError!,
                                            style: const TextStyle(
                                              color: AppColors.semanticRed,
                                              fontSize: 12,
                                            ),
                                          ),
                                      ],
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                top: 12,
                right: 12,
                child: _picker(members, maxHeight: constraints.maxHeight - 24),
              ),
            ],
          );
        },
      ),
    );
  }
}
