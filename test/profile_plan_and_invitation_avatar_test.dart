import 'package:anotara/components/invitation_hero_avatar.dart';
import 'package:anotara/components/atoms/app_skeleton.dart';
import 'package:anotara/features/groups/presentation/widgets/data/group_mappers.dart';
import 'package:anotara/features/profile/presentation/widgets/profile_widgets.dart';
import 'package:anotara/features/trips/data/trip_mappers.dart';
import 'package:anotara/models/subscription_usage.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  testWidgets('plan loading skeleton is replaced by account details', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ManageSubscriptionCard(
            loading: true,
            onManageSubscription: () {},
          ),
        ),
      ),
    );
    expect(find.byType(AppSkeleton), findsOneWidget);
    expect(find.byType(AppSkeletonBox), findsWidgets);
    expect(find.text('Loading...'), findsNothing);
    expect(find.text('Loading plan details'), findsNothing);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ManageSubscriptionCard(
            usage: SubscriptionUsage.fromMap({'plan_id': 'free'}),
            onManageSubscription: () {},
          ),
        ),
      ),
    );
    expect(find.byType(AppSkeleton), findsNothing);
    expect(find.text('Free'), findsOneWidget);
    expect(find.text('Manage Plan'), findsOneWidget);
  });

  testWidgets('plan card shows free and paid account details', (tester) async {
    Future<void> showPlan(Map<String, dynamic> data) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ManageSubscriptionCard(
              usage: SubscriptionUsage.fromMap(data),
              onManageSubscription: () {},
            ),
          ),
        ),
      );
    }

    await showPlan({'plan_id': 'free', 'plan_name': 'Free'});
    expect(find.text('Free'), findsOneWidget);
    expect(find.text('No expiry'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsNothing);

    final end = DateTime.now().add(const Duration(days: 20));
    await showPlan({
      'plan_id': 'plus',
      'plan_name': 'Plus',
      'period_start': end.subtract(const Duration(days: 30)).toIso8601String(),
      'period_end': end.toIso8601String(),
    });
    expect(find.text('Plus'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(find.text('No expiry'), findsNothing);
  });

  test('both invitation mappers retain inviter photo URLs', () {
    final group = groupInvitationFromRow({
      'invitation_id': 'i',
      'group_name': 'Group',
      'created_at': DateTime.now().toIso8601String(),
      'inviter_avatar_url': 'https://example.com/group.png',
    });
    final trip = tripInvitationFromRow({
      'trip_id': 't',
      'trip_name': 'Trip',
      'group_name': 'Group',
      'inviter_avatar_url': 'https://example.com/trip.png',
    });
    expect(group.inviterAvatarUrl, 'https://example.com/group.png');
    expect(trip.inviterAvatarUrl, 'https://example.com/trip.png');
  });

  testWidgets('missing inviter photo shows a white user icon', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: InvitationHeroAvatar(badgeIcon: Icons.mail)),
      ),
    );
    final icon = tester.widget<Icon>(find.byIcon(Icons.person));
    expect(icon.color, Colors.white);
  });
}
