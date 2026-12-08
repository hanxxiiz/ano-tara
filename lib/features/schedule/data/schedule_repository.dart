import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../groups/presentation/widgets/data/group_repository.dart';
import '../../trips/data/trip_repository.dart';
import '../domain/schedule_models.dart';

typedef FetchScheduleTrips = Future<List<TripModel>> Function();
typedef FetchScheduleInvitations =
    Future<List<Map<String, dynamic>>> Function();
typedef RespondScheduleInvite =
    Future<String> Function(String tripId, {required bool accept});

enum ScheduleLoadState { loading, ready, failed }

/// Shares the signed-in member's schedule between Profile and both schedule screens.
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

  final summaryNotifier = ValueNotifier<ScheduleSummary>(ScheduleSummary());
  final loadState = ValueNotifier(ScheduleLoadState.loading);

  bool _loaded = false;
  int _generation = 0;
  String? _memberId;
  int _watchers = 0;
  Timer? _refreshTimer;
  StreamSubscription<AuthState>? _authSubscription;

  bool get _hasInjectedBackend =>
      _fetchTrips != null || _fetchInvitations != null;

  SupabaseClient? get _client {
    try {
      return Supabase.instance.client;
    } catch (_) {
      return null;
    }
  }

  /// Refreshes on local changes immediately and checks for remote changes while
  /// either schedule screen is mounted.
  VoidCallback watch() {
    final client = _hasInjectedBackend ? null : _client;
    if (client != null && _watchers++ == 0) {
      TripRepository.instance.tripsNotifier.addListener(_refresh);
      GroupRepository.changes.addListener(_refresh);
      _authSubscription = client.auth.onAuthStateChange.listen((_) {
        if (client.auth.currentUser?.id != _memberId) _refresh();
      });
      _refreshTimer = Timer.periodic(
        const Duration(seconds: 30),
        (_) => _refresh(),
      );
    }
    _refresh();
    return () {
      if (client == null || --_watchers != 0) return;
      TripRepository.instance.tripsNotifier.removeListener(_refresh);
      GroupRepository.changes.removeListener(_refresh);
      unawaited(_authSubscription?.cancel());
      _refreshTimer?.cancel();
    };
  }

  void _refresh() => unawaited(load(force: true));

  Future<ScheduleSummary> load({bool force = false}) async {
    // A screen can start a load from initState while another route is building.
    await Future<void>.value();
    final memberId = _client?.auth.currentUser?.id;
    if (_memberId != memberId) {
      _memberId = memberId;
      clear();
    }
    if (_loaded && !force) return summaryNotifier.value;

    final generation = ++_generation;
    if (!_loaded) loadState.value = ScheduleLoadState.loading;
    try {
      if (!_hasInjectedBackend && memberId == null) {
        throw StateError('Sign in to view your schedule.');
      }
      final (trips, invites) = await (
        _fetchTrips?.call() ?? TripRepository.instance.fetchTrips(),
        _fetchInvitations?.call() ?? TripRepository.instance.myInvitations(),
      ).wait;

      if (generation == _generation &&
          _client?.auth.currentUser?.id == memberId) {
        summaryNotifier.value = buildSummary(
          trips: trips,
          invitationRows: invites,
          memberId: memberId,
        );
        _loaded = true;
        loadState.value = ScheduleLoadState.ready;
      }
    } catch (error) {
      debugPrint('Schedule load failed: $error');
      if (generation == _generation &&
          _client?.auth.currentUser?.id == memberId) {
        loadState.value = ScheduleLoadState.failed;
      }
    }
    return summaryNotifier.value;
  }

  Future<String> respondToInvite(String tripId, {required bool accept}) async {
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
    loadState.value = ScheduleLoadState.loading;
  }

  /// Trip rows supply the current membership response and dates for every trip.
  /// The invitation feed adds names when it has a matching row.
  static ScheduleSummary buildSummary({
    required List<TripModel> trips,
    required List<Map<String, dynamic>> invitationRows,
    String? memberId,
  }) {
    final inviteByTripId = <String, Map<String, dynamic>>{
      for (final row in invitationRows)
        if (row['trip_id'] is String) row['trip_id'] as String: row,
    };

    final mapped = <String, ScheduleTrip>{};

    for (final trip in trips) {
      if (trip.status == TripStatus.cancelled) continue;
      final start = trip.startsAt;
      final end = trip.endsAt;
      if (start == null || end == null || end.isBefore(start)) continue;

      final response = trip.myResponse;
      if (response != 'going' && response != 'pending') continue;
      if (response == 'pending' &&
          (trip.status == TripStatus.completed ||
              trip.createdById == memberId)) {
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

    return ScheduleSummary(trips: mapped.values.toList(growable: false));
  }

  static String? _fullName(Object? first, Object? last, Object? username) {
    final full = '${first ?? ''} ${last ?? ''}'.trim();
    if (full.isNotEmpty) return full;
    final handle = (username as String?)?.trim() ?? '';
    return handle.isNotEmpty ? handle : null;
  }
}
