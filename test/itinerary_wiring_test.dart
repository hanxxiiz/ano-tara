import 'dart:convert';
import 'package:anotara/features/itinerary/data/manual_itinerary_repository.dart';
import 'package:anotara/features/itinerary/data/place_service.dart';
import 'package:anotara/features/itinerary/data/tomtom_service.dart';
import 'package:anotara/features/trips/data/trip_repository.dart';
import 'package:anotara/features/itinerary/presentation/screens/itinerary_entry_form_screen.dart';
import 'package:anotara/features/itinerary/presentation/screens/itinerary_screen.dart';
import 'package:anotara/features/itinerary/presentation/widgets/itinerary_map.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _Backend extends ManualItineraryRepository {
  _Backend()
    : super(
        SupabaseClient(
          'https://example.test',
          'test',
          authOptions: const AuthClientOptions(autoRefreshToken: false),
        ),
      );
  List<ItineraryEntry> rows = [];
  ItineraryEntry? saved;
  bool fail = false;
  @override
  Future<List<ItineraryEntry>> list(String tripId) async => rows;
  @override
  Future<String> create(String tripId, ItineraryEntry entry) async {
    if (fail) throw StateError('rejected');
    saved = entry;
    return 'server-id';
  }

  @override
  Future<void> update(ItineraryEntry entry) async {
    if (fail) throw StateError('rejected');
    saved = entry;
  }

  @override
  Future<void> delete(String id) async {
    if (fail) throw StateError('rejected');
  }
}

void main() {
  test('trip list loads the signed-in user’s persisted trip IDs', () async {
    final payload = base64Url
        .encode(utf8.encode(jsonEncode({'sub': 'user-1', 'exp': 4102444800})))
        .replaceAll('=', '');
    final httpClient = MockClient((request) async {
      final Object data;
      switch (request.url.path) {
        case '/auth/v1/token':
          data = {
            'access_token': 'e30.$payload.signature',
            'refresh_token': 'refresh',
            'token_type': 'bearer',
            'expires_in': 3600,
            'user': {
              'id': 'user-1',
              'aud': 'authenticated',
              'created_at': '2026-01-01T00:00:00Z',
            },
          };
        case '/rest/v1/trip_members':
          expect(request.url.queryParameters['user_id'], 'eq.user-1');
          data = [
            {'trip_id': 'real-trip'},
          ];
        case '/rest/v1/group_members':
          data = [
            {'group_id': 'group-1', 'role': 'organizer'},
          ];
        case '/rest/v1/trips':
          data = [
            {
              'id': 'real-trip',
              'group_id': 'group-1',
              'name': 'Cebu trip',
              'status': 'upcoming',
              'starts_at': '2026-12-01T04:00:00Z',
              'ends_at': '2026-12-02T04:00:00Z',
              'destination_name': 'Cebu',
              'groups': {'name': 'Friends'},
            },
          ];
        default:
          throw StateError('Unexpected test endpoint');
      }
      return http.Response(
        jsonEncode(data),
        200,
        request: request,
        headers: {'content-type': 'application/json'},
      );
    });
    final client = SupabaseClient(
      'https://example.test',
      'test',
      httpClient: httpClient,
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    );
    await client.auth.signInWithPassword(
      email: 'user@example.test',
      password: 'test',
    );
    final repo = TripRepository.forTesting(
      itineraryBackend: ManualItineraryRepository(client),
    );
    expect(await repo.loadPersistedTrips(), 0);
    expect(repo.tripsNotifier.value.single.id, 'real-trip');
    expect(repo.tripsNotifier.value.single.groupName, 'Friends');
    expect(repo.tripsNotifier.value.single.isOrganizer, isTrue);
    await client.dispose();
    httpClient.close();
  });

  test(
    'TomTom adapter searches near the destination without invented ratings',
    () async {
      var requests = 0;
      final httpClient = MockClient((request) async {
        requests++;
        if (requests == 1) {
          expect(request.url.pathSegments.last, 'Cebu.json');
          return http.Response(
            jsonEncode({
              'results': [
                {
                  'id': 'c',
                  'address': {'freeformAddress': 'Cebu'},
                  'position': {'lat': 10, 'lon': 123},
                },
              ],
            }),
            200,
          );
        }
        expect(request.url.queryParameters['lat'], '10.0');
        return http.Response(
          jsonEncode({
            'results': [
              {
                'id': 'p',
                'poi': {'name': 'Cafe'},
                'address': {'freeformAddress': 'Cebu'},
                'position': {'lat': 10.1, 'lon': 123.1},
              },
            ],
          }),
          200,
        );
      });
      final service = TomTomPlaceService(
        TomTomService(apiKey: 'test', client: httpClient),
      );
      expect((await service.topPicks('Cebu')).single.rating, isNull);
      final result = (await service.search('Cebu', 'cafe')).single;
      expect(result.name, 'Cafe');
      expect(result.rating, isNull);
      expect(service.centerFor('Cebu').latitude, 10);
      expect(requests, 3);
      httpClient.close();
    },
  );

  test(
    'existing repository maps dates and only updates state after RPC success',
    () async {
      final backend = _Backend();
      final repo = TripRepository.forTesting(itineraryBackend: backend);
      final date = DateTime(2026, 11, 13);
      final result = await repo.saveManualItineraryItem(
        tripId: 'trip-id',
        date: date,
        category: 'Food',
        placeName: 'Cafe',
        location: 'Cebu',
        title: 'Lunch',
        startTime: '9:00 AM',
        endTime: '10:00 AM',
        latitude: 10,
        longitude: 123,
      );
      expect(result.id, 'server-id');
      expect(backend.saved!.startsAt, DateTime(2026, 11, 13, 9));
      expect(backend.saved!.latitude, 10);
      expect(repo.manualItineraryItemsNotifier.value.single.id, 'server-id');
      backend.fail = true;
      await expectLater(
        repo.saveManualItineraryItem(
          tripId: 'trip-id',
          date: date,
          category: 'Food',
          placeName: 'Cafe',
          location: 'Cebu',
          title: 'Dinner',
          startTime: '6:00 PM',
          endTime: '7:00 PM',
        ),
        throwsStateError,
      );
      expect(repo.manualItineraryItemsNotifier.value.length, 1);
      await backend.client.dispose();
    },
  );

  test('loading and editing retain persisted cost and order', () async {
    final backend = _Backend();
    final date = DateTime(2026, 11, 13);
    backend.rows = [
      ItineraryEntry(
        id: 'id',
        title: 'Dinner',
        startsAt: DateTime(2026, 11, 13, 18).toUtc(),
        endsAt: DateTime(2026, 11, 13, 19).toUtc(),
        estimatedCost: 500,
        sortOrder: 3,
      ),
    ];
    final repo = TripRepository.forTesting(itineraryBackend: backend);
    expect(await repo.loadItinerary('trip-id', [date]), 0);
    final item = repo.itineraryItemsForTrip('trip-id').single;
    await repo.updateItineraryItem(
      item.copyWith(title: 'Dinner updated'),
      date: date,
    );
    expect(backend.saved!.estimatedCost, 500);
    expect(backend.saved!.sortOrder, 3);
    await backend.client.dispose();
  });

  testWidgets('existing itinerary displays persisted entries', (tester) async {
    ItineraryMap.showTiles = false;
    GoogleFonts.config.allowRuntimeFetching = false;
    final backend = _Backend();
    final date = DateTime(2026, 11, 13);
    backend.rows = [
      ItineraryEntry(
        id: 'id',
        title: 'Saved dinner',
        startsAt: DateTime(2026, 11, 13, 18).toUtc(),
        endsAt: DateTime(2026, 11, 13, 19).toUtc(),
      ),
    ];
    final repo = TripRepository.forTesting(itineraryBackend: backend);
    await tester.pumpWidget(
      MaterialApp(
        home: ItineraryScreen(
          tripId: 'trip-id',
          destination: 'Cebu',
          tripDays: [date],
          repository: repo,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Saved dinner'), findsOneWidget);
  });

  testWidgets('failed update stays on the existing form with an error', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(375, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    GoogleFonts.config.allowRuntimeFetching = false;
    final backend = _Backend()..fail = true;
    final repo = TripRepository.forTesting(itineraryBackend: backend);
    const entry = ItineraryItemModel(
      id: 'id',
      tripId: 'trip-id',
      category: 'Food',
      placeName: 'Cafe',
      location: 'Cebu',
      title: 'Old title',
      startTime: '9:00 AM',
      endTime: '10:00 AM',
    );
    await tester.pumpWidget(
      MaterialApp(
        home: ItineraryEntryFormScreen(
          tripId: 'trip-id',
          destination: 'Cebu',
          dayNumber: 1,
          date: DateTime(2026, 11, 13),
          entry: entry,
          repository: repo,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(
      find.descendant(
        of: find.byKey(const ValueKey('entry-title')),
        matching: find.byType(EditableText),
      ),
      'New title',
    );
    await tester.pump();
    await tester.ensureVisible(find.byKey(const ValueKey('entry-save')));
    await tester.tap(find.byKey(const ValueKey('entry-save')));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Could not save the entry. Check your trip access and connection.',
      ),
      findsOneWidget,
    );
    expect(find.byType(ItineraryEntryFormScreen), findsOneWidget);
  });
}
