import 'dart:async';
import 'package:flutter/material.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;
import '../../../../components/atoms/app_switch.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../itinerary/presentation/widgets/itinerary_map.dart';
import '../../data/live_trip_map_controller.dart';
import '../../data/live_trip_map_repository.dart';
import '../../domain/trip_view_models.dart';
import '../widgets/trip_card_widgets.dart';

enum _MapFilter { members, itinerary, both }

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
  _MapFilter _filter = _MapFilter.both;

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

  List<ItineraryMapRoute> _memberLines() => _filter == _MapFilter.itinerary
      ? []
      : [
          for (final entry
              in _live?.memberRoutes.entries ??
                  <MapEntry<String, Map<String, dynamic>>>[])
            ItineraryMapRoute(
              id: entry.key,
              color: _memberColor(entry.key),
              points: [
                for (final p
                    in (entry.value['route']?['geometry']?['coordinates']
                            as List? ??
                        []))
                  LatLng((p[1] as num).toDouble(), (p[0] as num).toDouble()),
              ],
            ),
        ];

  List<LatLng> _routePoints() => [
    for (final p
        in (_live?.route?['geometry'] as Map?)?['coordinates'] as List? ?? [])
      if (p is List && p.length >= 2 && p[0] is num && p[1] is num)
        LatLng((p[1] as num).toDouble(), (p[0] as num).toDouble()),
  ];

  List<ItineraryMapPin> _pins() {
    final live = _live;
    final result = <ItineraryMapPin>[];
    if (_filter != _MapFilter.itinerary) {
      for (final m in live?.members ?? []) {
        final p = _coordinate(m);
        if (p != null) {
          result.add(
            ItineraryMapPin(
              id: 'member:${m['user_id']}',
              latitude: p.latitude,
              longitude: p.longitude,
              label: _memberName(m),
              showLabel: true,
              icon: Icons.account_circle,
              color: _memberColor(m['user_id'] as String),
            ),
          );
        }
      }
    }
    if (_filter != _MapFilter.members) {
      for (final a in live?.data?['activity_pins'] as List? ?? []) {
        final p = _coordinate(a as Map);
        if (p != null) {
          result.add(
            ItineraryMapPin(
              id: 'activity:${a['id']}',
              latitude: p.latitude,
              longitude: p.longitude,
              label: a['title'] as String?,
              showLabel: a['id'] == live?.activity?['id'],
              color: a['id'] == live?.activity?['id']
                  ? AppColors.primaryOrange
                  : null,
            ),
          );
        }
      }
    }
    final meeting = live?.data?['meeting_point'] as Map?;
    final p = _coordinate(meeting);
    if (p != null) {
      result.add(
        ItineraryMapPin(
          id: 'meeting',
          latitude: p.latitude,
          longitude: p.longitude,
          label: meeting?['location_name'] as String? ?? 'Meeting Point',
          color: AppColors.primaryOrange,
          showLabel: true,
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
            label: traffic['category'] as String? ?? 'Traffic',
            icon: Icons.warning_rounded,
            color: AppColors.primaryOrange,
          ),
        );
      }
    }
    return result;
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
    String format(DateTime v) {
      final local = tz.TZDateTime.from(v, zone);
      return '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
    }

    final day = tz.TZDateTime.from(start, zone);
    return '${day.month}/${day.day} · ${format(start)} – ${format(end)} (${zone.name})';
  }

  @override
  Widget build(BuildContext context) {
    final live = _live;
    final pins = _pins();
    final meeting = live?.data?['meeting_point'] as Map?;
    final activity = live?.activity;
    final members = live?.members ?? [];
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
    return Scaffold(
      backgroundColor: AppColors.white,
      appBar: TripSubTopBar(
        title: 'Trip Map',
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Center(child: Text('${members.length} sharing')),
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: Stack(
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
                          key: ValueKey(_recenter),
                          centerLatitude: center.latitude,
                          centerLongitude: center.longitude,
                          pins: pins,
                          route: _routePoints(),
                          memberRoutes: _memberLines(),
                          highlightedId:
                              _selected ??
                              (activity == null
                                  ? 'meeting'
                                  : 'activity:${activity['id']}'),
                          onPinTap: (pin) => setState(() => _selected = pin.id),
                        ),
                ),
                Positioned(
                  top: 10,
                  left: 12,
                  right: 12,
                  child: Column(
                    children: [
                      SegmentedButton<_MapFilter>(
                        segments: const [
                          ButtonSegment(
                            value: _MapFilter.members,
                            label: Text('Members'),
                            icon: Icon(Icons.people, size: 16),
                          ),
                          ButtonSegment(
                            value: _MapFilter.itinerary,
                            label: Text('Itinerary'),
                            icon: Icon(Icons.place, size: 16),
                          ),
                          ButtonSegment(
                            value: _MapFilter.both,
                            label: Text('Both'),
                            icon: Icon(Icons.layers, size: 16),
                          ),
                        ],
                        selected: {_filter},
                        onSelectionChanged: (v) =>
                            setState(() => _filter = v.first),
                        style: const ButtonStyle(
                          backgroundColor: WidgetStatePropertyAll(
                            AppColors.white,
                          ),
                        ),
                      ),
                      if (error != null)
                        Card(
                          child: ListTile(
                            title: Text(error),
                            trailing: IconButton(
                              icon: const Icon(Icons.refresh),
                              onPressed: live?.refresh,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                Positioned(
                  bottom: 22,
                  right: 12,
                  child: FloatingActionButton.small(
                    heroTag: 'trip-map-center',
                    tooltip: 'Recenter map',
                    child: const Icon(Icons.my_location),
                    onPressed: () => setState(() {
                      _focus = null;
                      _recenter++;
                    }),
                  ),
                ),
              ],
            ),
          ),
          ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * 0.43,
            ),
            child: Container(
              decoration: const BoxDecoration(
                color: AppColors.white,
                borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
                border: Border(
                  top: BorderSide(color: AppColors.secondaryDark, width: 2),
                ),
              ),
              child: SafeArea(
                top: false,
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        activity?['title'] as String? ??
                            (widget.trip.isReadOnly
                                ? 'Trip itinerary'
                                : 'No activity scheduled right now'),
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      if (activity != null)
                        Text(
                          activity['location_name'] as String? ??
                              activity['address'] as String? ??
                              '',
                        ),
                      if (activity != null) Text(_timeLabel(activity)),
                      if (meeting != null)
                        Material(
                          type: MaterialType.transparency,
                          child: ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(
                              Icons.flag,
                              color: AppColors.primaryOrange,
                            ),
                            title: Text(
                              meeting['location_name'] as String? ??
                                  'Meeting Point',
                            ),
                            subtitle: Text(meeting['address'] as String? ?? ''),
                            onTap: () => setState(() {
                              _focus = _coordinate(meeting);
                              _selected = 'meeting';
                            }),
                          ),
                        ),
                      if (live?.routingAllowed == true)
                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton.icon(
                            onPressed: live!.routingBusy
                                ? null
                                : live.navigating
                                ? live.stopDirections
                                : live.directions,
                            icon: Icon(
                              live.navigating ? Icons.close : Icons.directions,
                            ),
                            label: Text(
                              live.routingBusy
                                  ? 'Loading directions…'
                                  : live.navigating
                                  ? 'Hide Directions'
                                  : 'View Directions',
                            ),
                          ),
                        ),
                      if (live?.route != null)
                        Text(
                          '${((live!.route!['distance_meters'] as num) / 1000).toStringAsFixed(1)} km · '
                          '${((live.route!['travel_time_seconds'] as num) / 60).ceil()} min · '
                          '${((live.route!['traffic_delay_seconds'] as num) / 60).ceil()} min traffic delay',
                        ),
                      if (live?.memberRouteError != null)
                        Text(live!.memberRouteError!),
                      if (live?.routeError != null)
                        Text(
                          live!.routeError!,
                          style: const TextStyle(color: Colors.red),
                        ),
                      const Divider(),
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Share My Live Location',
                                  style: TextStyle(fontWeight: FontWeight.bold),
                                ),
                                Text(
                                  live?.publishing == true
                                      ? 'Sharing while this map is open'
                                      : live?.sharingEnabled == true
                                      ? 'Sharing enabled · this device is not publishing'
                                      : 'Visible to participants in this trip',
                                ),
                              ],
                            ),
                          ),
                          AppSwitch(
                            value: live?.sharingEnabled == true,
                            isDisabled:
                                live?.sharingBusy == true ||
                                (!canShare && live?.sharingEnabled != true),
                            onChanged: (enabled) {
                              if (live != null) {
                                unawaited(live.setSharing(enabled));
                              }
                            },
                          ),
                        ],
                      ),
                      if (canShare &&
                          live?.sharingEnabled == true &&
                          live?.publishing == false)
                        TextButton(
                          onPressed: live!.sharingBusy
                              ? null
                              : () => live.setSharing(true),
                          child: const Text('Start sharing from this device'),
                        ),
                      if (live?.locationError != null)
                        Text(
                          live!.locationError!,
                          style: const TextStyle(color: Colors.red),
                        ),
                      if (members.isNotEmpty)
                        Wrap(
                          spacing: 8,
                          children: [
                            for (final m in members)
                              ActionChip(
                                avatar: Icon(
                                  Icons.circle,
                                  color: _memberColor(m['user_id'] as String),
                                  size: 12,
                                ),
                                label: Text(_memberName(m)),
                                onPressed: () => setState(() {
                                  _focus = _coordinate(m);
                                  _selected = 'member:${m['user_id']}';
                                }),
                              ),
                          ],
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
