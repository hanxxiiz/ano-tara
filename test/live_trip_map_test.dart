import 'dart:async';
import 'dart:convert';
import 'dart:ui' show PointerDeviceKind;
import 'package:anotara/components/atoms/app_icon.dart';
import 'package:anotara/components/atoms/app_avatar.dart';
import 'package:anotara/components/atoms/app_switch.dart';
import 'package:anotara/features/trips/data/live_trip_map_controller.dart';
import 'package:anotara/features/trips/data/live_trip_map_repository.dart';
import 'package:anotara/features/trips/domain/trip_view_models.dart';
import 'package:anotara/features/trips/presentation/screens/trip_map_screen.dart';
import 'package:anotara/features/itinerary/presentation/widgets/itinerary_map.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:iconsax/iconsax.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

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
  'members': <Map<String, dynamic>>[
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
  String? destinationRequested;
  @override
  Future<Map<String, dynamic>> directionsToMember(
    String tripId,
    String memberId,
    Position position,
  ) async {
    destinationRequested = memberId;
    final member = (value['members'] as List).firstWhere(
      (m) => m['user_id'] == memberId,
    );
    return response()..addAll({
      'target_member_id': memberId,
      'target_captured_at': member['captured_at'],
    });
  }

  @override
  String? userId = 'observer';
  Map<String, dynamic> value = fixture();
  final consents = <bool>[];
  int publishes = 0, positions = 0, directionsCalls = 0;
  Stream<Position> Function() watchPosition = () => const Stream.empty();
  TripDirectionsException? routeFailure;
  bool failRead = false, failRoute = false, failMemberRoutes = false;
  TripDirectionsException? memberRouteFailure;
  final pendingMemberRoutes = <String, Completer<Map<String, dynamic>>>{};
  int memberRequests = 0;
  @override
  Future<Map<String, dynamic>> memberDirections(
    String tripId,
    String memberId,
  ) async {
    memberRequests++;
    if (memberRouteFailure != null) throw memberRouteFailure!;
    if (failMemberRoutes) throw StateError('Temporary member routing failure');
    final pending = pendingMemberRoutes[memberId];
    if (pending != null) return pending.future;
    return memberResponse(memberId);
  }

  Map<String, dynamic> memberResponse(String memberId) {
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
      'valid_until': DateTime.parse(
        value['server_time'],
      ).add(const Duration(seconds: 30)).toIso8601String(),
    });
  }

  Completer<Map<String, dynamic>>? pendingRoute;
  Completer<void>? pendingPosition, pendingConsent, pendingSnapshot;
  bool failConsent = false;
  @override
  Future<Map<String, dynamic>> snapshot(String tripId) async {
    await pendingSnapshot?.future;
    if (failRead) throw StateError('offline');
    return jsonDecode(jsonEncode(value)) as Map<String, dynamic>;
  }

  @override
  Future<void> consent(String tripId, bool enabled) async {
    consents.add(enabled);
    await pendingConsent?.future;
    if (failConsent) throw StateError('Unable to save sharing');
    value['sharing_enabled'] = enabled;
  }

  @override
  Future<void> publish(String tripId, Position p) async {
    publishes++;
  }

  Future<Position> locate() async {
    positions++;
    await pendingPosition?.future;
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
    directionsCalls++;
    if (routeFailure != null) throw routeFailure!;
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
  testWidgets(
    'private self pin stays visible with sharing off and never duplicates',
    (tester) async {
      ItineraryMap.showTiles = false;
      addTearDown(() => ItineraryMap.showTiles = true);
      final positions = StreamController<Position>.broadcast();
      final repo = FakeRepository()..watchPosition = () => positions.stream;
      final live = LiveTripMapController(
        tripId: 'trip',
        repository: repo,
        locate: repo.locate,
        watchPosition: repo.watchPosition,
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
      final position = await repo.locate();
      positions.add(position);
      await tester.pumpAndSettle();
      ItineraryMap map() =>
          tester.widget<ItineraryMap>(find.byType(ItineraryMap));
      Iterable<ItineraryMapPin> selfPins() =>
          map().pins.where((p) => p.label == 'You');
      expect(selfPins(), hasLength(1));
      expect(selfPins().single.id, 'member:observer');
      expect(selfPins().single.isMember, true);
      expect(find.text('1 sharing'), findsOneWidget);
      expect(live.sharingEnabled, false);
      expect(live.route, isNull);
      expect(repo.publishes, 0);
      expect(repo.consents, isEmpty);
      expect(live.data!['members'], hasLength(1));

      await live.setSharing(true);
      repo.value['members'].add(<String, dynamic>{
        ...repo.value['members'][0],
        'user_id': 'observer',
        'latitude':
            15.0, // The local pin takes precedence over a server sample.
      });
      await live.refresh();
      await tester.pumpAndSettle();
      expect(repo.consents, [true]);
      expect(repo.publishes, 1);
      expect(selfPins(), hasLength(1));
      expect(selfPins().single.latitude, position.latitude);
      expect(find.text('2 sharing'), findsOneWidget);

      repo.value['members'].removeWhere((m) => m['user_id'] == 'observer');
      await live.setSharing(false);
      await tester.pumpAndSettle();
      positions.add(
        Position.fromMap({...position.toJson(), 'latitude': 16.43}),
      );
      await tester.pumpAndSettle();
      expect(selfPins(), hasLength(1));
      expect(selfPins().single.latitude, 16.43);
      expect(find.text('1 sharing'), findsOneWidget);
      expect(live.sharingEnabled, false);
      expect(repo.publishes, 1);
      expect(repo.consents, [true, false]);
      await live.directions();
      live.stopDirections();
      await tester.pumpAndSettle();
      expect(selfPins(), hasLength(1));
      expect(repo.publishes, 1);
      await tester.pumpWidget(const SizedBox());
      live.dispose();
      await positions.close();
    },
  );

  test('private location stops in background and on account changes', () async {
    final positions = StreamController<Position>.broadcast();
    final repo = FakeRepository()..watchPosition = () => positions.stream;
    final live = LiveTripMapController(
      tripId: 'trip',
      repository: repo,
      locate: repo.locate,
      watchPosition: repo.watchPosition,
      clock: () => now,
    );
    await live.start();
    final position = await repo.locate();
    positions.add(position);
    await Future<void>.delayed(Duration.zero);
    expect(live.viewerPosition, position);
    expect(positions.hasListener, true);
    live.setActive(false);
    expect(positions.hasListener, false);
    expect(live.viewerPosition, isNull);
    positions.add(position);
    await Future<void>.delayed(Duration.zero);
    expect(live.viewerPosition, isNull);
    live.setActive(true);
    await live.refresh();
    positions.add(position);
    await Future<void>.delayed(Duration.zero);
    expect(live.viewerPosition, position);
    repo.userId = 'another-user';
    await live.refresh();
    expect(live.viewerPosition, isNull);
    expect(positions.hasListener, false);
    expect(repo.publishes, 0);
    expect(repo.consents, isEmpty);
    live.dispose();
    await positions.close();
  });

  test(
    'private GPS denial stays quiet and an explicit action can restore it',
    () async {
      var watches = 0;
      final positions = StreamController<Position>.broadcast();
      final repo = FakeRepository()
        ..watchPosition = () {
          watches++;
          return Stream.error(StateError('Location denied'));
        };
      final live = LiveTripMapController(
        tripId: 'trip',
        repository: repo,
        locate: repo.locate,
        watchPosition: () => repo.watchPosition(),
        clock: () => now,
      );
      await live.start();
      await Future<void>.delayed(Duration.zero);
      live.tick();
      await live.refresh();
      expect(watches, 1);
      expect(live.viewerPosition, isNull);
      expect(live.locationError, isNull);
      expect(live.sharingEnabled, false);
      expect(repo.publishes, 0);
      expect(repo.consents, isEmpty);
      repo.watchPosition = () => positions.stream;
      await live.directions();
      expect(positions.hasListener, true);
      live.stopDirections();
      expect(live.viewerPosition, isNotNull);
      expect(repo.publishes, 0);
      live.dispose();
      expect(positions.hasListener, false);
      await positions.close();
    },
  );

  testWidgets(
    'member filter shows five users, scrolls to others and back to close without retry warnings',
    (tester) async {
      ItineraryMap.showTiles = false;
      addTearDown(() => ItineraryMap.showTiles = true);
      tester.view.physicalSize = const Size(393, 852);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final repo = FakeRepository()..failMemberRoutes = true;
      final sample = Map<String, dynamic>.from(repo.value['members'][0]);
      repo.value['members'] = [
        for (var i = 1; i <= 12; i++)
          <String, dynamic>{
            ...sample,
            'user_id': 'member-$i',
            'name': 'Person $i',
          },
      ];
      final live = LiveTripMapController(
        tripId: 'trip',
        repository: repo,
        watchPosition: repo.watchPosition,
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
      expect(live.memberRouteError, isNotNull);
      expect(find.text(live.memberRouteError!), findsNothing);
      await tester.tap(find.byTooltip('Filter members'));
      await tester.pumpAndSettle();
      for (var i = 1; i <= 5; i++) {
        expect(find.byTooltip('Focus Person $i').hitTestable(), findsOneWidget);
      }
      expect(find.byTooltip('Focus Person 6').hitTestable(), findsNothing);
      final list = find.byKey(const Key('trip_map_member_scroll'));
      await tester.drag(list, const Offset(0, -350));
      await tester.pumpAndSettle();
      final visible = [
        for (var i = 1; i <= 12; i++)
          if (find
              .byTooltip('Focus Person $i')
              .hitTestable()
              .evaluate()
              .isNotEmpty)
            i,
      ];
      expect(visible, hasLength(5));
      expect(visible.any((index) => index > 5), true);
      expect(find.byTooltip('Close member picker').hitTestable(), findsNothing);
      await tester.drag(list, const Offset(0, 1000));
      await tester.pumpAndSettle();
      expect(
        find.byTooltip('Close member picker').hitTestable(),
        findsOneWidget,
      );
      await tester.tap(find.byTooltip('Close member picker'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Filter members').hitTestable(), findsOneWidget);
      expect(repo.positions, 0);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      live.dispose();
    },
  );

  test(
    'profile photos resolve storage paths and reuse cached profile reads',
    () async {
      var profileReads = 0;
      final httpClient = MockClient((request) async {
        final Object response;
        if (request.url.path.endsWith('/anotara_get_trip_route_map')) {
          final value = fixture();
          value['members'].add(<String, dynamic>{
            ...value['members'][0],
            'user_id': 'photo-user',
          });
          response = value;
        } else {
          profileReads++;
          expect(request.url.queryParameters['select'], contains('avatar_url'));
          response = [
            {
              'id': 'testing-user',
              'first_name': 'Testing',
              'last_name': 'User',
              'avatar_url': 'testing-user/photo.png',
            },
            {
              'id': 'photo-user',
              'first_name': 'Photo',
              'avatar_url': 'https://images.example.com/avatar.png',
            },
          ];
        }
        return http.Response(
          jsonEncode(response),
          200,
          request: request,
          headers: {'content-type': 'application/json'},
        );
      });
      final client = SupabaseClient(
        'https://example.supabase.co',
        'public-test-key',
        httpClient: httpClient,
      );
      addTearDown(client.dispose);
      final repo = SupabaseLiveTripMapRepository(client);
      final first = await repo.snapshot('trip');
      expect(
        first['members'][0]['avatar_url'],
        'https://example.supabase.co/storage/v1/object/public/profile-avatars/testing-user/photo.png',
      );
      expect(
        first['members'][1]['avatar_url'],
        'https://images.example.com/avatar.png',
      );
      final second = await repo.snapshot('trip');
      expect(
        second['members'][0]['avatar_url'],
        first['members'][0]['avatar_url'],
      );
      expect(profileReads, 1);
    },
  );

  test(
    'route snapshots preserve fetched photos while explicit photo removal clears them',
    () async {
      final repo = FakeRepository();
      repo.value['members'][0]['avatar_url'] =
          'https://images.example.com/avatar.png';
      repo.value['viewer_avatar_url'] = 'https://images.example.com/you.png';
      final live = LiveTripMapController(
        tripId: 'trip',
        repository: repo,
        watchPosition: repo.watchPosition,
        locate: repo.locate,
        clock: () => now,
      );
      await live.refresh();
      final response = repo.response();
      response['map']['members'][0].remove('avatar_url');
      response['map'].remove('viewer_avatar_url');
      repo.pendingRoute = Completer<Map<String, dynamic>>()..complete(response);
      await live.directions();
      expect(
        live.members.single['avatar_url'],
        'https://images.example.com/avatar.png',
      );
      expect(
        live.data!['viewer_avatar_url'],
        'https://images.example.com/you.png',
      );
      repo.value['members'][0]['avatar_url'] = null;
      await live.refresh();
      expect(live.members.single['avatar_url'], isNull);
      live.dispose();
    },
  );

  test(
    'sharing starts off and revokes saved consent without publishing',
    () async {
      final repo = FakeRepository();
      repo.value['sharing_enabled'] = true;
      final live = LiveTripMapController(
        tripId: 'trip',
        repository: repo,
        watchPosition: repo.watchPosition,
        locate: repo.locate,
        clock: () => now,
      );
      expect(live.sharingEnabled, false);
      await live.start();
      expect(live.sharingEnabled, false);
      expect(live.publishing, false);
      expect(repo.consents, [false]);
      expect(repo.positions, 0);
      expect(repo.publishes, 0);
      live.dispose();
    },
  );

  test(
    'background directions stay interactive and cooldown retries preserve the route',
    () async {
      final repo = FakeRepository();
      var time = now;
      final live = LiveTripMapController(
        tripId: 'trip',
        repository: repo,
        watchPosition: repo.watchPosition,
        locate: repo.locate,
        clock: () => time,
      );
      await live.refresh();
      await live.directions();
      final route = live.route;
      time = now.add(const Duration(seconds: 15));
      repo.value['server_time'] = time.toIso8601String();
      repo.pendingRoute = Completer<Map<String, dynamic>>();
      live.tick();
      await Future<void>.delayed(Duration.zero);
      expect(live.routingBusy, false);
      expect(live.navigating, true);
      expect(live.route, same(route));
      repo.pendingRoute!.completeError(
        TripDirectionsException.fromResponse(429, {'retry_after_seconds': 10}),
      );
      await Future<void>.delayed(Duration.zero);
      expect(live.routeError, isNull);
      expect(live.route, same(route));
      expect(live.navigating, true);
      final calls = repo.directionsCalls;
      repo.pendingRoute = null;
      time = time.add(const Duration(seconds: 9));
      repo.value['server_time'] = time.toIso8601String();
      live.tick();
      await Future<void>.delayed(Duration.zero);
      expect(repo.directionsCalls, calls);
      time = time.add(const Duration(seconds: 1));
      repo.value['server_time'] = time.toIso8601String();
      live.tick();
      await Future<void>.delayed(Duration.zero);
      expect(repo.directionsCalls, calls + 1);
      expect(live.route, isNotNull);
      expect(live.routingBusy, false);
      live.dispose();
    },
  );

  test(
    'a temporary background failure preserves a valid route and stop cancels retries',
    () async {
      final repo = FakeRepository();
      final live = LiveTripMapController(
        tripId: 'trip',
        repository: repo,
        watchPosition: repo.watchPosition,
        locate: repo.locate,
        clock: () => now,
      );
      await live.refresh();
      await live.directions();
      final route = live.route;
      repo.routeFailure = TripDirectionsException.fromResponse(503, {});
      await live.directions(background: true);
      expect(live.route, same(route));
      expect(live.routeError, isNull);
      expect(live.navigating, true);
      live.stopDirections();
      expect(live.route, isNull);
      expect(live.navigating, false);
      live.dispose();
    },
  );

  test(
    'initial cooldown is silent and authorization failures still remove routes',
    () async {
      final repo = FakeRepository()
        ..routeFailure = TripDirectionsException.fromResponse(429, {});
      final live = LiveTripMapController(
        tripId: 'trip',
        repository: repo,
        watchPosition: repo.watchPosition,
        locate: repo.locate,
        clock: () => now,
      );
      await live.refresh();
      await live.directions();
      expect(live.routeError, isNull);
      expect(live.routingBusy, false);
      expect(live.navigating, true);
      await live.directions();
      expect(repo.directionsCalls, 1);
      live.stopDirections();
      repo.routeFailure = null;
      await live.directions();
      repo.routeFailure = TripDirectionsException.fromResponse(403, {});
      await live.directions(background: true);
      expect(live.route, isNull);
      expect(live.navigating, false);
      expect(live.routeError, contains('Going membership'));
      live.dispose();
    },
  );

  test(
    'meetup requests keep the deployed API format; itinerary requests use current-place routing',
    () async {
      final requests = <Map<String, dynamic>>[];
      var phase = 'meetup';
      final httpClient = MockClient((request) async {
        final Object response;
        if (request.url.path.endsWith('/anotara_get_trip_route_map')) {
          response = fixture()..['phase'] = phase;
        } else if (request.url.path.endsWith('/meeting-route')) {
          requests.add(jsonDecode(request.body) as Map<String, dynamic>);
          response = FakeRepository().response();
        } else {
          response = <Object>[];
        }
        return http.Response(
          jsonEncode(response),
          200,
          headers: {'content-type': 'application/json'},
          request: request,
        );
      });
      final client = SupabaseClient(
        'https://example.supabase.co',
        'public-test-key',
        httpClient: httpClient,
      );
      addTearDown(client.dispose);
      final repo = SupabaseLiveTripMapRepository(client);
      final position = await FakeRepository().locate();
      await repo.snapshot('trip');
      await repo.directions('trip', position);
      expect(requests.single.containsKey('to_current_place'), false);
      phase = 'itinerary';
      await repo.snapshot('trip');
      await repo.directions('trip', position);
      expect(requests.last['to_current_place'], true);
    },
  );

  test(
    'sharing switches immediately and off cancels pending GPS without publishing',
    () async {
      final repo = FakeRepository()..pendingPosition = Completer<void>();
      final live = LiveTripMapController(
        tripId: 'trip',
        repository: repo,
        watchPosition: repo.watchPosition,
        locate: repo.locate,
        clock: () => now,
      );
      await live.refresh();
      final enable = live.setSharing(true);
      expect(live.sharingEnabled, true);
      final disable = live.setSharing(false);
      expect(live.sharingEnabled, false);
      await disable;
      expect(repo.consents, [false]);
      repo.pendingPosition!.complete();
      await enable;
      expect(repo.publishes, 0);
      expect(live.sharingEnabled, false);
      expect(live.sharingBusy, false);
      live.dispose();
    },
  );

  test(
    'queued sharing withdrawal is the final write after in-flight consent',
    () async {
      final repo = FakeRepository()..pendingConsent = Completer<void>();
      final live = LiveTripMapController(
        tripId: 'trip',
        repository: repo,
        watchPosition: repo.watchPosition,
        locate: repo.locate,
        clock: () => now,
      );
      await live.refresh();
      final enable = live.setSharing(true);
      await Future<void>.delayed(Duration.zero);
      expect(repo.consents, [true]);
      final disable = live.setSharing(false);
      expect(live.sharingEnabled, false);
      repo.pendingConsent!.complete();
      await Future.wait([enable, disable]);
      expect(repo.consents, [true, false]);
      expect(repo.publishes, 0);
      expect(live.sharingEnabled, false);
      live.dispose();
    },
  );

  test(
    'sharing does not wait for snapshot or profile refresh and failed consent rolls back',
    () async {
      final repo = FakeRepository();
      final live = LiveTripMapController(
        tripId: 'trip',
        repository: repo,
        watchPosition: repo.watchPosition,
        locate: repo.locate,
        clock: () => now,
      );
      await live.refresh();
      repo.pendingSnapshot = Completer<void>();
      await live.setSharing(true);
      expect(live.sharingBusy, false);
      expect(live.sharingEnabled, true);
      await live.setSharing(false);
      expect(live.sharingEnabled, false);
      expect(repo.positions, 1);
      repo.pendingSnapshot!.complete();
      await Future<void>.delayed(Duration.zero);
      repo.failConsent = true;
      final enable = live.setSharing(true);
      expect(live.sharingEnabled, true);
      await enable;
      expect(live.sharingEnabled, false);
      expect(live.locationError, contains('Unable to save sharing'));
      live.dispose();
    },
  );

  test('sharing and directions coalesce concurrent GPS requests', () async {
    final repo = FakeRepository()..pendingPosition = Completer<void>();
    final live = LiveTripMapController(
      tripId: 'trip',
      repository: repo,
      watchPosition: repo.watchPosition,
      locate: repo.locate,
      clock: () => now,
    );
    await live.refresh();
    final share = live.setSharing(true);
    final directions = live.directions();
    expect(repo.positions, 1);
    repo.pendingPosition!.complete();
    await Future.wait([share, directions]);
    expect(live.route, isNotNull);
    expect(live.publishing, true);
    live.dispose();
  });

  test('unchanged timer ticks do not rebuild the map', () async {
    final repo = FakeRepository();
    var time = now;
    final live = LiveTripMapController(
      tripId: 'trip',
      repository: repo,
      watchPosition: repo.watchPosition,
      locate: repo.locate,
      clock: () => time,
    );
    await live.refresh();
    await live.refreshMemberRoutes();
    var updates = 0;
    live.addListener(() => updates++);
    for (var second = 1; second <= 4; second++) {
      time = now.add(Duration(seconds: second));
      live.tick();
    }
    expect(updates, 0);
    time = now.add(const Duration(minutes: 2));
    live.tick();
    expect(updates, greaterThan(0));
    live.dispose();
  });

  for (final kind in [PointerDeviceKind.touch, PointerDeviceKind.mouse]) {
    testWidgets('short $kind header drag collapses and reopens the map sheet', (
      tester,
    ) async {
      ItineraryMap.showTiles = false;
      addTearDown(() => ItineraryMap.showTiles = true);
      tester.view.physicalSize = const Size(393, 852);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final repo = FakeRepository();
      final live = LiveTripMapController(
        tripId: 'trip',
        repository: repo,
        watchPosition: repo.watchPosition,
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
      final sheet = find.byKey(const Key('trip_map_sheet'));
      final header = find.byKey(const Key('trip_map_sheet_drag_area'));
      final initialHeight = tester.getSize(sheet).height;
      Future<void> dragHeader(double distance) async {
        final gesture = await tester.startGesture(
          tester.getCenter(header),
          kind: kind,
        );
        for (var step = 0; step < 7; step++) {
          await gesture.moveBy(Offset(0, distance / 7));
          await tester.pump(const Duration(milliseconds: 100));
        }
        await gesture.up();
      }

      await dragHeader(70);
      await tester.pumpAndSettle();
      expect(tester.getSize(sheet).height, lessThan(initialHeight - 100));
      expect(find.text('View Directions'), findsNothing);
      expect(header.hitTestable(), findsOneWidget);
      await dragHeader(-70);
      await tester.pumpAndSettle();
      expect(tester.getSize(sheet).height, closeTo(initialHeight, 1));
      expect(find.text('View Directions').hitTestable(), findsOneWidget);
      expect(repo.positions, 0);
      await tester.pumpWidget(const SizedBox());
      live.dispose();
    });
  }

  for (final (category, icon) in [
    ('Accommodation', Iconsax.home_25),
    ('Activity', Iconsax.routing5),
    ('Dining', Iconsax.reserve5),
  ]) {
    testWidgets('map sheet uses the $category icon and can be dragged', (
      tester,
    ) async {
      ItineraryMap.showTiles = false;
      addTearDown(() => ItineraryMap.showTiles = true);
      tester.view.physicalSize = const Size(393, 852);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final repo = FakeRepository();
      repo.value['current_activity'].addAll({
        'category': category,
        'day_number': 2,
        'title': 'Meet Up - Cebu Routing Test',
        'address': 'Baguio, Benguet',
      });
      final live = LiveTripMapController(
        tripId: 'trip',
        repository: repo,
        watchPosition: repo.watchPosition,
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
      expect(
        tester
            .widget<AppIcon>(find.byKey(const Key('trip_map_activity_icon')))
            .icon,
        icon,
      );
      expect(find.text('Day 2'), findsOneWidget);
      expect(find.text('9:00 – 9:10 AM'), findsOneWidget);
      expect(find.text('Baguio, Benguet'), findsOneWidget);
      expect(find.byTooltip('Recenter map'), findsNothing);
      expect(repo.positions, 0);
      final sheet = find.byKey(const Key('trip_map_sheet'));
      final initialHeight = tester.getSize(sheet).height;
      await tester.drag(
        find.byKey(const Key('trip_map_sheet_handle')),
        const Offset(0, 500),
      );
      await tester.pumpAndSettle();
      final collapsedRect = tester.getRect(sheet);
      final headerRect = tester.getRect(
        find.byKey(const Key('trip_map_activity_header')),
      );
      expect(collapsedRect.height, lessThan(initialHeight));
      expect(headerRect.top, greaterThan(collapsedRect.top));
      expect(headerRect.bottom, lessThan(collapsedRect.bottom));
      expect(collapsedRect.bottom - headerRect.bottom, closeTo(14, 1));
      expect(find.text('Day 2').hitTestable(), findsOneWidget);
      expect(find.text('9:00 – 9:10 AM').hitTestable(), findsOneWidget);
      expect(find.text('Baguio, Benguet'), findsNothing);
      expect(find.text('View Directions'), findsNothing);
      expect(find.byType(AppSwitch), findsNothing);
      await tester.drag(
        find.byKey(const Key('trip_map_sheet_handle')),
        const Offset(0, -600),
      );
      await tester.pumpAndSettle();
      final configuration = tester.widget<DraggableScrollableSheet>(
        find.byType(DraggableScrollableSheet),
      );
      expect(
        tester.getSize(sheet).height,
        closeTo(
          configuration.controller!.sizeToPixels(configuration.maxChildSize),
          1,
        ),
      );
      final sharingPanel = find.byKey(const Key('trip_map_sharing_panel'));
      expect(
        tester.getRect(sheet).bottom - tester.getRect(sharingPanel).bottom,
        closeTo(14, 1),
      );
      expect(find.text('Start sharing from this device'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('View Directions'));
      await tester.pumpAndSettle();
      expect(live.route, isNotNull);
      expect(repo.positions, 1);
      await tester.ensureVisible(find.byType(AppSwitch));
      await tester.tap(find.byType(AppSwitch));
      await tester.pumpAndSettle();
      expect(repo.consents, [true]);
      await tester.pumpWidget(const SizedBox());
      live.dispose();
    });
  }

  testWidgets(
    'self selection routes to the place and selecting a person again shows everyone',
    (tester) async {
      ItineraryMap.showTiles = false;
      addTearDown(() => ItineraryMap.showTiles = true);
      final repo = FakeRepository()..userId = 'testing-user';
      repo.value['members'].add(<String, Object>{
        ...repo.value['members'][0],
        'user_id': 'ana-user',
        'name': 'Ana',
      });
      final live = LiveTripMapController(
        tripId: 'trip',
        repository: repo,
        watchPosition: repo.watchPosition,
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
      await tester.tap(find.byTooltip('Filter members'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Focus You'));
      await tester.pumpAndSettle();
      var map = tester.widget<ItineraryMap>(find.byType(ItineraryMap));
      expect(
        map.pins.firstWhere((p) => p.id == 'member:ana-user').opacity,
        0.25,
      );
      expect(map.pins.firstWhere((p) => p.id == 'meeting').opacity, 1);
      await tester.tap(find.text('View Directions'));
      await tester.pumpAndSettle();
      expect(repo.positions, 1);
      expect(repo.destinationRequested, isNull);
      expect(live.route, isNotNull);
      map = tester.widget<ItineraryMap>(find.byType(ItineraryMap));
      expect(map.routeColor, ItineraryMap.focusedRouteColor);
      await tester.tap(find.byTooltip('Focus Ana'));
      await tester.pumpAndSettle();
      map = tester.widget<ItineraryMap>(find.byType(ItineraryMap));
      expect(
        map.pins.firstWhere((p) => p.id == 'member:testing-user').opacity,
        0.25,
      );
      expect(map.pins.firstWhere((p) => p.id == 'member:ana-user').opacity, 1);
      expect(map.pins.firstWhere((p) => p.id == 'meeting').opacity, 1);
      expect(find.text('Get route'), findsOneWidget);
      await tester.tap(find.byTooltip('Focus Ana'));
      await tester.pumpAndSettle();
      map = tester.widget<ItineraryMap>(find.byType(ItineraryMap));
      expect(map.pins.every((p) => p.opacity == 1), true);
      expect(find.text('Get route'), findsNothing);
      expect(live.route, isNull);
      await tester.pumpWidget(const SizedBox());
      live.dispose();
    },
  );

  test(
    'self directions remain available for the current place after meetup',
    () async {
      final repo = FakeRepository();
      repo.value['phase'] = 'itinerary';
      repo.value['routing_enabled'] = false;
      final live = LiveTripMapController(
        tripId: 'trip',
        repository: repo,
        watchPosition: repo.watchPosition,
        locate: repo.locate,
        clock: () => now,
      );
      await live.refresh();
      expect(live.routingAllowed, false);
      expect(live.placeRoutingAllowed, true);
      await live.directions();
      expect(live.route, isNotNull);
      live.dispose();
    },
  );

  test(
    'direct member navigation uses GPS on request and clears a revoked target',
    () async {
      final repo = FakeRepository();
      final live = LiveTripMapController(
        tripId: 'trip',
        repository: repo,
        watchPosition: repo.watchPosition,
        locate: repo.locate,
        clock: () => now,
      );
      await live.refresh();
      expect(repo.positions, 0);
      await live.directions(targetMemberId: 'testing-user');
      expect(repo.destinationRequested, 'testing-user');
      expect(repo.positions, 1);
      expect(repo.publishes, 0);
      expect(live.route, isNotNull);
      expect(live.destinationMemberId, 'testing-user');
      repo.value['members'] = [];
      await live.refresh();
      expect(live.route, isNull);
      expect(live.navigating, false);
      live.dispose();
    },
  );

  testWidgets(
    'member picker focuses a person, routes to them and restores the overview',
    (tester) async {
      ItineraryMap.showTiles = false;
      addTearDown(() => ItineraryMap.showTiles = true);
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final repo = FakeRepository();
      repo.value['members'].add(<String, Object>{
        ...repo.value['members'][0],
        'user_id': 'other-member',
        'name': 'Ana Cruz',
      });
      final live = LiveTripMapController(
        tripId: 'trip',
        repository: repo,
        watchPosition: repo.watchPosition,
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
      await tester.drag(
        find.byKey(const Key('trip_map_sheet_handle')),
        const Offset(0, 500),
      );
      await tester.pumpAndSettle();
      final overviewRoutes = tester
          .widget<ItineraryMap>(find.byType(ItineraryMap))
          .memberRoutes;
      expect(overviewRoutes, hasLength(2));
      for (final route in overviewRoutes) {
        expect(
          HSLColor.fromColor(route.color).hue,
          isNot(inInclusiveRange(190, 235)),
        );
        expect(
          route.color.computeLuminance(),
          greaterThan(ItineraryMap.focusedRouteColor.computeLuminance()),
        );
      }
      await tester.tap(find.byTooltip('Filter members'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Focus Testing User'));
      await tester.pumpAndSettle();
      var map = tester.widget<ItineraryMap>(find.byType(ItineraryMap));
      expect(
        map.pins.firstWhere((p) => p.id == 'member:other-member').opacity,
        0.25,
      );
      expect(map.highlightedId, 'member:testing-user');
      expect(map.memberRoutes.single.id, 'testing-user');
      expect(map.memberRoutes.single.color, ItineraryMap.focusedRouteColor);
      expect(repo.positions, 0);
      expect(find.textContaining('from Burnham Park'), findsOneWidget);
      expect(find.text('Get route').hitTestable(), findsOneWidget);
      expect(find.byType(AppSwitch), findsNothing);
      expect(
        tester
            .widget<AppAvatar>(
              find.byKey(const Key('trip_map_selected_member_avatar')),
            )
            .imageUrl,
        isNull,
      );
      final sheet = find.byKey(const Key('trip_map_sheet'));
      expect(tester.getSize(sheet).height, lessThan(270));
      expect(
        tester
            .getSize(find.byKey(const Key('trip_map_member_route_button')))
            .width,
        closeTo(tester.getSize(sheet).width - 40, 1),
      );
      await tester.tap(find.text('Get route'));
      await tester.pumpAndSettle();
      expect(repo.destinationRequested, 'testing-user');
      map = tester.widget<ItineraryMap>(find.byType(ItineraryMap));
      expect(map.route, isNotEmpty);
      expect(map.routeColor, ItineraryMap.focusedRouteColor);
      expect(map.memberRoutes, isEmpty);
      expect(find.text('Stop route'), findsOneWidget);
      expect(find.text('2\nmin'), findsNothing);
      expect(find.text('Estimated drive'), findsNothing);
      await tester.tap(find.byTooltip('Show all members'));
      await tester.pumpAndSettle();
      map = tester.widget<ItineraryMap>(find.byType(ItineraryMap));
      expect(
        map.pins.firstWhere((p) => p.id == 'member:other-member').opacity,
        1,
      );
      expect(live.route, isNull);
      expect(live.destinationMemberId, isNull);
      expect(
        map.memberRoutes.every(
          (route) => route.color != ItineraryMap.focusedRouteColor,
        ),
        true,
      );
      expect(find.text('View Directions').hitTestable(), findsOneWidget);
      expect(find.byType(AppSwitch).hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      live.dispose();
    },
  );

  test(
    'member route refresh starts early and replaces geometry without an empty frame',
    () async {
      final repo = FakeRepository();
      var time = now;
      final live = LiveTripMapController(
        tripId: 'trip',
        repository: repo,
        watchPosition: repo.watchPosition,
        locate: repo.locate,
        clock: () => time,
      );
      await live.refresh();
      await live.refreshMemberRoutes();
      final previous = live.memberRoutes['testing-user'];
      var notifications = 0;
      live.addListener(() => notifications++);
      time = now.add(const Duration(seconds: 14));
      await live.refreshMemberRoutes();
      expect(repo.memberRequests, 1);
      expect(notifications, 0);
      time = now.add(const Duration(seconds: 15));
      final pending = Completer<Map<String, dynamic>>();
      repo.pendingMemberRoutes['testing-user'] = pending;
      final refresh = live.refreshMemberRoutes();
      await live.refreshMemberRoutes();
      expect(repo.memberRequests, 2);
      expect(live.memberRoutes['testing-user'], same(previous));
      expect(notifications, 0);
      time = now.add(const Duration(seconds: 22));
      repo.value['server_time'] = time.toIso8601String();
      expect(live.memberRoutes['testing-user'], same(previous));
      pending.complete(repo.memberResponse('testing-user'));
      await refresh;
      expect(live.memberRoutes['testing-user'], isNot(same(previous)));
      expect(live.memberRoutes, hasLength(1));
      expect(notifications, 1);
      expect(repo.positions, 0);
      live.dispose();
    },
  );

  test(
    'temporary member route failures retain valid routes without repeated rebuilds',
    () async {
      final repo = FakeRepository();
      var time = now;
      final live = LiveTripMapController(
        tripId: 'trip',
        repository: repo,
        watchPosition: repo.watchPosition,
        locate: repo.locate,
        clock: () => time,
      );
      await live.refresh();
      await live.refreshMemberRoutes();
      final previous = live.memberRoutes['testing-user'];
      var notifications = 0;
      live.addListener(() => notifications++);
      repo.memberRouteFailure = const TripDirectionsException(
        'Temporary failure',
        status: 502,
      );
      time = now.add(const Duration(seconds: 15));
      await live.refreshMemberRoutes();
      expect(live.memberRoutes['testing-user'], same(previous));
      expect(notifications, 1);
      time = now.add(const Duration(seconds: 25));
      await live.refreshMemberRoutes();
      expect(live.memberRoutes['testing-user'], same(previous));
      expect(notifications, 1);
      time = now.add(const Duration(seconds: 31));
      expect(live.memberRoutes, isEmpty); // Never extend server validity.
      live.dispose();
    },
  );

  test(
    'member movement during calculation keeps the valid route until a matching replacement',
    () async {
      final repo = FakeRepository();
      var time = now;
      final live = LiveTripMapController(
        tripId: 'trip',
        repository: repo,
        watchPosition: repo.watchPosition,
        locate: repo.locate,
        clock: () => time,
      );
      await live.refresh();
      await live.refreshMemberRoutes();
      final previous = live.memberRoutes['testing-user'];
      time = now.add(const Duration(seconds: 11));
      repo.value['server_time'] = time.toIso8601String();
      repo.value['members'][0]['captured_at'] = time.toIso8601String();
      await live.refresh();
      final pending = Completer<Map<String, dynamic>>();
      repo.pendingMemberRoutes['testing-user'] = pending;
      final refresh = live.refreshMemberRoutes();
      time = now.add(const Duration(seconds: 12));
      repo.value['server_time'] = time.toIso8601String();
      repo.value['members'][0]['captured_at'] = time.toIso8601String();
      pending.complete(
        repo.memberResponse('testing-user')..addAll({
          'route': null,
          'origin_captured_at': now
              .add(const Duration(seconds: 11))
              .toIso8601String(),
        }),
      );
      await refresh;
      expect(live.memberRoutes['testing-user'], same(previous));
      time = now.add(const Duration(seconds: 22));
      repo.value['server_time'] = time.toIso8601String();
      repo.pendingMemberRoutes.clear();
      await live.refreshMemberRoutes();
      expect(live.memberRoutes['testing-user'], isNot(same(previous)));
      expect(
        live.memberRoutes['testing-user']!['origin_captured_at'],
        now.add(const Duration(seconds: 12)).toIso8601String(),
      );
      repo.value['members']
          .clear(); // Withdrawal removes the cached line immediately.
      await live.refresh();
      expect(live.memberRoutes, isEmpty);
      live.dispose();
    },
  );

  test(
    'member route authorization failures clear cached geometry immediately',
    () async {
      for (final status in [401, 403]) {
        final repo = FakeRepository();
        var time = now;
        final live = LiveTripMapController(
          tripId: 'trip',
          repository: repo,
          watchPosition: repo.watchPosition,
          locate: repo.locate,
          clock: () => time,
        );
        await live.refresh();
        await live.refreshMemberRoutes();
        expect(live.memberRoutes, isNotEmpty);
        repo.memberRouteFailure = TripDirectionsException(
          'Access denied',
          status: status,
        );
        time = now.add(const Duration(seconds: 15));
        await live.refreshMemberRoutes();
        expect(live.memberRoutes, isEmpty);
        live.dispose();
      }
    },
  );

  test(
    'automatic member routes do not request or publish viewer GPS',
    () async {
      final repo = FakeRepository();
      repo.value['members'].add(<String, Object>{
        ...repo.value['members'][0],
        'user_id': 'observer',
      });
      final live = LiveTripMapController(
        tripId: 'trip',
        repository: repo,
        watchPosition: repo.watchPosition,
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
        watchPosition: repo.watchPosition,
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
        watchPosition: repo.watchPosition,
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
        watchPosition: repo.watchPosition,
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
        watchPosition: repo.watchPosition,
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
        watchPosition: repo.watchPosition,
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
        watchPosition: repo.watchPosition,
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
      watchPosition: repo.watchPosition,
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
        watchPosition: repo.watchPosition,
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
      watchPosition: repo.watchPosition,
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
        watchPosition: repo.watchPosition,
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
      final venuePins = map.pins.where((pin) => pin.neobrutalist).toList();
      expect(venuePins, hasLength(1));
      expect(venuePins.single.label, 'Burnham Park');
      expect(map.highlightedId, 'meeting');
      expect(
        map.pins.firstWhere((p) => p.id == 'meeting').neobrutalist,
        isTrue,
      );
      expect(find.text('1 sharing'), findsOneWidget);
      final counter = tester.getRect(
        find.byKey(const Key('trip_map_sharing_count')),
      );
      final picker = tester.getRect(
        find.byKey(const Key('trip_map_member_picker')),
      );
      expect(counter.left, lessThan(picker.left));
      expect(counter.center.dy, closeTo(picker.center.dy, 0.1));
      expect(find.byKey(const Key('trip_map_member_count')), findsNothing);
      expect(counter.right, lessThanOrEqualTo(tester.view.physicalSize.width));
      expect(map.route, isEmpty); // Observer has not pressed View Directions.
      expect(
        map.pins.firstWhere((p) => p.id == 'member:testing-user').latitude,
        16.42,
      );
      expect(
        map.pins.firstWhere((p) => p.id == 'meeting').longitude,
        closeTo(120.5936, 0.000001),
      );
      expect(find.text('9:00 – 9:10 AM'), findsOneWidget);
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
      repo.value['current_activity'].addAll({
        'latitude': 16.45,
        'longitude': 120.65,
        'location_name': 'Botanical Garden',
      });
      repo.value['activity_pins'][0].addAll({
        'latitude': 16.45,
        'longitude': 120.65,
        'location_name': 'Botanical Garden',
      });
      await live.refresh();
      await tester.pump();
      final updatedMap = tester.widget<ItineraryMap>(find.byType(ItineraryMap));
      final labelledVenues = updatedMap.pins
          .where(
            (pin) =>
                pin.neobrutalist &&
                (pin.showLabel || pin.id == updatedMap.highlightedId),
          )
          .toList();
      expect(labelledVenues, hasLength(1));
      expect(labelledVenues.single.label, 'Botanical Garden');
      await tester.pumpWidget(const SizedBox());
      live.dispose();
    },
  );
}
