import 'package:anotara/components/molecules/app_navigation_item.dart';
import 'package:anotara/components/organisms/app_bottom_navigation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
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
