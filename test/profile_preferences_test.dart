import 'dart:async';
import 'dart:typed_data';

import 'package:anotara/app_routes.dart';
import 'package:anotara/components/atoms/app_icon.dart';
import 'package:anotara/components/atoms/app_skeleton.dart';
import 'package:anotara/components/molecules/app_toast.dart';
import 'package:anotara/features/profile/data/profile_repository.dart';
import 'package:anotara/features/profile/presentation/screens/preference_detail_screens.dart';
import 'package:anotara/features/profile/presentation/screens/preference_screens.dart';
import 'package:anotara/features/profile/presentation/screens/profile_screen.dart';
import 'package:anotara/features/profile/presentation/screens/subscription_screen.dart';
import 'package:anotara/features/profile/presentation/widgets/preference_category.dart';
import 'package:anotara/features/profile/presentation/widgets/profile_widgets.dart';
import 'package:anotara/models/member_preferences.dart';
import 'package:anotara/services/account_service.dart';
import 'package:anotara/services/preferences_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:iconsax/iconsax.dart';

class _PendingProfile extends ProfileRepository {
  final pending = Completer<void>();

  @override
  Future<void> load({bool force = false}) => pending.future;
}

class _PhotoAccount extends AccountService {
  final upload = Completer<String>();

  @override
  Future<String> saveAvatar(AvatarUpload photo) => upload.future;
}

class _TestPreferences extends PreferencesService {
  MemberPreferences? saved;

  @override
  Future<MemberPreferences?> load() async => saved;

  @override
  Future<void> save(MemberPreferences preferences) async {
    saved = preferences;
  }
}

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  late ProfileRepository repo;

  setUp(() {
    repo = ProfileRepository(service: _TestPreferences());
    repo.preferences.value = const MemberPreferences(
      activities: ['Sightseeing', 'Hiking'],
      dietaryPreferences: ['Gluten-free', 'Vegetarian'],
      allergies: ['Dairy', 'Gluten', 'Eggs', 'Sesame'],
      budget: 5000,
      travelPace: 'relaxed',
    );
  });

  Future<void> pumpApp(WidgetTester tester, Widget home) async {
    tester.view.physicalSize = const Size(375, 1300);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: home,
        routes: {AppRoutes.subscription: (_) => const SubscriptionScreen()},
      ),
    );
    // Let google_fonts finish loading bundled fonts before settling.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 300)),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tapAndSettle(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  testWidgets('Profile shows real profile stats and saved preferences', (
    tester,
  ) async {
    await pumpApp(tester, ProfileScreen(repository: repo));

    expect(find.text('Traveler'), findsOneWidget);
    expect(find.text('@'), findsNothing);
    expect(find.text('0'), findsNWidgets(3));
    expect(find.text('Active Trips'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(ProfileStatsCard),
        matching: find.byType(Icon),
      ),
      findsNothing,
    );
    expect(find.text('Plus Plan'), findsNothing);
    expect(find.text('Current Plan'), findsNothing);
    for (final title in [
      'Preferred Activities',
      'Dietary Preferences',
      'Allergies',
      'Budget Preference',
      'Travel Pace',
      'Additional Notes',
    ]) {
      expect(find.text(title), findsOneWidget);
    }
    expect(find.text('Sightseeing, Hiking'), findsOneWidget);
    expect(find.text('₱5,000'), findsOneWidget);
    expect(find.text('Relaxed'), findsOneWidget);
  });

  testWidgets('Profile shows skeletons until its data is ready', (
    tester,
  ) async {
    final pending = _PendingProfile();
    await tester.pumpWidget(
      MaterialApp(home: ProfileScreen(repository: pending)),
    );
    expect(find.byType(AppSkeleton), findsWidgets);
    expect(find.text('Traveler'), findsNothing);

    pending.pending.complete();
    await tester.pumpAndSettle();
    expect(find.byType(AppSkeleton), findsNothing);
    expect(find.text('Traveler'), findsOneWidget);
  });

  testWidgets(
    'Profile photo upload shows progress and displays the saved photo',
    (tester) async {
      final account = _PhotoAccount();
      final photo = AvatarUpload(bytes: Uint8List(1), extension: 'png');
      await pumpApp(
        tester,
        ProfileScreen(
          repository: repo,
          accountService: account,
          pickPhoto: () async => photo,
        ),
      );
      await tester.tap(find.byIcon(Iconsax.edit_25));
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      const url = 'https://example.test/profile.png';
      account.upload.complete(url);
      await tester.pumpAndSettle();
      final message = find.text('Profile photo updated.');
      final icon = find.byWidgetPredicate(
        (widget) => widget is AppIcon && widget.icon == Iconsax.tick_circle5,
      );
      expect(message, findsOneWidget);
      expect(icon, findsOneWidget);
      expect(tester.getCenter(icon).dy, tester.getCenter(message).dy);
      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is Image && widget.image == const NetworkImage(url),
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets('A failed photo upload restores the edit button', (tester) async {
    final account = _PhotoAccount();
    await pumpApp(
      tester,
      ProfileScreen(
        repository: repo,
        accountService: account,
        pickPhoto: () async =>
            AvatarUpload(bytes: Uint8List(1), extension: 'png'),
      ),
    );
    await tester.tap(find.byIcon(Iconsax.edit_25));
    await tester.pump();
    account.upload.completeError(
      const AccountException('Photo upload failed.'),
    );
    await tester.pumpAndSettle();

    expect(find.text('Photo upload failed.'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.byIcon(Iconsax.edit_25), findsOneWidget);
  });

  testWidgets('Profile can open subscription management', (tester) async {
    await pumpApp(tester, ProfileScreen(repository: repo));

    expect(find.text('Manage Subscription Plan'), findsOneWidget);
    await tapAndSettle(
      tester,
      find.byKey(const ValueKey('manage-subscription')),
    );

    expect(find.byType(SubscriptionScreen), findsOneWidget);
    expect(find.text('Manage Subscription'), findsOneWidget);
  });

  testWidgets('Subscription screen has no fabricated plan details', (
    tester,
  ) async {
    await pumpApp(tester, const SubscriptionScreen());
    expect(find.byType(SubscriptionScreen), findsOneWidget);
    expect(find.text('Manage Subscription'), findsOneWidget);
    expect(
      find.text('Usage is unavailable right now. Pull down to try again.'),
      findsOneWidget,
    );
    expect(find.text('Plus Plan'), findsNothing);
  });

  testWidgets('Edit activities, save, and the view + profile update', (
    tester,
  ) async {
    await pumpApp(tester, ProfileScreen(repository: repo));
    final row = find.byKey(const ValueKey('profile-pref-Preferred Activities'));
    await tester.ensureVisible(row);
    await tester.pumpAndSettle();
    await tester.tap(row);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 160));
    final view = find.byType(PreferenceViewScreen);
    expect(tester.getTopLeft(view).dx, lessThan(0));
    await tester.pumpAndSettle();
    expect(find.byType(PreferenceViewScreen), findsOneWidget);
    expect(find.text('Please specify...'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('pref-edit')));
    await tester.pump(const Duration(milliseconds: 110));
    expect(tester.getTopLeft(find.byType(PreferenceEditScreen)).dx, 0);
    expect(find.text('Edit Preferred Activities'), findsOneWidget);
    expect(find.text('Save Changes'), findsOneWidget);
    expect(find.text('Cancel'), findsOneWidget);

    await tapAndSettle(tester, find.byKey(const ValueKey('pref-tile-Beaches')));
    await tapAndSettle(tester, find.byKey(const ValueKey('pref-tile-Hiking')));
    await tapAndSettle(tester, find.byKey(const ValueKey('pref-save')));

    expect(repo.preferences.value.activities, ['Beaches', 'Sightseeing']);
    expect(find.byType(PreferenceViewScreen), findsOneWidget);
    final beaches = tester.widget<Semantics>(
      find
          .ancestor(
            of: find.text('Beaches'),
            matching: find.byWidgetPredicate(
              (w) => w is Semantics && w.properties.label == 'Beaches',
            ),
          )
          .first,
    );
    expect(beaches.properties.selected, isTrue);

    // The "saved" toast sits over the top bar; dismiss it first.
    hideAppToast();
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Iconsax.arrow_left));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 140));
    expect(tester.getTopLeft(view).dx, lessThan(0));
    await tester.pumpAndSettle();
    expect(find.text('Beaches, Sightseeing'), findsOneWidget);
  });

  testWidgets('Cancel discards edits', (tester) async {
    await pumpApp(
      tester,
      PreferenceViewScreen(
        category: PreferenceCategory.dietary,
        repository: repo,
      ),
    );
    await tapAndSettle(tester, find.byKey(const ValueKey('pref-edit')));
    expect(find.text('Edit Dietary Preference'), findsOneWidget);
    await tapAndSettle(tester, find.byKey(const ValueKey('pref-tile-Keto')));
    await tapAndSettle(tester, find.byKey(const ValueKey('pref-cancel')));

    expect(repo.preferences.value.dietaryPreferences, [
      'Gluten-free',
      'Vegetarian',
    ]);
    expect(find.byType(PreferenceEditScreen), findsNothing);
  });

  testWidgets('Profile budget loads and saves both onboarding range bounds', (
    tester,
  ) async {
    final service = _TestPreferences()
      ..saved = const MemberPreferences(
        budgetMin: 2000.25,
        budgetMax: 10000.75,
        notes: 'Keep this preference',
      );
    repo = ProfileRepository(service: service);
    await pumpApp(tester, ProfileScreen(repository: repo));
    final budgetRow = find.byKey(
      const ValueKey('profile-pref-Budget Preference'),
    );
    expect(find.text('\u20b12,000.25 – \u20b110,000.75'), findsOneWidget);
    await tapAndSettle(tester, budgetRow);

    final slider = find.byKey(const ValueKey('onboarding-budget-range'));
    final edit = find.byKey(const ValueKey('pref-edit'));
    expect(find.text('Budget Preference'), findsOneWidget);
    expect(find.text('\u20b12,000.25'), findsOneWidget);
    expect(find.text('\u20b110,000.75'), findsOneWidget);
    expect(tester.widget<RangeSlider>(slider).values, const RangeValues(1, 3));
    expect(slider.hitTestable(), findsNothing);
    expect(find.byKey(const ValueKey('pref-save')), findsNothing);
    await tapAndSettle(tester, edit);
    final save = find.byKey(const ValueKey('pref-save'));
    final cancel = find.byKey(const ValueKey('pref-cancel'));
    expect(tester.getRect(cancel).bottom, closeTo(1284, 1));
    expect(tester.getRect(save).bottom, lessThan(tester.getRect(cancel).top));
    expect(find.text('\u20b12,000.25'), findsOneWidget);
    expect(find.text('\u20b110,000.75'), findsOneWidget);
    expect(tester.widget<RangeSlider>(slider).values, const RangeValues(1, 3));

    final rect = tester.getRect(slider);
    final step = (rect.width - 42) / 5;
    await tester.dragFrom(
      Offset(rect.left + 21 + step, rect.center.dy),
      Offset(step, 0),
    );
    await tester.pumpAndSettle();
    expect(find.text('\u20b15,000'), findsOneWidget);
    await tapAndSettle(tester, save);

    expect(service.saved!.budgetMin, 5000);
    expect(service.saved!.budgetMax, 10000.75);
    expect(service.saved!.notes, 'Keep this preference');
    expect(tester.widget<RangeSlider>(slider).values, const RangeValues(2, 3));
    expect(slider.hitTestable(), findsNothing);
    expect(find.text('\u20b15,000'), findsOneWidget);

    hideAppToast();
    await tester.pumpAndSettle();
    await tapAndSettle(tester, edit);
    expect(tester.widget<RangeSlider>(slider).values, const RangeValues(2, 3));
    expect(find.text('\u20b15,000'), findsOneWidget);
    expect(find.text('\u20b110,000.75'), findsOneWidget);
    await tapAndSettle(tester, cancel);
    Navigator.of(tester.element(edit)).pop();
    await tester.pumpAndSettle();
    expect(find.text('\u20b15,000 – \u20b110,000.75'), findsOneWidget);
  });

  testWidgets('Travel pace cancel keeps the old pace', (tester) async {
    await pumpApp(
      tester,
      PreferenceDetailEditScreen(
        detail: PreferenceDetail.pace,
        repository: repo,
      ),
    );
    expect(find.text('Edit Travel Pace'), findsOneWidget);
    await tapAndSettle(tester, find.byKey(const ValueKey('pace-packed')));
    await tapAndSettle(tester, find.byKey(const ValueKey('pref-cancel')));
    expect(repo.preferences.value.travelPace, 'relaxed');
  });

  testWidgets('Travel pace save stores the new pace', (tester) async {
    await pumpApp(
      tester,
      PreferenceDetailEditScreen(
        detail: PreferenceDetail.pace,
        repository: repo,
      ),
    );
    await tapAndSettle(tester, find.byKey(const ValueKey('pace-packed')));
    await tapAndSettle(tester, find.byKey(const ValueKey('pref-save')));
    expect(repo.preferences.value.travelPace, 'packed');
  });

  testWidgets('Notes edit saves trimmed text', (tester) async {
    await pumpApp(
      tester,
      PreferenceDetailEditScreen(
        detail: PreferenceDetail.notes,
        repository: repo,
      ),
    );
    expect(find.text('Edit Additional Notes'), findsOneWidget);
    expect(
      tester.getRect(find.byKey(const ValueKey('pref-cancel'))).bottom,
      closeTo(1284, 1),
    );
    await tester.enterText(
      find.byKey(const ValueKey('pref-notes')),
      '  Window seats please  ',
    );
    await tapAndSettle(tester, find.byKey(const ValueKey('pref-save')));
    expect(repo.preferences.value.notes, 'Window seats please');
  });

  testWidgets('Allergies "Others" saves the specified text', (tester) async {
    await pumpApp(
      tester,
      PreferenceEditScreen(
        category: PreferenceCategory.allergies,
        repository: repo,
      ),
    );
    expect(
      tester.getRect(find.byKey(const ValueKey('pref-cancel'))).bottom,
      closeTo(1284, 1),
    );
    await tapAndSettle(tester, find.byKey(const ValueKey('pref-tile-Others')));
    await tester.enterText(find.byKey(const ValueKey('pref-specify')), 'Mango');
    await tapAndSettle(tester, find.byKey(const ValueKey('pref-save')));

    expect(repo.preferences.value.allergies, [
      'Dairy',
      'Gluten',
      'Eggs',
      'Sesame',
      'Mango',
    ]);
    expect(
      PreferenceCategory.allergies.selectedLabels(repo.preferences.value),
      contains(preferenceOthersLabel),
    );
    expect(
      PreferenceCategory.allergies.otherText(repo.preferences.value),
      'Mango',
    );
  });
}
