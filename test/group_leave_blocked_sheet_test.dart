import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anotara/features/groups/presentation/widgets/data/group_repository.dart';
import 'package:anotara/screens/groups/group_sheets.dart';

void main() {
  testWidgets('blocked leave shows debts and receivables separately', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showGroupLeaveBlockedSheet(
                context,
                obligations: const [
                  GroupLeaveObligation(
                    tripName: 'Bantayan Trip',
                    currency: 'PHP',
                    isOwed: true,
                    expenseCount: 2,
                    amount: 1250,
                  ),
                  GroupLeaveObligation(
                    tripName: 'Siquijor Trip',
                    currency: 'PHP',
                    isOwed: false,
                    expenseCount: 1,
                    amount: 300,
                  ),
                ],
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.text("You can't leave this group yet"), findsOneWidget);
    expect(find.text('Bantayan Trip'), findsOneWidget);
    expect(find.text('Siquijor Trip'), findsOneWidget);
    expect(find.text('Total you owe'), findsOneWidget);
    expect(find.text('Total owed to you'), findsOneWidget);
    expect(find.text('₱1,250'), findsNWidgets(2));
    expect(find.text('₱300'), findsNWidgets(2));
  });
}
