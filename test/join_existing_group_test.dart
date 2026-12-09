import 'package:anotara/features/groups/presentation/widgets/data/group_repository.dart';
import 'package:anotara/screens/groups/groups_list_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class ExistingMemberRepository extends GroupRepository {
  ExistingMemberRepository()
    : super(
        client: SupabaseClient(
          'https://example.test',
          'key',
          authOptions: const AuthClientOptions(autoRefreshToken: false),
        ),
      );

  @override
  Future<RedeemResult> redeemCode(String rawCode) async => const RedeemResult(
    true,
    'You are already a group member.',
    'group-id',
    'Travel Friends',
  );
}

class LimitedRepository extends ExistingMemberRepository {
  @override
  Future<RedeemResult> redeemCode(String rawCode) async => const RedeemResult(
    false,
    'Too many attempts. Try again after 15 minutes.',
    null,
    null,
  );
}

void main() {
  testWidgets('rate limit is not reported as an invalid code', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: GroupsListScreen(
          initialGroups: const [],
          repository: LimitedRepository(),
        ),
      ),
    );
    await tester.tap(find.text('Join with Code'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'ABCDE');
    await tester.pump();
    await tester.tap(find.text('Join Group'));
    await tester.pumpAndSettle();
    expect(find.text('Unable to Join Group'), findsOneWidget);
    expect(
      find.text('Too many attempts. Try again after 15 minutes.'),
      findsOneWidget,
    );
    expect(find.text('Invalid Invitation Code'), findsNothing);
  });

  testWidgets('existing member sees the already joined message', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: GroupsListScreen(
          initialGroups: const [],
          repository: ExistingMemberRepository(),
        ),
      ),
    );
    await tester.tap(find.text('Join with Code'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'ABCDE');
    await tester.pump();
    await tester.tap(find.text('Join Group'));
    await tester.pumpAndSettle();
    expect(find.text('Already a Member'), findsOneWidget);
    expect(
      find.text("You're already a member of Travel Friends."),
      findsOneWidget,
    );
    expect(find.text('Successfully Joined!'), findsNothing);
  });
}
