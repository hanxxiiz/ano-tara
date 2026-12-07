import 'dart:async';
import 'dart:convert';
import 'package:anotara/features/trips/data/live_trip_map_controller.dart';
import 'package:anotara/features/trips/data/live_trip_map_repository.dart';
import 'package:anotara/features/trips/domain/trip_view_models.dart';
import 'package:anotara/features/trips/presentation/screens/trip_map_screen.dart';
import 'package:anotara/features/itinerary/presentation/widgets/itinerary_map.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';

final now = DateTime.utc(2026, 12, 6, 1);
Map<String, dynamic> fixture() => {
  'server_time': now.toIso8601String(),
  'timezone_name': 'Asia/Manila',
  'phase': 'meetup',
  'routing_enabled': true,
  'sharing_enabled': false,
  'current_activity': {
    'id': 'a',
    'title': 'Meet up',
    'location_name': 'Burnham Park',
    'latitude': 16.4100,
    'longitude': 120.5936,
    'starts_at': now.toIso8601String(),
    'ends_at': now.add(const Duration(minutes: 10)).toIso8601String(),
  },
  'meeting_point': {
    'key': 'm',
    'location_name': 'Burnham Park',
    'latitude': 16.4100,
    'longitude': 120.5936,
    'ends_at': now.add(const Duration(minutes: 10)).toIso8601String(),
  },
  'activity_pins': [
    {'id': 'a', 'title': 'Meet up', 'latitude': 16.4100, 'longitude': 120.5936},
  ],
  'members': [
    {
      'user_id': 'testing-user',
      'captured_at': now.toIso8601String(),
      'routing_enabled': true,
      'arrived_at_meeting': false,
      'name': 'Testing User',
      'latitude': 16.42,
      'longitude': 120.60,
      'expires_at': now.add(const Duration(minutes: 2)).toIso8601String(),
    },
  ],
};

class FakeRepository implements LiveTripMapRepository {
  @override
  String? userId = 'observer';
  Map<String, dynamic> value = fixture();
  final consents = <bool>[];
  int publishes = 0, positions = 0;
  bool failRead = false, failRoute = false;
  int memberRequests = 0;
  @override
  Future<Map<String, dynamic>> memberDirections(
    String tripId,
    String memberId,
  ) async {
    memberRequests++;
    final member = (value['members'] as List)
        .where((m) => m['user_id'] == memberId)
        .first;
    final result = response();
    result['route']['geometry']['coordinates'][0] = <double>[
      (member['longitude'] as num).toDouble(),
      (member['latitude'] as num).toDouble(),
    ];
    return result..addAll({
      'member_id': memberId,
      'meeting_key': value['meeting_point']['key'],
      'origin_captured_at': member['captured_at'],
      'origin_expires_at': member['expires_at'],
      'valid_until': now.add(const Duration(seconds: 30)).toIso8601String(),
    });
  }

  Completer<Map<String, dynamic>>? pendingRoute;
  @override
  Future<Map<String, dynamic>> snapshot(String tripId) async {
    if (failRead) throw StateError('offline');
    return jsonDecode(jsonEncode(value)) as Map<String, dynamic>;
  }

  @override
  Future<void> consent(String tripId, bool enabled) async {
    consents.add(enabled);
    value['sharing_enabled'] = enabled;
  }

  @override
  Future<void> publish(String tripId, Position p) async {
    publishes++;
  }

  Future<Position> locate() async {
    positions++;
    return Position(
      longitude: 120.60,
      latitude: 16.42,
      timestamp: now,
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
  Future<Map<String, dynamic>> directions(String tripId, Position p) async {
    if (failRoute) {
      throw TripDirectionsException.fromResponse(502, {
        'error_code': 'routing_provider_access_denied',
        'error': 'secret provider details must never be shown',
      });
    }
    if (pendingRoute != null) return pendingRoute!.future;
    return response();
  }

  Map<String, dynamic> response() => {
    'map': jsonDecode(jsonEncode(value)),
    'valid_until': now.add(const Duration(minutes: 10)).toIso8601String(),
    'route': {
      'distance_meters': 1000,
      'travel_time_seconds': 120,
      'traffic_delay_seconds': 30,
      'geometry': {
        'coordinates': [
          [120.60, 16.42],
          [120.5936, 16.4100],
        ],
      },
    },
    'traffic_points': [
      {
        'point': {
          'coordinates': [120.60, 16.42],
        },
        'category': 'JAM',
      },
    ],
  };
}

void main() {
  test(
    'automatic member routes request no GPS and hide self until View Directions',
    () async {
      final repo = FakeRepository();
      repo.value['members'].add(<String, Object>{
        ...repo.value['members'][0],
        'user_id': 'observer',
      });
      final live = LiveTripMapController(
        tripId: 'trip',
        repository: repo,
        locate: repo.locate,
        clock: () => now,
      );
      await live.refresh();
      await live.refreshMemberRoutes();
      expect(live.memberRoutes.keys, ['testing-user']);
      expect(repo.positions, 0);
      expect(repo.publishes, 0);
      expect(live.route, isNull);
      await live.directions();
      expect(live.route, isNotNull);
      live.stopDirections();
      expect(live.route, isNull);
      expect(live.memberRoutes, isNotEmpty);
      live.dispose();
    },
  );
  test(
    'member routing changes with fresh position and survives viewer arrival',
    () async {
      final repo = FakeRepository();
      var time = now;
      final live = LiveTripMapController(
        tripId: 'trip',
        repository: repo,
        locate: repo.locate,
        clock: () => time,
      );
      await live.refresh();
      await live.refreshMemberRoutes();
      final first = live.memberRoutes['testing-user']!['origin_captured_at'];
      time = time.add(const Duration(seconds: 11));
      repo.value['server_time'] = time.toIso8601String();
      repo.value['members'][0]['captured_at'] = time.toIso8601String();
      repo.value['routing_enabled'] =
          false; // viewer arrived, member still approaching
      await live.refresh();
      await live.refreshMemberRoutes();
      expect(live.routingAllowed, false);
      expect(live.memberRoutes, isNotEmpty);
      expect(
        live.memberRoutes['testing-user']!['origin_captured_at'],
        isNot(first),
      );
      repo.value['members'][0]['arrived_at_meeting'] = true;
      repo.value['members'][0]['routing_enabled'] = false;
      await live.refresh();
      expect(live.memberRoutes, isEmpty);
      live.dispose();
    },
  );
  test(
    'meetup end removes all member routes while keeping itinerary pins',
    () async {
      final repo = FakeRepository();
      final live = LiveTripMapController(
        tripId: 'trip',
        repository: repo,
        locate: repo.locate,
        clock: () => now,
      );
      await live.refresh();
      await live.refreshMemberRoutes();
      repo.value['phase'] = 'itinerary';
      repo.value['routing_enabled'] = false;
      await live.refresh();
      expect(live.memberRoutes, isEmpty);
      expect(live.data!['activity_pins'], isNotEmpty);
      live.dispose();
    },
  );
  test(
    'provider access denial is specific and clears previous route overlays',
    () async {
      final repo = FakeRepository();
      final live = LiveTripMapController(
        tripId: 'trip',
        repository: repo,
        locate: repo.locate,
        clock: () => now,
      );
      await live.refresh();
      await live.directions();
      expect(live.route, isNotNull);
      repo.failRoute = true;
      await live.directions();
      expect(live.route, isNull);
      expect(live.traffic, isEmpty);
      expect(live.routeError, contains('routing service denied access'));
      expect(live.routeError, isNot(contains('secret')));
      live.dispose();
    },
  );
  test(
    'watching simulated member movement never publishes the observer position',
    () async {
      final repo = FakeRepository();
      final live = LiveTripMapController(
        tripId: 'trip',
        repository: repo,
        locate: repo.locate,
        clock: () => now,
      );
      await live.refresh();
      expect(live.members.single['latitude'], 16.42);
      repo.value['members'][0]['latitude'] = 16.415;
      await live.refresh();
      expect(live.members.single['latitude'], 16.415);
      expect(repo.positions, 0);
      expect(repo.publishes, 0);
      expect(repo.consents, isEmpty);
      live.dispose();
    },
  );
  test(
    'local timer expires member pins and meetup overlays without a response',
    () async {
      final repo = FakeRepository();
      var time = now;
      final live = LiveTripMapController(
        tripId: 'trip',
        repository: repo,
        locate: repo.locate,
        clock: () => time,
      );
      await live.refresh();
      await live.directions();
      expect(live.route, isNotNull);
      time = now.add(const Duration(minutes: 2));
      expect(live.members, isEmpty);
      time = now.add(const Duration(minutes: 10));
      live.tick();
      expect(live.route, isNull);
      expect(live.traffic, isEmpty);
      expect(live.activity, isNull);
      live.dispose();
    },
  );
  test(
    'sharing explicitly gets fresh GPS, saves consent and publishes; disabling revokes consent',
    () async {
      final repo = FakeRepository();
      final live = LiveTripMapController(
        tripId: 'trip',
        repository: repo,
        locate: repo.locate,
        clock: () => now,
      );
      await live.refresh();
      await live.setSharing(true);
      expect(repo.consents, [true]);
      expect(repo.publishes, 1);
      expect(live.publishing, isTrue);
      await live.setSharing(false);
      expect(repo.consents, [true, false]);
      expect(live.sharingEnabled, isFalse);
      live.dispose();
    },
  );
  test('GPS denial never opts in or publishes', () async {
    final repo = FakeRepository();
    final live = LiveTripMapController(
      tripId: 'trip',
      repository: repo,
      locate: () async => throw StateError('Location denied'),
      clock: () => now,
    );
    await live.refresh();
    await live.setSharing(true);
    expect(repo.consents, isEmpty);
    expect(repo.publishes, 0);
    expect(live.locationError, contains('denied'));
    live.dispose();
  });
  test(
    'failed refresh hides members and directions, and arrival discards in-flight routing',
    () async {
      final repo = FakeRepository();
      final live = LiveTripMapController(
        tripId: 'trip',
        repository: repo,
        locate: repo.locate,
        clock: () => now,
      );
      await live.refresh();
      await live.directions();
      repo.failRead = true;
      await live.refresh();
      expect(live.members, isEmpty);
      expect(live.route, isNull);
      repo.failRead = false;
      await live.refresh();
      repo.pendingRoute = Completer();
      final request = live.directions();
      await Future<void>.delayed(Duration.zero);
      repo.value['routing_enabled'] = false;
      await live.refresh();
      repo.pendingRoute!.complete(repo.response());
      await request;
      expect(live.route, isNull);
      expect(live.traffic, isEmpty);
      live.dispose();
    },
  );
  test('account change removes previous session positions', () async {
    final repo = FakeRepository();
    final live = LiveTripMapController(
      tripId: 'trip',
      repository: repo,
      clock: () => now,
    );
    await live.refresh();
    repo.userId = 'another-user';
    await live.refresh();
    expect(live.data, isNull);
    expect(live.members, isEmpty);
    live.dispose();
  });
  testWidgets(
    'Trip Map uses TomTom widget with server coordinates and live movement',
    (tester) async {
      ItineraryMap.showTiles = false;
      addTearDown(() => ItineraryMap.showTiles = true);
      final repo = FakeRepository();
      final live = LiveTripMapController(
        tripId: 'trip',
        repository: repo,
        locate: repo.locate,
        clock: () => now,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: TripMapScreen(
            trip: TripDetailData.activeMapSample(),
            controller: live,
          ),
        ),
      );
      await tester.pumpAndSettle();
      final map = tester.widget<ItineraryMap>(find.byType(ItineraryMap));
      expect(map.memberRoutes.map((route) => route.id), ['testing-user']);
      expect(map.route, isEmpty); // Observer has not pressed View Directions.
      expect(
        map.pins.firstWhere((p) => p.id == 'member:testing-user').latitude,
        16.42,
      );
      expect(
        map.pins.firstWhere((p) => p.id == 'meeting').longitude,
        closeTo(120.5936, 0.000001),
      );
      expect(find.textContaining('09:00'), findsOneWidget);
      repo.value['members'][0]['latitude'] = 16.415;
      await live.refresh();
      await tester.pump();
      expect(
        tester
            .widget<ItineraryMap>(find.byType(ItineraryMap))
            .pins
            .firstWhere((p) => p.id == 'member:testing-user')
            .latitude,
        16.415,
      );
      expect(repo.publishes, 0);
      await tester.pumpWidget(const SizedBox());
      live.dispose();
    },
  );
}
