import 'package:anotara/components/molecules/app_navigation_item.dart';
import 'package:anotara/components/atoms/app_icon.dart';
import 'package:anotara/components/organisms/app_bottom_navigation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iconsax/iconsax.dart';

void main() {
  testWidgets('planning a trip invokes the existing callback after selection', (
    tester,
  ) async {
    var called = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          bottomNavigationBar: AppBottomNavigation(
            currentIndex: 0,
            onCreateTrip: () => called = true,
          ),
        ),
      ),
    );
    await tester.tap(find.byIcon(Iconsax.add));
    await tester.pumpAndSettle();
    expect(called, isFalse);
    await tester.tap(find.byKey(const ValueKey('create-action-Plan a Trip')));
    await tester.pumpAndSettle();
    expect(called, isTrue);
  });

  testWidgets('create menu fans out from the add button and dismisses', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SizedBox.expand(),
          bottomNavigationBar: AppBottomNavigation(currentIndex: 0),
        ),
      ),
    );
    final add = find.byIcon(Iconsax.add);
    final anchor = tester.getCenter(add);
    await tester.tap(add);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    final left = find.byKey(const ValueKey('create-action-Create Group'));
    final right = find.byKey(const ValueKey('create-action-Plan a Trip'));
    final initialLeft = tester.getCenter(left);
    await tester.pumpAndSettle();
    final finalLeft = tester.getCenter(left);
    final finalRight = tester.getCenter(right);
    expect(finalLeft.dx, lessThan(initialLeft.dx));
    expect(finalLeft.dy, lessThan(initialLeft.dy));
    expect(finalLeft.dx, lessThan(anchor.dx));
    expect(finalRight.dx, greaterThan(anchor.dx));
    expect(finalRight.dy, lessThan(anchor.dy));
    expect(
      tester
          .widget<AppIcon>(
            find.descendant(of: left, matching: find.byType(AppIcon)),
          )
          .icon,
      Iconsax.profile_2user5,
    );
    expect(
      tester
          .widget<AppIcon>(
            find.descendant(of: right, matching: find.byType(AppIcon)),
          )
          .icon,
      Iconsax.send_25,
    );
    await tester.tap(find.byKey(const ValueKey('close-create-menu')));
    await tester.pumpAndSettle();
    expect(find.text('Create Group'), findsNothing);
    expect(find.text('Plan a Trip'), findsNothing);

    await tester.tap(add);
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(find.text('Create Group'), findsNothing);

    await tester.tap(add);
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Create Group'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('bottom navigation stays fixed during a hero transition', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SizedBox.expand(),
          bottomNavigationBar: AppBottomNavigation(currentIndex: 3),
        ),
      ),
    );

    final hero = tester.widget<Hero>(find.byType(Hero));
    expect(hero.transitionOnUserGestures, isTrue);
    final groupsItem = find.ancestor(
      of: find.descendant(
        of: find.byType(AppBottomNavigation),
        matching: find.text('Groups'),
      ),
      matching: find.byType(AppNavigationItem),
    );
    final tripsItem = find.ancestor(
      of: find.descendant(
        of: find.byType(AppBottomNavigation),
        matching: find.text('Trips'),
      ),
      matching: find.byType(AppNavigationItem),
    );
    expect(tester.widget<AppNavigationItem>(groupsItem).isSelected, isTrue);
    expect(tester.widget<AppNavigationItem>(tripsItem).isSelected, isFalse);

    final begin = Rect.fromLTWH(0, 700, 400, 64);
    final end = Rect.fromLTWH(30, 600, 400, 64);
    final tween = hero.createRectTween!(begin, end);

    expect(tween.transform(0.5), begin);
  });
}
