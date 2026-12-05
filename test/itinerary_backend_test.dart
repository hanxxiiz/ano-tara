import 'dart:convert';

import 'package:anotara/features/itinerary/data/manual_itinerary_repository.dart';
import 'package:anotara/features/itinerary/data/tomtom_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  test('TomTom search reads phone and opening hours when available', () async {
    final client = MockClient((request) async {
      expect(request.url.queryParameters['openingHours'], 'nextSevenDays');
      return http.Response(jsonEncode({'results': [
        {'id': 'one', 'position': {'lat': 10, 'lon': 123}, 'poi': {
          'name': 'Cafe', 'phone': '+63 123', 'openingHours': {'timeRanges': [
            {'startTime': {'date': '2026-12-01', 'hour': 9, 'minute': 0},
             'endTime': {'date': '2026-12-01', 'hour': 17, 'minute': 30}}
          ]}}},
        {'id': 'two', 'position': {'lat': 10, 'lon': 123}, 'poi': {'name': 'Park'}}
      ]}), 200);
    });
    final places = await TomTomService(apiKey: 'test', client: client).search('Cafe');
    expect(places.first.phone, '+63 123');
    expect(places.first.openingHours, ['2026-12-01 09:00 – 2026-12-01 17:30']);
    expect(places.last.phone, isNull);
    expect(places.last.openingHours, isEmpty);
    client.close();
  });

  test('TomTom search encodes the query and maps locations', () async {
    final client = MockClient((request) async {
      expect(request.url.pathSegments.last, 'Café & park / beach.json');
      expect(request.url.queryParameters['lat'], '10.0');
      return http.Response(
        jsonEncode({
          'results': [
            {
              'id': 'place',
              'poi': {'name': 'Café'},
              'address': {'freeformAddress': 'Cebu'},
              'position': {'lat': 10, 'lon': 123},
            },
            {'id': 'missing-position'},
          ],
        }),
        200,
      );
    });
    final service = TomTomService(apiKey: 'test-key', client: client);
    final places = await service.search(
      'Café & park / beach',
      latitude: 10,
      longitude: 123,
    );
    expect(places.single.id, 'place');
    expect(places.single.latitude, 10);
    expect(places.single.longitude, 123);
    service.dispose();
    client.close();
  });

  test('MapLibre style authorizes only TomTom asset URLs', () async {
    final client = MockClient(
      (request) async => http.Response(
        jsonEncode({
          'version': 8,
          'layers': [],
          'glyphs':
              'https://api.tomtom.com/fonts/{fontstack}/{range}.pbf?apiVersion=1',
          'sprite': 'https://other.example/sprite',
          'sources': {
            'base': {
              'type': 'vector',
              'tiles': ['https://api.tomtom.com/map/{z}/{x}/{y}?apiVersion=1'],
            },
          },
        }),
        200,
      ),
    );
    final service = TomTomService(apiKey: 'test-key', client: client);
    final style = jsonDecode(await service.mapStyle()) as Map<String, dynamic>;
    expect(style['glyphs'], contains('key=test-key'));
    expect(style['sprite'], 'https://other.example/sprite');
    expect(style['sources']['base']['tiles'][0], contains('key=test-key'));
    client.close();
  });

  test('TomTom failures are exposed without including the key', () async {
    final client = MockClient((_) async => http.Response('denied', 403));
    final service = TomTomService(apiKey: 'private-key', client: client);
    await expectLater(
      service.search('Cebu'),
      throwsA(
        isA<TomTomException>().having((e) => e.statusCode, 'status', 403),
      ),
    );
    client.close();
  });

  test(
    'itinerary creation calls the authorized RPC and returns its ID',
    () async {
      final client = MockClient((request) async {
        expect(request.url.path, '/rest/v1/rpc/anotara_add_itinerary_item');
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['p_trip_id'], 'trip-id');
        expect(body['p_title'], 'Lunch');
        expect(body['p_latitude'], 10);
        expect(body['p_starts_at'], '2026-12-01T04:00:00.000Z');
        return http.Response(
          '"entry-id"',
          200,
          headers: {'content-type': 'application/json'},
          request: request,
        );
      });
      final supabase = SupabaseClient(
        'https://example.com',
        'test',
        httpClient: client,
        authOptions: const AuthClientOptions(autoRefreshToken: false),
      );
      final repo = ManualItineraryRepository(supabase);
      final id = await repo.create(
        'trip-id',
        ItineraryEntry(
          title: ' Lunch ',
          latitude: 10,
          startsAt: DateTime.utc(2026, 12, 1, 4),
        ),
      );
      expect(id, 'entry-id');
      await supabase.dispose();
      client.close();
    },
  );

  test('itinerary RPC errors propagate to the caller', () async {
    final client = MockClient(
      (request) async => http.Response(
        '{"message":"Not authorized","code":"42501"}',
        403,
        headers: {'content-type': 'application/json'},
        request: request,
      ),
    );
    final supabase = SupabaseClient(
      'https://example.com',
      'test',
      httpClient: client,
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    );
    await expectLater(
      ManualItineraryRepository(
        supabase,
      ).create('trip-id', const ItineraryEntry(title: 'Lunch')),
      throwsA(isA<PostgrestException>()),
    );
    await supabase.dispose();
    client.close();
  });

  test('reads entries and uses the update and delete RPCs', () async {
    final calls = <String>[];
    final client = MockClient((request) async {
      calls.add(request.url.path);
      if (request.url.path.endsWith('/itinerary_items')) {
        expect(request.url.queryParameters['trip_id'], 'eq.trip-id');
        return http.Response(
          '[{"id":"entry-id","title":"Lunch","latitude":10,"longitude":123}]',
          200,
          headers: {'content-type': 'application/json'},
          request: request,
        );
      }
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      expect(body['p_item_id'], 'entry-id');
      return http.Response(
        'true',
        200,
        headers: {'content-type': 'application/json'},
        request: request,
      );
    });
    final supabase = SupabaseClient(
      'https://example.com',
      'test',
      httpClient: client,
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    );
    final repo = ManualItineraryRepository(supabase);
    final entry = (await repo.list('trip-id')).single;
    expect(entry.latitude, 10);
    expect(entry.startsAt, isNull);
    await repo.update(entry);
    await repo.delete(entry.id!);
    expect(calls, [
      '/rest/v1/itinerary_items',
      '/rest/v1/rpc/anotara_update_itinerary_item',
      '/rest/v1/rpc/anotara_delete_itinerary_item',
    ]);
    await supabase.dispose();
    client.close();
  });
}
