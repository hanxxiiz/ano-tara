import 'itinerary_entry.dart';

/// Applies Ano Tara's approved map palette to TomTom's vector style.
void applyAnoTaraPalette(Map<String, dynamic> style) {
  for (final value in (style['layers'] as List<dynamic>)) {
    final layer = value as Map<String, dynamic>;
    final id = layer['id'] as String;
    final type = layer['type'] as String;
    final paint =
        (layer['paint'] as Map<String, dynamic>?) ??
        (layer['paint'] = <String, dynamic>{});
    if (id == 'background') paint['background-color'] = '#E8E6E3';
    if (id == 'LULC - Built-up area') paint['fill-color'] = '#DDD9D6';
    if (id == 'LULC - Earth Cover') {
      paint['fill-color'] = [
        'match',
        ['get', 'category'],
        ['woody', 'herbaceous', 'cropland'],
        '#D6E2CC',
        ['ice_and_snow'],
        '#FFFFFF',
        ['sand'],
        '#E8E6E3',
        'rgba(0, 0, 0, 0)',
      ];
    }
    if (id == 'LULC - Landcover') paint['fill-color'] = '#D6E2CC';
    if (id == 'LULC - Protected Areas' || id == 'LULC - Outdoor & Sport') {
      paint['fill-color'] = '#C8D9BE';
    }
    if (id == 'LULC - Landuse') {
      paint['fill-color'] = [
        'match',
        ['get', 'group'],
        ['outdoor', 'sport'],
        '#C8D9BE',
        [
          'artificial',
          'business',
          'shopping',
          'education',
          'transport',
          'healthcare',
          'lodging',
          'leisure',
          'religion',
        ],
        '#DDD9D6',
        'rgba(0, 0, 0, 0)',
      ];
    }
    if (id.startsWith('Water - ')) {
      if (type == 'fill') paint['fill-color'] = '#B4D0E8';
      if (type == 'line') paint['line-color'] = '#B4D0E8';
    }
    if (id.startsWith('Buildings - ') &&
        type == 'fill' &&
        !id.contains('Shadow')) {
      paint['fill-color'] = '#DDD9D6';
    }
    if (type == 'line' && layer['source-layer'] == 'roads') {
      if (id.contains('outline')) {
        paint['line-color'] = '#C3C0CB';
      } else if (!id.contains('dash') &&
          !id.contains('construction') &&
          !id.contains('Path') &&
          !id.contains('Track')) {
        paint['line-color'] = id.contains('Primary') || id.contains('Motorway')
            ? '#F9CF09'
            : id.endsWith('Road line')
            ? [
                'match',
                ['get', 'category'],
                ['motorway', 'trunk', 'primary'],
                '#F9CF09',
                '#FFFFFF',
              ]
            : '#FFFFFF';
      }
    }
    if (type == 'symbol' &&
        ((layer['layout'] as Map<String, dynamic>?)?.containsKey(
              'text-field',
            ) ??
            false)) {
      paint['text-color'] = '#0F0331';
      paint['text-halo-color'] = '#FFFFFF';
    }
  }
}

/// Keep the map's own point-of-interest badges relevant to the entry type.
void filterMapPlaceBadges(Map<String, dynamic> style, ItineraryEntryType? type) {
  if (type == null) return;
  final groups = switch (type) {
    ItineraryEntryType.dining => ['eat_and_drink'],
    ItineraryEntryType.accommodation => ['lodging'],
    ItineraryEntryType.activity => ['cultural', 'leisure', 'outdoor', 'protected', 'religion', 'sport'],
  };
  for (final layer in (style['layers'] as List).whereType<Map<String, dynamic>>()) {
    if (layer['source-layer'] != 'poi') continue;
    final categoryFilter = ['in', 'group', ...groups];
    final existing = layer['filter'];
    layer['filter'] = existing == null ? categoryFilter : ['all', existing, categoryFilter];
  }
}
