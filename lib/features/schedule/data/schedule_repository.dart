import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../trips/data/trip_mappers.dart';
import '../../trips/data/trip_repository.dart';
import '../domain/schedule_models.dart';
import 'dev_schedule_samples.dart';

typedef FetchScheduleTrips = Future<List<TripModel>> Function();
typedef FetchScheduleInvitations =
    Future<List<Map<String, dynamic>>> Function();
typedef RespondScheduleInvite =
    Future<String> Function(String tripId, {required bool accept});

/// Loads and caches the signed-in user's accepted trips and pending invites
/// for the My Schedule calendar and Trip Invites screens.
class ScheduleRepository {
  ScheduleRepository({
    FetchScheduleTrips? fetchTrips,
    FetchScheduleInvitations? fetchInvitations,
    RespondScheduleInvite? respondToInvitation,
  }) : _fetchTrips = fetchTrips,
       _fetchInvitations = fetchInvitations,
       _respondToInvitation = respondToInvitation;

  static final ScheduleRepository instance = ScheduleRepository();

  final FetchScheduleTrips? _fetchTrips;
  final FetchScheduleInvitations? _fetchInvitations;
  final RespondScheduleInvite? _respondToInvitation;

  final ValueNotifier<ScheduleSummary> summaryNotifier =
      ValueNotifier<ScheduleSummary>(ScheduleSummary());

  bool _loaded = false;
  int _generation = 0;

  // TODO(remove): sample-data support (debug only, real repository only).
  final Map<String, String> _sampleResponses = {};
  bool get _useSamples =>
      kDebugMode && kUseScheduleSampleData && !_hasInjectedBackend;

  bool get _hasInjectedBackend =>
      _fetchTrips != null || _fetchInvitations != null;

  bool get _supabaseAvailable {
    try {
      return Supabase.instance.client.auth.currentUser != null;
    } catch (_) {
      return false;
    }
  }

  Future<ScheduleSummary> load({bool force = false}) async {
    if (_loaded && !force) return summaryNotifier.value;
    if (!_hasInjectedBackend && !_supabaseAvailable) {
      // TODO(remove): sample data for previewing without a session.
      if (_useSamples) {
        _loaded = true;
        summaryNotifier.value = buildSummary(
          trips: demoScheduleTrips(responses: _sampleResponses),
          invitationRows: demoScheduleInvites(),
        );
      }
      return summaryNotifier.value;
    }

    final gen = ++_generation;
    _loaded = true;

    try {
      final (fetchedTrips, fetchedInvites) = await (
        _fetchTrips != null
            ? _fetchTrips()
            : TripRepository.instance.fetchTrips(),
        _fetchInvitations != null
            ? _fetchInvitations()
            : TripRepository.instance.myInvitations(),
      ).wait;

      if (gen != _generation) return summaryNotifier.value;

      // TODO(remove): sample data merged into the real schedule (debug only).
      final trips = [
        ...fetchedTrips,
        if (_useSamples) ...demoScheduleTrips(responses: _sampleResponses),
      ];
      final inviteRows = [
        ...fetchedInvites,
        if (_useSamples) ...demoScheduleInvites(),
      ];

      final summary = buildSummary(trips: trips, invitationRows: inviteRows);
      summaryNotifier.value = summary;
      return summary;
    } catch (e) {
      debugPrint('Schedule load skipped: $e');
      return summaryNotifier.value;
    }
  }

  /// Accepts or declines a pending trip invitation, then refreshes [summaryNotifier].
  Future<String> respondToInvite(String tripId, {required bool accept}) async {
    if (_useSamples && tripId.startsWith(kDemoTripPrefix)) {
      _sampleResponses[tripId] = accept ? 'going' : 'not_going';
      await load(force: true);
      return accept ? 'accepted' : 'declined';
    }
    final result = _respondToInvitation != null
        ? await _respondToInvitation(tripId, accept: accept)
        : await TripRepository.instance.respondToInvitation(
            tripId,
            accept: accept,
          );
    await load(force: true);
    return result;
  }

  void clear() {
    _loaded = false;
    _generation++;
    summaryNotifier.value = ScheduleSummary();
  }

  /// Combines trip rows and pending invitation metadata into a [ScheduleSummary].
  static ScheduleSummary buildSummary({
    required List<TripModel> trips,
    required List<Map<String, dynamic>> invitationRows,
  }) {
    final inviteByTripId = <String, Map<String, dynamic>>{
      for (final row in invitationRows)
        if (row['trip_id'] is String) row['trip_id'] as String: row,
    };

    final mapped = <String, ScheduleTrip>{};

    for (final trip in trips) {
      if (trip.status == TripStatus.cancelled) continue;
      final start = trip.startsAt;
      final end = trip.endsAt ?? trip.startsAt;
      if (start == null || end == null) continue;

      final response = trip.myResponse;
      if (response != 'going' && response != 'pending') continue;
      if (response == 'pending' && trip.status == TripStatus.completed) {
        continue;
      }

      final invite = inviteByTripId[trip.id];
      final organizer = invite == null
          ? null
          : _fullName(
              invite['organizer_first_name'],
              invite['organizer_last_name'],
              invite['organizer_username'],
            );
      final inviter = invite == null
          ? null
          : _fullName(
              invite['inviter_first_name'],
              invite['inviter_last_name'],
              invite['inviter_username'],
            );

      mapped[trip.id] = ScheduleTrip(
        id: trip.id,
        name: trip.name,
        groupId: trip.groupId,
        groupName: trip.groupName,
        destination: trip.destination,
        startsAt: start,
        endsAt: end,
        status: response == 'going'
            ? ScheduleTripStatus.going
            : ScheduleTripStatus.pending,
        tripStatus: trip.status,
        organizerName: organizer,
        inviterName: inviter,
        goingCount: trip.goingCount,
        participantCount: trip.participantCount,
      );
    }

    // Safety net: ensure any pending invitation returned by myInvitations()
    // that was not present in fetchTrips() is still included.
    for (final row in invitationRows) {
      final tripId = row['trip_id'] as String?;
      if (tripId == null || mapped.containsKey(tripId)) continue;
      final response = row['my_response'] as String?;
      if (response != 'pending') continue;

      final rawStatus = row['trip_status'] as String? ?? 'upcoming';
      final tripStatus = TripStatus.values.firstWhere(
        (s) => s.name == rawStatus,
        orElse: () => TripStatus.upcoming,
      );
      if (tripStatus == TripStatus.cancelled ||
          tripStatus == TripStatus.completed) {
        continue;
      }

      final start = tripDay(row['starts_at']);
      final end = tripDay(row['ends_at']) ?? start;
      if (start == null || end == null) continue;

      mapped[tripId] = ScheduleTrip(
        id: tripId,
        name: (row['trip_name'] as String?) ?? 'Untitled Trip',
        groupId: (row['group_id'] as String?) ?? '',
        groupName: (row['group_name'] as String?) ?? '',
        destination: (row['destination_name'] as String?) ?? '',
        startsAt: start,
        endsAt: end,
        status: ScheduleTripStatus.pending,
        tripStatus: tripStatus,
        organizerName: _fullName(
          row['organizer_first_name'],
          row['organizer_last_name'],
          row['organizer_username'],
        ),
        inviterName: _fullName(
          row['inviter_first_name'],
          row['inviter_last_name'],
          row['inviter_username'],
        ),
        goingCount: (row['going_count'] as num?)?.toInt() ?? 0,
      );
    }

    return ScheduleSummary(trips: mapped.values.toList(growable: false));
  }

  static String? _fullName(Object? first, Object? last, Object? username) {
    final full = '${first ?? ''} ${last ?? ''}'.trim();
    if (full.isNotEmpty) return full;
    final handle = (username as String?)?.trim() ?? '';
    return handle.isNotEmpty ? handle : null;
  }
}
