import 'dart:async';
import 'dart:convert';

import 'package:anotara/features/itinerary/data/tomtom_service.dart';
import 'package:anotara/features/itinerary/presentation/widgets/itinerary_map.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test(
    'map errors distinguish configuration, access, limits and network failures without exposing credentials',
    () {
      expect(
        tomTomMapErrorMessage(StateError('TomTom API key is not configured')),
        contains('Map key is missing'),
      );
      for (final status in [401, 403]) {
        expect(
          tomTomMapErrorMessage(TomTomException(status)),
          contains('denied map access'),
        );
      }
      expect(
        tomTomMapErrorMessage(const TomTomException(429)),
        contains('request limit'),
      );
      expect(
        tomTomMapErrorMessage(const TomTomException(503)),
        contains('temporarily unavailable'),
      );
      expect(
        tomTomMapErrorMessage(
          TimeoutException('https://api.tomtom.com?key=secret'),
        ),
        contains('timed out'),
      );
      final error = tomTomMapErrorMessage(
        http.ClientException('https://api.tomtom.com?key=secret'),
      );
      expect(error, contains('Could not reach TomTom'));
      expect(error, isNot(contains('secret')));
    },
  );

  Future<void> pumpMap(WidgetTester tester, http.Client client) async {
    final previous = ItineraryMap.showTiles;
    ItineraryMap.showTiles = true;
    addTearDown(() => ItineraryMap.showTiles = previous);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            height: 300,
            child: ItineraryMap(
              centerLatitude: 16.41,
              centerLongitude: 120.6,
              service: TomTomService(apiKey: 'test-key', client: client),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'retry fetches a fresh style and updates the specific error instead of keeping a failed future',
    (tester) async {
      var styleCalls = 0;
      final client = MockClient((request) async {
        if (request.url.path.endsWith('/style')) {
          styleCalls++;
          if (styleCalls == 1) {
            throw http.ClientException('network unavailable');
          }
          return http.Response('access denied', 403);
        }
        return http.Response(jsonEncode({'copyrightsCaption': 'TomTom'}), 200);
      });
      addTearDown(client.close);
      await pumpMap(tester, client);
      expect(find.textContaining('Could not reach TomTom'), findsOneWidget);
      await tester.tap(find.textContaining('Could not reach TomTom'));
      await tester.pumpAndSettle();
      expect(styleCalls, 2);
      expect(find.textContaining('denied map access'), findsOneWidget);
      expect(find.textContaining('Could not reach TomTom'), findsNothing);
    },
  );

  testWidgets(
    'returning to the app retries a failed map load after network settings change',
    (tester) async {
      var styleCalls = 0;
      final client = MockClient((request) async {
        if (request.url.path.endsWith('/style')) styleCalls++;
        return http.Response('temporarily unavailable', 503);
      });
      addTearDown(client.close);
      await pumpMap(tester, client);
      expect(styleCalls, 1);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(styleCalls, 2);
      expect(find.textContaining('temporarily unavailable'), findsOneWidget);
    },
  );
}
