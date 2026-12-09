import 'package:anotara/components/atoms/app_icon.dart';
import 'package:anotara/components/molecules/app_toast.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('toast types show text without an icon and retain actions', (
    tester,
  ) async {
    var type = AppToastType.info;
    var actionInvoked = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: Builder(
              builder: (context) => TextButton(
                onPressed: () => showAppToast(
                  context,
                  'Toast message',
                  type: type,
                  actionLabel: 'Undo',
                  onAction: () => actionInvoked = true,
                ),
                child: const Text('Show'),
              ),
            ),
          ),
        ),
      ),
    );

    for (final value in AppToastType.values) {
      type = value;
      await tester.tap(find.text('Show'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      final toast = find.byKey(const ValueKey('app-toast'));
      expect(
        find.descendant(of: toast, matching: find.text('Toast message')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: toast, matching: find.byType(AppIcon)),
        findsNothing,
      );
      expect(
        find.descendant(of: toast, matching: find.byType(Icon)),
        findsNothing,
      );
    }

    await tester.tap(find.text('Undo'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(actionInvoked, isTrue);
    expect(find.byKey(const ValueKey('app-toast')), findsNothing);
  });
}
