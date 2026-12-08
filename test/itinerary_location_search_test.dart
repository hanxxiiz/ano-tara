import 'dart:async';

import 'package:anotara/components/atoms/app_button.dart';
import 'package:anotara/features/itinerary/data/place_service.dart';
import 'package:anotara/features/itinerary/data/itinerary_entry.dart';
import 'package:anotara/features/itinerary/presentation/screens/itinerary_location_screens.dart';
import 'package:anotara/features/itinerary/presentation/widgets/itinerary_map.dart';
import 'package:anotara/features/itinerary/presentation/widgets/place_search_overlay.dart';
import 'package:anotara/features/trips/presentation/screens/select_destination_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _cafe = PlaceResult(
  id: 'cafe',
  name: 'Test Cafe',
  address: 'Cebu City',
  latitude: 10.3,
  longitude: 123.9,
  phone: '123456789',
  openingHours: ['Monday 09:00–18:00'],
);
const _park = PlaceResult(
  id: 'park',
  name: 'Test Park',
  address: 'Cebu City',
  latitude: 10.31,
  longitude: 123.91,
);

class _Places extends MockPlaceService {
  final queries = <String>[];
  List<PlaceResult> results = [_park];
  List<PlaceResult> picks = [_cafe];
  Completer<List<PlaceResult>>? pending;
  @override
  Future<List<PlaceResult>> topPicks(
    String destination, {
    int limit = 5,
  }) async => picks;
  @override
  Future<List<PlaceResult>> search(String destination, String query) async {
    queries.add(query);
    return pending?.future ?? results;
  }
}

void main() {
  setUp(() => ItineraryMap.showTiles = false);
  tearDown(() => ItineraryMap.showTiles = true);

  test(
    'duplicate venue records merge while separate branches stay selectable',
    () {
      const duplicate = PlaceResult(
        id: 'another-provider-id',
        name: '  TEST   PARK. ',
        address: 'Cebu, Philippines',
        latitude: 10.310005,
        longitude: 123.910005,
      );
      const branch = PlaceResult(
        id: 'other-branch',
        name: 'Test Park',
        address: 'Another city',
        latitude: 11,
        longitude: 124,
      );
      final places = uniquePlaces([_park, duplicate, _park, branch]);
      expect(places.map((place) => place.id), ['park', 'other-branch']);
      expect(
        uniquePlaces([
          PlaceResult.custom('Our meetup spot'),
          PlaceResult.custom('  our meetup spot '),
        ]),
        hasLength(1),
      );
    },
  );

  testWidgets(
    'destination suggestions collapse repeated venues and selection keeps one pin',
    (tester) async {
      final service = _Places()
        ..results = [
          _park,
          const PlaceResult(
            id: 'duplicate-park',
            name: 'Test Park',
            address: 'Cebu',
            latitude: 10.310005,
            longitude: 123.910005,
          ),
          _park,
        ];
      await tester.pumpWidget(
        MaterialApp(home: SelectDestinationScreen(placeService: service)),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('destination-search')),
        'Test Park',
      );
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(PlaceSearchResults),
          matching: find.text('Test Park'),
        ),
        findsOneWidget,
      );
      expect(find.text('Use "Test Park"'), findsNothing);
      var map = tester.widget<ItineraryMap>(find.byType(ItineraryMap));
      expect(map.pins.where((pin) => pin.label == 'Test Park'), hasLength(1));
      await tester.tap(
        find.descendant(
          of: find.byType(PlaceSearchResults),
          matching: find.text('Test Park'),
        ),
      );
      await tester.pumpAndSettle();
      map = tester.widget(find.byType(ItineraryMap));
      expect(map.pins, hasLength(1));
      expect(map.pins.single.id, 'park');
      expect(map.highlightedId, 'park');
      expect(find.byType(PlaceSearchResults), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'search results use the shared popup, preserve selection and map, and hide optional details',
    (tester) async {
      tester.view.physicalSize = const Size(393, 852);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final service = _Places()
        ..picks = [
          _cafe,
          for (var i = 1; i <= 6; i++)
            PlaceResult(
              id: 'nearby-$i',
              name: 'Nearby $i',
              address: 'Cebu City',
              latitude: 10.3 + i * 0.01,
              longitude: 123.9,
            ),
        ];
      await tester.pumpWidget(
        MaterialApp(
          home: LocationSearchScreen(
            destination: 'Cebu',
            placeService: service,
            entryType: ItineraryEntryType.dining,
          ),
        ),
      );
      await tester.pumpAndSettle();
      final mapState = tester.state(find.byType(ItineraryMap));
      ItineraryMap map() => tester.widget(find.byType(ItineraryMap));
      expect(map().pins.map((pin) => pin.id), [
        'cafe',
        'nearby-1',
        'nearby-2',
        'nearby-3',
        'nearby-4',
      ]);
      expect(service.queries, isEmpty);
      expect(
        map().pins.every((pin) => pin.neobrutalist && !pin.showLabel),
        true,
      );
      expect(map().highlightedId, isNull);
      map().onPinTap!(map().pins.first);
      await tester.pumpAndSettle();
      expect(map().highlightedId, 'cafe');
      expect(find.text('Selected Location'), findsOneWidget);
      expect(find.textContaining('Phone:'), findsNothing);
      expect(find.text('123456789'), findsNothing);
      expect(find.textContaining('Opening hours'), findsNothing);
      expect(find.text('Monday 09:00–18:00'), findsNothing);

      final input = find.byKey(const ValueKey('itinerary-place-search'));
      service.pending = Completer<List<PlaceResult>>();
      await tester.enterText(input, 'pa');
      await tester.pump(const Duration(milliseconds: 100));
      await tester.enterText(input, 'park');
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(PlaceSearchResults), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(PlaceSearchResults),
          matching: find.byType(CircularProgressIndicator),
        ),
        findsNothing,
      );
      service.pending!.complete([_park]);
      await tester.pumpAndSettle();
      expect(service.queries, ['park']);
      expect(find.byType(PlaceSearchResults), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(MapBottomSheet),
          matching: find.text('Test Park'),
        ),
        findsNothing,
      );
      expect(
        find.descendant(
          of: find.byType(PlaceSearchResults),
          matching: find.text('Test Park'),
        ),
        findsOneWidget,
      );
      expect(find.text('Selected Location'), findsOneWidget);
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(
        tester.getTopLeft(find.byType(PlaceSearchResults)).dy,
        lessThan(tester.getTopLeft(find.byType(MapBottomSheet)).dy),
      );
      await tester.tap(find.text('Test Park'));
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      expect(find.byType(PlaceSearchResults), findsNothing);
      expect(map().highlightedId, 'park');
      expect(map().pins.single.id, 'park');
      expect(map().pins.where((p) => p.showLabel), isEmpty);
      expect(tester.state(find.byType(ItineraryMap)), same(mapState));

      await tester.tap(input);
      await tester.pump();
      expect(find.byType(PlaceSearchResults), findsOneWidget);
      await tester.tapAt(const Offset(8, 400));
      await tester.pumpAndSettle();
      expect(find.byType(PlaceSearchResults), findsNothing);
      expect(map().highlightedId, 'park');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'custom location uses the shared search flow and can be confirmed',
    (tester) async {
      PlaceResult? result;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                result = await Navigator.of(context).push<PlaceResult>(
                  MaterialPageRoute(
                    builder: (_) => LocationSearchScreen(
                      destination: 'Cebu',
                      placeService: _Places(),
                    ),
                  ),
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('itinerary-place-search')),
        'Our meetup spot',
      );
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Use "Our meetup spot"'));
      await tester.pumpAndSettle();
      expect(find.byType(PlaceSearchResults), findsNothing);
      expect(find.text('Selected Location'), findsOneWidget);
      await tester.tap(find.widgetWithText(AppButton, 'Confirm Location'));
      await tester.pumpAndSettle();
      expect(result?.name, 'Our meetup spot');
      expect(result?.hasCoordinates, false);
    },
  );

  testWidgets(
    'View in Map labels only the tapped pin and never looks up hours',
    (tester) async {
      final service = _Places();
      await tester.pumpWidget(
        MaterialApp(
          home: ViewInMapScreen(
            placeName: _cafe.name,
            address: _cafe.address,
            latitude: _cafe.latitude!,
            longitude: _cafe.longitude!,
            placeService: service,
            openingHours: _cafe.openingHours,
          ),
        ),
      );
      await tester.pumpAndSettle();
      var map = tester.widget<ItineraryMap>(find.byType(ItineraryMap));
      expect(map.highlightedId, isNull);
      expect(map.pins.single.neobrutalist, true);
      expect(map.pins.single.showLabel, false);
      map.onPinTap!(map.pins.single);
      await tester.pumpAndSettle();
      map = tester.widget(find.byType(ItineraryMap));
      expect(map.highlightedId, 'entry');
      expect(service.queries, isEmpty);
      expect(find.text('Monday 09:00–18:00'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Create Trip destination search uses the same popup component', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(home: SelectDestinationScreen(placeService: _Places())),
    );
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('destination-search')),
      'park',
    );
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(find.byType(PlaceSearchBar), findsOneWidget);
    expect(find.byType(PlaceSearchResults), findsOneWidget);
    await tester.tap(find.text('Test Park'));
    await tester.pumpAndSettle();
    expect(find.byType(PlaceSearchResults), findsNothing);
    expect(find.text('Selected Location'), findsOneWidget);
  });
}
