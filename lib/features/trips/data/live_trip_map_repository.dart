import 'package:geolocator/geolocator.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class TripDirectionsException implements Exception {
  const TripDirectionsException(this.message);
  final String message;
  factory TripDirectionsException.fromResponse(int status, dynamic details) {
    final code = details is Map ? details['error_code'] : null;
    return TripDirectionsException(switch (code) {
      'routing_provider_access_denied' =>
        'The routing service denied access. Please contact support.',
      'routing_provider_rate_limited' =>
        'Directions are busy. Try again shortly.',
      'routing_provider_timeout' =>
        'Directions took too long to load. Try again.',
      _ => switch (status) {
        401 => 'Your session could not be verified. Sign in again.',
        403 => 'Directions require active Going membership in this trip.',
        429 => 'Wait at least 10 seconds before refreshing directions.',
        503 => 'The directions service is currently unavailable.',
        _ => 'Unable to load directions. Check your connection and try again.',
      },
    });
  }
}

abstract class LiveTripMapRepository {
  String? get userId;
  Future<Map<String, dynamic>> snapshot(String tripId);
  Future<void> consent(String tripId, bool enabled);
  Future<void> publish(String tripId, Position position);
  Future<Map<String, dynamic>> directions(String tripId, Position position);
  Future<Map<String, dynamic>> memberDirections(String tripId, String memberId);
}

class SupabaseLiveTripMapRepository implements LiveTripMapRepository {
  SupabaseLiveTripMapRepository(this.client);
  final SupabaseClient client;
  @override
  String? get userId => client.auth.currentUser?.id;

  @override
  Future<Map<String, dynamic>> snapshot(String tripId) async {
    final data = Map<String, dynamic>.from(
      await client.rpc(
        'anotara_get_trip_route_map',
        params: {'p_trip_id': tripId},
      ),
    );
    final members = List<Map<String, dynamic>>.from(data['members'] as List);
    if (members.isNotEmpty) {
      try {
        final profiles = await client
            .from('profiles')
            .select('id,first_name,last_name,username')
            .inFilter(
              'id',
              members.map((m) => m['user_id'] as String).toList(),
            );
        for (final member in members) {
          final profile = profiles
              .where((p) => p['id'] == member['user_id'])
              .firstOrNull;
          if (profile == null) continue;
          final name =
              '${profile['first_name'] ?? ''} ${profile['last_name'] ?? ''}'
                  .trim();
          member['name'] = name.isNotEmpty ? name : profile['username'];
        }
      } catch (_) {
        // A profile read failure must not substitute sample positions or names.
      }
    }
    data['members'] = members;
    return data;
  }

  @override
  Future<void> consent(String tripId, bool enabled) async {
    final result = await client.rpc(
      'anotara_set_location_consent',
      params: {'p_trip_id': tripId, 'p_enabled': enabled},
    );
    if (result != enabled) throw StateError('Consent was not saved');
  }

  Map<String, dynamic> _position(String tripId, Position p) => {
    'p_trip_id': tripId,
    'p_latitude': p.latitude,
    'p_longitude': p.longitude,
    'p_accuracy_meters': p.accuracy,
  };

  @override
  Future<void> publish(String tripId, Position position) async {
    final id = await client.rpc(
      'anotara_publish_live_location',
      params: _position(tripId, position),
    );
    if (id is! String || id.isEmpty) {
      throw StateError('Location was not published');
    }
  }

  @override
  Future<Map<String, dynamic>> directions(
    String tripId,
    Position position,
  ) async {
    return _directions({
      'trip_id': tripId,
      'latitude': position.latitude,
      'longitude': position.longitude,
      'accuracy_meters': position.accuracy,
    });
  }

  @override
  Future<Map<String, dynamic>> memberDirections(
    String tripId,
    String memberId,
  ) => _directions({'trip_id': tripId, 'member_id': memberId});

  Future<Map<String, dynamic>> _directions(Map<String, dynamic> body) async {
    try {
      final response = await client.functions.invoke(
        'meeting-route',
        body: body,
      );
      if (response.status != 200) {
        throw TripDirectionsException.fromResponse(
          response.status,
          response.data,
        );
      }
      return Map<String, dynamic>.from(response.data as Map);
    } on FunctionException catch (error) {
      throw TripDirectionsException.fromResponse(error.status, error.details);
    }
  }
}

Future<Position> currentTripPosition() async {
  if (!await Geolocator.isLocationServiceEnabled()) {
    throw StateError('Turn on location services to use your position.');
  }
  var permission = await Geolocator.checkPermission();
  if (permission == LocationPermission.denied) {
    permission = await Geolocator.requestPermission();
  }
  if (permission == LocationPermission.deniedForever) {
    throw StateError('Allow location access in your device app settings.');
  }
  if (permission == LocationPermission.denied) {
    throw StateError(
      'Location permission is needed to share or get directions.',
    );
  }
  final position = await Geolocator.getCurrentPosition(
    locationSettings: const LocationSettings(
      accuracy: LocationAccuracy.high,
      timeLimit: Duration(seconds: 15),
    ),
  );
  if (DateTime.now().toUtc().difference(position.timestamp.toUtc()).abs() >
      const Duration(seconds: 30)) {
    throw StateError('Waiting for a fresh GPS position. Try again.');
  }
  return position;
}
