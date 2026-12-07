import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'live_trip_map_repository.dart';

class LiveTripMapController extends ChangeNotifier {
  LiveTripMapController({
    required this.tripId,
    required this.repository,
    Future<Position> Function()? locate,
    DateTime Function()? clock,
  }) : locate = locate ?? currentTripPosition,
       clock = clock ?? DateTime.now,
       accountId = repository.userId;
  final String tripId;
  final LiveTripMapRepository repository;
  final String? accountId;
  final Future<Position> Function() locate;
  final DateTime Function() clock;
  Map<String, dynamic>? data, route;
  List<Map<String, dynamic>> traffic = [];
  String? loadError, locationError, routeError;
  bool loading = true, sharingBusy = false, routingBusy = false;
  bool publishing = false, navigating = false;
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
  bool get sharingEnabled => data?['sharing_enabled'] == true;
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
    if (!_disposed) notifyListeners();
  }

  void _clearRoute() {
    _routeGeneration++;
    route = null;
    traffic = [];
    _routeUntil = null;
  }

  Future<void> start() async {
    await refresh();
    if (_disposed) return;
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
    final names = {
      for (final m in data?['members'] as List? ?? []) m['user_id']: m['name'],
    };
    for (final m in value['members'] as List? ?? []) {
      if (m['name'] == null && names[m['user_id']] != null) {
        m['name'] = names[m['user_id']];
      }
    }
    data = value;
    _received = clock();
    loadError = null;
    if (previousKey != (data?['meeting_point'] as Map?)?['key'] ||
        !memberRoutingAllowed) {
      _clearMemberRoutes();
    }
    if (previousKey != (data?['meeting_point'] as Map?)?['key'] ||
        !routingAllowed) {
      navigating = false;
      _clearRoute();
    }
    if ((!open || !sharingEnabled) && !sharingBusy) {
      publishing = false;
      _publishGeneration++;
    }
    return true;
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
      unawaited(refresh());
      return;
    }
    if (!memberRoutingAllowed) _clearMemberRoutes();
    unawaited(refreshMemberRoutes());
    if (!routingAllowed ||
        (_routeUntil != null && !_routeUntil!.isAfter(serverNow))) {
      navigating = false;
      _clearRoute();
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
        routingAllowed &&
        !routingBusy &&
        (_lastRoute == null ||
            clock().difference(_lastRoute!) >= const Duration(seconds: 15))) {
      unawaited(directions());
    }
    _emit(); // Expire pins locally even when the next request is slow/offline.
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
              )?.isAfter(serverNow.add(const Duration(seconds: 5))) ==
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
    try {
      final response = await repository.memberDirections(tripId, id);
      if (!_valid || !_active || generation != _memberGeneration) return;
      final latest = Map<String, dynamic>.from(response['map'] as Map);
      _accept(latest);
      final target = (latest['members'] as List? ?? [])
          .where((m) => m['user_id'] == id)
          .firstOrNull;
      final local = _eligibleRouteMembers
          .where((m) => m['user_id'] == id)
          .firstOrNull;
      final currentKey = (data?['meeting_point'] as Map?)?['key'];
      if (!memberRoutingAllowed ||
          currentKey != meetingKey ||
          (latest['meeting_point'] as Map?)?['key'] != meetingKey ||
          latest['phase'] != 'meetup' ||
          target == null ||
          target['arrived_at_meeting'] == true ||
          local == null ||
          local['captured_at'] != response['origin_captured_at'] ||
          response['route'] == null) {
        _memberRoutes.remove(id);
        return;
      }
      _memberRoutes[id] = response;
      memberRouteError = null;
    } catch (_) {
      if (generation == _memberGeneration) {
        _memberRoutes.remove(id);
        memberRouteError =
            'Some member routes could not refresh. Retrying shortly.';
      }
    } finally {
      _memberBusy.remove(id);
      _emit();
    }
  }

  Future<void> setSharing(bool enabled) async {
    if (!_valid || sharingBusy || (enabled && !open)) return;
    sharingBusy = true;
    locationError = null;
    publishing = false;
    final generation = ++_publishGeneration;
    _emit();
    try {
      if (!enabled) {
        await _publishTask; // Make consent withdrawal the final write.
        if (!_valid) return;
        await repository.consent(tripId, false);
      } else {
        final p = await locate(); // Ask OS permission only on explicit opt-in.
        if (!_valid || !_active || generation != _publishGeneration) return;
        await repository.consent(tripId, true);
        if (!_valid || !_active || generation != _publishGeneration) return;
        await repository.publish(tripId, p);
        if (!_valid || !_active || generation != _publishGeneration) return;
        publishing = true;
        _lastPublish = clock();
      }
      await refresh(afterWrite: true);
    } catch (e) {
      locationError = e is StateError
          ? e.message.toString()
          : 'Unable to update sharing. Check location permission and trip membership.';
      publishing = false;
      await refresh();
    } finally {
      sharingBusy = false;
      _emit();
    }
  }

  Future<void> _publish() async {
    final generation = _publishGeneration;
    _lastPublish = clock();
    try {
      final p = await locate();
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

  Future<void> directions() async {
    if (!_valid || !routingAllowed || routingBusy) return;
    navigating = true;
    routingBusy = true;
    routeError = null;
    final generation = ++_routeGeneration;
    final meetingKey = (data?['meeting_point'] as Map?)?['key'];
    _lastRoute = clock();
    _emit();
    try {
      final p = await locate();
      if (!_valid || !_active || generation != _routeGeneration) return;
      final value = await repository.directions(tripId, p);
      if (!_valid || !_active || generation != _routeGeneration) return;
      final latest = Map<String, dynamic>.from(value['map'] as Map);
      _accept(latest);
      if (!routingAllowed ||
          (data?['meeting_point'] as Map?)?['key'] != meetingKey ||
          !navigating) {
        return;
      }
      route = value['route'] == null
          ? null
          : Map<String, dynamic>.from(value['route'] as Map);
      traffic = [
        for (final p in value['traffic_points'] as List? ?? [])
          Map<String, dynamic>.from(p as Map),
      ];
      _routeUntil = _date(value['valid_until']);
    } catch (error) {
      _clearRoute();
      navigating = false;
      routeError = error is TripDirectionsException
          ? error.message
          : error is StateError
          ? error.message.toString()
          : 'Unable to load meeting directions. Check GPS, connection, or try again shortly.';
    } finally {
      routingBusy = false;
      _emit();
    }
  }

  void stopDirections() {
    navigating = false;
    _clearRoute();
    _emit();
  }

  void setActive(bool value) {
    _active = value;
    if (!value) {
      _publishGeneration++;
      _clearRoute();
      _clearMemberRoutes();
    } else {
      unawaited(refresh());
    }
  }

  @override
  void dispose() {
    _disposed = true;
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
