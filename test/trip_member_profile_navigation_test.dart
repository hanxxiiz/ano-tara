import 'package:anotara/features/profile/presentation/screens/member_profile_screen.dart';
import 'package:anotara/models/trip_participant.dart';
import 'package:anotara/screens/view_trip_members_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('tapping a trip member opens their profile', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: ViewTripMembersScreen(
          initialParticipants: [
            TripParticipant(
              id: 'member-id',
              name: 'Alex',
              username: 'alex',
              status: TripResponseStatus.going,
            ),
          ],
        ),
      ),
    );
    await tester.tap(find.text('Alex'));
    await tester.pumpAndSettle();
    final profile = tester.widget<MemberProfileScreen>(
      find.byType(MemberProfileScreen),
    );
    expect(profile.member.id, 'member-id');
    expect(profile.member.handle, '@alex');
  });
}
