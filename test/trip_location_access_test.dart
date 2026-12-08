import 'dart:async';

import 'package:anotara/features/trips/data/live_trip_map_controller.dart';
import 'package:anotara/features/trips/data/live_trip_map_repository.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';

class _DeviceLocation extends GeolocatorPlatform {
  LocationPermission permission = LocationPermission.whileInUse;
  LocationPermission response = LocationPermission.whileInUse;
  bool servicesEnabled = true, acceptEnable = true;
  int permissionPrompts = 0, gpsPrompts = 0, fixes = 0;
  int appSettings = 0, locationSettings = 0;
  Completer<LocationPermission>? pendingPermission;
  final positions = StreamController<Position>.broadcast();

  @override
  Future<LocationPermission> checkPermission() async => permission;

  @override
  Future<LocationPermission> requestPermission() async {
    permissionPrompts++;
    return permission =
        await (pendingPermission?.future ?? Future.value(response));
  }

  @override
  Future<bool> isLocationServiceEnabled() async => servicesEnabled;

  @override
  Future<Position> getCurrentPosition({
    LocationSettings? locationSettings,
  }) async {
    fixes++;
    if (!servicesEnabled) {
      gpsPrompts++;
      if (!acceptEnable) throw const LocationServiceDisabledException();
      servicesEnabled = true;
    }
    return Position(
      longitude: 120.60,
      latitude: 16.42,
      timestamp: DateTime.now(),
      accuracy: 10,
      altitude: 0,
      altitudeAccuracy: 0,
      heading: 0,
      headingAccuracy: 0,
      speed: 0,
      speedAccuracy: 0,
    );
  }

  @override
  Stream<Position> getPositionStream({LocationSettings? locationSettings}) =>
      positions.stream;

  @override
  Future<bool> openAppSettings() async {
    appSettings++;
    return true;
  }

  @override
  Future<bool> openLocationSettings() async {
    locationSettings++;
    return true;
  }
}

class _Repository implements LiveTripMapRepository {
  Completer<void>? pendingSnapshot;
  final consents = <bool>[];
  int publishes = 0;
  bool sharing = false;
  @override
  String get userId => 'viewer';
  @override
  Future<Map<String, dynamic>> snapshot(String tripId) async {
    await pendingSnapshot?.future;
    return {
      'server_time': DateTime.now().toUtc().toIso8601String(),
      'phase': 'meetup',
      'sharing_enabled': sharing,
      'members': <Map<String, dynamic>>[],
    };
  }

  @override
  Future<void> consent(String tripId, bool enabled) async {
    consents.add(enabled);
    sharing = enabled;
  }

  @override
  Future<void> publish(String tripId, Position position) async => publishes++;
  @override
  Future<Map<String, dynamic>> directions(String tripId, Position position) =>
      throw UnimplementedError();
  @override
  Future<Map<String, dynamic>> memberDirections(
    String tripId,
    String memberId,
  ) => throw UnimplementedError();
  @override
  Future<Map<String, dynamic>> directionsToMember(
    String tripId,
    String memberId,
    Position position,
  ) => throw UnimplementedError();
}

Future<void> _settleLocation() => Future<void>.delayed(Duration.zero);

void main() {
  late _DeviceLocation device;
  late _Repository repository;
  late LiveTripMapController live;
  late GeolocatorPlatform previousPlatform;

  setUp(() {
    previousPlatform = GeolocatorPlatform.instance;
    device = _DeviceLocation();
    GeolocatorPlatform.instance = device;
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    repository = _Repository();
    live = LiveTripMapController(tripId: 'trip', repository: repository);
  });

  tearDown(() async {
    live.dispose();
    await device.positions.close();
    GeolocatorPlatform.instance = previousPlatform;
    debugDefaultTargetPlatformOverride = null;
  });

  test(
    'opening map prompts before snapshot and shows private pin after GPS enabled',
    () async {
      device.servicesEnabled = false;
      device.permission = LocationPermission.denied;
      repository.pendingSnapshot = Completer<void>();
      final opening = live.start();
      await _settleLocation();
      expect(device.permissionPrompts, 1);
      expect(device.gpsPrompts, 1);
      expect(repository.consents, isEmpty);
      expect(repository.publishes, 0);
      repository.pendingSnapshot!.complete();
      await opening;
      await _settleLocation();
      expect(live.viewerPosition, isNotNull);
      expect(device.positions.hasListener, true);
      expect(live.sharingEnabled, false);
      expect(repository.publishes, 0);
    },
  );

  test(
    'enabled GPS shows private pin without pressing share or showing prompts',
    () async {
      await live.start();
      await _settleLocation();
      expect(live.viewerPosition, isNotNull);
      expect(device.permissionPrompts, 0);
      expect(device.gpsPrompts, 0);
      expect(repository.consents, isEmpty);
      expect(repository.publishes, 0);
    },
  );

  test(
    'declining GPS is quiet and sharing prompts again before publishing',
    () async {
      device.servicesEnabled = false;
      device.acceptEnable = false;
      await live.start();
      await _settleLocation();
      expect(device.gpsPrompts, 1);
      expect(live.viewerPosition, isNull);
      expect(live.locationError, isNull);
      live.tick();
      await live.refresh();
      expect(device.gpsPrompts, 1);
      expect(repository.publishes, 0);
      live.setActive(false);
      live.setActive(true);
      await live.refresh();
      await _settleLocation();
      expect(device.gpsPrompts, 1);
      device.acceptEnable = true;
      await live.setSharing(true);
      await _settleLocation();
      expect(device.gpsPrompts, 2);
      expect(repository.consents, [true]);
      expect(repository.publishes, 1);
      expect(live.viewerPosition, isNotNull);
      expect(live.sharingEnabled, true);
      expect(device.positions.hasListener, true);
    },
  );

  test(
    'denied permission is requested again on sharing and never publishes on denial',
    () async {
      device.permission = LocationPermission.denied;
      device.response = LocationPermission.denied;
      await live.start();
      await _settleLocation();
      expect(device.permissionPrompts, 1);
      await live.setSharing(true);
      expect(device.permissionPrompts, 2);
      expect(repository.consents, isEmpty);
      expect(repository.publishes, 0);
      expect(live.sharingEnabled, false);
      device.response = LocationPermission.whileInUse;
      await live.setSharing(true);
      expect(device.permissionPrompts, 3);
      expect(repository.publishes, 1);
      expect(live.sharingEnabled, true);
    },
  );

  test('permanently denied permission opens device settings', () async {
    device.permission = LocationPermission.deniedForever;
    await live.start();
    await _settleLocation();
    expect(device.appSettings, 1);
    expect(device.fixes, 0);
    expect(live.viewerPosition, isNull);
    expect(repository.publishes, 0);
    live.setActive(false);
    live.setActive(true);
    await live.refresh();
    await _settleLocation();
    expect(device.appSettings, 1);
    await live.setSharing(true);
    expect(device.appSettings, 2);
    expect(repository.publishes, 0);
  });

  test(
    'startup and explicit requests share one native permission dialog',
    () async {
      device.permission = LocationPermission.denied;
      device.pendingPermission = Completer<LocationPermission>();
      final opening = watchTripPosition().first;
      await _settleLocation();
      final explicitRequest = currentTripPosition();
      expect(device.permissionPrompts, 1);
      device.pendingPermission!.complete(LocationPermission.whileInUse);
      final positions = await Future.wait([opening, explicitRequest]);
      expect(positions[0], same(positions[1]));
      expect(device.permissionPrompts, 1);
      expect(device.fixes, 1);
    },
  );

  test(
    'iOS opens location settings and restores private pin on return',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      device.servicesEnabled = false;
      await live.start();
      await _settleLocation();
      expect(device.locationSettings, 1);
      expect(device.fixes, 0);
      live.setActive(false);
      device.servicesEnabled = true;
      live.setActive(true);
      await live.refresh();
      await _settleLocation();
      expect(live.viewerPosition, isNotNull);
      expect(repository.consents, isEmpty);
      expect(repository.publishes, 0);
    },
  );
}
