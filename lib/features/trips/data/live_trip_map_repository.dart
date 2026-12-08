import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class TripDirectionsException implements Exception {
  const TripDirectionsException(
    this.message, {
    this.status,
    this.isRateLimited = false,
    this.retryAfter = const Duration(seconds: 15),
  });
  final String message;
  final int? status;
  final bool isRateLimited;
  final Duration retryAfter;
  factory TripDirectionsException.fromResponse(int status, dynamic details) {
    final code = details is Map ? details['error_code'] : null;
    final retry = details is Map ? details['retry_after_seconds'] : null;
    return TripDirectionsException(
      switch (code) {
        'routing_provider_access_denied' =>
          'The routing service denied access. Please contact support.',
        'routing_provider_rate_limited' =>
          'Directions are busy. Try again shortly.',
        'routing_provider_timeout' =>
          'Directions took too long to load. Try again.',
        _ => switch (status) {
          401 => 'Your session could not be verified. Sign in again.',
          403 => 'Directions require active Going membership in this trip.',
          429 => 'Directions will refresh shortly.',
          503 => 'The directions service is currently unavailable.',
          _ =>
            'Unable to load directions. Check your connection and try again.',
        },
      },
      status: status,
      isRateLimited: status == 429 || code == 'routing_provider_rate_limited',
      retryAfter: Duration(
        seconds: retry is num
            ? retry.toInt().clamp(1, 120)
            : status == 429
            ? 10
            : 15,
      ),
    );
  }
}

abstract class LiveTripMapRepository {
  String? get userId;
  Future<Map<String, dynamic>> snapshot(String tripId);
  Future<void> consent(String tripId, bool enabled);
  Future<void> publish(String tripId, Position position);
  Future<Map<String, dynamic>> directions(String tripId, Position position);
  Future<Map<String, dynamic>> memberDirections(String tripId, String memberId);
  Future<Map<String, dynamic>> directionsToMember(
    String tripId,
    String memberId,
    Position position,
  );
}

class SupabaseLiveTripMapRepository implements LiveTripMapRepository {
  SupabaseLiveTripMapRepository(this.client);
  final SupabaseClient client;
  final Map<String, String> _tripPhases = {};
  final Map<String, ({DateTime fetchedAt, Map<String, dynamic> profile})>
  _profiles = {};
  String? _profileAccountId;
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
    _tripPhases[tripId] = data['phase'] as String? ?? '';
    final members = List<Map<String, dynamic>>.from(data['members'] as List);
    if (_profileAccountId != userId) {
      _profiles.clear();
      _profileAccountId = userId;
    }
    final accountId = userId;
    final ids = {
      for (final member in members) member['user_id'] as String,
      ?accountId,
    };
    final now = DateTime.now();
    final missing = ids
        .where(
          (id) =>
              _profiles[id] == null ||
              now.difference(_profiles[id]!.fetchedAt) >=
                  const Duration(minutes: 1),
        )
        .toList();
    if (missing.isNotEmpty) {
      try {
        final profiles = await client
            .from('profiles')
            .select('id,first_name,last_name,username,avatar_url')
            .inFilter('id', missing);
        if (userId == accountId) {
          for (final id in missing) {
            if (_profiles.length >= 128 && !_profiles.containsKey(id)) {
              _profiles.remove(_profiles.keys.first);
            }
            _profiles[id] = (
              fetchedAt: now,
              profile: Map<String, dynamic>.from(
                profiles.where((profile) => profile['id'] == id).firstOrNull ??
                    {},
              ),
            );
          }
        }
      } catch (_) {
        // A profile read failure must not substitute sample positions or names.
      }
    }
    for (final member in members) {
      final profile = _profiles[member['user_id']]?.profile;
      if (profile == null) continue;
      final name =
          '${profile['first_name'] ?? ''} ${profile['last_name'] ?? ''}'.trim();
      member['name'] = name.isNotEmpty ? name : profile['username'];
      member['avatar_url'] = _avatarUrl(profile['avatar_url']);
    }
    data['viewer_avatar_url'] = _avatarUrl(
      _profiles[accountId]?.profile['avatar_url'],
    );
    data['members'] = members;
    return data;
  }

  String? _avatarUrl(dynamic value) {
    final avatar = value is String ? value.trim() : '';
    if (avatar.isEmpty) return null;
    final uri = Uri.tryParse(avatar);
    if (uri != null && (uri.scheme == 'https' || uri.scheme == 'http')) {
      return avatar;
    }
    if (uri?.hasScheme == true) return null;
    return client.storage
        .from('profile-avatars')
        .getPublicUrl(avatar.replaceFirst(RegExp(r'^/+'), ''));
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
      if (_tripPhases[tripId] != 'meetup') 'to_current_place': true,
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

  @override
  Future<Map<String, dynamic>> directionsToMember(
    String tripId,
    String memberId,
    Position position,
  ) => _directions({
    'trip_id': tripId,
    'target_member_id': memberId,
    'latitude': position.latitude,
    'longitude': position.longitude,
    'accuracy_meters': position.accuracy,
  });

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

/// Foreground, device-only positions. Listening never grants sharing consent.
Stream<Position> watchTripPosition({bool requestAccess = true}) async* {
  yield await currentTripPosition(requestAccess: requestAccess);
  yield* Geolocator.getPositionStream(
    locationSettings: const LocationSettings(
      accuracy: LocationAccuracy.high,
      distanceFilter: 10,
    ),
  );
}

Future<Position>? _pendingTripPosition;

Future<Position> currentTripPosition({bool requestAccess = true}) async {
  final pending = _pendingTripPosition;
  if (pending != null) return pending;
  final task = _requestTripPosition(requestAccess: requestAccess);
  _pendingTripPosition = task;
  try {
    return await task;
  } finally {
    if (identical(_pendingTripPosition, task)) _pendingTripPosition = null;
  }
}

Future<Position> _requestTripPosition({required bool requestAccess}) async {
  var permission = await Geolocator.checkPermission();
  if (permission == LocationPermission.denied && requestAccess) {
    permission = await Geolocator.requestPermission();
  }
  if (permission == LocationPermission.deniedForever) {
    if (requestAccess && !kIsWeb) await Geolocator.openAppSettings();
    throw StateError('Allow location access in your device app settings.');
  }
  if (permission == LocationPermission.denied) {
    throw StateError(
      'Location permission is needed to show your position, share or get directions.',
    );
  }
  // Android's fused provider resolves disabled GPS with its native enable dialog.
  // Checking services and returning early would prevent that dialog entirely.
  if (!kIsWeb &&
      (!requestAccess || defaultTargetPlatform != TargetPlatform.android) &&
      !await Geolocator.isLocationServiceEnabled()) {
    if (requestAccess) await Geolocator.openLocationSettings();
    throw StateError('Turn on location services to use your position.');
  }
  final Position position;
  try {
    position = await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.high,
        timeLimit: Duration(seconds: 15),
      ),
    );
  } on LocationServiceDisabledException {
    throw StateError('Turn on location services to use your position.');
  }
  if (DateTime.now().toUtc().difference(position.timestamp.toUtc()).abs() >
      const Duration(seconds: 30)) {
    throw StateError('Waiting for a fresh GPS position. Try again.');
  }
  return position;
}
