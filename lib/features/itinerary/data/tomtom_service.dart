import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show FlutterError;
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

class TomTomPlace {
  const TomTomPlace({
    required this.id,
    required this.name,
    required this.address,
    required this.latitude,
    required this.longitude,
    this.phone,
    this.openingHours = const [],
  });
  final String id, name, address;
  final double latitude, longitude;
  final String? phone;
  final List<String> openingHours;
}

/// Search and MapLibre-compatible style data. No widget or navigation changes.
/// A key used in a client app is observable and must be restricted accordingly.
class TomTomService {
  static const configurationAsset = 'assets/config/tomtom.local.json';
  static const _buildApiKey = String.fromEnvironment('TOMTOM_API_KEY');
  static String _localApiKey = '';

  /// Optional client configuration, loaded before creating map/search services.
  /// Explicit build defines remain available for CI and environment overrides.
  static Future<void> loadLocalConfiguration({AssetBundle? bundle}) async {
    _localApiKey = '';
    try {
      final data = jsonDecode(
        await (bundle ?? rootBundle).loadString(configurationAsset),
      );
      final key = data is Map ? data['TOMTOM_API_KEY'] : null;
      if (key is String && key.trim() != 'YOUR_TOMTOM_API_KEY') {
        _localApiKey = key.trim();
      }
    } on FlutterError {
      // Missing local configuration must not prevent login or other app features.
    } on FormatException {
      // An invalid key/configuration is reported by the map and search UI.
    }
  }

  TomTomService({required this.apiKey, http.Client? client})
    : _client = client ?? http.Client(),
      _ownsClient = client == null,
      _mapCache = client == null
          ? _sharedMapCache
          : (_clientCaches[client] ??= _MapResponseCache()),
      _searchCache = client == null
          ? _sharedSearchCache
          : (_clientSearchCaches[client] ??= _MapResponseCache(
              lifetime: const Duration(minutes: 5),
              capacity: 64,
            ));

  factory TomTomService.fromEnvironment({http.Client? client}) => TomTomService(
    apiKey: _buildApiKey.isNotEmpty ? _buildApiKey : _localApiKey,
    client: client,
  );
  final String apiKey;
  final http.Client _client;
  final bool _ownsClient;
  static final _sharedMapCache = _MapResponseCache();
  static final _clientCaches = Expando<_MapResponseCache>();
  final _MapResponseCache _mapCache;
  static final _sharedSearchCache = _MapResponseCache(
    lifetime: const Duration(minutes: 5),
    capacity: 64,
  );
  static final _clientSearchCaches = Expando<_MapResponseCache>();
  final _MapResponseCache _searchCache;

  void dispose() {
    if (_ownsClient) _client.close();
  }

  Future<Map<String, dynamic>> _get(Uri uri) async {
    if (apiKey.isEmpty || apiKey == 'YOUR_TOMTOM_API_KEY') {
      throw StateError('TomTom API key is not configured');
    }
    final response = await _client
        .get(uri)
        .timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) throw TomTomException(response.statusCode);
    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Invalid TomTom response');
    }
    return decoded;
  }

  Future<List<TomTomPlace>> search(
    String query, {
    double? latitude,
    double? longitude,
    int limit = 6,
  }) async {
    final text = query.trim();
    if (text.isEmpty) return [];
    if ((latitude == null) != (longitude == null)) {
      throw ArgumentError('Both coordinates are required');
    }
    if (limit < 1 || limit > 100) {
      throw RangeError.range(limit, 1, 100, 'limit');
    }
    final uri = Uri(
      scheme: 'https',
      host: 'api.tomtom.com',
      pathSegments: ['search', '2', 'search', '$text.json'],
      queryParameters: {
        'key': apiKey,
        'limit': '$limit',
        'typeahead': 'true',
        'openingHours': 'nextSevenDays',
        if (latitude != null) 'lat': '$latitude',
        if (longitude != null) 'lon': '$longitude',
      },
    );
    final response = await _searchCache.get(uri, _get);
    return (response['results'] as List? ?? [])
        .whereType<Map<String, dynamic>>()
        .map((row) {
          final position = row['position'] as Map<String, dynamic>?;
          final lat = position?['lat'];
          final lon = position?['lon'];
          if (lat is! num || lon is! num) return null;
          final address =
              (row['address'] as Map<String, dynamic>?)?['freeformAddress']
                  as String? ??
              '';
          final name =
              (row['poi'] as Map<String, dynamic>?)?['name'] as String? ??
              address;
          final poi = row['poi'] as Map<String, dynamic>?;
          final hours = poi?['openingHours'] as Map<String, dynamic>?;
          String? time(dynamic value) {
            if (value is! Map ||
                value['date'] is! String ||
                value['hour'] is! int ||
                value['minute'] is! int) {
              return null;
            }
            return '${value['date']} ${value['hour'].toString().padLeft(2, '0')}:${value['minute'].toString().padLeft(2, '0')}';
          }

          final ranges = <String>[];
          for (final range in (hours?['timeRanges'] as List? ?? [])) {
            if (range is! Map) continue;
            final start = time(range['startTime']);
            final end = time(range['endTime']);
            if (start != null && end != null) ranges.add('$start – $end');
          }
          return TomTomPlace(
            id: row['id'] as String? ?? '',
            name: name,
            address: address,
            latitude: lat.toDouble(),
            longitude: lon.toDouble(),
            phone: poi?['phone'] as String?,
            openingHours: ranges,
          );
        })
        .whereType<TomTomPlace>()
        .toList();
  }

  /// Returns a MapLibre style JSON with key-authorized TomTom resources.
  /// [transform] can apply the already-approved branding palette separately.
  Future<String> mapStyle({
    void Function(Map<String, dynamic>)? transform,
  }) async {
    // Cache raw JSON, not the mutable style: each screen applies its own filters.
    final style = await _mapCache.get(
      Uri.https('api.tomtom.com', '/maps/orbis/assets/styles/0.*/style', {
        'apiVersion': '1',
        'map': 'basic_street-light',
        'key': apiKey,
      }),
      _get,
    );
    transform?.call(style);
    String authorized(String url) {
      final uri = Uri.tryParse(url);
      if (uri?.scheme != 'https' ||
          uri?.host != 'api.tomtom.com' ||
          uri!.queryParameters.containsKey('key')) {
        return url;
      }
      return '$url${url.contains('?') ? '&' : '?'}key=${Uri.encodeQueryComponent(apiKey)}';
    }

    for (final property in ['sprite', 'glyphs']) {
      if (style[property] is String) {
        style[property] = authorized(style[property] as String);
      }
    }
    for (final source
        in (style['sources'] as Map<String, dynamic>).values
            .cast<Map<String, dynamic>>()) {
      if (source['url'] is String) {
        source['url'] = authorized(source['url'] as String);
      }
      if (source['tiles'] is List) {
        source['tiles'] = (source['tiles'] as List)
            .map((url) => authorized(url as String))
            .toList();
      }
    }
    return jsonEncode(style);
  }

  Future<String> copyrightCaption() async {
    final data = await _mapCache.get(
      Uri.https('api.tomtom.com', '/maps/orbis/copyrights/caption.json', {
        'apiVersion': '1',
        'key': apiKey,
      }),
      _get,
    );
    return data['copyrightsCaption'] as String;
  }
}

/// Bounded in-memory response cache; live locations/routes never use this cache.
/// Failed requests are removed immediately so map recovery can retry normally.
class _MapResponseCache {
  _MapResponseCache({
    this.lifetime = const Duration(hours: 1),
    this.capacity = 8,
  });
  final Duration lifetime;
  final int capacity;
  final _entries = <Uri, ({DateTime expires, String json})>{};
  final _pending = <Uri, Future<String>>{};

  Future<Map<String, dynamic>> get(
    Uri uri,
    Future<Map<String, dynamic>> Function(Uri) fetch,
  ) async {
    final now = DateTime.now();
    _entries.removeWhere((_, entry) => !entry.expires.isAfter(now));
    final cached = _entries.remove(uri);
    if (cached != null) {
      _entries[uri] = cached;
      return jsonDecode(cached.json) as Map<String, dynamic>;
    }
    final pending = _pending[uri];
    if (pending != null) {
      return jsonDecode(await pending) as Map<String, dynamic>;
    }
    final request = fetch(uri).then(jsonEncode);
    _pending[uri] = request;
    try {
      final json = await request;
      if (_entries.length >= capacity) _entries.remove(_entries.keys.first);
      _entries[uri] = (expires: DateTime.now().add(lifetime), json: json);
      return jsonDecode(json) as Map<String, dynamic>;
    } finally {
      _pending.remove(uri);
    }
  }
}

class TomTomException implements Exception {
  const TomTomException(this.statusCode);
  final int statusCode;
  @override
  String toString() => 'TomTom request failed (HTTP $statusCode)';
}

/// Display only known messages; provider errors can contain authenticated URLs.
String tomTomMapErrorMessage(Object error) {
  if (error is StateError &&
      error.message == 'TomTom API key is not configured') {
    return 'Map key is missing. Restart the app with the TomTom configuration.';
  }
  if (error is TomTomException) {
    if (error.statusCode == 401 || error.statusCode == 403) {
      return 'TomTom denied map access. Check the API key and map permissions, then tap to retry.';
    }
    if (error.statusCode == 429) {
      return 'TomTom’s request limit was reached. Wait a moment, then tap to retry.';
    }
    return 'TomTom maps are temporarily unavailable. Tap to retry.';
  }
  if (error is TimeoutException) {
    return 'The map connection timed out. Check your connection, then tap to retry.';
  }
  if (error is http.ClientException) {
    return 'Could not reach TomTom. Check your connection, then tap to retry.';
  }
  return 'The map could not load. Tap to retry.';
}
