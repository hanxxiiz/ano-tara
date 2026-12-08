import 'dart:math' as math;
import 'tomtom_service.dart';

/// A place picked from location search.
class PlaceResult {
  final String id;
  final String name;

  /// Short area / address line, e.g. "Santa Fe, Bantayan".
  final String address;
  final double? latitude;
  final double? longitude;

  /// Rating out of 5, when known.
  final double? rating;
  final String? phone;
  final List<String> openingHours;

  /// e.g. "Resort", "Beach", "Restaurant".
  final String kind;

  const PlaceResult({
    required this.id,
    required this.name,
    required this.address,
    this.latitude,
    this.longitude,
    this.rating,
    this.phone,
    this.openingHours = const [],
    this.kind = '',
  });

  /// A typed-in place that isn't in search results (no map pin).
  factory PlaceResult.custom(String name, {String address = ''}) =>
      PlaceResult(id: 'custom-$name', name: name, address: address);

  bool get hasCoordinates => latitude != null && longitude != null;
}

String _placeTextKey(String value) => value
    .trim()
    .toLowerCase()
    .replaceAll(RegExp(r'[.,]'), '')
    .replaceAll(RegExp(r'\s+'), ' ');

/// Providers can return several IDs for one venue. Preserve separate branches
/// while collapsing repeated IDs or matching names at the same location.
List<PlaceResult> uniquePlaces(Iterable<PlaceResult> places) {
  final result = <PlaceResult>[];
  for (final place in places) {
    final name = _placeTextKey(place.name);
    final duplicate = result.any((existing) {
      if (place.id.isNotEmpty && place.id == existing.id) return true;
      if (name.isEmpty || name != _placeTextKey(existing.name)) return false;
      if (place.hasCoordinates && existing.hasCoordinates) {
        return distanceKm(
              place.latitude!,
              place.longitude!,
              existing.latitude!,
              existing.longitude!,
            ) <=
            0.075;
      }
      return _placeTextKey(place.address) == _placeTextKey(existing.address);
    });
    if (!duplicate) result.add(place);
  }
  return result;
}

/// Location search used by the Add Entry flow.
///
/// [MockPlaceService] is a local catalog so the flow works without an API
/// key. Swap [defaultPlaceService] for a real places/geocoding service later.
abstract class PlaceService {
  /// Map center for a trip destination.
  ({double latitude, double longitude}) centerFor(String destination);

  /// Highest-rated places near the destination.
  Future<List<PlaceResult>> topPicks(String destination, {int limit = 5});

  /// Places whose name, kind or address matches [query].
  Future<List<PlaceResult>> search(String destination, String query);

  /// Trip-level destinations suggested before the user searches.
  Future<List<PlaceResult>> popularDestinations();
}

class MockPlaceService implements PlaceService {
  const MockPlaceService();

  // Santa Fe port area, Bantayan Island.
  static const _center = (latitude: 11.1545, longitude: 123.8020);

  static const List<PlaceResult> _catalog = [
    PlaceResult(
      id: 'hannahs-beach-resort',
      name: 'Hannah\'s Beach Resort',
      address: 'Santa Fe, Bantayan',
      latitude: 11.1530,
      longitude: 123.8035,
      rating: 4.8,
      kind: 'Resort',
    ),
    PlaceResult(
      id: 'paradise-beach',
      name: 'Paradise Beach',
      address: 'Santa Fe, Bantayan',
      latitude: 11.1665,
      longitude: 123.8090,
      rating: 4.7,
      kind: 'Beach',
    ),
    PlaceResult(
      id: 'kota-beach',
      name: 'Kota Beach',
      address: 'Santa Fe, Bantayan',
      latitude: 11.1505,
      longitude: 123.7985,
      rating: 4.6,
      kind: 'Beach',
    ),
    PlaceResult(
      id: 'virgin-island',
      name: 'Virgin Island',
      address: 'Bantayan Island',
      latitude: 11.1320,
      longitude: 123.7790,
      rating: 4.6,
      kind: 'Island',
    ),
    PlaceResult(
      id: 'ogtong-cave',
      name: 'Ogtong Cave',
      address: 'Santa Fe, Bantayan',
      latitude: 11.1600,
      longitude: 123.8050,
      rating: 4.4,
      kind: 'Cave pool',
    ),
    PlaceResult(
      id: 'bantayan-church',
      name: 'Sts. Peter and Paul Parish Church',
      address: 'Bantayan, Cebu',
      latitude: 11.1680,
      longitude: 123.7225,
      rating: 4.6,
      kind: 'Church',
    ),
    PlaceResult(
      id: 'omagieca-mangrove',
      name: 'Omagieca Mangrove Garden',
      address: 'Bantayan, Cebu',
      latitude: 11.2040,
      longitude: 123.7330,
      rating: 4.5,
      kind: 'Nature park',
    ),
    PlaceResult(
      id: 'jollibee-santa-fe',
      name: 'Jollibee Santa Fe',
      address: 'Santa Fe, Bantayan',
      latitude: 11.1560,
      longitude: 123.8005,
      rating: 4.2,
      kind: 'Restaurant',
    ),
    PlaceResult(
      id: 'mj-square',
      name: 'MJ Square',
      address: 'Santa Fe, Bantayan',
      latitude: 11.1572,
      longitude: 123.8012,
      rating: 4.3,
      kind: 'Food park',
    ),
    // Trip-level destinations (Create Trip → Select Destination).
    PlaceResult(
      id: 'bantayan-island',
      name: 'Bantayan Island',
      address: 'Cebu, Philippines',
      latitude: 11.2000,
      longitude: 123.7300,
      rating: 4.7,
      kind: 'Destination',
    ),
    PlaceResult(
      id: 'siargao',
      name: 'Siargao Island',
      address: 'Surigao del Norte, Philippines',
      latitude: 9.8480,
      longitude: 126.0458,
      rating: 4.8,
      kind: 'Destination',
    ),
    PlaceResult(
      id: 'boracay',
      name: 'Boracay',
      address: 'Malay, Aklan, Philippines',
      latitude: 11.9674,
      longitude: 121.9248,
      rating: 4.7,
      kind: 'Destination',
    ),
    PlaceResult(
      id: 'el-nido',
      name: 'El Nido',
      address: 'Palawan, Philippines',
      latitude: 11.1956,
      longitude: 119.4075,
      rating: 4.8,
      kind: 'Destination',
    ),
    PlaceResult(
      id: 'baguio',
      name: 'Baguio City',
      address: 'Benguet, Philippines',
      latitude: 16.4023,
      longitude: 120.5960,
      rating: 4.5,
      kind: 'Destination',
    ),
    PlaceResult(
      id: 'moalboal',
      name: 'Moalboal',
      address: 'Cebu, Philippines',
      latitude: 9.9536,
      longitude: 123.3989,
      rating: 4.6,
      kind: 'Destination',
    ),
    PlaceResult(
      id: 'santa-fe-port',
      name: 'Santa Fe Port',
      address: 'Santa Fe, Bantayan',
      latitude: 11.1515,
      longitude: 123.8060,
      rating: 4.0,
      kind: 'Ferry terminal',
    ),
  ];

  @override
  ({double latitude, double longitude}) centerFor(String destination) =>
      _center;

  @override
  Future<List<PlaceResult>> topPicks(
    String destination, {
    int limit = 5,
  }) async {
    final sorted = _catalog.where((p) => p.kind != _destinationKind).toList()
      ..sort((a, b) => (b.rating ?? 0).compareTo(a.rating ?? 0));
    return sorted.take(limit).toList();
  }

  static const _destinationKind = 'Destination';

  @override
  Future<List<PlaceResult>> popularDestinations() async =>
      _catalog.where((p) => p.kind == _destinationKind).toList();

  @override
  Future<List<PlaceResult>> search(String destination, String query) async {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return const [];
    return _catalog
        .where(
          (p) =>
              p.name.toLowerCase().contains(q) ||
              p.kind.toLowerCase().contains(q) ||
              p.address.toLowerCase().contains(q),
        )
        .toList();
  }
}

/// Adapter for the existing screens; TomTom results do not include ratings.
class TomTomPlaceService implements PlaceService {
  TomTomPlaceService(this._client);
  final TomTomService _client;
  final Map<String, ({double latitude, double longitude})> _centers = {};
  static const _philippines = (latitude: 12.8797, longitude: 121.7740);

  Future<({double latitude, double longitude})?> _resolveCenter(
    String destination,
  ) async {
    final name = destination.trim();
    if (name.isEmpty) return null;
    if (_centers.containsKey(name)) return _centers[name];
    final results = await _client.search(name, limit: 1);
    if (results.isEmpty) return null;
    final center = (
      latitude: results.first.latitude,
      longitude: results.first.longitude,
    );
    _centers[name] = center;
    return center;
  }

  @override
  ({double latitude, double longitude}) centerFor(String destination) =>
      _centers[destination.trim()] ?? _philippines;

  @override
  Future<List<PlaceResult>> topPicks(
    String destination, {
    int limit = 5,
  }) async {
    final center = await _resolveCenter(destination);
    if (center == null) return const [];
    final places = await _client.search(
      'tourist attractions',
      latitude: center.latitude,
      longitude: center.longitude,
      limit: limit,
    );
    return _mapPlaces(places);
  }

  @override
  Future<List<PlaceResult>> popularDestinations() async => const [];

  @override
  Future<List<PlaceResult>> search(String destination, String query) async {
    if (query.trim().isEmpty) return const [];
    final center = await _resolveCenter(destination);
    final places = await _client.search(
      query,
      latitude: center?.latitude,
      longitude: center?.longitude,
    );
    return _mapPlaces(places);
  }

  List<PlaceResult> _mapPlaces(List<TomTomPlace> places) => places
      .map(
        (place) => PlaceResult(
          id: place.id.isEmpty
              ? '${place.latitude},${place.longitude}'
              : place.id,
          name: place.name,
          address: place.address,
          latitude: place.latitude,
          longitude: place.longitude,
          phone: place.phone,
          openingHours: place.openingHours,
        ),
      )
      .toList();
}

PlaceService defaultPlaceService = TomTomPlaceService(
  TomTomService.fromEnvironment(),
);

/// Straight-line distance in kilometres.
double distanceKm(double lat1, double lng1, double lat2, double lng2) {
  const earthRadiusKm = 6371.0;
  double rad(double deg) => deg * math.pi / 180;
  final dLat = rad(lat2 - lat1);
  final dLng = rad(lng2 - lng1);
  final a =
      math.pow(math.sin(dLat / 2), 2) +
      math.cos(rad(lat1)) *
          math.cos(rad(lat2)) *
          math.pow(math.sin(dLng / 2), 2);
  return earthRadiusKm * 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
}

String formatDistance(double km) => km < 1
    ? '${(km * 1000).round()} m away'
    : '${km.toStringAsFixed(1)} km away';
