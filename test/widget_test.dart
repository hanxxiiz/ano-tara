import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:anotara/main.dart';
import 'package:anotara/components/atoms/app_button.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final authRequests = <String>[];

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://example.test',
      publishableKey: 'test-key',
      authOptions: const FlutterAuthClientOptions(
        authFlowType: AuthFlowType.implicit,
        autoRefreshToken: false,
        detectSessionInUri: false,
      ),
      httpClient: MockClient((request) async {
        authRequests.add(request.url.path);
        final body = switch (request.url.path) {
          '/rest/v1/rpc/email_status' => '"verified"',
          '/auth/v1/recover' => '{}',
          _ => throw StateError('Unexpected auth request: ${request.url.path}'),
        };
        return http.Response(
          body,
          200,
          request: request,
          headers: {'content-type': 'application/json'},
        );
      }),
    );
  });

  tearDownAll(() => Supabase.instance.dispose());

  testWidgets('Start screen leads to log in', (WidgetTester tester) async {
    await tester.pumpWidget(const AnoTaraApp());

    expect(find.text('Create Account'), findsOneWidget);
    expect(find.text('Log In'), findsOneWidget);
    expect(find.byType(AppButton), findsNWidgets(2));
    expect(tester.widget<Scaffold>(find.byType(Scaffold)).floatingActionButton, isNull);

    await tester.tap(find.text('Log In'));
    await tester.pumpAndSettle();

    expect(find.text('Welcome Back'), findsOneWidget);
    expect(find.text('Continue with Google'), findsOneWidget);
  });

  testWidgets('Forgot password flow reaches verification', (WidgetTester tester) async {
    await tester.pumpWidget(const AnoTaraApp());
    await tester.tap(find.text('Log In'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Forgot password?'));
    await tester.pumpAndSettle();
    expect(find.text('Forgot Password'), findsOneWidget);

    await tester.enterText(find.byType(TextFormField), 'me@example.com');
    final sendCode = find.text('Send Code');
    await tester.ensureVisible(sendCode);
    await tester.tap(sendCode);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(authRequests, ['/rest/v1/rpc/email_status', '/auth/v1/recover']);
    expect(find.text('Verification Code'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
