import 'dart:async';
import 'dart:convert';

import 'package:anotara/features/itinerary/data/tomtom_service.dart';
import 'package:anotara/features/itinerary/data/place_service.dart';
import 'package:anotara/features/itinerary/presentation/screens/itinerary_location_screens.dart';
import 'package:anotara/features/itinerary/presentation/widgets/itinerary_map.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

String styleJson() => jsonEncode({
  'version': 8,
  'layers': [
    {
      'id': 'places',
      'filter': ['==', 'group', 'all'],
    },
  ],
  'sources': <String, dynamic>{},
});

void main() {
  test(
    'place searches coalesce, cache successes and isolate query parameters and credentials',
    () async {
      var calls = 0;
      final gate = Completer<void>();
      final client = MockClient((_) async {
        calls++;
        await gate.future;
        return http.Response(
          jsonEncode({
            'results': [
              {
                'id': 'park',
                'position': {'lat': 10.3, 'lon': 123.9},
                'poi': {'name': 'Park'},
              },
            ],
          }),
          200,
        );
      });
      addTearDown(client.close);
      final first = TomTomService(apiKey: 'test', client: client);
      final second = TomTomService(apiKey: 'test', client: client);
      final searches = [first.search('park'), second.search('park')];
      gate.complete();
      final results = await Future.wait(searches);
      results.first.clear();
      expect((await second.search('park')).single.name, 'Park');
      expect(calls, 1);
      await second.search('park', latitude: 10, longitude: 123);
      await second.search('park', latitude: 11, longitude: 123);
      await second.search('park', limit: 1);
      await second.search('cafe');
      await TomTomService(apiKey: 'other-key', client: client).search('park');
      expect(calls, 6);
    },
  );

  test('failed searches retry and place cache size stays bounded', () async {
    var calls = 0;
    final client = MockClient((_) async {
      calls++;
      return http.Response(
        calls == 1 ? 'offline' : '{"results":[]}',
        calls == 1 ? 503 : 200,
      );
    });
    addTearDown(client.close);
    final service = TomTomService(apiKey: 'test', client: client);
    await expectLater(service.search('park'), throwsA(isA<TomTomException>()));
    await service.search('park');
    expect(calls, 2);
    for (var i = 0; i < 64; i++) {
      await service.search('place-$i');
    }
    await service.search('park');
    expect(calls, 67);
  });

  test(
    'map instances share in-flight metadata and reuse successful responses',
    () async {
      var styleCalls = 0;
      var captionCalls = 0;
      final gate = Completer<void>();
      final client = MockClient((request) async {
        if (request.url.path.endsWith('/style')) {
          styleCalls++;
          await gate.future;
          return http.Response(styleJson(), 200);
        }
        captionCalls++;
        return http.Response('{"copyrightsCaption":"TomTom"}', 200);
      });
      addTearDown(client.close);
      final first = TomTomService(apiKey: 'test', client: client);
      final second = TomTomService(apiKey: 'test', client: client);
      final loads = [first.mapStyle(), second.mapStyle()];
      gate.complete();
      await Future.wait(loads);
      await first.mapStyle();
      expect(styleCalls, 1);
      await Future.wait([first.copyrightCaption(), second.copyrightCaption()]);
      await second.copyrightCaption();
      expect(captionCalls, 1);
    },
  );

  test(
    'style filters are isolated and credentials never share cached responses',
    () async {
      var calls = 0;
      final client = MockClient((_) async {
        calls++;
        return http.Response(styleJson(), 200);
      });
      addTearDown(client.close);
      final service = TomTomService(apiKey: 'first', client: client);
      await service.mapStyle(
        transform: (style) {
          (style['layers'] as List).first['filter'] = ['==', 'group', 'hotel'];
        },
      );
      final original = jsonDecode(await service.mapStyle()) as Map;
      expect(original['layers'][0]['filter'], ['==', 'group', 'all']);
      expect(calls, 1);
      await TomTomService(apiKey: 'second', client: client).mapStyle();
      expect(calls, 2);
    },
  );

  test('failed metadata is retried and the cache has a bounded size', () async {
    var calls = 0;
    final client = MockClient((_) async {
      calls++;
      return http.Response(
        calls == 1 ? 'unavailable' : styleJson(),
        calls == 1 ? 503 : 200,
      );
    });
    addTearDown(client.close);
    final service = TomTomService(apiKey: 'first', client: client);
    await expectLater(service.mapStyle(), throwsA(isA<TomTomException>()));
    await service.mapStyle();
    expect(calls, 2);
    for (var i = 0; i < 8; i++) {
      await TomTomService(apiKey: 'other-$i', client: client).mapStyle();
    }
    await service.mapStyle();
    expect(calls, 11);
  });

  testWidgets(
    'selecting a place and returning to the list retains the map state',
    (tester) async {
      final previous = ItineraryMap.showTiles;
      ItineraryMap.showTiles = false;
      addTearDown(() => ItineraryMap.showTiles = previous);
      await tester.pumpWidget(
        const MaterialApp(
          home: LocationSearchScreen(
            destination: 'Bantayan',
            placeService: MockPlaceService(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final state = tester.state(find.byType(ItineraryMap));
      await tester.tap(find.text("Hannah's Beach Resort").first);
      await tester.pumpAndSettle();
      expect(tester.state(find.byType(ItineraryMap)), same(state));
      expect(tester.widget<ItineraryMap>(find.byType(ItineraryMap)).zoom, 16);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(tester.state(find.byType(ItineraryMap)), same(state));
      expect(tester.widget<ItineraryMap>(find.byType(ItineraryMap)).zoom, 13);
    },
  );
}
