import 'package:anotara/components/invitation_filter.dart';
import 'package:anotara/components/invitation_tile.dart';
import 'package:anotara/components/notification_tile.dart';
import 'package:anotara/components/organisms/app_top_bar.dart';
import 'package:anotara/screens/notifications_screen.dart';
import 'package:anotara/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Widget buildTestableScreen(Widget child) {
    return MaterialApp(theme: buildAppTheme(), home: child);
  }

  void setPhoneViewport(WidgetTester tester) {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  testWidgets('Notifications contain no sample activity or invitations', (
    tester,
  ) async {
    setPhoneViewport(tester);
    await tester.pumpWidget(buildTestableScreen(const NotificationsScreen()));
    await tester.pumpAndSettle();

    expect(find.text('Notifications'), findsOneWidget);
    expect(find.byType(AppTopBar), findsOneWidget);
    expect(find.byType(NotificationTile), findsNothing);
    expect(find.text('New expense added'), findsNothing);
    expect(find.text('Trip details updated'), findsNothing);

    await tester.tap(find.text('Invitations'));
    await tester.pumpAndSettle();
    expect(find.byType(InvitationTile), findsNothing);
    expect(find.text('Weekend Wanderers'), findsNothing);
    expect(find.text('Bantayan Trip'), findsNothing);
  });

  testWidgets('Activity filter modal opens and applies without sample data', (
    tester,
  ) async {
    setPhoneViewport(tester);
    await tester.pumpWidget(buildTestableScreen(const NotificationsScreen()));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('activity_filter')));
    await tester.pumpAndSettle();

    expect(find.text('Filter Activity'), findsOneWidget);
    expect(find.text('Read Status'), findsOneWidget);
    expect(find.text('All Notifications'), findsOneWidget);
    expect(find.text('Activity Type'), findsOneWidget);
    expect(find.text('All Activities'), findsOneWidget);
    expect(find.text('Sort By'), findsOneWidget);

    await tester.tap(find.text('Unread'));
    await tester.tap(find.text('Apply Filters'));
    await tester.pumpAndSettle();
    expect(find.byType(NotificationTile), findsNothing);
  });

  testWidgets('Invitation filter modal opens when there are no invitations', (
    tester,
  ) async {
    setPhoneViewport(tester);
    await tester.pumpWidget(
      buildTestableScreen(const NotificationsScreen(initialTabIndex: 1)),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('invitation_filter')));
    await tester.pumpAndSettle();

    expect(find.text('Filter Invitations'), findsOneWidget);
    expect(find.text('Invitation Status'), findsOneWidget);
    expect(find.text('All Statuses'), findsOneWidget);
    expect(find.text('Invitation Type'), findsOneWidget);
    expect(find.text('Group Invitations'), findsOneWidget);
    expect(find.text('Trip Invitations'), findsOneWidget);
  });

  testWidgets('InvitationFilter displays Filter and triggers onTap', (
    tester,
  ) async {
    var tapped = false;
    await tester.pumpWidget(
      buildTestableScreen(
        Scaffold(body: InvitationFilter(onTap: () => tapped = true)),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Filter'), findsOneWidget);
    await tester.tap(find.byType(InvitationFilter));
    await tester.pumpAndSettle();
    expect(tapped, isTrue);
  });
}
