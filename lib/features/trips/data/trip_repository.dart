import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../itinerary/data/manual_itinerary_repository.dart';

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

  const TripMemberModel({
    required this.name,
    required this.role,
    this.availabilityDays = const ['Mon', 'Tue'],
  });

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

  Map<String, dynamic> toSupabaseMap({required String tripId}) {
    return {
      'trip_id': tripId,
      'member_name': name,
      'role': role,
      'availability': availabilityDays.join(','),
    };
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
  }) : fullDateRange = fullDateRange ?? '$startDate - $endDate',
       sortDate = sortDate ?? const _DefaultDateTime();

  String get dateRangeLabel {
    if (startDate.trim().isEmpty && endDate.trim().isEmpty) {
      return 'Nov 13 - Nov 15';
    }
    if (endDate.trim().isEmpty) return startDate.trim();
    if (startDate.trim().isEmpty) return endDate.trim();
    return '${startDate.trim()} - ${endDate.trim()}';
  }

  String get groupGoingLabel {
    if (members.isEmpty) return groupName;
    return '$groupName (${members.length} going)';
  }

  int get totalDays => days.isNotEmpty ? days.length : 3;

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

/// Repository handling Trips persistence and reactive state across
/// Trips List, Trip Overview, and Plan a Trip flows.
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

  final ValueNotifier<List<TripModel>> tripsNotifier =
      ValueNotifier<List<TripModel>>(_initialTrips);

  final ValueNotifier<List<ItineraryItemModel>> manualItineraryItemsNotifier =
      ValueNotifier<List<ItineraryItemModel>>([]);

  static final List<TripModel> _initialTrips = [
    TripModel(
      id: 'seed-trip-1',
      groupName: 'The Group',
      name: 'Bantayan Trip',
      destination: 'Bantayan, Philippines',
      startDate: 'Nov 13',
      endDate: 'Nov 15',
      fullDateRange: 'November 13 - November 15',
      sortDate: DateTime(2026, 11, 13),
      meetingPlace: 'North Bus Terminal',
      description:
          'Island hopping, beach dinners and as many sunsets as we can fit in.',
      isAiGenerated: true,
      status: TripStatus.ongoing,
      isOrganizer: true,
      currentDay: 3,
      days: const [
        TripDaySchedule(dayNumber: 1, dateLabel: 'Nov 13'),
        TripDaySchedule(dayNumber: 2, dateLabel: 'Nov 14'),
        TripDaySchedule(dayNumber: 3, dateLabel: 'Nov 15'),
      ],
      members: const [
        TripMemberModel(name: 'Maya Reyes', role: 'Organizer'),
        TripMemberModel(name: 'Miguel Ramos', role: 'Member'),
        TripMemberModel(name: 'Marco Rivera', role: 'Member'),
        TripMemberModel(name: 'Mina Roque', role: 'Member'),
        TripMemberModel(name: 'Carla Santos', role: 'Member'),
        TripMemberModel(name: 'Sarah Jenkins', role: 'Member'),
        TripMemberModel(name: 'Mark Lim', role: 'Member'),
      ],
      itineraryItems: const [
        ItineraryItemModel(
          id: 'it-1',
          tripId: 'seed-trip-1',
          category: 'Activity',
          placeName: 'Santa Fe, Bantayan',
          location: 'Santa Fe, Bantayan',
          title: 'Island Hopping',
          startTime: '9:00 AM',
          endTime: '10:00 AM',
          dayNumber: 3,
        ),
        ItineraryItemModel(
          id: 'it-2',
          tripId: 'seed-trip-1',
          category: 'Check-in',
          placeName: 'Kota Beach Resort',
          location: 'Kota Beach Resort',
          title: 'Check in at Kota Resort',
          startTime: '10:00 AM',
          endTime: '12:00 PM',
          dayNumber: 3,
        ),
        ItineraryItemModel(
          id: 'it-3',
          tripId: 'seed-trip-1',
          category: 'Travel',
          placeName: 'Hagnaya Port',
          location: 'Hagnaya Port, Cebu',
          title: 'Ferry to Santa Fe',
          startTime: '7:00 AM',
          endTime: '8:30 AM',
          dayNumber: 1,
        ),
        ItineraryItemModel(
          id: 'it-4',
          tripId: 'seed-trip-1',
          category: 'Food',
          placeName: 'MJ Square',
          location: 'Santa Fe, Bantayan',
          title: 'Seafood Dinner at MJ Square',
          startTime: '6:30 PM',
          endTime: '8:30 PM',
          dayNumber: 1,
        ),
        ItineraryItemModel(
          id: 'it-5',
          tripId: 'seed-trip-1',
          category: 'Activity',
          placeName: 'Virgin Island',
          location: 'Virgin Island, Bantayan',
          title: 'Snorkeling & Cliff Jump',
          startTime: '10:00 AM',
          endTime: '2:00 PM',
          dayNumber: 2,
        ),
        ItineraryItemModel(
          id: 'it-6',
          tripId: 'seed-trip-1',
          category: 'Sightseeing',
          placeName: 'Ogtong Cave',
          location: 'Santa Fe, Bantayan',
          title: 'Ogtong Cave & Sunset Walk',
          startTime: '3:30 PM',
          endTime: '5:30 PM',
          dayNumber: 2,
        ),
      ],
    ),
    TripModel(
      id: 'seed-trip-2',
      groupName: 'Twice',
      name: 'Siargao Surf Trip',
      destination: 'Siargao, Philippines',
      startDate: 'Oct 10',
      endDate: 'Oct 12',
      fullDateRange: 'October 10 - October 12',
      sortDate: DateTime(2026, 10, 10),
      meetingPlace: 'Mactan Airport Terminal 1',
      description:
          'Cloud 9 surf sessions, Sugba Lagoon paddleboarding, and sunset bonfires.',
      isAiGenerated: false,
      status: TripStatus.completed,
      isOrganizer: true,
      currentDay: 3,
      days: const [
        TripDaySchedule(dayNumber: 1, dateLabel: 'Oct 10'),
        TripDaySchedule(dayNumber: 2, dateLabel: 'Oct 11'),
        TripDaySchedule(dayNumber: 3, dateLabel: 'Oct 12'),
      ],
      members: const [
        TripMemberModel(name: 'Maya Reyes', role: 'Organizer'),
        TripMemberModel(name: 'Louielyn Abella', role: 'Member'),
        TripMemberModel(name: 'Ellle Bernante', role: 'Member'),
        TripMemberModel(name: 'Carla Santos', role: 'Member'),
        TripMemberModel(name: 'Sarah Jenkins', role: 'Member'),
        TripMemberModel(name: 'Mark Lim', role: 'Member'),
      ],
      itineraryItems: const [
        ItineraryItemModel(
          id: 'it-s1',
          tripId: 'seed-trip-2',
          category: 'Activity',
          placeName: 'Cloud 9 Boardwalk',
          location: 'General Luna, Siargao',
          title: 'Morning Surf Lesson',
          startTime: '7:00 AM',
          endTime: '9:30 AM',
          dayNumber: 3,
        ),
        ItineraryItemModel(
          id: 'it-s2',
          tripId: 'seed-trip-2',
          category: 'Food',
          placeName: 'Shaka Cafe',
          location: 'Tourism Road, Siargao',
          title: 'Smoothie Bowls at Shaka',
          startTime: '10:00 AM',
          endTime: '11:30 AM',
          dayNumber: 3,
        ),
      ],
    ),
    TripModel(
      id: 'seed-trip-3',
      groupName: 'Blackpink',
      name: 'Baguio Pine Retreat',
      destination: 'Baguio, Philippines',
      startDate: 'Sep 04',
      endDate: 'Sep 06',
      fullDateRange: 'September 4 - September 6',
      sortDate: DateTime(2026, 9, 4),
      meetingPlace: 'Victory Liner Cubao',
      description:
          'Cool mountain air, pine forest cafes, night market food crawl, and Camp John Hay.',
      isAiGenerated: false,
      status: TripStatus.cancelled,
      isOrganizer: true,
      currentDay: 1,
      days: const [
        TripDaySchedule(dayNumber: 1, dateLabel: 'Sep 04'),
        TripDaySchedule(dayNumber: 2, dateLabel: 'Sep 05'),
        TripDaySchedule(dayNumber: 3, dateLabel: 'Sep 06'),
      ],
      members: const [
        TripMemberModel(name: 'Maya Reyes', role: 'Organizer'),
        TripMemberModel(name: 'Miguel Ramos', role: 'Member'),
        TripMemberModel(name: 'Marco Rivera', role: 'Member'),
        TripMemberModel(name: 'Carla Santos', role: 'Member'),
        TripMemberModel(name: 'Sarah Jenkins', role: 'Member'),
        TripMemberModel(name: 'Mark Lim', role: 'Member'),
      ],
      itineraryItems: const [
        ItineraryItemModel(
          id: 'it-b1',
          tripId: 'seed-trip-3',
          category: 'Check-in',
          placeName: 'The Manor',
          location: 'Camp John Hay, Baguio',
          title: 'Check in at The Manor',
          startTime: '2:00 PM',
          endTime: '3:00 PM',
          dayNumber: 1,
        ),
      ],
    ),
    TripModel(
      id: 'seed-trip-4',
      groupName: 'The Group',
      name: 'El Nido Escape',
      destination: 'El Nido, Palawan',
      startDate: 'Dec 18',
      endDate: 'Dec 20',
      fullDateRange: 'December 18 - December 20',
      sortDate: DateTime(2026, 12, 18),
      meetingPlace: 'Lio Airport Terminal',
      description:
          'Big Lagoon kayaking, hidden beaches, and sunset cocktails by Corong-Corong.',
      isAiGenerated: true,
      status: TripStatus.upcoming,
      isOrganizer: true,
      currentDay: 1,
      days: const [
        TripDaySchedule(dayNumber: 1, dateLabel: 'Dec 18'),
        TripDaySchedule(dayNumber: 2, dateLabel: 'Dec 19'),
        TripDaySchedule(dayNumber: 3, dateLabel: 'Dec 20'),
      ],
      members: const [
        TripMemberModel(name: 'Maya Reyes', role: 'Organizer'),
        TripMemberModel(name: 'Miguel Ramos', role: 'Member'),
        TripMemberModel(name: 'Marco Rivera', role: 'Member'),
        TripMemberModel(name: 'Mina Roque', role: 'Member'),
        TripMemberModel(name: 'Carla Santos', role: 'Member'),
      ],
      itineraryItems: const [
        ItineraryItemModel(
          id: 'it-e1',
          tripId: 'seed-trip-4',
          category: 'Activity',
          placeName: 'Big Lagoon',
          location: 'Miniloc Island, El Nido',
          title: 'Tour A Lagoon Hopping',
          startTime: '8:30 AM',
          endTime: '12:00 PM',
          dayNumber: 1,
        ),
        ItineraryItemModel(
          id: 'it-e2',
          tripId: 'seed-trip-4',
          category: 'Check-in',
          placeName: 'Piece Lio Resort',
          location: 'Lio Tourism Estate',
          title: 'Check in at Piece Lio',
          startTime: '2:00 PM',
          endTime: '3:30 PM',
          dayNumber: 1,
        ),
      ],
    ),
  ];

  TripModel? getTripById(String tripId) {
    for (final trip in tripsNotifier.value) {
      if (trip.id == tripId) return trip;
    }
    return null;
  }

  /// Loads the current user's actual trip memberships. Existing sample trips
  /// are never used as a fallback for a signed-in user's failed request.
  Future<int> loadPersistedTrips() async {
    if (_localOnly) return 0;
    SupabaseClient client;
    try {
      client = _itineraryBackend?.client ?? Supabase.instance.client;
    } catch (_) {
      return 0; // Screen previews and widget tests have no initialized client.
    }
    final user = client.auth.currentUser;
    final request = ++_tripLoadGeneration;
    _syncAccount(user?.id);
    if (user == null) return 0;
    final userId = user.id;
    tripsNotifier.value = [];
    final memberships = await client
        .from('trip_members')
        .select('trip_id')
        .eq('user_id', userId)
        .eq('membership_status', 'active');
    final tripIds = memberships.map((row) => row['trip_id'] as String).toList();
    if (tripIds.isEmpty) return 0;
    final groups = await client
        .from('group_members')
        .select('group_id,role')
        .eq('user_id', userId)
        .eq('status', 'active');
    final roles = {
      for (final row in groups)
        row['group_id'] as String: row['role'] as String,
    };
    final rows = await client
        .from('trips')
        .select(
          'id,group_id,name,description,status,starts_at,ends_at,destination_name,meeting_location_name,groups(name)',
        )
        .inFilter('id', tripIds)
        .order('starts_at');
    if (client.auth.currentUser?.id != userId || request != _tripLoadGeneration) {
      return 0;
    }
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    String label(DateTime date) =>
        '${months[date.month - 1]} ${date.day}, ${date.year}';
    var skipped = 0;
    final trips = <TripModel>[];
    for (final row in rows) {
      final start = DateTime.tryParse(
        row['starts_at'] as String? ?? '',
      )?.toLocal();
      final end = DateTime.tryParse(row['ends_at'] as String? ?? '')?.toLocal();
      final status = TripStatus.values
          .where((value) => value.name == row['status'])
          .firstOrNull;
      if (start == null || status == null) {
        skipped++;
        continue;
      }
      final endDate = end ?? start;
      final count =
          DateTime.utc(endDate.year, endDate.month, endDate.day)
              .difference(DateTime.utc(start.year, start.month, start.day))
              .inDays +
          1;
      if (count < 1 || count > 366) {
        skipped++;
        continue;
      }
      final group = row['groups'] as Map<String, dynamic>?;
      trips.add(
        TripModel(
          id: row['id'] as String,
          groupName: group?['name'] as String? ?? 'Group',
          name: row['name'] as String,
          destination: row['destination_name'] as String? ?? '',
          startDate: label(start),
          endDate: label(endDate),
          sortDate: start,
          meetingPlace: row['meeting_location_name'] as String? ?? '',
          description: row['description'] as String? ?? '',
          isAiGenerated: false,
          status: status,
          isOrganizer: roles[row['group_id']] == 'organizer',
          currentDay:
              (DateTime.utc(
                            DateTime.now().year,
                            DateTime.now().month,
                            DateTime.now().day,
                          )
                          .difference(
                            DateTime.utc(start.year, start.month, start.day),
                          )
                          .inDays +
                      1)
                  .clamp(1, count),
          days: [
            for (var i = 0; i < count; i++)
              TripDaySchedule(
                dayNumber: i + 1,
                dateLabel: label(
                  DateTime(start.year, start.month, start.day + i),
                ),
              ),
          ],
          members: const [],
          itineraryItems: const [],
        ),
      );
    }
    tripsNotifier.value = trips;
    return skipped;
  }

  List<TripModel> tripsForGroup(String groupName) {
    final all = tripsNotifier.value;
    final matching = all
        .where(
          (t) =>
              t.groupName.toLowerCase() == groupName.toLowerCase() ||
              groupName.toLowerCase() == 'trip to bantayan' ||
              groupName.toLowerCase() == 'the group',
        )
        .toList();
    return matching.isNotEmpty ? matching : all;
  }

  /// Updates an existing trip (Edit Trip action).
  final Map<String, Map<String, TripMemberModel>> _knownTripMembers = {};

  /// Includes previously selected members so they can be added back.
  List<TripMemberModel> knownTripMembers(TripModel trip) => [
    ...?_knownTripMembers[trip.id]?.values,
    ...trip.members,
  ];

  Future<void> updateTrip(TripModel updated) async {
    final previous = getTripById(updated.id);
    if (previous != null) {
      final known = _knownTripMembers.putIfAbsent(updated.id, () => {});
      for (final member in previous.members) {
        known[member.name.trim().toLowerCase()] = member;
      }
    }
    tripsNotifier.value = tripsNotifier.value
        .map((t) => t.id == updated.id ? updated : t)
        .toList();

    try {
      final client = Supabase.instance.client;
      await client
          .from('trips')
          .update({
            'name': updated.name,
            'destination': updated.destination,
            'start_date': updated.startDate,
            'end_date': updated.endDate,
            'meeting_place': updated.meetingPlace,
            'description': updated.description,
            'status': updated.status.name,
          })
          .eq('id', updated.id);
    } catch (e) {
      debugPrint('Supabase trips update fallback (updated locally): $e');
    }
  }

  /// Cancels a trip and keeps it in history with `TripStatus.cancelled`.
  Future<void> cancelTrip(String tripId, {String? reason}) async {
    final trimmedReason = reason?.trim();
    tripsNotifier.value = tripsNotifier.value
        .map(
          (t) => t.id == tripId
              ? t.copyWith(
                  status: TripStatus.cancelled,
                  cancellationReason:
                      (trimmedReason != null && trimmedReason.isNotEmpty)
                      ? trimmedReason
                      : t.cancellationReason,
                )
              : t,
        )
        .toList();

    try {
      final client = Supabase.instance.client;
      await client
          .from('trips')
          .update({
            'status': TripStatus.cancelled.name,
            if (trimmedReason != null && trimmedReason.isNotEmpty)
              'cancellation_reason': trimmedReason,
          })
          .eq('id', tripId);
    } catch (e) {
      debugPrint('Supabase trips cancel fallback (cancelled locally): $e');
    }
  }

  /// Permanently deletes a trip from the repository.
  Future<void> deleteTrip(String tripId) async {
    _knownTripMembers.remove(tripId);
    tripsNotifier.value = tripsNotifier.value
        .where((t) => t.id != tripId)
        .toList();

    try {
      final client = Supabase.instance.client;
      await client.from('trips').delete().eq('id', tripId);
    } catch (e) {
      debugPrint('Supabase trips delete fallback (deleted locally): $e');
    }
  }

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

  /// Saves a newly planned trip to `trips`, its selected members to `trip_members`,
  /// and its itinerary items to `itinerary_items`.
  Future<TripModel> saveTrip({
    required String groupName,
    required String name,
    required String destination,
    required String startDate,
    required String endDate,
    required String meetingPlace,
    required String description,
    required bool isAiGenerated,
    required List<TripMemberModel> members,
    required List<ItineraryItemModel> itineraryItems,
  }) async {
    final resolvedName = name.trim().isNotEmpty ? name.trim() : 'Bantayan Trip';
    final resolvedDestination = destination.trim().isNotEmpty
        ? destination.trim()
        : 'Bantayan, Philippines';
    final resolvedStart = startDate.trim().isNotEmpty
        ? startDate.trim()
        : 'Nov 13';
    final resolvedEnd = endDate.trim().isNotEmpty ? endDate.trim() : 'Nov 15';
    final resolvedMeeting = meetingPlace.trim().isNotEmpty
        ? meetingPlace.trim()
        : 'North Bus Terminal';

    String tripId = 'trip-${DateTime.now().millisecondsSinceEpoch}';

    try {
      final client = Supabase.instance.client;
      final insertedTrip = await client
          .from('trips')
          .insert({
            'group_name': groupName,
            'name': resolvedName,
            'destination': resolvedDestination,
            'start_date': resolvedStart,
            'end_date': resolvedEnd,
            'meeting_place': resolvedMeeting,
            'description': description.trim(),
            'planning_mode': isAiGenerated ? 'ai' : 'manual',
          })
          .select('id')
          .maybeSingle();

      if (insertedTrip != null && insertedTrip['id'] != null) {
        tripId = insertedTrip['id'].toString();
      }

      if (members.isNotEmpty) {
        await client
            .from('trip_members')
            .insert(
              members.map((m) => m.toSupabaseMap(tripId: tripId)).toList(),
            );
      }

      if (itineraryItems.isNotEmpty) {
        await client
            .from('itinerary_items')
            .insert(
              itineraryItems
                  .map((item) => item.toSupabaseMap(overrideTripId: tripId))
                  .toList(),
            );
      }
    } catch (e) {
      debugPrint(
        'Supabase trips/trip_members/itinerary_items sync notice (stored locally): $e',
      );
    }

    final newTrip = TripModel(
      id: tripId,
      groupName: groupName,
      name: resolvedName,
      destination: resolvedDestination,
      startDate: resolvedStart,
      endDate: resolvedEnd,
      fullDateRange: '$resolvedStart - $resolvedEnd',
      sortDate: DateTime.now(),
      meetingPlace: resolvedMeeting,
      description: description.trim(),
      isAiGenerated: isAiGenerated,
      status: TripStatus.upcoming,
      isOrganizer: true,
      currentDay: 1,
      days: [
        TripDaySchedule(dayNumber: 1, dateLabel: resolvedStart),
        TripDaySchedule(dayNumber: 2, dateLabel: resolvedEnd),
      ],
      members: members,
      itineraryItems: itineraryItems,
    );

    tripsNotifier.value = [newTrip, ...tripsNotifier.value];
    return newTrip;
  }

  /// Updates an existing trip's essentials in `trips` and the local list.
  /// Kept locally even if the Supabase update fails.
  Future<void> updateTripDetails({
    required String tripId,
    required String name,
    required String destination,
    required String startDate,
    required String endDate,
    required String meetingPlace,
    required String description,
    List<TripMemberModel>? members,
  }) async {
    tripsNotifier.value = [
      for (final t in tripsNotifier.value)
        t.id == tripId
            ? TripModel(
                id: t.id,
                groupName: t.groupName,
                name: name,
                destination: destination,
                startDate: startDate,
                endDate: endDate,
                meetingPlace: meetingPlace,
                description: description,
                isAiGenerated: t.isAiGenerated,
                members: members ?? t.members,
                itineraryItems: t.itineraryItems,
              )
            : t,
    ];

    try {
      final client = Supabase.instance.client;
      await client
          .from('trips')
          .update({
            'name': name,
            'destination': destination,
            'start_date': startDate,
            'end_date': endDate,
            'meeting_place': meetingPlace,
            'description': description,
          })
          .eq('id', tripId);
    } catch (e) {
      debugPrint('Supabase trips update fallback (local saved): $e');
    }
  }
}
