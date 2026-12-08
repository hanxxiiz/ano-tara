import 'dart:convert';

import 'package:anotara/components/organisms/delete_account_modal.dart';
import 'package:anotara/screens/settings/settings_screens.dart';
import 'package:anotara/services/account_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

/// Pretends to be Supabase Auth + the database.
class _FakeAccounts extends AccountService {
  _FakeAccounts();

  String password = 'Correct-pass-1';
  final taken = {'already_taken'};
  final calls = <String>[];
  PersonalInfo info = const PersonalInfo(
    firstName: 'Hannah',
    lastName: 'Labandero',
    username: 'hannah.labandero',
  );

  @override
  String? get currentEmail => 'user@example.com';

  @override
  Future<PersonalInfo> loadPersonalInfo() async => info;

  @override
  Future<PersonalInfo> savePersonalInfo({
    required String firstName,
    required String lastName,
    required String username,
    AvatarUpload? photo,
  }) async {
    if (taken.contains(username)) {
      throw const AccountException('That username is already taken.');
    }
    calls.add('save:$firstName $lastName @$username photo=${photo != null}');
    return info = PersonalInfo(
      firstName: firstName,
      lastName: lastName,
      username: username,
    );
  }

  @override
  Future<void> changeEmail(String newEmail) async =>
      calls.add('email:$newEmail');

  @override
  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    if (currentPassword != password) {
      throw const AccountException('Your current password is incorrect.');
    }
    calls.add('password');
  }

  @override
  Future<void> deleteAccount(String password) async {
    if (password != this.password) {
      throw const AccountException('Incorrect password. Please try again.');
    }
    calls.add('delete');
  }

  @override
  Future<void> signOut() async => calls.add('signOut');
}

Future<void> _settleFonts(WidgetTester tester) async {
  // Let google_fonts finish loading bundled fonts before settling.
  for (var i = 0; i < 2; i++) {
    await tester.runAsync(() async {
      await GoogleFonts.pendingFonts();
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pumpAndSettle();
  }
}

/// Opens [screen] on top of a stand-in "/" (the app's start screen), so
/// "log out" / "account deleted" navigation can be checked.
Future<void> _pump(WidgetTester tester, Widget screen) async {
  tester.view.physicalSize = const Size(420, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      initialRoute: '/screen',
      onGenerateRoute: (settings) => MaterialPageRoute<void>(
        settings: settings,
        builder: (_) => settings.name == '/screen'
            ? screen
            : Scaffold(body: Text('route ${settings.name}')),
      ),
    ),
  );
  await _settleFonts(tester);
}

Future<void> _enter(WidgetTester tester, String key, String text) async {
  final field = find.descendant(
    of: find.byKey(ValueKey(key)),
    matching: find.byType(EditableText),
  );
  await tester.enterText(field, text);
}

Future<void> _tap(WidgetTester tester, String key) async {
  await tester.ensureVisible(find.byKey(ValueKey(key)));
  await tester.tap(find.byKey(ValueKey(key)));
  await _settleFonts(tester);
}

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  testWidgets('Settings lists every section and logs out', (tester) async {
    final accounts = _FakeAccounts();
    await _pump(tester, SettingsScreen(service: accounts));

    for (final text in [
      'ACCOUNT',
      'Personal Information',
      'Account & Security',
      'Manage Subscription',
      'GENERAL',
      'Help & Support',
    ]) {
      expect(find.text(text), findsOneWidget);
    }
    await _tap(tester, 'settings-logout');
    expect(accounts.calls, ['signOut']);
    expect(find.text('route /'), findsOneWidget);
  });

  group('Personal Information', () {
    testWidgets('shows saved details and saves changes', (tester) async {
      final accounts = _FakeAccounts();
      await _pump(
        tester,
        PersonalInformationScreen(
          service: accounts,
          pickPhoto: () async =>
              AvatarUpload(bytes: _onePixelPng, extension: 'png'),
        ),
      );

      expect(find.text('Hannah'), findsOneWidget);
      expect(find.text('hannah.labandero'), findsOneWidget);

      await _tap(tester, 'edit-photo');
      await _enter(tester, 'first-name', 'Hana');
      await _tap(tester, 'save-changes');
      expect(accounts.calls, [
        'save:Hana Labandero @hannah.labandero photo=true',
      ]);
      expect(find.text('Your changes were saved.'), findsOneWidget);
    });

    testWidgets('invalid input shows clear messages', (tester) async {
      final accounts = _FakeAccounts();
      await _pump(tester, PersonalInformationScreen(service: accounts));

      await _enter(tester, 'first-name', '   ');
      await _enter(tester, 'username', 'no spaces allowed');
      await _tap(tester, 'save-changes');
      expect(find.text('Enter your first name.'), findsOneWidget);
      expect(
        find.text(
          'Use 3–30 letters, numbers, dots or underscores (no spaces).',
        ),
        findsOneWidget,
      );
      expect(accounts.calls, isEmpty);
    });

    testWidgets('a taken username shows the server message', (tester) async {
      final accounts = _FakeAccounts();
      await _pump(tester, PersonalInformationScreen(service: accounts));

      await _enter(tester, 'username', 'already_taken');
      await _tap(tester, 'save-changes');
      expect(find.text('That username is already taken.'), findsOneWidget);
    });
  });

  group('Change Email', () {
    testWidgets('validates and sends a confirmation link', (tester) async {
      final accounts = _FakeAccounts();
      await _pump(tester, ChangeEmailScreen(service: accounts));
      expect(find.text('user@example.com'), findsOneWidget);

      await _enter(tester, 'new-email', 'not-an-email');
      await _tap(tester, 'save-changes');
      expect(
        find.text('Enter a valid email address, like name@example.com.'),
        findsOneWidget,
      );

      await _enter(tester, 'new-email', 'USER@example.com');
      await _tap(tester, 'save-changes');
      expect(
        find.text('This is already your email. Enter a different one.'),
        findsOneWidget,
      );

      await _enter(tester, 'new-email', 'new@example.com');
      await _tap(tester, 'save-changes');
      expect(accounts.calls, ['email:new@example.com']);
      expect(find.byKey(const ValueKey('email-sent')), findsOneWidget);
    });
  });

  group('Change Password', () {
    testWidgets('show/hide toggles the password text', (tester) async {
      await _pump(tester, ChangePasswordScreen(service: _FakeAccounts()));
      EditableText field() => tester.widget<EditableText>(
        find.descendant(
          of: find.byKey(const ValueKey('current-password')),
          matching: find.byType(EditableText),
        ),
      );

      expect(field().obscureText, isTrue);
      await _tap(tester, 'current-password-toggle');
      expect(field().obscureText, isFalse);
    });

    testWidgets('invalid input and a wrong current password are explained', (
      tester,
    ) async {
      final accounts = _FakeAccounts();
      await _pump(tester, ChangePasswordScreen(service: accounts));

      await _enter(tester, 'current-password', 'Correct-pass-1');
      await _enter(tester, 'new-password', 'short');
      await _enter(tester, 'confirm-password', 'other');
      await _tap(tester, 'save-changes');
      expect(find.text('Use at least 8 characters.'), findsOneWidget);
      expect(find.text('Passwords do not match.'), findsOneWidget);

      await _enter(tester, 'current-password', 'Wrong-pass-1');
      await _enter(tester, 'new-password', 'Brand-new-pass');
      await _enter(tester, 'confirm-password', 'Brand-new-pass');
      await _tap(tester, 'save-changes');
      expect(find.text('Your current password is incorrect.'), findsOneWidget);
      expect(accounts.calls, isEmpty);

      await _enter(tester, 'current-password', 'Correct-pass-1');
      await _tap(tester, 'save-changes');
      expect(accounts.calls, ['password']);
    });
  });

  group('Delete Account', () {
    testWidgets('needs the password before calling delete', (tester) async {
      var calls = 0;
      await _pump(
        tester,
        Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                key: const ValueKey('open-delete-modal'),
                onPressed: () => DeleteAccountModal.show(
                  context,
                  onDelete: (_) async {
                    calls++;
                  },
                ),
                child: const Text('Open delete modal'),
              ),
            ),
          ),
        ),
      );
      await _tap(tester, 'open-delete-modal');
      expect(find.byType(BottomSheet), findsOneWidget);
      await _tap(tester, 'delete-confirm');
      expect(find.text('Enter your password to continue.'), findsOneWidget);
      expect(calls, 0);
    });

    testWidgets('cancel, close and backdrop dismiss without deleting', (
      tester,
    ) async {
      final accounts = _FakeAccounts();
      await _pump(tester, AccountSecurityScreen(service: accounts));

      await _tap(tester, 'security-delete');
      expect(find.byType(BottomSheet), findsOneWidget);
      await _tap(tester, 'delete-cancel');
      expect(find.byType(BottomSheet), findsNothing);
      expect(accounts.calls, isEmpty);

      await _tap(tester, 'security-delete');
      await tester.tap(find.byKey(const ValueKey('delete-account-close')));
      await _settleFonts(tester);
      expect(find.byType(BottomSheet), findsNothing);

      await _tap(tester, 'security-delete');
      final sheetTop = tester.getTopLeft(find.byType(BottomSheet)).dy;
      await tester.tapAt(Offset(12, sheetTop / 2));
      await _settleFonts(tester);
      expect(find.byType(BottomSheet), findsNothing);
      expect(accounts.calls, isEmpty);
    });

    testWidgets('wrong password is shown; right password deletes and leaves', (
      tester,
    ) async {
      final accounts = _FakeAccounts();
      await _pump(tester, AccountSecurityScreen(service: accounts));

      await _tap(tester, 'security-delete');
      expect(find.text('Delete your account?'), findsOneWidget);

      await _enter(tester, 'delete-password', 'nope');
      await _tap(tester, 'delete-confirm');
      expect(
        find.text('Incorrect password. Please try again.'),
        findsOneWidget,
      );
      expect(accounts.calls, isEmpty);

      await _enter(tester, 'delete-password', 'Correct-pass-1');
      await _tap(tester, 'delete-confirm');
      expect(accounts.calls, ['delete']);
      expect(find.text('route /'), findsOneWidget);
    });
  });

  group('Help & Support', () {
    testWidgets('FAQ switches the expanded answer', (tester) async {
      await _pump(tester, const HelpSupportScreen());
      expect(find.textContaining('Go to Settings'), findsOneWidget);
      await tester.tap(find.text('Why is my payment still pending?'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Change Password'), findsNothing);
      expect(
        find.textContaining('Payment confirmation may take time.'),
        findsOneWidget,
      );
    });

    testWidgets('Contact Support shows phone and email', (tester) async {
      await _pump(tester, const HelpSupportScreen());
      await _tap(tester, 'contact-support');
      expect(find.text('09420696767'), findsOneWidget);
      expect(find.text('barathrum_support@gmail.com'), findsOneWidget);
    });
  });
}

// A valid 1x1 PNG, used as a fake profile photo.
final _onePixelPng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==',
);
