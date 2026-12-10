import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../services/subscription_service.dart';
import '../../itinerary/data/manual_itinerary_repository.dart';

import 'trip_mappers.dart';

enum TripStatus { upcoming, ongoing, completed, cancelled }

extension TripStatusX on TripStatus {
  String get label {
    switch (this) {
      case TripStatus.upcoming:
        return 'Upcoming';
      case TripStatus.ongoing:
        return 'Ongoing';
      case TripStatus.completed:
        return 'Completed';
      case TripStatus.cancelled:
        return 'Cancelled';
    }
  }
}

class TripDaySchedule {
  final int dayNumber;
  final String dateLabel;

  const TripDaySchedule({required this.dayNumber, required this.dateLabel});
}

class ItineraryItemModel {
  final String id;
  final String? tripId;
  final String category;
  final String placeName;
  final String location;
  final String title;
  final String startTime;
  final String endTime;
  final String notes;
  final int dayNumber;

  /// Map position of [placeName], when it was picked from location search.
  /// Kept locally only (not part of the `itinerary_items` insert).
  final double? latitude;
  final double? longitude;

  /// Place rating out of 5, when known.
  final double? rating;

  /// Preserved when editing entries originally created outside this screen.
  final double? estimatedCost;
  final int sortOrder;

  const ItineraryItemModel({
    required this.id,
    this.tripId,
    required this.category,
    required this.placeName,
    required this.location,
    required this.title,
    required this.startTime,
    required this.endTime,
    this.notes = '',
    this.dayNumber = 1,
    this.latitude,
    this.longitude,
    this.rating,
    this.estimatedCost,
    this.sortOrder = 0,
  });

  String get timeRange => '$startTime - $endTime';

  bool get hasCoordinates => latitude != null && longitude != null;

  ItineraryItemModel copyWith({
    String? tripId,
    String? category,
    String? placeName,
    String? location,
    String? title,
    String? startTime,
    String? endTime,
    String? notes,
    int? dayNumber,
    double? latitude,
    double? longitude,
    double? rating,
    double? estimatedCost,
    int? sortOrder,
    bool clearCoordinates = false,
  }) {
    return ItineraryItemModel(
      id: id,
      tripId: tripId ?? this.tripId,
      category: category ?? this.category,
      placeName: placeName ?? this.placeName,
      location: location ?? this.location,
      title: title ?? this.title,
      startTime: startTime ?? this.startTime,
      endTime: endTime ?? this.endTime,
      notes: notes ?? this.notes,
      dayNumber: dayNumber ?? this.dayNumber,
      latitude: clearCoordinates ? null : (latitude ?? this.latitude),
      longitude: clearCoordinates ? null : (longitude ?? this.longitude),
      rating: clearCoordinates ? null : (rating ?? this.rating),
      estimatedCost: estimatedCost ?? this.estimatedCost,
      sortOrder: sortOrder ?? this.sortOrder,
    );
  }

  Map<String, dynamic> toSupabaseMap({String? overrideTripId}) {
    return {
      if (overrideTripId != null || tripId != null)
        'trip_id': overrideTripId ?? tripId,
      'category': category,
      'place_name': placeName,
      'location': location,
      'title': title,
      'start_time': startTime,
      'end_time': endTime,
      'notes': notes,
      'day_number': dayNumber,
    };
  }
}

class TripMemberModel {
  final String name;
  final String role;
  final List<String> availabilityDays;
  final String userId;
  final String username;
  final String? avatarUrl;

  /// Database value: pending | going | not_going.
  final String response;
  final bool isTripCreator;

  const TripMemberModel({
    required this.name,
    required this.role,
    this.availabilityDays = const ['Mon', 'Tue'],
    this.userId = '',
    this.username = '',
    this.avatarUrl,
    this.response = 'pending',
    this.isTripCreator = false,
  });

  bool get isOrganizer => role == 'Organizer';

  String get initials {
    final parts = name.trim().split(RegExp(r'\s+'));
    if (parts.isEmpty || parts.first.isEmpty) return 'MR';
    if (parts.length == 1) {
      return parts.first
          .substring(0, parts.first.length >= 2 ? 2 : 1)
          .toUpperCase();
    }
    return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
  }
}

class TripModel {
  final String id;
  final String groupName;
  final String name;
  final String destination;
  final String startDate;
  final String endDate;
  final String fullDateRange;
  final DateTime sortDate;
  final String meetingPlace;
  final String description;
  final bool isAiGenerated;
  final TripStatus status;
  final String? cancellationReason;
  final bool isOrganizer;
  final int currentDay;
  final List<TripDaySchedule> days;
  final List<TripMemberModel> members;
  final List<ItineraryItemModel> itineraryItems;
  final String groupId;
  final DateTime? startsAt;

  /// Actual start-of-day instant in the trip's time zone, for countdowns.
  final DateTime? countdownStartAt;
  final DateTime? endsAt;
  final String? myResponse;
  final int goingCount;
  final int participantCount;
  final String createdById;
  final double? budgetPerPerson;
  final String meetingAddress;
  final double? destinationLatitude;
  final double? destinationLongitude;
  final double? meetingLatitude;
  final double? meetingLongitude;
  final DateTime? cancelledAt;

  const TripModel({
    required this.id,
    required this.groupName,
    required this.name,
    required this.destination,
    required this.startDate,
    required this.endDate,
    String? fullDateRange,
    DateTime? sortDate,
    required this.meetingPlace,
    required this.description,
    required this.isAiGenerated,
    this.status = TripStatus.ongoing,
    this.cancellationReason,
    this.isOrganizer = true,
    this.currentDay = 1,
    this.days = const [],
    required this.members,
    required this.itineraryItems,
    this.groupId = '',
    this.startsAt,
    this.countdownStartAt,
    this.endsAt,
    this.myResponse,
    this.goingCount = 0,
    this.participantCount = 0,
    this.createdById = '',
    this.budgetPerPerson,
    this.meetingAddress = '',
    this.destinationLatitude,
    this.destinationLongitude,
    this.meetingLatitude,
    this.meetingLongitude,
    this.cancelledAt,
  }) : fullDateRange = fullDateRange ?? '$startDate - $endDate',
       sortDate = sortDate ?? const _DefaultDateTime();

  String get dateRangeLabel {
    if (startDate.trim().isEmpty && endDate.trim().isEmpty) {
      return 'Dates TBD';
    }
    if (endDate.trim().isEmpty) return startDate.trim();
    if (startDate.trim().isEmpty) return endDate.trim();
    return '${startDate.trim()} - ${endDate.trim()}';
  }

  String get groupGoingLabel {
    return '$groupName ($goingCount going)';
  }

  int get totalDays => days.isNotEmpty ? days.length : 1;

  TripModel copyWith({
    String? groupName,
    String? name,
    String? destination,
    String? startDate,
    String? endDate,
    String? fullDateRange,
    DateTime? sortDate,
    String? meetingPlace,
    String? description,
    bool? isAiGenerated,
    TripStatus? status,
    String? cancellationReason,
    bool? isOrganizer,
    int? currentDay,
    List<TripDaySchedule>? days,
    List<TripMemberModel>? members,
    List<ItineraryItemModel>? itineraryItems,
    String? groupId,
    DateTime? startsAt,
    DateTime? countdownStartAt,
    DateTime? endsAt,
    String? myResponse,
    int? goingCount,
    int? participantCount,
    String? createdById,
    double? budgetPerPerson,
    String? meetingAddress,
    double? destinationLatitude,
    double? destinationLongitude,
    double? meetingLatitude,
    double? meetingLongitude,
    DateTime? cancelledAt,
  }) {
    return TripModel(
      id: id,
      groupName: groupName ?? this.groupName,
      name: name ?? this.name,
      destination: destination ?? this.destination,
      startDate: startDate ?? this.startDate,
      endDate: endDate ?? this.endDate,
      fullDateRange: fullDateRange ?? this.fullDateRange,
      sortDate: sortDate ?? this.sortDate,
      meetingPlace: meetingPlace ?? this.meetingPlace,
      description: description ?? this.description,
      isAiGenerated: isAiGenerated ?? this.isAiGenerated,
      status: status ?? this.status,
      cancellationReason: cancellationReason ?? this.cancellationReason,
      isOrganizer: isOrganizer ?? this.isOrganizer,
      currentDay: currentDay ?? this.currentDay,
      days: days ?? this.days,
      members: members ?? this.members,
      itineraryItems: itineraryItems ?? this.itineraryItems,
      groupId: groupId ?? this.groupId,
      startsAt: startsAt ?? this.startsAt,
      countdownStartAt: countdownStartAt ?? this.countdownStartAt,
      endsAt: endsAt ?? this.endsAt,
      myResponse: myResponse ?? this.myResponse,
      goingCount: goingCount ?? this.goingCount,
      participantCount: participantCount ?? this.participantCount,
      createdById: createdById ?? this.createdById,
      budgetPerPerson: budgetPerPerson ?? this.budgetPerPerson,
      meetingAddress: meetingAddress ?? this.meetingAddress,
      destinationLatitude: destinationLatitude ?? this.destinationLatitude,
      destinationLongitude: destinationLongitude ?? this.destinationLongitude,
      meetingLatitude: meetingLatitude ?? this.meetingLatitude,
      meetingLongitude: meetingLongitude ?? this.meetingLongitude,
      cancelledAt: cancelledAt ?? this.cancelledAt,
    );
  }
}

class _DefaultDateTime implements DateTime {
  const _DefaultDateTime();

  DateTime get _d => DateTime(2026, 11, 13);

  @override
  DateTime add(Duration duration) => _d.add(duration);
  @override
  int compareTo(DateTime other) => _d.compareTo(other);
  @override
  int get day => _d.day;
  @override
  Duration difference(DateTime other) => _d.difference(other);
  @override
  int get hour => _d.hour;
  @override
  bool isAfter(DateTime other) => _d.isAfter(other);
  @override
  bool isAtSameMomentAs(DateTime other) => _d.isAtSameMomentAs(other);
  @override
  bool isBefore(DateTime other) => _d.isBefore(other);
  @override
  bool get isUtc => _d.isUtc;
  @override
  int get microsecond => _d.microsecond;
  @override
  int get microsecondsSinceEpoch => _d.microsecondsSinceEpoch;
  @override
  int get millisecond => _d.millisecond;
  @override
  int get millisecondsSinceEpoch => _d.millisecondsSinceEpoch;
  @override
  int get minute => _d.minute;
  @override
  int get month => _d.month;
  @override
  int get second => _d.second;
  @override
  DateTime subtract(Duration duration) => _d.subtract(duration);
  @override
  String get timeZoneName => _d.timeZoneName;
  @override
  Duration get timeZoneOffset => _d.timeZoneOffset;
  @override
  String toIso8601String() => _d.toIso8601String();
  @override
  DateTime toLocal() => _d.toLocal();
  @override
  DateTime toUtc() => _d.toUtc();
  @override
  int get weekday => _d.weekday;
  @override
  int get year => _d.year;
}

/// A failure with a message that is safe to show in a snackbar.
class TripException implements Exception {
  const TripException(this.message, {this.quota});
  final String message;
  final String? quota;

  @override
  String toString() => message;
}

/// One person the server could not invite.
class TripInviteFailure {
  const TripInviteFailure(this.userId, this.reason);
  final String userId;
  final String reason;
}

class TripCreateResult {
  const TripCreateResult(this.tripId, this.failures);
  final String tripId;
  final List<TripInviteFailure> failures;
}

/// Trips backed by Supabase. [tripsNotifier] is a cache of what the server said;
/// it only changes after a successful call.
class TripRepository {
  TripRepository._() : _itineraryBackend = null, _localOnly = false;

  @visibleForTesting
  TripRepository.forTesting({
    ManualItineraryRepository? itineraryBackend,
    bool localOnly = false,
  }) : _itineraryBackend = itineraryBackend,
       _localOnly = localOnly;

  final ManualItineraryRepository? _itineraryBackend;
  final bool _localOnly;
  ManualItineraryRepository get _itinerary =>
      _itineraryBackend ?? ManualItineraryRepository(Supabase.instance.client);
  final Set<String> _loadedItineraries = {};
  String? _activeUserId;
  int _tripLoadGeneration = 0;

  void _syncAccount(String? userId) {
    if (_activeUserId == userId) return;
    _activeUserId = userId;
    _loadedItineraries.clear();
    manualItineraryItemsNotifier.value = [];
    tripsNotifier.value = [];
  }

  void _requireSameAccount(ManualItineraryRepository backend, String? userId) {
    if (backend.client.auth.currentUser?.id != userId) {
      throw StateError('Account changed while updating the itinerary');
    }
  }

  static final TripRepository instance = TripRepository._();

  SupabaseClient get _db =>
      _itineraryBackend?.client ?? Supabase.instance.client;

  bool get _dbAvailable {
    try {
      _db;
      return true;
    } catch (_) {
      return false;
    }
  }

  final ValueNotifier<List<TripModel>> tripsNotifier =
      ValueNotifier<List<TripModel>>(const []);

  final ValueNotifier<List<ItineraryItemModel>> manualItineraryItemsNotifier =
      ValueNotifier<List<ItineraryItemModel>>([]);

  TripModel? getTripById(String tripId) {
    for (final trip in tripsNotifier.value) {
      if (trip.id == tripId) return trip;
    }
    return null;
  }

  List<TripModel> tripsForGroupId(String groupId) =>
      tripsNotifier.value.where((t) => t.groupId == groupId).toList();

  /// Call on sign-out so the next account never sees cached trips.
  void clear() {
    tripsNotifier.value = const [];
    manualItineraryItemsNotifier.value = [];
    _activeUserId = null;
    _tripLoadGeneration++;
    _loadedItineraries.clear();
  }

  Future<int> loadPersistedTrips() async {
    if (_localOnly || !_dbAvailable) return 0;
    await refresh();
    return 0;
  }

  Future<T> _run<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on TripException {
      rethrow;
    } on PostgrestException catch (e) {
      debugPrint('Trip request failed: ${e.code} ${e.message}');
      // These codes carry the readable messages raised by the SQL functions.
      const readable = {'22023', '28000', '42501', 'P0001'};
      throw TripException(
        readable.contains(e.code)
            ? e.message
            : 'Something went wrong. Please try again.',
        quota: QuotaExceededException.from(e)?.quota,
      );
    } catch (e) {
      debugPrint('Trip request failed: $e');
      throw const TripException('Something went wrong. Check your connection.');
    }
  }

  // ---- Reading ------------------------------------------------------------

  /// Moves due trips to ongoing/completed. Failure must not block loading.
  Future<void> _syncStatuses() async {
    try {
      await _db.rpc('anotara_refresh_trip_statuses');
    } catch (e) {
      debugPrint('Trip status refresh failed: $e');
    }
  }

  /// Server-side filter and sort. Does not touch the cache.
  /// [sort]: start_asc | start_desc | created_desc | name_asc | status.
  /// [role]: null | organizer | participant.
  Future<List<TripModel>> fetchTrips({
    String? groupId,
    String? tripId,
    List<TripStatus>? statuses,
    String? search,
    String? role,
    String sort = 'start_asc',
  }) => _run(() async {
    const pageSize = 100;
    final trips = <TripModel>[];
    for (var offset = 0; ; offset += pageSize) {
      final rows =
          await _db.rpc(
                'anotara_my_trips',
                params: {
                  'p_group_id': groupId,
                  'p_trip_id': tripId,
                  'p_statuses': statuses?.map((s) => s.name).toList(),
                  'p_search': search,
                  'p_role': role,
                  'p_sort': sort,
                  'p_limit': pageSize,
                  'p_offset': offset,
                },
              )
              as List<dynamic>;
      trips.addAll(rows.cast<Map<String, dynamic>>().map(tripFromRow));
      if (rows.length < pageSize) return trips;
    }
  });

  /// Reloads the cache with every trip the user can see.
  Future<void> refresh() async {
    if (_localOnly || !_dbAvailable) return;
    final userId = _db.auth.currentUser?.id;
    _syncAccount(userId);
    final request = ++_tripLoadGeneration;
    if (userId == null) return;
    await _syncStatuses();
    final fresh = await fetchTrips();
    if (_db.auth.currentUser?.id != userId || request != _tripLoadGeneration) {
      return;
    }
    tripsNotifier.value = [for (final trip in fresh) _keepDetails(trip)];
  }

  /// Keeps participants and itinerary already loaded for this trip.
  TripModel _keepDetails(TripModel fresh) {
    final old = getTripById(fresh.id);
    if (old == null) return fresh;
    return fresh.copyWith(
      members: old.members,
      itineraryItems: old.itineraryItems,
    );
  }

  Future<List<TripMemberModel>> participants(String tripId) => _run(() async {
    final rows =
        await _db.rpc(
              'anotara_get_trip_participants',
              params: {'p_trip_id': tripId},
            )
            as List<dynamic>;
    return [
      for (final row in rows) tripMemberFromRow(row as Map<String, dynamic>),
    ];
  });

  /// One trip with its participants. Call when opening the overview.
  Future<TripModel> loadTrip(String tripId) async {
    final trip = await _loadPersonalTrip(tripId);
    if (trip == null) {
      _forget(tripId);
      throw const TripException('This trip is no longer available.');
    }
    return trip;
  }

  /// Group members can view general trip details before joining. Keep those
  /// rows out of the personal trips cache.
  Future<({TripModel trip, bool groupOnly})> loadTripFromGroup(
    String tripId,
    String groupId,
  ) async {
    final personal = await _loadPersonalTrip(tripId, groupId: groupId);
    if (personal != null) return (trip: personal, groupOnly: false);

    return _run(() async {
      final row = await _db
          .from('trips')
          .select('*,groups!inner(name,archived_at)')
          .eq('id', tripId)
          .eq('group_id', groupId)
          .isFilter('groups.archived_at', null)
          .maybeSingle();
      if (row == null) {
        throw const TripException('This trip is no longer available.');
      }
      return (
        trip: tripFromRow({
          ...row,
          'group_name': (row['groups'] as Map)['name'],
        }),
        groupOnly: true,
      );
    });
  }

  Future<TripModel?> _loadPersonalTrip(String tripId, {String? groupId}) async {
    await _syncStatuses();
    final rows = await fetchTrips(tripId: tripId, groupId: groupId);
    if (rows.isEmpty) return null;
    final trip = _keepDetails(
      rows.first,
    ).copyWith(members: await participants(tripId));
    final exists = getTripById(tripId) != null;
    tripsNotifier.value = exists
        ? [for (final t in tripsNotifier.value) t.id == tripId ? trip : t]
        : [trip, ...tripsNotifier.value];
    return trip;
  }

  /// After a successful write: a failed reload must not look like a failed write.
  Future<void> _reload(String tripId) async {
    try {
      await loadTrip(tripId);
    } catch (e) {
      debugPrint('Trip reload failed: $e');
    }
  }

  void _forget(String tripId) {
    tripsNotifier.value = tripsNotifier.value
        .where((t) => t.id != tripId)
        .toList();
  }

  // ---- Create, edit, cancel, delete ----------------------------------------

  Future<TripCreateResult> createTrip({
    required String groupId,
    required String name,
    required DateTime startDay,
    required DateTime endDay,
    String? description,
    String? destination,
    double? destinationLatitude,
    double? destinationLongitude,
    String? meetingPlace,
    String? meetingAddress,
    double? meetingLatitude,
    double? meetingLongitude,
    double? budgetPerPerson,
    List<String> inviteeIds = const [],
  }) async {
    final tripId = await _run(() async {
      return await _db.rpc(
            'anotara_create_trip',
            params: {
              'p_group_id': groupId,
              'p_name': name,
              'p_description': description,
              'p_starts_at': tripStartInstant(startDay),
              'p_ends_at': tripEndInstant(endDay),
              'p_destination_name': destination,
              'p_destination_latitude': destinationLatitude,
              'p_destination_longitude': destinationLongitude,
              'p_meeting_location_name': meetingPlace,
              'p_meeting_location_address': meetingAddress,
              'p_meeting_latitude': meetingLatitude,
              'p_meeting_longitude': meetingLongitude,
              'p_budget_per_person': budgetPerPerson,
            },
          )
          as String;
    });

    // The trip now exists. An invite problem is reported, not thrown.
    var failures = <TripInviteFailure>[];
    if (inviteeIds.isNotEmpty) {
      try {
        failures = await invite(tripId, inviteeIds);
      } on TripException catch (e) {
        failures = [
          for (final id in inviteeIds) TripInviteFailure(id, e.message),
        ];
      }
    }
    await _reload(tripId);
    return TripCreateResult(tripId, failures);
  }

  /// The SQL function replaces every editable field, so anything not passed here
  /// is sent back unchanged from the cached trip.
  Future<void> updateTripDetails({
    required String tripId,
    required String name,
    required DateTime startDay,
    required DateTime endDay,
    required String destination,
    required String meetingPlace,
    required String description,
    double? destinationLatitude,
    double? destinationLongitude,
  }) async {
    final old = getTripById(tripId) ?? await loadTrip(tripId);
    final samePlace = destination.trim() == old.destination.trim();
    final sameMeeting = meetingPlace.trim() == old.meetingPlace.trim();
    await _run(() async {
      await _db.rpc(
        'anotara_update_trip',
        params: {
          'p_trip_id': tripId,
          'p_name': name,
          'p_description': description,
          'p_starts_at': tripStartInstant(startDay),
          'p_ends_at': tripEndInstant(endDay),
          'p_destination_name': destination,
          'p_destination_latitude':
              destinationLatitude ??
              (samePlace ? old.destinationLatitude : null),
          'p_destination_longitude':
              destinationLongitude ??
              (samePlace ? old.destinationLongitude : null),
          'p_meeting_location_name': meetingPlace,
          'p_meeting_location_address': sameMeeting ? old.meetingAddress : null,
          'p_meeting_latitude': sameMeeting ? old.meetingLatitude : null,
          'p_meeting_longitude': sameMeeting ? old.meetingLongitude : null,
          'p_budget_per_person': old.budgetPerPerson,
        },
      );
    });
    await _reload(tripId);
  }

  /// The trip stays, with status cancelled, so its history is kept.
  Future<void> cancelTrip(String tripId, {String? reason}) async {
    final trimmed = reason?.trim();
    await _run(() async {
      await _db.rpc(
        'anotara_change_trip_status',
        params: {
          'p_trip_id': tripId,
          'p_new_status': 'cancelled',
          'p_cancellation_reason': (trimmed == null || trimmed.isEmpty)
              ? null
              : trimmed,
        },
      );
    });
    await _reload(tripId);
  }

  /// Permanent. The server refuses ongoing/completed trips and trips with expenses.
  Future<void> deleteTrip(String tripId) async {
    await _run(() async {
      await _db.rpc('anotara_delete_trip', params: {'p_trip_id': tripId});
    });
    _forget(tripId);
  }

  // ---- Participants, invitations, RSVP --------------------------------------

  /// Group members who can still be invited. Rows: user_id, username,
  /// first_name, last_name, avatar_url.
  Future<List<TripMemberModel>> invitableMembers(String tripId) => _run(
    () async {
      final rows =
          await _db.rpc(
                'anotara_trip_invitable_members',
                params: {'p_trip_id': tripId},
              )
              as List<dynamic>;
      return [
        for (final row in rows) tripMemberFromRow(row as Map<String, dynamic>),
      ];
    },
  );

  /// Returns only the people who could not be invited.
  Future<List<TripInviteFailure>> invite(
    String tripId,
    List<String> userIds,
  ) async {
    final results = await _run(() async {
      return await _db.rpc(
            'anotara_invite_trip_participants',
            params: {'p_trip_id': tripId, 'p_user_ids': userIds},
          )
          as List<dynamic>;
    });
    await _reload(tripId);
    return inviteFailures(
      results,
    ).map((f) => TripInviteFailure(f.$1, f.$2)).toList();
  }

  Future<void> removeParticipant(String tripId, String userId) async {
    await _run(() async {
      await _db.rpc(
        'anotara_remove_trip_participant',
        params: {'p_trip_id': tripId, 'p_user_id': userId},
      );
    });
    await _reload(tripId);
  }

  Future<void> leaveTrip(String tripId) async {
    await _run(() async {
      await _db.rpc('anotara_leave_trip', params: {'p_trip_id': tripId});
    });
    _forget(tripId);
  }

  /// The Going / Not Going buttons on the trip overview.
  Future<void> setRsvp(String tripId, {required bool going}) async {
    await _run(() async {
      await _db.rpc(
        'anotara_set_trip_rsvp',
        params: {
          'p_trip_id': tripId,
          'p_response': going ? 'going' : 'not_going',
        },
      );
    });
    await _reload(tripId);
  }

  Future<List<Map<String, dynamic>>> myInvitations() => _run(() async {
    final rows = await _db.rpc('anotara_my_trip_invitations') as List<dynamic>;
    return [
      for (final row in rows.cast<Map<String, dynamic>>())
        {
          ...row,
          'inviter_avatar_url': _inviterAvatarUrl(row['inviter_avatar_url']),
        },
    ];
  });

  String? _inviterAvatarUrl(Object? value) {
    final path = (value as String?)?.trim();
    if (path == null || path.isEmpty) return null;
    if (Uri.tryParse(path)?.hasScheme == true) return path;
    return _db.storage
        .from('profile-avatars')
        .getPublicUrl(path.replaceFirst(RegExp(r'^/+'), ''));
  }

  /// Returns accepted | declined | expired | cancelled.
  Future<String> respondToInvitation(
    String tripId, {
    required bool accept,
  }) async {
    final result = await _run(() async {
      return await _db.rpc(
            'anotara_respond_trip_invitation',
            params: {'p_trip_id': tripId, 'p_accept': accept},
          )
          as String;
    });
    await _reload(tripId);
    return result;
  }

  /// "X accepted your invitation" rows for the Activity tab.
  Future<List<Map<String, dynamic>>> responseNotifications() => _run(() async {
    final rows = await _db
        .from('notifications')
        .select('id, title, body, read_at, created_at, trip_id')
        .eq('type', 'trip_invitation_response')
        .order('created_at', ascending: false)
        .limit(50);
    return List<Map<String, dynamic>>.from(rows);
  });

  Future<void> markNotificationRead(String id) => _run(() async {
    await _db.rpc(
      'anotara_mark_notifications_read',
      params: {
        'p_ids': [id],
      },
    );
  });

  static DateTime _dateAndTime(DateTime date, String value) {
    final match = RegExp(
      r'^\s*(\d{1,2}):(\d{2})\s*([aApP][mM])\s*$',
    ).firstMatch(value);
    if (match == null) throw const FormatException('Invalid itinerary time');
    var hour = int.parse(match.group(1)!);
    final minute = int.parse(match.group(2)!);
    if (hour < 1 || hour > 12 || minute > 59) {
      throw const FormatException('Invalid itinerary time');
    }
    hour = (hour % 12) + (match.group(3)!.toLowerCase() == 'pm' ? 12 : 0);
    return DateTime(date.year, date.month, date.day, hour, minute);
  }

  ItineraryEntry _rpcEntry(
    ItineraryItemModel item,
    DateTime date, {
    String? id,
  }) {
    final start = _dateAndTime(date, item.startTime);
    final end = _dateAndTime(date, item.endTime);
    if (end.isBefore(start)) {
      throw ArgumentError('End time precedes start time');
    }
    return ItineraryEntry(
      id: id,
      title: item.title,
      startsAt: start,
      endsAt: end,
      locationName: item.placeName,
      address: item.location,
      description: item.notes,
      category: item.category,
      latitude: item.latitude,
      longitude: item.longitude,
      estimatedCost: item.estimatedCost,
      sortOrder: item.sortOrder,
    );
  }

  /// Loads persisted entries without inventing dates for unscheduled records.
  /// Returns the number of records not represented by the supplied trip days.
  Future<int> loadItinerary(String tripId, List<DateTime> tripDays) async {
    if (_localOnly) return 0;
    final backend = _itinerary;
    final userId = backend.client.auth.currentUser?.id;
    _syncAccount(userId);
    final rows = await backend.list(tripId);
    if (backend.client.auth.currentUser?.id != userId) {
      throw StateError('Account changed while loading');
    }
    var skipped = 0;
    final items = <ItineraryItemModel>[];
    for (final row in rows) {
      final start = row.startsAt?.toLocal();
      final end = row.endsAt?.toLocal();
      if (start == null || end == null || row.id == null) {
        skipped++;
        continue;
      }
      final day = tripDays.indexWhere(
        (d) =>
            d.year == start.year &&
            d.month == start.month &&
            d.day == start.day,
      );
      if (day < 0 ||
          end.year != start.year ||
          end.month != start.month ||
          end.day != start.day) {
        skipped++;
        continue;
      }
      String time(DateTime value) =>
          '${value.hour % 12 == 0 ? 12 : value.hour % 12}:${value.minute.toString().padLeft(2, '0')} ${value.hour < 12 ? 'AM' : 'PM'}';
      items.add(
        ItineraryItemModel(
          id: row.id!,
          tripId: tripId,
          category: row.category ?? '',
          placeName: row.locationName ?? '',
          location: row.address ?? '',
          title: row.title,
          startTime: time(start),
          endTime: time(end),
          notes: row.description ?? '',
          dayNumber: day + 1,
          latitude: row.latitude,
          longitude: row.longitude,
          estimatedCost: row.estimatedCost,
          sortOrder: row.sortOrder,
        ),
      );
    }
    _loadedItineraries.add(tripId);
    manualItineraryItemsNotifier.value = [
      for (final item in manualItineraryItemsNotifier.value)
        if (item.tripId != tripId) item,
      ...items,
    ];
    return skipped;
  }

  /// Saves via the database RPC before changing local state.
  Future<ItineraryItemModel> saveManualItineraryItem({
    String? tripId,
    required String category,
    required String placeName,
    required String location,
    required String title,
    required String startTime,
    required String endTime,
    String notes = '',
    int dayNumber = 1,
    double? latitude,
    double? longitude,
    double? rating,
    DateTime? date,
  }) async {
    final draft = ItineraryItemModel(
      id: '',
      tripId: tripId,
      category: category,
      placeName: placeName,
      location: location,
      title: title,
      startTime: startTime,
      endTime: endTime,
      notes: notes,
      dayNumber: dayNumber,
      latitude: latitude,
      longitude: longitude,
      rating: rating,
    );
    final String id;
    if (_localOnly) {
      id = 'item-${DateTime.now().microsecondsSinceEpoch}';
    } else {
      if (tripId == null || tripId.isEmpty || date == null) {
        throw StateError('A saved trip and itinerary date are required');
      }
      final backend = _itinerary;
      final userId = backend.client.auth.currentUser?.id;
      _syncAccount(userId);
      id = await backend.create(tripId, _rpcEntry(draft, date));
      _requireSameAccount(backend, userId);
    }
    final item = ItineraryItemModel(
      id: id,
      tripId: tripId,
      category: category,
      placeName: placeName,
      location: location,
      title: title,
      startTime: startTime,
      endTime: endTime,
      notes: notes,
      dayNumber: dayNumber,
      latitude: latitude,
      longitude: longitude,
      rating: rating,
    );

    manualItineraryItemsNotifier.value = [
      item,
      ...manualItineraryItemsNotifier.value,
    ];

    return item;
  }

  /// Saves several itinerary items at once (e.g. accepted AI suggestions) to
  /// `itinerary_items` and appends them to the local state list.
  ///
  /// Like [saveManualItineraryItem], items are kept locally even if the
  /// Supabase insert fails.
  Future<List<ItineraryItemModel>> saveItineraryItems(
    List<ItineraryItemModel> items,
  ) async {
    if (items.isEmpty) return items;

    manualItineraryItemsNotifier.value = [
      ...items,
      ...manualItineraryItemsNotifier.value,
    ];

    try {
      final client = Supabase.instance.client;
      await client
          .from('itinerary_items')
          .insert(items.map((item) => item.toSupabaseMap()).toList());
    } catch (e) {
      debugPrint(
        'Supabase itinerary_items batch insert fallback (local saved): $e',
      );
    }
    return items;
  }

  /// Includes entries bundled with the trip and entries added later.
  List<ItineraryItemModel> itineraryItemsForTrip(String? tripId) {
    final trip = tripId == null ? null : getTripById(tripId);
    return {
      for (final item
          in _loadedItineraries.contains(tripId)
              ? const <ItineraryItemModel>[]
              : trip?.itineraryItems ?? const <ItineraryItemModel>[])
        item.id: item.tripId == tripId ? item : item.copyWith(tripId: tripId),
      for (final item in manualItineraryItemsNotifier.value)
        if (item.tripId == tripId) item.id: item,
    }.values.toList();
  }

  /// Replaces an existing itinerary item (matched by id) locally and in
  /// `itinerary_items`. Kept locally even if the Supabase update fails.
  Future<ItineraryItemModel> updateItineraryItem(
    ItineraryItemModel item, {
    DateTime? date,
  }) async {
    if (!_localOnly) {
      if (date == null) throw StateError('An itinerary date is required');
      final backend = _itinerary;
      final userId = backend.client.auth.currentUser?.id;
      _syncAccount(userId);
      await backend.update(_rpcEntry(item, date, id: item.id));
      _requireSameAccount(backend, userId);
    }
    tripsNotifier.value = [
      for (final trip in tripsNotifier.value)
        if (trip.id == item.tripId &&
            trip.itineraryItems.any((entry) => entry.id == item.id))
          trip.copyWith(
            itineraryItems: [
              for (final entry in trip.itineraryItems)
                entry.id == item.id ? item : entry,
            ],
          )
        else
          trip,
    ];
    manualItineraryItemsNotifier.value = [
      for (final existing in manualItineraryItemsNotifier.value)
        existing.id == item.id ? item : existing,
    ];

    return item;
  }

  /// Removes itinerary items by id locally and from `itinerary_items`.
  Future<void> deleteItineraryItems(Iterable<String> ids) async {
    final toDelete = ids.toSet();
    if (toDelete.isEmpty) return;
    for (final id in toDelete) {
      if (!_localOnly) {
        final backend = _itinerary;
        final userId = backend.client.auth.currentUser?.id;
        _syncAccount(userId);
        await backend.delete(id);
        _requireSameAccount(backend, userId);
      }
      tripsNotifier.value = [
        for (final trip in tripsNotifier.value)
          if (trip.itineraryItems.any((entry) => entry.id == id))
            trip.copyWith(
              itineraryItems: [
                for (final entry in trip.itineraryItems)
                  if (entry.id != id) entry,
              ],
            )
          else
            trip,
      ];
      manualItineraryItemsNotifier.value = manualItineraryItemsNotifier.value
          .where((i) => i.id != id)
          .toList();
    }
  }
}
