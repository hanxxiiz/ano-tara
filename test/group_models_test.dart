import 'package:flutter_test/flutter_test.dart';

import 'package:anotara/models/group_models.dart';

void main() {
  test('current user is represented in created groups', () {
    final group = GroupDetails.create(name: 'Weekend Trip');

    expect(group.currentUser, GroupMember.me);
    expect(group.currentUser?.isCurrentUser, isTrue);
  });

  test('copyWith preserves trips and withTrip adds or replaces a trip', () {
    final group = GroupDetails.sample('Weekend Trip');
    final existing = group.trips.first;
    final edited = existing.copyWith(title: 'Updated trip');
    final added = GroupTrip(
      id: 'new-trip',
      title: 'New trip',
      location: existing.location,
      startDate: existing.startDate,
      endDate: existing.endDate,
      status: existing.status,
    );

    expect(group.copyWith(name: 'Renamed').trips, group.trips);
    expect(group.withTrip(edited).trips.first.title, 'Updated trip');
    expect(group.withTrip(added).trips, hasLength(group.trips.length + 1));
  });

  test('freeDaysFor counts available calendar days inclusively', () {
    final member = GroupMember.me;
    final group = GroupDetails(
      id: 'group',
      name: 'Weekend Trip',
      inviteCode: 'TRIP5',
      availability: {
        member.id: {DateTime(2026, 11, 2), DateTime(2026, 11, 4)},
      },
    );

    expect(
      group.freeDaysFor(
        member,
        DateTime(2026, 11, 2, 9),
        DateTime(2026, 11, 4, 18),
      ),
      2,
    );
    expect(
      group.freeDaysFor(member, DateTime(2026, 11, 5), DateTime(2026, 11, 4)),
      0,
    );
  });
}
