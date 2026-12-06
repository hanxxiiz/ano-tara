import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anotara/app_routes.dart';
import 'package:anotara/models/member_preferences.dart';
import 'package:anotara/screens/onboarding/onboarding_flow.dart';
import 'package:anotara/screens/onboarding/onboarding_steps.dart';
import 'package:anotara/services/preferences_service.dart';

class _FakeService extends PreferencesService {
  MemberPreferences? saved;
  MemberPreferences? stored;

  @override
  Future<MemberPreferences?> load() async => stored;

  @override
  Future<void> save(MemberPreferences preferences) async => saved = preferences;
}

Widget _app(Widget onboarding) => MaterialApp(
  initialRoute: AppRoutes.onboarding,
  routes: {
    AppRoutes.onboarding: (_) => onboarding,
    AppRoutes.welcome: (_) => const Scaffold(body: Text('WELCOME')),
  },
);

Future<void> _tapNext(WidgetTester tester) async {
  await tester.tap(find.text('Next'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('budget handles cannot select the same stop', (tester) async {
    num minimum = 2000;
    num maximum = 5000;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => BudgetStep(
              minimum: minimum,
              maximum: maximum,
              onChanged: (min, max) => setState(() {
                minimum = min;
                maximum = max;
              }),
            ),
          ),
        ),
      ),
    );
    final slider = find.byType(RangeSlider);
    tester.widget<RangeSlider>(slider).onChanged!(const RangeValues(2, 2));
    await tester.pump();
    expect((minimum, maximum), (2000, 5000));
    tester.widget<RangeSlider>(slider).onChanged!(const RangeValues(1, 1));
    await tester.pump();
    expect((minimum, maximum), (2000, 5000));
    tester.widget<RangeSlider>(slider).onChanged!(const RangeValues(0, 2));
    await tester.pump();
    expect((minimum, maximum), (500, 5000));
  });

  test('single-value legacy budgets open as adjacent stops', () {
    expect(onboardingBudgetRange(2000, 2000), (500, 2000));
    expect(onboardingBudgetRange(500, 500), (500, 2000));
    expect(onboardingBudgetRange(100000, 100000), (50000, 100000));
    expect(onboardingBudgetRange(2000, 10000), (2000, 10000));
  });

  testWidgets('Full onboarding saves answers and returns to Welcome', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final service = _FakeService();
    await tester.pumpWidget(_app(OnboardingFlow(service: service)));

    expect(find.text('1/7'), findsOneWidget);

    // Step 1 needs a choice before moving on.
    await _tapNext(tester);
    expect(find.text('1/7'), findsOneWidget);

    await tester.tap(find.text('Hiking'));
    await tester.tap(find.text('Others'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Surfing');
    await _tapNext(tester);

    expect(find.text('2/7'), findsOneWidget);
    await tester.tap(find.text('Vegan'));
    await _tapNext(tester);

    // Back arrow returns to the previous step with answers kept.
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.text('2/7'), findsOneWidget);
    await _tapNext(tester);

    expect(find.text('3/7'), findsOneWidget);
    await _tapNext(tester);

    expect(find.text('4/7'), findsOneWidget);
    expect(
      tester
          .widget<Text>(find.byKey(const ValueKey('onboarding-budget-MIN')))
          .data,
      '\u20b12,000',
    );
    expect(
      tester
          .widget<Text>(find.byKey(const ValueKey('onboarding-budget-MAX')))
          .data,
      '\u20b110,000',
    );
    final slider = find.byKey(const ValueKey('onboarding-budget-range'));
    final rect = tester.getRect(slider);
    final trackWidth = rect.width - 42;
    final minimumThumb = Offset(
      rect.left + 21 + trackWidth / 5,
      rect.center.dy,
    );
    await tester.dragFrom(minimumThumb, Offset(trackWidth / 5, 0));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<Text>(find.byKey(const ValueKey('onboarding-budget-MIN')))
          .data,
      '\u20b15,000',
    );
    expect(
      tester
          .widget<Text>(find.byKey(const ValueKey('onboarding-budget-MAX')))
          .data,
      '\u20b110,000',
    );
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    await _tapNext(tester);
    expect(
      tester
          .widget<Text>(find.byKey(const ValueKey('onboarding-budget-MIN')))
          .data,
      '\u20b15,000',
    );
    expect(
      tester
          .widget<Text>(find.byKey(const ValueKey('onboarding-budget-MAX')))
          .data,
      '\u20b110,000',
    );
    final maximumThumb = Offset(
      rect.left + 21 + trackWidth * 3 / 5,
      rect.center.dy,
    );
    await tester.dragFrom(maximumThumb, Offset(trackWidth / 5, 0));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<Text>(find.byKey(const ValueKey('onboarding-budget-MAX')))
          .data,
      '\u20b150,000',
    );
    final maxAt50000 = Offset(
      rect.left + 21 + trackWidth * 4 / 5,
      rect.center.dy,
    );
    await tester.dragFrom(maxAt50000, Offset(trackWidth / 5, 0));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<Text>(find.byKey(const ValueKey('onboarding-budget-MAX')))
          .data,
      '\u20b1100,000',
    );
    await _tapNext(tester);

    expect(find.text('5/7'), findsOneWidget);
    await tester.tap(find.text('Balanced'));
    await _tapNext(tester);

    expect(find.text('6/7'), findsOneWidget);
    await tester.tap(find.text('Saturday'));
    await tester.tap(find.text('Sunday'));
    await _tapNext(tester);

    expect(find.text('7/7'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'No early flights');
    await tester.tap(find.text('Finish'));
    await tester.pumpAndSettle();

    expect(find.text('WELCOME'), findsOneWidget);
    final saved = service.saved!;
    expect(saved.activities, ['Hiking', 'Surfing']);
    expect(saved.dietaryPreferences, ['Vegan']);
    expect(saved.allergies, isEmpty);
    expect(saved.budgetMin, 5000);
    expect(saved.budgetMax, 100000);
    expect(saved.travelPace, 'balanced');
    expect(saved.availableDays, ['Saturday', 'Sunday']);
    expect(saved.notes, 'No early flights');
  });

  testWidgets('Edit mode loads saved answers', (tester) async {
    final service = _FakeService()
      ..stored = const MemberPreferences(
        activities: ['Museums', 'Surfing'],
        budgetMin: 2000,
        budgetMax: 50000,
      );
    await tester.pumpWidget(
      _app(OnboardingFlow(editing: true, service: service)),
    );
    await tester.pumpAndSettle();

    final surfing = tester.widget<TextField>(find.byType(TextField));
    expect(surfing.controller!.text, 'Surfing');
    await _tapNext(tester);
    await _tapNext(tester);
    await _tapNext(tester);
    expect(
      tester
          .widget<Text>(find.byKey(const ValueKey('onboarding-budget-MIN')))
          .data,
      '\u20b12,000',
    );
    expect(
      tester
          .widget<Text>(find.byKey(const ValueKey('onboarding-budget-MAX')))
          .data,
      '\u20b150,000',
    );
  });
}
