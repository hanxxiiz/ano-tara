// lib/features/groups/data/group_mappers.dart  (v2, replace the whole file)
// If your files are not in lib/features/groups/data/, change the two model
// imports below so they reach lib/models/ (count the folders up to lib/).

import 'package:iconsax/iconsax.dart';
import 'package:anotara/models/group_models.dart';
import 'package:anotara/models/notification_models.dart';
import '../../../../trips/data/trip_mappers.dart' show shortDay, tripDay;
import '../../../../trips/data/trip_repository.dart' as trips;
import 'group_repository.dart';

Map<String, dynamic>? _map(dynamic value) =>
    value == null ? null : Map<String, dynamic>.from(value as Map);

DateTime _date(dynamic value) => value is String
    ? (DateTime.tryParse(value)?.toLocal() ?? DateTime.now())
    : DateTime.now();

GroupRole _role(String? value) =>
    value == 'organizer' ? GroupRole.organizer : GroupRole.member;

/// "First Last" from a profile-shaped map, falling back to the username.
String _personName(Map<String, dynamic>? p, {String fallback = 'Member'}) {
  final first = (p?['first_name'] as String?)?.trim() ?? '';
  final last = (p?['last_name'] as String?)?.trim() ?? '';
  final full = '$first $last'.trim();
  if (full.isNotEmpty) return full;
  final username = p?['username'] as String?;
  return (username != null && username.isNotEmpty) ? username : fallback;
}

String _handle(Map<String, dynamic>? p) {
  final username = p?['username'] as String?;
  return (username == null || username.isEmpty) ? '' : '@$username';
}

String _ago(DateTime t) {
  final d = DateTime.now().difference(t);
  if (d.inMinutes < 1) return 'Just now';
  if (d.inMinutes < 60) return '${d.inMinutes} minutes ago';
  if (d.inHours < 24) return '${d.inHours} hours ago';
  return '${d.inDays} days ago';
}

/// One row from GroupRepository.members(): {user_id, role, status, joined_at, profile}.
GroupMember groupMemberFromRow(
  Map<String, dynamic> row, {
  required String myUserId,
}) {
  final profile = _map(row['profile']);
  final userId = row['user_id'] as String;
  return GroupMember(
    id: userId, // the real user id: used for remove-member
    name: _personName(profile),
    handle: _handle(profile),
    avatarUrl: profile?['avatar_url'] as String?,
    addedAt: _date(row['joined_at']),
    status: MemberStatus.joined,
    isCurrentUser: userId == myUserId,
  );
}

/// From GroupRepository.loadGroup().
/// Availability is loaded separately for the visible month.
GroupDetails groupDetailsFrom(GroupBundle bundle) {
  final g = bundle.group;
  final members = [
    for (final m in bundle.members)
      groupMemberFromRow(m, myUserId: bundle.myUserId),
  ];
  final namesById = {for (final member in members) member.id: member.name};
  return GroupDetails(
    id: g['id'] as String,
    name: g['name'] as String,
    description: (g['description'] as String?) ?? '',
    inviteCode: '', // the share-code sheet loads the real code on demand
    currentUserRole: _role(bundle.myRole),
    members: members,
    trips: [for (final row in bundle.trips) _groupTrip(row, namesById)],
    avatarUrl:
        (g['avatar_display_url'] as String?) ?? g['avatar_url'] as String?,
  );
}

TripStatus _tripStatus(Object? value) => switch (value) {
  'ongoing' || 'active' => TripStatus.ongoing,
  'completed' || 'archived' => TripStatus.completed,
  'cancelled' => TripStatus.cancelled,
  _ => TripStatus.upcoming,
};

GroupTrip _groupTrip(Map<String, dynamic> row, Map<String, String> namesById) {
  final start =
      tripDay(row['starts_at']) ?? tripDay(row['created_at']) ?? DateTime.now();
  return GroupTrip(
    id: row['id'] as String,
    title: row['name'] as String,
    location: row['destination_name'] as String? ?? '',
    startDate: start,
    endDate: tripDay(row['ends_at']) ?? start,
    status: _tripStatus(row['status']),
    description: row['description'] as String? ?? '',
    meetingPlace: row['meeting_location_name'] as String? ?? '',
    memberNames: [
      for (final member in row['trip_members'] as List? ?? const [])
        if (member['membership_status'] == 'active' &&
            namesById[member['user_id']] != null)
          namesById[member['user_id']]!,
    ],
  );
}

/// Adapts a group trip to the same card data used by the Trips list.
trips.TripModel tripListItemFromGroup(GroupTrip trip, GroupDetails group) =>
    trips.TripModel(
      id: trip.id,
      groupId: group.id,
      groupName: group.name,
      name: trip.title,
      destination: trip.location,
      startDate: shortDay(trip.startDate),
      endDate: shortDay(trip.endDate),
      startsAt: trip.startDate,
      endsAt: trip.endDate,
      sortDate: trip.startDate,
      status: switch (trip.status) {
        TripStatus.upcoming => trips.TripStatus.upcoming,
        TripStatus.ongoing => trips.TripStatus.ongoing,
        TripStatus.completed => trips.TripStatus.completed,
        TripStatus.cancelled => trips.TripStatus.cancelled,
      },
      meetingPlace: trip.meetingPlace,
      description: trip.description,
      isAiGenerated: false,
      isOrganizer: group.isOrganizer,
      members: [
        for (final name in trip.memberNames)
          trips.TripMemberModel(
            name: name,
            role: 'Member',
            availabilityDays: const [],
          ),
      ],
      itineraryItems: const [],
    );

/// One row from GroupRepository.myGroupsDetailed().
GroupSummary groupSummaryFromRow(Map<String, dynamic> row) {
  final g = _map(row['groups'])!;
  final memberRows = [
    for (final m in (row['member_rows'] as List? ?? const [])) _map(m)!,
  ];
  final trips =
      row['trip_rows'] as List? ??
      (row['latest_trip'] == null ? const [] : [row['latest_trip']]);
  final statuses = trips.map((trip) => _tripStatus(trip['status'])).toSet();
  final organizerRow = memberRows
      .where((m) => m['role'] == 'organizer')
      .firstOrNull;
  return GroupSummary(
    id: g['id'] as String,
    name: g['name'] as String,
    organizerName: organizerRow == null
        ? ''
        : _personName(_map(organizerRow['profile']), fallback: ''),
    role: _role(row['role'] as String?),
    memberNames: [for (final m in memberRows) _personName(_map(m['profile']))],
    memberAvatarUrls: [
      for (final m in memberRows) _map(m['profile'])?['avatar_url'] as String?,
    ],
    latestTripTitle: trips.isEmpty ? null : trips.first['name'] as String,
    activity: statuses.contains(TripStatus.ongoing)
        ? GroupActivity.activeTrip
        : statuses.contains(TripStatus.upcoming)
        ? GroupActivity.upcomingTrip
        : GroupActivity.noActiveTrip,
    createdAt: _date(g['created_at']),
    avatarUrl:
        (row['avatar_display_url'] as String?) ?? g['avatar_url'] as String?,
  );
}

/// One row from anotara_find_invitable_user (flat columns).
UserProfile userProfileFromRow(Map<String, dynamic> row) => UserProfile(
  id: row['user_id'] as String,
  name: _personName(row),
  handle: _handle(row),
);

/// One row from anotara_my_pending_invitations.
InvitationItem groupInvitationFromRow(Map<String, dynamic> r) {
  final username = r['inviter_username'] as String?;
  final inviter = (r['inviter_name'] as String?) ?? username ?? 'Someone';
  return InvitationItem(
    id: r['invitation_id'] as String,
    title: r['group_name'] as String,
    inviterName: inviter,
    inviterAvatarUrl: r['inviter_avatar_url'] as String?,
    inviterHandle: username == null ? '' : '@$username',
    organizerName: inviter,
    timestamp: _ago(DateTime.parse(r['created_at'] as String)),
    type: InvitationType.group,
    status: InvitationStatus.pending,
    summary: '$inviter invited you to join this group.',
    memberCount: (r['member_count'] as num?)?.toInt() ?? 0,
    plannedTripsCount: 0,
    memberNames: const [],
  );
}

/// One row from GroupRepository.myGroupResponseNotifications():
/// "X accepted / declined your invitation".
ActivityNotificationItem groupResponseNotificationFromRow(
  Map<String, dynamic> r,
) {
  final status = (_map(r['data'])?['status'] as String?) ?? '';
  final created = _date(r['created_at']);
  // Uses a "group" category if your ActivityCategory has one; otherwise falls
  // back to tripUpdates so the item still appears under the default filter.
  final category = ActivityCategory.values.firstWhere(
    (c) => c.name.toLowerCase().contains('group'),
    orElse: () => ActivityCategory.tripUpdates,
  );
  return ActivityNotificationItem(
    id: r['id'] as String,
    title: (r['title'] as String?) ?? 'Invitation update',
    description: (r['body'] as String?) ?? '',
    timestamp: _ago(created),
    icon: status == 'accepted' ? Iconsax.tick_circle : Iconsax.close_circle,
    isUnread: r['read_at'] == null,
    category: category,
    createdAt: created,
    relatedType: InvitationType.group,
    relatedId: r['group_id'] as String?,
  );
}
