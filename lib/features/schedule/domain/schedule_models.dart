import '../../trips/data/trip_repository.dart';

/// User's schedule membership state for a trip shown in My Schedule.
enum ScheduleTripStatus { going, pending }

/// Strips the time-of-day component so schedule comparisons work on calendar days.
DateTime scheduleDateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

const List<String> _shortMonths = [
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

const List<String> _fullMonths = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

const List<String> _shortWeekdays = [
  'Mon',
  'Tue',
  'Wed',
  'Thu',
  'Fri',
  'Sat',
  'Sun',
];

const List<String> _fullWeekdays = [
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
];

String shortMonthUpper(int month) => _shortMonths[month - 1].toUpperCase();

String fullMonthYear(DateTime date) =>
    '${_fullMonths[date.month - 1]} ${date.year}';

String shortWeekdayDate(DateTime date) =>
    '${_shortWeekdays[date.weekday - 1]}, ${_shortMonths[date.month - 1]} ${date.day}';

String fullWeekdayUpper(DateTime date) =>
    _fullWeekdays[date.weekday - 1].toUpperCase();

String formatScheduleDateRange(DateTime start, DateTime end) {
  final s = scheduleDateOnly(start);
  final e = scheduleDateOnly(end);
  final startMonth = _shortMonths[s.month - 1];
  final endMonth = _shortMonths[e.month - 1];
  if (s.year == e.year && s.month == e.month) {
    if (s.day == e.day) return '$startMonth ${s.day}';
    return '$startMonth ${s.day} \u2013 ${e.day}';
  }
  return '$startMonth ${s.day} \u2013 $endMonth ${e.day}';
}

/// Inclusive calendar-day span `[start, end]`.
class ScheduleDateRange {
  const ScheduleDateRange({required this.start, required this.end});

  final DateTime start;
  final DateTime end;

  int get dayCount =>
      scheduleDateOnly(end).difference(scheduleDateOnly(start)).inDays + 1;

  String get formatted => formatScheduleDateRange(start, end);

  @override
  bool operator ==(Object other) =>
      other is ScheduleDateRange &&
      scheduleDateOnly(other.start) == scheduleDateOnly(start) &&
      scheduleDateOnly(other.end) == scheduleDateOnly(end);

  @override
  int get hashCode =>
      Object.hash(scheduleDateOnly(start), scheduleDateOnly(end));
}

/// One trip or pending trip invitation represented on the user's personal calendar.
class ScheduleTrip {
  ScheduleTrip({
    required this.id,
    required this.name,
    required this.groupId,
    required this.groupName,
    required this.destination,
    required DateTime startsAt,
    required DateTime endsAt,
    required this.status,
    required this.tripStatus,
    this.organizerName,
    this.inviterName,
    this.goingCount = 0,
    this.participantCount = 0,
  }) : startsAt = scheduleDateOnly(startsAt),
       endsAt = scheduleDateOnly(endsAt).isBefore(scheduleDateOnly(startsAt))
           ? scheduleDateOnly(startsAt)
           : scheduleDateOnly(endsAt);

  final String id;
  final String name;
  final String groupId;
  final String groupName;
  final String destination;
  final DateTime startsAt;
  final DateTime endsAt;
  final ScheduleTripStatus status;
  final TripStatus tripStatus;
  final String? organizerName;
  final String? inviterName;
  final int goingCount;
  final int participantCount;

  bool get isGoing => status == ScheduleTripStatus.going;
  bool get isPending => status == ScheduleTripStatus.pending;
  bool get isActive =>
      tripStatus == TripStatus.upcoming || tripStatus == TripStatus.ongoing;

  int get durationDays => endsAt.difference(startsAt).inDays + 1;

  String get dateRangeLabel => formatScheduleDateRange(startsAt, endsAt);

  String get inviterFirstName {
    final raw = (inviterName ?? organizerName ?? '').trim();
    if (raw.isEmpty) return '';
    return raw.split(RegExp(r'\s+')).first;
  }

  bool coversDay(DateTime day) {
    final target = scheduleDateOnly(day);
    return !target.isBefore(startsAt) && !target.isAfter(endsAt);
  }

  /// Inclusive date overlap between this trip and [other], or null if disjoint.
  ScheduleDateRange? overlapWith(ScheduleTrip other) {
    final overlapStart = startsAt.isAfter(other.startsAt)
        ? startsAt
        : other.startsAt;
    final overlapEnd = endsAt.isBefore(other.endsAt) ? endsAt : other.endsAt;
    if (overlapStart.isAfter(overlapEnd)) return null;
    return ScheduleDateRange(start: overlapStart, end: overlapEnd);
  }
}

/// Pairwise conflict between one pending trip invite and one accepted going trip.
class ScheduleConflict {
  const ScheduleConflict({
    required this.pendingTrip,
    required this.goingTrip,
    required this.overlap,
  });

  final ScheduleTrip pendingTrip;
  final ScheduleTrip goingTrip;
  final ScheduleDateRange overlap;
}

/// Aggregated schedule view with overlap detection and day-level helpers.
class ScheduleSummary {
  ScheduleSummary({List<ScheduleTrip> trips = const []})
    : trips = List.unmodifiable(
        [...trips.where((t) => t.tripStatus != TripStatus.cancelled)]..sort((
          a,
          b,
        ) {
          final byStart = a.startsAt.compareTo(b.startsAt);
          if (byStart != 0) return byStart;
          if (a.status != b.status) {
            return a.isGoing ? -1 : 1;
          }
          return a.name.toLowerCase().compareTo(b.name.toLowerCase());
        }),
      );

  final List<ScheduleTrip> trips;

  List<ScheduleTrip> get goingTrips =>
      trips.where((t) => t.isGoing).toList(growable: false);

  List<ScheduleTrip> get activeGoingTrips =>
      trips.where((t) => t.isGoing && t.isActive).toList(growable: false);

  List<ScheduleTrip> get pendingInvites =>
      trips.where((t) => t.isPending && t.isActive).toList(growable: false);

  int get goingCount => goingTrips.length;
  int get pendingCount => pendingInvites.length;

  /// All overlaps between [pendingTripId] and accepted active going trips.
  List<ScheduleConflict> conflictsForPending(String pendingTripId) {
    final pending = pendingInvites.cast<ScheduleTrip?>().firstWhere(
      (t) => t?.id == pendingTripId,
      orElse: () => null,
    );
    if (pending == null) return const [];

    final conflicts = <ScheduleConflict>[];
    for (final going in activeGoingTrips) {
      if (going.id == pending.id) continue;
      final overlap = pending.overlapWith(going);
      if (overlap != null) {
        conflicts.add(
          ScheduleConflict(
            pendingTrip: pending,
            goingTrip: going,
            overlap: overlap,
          ),
        );
      }
    }
    conflicts.sort((a, b) => a.overlap.start.compareTo(b.overlap.start));
    return conflicts;
  }

  /// Accepted active going trips that overlap with an already-accepted going trip.
  List<ScheduleTrip> overlappingGoingTripsFor(String goingTripId) {
    final target = activeGoingTrips.cast<ScheduleTrip?>().firstWhere(
      (t) => t?.id == goingTripId,
      orElse: () => null,
    );
    if (target == null) return const [];
    return [
      for (final other in activeGoingTrips)
        if (other.id != target.id && target.overlapWith(other) != null) other,
    ];
  }

  bool isClashing(String pendingTripId) =>
      conflictsForPending(pendingTripId).isNotEmpty;

  List<ScheduleTrip> get clashingInvites =>
      pendingInvites.where((t) => isClashing(t.id)).toList(growable: false);

  List<ScheduleTrip> get fittingInvites =>
      pendingInvites.where((t) => !isClashing(t.id)).toList(growable: false);

  int get clashingInviteCount => clashingInvites.length;
  int get fittingInviteCount => fittingInvites.length;

  /// Trips covering [day], going trips first, then pending invites.
  List<ScheduleTrip> tripsOnDay(
    DateTime day, {
    bool includeGoing = true,
    bool includePending = true,
  }) {
    final going = includeGoing
        ? goingTrips.where((t) => t.coversDay(day))
        : const Iterable<ScheduleTrip>.empty();
    final pending = includePending
        ? pendingInvites.where((t) => t.coversDay(day))
        : const Iterable<ScheduleTrip>.empty();
    return [...going, ...pending];
  }

  bool hasGoingOnDay(DateTime day) => goingTrips.any((t) => t.coversDay(day));

  bool hasPendingOnDay(DateTime day) =>
      pendingInvites.any((t) => t.coversDay(day));

  int pendingCountOnDay(DateTime day) =>
      pendingInvites.where((t) => t.coversDay(day)).length;

  /// True when at least one active going trip and at least one pending invite
  /// both cover [day] (or two active going trips double-book [day]).
  bool hasClashOnDay(DateTime day) {
    final activeGoingCount = activeGoingTrips
        .where((t) => t.coversDay(day))
        .length;
    if (activeGoingCount >= 2) return true;
    if (activeGoingCount == 0) return false;
    return pendingInvites.any((t) => t.coversDay(day));
  }

  /// Active upcoming/ongoing going and pending trips ending on or after [today].
  List<ScheduleTrip> comingUpTrips(DateTime today) {
    final todayOnly = scheduleDateOnly(today);
    return trips
        .where((t) => t.isActive && !t.endsAt.isBefore(todayOnly))
        .toList(growable: false);
  }

  ScheduleTrip? findById(String tripId) {
    for (final trip in trips) {
      if (trip.id == tripId) return trip;
    }
    return null;
  }
}
