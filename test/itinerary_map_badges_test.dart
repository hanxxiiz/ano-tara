import 'package:flutter_test/flutter_test.dart';
import 'package:anotara/features/itinerary/data/itinerary_entry.dart';
import 'package:anotara/features/itinerary/data/tomtom_palette.dart';

void main() {
  test('filters only POI layers while retaining their existing filters', () {
    final style = <String, dynamic>{
      'layers': <Map<String, dynamic>>[
        {'id': 'places', 'source-layer': 'poi', 'filter': ['==', 'category', 'restaurant']},
        {'id': 'roads', 'source-layer': 'roads'},
      ],
    };
    filterMapPlaceBadges(style, ItineraryEntryType.dining);
    final layers = style['layers'] as List;
    expect(layers[0]['filter'], ['all', ['==', 'category', 'restaurant'], ['in', 'group', 'eat_and_drink']]);
    expect(layers[1].containsKey('filter'), isFalse);
  });

  test('leaves all badges visible when no type is chosen', () {
    final style = <String, dynamic>{'layers': <Map<String, dynamic>>[{'source-layer': 'poi'}]};
    filterMapPlaceBadges(style, null);
    expect((style['layers'] as List).first.containsKey('filter'), isFalse);
  });
}
