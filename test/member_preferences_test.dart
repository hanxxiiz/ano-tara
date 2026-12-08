import 'package:flutter_test/flutter_test.dart';
import 'package:anotara/models/member_preferences.dart';

void main() {
  test('unset budget stays unset when saving another preference', () {
    final prefs = MemberPreferences.fromMap({
      'budget_min': null,
      'budget_max': null,
    }).copyWith(notes: 'Updated');

    expect(prefs.hasBudget, isFalse);
    expect(prefs.toMap(), isNot(contains('budget_min')));
    expect(prefs.toMap(), isNot(contains('budget_max')));
  });

  test(
    'legacy free days can be read and are omitted from preference saves',
    () {
      final prefs = MemberPreferences.fromMap({
        'usual_free_days': ['Monday'],
      });

      expect(prefs.availableDays, ['Monday']);
      expect(
        prefs.copyWith(notes: 'Updated').toMap(),
        isNot(contains('usual_free_days')),
      );
      expect(
        const MemberPreferences().toMap(),
        isNot(contains('usual_free_days')),
      );
    },
  );

  test('range persists both bounds with decimal precision', () {
    final prefs = MemberPreferences.fromMap({
      'budget_min': 2000.25,
      'budget_max': 10000.75,
      'budget_preference': 1,
    });
    expect(prefs.budgetMin, 2000.25);
    expect(prefs.budgetMax, 10000.75);
    expect(prefs.budget, 10000);
    expect(prefs.toMap()['budget_min'], 2000.25);
    expect(prefs.toMap()['budget_max'], 10000.75);
    expect(prefs.toMap().containsKey('budget_preference'), isFalse);
    final restored = MemberPreferences.fromMap(prefs.toMap());
    expect(restored.budgetMin, prefs.budgetMin);
    expect(restored.budgetMax, prefs.budgetMax);
  });

  test('legacy values and existing UI constructors produce equal bounds', () {
    for (final prefs in [
      MemberPreferences.fromMap({'budget_preference': 5000.50}),
      const MemberPreferences(budget: 5000),
      MemberPreferences.fromMap({'budget_preference': 0}),
      const MemberPreferences(),
    ]) {
      expect(prefs.budgetMin, prefs.budgetMax);
    }
    expect(MemberPreferences.fromMap({'budget_preference': 0}).budgetMin, 0);
  });

  test('unrelated edits and unchanged UI saves preserve the range', () {
    const prefs = MemberPreferences(budgetMin: 2000, budgetMax: 10000);
    for (final updated in [
      prefs.copyWith(notes: 'Updated'),
      prefs.copyWith(budget: 10000),
    ]) {
      expect(updated.budgetMin, 2000);
      expect(updated.budgetMax, 10000);
    }
    expect(prefs.copyWith(budgetMin: 500).budgetMax, 10000);
    final changed = prefs.copyWith(budget: 5000);
    expect(changed.budgetMin, 5000);
    expect(changed.budgetMax, 5000);
  });

  test('nonfinite bounds are rejected before persistence', () {
    expect(
      () => MemberPreferences(budgetMin: 0, budgetMax: double.infinity).toMap(),
      throwsArgumentError,
    );
  });
}
