import 'package:anotara/components/molecules/app_toast.dart';
import 'package:anotara/features/groups/presentation/widgets/data/group_exceptions.dart';
import 'package:anotara/features/groups/presentation/widgets/data/group_repository.dart';
import 'package:anotara/features/itinerary/data/ai_itinerary_service.dart';
import 'package:anotara/features/itinerary/presentation/screens/ai_itinerary_flow_screen.dart';
import 'package:anotara/features/trips/data/trip_repository.dart';
import 'package:anotara/features/trips/presentation/widgets/trip_attempt.dart';
import 'package:anotara/models/notification_models.dart';
import 'package:anotara/screens/group_invitation_screen.dart';
import 'package:anotara/screens/groups/create_group_screen.dart';
import 'package:anotara/screens/groups/groups_list_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _FullGroupRepository extends GroupRepository {
  _FullGroupRepository()
    : super(
        client: SupabaseClient(
          'https://example.test',
          'key',
          authOptions: const AuthClientOptions(autoRefreshToken: false),
        ),
      );

  @override
  Future<String> createGroup({
    required String name,
    String? description,
    AvatarImage? avatar,
  }) async {
    throw mapGroupError(
      const PostgrestException(
        message: 'Limit reached',
        hint: 'quota_exceeded:groups',
      ),
    );
  }

  @override
  Future<RedeemResult> redeemCode(String rawCode) async {
    throw mapGroupError(
      const PostgrestException(
        message: 'Full',
        hint: 'quota_exceeded:members_per_group',
      ),
    );
  }
}

class _QuotaAiService implements AiItineraryService {
  @override
  Future<List<AiItinerarySuggestion>> generate(
    AiItineraryRequest request,
  ) async {
    throw const AiItineraryException('AI limit reached', isQuotaExceeded: true);
  }
}

void main() {
  tearDown(hideAppToast);

  test('group quota hints are distinguished from unrelated limits', () {
    final group = mapGroupError(
      const PostgrestException(message: 'full', hint: 'quota_exceeded:groups'),
    );
    final members = mapGroupError(
      const PostgrestException(
        message: 'full',
        hint: 'quota_exceeded:members_per_group',
      ),
    );
    final unrelated = mapGroupError(
      const PostgrestException(message: 'rate limit'),
    );
    expect(group, isA<GroupQuotaException>());
    expect(group.message, contains('groups'));
    expect(members, isA<GroupQuotaException>());
    expect(members.message, contains('group is full'));
    expect(unrelated, isNot(isA<GroupQuotaException>()));
  });

  testWidgets('group creation at the cap shows a toast and stays on the form', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(home: CreateGroupScreen(repository: _FullGroupRepository())),
    );
    await tester.enterText(find.byType(TextField).first, 'Friends');
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Skip for now'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Create Group').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byKey(const ValueKey('app-toast')), findsOneWidget);
    expect(find.textContaining('plan limit for groups'), findsOneWidget);
    expect(find.text('View Group'), findsNothing);
  });

  testWidgets('active trip quota uses a toast and does not succeed', (
    tester,
  ) async {
    bool? success;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                success = await attemptTripAction(
                  context,
                  () async => throw const TripException(
                    'Trip limit reached',
                    quota: 'active_trips',
                  ),
                );
              },
              child: const Text('Create trip'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Create trip'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(success, isFalse);
    expect(find.byKey(const ValueKey('app-toast')), findsOneWidget);
    expect(find.text('Trip limit reached'), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('a full group prevents invitation acceptance and shows a toast', (
    tester,
  ) async {
    var accepted = false;
    await tester.pumpWidget(
      MaterialApp(
        home: GroupInvitationScreen(
          invitation: InvitationItem(
            id: 'i',
            title: 'Friends',
            inviterName: 'Alex',
            timestamp: 'Today',
            type: InvitationType.group,
            status: InvitationStatus.pending,
            summary: '',
          ),
          submit: (_) async => throw const GroupQuotaException(
            'This group is full under the organizer’s plan.',
          ),
          onRespond: (_) => accepted = true,
        ),
      ),
    );
    await tester.ensureVisible(find.text('Accept Invitation'));
    await tester.tap(find.text('Accept Invitation'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(accepted, isFalse);
    expect(find.byKey(const ValueKey('app-toast')), findsOneWidget);
    expect(find.textContaining('group is full'), findsOneWidget);
    expect(find.byType(GroupInvitationScreen), findsOneWidget);
  });

  testWidgets('a full group prevents joining by code and shows a toast', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: GroupsListScreen(
          initialGroups: const [],
          repository: _FullGroupRepository(),
        ),
      ),
    );
    await tester.tap(find.text('Join with Code'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'ABCDE');
    await tester.pump();
    await tester.tap(find.text('Join Group'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('app-toast')), findsOneWidget);
    expect(find.textContaining('group is full'), findsOneWidget);
    expect(find.text('Successfully Joined!'), findsNothing);
  });

  testWidgets('AI quota denial shows a toast and no suggestions', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: AiItineraryFlowScreen(
          request: const AiItineraryRequest(
            destination: 'Cebu',
            dayCount: 1,
            selectedDay: 1,
            scope: AiPlanScope.thisDay,
          ),
          service: _QuotaAiService(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byKey(const ValueKey('app-toast')), findsOneWidget);
    expect(find.text('AI limit reached'), findsWidgets);
    expect(find.text('AI-generated itinerary'), findsNothing);
  });
}
