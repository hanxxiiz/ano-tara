import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iconsax/iconsax.dart';
import 'package:anotara/services/home_repository.dart';

import 'package:anotara/screens/home_screen.dart';
import 'package:anotara/screens/home_quick_actions_screens.dart';
import 'package:anotara/screens/notifications_screen.dart';
import 'package:anotara/features/trips/presentation/screens/trip_expense_settlements_screen.dart';
import 'package:anotara/features/trips/presentation/screens/trip_overview_screen.dart';
import 'package:anotara/theme/app_theme.dart';
import 'package:anotara/components/organisms/app_main_top_bar.dart';
import 'package:anotara/components/organisms/app_bottom_navigation.dart';
import 'package:anotara/components/atoms/app_button.dart';
import 'package:anotara/components/organisms/trip_summary_card.dart';
import 'package:anotara/components/molecules/group_tile.dart';
import 'package:anotara/components/molecules/action_needed_tile.dart';

void main() {
  Widget buildTestableHomeScreen(HomeRepository repository) {
    return MaterialApp(
      theme: buildAppTheme(),
      home: HomeScreen(repository: repository, showActionPreviews: false),
    );
  }

  testWidgets('Home quick actions route to invitations, balances and replies', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(375, 812);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      buildTestableHomeScreen(_PopulatedHomeRepository()),
    );
    await tester.pumpAndSettle();

    Future<void> tapText(String label) async {
      final target = find.text(label).first;
      await tester.ensureVisible(target);
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    Future<void> close(Finder destination) async {
      Navigator.of(tester.element(destination)).pop();
      await tester.pumpAndSettle();
    }

    await tapText('Pending Invitations');
    final notifications = find.byType(NotificationsScreen);
    expect(
      tester.widget<NotificationsScreen>(notifications).initialTabIndex,
      1,
    );
    await close(notifications);

    await tapText('Unsettled Expenses');
    await tapText('Filter');
    await tapText('Past Trips');
    await tapText('Apply Filters');
    expect(find.text('Siargao Surf Trip'), findsOneWidget);
    expect(find.text('Bantayan Trip'), findsNothing);
    await tapText('View Expense Details');
    expect(find.byType(TripExpenseSettlementsScreen), findsOneWidget);
    await close(find.byType(TripExpenseSettlementsScreen));
    await close(find.byType(UnsettledExpensesScreen));

    await tapText('Pending Responses');
    await tapText('Sort');
    await tapText('Least Pending First');
    await tapText('Apply');
    await tapText('View Members');
    expect(find.text('Haven’t Replied'), findsOneWidget);
    await tapText('Nudge');
    expect(find.text('Nudged'), findsOneWidget);
    await close(find.text('Haven’t Replied'));
    await tapText('View trip  →');
    expect(
      tester.widget<TripOverviewScreen>(find.byType(TripOverviewScreen)).tripId,
      'seed-trip-4',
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
        buildTestableHomeScreen(_PopulatedHomeRepository()),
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

      expect(find.byType(GroupTile), findsNWidgets(4));
      expect(find.text('The Group'), findsWidgets);
      expect(find.text('Blackpink'), findsOneWidget);
      expect(find.text('Twice'), findsOneWidget);
      expect(find.text('Group 4'), findsOneWidget);

      // E. Upcoming Trips section check (Urbanist Bold heading)
      final upcomingTripsHeadingFinder = find.text('Upcoming Trips');
      expect(upcomingTripsHeadingFinder, findsOneWidget);
      final upcomingTripsHeadingText = tester.widget<Text>(
        upcomingTripsHeadingFinder,
      );
      expect(upcomingTripsHeadingText.style?.fontFamily, AppFonts.urbanist);
      expect(upcomingTripsHeadingText.style?.fontWeight, FontWeight.bold);

      expect(find.byType(TripSummaryCard), findsWidgets);
      expect(find.text('Bantayan Trip'), findsWidgets);
      expect(find.text('Bantayan, Philippines'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(TripSummaryCard),
          matching: find.text('The Group'),
        ),
        findsOneWidget,
      );
      expect(find.text('Oct 10 – Oct 15'), findsOneWidget);

      // F. Action Needed section check (Urbanist Bold heading)
      final actionNeededHeadingFinder = find.text('Action Needed');
      expect(actionNeededHeadingFinder, findsOneWidget);
      final actionNeededHeadingText = tester.widget<Text>(
        actionNeededHeadingFinder,
      );
      expect(actionNeededHeadingText.style?.fontFamily, AppFonts.urbanist);
      expect(actionNeededHeadingText.style?.fontWeight, FontWeight.bold);

      expect(find.byType(ActionNeededTile), findsNWidgets(3));
      expect(find.text('Pending Invitations'), findsOneWidget);
      expect(find.text('Unsettled Expenses'), findsOneWidget);
      expect(find.text('Pending Responses'), findsOneWidget);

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
    await tester.pumpWidget(buildTestableHomeScreen(repository));
    expect(loading('Loading groups'), findsOneWidget);
    expect(loading('Loading upcoming trips'), findsOneWidget);
    expect(find.text('No groups yet'), findsNothing);

    repository.groups.complete([]);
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
  Future<List<String>> loadGroups() async => [
    'The Group',
    'Blackpink',
    'Twice',
    'Group 4',
  ];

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
  final groups = Completer<List<String>>();
  final trips = Completer<List<HomeTrip>>();
  final retryTrips = Completer<List<HomeTrip>>();
  final actions = Completer<HomeActions>();
  int tripRequests = 0;

  @override
  Future<List<String>> loadGroups() => groups.future;

  @override
  Future<List<HomeTrip>> loadUpcomingTrips() =>
      ++tripRequests == 1 ? trips.future : retryTrips.future;

  @override
  Future<HomeActions> loadActions() => actions.future;
}
