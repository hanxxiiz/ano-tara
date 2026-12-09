import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'live_trip_map_repository.dart';

class LiveTripMapController extends ChangeNotifier {
  LiveTripMapController({
    required this.tripId,
    required this.repository,
    Future<Position> Function()? locate,
    Stream<Position> Function()? watchPosition,
    DateTime Function()? clock,
  }) : locate = locate ?? currentTripPosition,
       watchPosition = watchPosition ?? watchTripPosition,
       _watchPositionOnResume =
           watchPosition ?? (() => watchTripPosition(requestAccess: false)),
       clock = clock ?? DateTime.now,
       accountId = repository.userId;
  final String tripId;
  final LiveTripMapRepository repository;
  final String? accountId;
  final Future<Position> Function() locate;
  final Stream<Position> Function() watchPosition;
  final Stream<Position> Function() _watchPositionOnResume;
  final DateTime Function() clock;
  Map<String, dynamic>? data, route;
  List<Map<String, dynamic>> traffic = [];
  String? loadError, locationError, routeError;
  bool loading = true, sharingBusy = false, routingBusy = false;
  bool publishing = false, navigating = false;
  bool? _sharingIntent;
  bool _sharingSessionEnabled = false;
  int _sharingGeneration = 0;
  Future<void> _sharingWrites = Future<void>.value();
  Future<Position>? _positionTask;
  String? _lastClockState;
  String? destinationMemberId, _targetCapturedAt;
  int? _activeRouteRequest;
  DateTime? _routeRetryAt;
  Position? routeOrigin;
  Position? _viewerPosition;
  StreamSubscription<Position>? _locationSubscription;
  bool _started = false, _localLocationAttempted = false;
  bool _localLocationFailed = false;
  bool _locationAccessRequested = false;
  int _locationGeneration = 0;
  // This position stays on the device. Only the explicit sharing path publishes.
  Position? get viewerPosition =>
      _valid && _active && open ? _viewerPosition : null;
  bool get _localLocationAllowed =>
      _valid &&
      _active &&
      (open || (loading && data == null && loadError == null));
  Map<String, dynamic>? get destinationMember =>
      members.where((m) => m['user_id'] == destinationMemberId).firstOrNull;
  bool get directionsAllowed => destinationMemberId == null
      ? placeRoutingAllowed
      : open && destinationMember != null;
  bool get placeRoutingAllowed =>
      routingAllowed ||
      (open &&
          data?['phase'] == 'itinerary' &&
          activity?['latitude'] is num &&
          activity?['longitude'] is num);
  String get _placeSignature {
    final place = data?['phase'] == 'meetup'
        ? (data?['meeting_point'] as Map?)
        : activity;
    return '${data?['phase']}|${place?['id']}|${place?['key']}|${place?['latitude']}|${place?['longitude']}|${place?['ends_at']}';
  }

  bool _disposed = false, _active = true, _reading = false;
  int _routeGeneration = 0, _publishGeneration = 0;
  Timer? _timer;
  DateTime? _received, _lastRead, _lastPublish, _lastRoute, _routeUntil;
  Future<void>? _publishTask;
  Future<void>? _readTask;
  final Map<String, Map<String, dynamic>> _memberRoutes = {};
  final Map<String, DateTime> _memberAttempts = {};
  final Set<String> _memberBusy = {};
  int _memberGeneration = 0;
  String? memberRouteError;
  bool get _valid =>
      !_disposed && repository.userId == accountId && accountId != null;
  DateTime get serverNow => _received == null
      ? clock().toUtc()
      : DateTime.parse(
          data!['server_time'] as String,
        ).toUtc().add(clock().difference(_received!));
  bool get open =>
      loadError == null &&
      ['meetup', 'itinerary'].contains(data?['phase']) &&
      (data?['trip_ends_at'] == null ||
          DateTime.parse(data!['trip_ends_at']).isAfter(serverNow));
  bool get routingAllowed =>
      open &&
      data?['routing_enabled'] == true &&
      _date((data?['meeting_point'] as Map?)?['ends_at'])?.isAfter(serverNow) ==
          true;
  bool get sharingEnabled =>
      _valid && (_sharingIntent ?? _sharingSessionEnabled);
  bool get memberRoutingAllowed =>
      open &&
      data?['phase'] == 'meetup' &&
      _date((data?['meeting_point'] as Map?)?['ends_at'])?.isAfter(serverNow) ==
          true;
  List<Map<String, dynamic>> get _eligibleRouteMembers => !memberRoutingAllowed
      ? []
      : [
          for (final m in members)
            if (m['user_id'] != accountId &&
                m['arrived_at_meeting'] != true &&
                m['routing_enabled'] == true)
              m,
        ];
  Map<String, Map<String, dynamic>> get memberRoutes {
    if (!_valid || !_active) return {};
    final ids = _eligibleRouteMembers.map((m) => m['user_id']).toSet();
    return {
      for (final entry in _memberRoutes.entries)
        if (ids.contains(entry.key) &&
            _date(entry.value['valid_until'])?.isAfter(serverNow) == true)
          entry.key: entry.value,
    };
  }

  void _clearMemberRoutes() {
    _memberGeneration++;
    _memberRoutes.clear();
    _memberAttempts.clear();
    memberRouteError = null;
  }

  List<Map<String, dynamic>> get members => !open
      ? []
      : [
          for (final row in (data?['members'] as List? ?? []))
            if (_date(row['expires_at'])?.isAfter(serverNow) == true)
              Map<String, dynamic>.from(row as Map),
        ];
  Map<String, dynamic>? get activity {
    if (!open) return null;
    final value = data?['current_activity'] as Map?;
    if (value == null || _date(value['ends_at'])?.isAfter(serverNow) != true) {
      return null;
    }
    return Map<String, dynamic>.from(value);
  }

  static DateTime? _date(dynamic v) =>
      v is String ? DateTime.tryParse(v)?.toUtc() : null;
  void _emit() {
    if (!_disposed) {
      _lastClockState = _clockState;
      notifyListeners();
    }
  }

  String get _clockState =>
      '$open|$routingAllowed|$memberRoutingAllowed|${activity?['id']}|'
      '${members.map((member) => member['user_id']).join(',')}|'
      '${memberRoutes.keys.join(',')}|${route != null}|$navigating';

  void _clearRoute() {
    _routeGeneration++;
    route = null;
    routeOrigin = null;
    traffic = [];
    _routeUntil = null;
    _activeRouteRequest = null;
    _routeRetryAt = null;
    routingBusy = false;
  }

  Future<void> start() async {
    _started = true;
    _syncLocalLocation();
    await refresh();
    if (_disposed) return;
    if (data?['sharing_enabled'] == true &&
        !_sharingSessionEnabled &&
        _sharingIntent == null) {
      await setSharing(false);
    }
    if (_disposed) return;
    _syncLocalLocation();
    unawaited(refreshMemberRoutes());
    _timer ??= Timer.periodic(const Duration(seconds: 1), (_) => tick());
  }

  bool _accept(Map<String, dynamic> value) {
    final incoming = _date(value['server_time']);
    final previous = _date(data?['server_time']);
    if (incoming != null && previous != null && incoming.isBefore(previous)) {
      return false; // Do not resurrect positions/routes from a slower old read.
    }
    final previousKey = (data?['meeting_point'] as Map?)?['key'];
    final previousPlace = _placeSignature;
    final names = {
      for (final m in data?['members'] as List? ?? []) m['user_id']: m['name'],
    };
    final avatars = {
      for (final m in data?['members'] as List? ?? [])
        m['user_id']: m['avatar_url'],
    };
    for (final m in value['members'] as List? ?? []) {
      if (m['name'] == null && names[m['user_id']] != null) {
        m['name'] = names[m['user_id']];
      }
      if (!m.containsKey('avatar_url')) m['avatar_url'] = avatars[m['user_id']];
    }
    if (!value.containsKey('viewer_avatar_url')) {
      value['viewer_avatar_url'] = data?['viewer_avatar_url'];
    }
    data = value;
    _received = clock();
    loadError = null;
    if (previousKey != (data?['meeting_point'] as Map?)?['key'] ||
        !memberRoutingAllowed) {
      _clearMemberRoutes();
    }
    if ((destinationMemberId == null && previousPlace != _placeSignature) ||
        !directionsAllowed) {
      navigating = false;
      _clearRoute();
    }
    if (destinationMemberId != null &&
        _targetCapturedAt != null &&
        destinationMember?['captured_at'] != _targetCapturedAt) {
      route = null;
      traffic = [];
    }
    if (!open || (data?['sharing_enabled'] != true && _sharingIntent == null)) {
      _sharingSessionEnabled = false;
      publishing = false;
      _publishGeneration++;
    }
    _syncLocalLocation();
    return true;
  }

  void _syncLocalLocation() {
    if (!_localLocationAllowed) {
      _stopLocalLocation();
      return;
    }
    if (!_started || _localLocationAttempted) return;
    _localLocationAttempted = true;
    final generation = ++_locationGeneration;
    try {
      // Returning from Settings must not send a declining user straight back.
      final stream = _locationAccessRequested
          ? _watchPositionOnResume()
          : watchPosition();
      _locationAccessRequested = true;
      _locationSubscription = stream.listen(
        (position) {
          if (generation == _locationGeneration) {
            _acceptViewerPosition(position);
          }
        },
        // Permission denial must not opt in, block the map, or retry prompts.
        onError: (Object _) {
          if (generation == _locationGeneration) _localLocationFailed = true;
        },
        onDone: () {
          if (generation == _locationGeneration) _localLocationFailed = true;
        },
      );
    } catch (_) {
      _localLocationFailed = true;
      // Explicit sharing/directions can retry and show their own permission error.
    }
  }

  void _stopLocalLocation() {
    _locationGeneration++;
    final subscription = _locationSubscription;
    _locationSubscription = null;
    if (subscription != null) unawaited(subscription.cancel());
    _localLocationAttempted = false;
    _localLocationFailed = false;
    _viewerPosition = null;
  }

  void _acceptViewerPosition(Position position) {
    if (!_localLocationAllowed ||
        !position.latitude.isFinite ||
        !position.longitude.isFinite ||
        position.latitude.abs() > 90 ||
        position.longitude.abs() > 180 ||
        clock().toUtc().difference(position.timestamp.toUtc()).abs() >
            const Duration(seconds: 30)) {
      return;
    }
    final previous = _viewerPosition;
    _viewerPosition = position;
    if (previous?.latitude != position.latitude ||
        previous?.longitude != position.longitude) {
      _emit();
    }
  }

  Future<void> refresh({bool afterWrite = false}) async {
    if (afterWrite) await _readTask;
    final pending = _readTask;
    if (pending != null) return pending;
    final task = _read();
    _readTask = task;
    try {
      await task;
    } finally {
      if (_readTask == task) _readTask = null;
    }
  }

  Future<void> _read() async {
    if (_disposed || !_active || _reading) return;
    if (!_valid) {
      _stopLocalLocation();
      data = null;
      publishing = false;
      navigating = false;
      _clearRoute();
      _clearMemberRoutes();
      loading = false;
      loadError = 'Sign in to view this trip’s live map.';
      _emit();
      return;
    }
    _reading = true;
    final started = clock();
    try {
      final value = await repository.snapshot(tripId);
      if (!_valid) {
        _stopLocalLocation();
        data = null;
        _received = null;
        publishing = false;
        navigating = false;
        _clearRoute();
        _clearMemberRoutes();
        return;
      }
      if (!_active || !_accept(value)) return;
      // Account for time spent receiving the response (including profile names).
      _received = started;
    } catch (_) {
      if (!_valid) data = null;
      loadError =
          'Unable to load the live map. Check your connection and active Going membership.';
      _stopLocalLocation();
      navigating = false;
      _clearRoute();
      _clearMemberRoutes();
    } finally {
      _reading = false;
      loading = false;
      _lastRead = clock();
      _emit();
    }
  }

  void tick() {
    if (_disposed || !_active) return;
    if (!_valid) {
      _stopLocalLocation();
      unawaited(refresh());
      return;
    }
    _syncLocalLocation();
    if (!memberRoutingAllowed) _clearMemberRoutes();
    unawaited(refreshMemberRoutes());
    if (!directionsAllowed) {
      navigating = false;
      _clearRoute();
    } else if (_routeUntil != null && !_routeUntil!.isAfter(serverNow)) {
      route = null;
      routeOrigin = null;
      traffic = [];
      _routeUntil = null;
    }
    final boundary = _date(data?['next_change_at']);
    if (_lastRead == null ||
        clock().difference(_lastRead!) >= const Duration(seconds: 5) ||
        (boundary != null && !boundary.isAfter(serverNow))) {
      unawaited(refresh());
    }
    if (publishing &&
        open &&
        !sharingBusy &&
        _publishTask == null &&
        (_lastPublish == null ||
            clock().difference(_lastPublish!) >= const Duration(seconds: 15))) {
      _publishTask = _publish().whenComplete(() => _publishTask = null);
    }
    if (navigating &&
        directionsAllowed &&
        _activeRouteRequest == null &&
        (_routeRetryAt != null
            ? !clock().isBefore(_routeRetryAt!)
            : _lastRoute == null ||
                  clock().difference(_lastRoute!) >=
                      const Duration(seconds: 15))) {
      unawaited(
        directions(targetMemberId: destinationMemberId, background: true),
      );
    }
    // Notify for local expiry, without rebuilding the map on every timer tick.
    if (_lastClockState != _clockState) _emit();
  }

  /// Viewer GPS is never requested for other members' routes. The server derives
  /// each origin from that member's latest authorized, consented location sample.
  Future<void> refreshMemberRoutes() async {
    if (!_valid || !_active || !memberRoutingAllowed) return;
    final eligible = _eligibleRouteMembers;
    final ids = eligible.map((m) => m['user_id']).toSet();
    _memberRoutes.removeWhere((id, _) => !ids.contains(id));
    final tasks = <Future<void>>[];
    for (final member in eligible) {
      if (_memberBusy.length >= 3) break;
      final id = member['user_id'] as String;
      if (_memberBusy.contains(id)) continue;
      final attempted = _memberAttempts[id];
      if (attempted != null &&
          clock().difference(attempted) < const Duration(seconds: 10)) {
        continue;
      }
      final existing = _memberRoutes[id];
      if (existing != null &&
          existing['origin_captured_at'] == member['captured_at'] &&
          _date(
                existing['valid_until'],
              )?.isAfter(serverNow.add(const Duration(seconds: 15))) ==
              true) {
        continue;
      }
      _memberBusy.add(id);
      _memberAttempts[id] = clock();
      tasks.add(_loadMemberRoute(id, _memberGeneration));
    }
    await Future.wait(tasks);
  }

  Future<void> _loadMemberRoute(String id, int generation) async {
    final meetingKey = (data?['meeting_point'] as Map?)?['key'];
    final previousRoute = _memberRoutes[id];
    final previousError = memberRouteError;
    var acceptedSnapshot = false;
    try {
      final response = await repository.memberDirections(tripId, id);
      if (!_valid || !_active || generation != _memberGeneration) return;
      final latest = Map<String, dynamic>.from(response['map'] as Map);
      acceptedSnapshot = _accept(latest);
      if (generation != _memberGeneration) return;
      final local = _eligibleRouteMembers
          .where((m) => m['user_id'] == id)
          .firstOrNull;
      final currentKey = (data?['meeting_point'] as Map?)?['key'];
      if (!memberRoutingAllowed ||
          currentKey != meetingKey ||
          (latest['meeting_point'] as Map?)?['key'] != meetingKey ||
          latest['phase'] != 'meetup' ||
          local == null) {
        _memberRoutes.remove(id);
        return;
      }
      // A member can move while the provider calculates. Keep the last valid
      // route until a matching replacement arrives; the getter enforces its TTL.
      if (local['captured_at'] != response['origin_captured_at'] ||
          response['route'] == null) {
        return;
      }
      _memberRoutes[id] = response;
      memberRouteError = null;
    } catch (error) {
      if (generation == _memberGeneration) {
        // Never retain geometry after an explicit authorization rejection.
        if (error is TripDirectionsException &&
            [401, 403].contains(error.status)) {
          _memberRoutes.remove(id);
        }
        memberRouteError =
            'Some member routes could not refresh. Retrying shortly.';
      }
    } finally {
      _memberBusy.remove(id);
      if (acceptedSnapshot ||
          !identical(previousRoute, _memberRoutes[id]) ||
          previousError != memberRouteError) {
        _emit();
      }
    }
  }

  Future<void> setSharing(bool enabled) async {
    if (!_valid || (enabled && !open)) return;
    if (sharingBusy && _sharingIntent == enabled) return;
    final generation = ++_sharingGeneration;
    final publishGeneration = ++_publishGeneration;
    _sharingIntent = enabled;
    sharingBusy = true;
    locationError = null;
    publishing = false;
    _emit();
    var committed = false;
    bool current() => _valid && generation == _sharingGeneration;
    bool canPublish() =>
        current() && _active && publishGeneration == _publishGeneration;
    try {
      if (!enabled) {
        await _publishTask; // Make consent withdrawal the final write.
        await _queueSharingWrite(() async {
          if (!current()) return;
          await repository.consent(tripId, false);
          committed = current();
        });
      } else {
        final p = await _position();
        if (!canPublish()) return;
        await _queueSharingWrite(() async {
          if (!canPublish()) return;
          await repository.consent(tripId, true);
          if (!canPublish()) return;
          await repository.publish(tripId, p);
          if (!canPublish()) return;
          committed = true;
          publishing = true;
          _lastPublish = clock();
        });
      }
      if (current() && committed) {
        _sharingSessionEnabled = enabled;
        data?['sharing_enabled'] = enabled;
        unawaited(_reconcileSharing(generation));
      }
    } catch (e) {
      if (!current()) return;
      _sharingIntent = null;
      locationError = e is StateError
          ? e.message.toString()
          : 'Unable to update sharing. Check location permission and trip membership.';
      publishing = false;
      unawaited(refresh(afterWrite: true));
    } finally {
      if (current()) {
        if (!committed) _sharingIntent = null;
        sharingBusy = false;
        _emit();
      }
    }
  }

  Future<void> _queueSharingWrite(Future<void> Function() write) {
    final task = _sharingWrites.then((_) => write());
    _sharingWrites = task.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return task;
  }

  Future<void> _reconcileSharing(int generation) async {
    await refresh(afterWrite: true);
    if (_valid && generation == _sharingGeneration) {
      _sharingSessionEnabled = data?['sharing_enabled'] == true && publishing;
      _sharingIntent = null;
      _emit();
    }
  }

  Future<Position> _position() async {
    final pending = _positionTask;
    if (pending != null) return pending;
    final task = locate();
    _positionTask = task;
    try {
      final position = await task;
      _acceptViewerPosition(position);
      if (_localLocationFailed) {
        _stopLocalLocation();
        _acceptViewerPosition(position);
        _syncLocalLocation();
      }
      return position;
    } finally {
      if (identical(_positionTask, task)) _positionTask = null;
    }
  }

  Future<void> _publish() async {
    final generation = _publishGeneration;
    _lastPublish = clock();
    try {
      final p = await _position();
      if (!_valid ||
          !_active ||
          !publishing ||
          generation != _publishGeneration) {
        return;
      }
      await repository.publish(tripId, p);
      if (_valid) await refresh(afterWrite: true);
    } catch (_) {
      publishing = false;
      locationError =
          'Location updates paused. Check GPS and turn sharing on again.';
      _emit();
    }
  }

  Future<void> directions({
    String? targetMemberId,
    bool background = false,
  }) async {
    if (!_valid || !_active || _activeRouteRequest != null) return;
    if (targetMemberId == accountId) return;
    if (targetMemberId == null
        ? !placeRoutingAllowed
        : !open || !members.any((m) => m['user_id'] == targetMemberId)) {
      return;
    }
    if (destinationMemberId != targetMemberId) {
      _clearRoute();
      _targetCapturedAt = null;
    }
    destinationMemberId = targetMemberId;
    navigating = true;
    routeError = null;
    if (_routeRetryAt != null && clock().isBefore(_routeRetryAt!)) {
      _emit();
      return;
    }
    routingBusy = !background;
    final generation = ++_routeGeneration;
    _activeRouteRequest = generation;
    _routeRetryAt = null;
    final placeKey = _placeSignature;
    _lastRoute = clock();
    _emit();
    try {
      final p = await _position();
      if (!_valid || !_active || generation != _routeGeneration) return;
      final value = targetMemberId == null
          ? await repository.directions(tripId, p)
          : await repository.directionsToMember(tripId, targetMemberId, p);
      if (!_valid || !_active || generation != _routeGeneration) return;
      final latest = Map<String, dynamic>.from(value['map'] as Map);
      _accept(latest);
      if (!directionsAllowed ||
          generation != _routeGeneration ||
          (targetMemberId == null && _placeSignature != placeKey) ||
          !navigating) {
        return;
      }
      if (targetMemberId != null &&
          (value['target_member_id'] != targetMemberId ||
              value['target_captured_at'] !=
                  destinationMember?['captured_at'])) {
        routeError = 'This member\u2019s location changed. Try routing again.';
        navigating = false;
        _clearRoute();
        return;
      }
      _targetCapturedAt = value['target_captured_at'] as String?;
      route = value['route'] == null
          ? null
          : Map<String, dynamic>.from(value['route'] as Map);
      routeOrigin = route == null ? null : p;
      traffic = [
        for (final p in value['traffic_points'] as List? ?? [])
          Map<String, dynamic>.from(p as Map),
      ];
      _routeUntil = _date(value['valid_until']);
    } catch (error) {
      if (!_valid || !_active || generation != _routeGeneration) return;
      if (error is TripDirectionsException && error.isRateLimited) {
        _routeRetryAt = clock().add(error.retryAfter);
        routeError = null;
        return;
      }
      if (background &&
          route != null &&
          _routeUntil?.isAfter(serverNow) == true &&
          !(error is TripDirectionsException &&
              [401, 403].contains(error.status))) {
        _routeRetryAt = clock().add(const Duration(seconds: 15));
        return;
      }
      _clearRoute();
      navigating = false;
      routeError = error is TripDirectionsException
          ? error.message
          : error is StateError
          ? error.message.toString()
          : 'Unable to load meeting directions. Check GPS, connection, or try again shortly.';
    } finally {
      if (_activeRouteRequest == generation) {
        _activeRouteRequest = null;
        routingBusy = false;
      }
      _emit();
    }
  }

  void stopDirections() {
    navigating = false;
    destinationMemberId = null;
    _targetCapturedAt = null;
    _clearRoute();
    _emit();
  }

  void setActive(bool value) {
    _active = value;
    if (!value) {
      _stopLocalLocation();
      _publishGeneration++;
      _clearRoute();
      _clearMemberRoutes();
    } else {
      _syncLocalLocation();
      unawaited(refresh());
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _stopLocalLocation();
    _timer?.cancel();
    publishing = false;
    navigating = false;
    _publishGeneration++;
    _clearRoute();
    _clearMemberRoutes();
    // No background samples. Existing samples expire under the server's TTL.
    super.dispose();
  }
}
