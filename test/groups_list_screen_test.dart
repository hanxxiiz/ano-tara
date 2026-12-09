import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iconsax/iconsax.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:anotara/app_routes.dart';
import 'package:anotara/components/organisms/app_bottom_navigation.dart';
import 'package:anotara/components/organisms/group_list_card.dart';
import 'package:anotara/components/molecules/app_empty_state.dart';
import 'package:anotara/features/profile/presentation/screens/profile_screen.dart';
import 'package:anotara/features/trips/presentation/screens/create_trip_screen.dart';
import 'package:anotara/models/group_models.dart';
import 'package:anotara/screens/groups/create_group_screen.dart';
import 'package:anotara/screens/groups/group_details_screen.dart';
import 'package:anotara/screens/groups/groups_list_screen.dart';
import 'package:anotara/features/group_chat/presentation/screens/messages_list_screen.dart';
import 'package:anotara/theme/app_theme.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://example.test',
      publishableKey: 'test-key',
      authOptions: const FlutterAuthClientOptions(
        authFlowType: AuthFlowType.implicit,
        autoRefreshToken: false,
        detectSessionInUri: false,
      ),
      httpClient: MockClient(
        (request) async => http.Response(
          '[]',
          200,
          request: request,
          headers: {'content-type': 'application/json'},
        ),
      ),
    );
  });
  tearDownAll(() => Supabase.instance.dispose());

  final navigationSources = <String, Widget>{
    'Groups': const GroupsListScreen(),
    'Group details': GroupDetailsScreen(
      group: GroupDetails.sample('The Group'),
    ),
    'Messages': const MessagesListScreen(initialLoadingDuration: Duration.zero),
    'Profile': const ProfileScreen(),
  };
  const destinations = {
    'Trips': AppRoutes.trips,
    'Groups': AppRoutes.groups,
    'Profile': AppRoutes.profile,
  };

  Finder navItem(Finder item) =>
      find.descendant(of: find.byType(AppBottomNavigation), matching: item);

  for (final entry in navigationSources.entries) {
    testWidgets('Navbar routes from ${entry.key}', (tester) async {
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navigator,
          theme: buildAppTheme(),
          home: const Scaffold(body: Text('Home destination')),
          routes: {
            for (final route in destinations.entries)
              route.value: (_) => Scaffold(
                appBar: AppBar(),
                body: Text('${route.key} destination'),
              ),
            AppRoutes.createTrip: (_) =>
                const GroupsListScreen(selectGroupForTrip: true),
          },
        ),
      );
      navigator.currentState!.push(
        MaterialPageRoute<void>(builder: (_) => entry.value),
      );
      await tester.pumpAndSettle();

      for (final label in destinations.keys) {
        await tester.tap(navItem(find.text(label)));
        await tester.pumpAndSettle();
        expect(find.text('$label destination'), findsOneWidget);
        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(find.byWidget(entry.value), findsOneWidget);
      }

      await tester.tap(navItem(find.byIcon(Iconsax.add)));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('create-action-Plan a Trip')));
      await tester.pumpAndSettle();
      expect(find.text('Choose a group'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(navItem(find.text('Home')));
      await tester.pumpAndSettle();
      expect(find.text('Home destination'), findsOneWidget);
    });
  }

  testWidgets('create menu opens the group creation flow', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: const Scaffold(
          bottomNavigationBar: AppBottomNavigation(currentIndex: 0),
        ),
      ),
    );
    await tester.tap(find.byIcon(Iconsax.add));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Create Group'));
    await tester.pumpAndSettle();
    expect(find.byType(CreateGroupScreen), findsOneWidget);
  });

  testWidgets('group picker shows only organized groups and keeps search', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: GroupsListScreen(
          selectGroupForTrip: true,
          initialGroups: GroupSummary.sampleList(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Filter'), findsNothing);
    expect(find.text('Group 4'), findsOneWidget);
    expect(find.text('The Group'), findsOneWidget);
    expect(find.text('Twice'), findsNothing);
    expect(find.text('Blackpink'), findsNothing);

    await tester.enterText(find.byType(TextField), 'twice');
    await tester.pumpAndSettle();
    expect(find.text('No groups found'), findsOneWidget);
    expect(find.text('Try a different search.'), findsOneWidget);
    expect(find.text('Create Group'), findsNothing);

    await tester.enterText(find.byType(TextField), 'Group 4');
    await tester.pumpAndSettle();
    await tester.tap(find.byType(GroupListCard));
    await tester.pumpAndSettle();
    expect(find.byType(CreateTripScreen), findsOneWidget);
  });

  for (final groups in [
    <GroupSummary>[],
    GroupSummary.sampleList().where((g) => g.role == GroupRole.member).toList(),
  ]) {
    testWidgets(
      'group picker empty state offers group creation (${groups.length} member groups)',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: buildAppTheme(),
            home: GroupsListScreen(
              selectGroupForTrip: true,
              initialGroups: groups,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(AppEmptyState), findsOneWidget);
        expect(find.text('No groups to plan with yet'), findsOneWidget);
        expect(find.bySemanticsLabel('Filter'), findsNothing);
        await tester.tap(find.text('Create Group'));
        await tester.pumpAndSettle();
        expect(find.byType(CreateGroupScreen), findsOneWidget);
      },
    );
  }

  Future<void> pumpList(WidgetTester tester) async {
    tester.view.physicalSize = const Size(375, 812);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(theme: buildAppTheme(), home: const GroupsListScreen()),
    );
    await tester.pumpAndSettle();
  }

  List<String> cardNames(WidgetTester tester) => [
    for (final card in tester.widgetList<GroupListCard>(
      find.byType(GroupListCard),
    ))
      card.group.name,
  ];

  Future<void> tapVisible(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  group('GroupFilter', () {
    final groups = GroupSummary.sampleList();

    test('defaults to newest first', () {
      expect(const GroupFilter().isDefault, isTrue);
      expect(const GroupFilter().apply(groups).map((g) => g.name), [
        'Group 4',
        'Twice',
        'Blackpink',
        'The Group',
      ]);
    });

    test('filters by role, activity and search', () {
      expect(
        const GroupFilter(
          role: GroupRole.organizer,
        ).apply(groups).map((g) => g.name),
        ['Group 4', 'The Group'],
      );
      expect(
        const GroupFilter(
          activity: GroupActivity.upcomingTrip,
          sort: GroupSort.nameAz,
        ).apply(groups).map((g) => g.name),
        ['Blackpink', 'Twice'],
      );
      expect(
        const GroupFilter().apply(groups, query: 'BLACK').map((g) => g.name),
        ['Blackpink'],
      );
    });
  });

  testWidgets('lists groups and searches by name', (tester) async {
    await pumpList(tester);

    expect(cardNames(tester), ['Group 4', 'Twice', 'Blackpink', 'The Group']);
    expect(find.text('Next: Bantayan Trip'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'twi');
    await tester.pumpAndSettle();
    expect(cardNames(tester), ['Twice']);

    await tester.enterText(find.byType(TextField), 'zzz');
    await tester.pumpAndSettle();
    expect(find.text('No groups match your search or filters.'), findsOne);
  });

  testWidgets('Filter Groups sheet applies, resets and closes', (tester) async {
    await pumpList(tester);

    await tester.tap(find.bySemanticsLabel('Filter'));
    await tester.pumpAndSettle();
    expect(find.text('Filter Groups'), findsOneWidget);
    expect(find.text('Group Activity'), findsOneWidget);
    expect(find.text('Your Role'), findsOneWidget);

    // Choose the sheet's role option above the group cards behind it.
    await tapVisible(tester, find.text('Organizer').last);
    await tapVisible(tester, find.text('Group Name (A-Z)'));
    await tapVisible(tester, find.text('Apply Filters'));

    expect(find.text('Filter Groups'), findsNothing);
    expect(cardNames(tester), ['Group 4', 'The Group']);

    await tester.tap(find.bySemanticsLabel('Filter'));
    await tester.pumpAndSettle();
    await tapVisible(tester, find.text('Reset'));
    await tapVisible(tester, find.text('Apply Filters'));
    expect(cardNames(tester), ['Group 4', 'Twice', 'Blackpink', 'The Group']);
  });

  test('invite codes resolve case-insensitively', () {
    final match = GroupDetails.findByInviteCode(' trip5 ');
    expect(match?.group.name, 'Weekend Wanderers');
    expect(match?.group.isOrganizer, isFalse);
    expect(match?.organizerName, 'Bea Tan');
    expect(GroupDetails.findByInviteCode('ZZZZZ'), isNull);
  });

  Future<void> enterCode(WidgetTester tester, String code) async {
    await tester.tap(find.text('Join with Code'));
    await tester.pumpAndSettle();
    expect(find.text('Join a Group'), findsOneWidget);
    // The sheet's hidden code field is the last TextField on screen.
    await tester.enterText(find.byType(TextField).last, code);
    await tester.pump();
  }

  testWidgets('Join Group needs all five characters; Cancel closes', (
    tester,
  ) async {
    await pumpList(tester);
    await enterCode(tester, 'tr!p');

    // Lowercase is upper-cased and symbols are dropped.
    // Group cards also show initials, so only look inside the code sheet.
    Finder inSheet(String text) => find.descendant(
      of: find.byType(BottomSheet),
      matching: find.text(text),
    );
    expect(inSheet('T'), findsOneWidget);
    expect(inSheet('R'), findsOneWidget);
    expect(inSheet('P'), findsOneWidget);
    await tester.tap(find.text('Join Group'));
    await tester.pumpAndSettle();
    expect(find.text('Join a Group'), findsOneWidget);

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Join a Group'), findsNothing);
  });

  testWidgets('invalid code offers Try Again, then a valid code joins', (
    tester,
  ) async {
    await pumpList(tester);
    await enterCode(tester, 'ZZZZZ');
    await tester.tap(find.text('Join Group'));
    await tester.pumpAndSettle();

    expect(find.text('Invalid Invitation Code'), findsOneWidget);
    await tester.tap(find.text('Try Again'));
    await tester.pumpAndSettle();
    expect(find.text('Invalid Invitation Code'), findsNothing);
    expect(find.text('Join a Group'), findsOneWidget);

    await tester.enterText(find.byType(TextField).last, 'TRIP5');
    await tester.pump();
    await tester.tap(find.text('Join Group'));
    await tester.pumpAndSettle();

    expect(find.text('Successfully Joined!'), findsOneWidget);
    expect(find.textContaining("You've joined Weekend Wanderers!"), findsOne);

    await tester.tap(find.text('View Group'));
    await tester.pumpAndSettle();
    final details = tester.widget<GroupDetailsScreen>(
      find.byType(GroupDetailsScreen),
    );
    expect(details.group.name, 'Weekend Wanderers');
    expect(details.group.isOrganizer, isFalse);
  });

  testWidgets('Back to Groups stays on the list with the joined group', (
    tester,
  ) async {
    await pumpList(tester);
    await enterCode(tester, 'BORA8');
    await tester.tap(find.text('Join Group'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Back to Groups'));
    await tester.pumpAndSettle();

    expect(find.byType(GroupDetailsScreen), findsNothing);
    expect(cardNames(tester).first, 'Boracay Barkada');

    // Joining the same group again does not add a duplicate card.
    await enterCode(tester, 'BORA8');
    await tester.tap(find.text('Join Group'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Back to Groups'));
    await tester.pumpAndSettle();
    expect(
      cardNames(tester).where((n) => n == 'Boracay Barkada'),
      hasLength(1),
    );
  });

  testWidgets('Cancel on an invalid code goes back to the list', (
    tester,
  ) async {
    await pumpList(tester);
    await enterCode(tester, 'ZZZZZ');
    await tester.tap(find.text('Join Group'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    expect(find.text('Invalid Invitation Code'), findsNothing);
    expect(find.text('Join a Group'), findsNothing);
    expect(cardNames(tester), hasLength(4));
  });

  testWidgets('tapping a group card opens its details', (tester) async {
    await pumpList(tester);

    await tapVisible(tester, find.bySemanticsLabel('Blackpink'));
    expect(find.byType(GroupDetailsScreen), findsOneWidget);
    expect(find.text('Blackpink'), findsWidgets);
  });

  testWidgets('create group: name required, invite, review, success', (
    tester,
  ) async {
    await pumpList(tester);

    await tester.tap(find.text('Create Group'));
    await tester.pumpAndSettle();
    expect(find.byType(CreateGroupScreen), findsOneWidget);
    expect(find.text('Every adventure starts here!'), findsOneWidget);
    expect(find.text('1/3'), findsOneWidget);

    // Step 1: name is required, description is optional.
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(find.text('Group name is required'), findsOneWidget);
    expect(find.text('1/3'), findsOneWidget);

    await tester.enterText(find.byType(TextField).first, 'Weekend Wanderers');
    await tester.pumpAndSettle();
    expect(find.text('Group name is required'), findsNothing);
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();

    // Step 2: search results show on the screen, no modal.
    expect(find.text("Who's in your travel crew?"), findsOneWidget);
    expect(find.text('2/3'), findsOneWidget);
    expect(find.text('0 people selected'), findsOneWidget);
    expect(find.text('Your crew is waiting'), findsOneWidget);

    await tester.enterText(
      find.widgetWithText(TextField, 'Search username or email...'),
      'jane',
    );
    await tester.pumpAndSettle();
    expect(find.text('Invite Members'), findsNothing);
    expect(find.text('1 result'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Select Jane Doe'));
    await tester.pumpAndSettle();
    expect(find.text('1 person selected'), findsOneWidget);
    expect(find.bySemanticsLabel('Deselect Jane Doe'), findsOneWidget);

    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();

    // Step 3: review, with Edit links back to earlier steps.
    expect(find.text('Ready to make it official!'), findsOneWidget);
    expect(find.text('3/3'), findsOneWidget);
    expect(find.text('Weekend Wanderers'), findsOneWidget);
    expect(find.text('No description'), findsOneWidget);
    expect(find.text('Jane Doe'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('Edit group members'));
    await tester.pumpAndSettle();
    expect(find.text('2/3'), findsOneWidget);
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Create Group').last);
    await tester.pumpAndSettle();
    expect(find.text('Your group is ready!'), findsOneWidget);

    await tester.tap(find.text('View Group'));
    await tester.pumpAndSettle();

    // Lands on the new group's details; it is also in the list now.
    expect(find.byType(GroupDetailsScreen), findsOneWidget);
    final details = tester.widget<GroupDetailsScreen>(
      find.byType(GroupDetailsScreen),
    );
    expect(details.group.name, 'Weekend Wanderers');
    expect(details.group.isOrganizer, isTrue);
    expect(details.group.members.map((m) => m.name), [
      GroupMember.me.name,
      'Jane Doe',
    ]);

    Navigator.of(tester.element(find.byType(GroupDetailsScreen))).pop();
    await tester.pumpAndSettle();
    expect(cardNames(tester).first, 'Weekend Wanderers');
  });

  testWidgets('back steps through the flow before leaving it', (tester) async {
    await pumpList(tester);

    await tester.tap(find.text('Create Group'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'Crew');
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Skip for now'));
    await tester.pumpAndSettle();
    expect(find.text('3/3'), findsOneWidget);
    expect(find.text('Just you for now'), findsOneWidget);

    await tester.tap(find.byIcon(Iconsax.arrow_left));
    await tester.pumpAndSettle();
    expect(find.text('2/3'), findsOneWidget);
    await tester.tap(find.byIcon(Iconsax.arrow_left));
    await tester.pumpAndSettle();
    expect(find.text('1/3'), findsOneWidget);
    expect(find.text('Crew'), findsOneWidget);
    await tester.tap(find.byIcon(Iconsax.arrow_left));
    await tester.pumpAndSettle();

    expect(find.byType(CreateGroupScreen), findsNothing);
    expect(cardNames(tester), hasLength(4));
  });
}
