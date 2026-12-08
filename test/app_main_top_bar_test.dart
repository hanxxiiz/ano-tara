import 'package:anotara/app_routes.dart';
import 'package:anotara/components/organisms/app_main_top_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('Notification and settings active states follow the route', (
    tester,
  ) async {
    final navigatorKey = GlobalKey<NavigatorState>();
    Widget route(String label) =>
        Scaffold(appBar: const AppMainTopBar(), body: Text(label));

    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigatorKey,
        initialRoute: AppRoutes.home,
        routes: {
          AppRoutes.home: (_) => route('Home'),
          AppRoutes.notifications: (_) => route('Notifications'),
          AppRoutes.subscription: (_) => route('Settings'),
        },
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('topbar_notif_false')), findsOneWidget);
    expect(find.byKey(const ValueKey('topbar_settings_false')), findsOneWidget);

    navigatorKey.currentState!.pushNamed(AppRoutes.notifications);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('topbar_notif_true')), findsOneWidget);
    expect(find.byKey(const ValueKey('topbar_settings_false')), findsOneWidget);

    navigatorKey.currentState!.pushNamed(AppRoutes.subscription);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('topbar_notif_false')), findsOneWidget);
    expect(find.byKey(const ValueKey('topbar_settings_true')), findsOneWidget);
  });
}
