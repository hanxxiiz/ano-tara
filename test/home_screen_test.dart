import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iconsax/iconsax.dart';
import 'package:anotara/services/home_repository.dart';

import 'package:anotara/screens/home_screen.dart';
import 'package:anotara/screens/notifications_screen.dart';
import 'package:anotara/theme/app_theme.dart';
import 'package:anotara/components/organisms/app_main_top_bar.dart';
import 'package:anotara/components/organisms/app_bottom_navigation.dart';
import 'package:anotara/components/atoms/app_button.dart';
import 'package:anotara/components/organisms/trip_summary_card.dart';
import 'package:anotara/components/molecules/group_tile.dart';
import 'package:anotara/components/molecules/action_needed_tile.dart';
import 'package:anotara/features/groups/presentation/widgets/data/group_repository.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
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

  Widget buildTestableHomeScreen(
    HomeRepository repository, {
    GroupRepository? groupRepository,
  }) {
    return MaterialApp(
      theme: buildAppTheme(),
      home: HomeScreen(
        repository: repository,
        groupRepository:
            groupRepository ?? _TestGroupRepository(() async => []),
      ),
    );
  }

  testWidgets('Home pending invitations open the Invitations tab', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(375, 812);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      buildTestableHomeScreen(
        _PopulatedHomeRepository(),
        groupRepository: _populatedGroupRepository(),
      ),
    );
    await tester.pumpAndSettle();

    final pendingInvitations = find.text('Pending Invitations');
    await tester.ensureVisible(pendingInvitations);
    await tester.tap(pendingInvitations);
    await tester.pumpAndSettle();
    final notifications = find.byType(NotificationsScreen);
    expect(
      tester.widget<NotificationsScreen>(notifications).initialTabIndex,
      1,
    );
  });

  testWidgets(
    'HomeScreen renders all sections and shared components with correct typography',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(375, 812);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        buildTestableHomeScreen(
          _PopulatedHomeRepository(),
          groupRepository: _populatedGroupRepository(),
        ),
      );
      await tester.pumpAndSettle();

      // A. Topbar placeholder check
      expect(find.byType(AppMainTopBar), findsOneWidget);

      // B. Greeting section check (Urbanist Bold)
      final greetingFinder = find.textContaining('Good day,');
      expect(greetingFinder, findsOneWidget);
      final greetingText = tester.widget<Text>(greetingFinder);
      expect(greetingText.style?.fontFamily, AppFonts.urbanist);
      expect(greetingText.style?.fontWeight, FontWeight.bold);

      // C. Promotional banner:
      // - "Tara? Let's\nmake it happen" in Urbanist ExtraBold #0F0331
      final bannerHeadingFinder = find.text("Tara? Let's\nmake it happen");
      expect(bannerHeadingFinder, findsOneWidget);
      final bannerHeadingText = tester.widget<Text>(bannerHeadingFinder);
      expect(bannerHeadingText.style?.fontFamily, AppFonts.urbanist);
      expect(bannerHeadingText.style?.fontWeight, FontWeight.w800);
      expect(bannerHeadingText.style?.color, const Color(0xFF0F0331));

      // - "Get the group together and start planning what's next." in Open Sans Regular #0F0331
      final bannerDescFinder = find.text(
        "Get the group together and start planning what's next.",
      );
      expect(bannerDescFinder, findsOneWidget);
      final bannerDescText = tester.widget<Text>(bannerDescFinder);
      expect(bannerDescText.style?.fontFamily, AppFonts.openSans);
      expect(bannerDescText.style?.fontWeight, FontWeight.normal);
      expect(bannerDescText.style?.color, const Color(0xFF0F0331));

      // Button placeholder
      expect(find.byType(AppButton), findsOneWidget);
      expect(find.text('Plan a Trip'), findsOneWidget);

      // D. Groups section check (Urbanist Bold heading)
      final groupsHeadingFinder = find.text('Groups').first;
      expect(groupsHeadingFinder, findsOneWidget);
      final groupsHeadingText = tester.widget<Text>(groupsHeadingFinder);
      expect(groupsHeadingText.style?.fontFamily, AppFonts.urbanist);
      expect(groupsHeadingText.style?.fontWeight, FontWeight.bold);

      expect(find.byType(GroupTile), findsWidgets);

      // E. Upcoming Trips section check (Urbanist Bold heading)
      final upcomingTripsHeadingFinder = find.text('Upcoming Trips');
      expect(upcomingTripsHeadingFinder, findsOneWidget);
      final upcomingTripsHeadingText = tester.widget<Text>(
        upcomingTripsHeadingFinder,
      );
      expect(upcomingTripsHeadingText.style?.fontFamily, AppFonts.urbanist);
      expect(upcomingTripsHeadingText.style?.fontWeight, FontWeight.bold);

      expect(find.byType(TripSummaryCard), findsWidgets);
      expect(
        tester
            .widget<TripSummaryCard>(find.byType(TripSummaryCard).first)
            .imageAsset,
        'assets/cover.png',
      );
      expect(find.text('Bantayan Trip'), findsWidgets);
      expect(find.text('Bantayan, Philippines'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(TripSummaryCard),
          matching: find.text('The Group (3 going)'),
        ),
        findsOneWidget,
      );
      expect(find.text('Oct 10 - Oct 15'), findsOneWidget);

      // F. Action Needed section check (Urbanist Bold heading)
      final actionNeededHeadingFinder = find.text('Action Needed');
      expect(actionNeededHeadingFinder, findsOneWidget);
      final actionNeededHeadingText = tester.widget<Text>(
        actionNeededHeadingFinder,
      );
      expect(actionNeededHeadingText.style?.fontFamily, AppFonts.urbanist);
      expect(actionNeededHeadingText.style?.fontWeight, FontWeight.bold);

      expect(find.byType(ActionNeededTile), findsOneWidget);
      expect(find.text('Pending Invitations'), findsOneWidget);

      // G. Navbar placeholder check
      expect(find.byType(AppBottomNavigation), findsOneWidget);
      expect(find.text('Home'), findsOneWidget);
      expect(find.text('Trips'), findsOneWidget);
      expect(find.text('Profile'), findsOneWidget);
    },
  );

  testWidgets('Home sections load independently and retry errors', (
    tester,
  ) async {
    Finder loading(String label) => find.byWidgetPredicate(
      (widget) => widget is Semantics && widget.properties.label == label,
    );
    final repository = _ControlledHomeRepository();
    final groupRepository = _ControlledGroupRepository();
    await tester.pumpWidget(
      buildTestableHomeScreen(repository, groupRepository: groupRepository),
    );
    expect(loading('Loading groups'), findsOneWidget);
    expect(loading('Loading upcoming trips'), findsOneWidget);
    expect(find.text('No groups yet'), findsNothing);

    groupRepository.groups.complete([]);
    repository.actions.complete((
      invitations: 0,
      hasUnsettledExpenses: false,
      rsvps: 0,
    ));
    await tester.pump();
    expect(find.text('No groups yet'), findsOneWidget);
    expect(find.byIcon(Iconsax.people5), findsOneWidget);
    expect(loading('Loading upcoming trips'), findsOneWidget);
    expect(find.text("You're all caught up!"), findsOneWidget);
    final checkIcon = find.byIcon(Iconsax.tick_circle);
    expect(checkIcon, findsOneWidget);
    expect(tester.widget<Icon>(checkIcon).color, AppColors.primaryBlue);
    expect(
      tester.getCenter(checkIcon).dx,
      closeTo(tester.getCenter(find.text("You're all caught up!")).dx, 0.01),
    );

    repository.trips.completeError(StateError('Network unavailable'));
    await tester.pumpAndSettle();
    expect(find.text('Couldn’t load upcoming trips'), findsOneWidget);
    expect(find.text('No upcoming trips'), findsNothing);

    final retry = find.text('Try again');
    await tester.ensureVisible(retry);
    await tester.tap(retry);
    await tester.pump();
    expect(repository.tripRequests, 2);
    expect(find.text('No groups yet'), findsOneWidget);
    repository.retryTrips.complete([]);
    await tester.pumpAndSettle();
    expect(find.text('No upcoming trips'), findsOneWidget);
    expect(find.byIcon(Iconsax.calendar5), findsOneWidget);
  });
}

class _PopulatedHomeRepository extends HomeRepository {
  @override
  Future<List<HomeTrip>> loadUpcomingTrips() async => [
    (
      id: 'seed-trip-4',
      name: 'Bantayan Trip',
      destination: 'Bantayan, Philippines',
      groupName: 'The Group',
      startsAt: DateTime(2026, 10, 10),
      endsAt: DateTime(2026, 10, 15),
      goingCount: 3,
    ),
  ];

  @override
  Future<HomeActions> loadActions() async =>
      (invitations: 5, hasUnsettledExpenses: true, rsvps: 3);
}

class _ControlledHomeRepository extends HomeRepository {
  final trips = Completer<List<HomeTrip>>();
  final retryTrips = Completer<List<HomeTrip>>();
  final actions = Completer<HomeActions>();
  int tripRequests = 0;

  @override
  Future<List<HomeTrip>> loadUpcomingTrips() =>
      ++tripRequests == 1 ? trips.future : retryTrips.future;

  @override
  Future<HomeActions> loadActions() => actions.future;
}

class _TestGroupRepository extends GroupRepository {
  _TestGroupRepository(this.loadRows) : super(client: Supabase.instance.client);

  final Future<List<Map<String, dynamic>>> Function() loadRows;

  @override
  Future<List<Map<String, dynamic>>> myGroupsDetailed() => loadRows();
}

GroupRepository _populatedGroupRepository() => _TestGroupRepository(
  () async => [
    for (final (index, name) in [
      'The Group',
      'Blackpink',
      'Twice',
      'Group 4',
    ].indexed)
      {
        'role': 'organizer',
        'groups': {
          'id': 'group-$index',
          'name': name,
          'created_at': '2026-03-15T00:00:00.000',
        },
        'member_rows': <Map<String, dynamic>>[],
      },
  ],
);

class _ControlledGroupRepository extends _TestGroupRepository {
  _ControlledGroupRepository() : super(() async => []);

  final groups = Completer<List<Map<String, dynamic>>>();

  @override
  Future<List<Map<String, dynamic>>> myGroupsDetailed() => groups.future;
}
