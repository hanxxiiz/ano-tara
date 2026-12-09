import 'package:iconsax/iconsax.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../../../models/notification_models.dart';
import 'trip_repository.dart';

// Trips are whole calendar days in Asia/Manila (the database default).
// Manila is UTC+8 all year, so a fixed offset is enough.
const _manila = Duration(hours: 8);

bool _timeZonesReady = false;

DateTime? tripStartOfDayInstant(Object? value, String? zoneName) {
  if (value == null) return null;
  if (!_timeZonesReady) {
    tzdata.initializeTimeZones();
    _timeZonesReady = true;
  }
  try {
    final zone = tz.getLocation(zoneName ?? 'Asia/Manila');
    final wall = tz.TZDateTime.from(DateTime.parse(value as String), zone);
    return tz.TZDateTime(zone, wall.year, wall.month, wall.day).toUtc();
  } catch (_) {
    return null;
  }
}

const _months = [
  'January', 'February', 'March', 'April', 'May', 'June', 'July', //
  'August', 'September', 'October', 'November', 'December',
];
const _weekdays = [
  'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', //
  'Saturday', 'Sunday',
];

/// 00:00 Manila time on the picked day, as an ISO instant.
String tripStartInstant(DateTime day) => DateTime.utc(
  day.year,
  day.month,
  day.day,
).subtract(_manila).toIso8601String();

/// 23:59 Manila time on the picked day.
String tripEndInstant(DateTime day) => DateTime.utc(
  day.year,
  day.month,
  day.day,
  23,
  59,
).subtract(_manila).toIso8601String();

/// The Manila calendar day of a database timestamp (date part only).
DateTime? tripDay(Object? value) {
  final parsed = value is String ? DateTime.tryParse(value) : null;
  if (parsed == null) return null;
  final wall = parsed.toUtc().add(_manila);
  return DateTime(wall.year, wall.month, wall.day);
}

String shortDay(DateTime d) =>
    '${_months[d.month - 1].substring(0, 3)} ${d.day}';
String longDay(DateTime d) => '${_months[d.month - 1]} ${d.day}';
String weekdayDay(DateTime d) => '${_weekdays[d.weekday - 1]}, ${longDay(d)}';

/// Every calendar day from [start] to [end], inclusive (capped at 60).
List<DateTime> daysBetween(DateTime? start, DateTime? end) {
  if (start == null || end == null) return const [];
  final days = <DateTime>[];
  for (var i = 0; i < 60; i++) {
    final d = DateTime(start.year, start.month, start.day + i);
    if (d.isAfter(end)) break;
    days.add(d);
  }
  return days;
}

double? _toDouble(Object? v) => (v as num?)?.toDouble();

String _fullName(Object? first, Object? last, Object? username) {
  final name = '${first ?? ''} ${last ?? ''}'.trim();
  if (name.isNotEmpty) return name;
  return (username as String?) ?? 'Member';
}

/// A row from anotara_my_trips.
TripModel tripFromRow(Map<String, dynamic> row) {
  final start = tripDay(row['starts_at']);
  final end = tripDay(row['ends_at']);
  final days = daysBetween(start, end);
  final status = TripStatus.values.byName(row['status'] as String);

  var currentDay = 1;
  if (status == TripStatus.completed && days.isNotEmpty) {
    currentDay = days.length;
  } else if (status == TripStatus.ongoing && start != null) {
    final now = tripDay(DateTime.now().toUtc().toIso8601String())!;
    final passed = now.difference(start).inDays + 1;
    currentDay = passed.clamp(1, days.isEmpty ? 1 : days.length);
  }

  return TripModel(
    id: row['id'] as String,
    groupId: row['group_id'] as String,
    groupName: (row['group_name'] as String?) ?? '',
    name: row['name'] as String,
    destination: (row['destination_name'] as String?) ?? '',
    startDate: start == null ? '' : shortDay(start),
    endDate: end == null ? '' : shortDay(end),
    fullDateRange: start == null || end == null
        ? 'Dates TBD'
        : '${longDay(start)} - ${longDay(end)}',
    sortDate: start,
    startsAt: start,
    countdownStartAt: tripStartOfDayInstant(
      row['starts_at'],
      row['timezone_name'] as String?,
    ),
    endsAt: end,
    meetingPlace: (row['meeting_location_name'] as String?) ?? '',
    meetingAddress: (row['meeting_location_address'] as String?) ?? '',
    description: (row['description'] as String?) ?? '',
    isAiGenerated: false,
    status: status,
    cancellationReason: row['cancellation_reason'] as String?,
    cancelledAt: tripDay(row['cancelled_at']),
    isOrganizer: row['is_organizer'] == true,
    myResponse: row['my_response'] as String?,
    goingCount: (row['going_count'] as num?)?.toInt() ?? 0,
    participantCount: (row['participant_count'] as num?)?.toInt() ?? 0,
    createdById: (row['created_by'] as String?) ?? '',
    budgetPerPerson: _toDouble(row['budget_per_person']),
    destinationLatitude: _toDouble(row['destination_latitude']),
    destinationLongitude: _toDouble(row['destination_longitude']),
    meetingLatitude: _toDouble(row['meeting_latitude']),
    meetingLongitude: _toDouble(row['meeting_longitude']),
    currentDay: currentDay,
    days: [
      for (final (i, d) in days.indexed)
        TripDaySchedule(dayNumber: i + 1, dateLabel: shortDay(d)),
    ],
    members: const [],
    itineraryItems: const [],
  );
}

/// A row from anotara_get_trip_participants or anotara_trip_invitable_members.
TripMemberModel tripMemberFromRow(Map<String, dynamic> row) => TripMemberModel(
  userId: row['user_id'] as String,
  name: _fullName(row['first_name'], row['last_name'], row['username']),
  username: (row['username'] as String?) ?? '',
  avatarUrl: row['avatar_url'] as String?,
  role: row['is_organizer'] == true ? 'Organizer' : 'Member',
  response: (row['response'] as String?) ?? 'pending',
  isTripCreator: row['is_trip_creator'] == true,
);

/// (userId, reason) for everyone anotara_invite_trip_participants did not add.
List<(String, String)> inviteFailures(List<dynamic> results) => [
  for (final raw in results.cast<Map<String, dynamic>>())
    if (raw['result'] == 'membership_review_required')
      (raw['user_id'] as String, 'Left or was removed from this trip before.')
    else if (raw['result'] == 'error')
      (
        raw['user_id'] as String,
        (raw['message'] as String?) ?? 'Could not be invited.',
      ),
];

String timeAgo(Object? value) {
  if (value == null) return '';
  final diff = DateTime.now().difference(DateTime.parse(value as String));
  if (diff.inMinutes < 1) return 'Just now';
  if (diff.inMinutes < 60) return '${diff.inMinutes} min ago';
  if (diff.inHours < 24) return '${diff.inHours} h ago';
  return '${diff.inDays} d ago';
}

/// A row from anotara_my_trip_invitations. The invitation id is the trip id.
InvitationItem tripInvitationFromRow(Map<String, dynamic> row) {
  final start = tripDay(row['starts_at']);
  final end = tripDay(row['ends_at']);
  final inviter = _fullName(
    row['inviter_first_name'],
    row['inviter_last_name'],
    row['inviter_username'],
  );
  final budget = _toDouble(row['budget_per_person']);
  return InvitationItem(
    id: row['trip_id'] as String,
    title: row['trip_name'] as String,
    inviterName: inviter,
    inviterAvatarUrl: row['inviter_avatar_url'] as String?,
    inviterHandle: '@${row['inviter_username'] ?? ''}',
    organizerName: _fullName(
      row['organizer_first_name'],
      row['organizer_last_name'],
      row['organizer_username'],
    ),
    timestamp: timeAgo(row['invited_at']),
    type: InvitationType.trip,
    status: switch (row['my_response']) {
      'going' => InvitationStatus.accepted,
      'not_going' => InvitationStatus.declined,
      _ => InvitationStatus.pending,
    },
    summary: 'Join ${row['group_name']} for this trip.',
    location: row['destination_name'] as String?,
    dateRange: start == null || end == null
        ? null
        : '${longDay(start)} - ${longDay(end)}',
    groupName: '${row['group_name']} (${row['going_count']} going)',
    estimatedBudget: budget == null
        ? null
        : '₱${budget.toStringAsFixed(0)} / person',
  );
}

/// A trip_invitation_response row for the Activity tab.
ActivityNotificationItem tripResponseNotificationFromRow(
  Map<String, dynamic> row,
) => ActivityNotificationItem(
  id: row['id'] as String,
  title: row['title'] as String,
  description: row['body'] as String,
  timestamp: timeAgo(row['created_at']),
  icon: Iconsax.calendar5,
  isUnread: row['read_at'] == null,
  category: ActivityCategory.tripUpdates,
  createdAt: DateTime.parse(row['created_at'] as String).toLocal(),
  relatedType: InvitationType.trip,
  relatedId: row['trip_id'] as String?,
);
