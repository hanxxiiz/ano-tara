import 'dart:convert';

import 'package:anotara/app_routes.dart';
import 'package:anotara/features/itinerary/data/manual_itinerary_repository.dart';
import 'package:anotara/features/profile/data/profile_repository.dart';
import 'package:anotara/features/profile/presentation/screens/profile_screen.dart';
import 'package:anotara/features/schedule/data/schedule_repository.dart';
import 'package:anotara/features/schedule/domain/schedule_models.dart';
import 'package:anotara/features/schedule/presentation/screens/my_schedule_screen.dart';
import 'package:anotara/features/schedule/presentation/screens/trip_invites_screen.dart';
import 'package:anotara/features/trips/data/trip_repository.dart';
import 'package:anotara/models/member_preferences.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

TripModel _makeTrip({
  required String id,
  required String name,
  required String groupName,
  required DateTime startsAt,
  required DateTime endsAt,
  String myResponse = 'going',
  TripStatus status = TripStatus.upcoming,
  String destination = 'Philippines',
  int goingCount = 4,
  int participantCount = 8,
}) {
  return TripModel(
    id: id,
    groupId: 'group-$id',
    groupName: groupName,
    name: name,
    destination: destination,
    startDate: '',
    endDate: '',
    startsAt: startsAt,
    endsAt: endsAt,
    meetingPlace: '',
    description: '',
    isAiGenerated: false,
    status: status,
    myResponse: myResponse,
    goingCount: goingCount,
    participantCount: participantCount,
    members: const [],
    itineraryItems: const [],
  );
}

List<TripModel> _sampleTrips() => [
  // Past going trip in Dec 2026 (visible on calendar, excluded from Coming Up)
  _makeTrip(
    id: 'past-going',
    name: 'Batangas Dive',
    groupName: 'Dive Buddies',
    startsAt: DateTime(2026, 12, 4),
    endsAt: DateTime(2026, 12, 6),
    myResponse: 'going',
    status: TripStatus.completed,
  ),
  // Active going trips
  _makeTrip(
    id: 'siargao',
    name: 'Siargao Surf Week',
    groupName: 'Island Hoppers',
    startsAt: DateTime(2026, 12, 10),
    endsAt: DateTime(2026, 12, 14),
    myResponse: 'going',
    destination: 'General Luna, Siargao',
  ),
  _makeTrip(
    id: 'bohol',
    name: 'Bohol New Year',
    groupName: 'Family',
    startsAt: DateTime(2026, 12, 28),
    endsAt: DateTime(2027, 1, 2),
    myResponse: 'going',
    destination: 'Panglao, Bohol',
  ),
  // Pending invites: 2 clash (Baguio + Davao), 1 fits (Camiguin)
  _makeTrip(
    id: 'baguio',
    name: 'Baguio Christmas Escape',
    groupName: 'Barkada 2026',
    startsAt: DateTime(2026, 12, 12),
    endsAt: DateTime(2026, 12, 16),
    myResponse: 'pending',
    destination: 'Baguio City',
    participantCount: 9,
  ),
  _makeTrip(
    id: 'siquijor',
    name: 'Siquijor Retreat',
    groupName: 'Office Lunch Club',
    startsAt: DateTime(2026, 12, 13),
    endsAt: DateTime(2026, 12, 14),
    myResponse: 'pending',
    destination: 'San Juan, Siquijor',
  ),
  _makeTrip(
    id: 'camiguin',
    name: 'Camiguin Weekend',
    groupName: 'Uni Friends',
    startsAt: DateTime(2026, 12, 19),
    endsAt: DateTime(2026, 12, 20),
    myResponse: 'pending',
    destination: 'Mambajao, Camiguin',
  ),
  // Declined / cancelled should not show on schedule
  _makeTrip(
    id: 'declined',
    name: 'Declined Trip',
    groupName: 'Old Group',
    startsAt: DateTime(2026, 12, 15),
    endsAt: DateTime(2026, 12, 16),
    myResponse: 'not_going',
  ),
  _makeTrip(
    id: 'cancelled',
    name: 'Cancelled Trip',
    groupName: 'Old Group',
    startsAt: DateTime(2026, 12, 15),
    endsAt: DateTime(2026, 12, 16),
    myResponse: 'pending',
    status: TripStatus.cancelled,
  ),
];

List<Map<String, dynamic>> _sampleInviteRows() => [
  {
    'trip_id': 'baguio',
    'organizer_first_name': 'Mika',
    'organizer_last_name': 'Reyes',
    'inviter_first_name': 'Mika',
    'inviter_last_name': 'Reyes',
  },
  {
    'trip_id': 'siquijor',
    'organizer_first_name': 'Ria',
    'organizer_last_name': 'Santos',
    'inviter_first_name': 'Ria',
    'inviter_last_name': 'Santos',
  },
  {
    'trip_id': 'camiguin',
    'organizer_first_name': 'Jun',
    'organizer_last_name': 'Cruz',
    'inviter_first_name': 'Jun',
    'inviter_last_name': 'Cruz',
  },
];

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  test(
    'reads trips and pending memberships beyond the first backend page',
    () async {
      final offsets = <int>[];
      final client = SupabaseClient(
        'https://example.supabase.co',
        'test-key',
        httpClient: MockClient((request) async {
          expect(request.url.path, '/rest/v1/rpc/anotara_my_trips');
          final params = jsonDecode(request.body) as Map<String, dynamic>;
          final offset = params['p_offset'] as int;
          final limit = params['p_limit'] as int;
          offsets.add(offset);
          final rows = [
            for (var id = offset; id < 101 && id < offset + limit; id++)
              {
                'id': 'trip-$id',
                'group_id': 'group',
                'name': 'Trip $id',
                'status': 'upcoming',
                'starts_at': '2026-12-11T16:00:00Z',
                'ends_at': '2026-12-13T15:59:00Z',
                'my_response': id == 100 ? 'pending' : 'going',
              },
          ];
          return http.Response(
            jsonEncode(rows),
            200,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        }),
      );
      addTearDown(client.dispose);
      final repository = TripRepository.forTesting(
        itineraryBackend: ManualItineraryRepository(client),
      );

      final trips = await repository.fetchTrips();
      final summary = ScheduleRepository.buildSummary(
        trips: trips,
        invitationRows: [],
      );
      expect(offsets, [0, 100]);
      expect(summary.pendingInvites.single.id, 'trip-100');
      expect(summary.clashingInvites.single.id, 'trip-100');
      expect(summary.pendingInvites.single.dateRangeLabel, 'Dec 12 \u2013 13');
    },
  );

  group('ScheduleSummary overlap and calendar logic', () {
    test('detects partial, full, cross-month overlaps and non-overlaps', () {
      final summary = ScheduleRepository.buildSummary(
        trips: _sampleTrips(),
        invitationRows: _sampleInviteRows(),
      );

      expect(summary.goingCount, 3);
      expect(summary.pendingCount, 3);
      expect(summary.clashingInviteCount, 2);
      expect(summary.fittingInviteCount, 1);

      final baguioConflicts = summary.conflictsForPending('baguio');
      expect(baguioConflicts, hasLength(1));
      expect(baguioConflicts.first.goingTrip.id, 'siargao');
      expect(
        baguioConflicts.first.overlap,
        ScheduleDateRange(
          start: DateTime(2026, 12, 12),
          end: DateTime(2026, 12, 14),
        ),
      );
      expect(baguioConflicts.first.overlap.formatted, 'Dec 12 \u2013 14');

      expect(summary.isClashing('siquijor'), isTrue);
      expect(summary.isClashing('camiguin'), isFalse);

      // Day 13 has 1 going (Siargao) + 2 pending (Baguio + Siquijor)
      expect(summary.hasClashOnDay(DateTime(2026, 12, 13)), isTrue);
      expect(summary.pendingCountOnDay(DateTime(2026, 12, 13)), 2);
      expect(summary.tripsOnDay(DateTime(2026, 12, 13)), hasLength(3));

      // Dec 19 fits without clash
      expect(summary.hasClashOnDay(DateTime(2026, 12, 19)), isFalse);
      expect(summary.pendingCountOnDay(DateTime(2026, 12, 19)), 1);

      // Coming up excludes past completed trip, declined, and cancelled trips
      final comingUpIds = summary
          .comingUpTrips(DateTime(2026, 12, 8))
          .map((t) => t.id)
          .toList();
      expect(comingUpIds, [
        'siargao',
        'baguio',
        'siquijor',
        'camiguin',
        'bohol',
      ]);

      // Cross-month formatting check
      final bohol = summary.findById('bohol')!;
      expect(bohol.dateRangeLabel, 'Dec 28 \u2013 Jan 2');
    });

    test(
      'skips reversed schedules and does not revive answered invites',
      () async {
        var trips = _sampleTrips();
        final repo = ScheduleRepository(
          fetchTrips: () async => trips,
          fetchInvitations: () async => _sampleInviteRows(),
        );
        final initial = await repo.load();
        expect(initial.isClashing('baguio'), isTrue);

        trips = [
          for (final trip in trips)
            if (trip.id == 'baguio')
              trip.copyWith(myResponse: 'not_going')
            else if (trip.id == 'siargao')
              trip.copyWith(endsAt: DateTime(2026, 12, 1))
            else
              trip,
        ];
        final updated = await repo.load(force: true);
        expect(updated.findById('baguio'), isNull);
        expect(updated.findById('siargao'), isNull);
        expect(updated.isClashing('siquijor'), isFalse);
        expect(
          updated.fittingInvites.map((trip) => trip.id),
          contains('siquijor'),
        );
      },
    );
  });

  group('My Schedule widget flows', () {
    Future<void> pumpWidgetUnderTest(
      WidgetTester tester,
      Widget home, {
      Map<String, WidgetBuilder> routes = const {},
    }) async {
      tester.view.physicalSize = const Size(390, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(MaterialApp(home: home, routes: routes));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 250)),
      );
      await tester.pumpAndSettle();
    }

    testWidgets(
      'shows plotted availability and reloads when the month changes',
      (tester) async {
        final ranges = <(DateTime, DateTime)>[];
        final repository = ScheduleRepository(
          fetchTrips: () async => [],
          fetchInvitations: () async => [],
        );
        await pumpWidgetUnderTest(
          tester,
          MyScheduleScreen(
            repository: repository,
            initialMonth: DateTime(2026, 12),
            loadAvailableDates: (start, end) async {
              ranges.add((start, end));
              return end.month == 1 ? {DateTime(2026, 12, 13)} : {};
            },
          ),
        );

        expect(ranges.single, (DateTime(2026, 11, 29), DateTime(2027, 1)));
        expect(find.text('Usual free days'), findsNothing);
        expect(find.text('Available'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('schedule-day-2026-12-13')));
        await tester.pumpAndSettle();
        expect(
          find.text('You marked this date available in a group calendar.'),
          findsOneWidget,
        );

        tester.state<NavigatorState>(find.byType(Navigator)).pop();
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('schedule-cal-next')));
        await tester.pumpAndSettle();
        expect(ranges.last, (DateTime(2026, 12, 27), DateTime(2027, 2)));
        expect(find.text('Available'), findsNothing);
      },
    );

    testWidgets(
      'ProfileScreen renders Schedule card with invite & clash badges and navigates to MyScheduleScreen',
      (tester) async {
        final profileRepo = ProfileRepository();
        profileRepo.preferences.value = const MemberPreferences(
          activities: ['Beaches'],
        );

        final scheduleRepo = ScheduleRepository(
          fetchTrips: () async => _sampleTrips(),
          fetchInvitations: () async => _sampleInviteRows(),
        );

        await pumpWidgetUnderTest(
          tester,
          ProfileScreen(
            repository: profileRepo,
            scheduleRepository: scheduleRepo,
          ),
          routes: {
            AppRoutes.mySchedule: (_) =>
                MyScheduleScreen(repository: scheduleRepo),
          },
        );

        expect(find.text('Schedule'), findsOneWidget);
        expect(find.text('My Schedule'), findsOneWidget);
        expect(find.text('3 invites'), findsOneWidget);
        expect(find.text('2 clash'), findsOneWidget);

        await tester.tap(find.byKey(const ValueKey('profile-my-schedule')));
        await tester.pumpAndSettle();

        expect(find.byType(MyScheduleScreen), findsOneWidget);
        expect(find.text('Needs Your Reply'), findsOneWidget);
      },
    );

    testWidgets(
      'MyScheduleScreen shows banner, calendar badges, Coming Up pills, Day Sheet, and Accept anyway confirmation',
      (tester) async {
        String? respondedTripId;
        bool? respondedAccept;
        var currentTrips = _sampleTrips();

        late ScheduleRepository scheduleRepo;
        scheduleRepo = ScheduleRepository(
          fetchTrips: () async => currentTrips,
          fetchInvitations: () async => _sampleInviteRows(),
          respondToInvitation: (tripId, {required accept}) async {
            respondedTripId = tripId;
            respondedAccept = accept;
            currentTrips = [
              for (final t in currentTrips)
                if (t.id == tripId)
                  t.copyWith(myResponse: accept ? 'going' : 'not_going')
                else
                  t,
            ];
            return accept ? 'accepted' : 'declined';
          },
        );

        await pumpWidgetUnderTest(
          tester,
          MyScheduleScreen(
            repository: scheduleRepo,
            initialMonth: DateTime(2026, 12, 1),
            todayOverride: DateTime(2026, 12, 8),
          ),
        );

        expect(find.text('3 invites'), findsOneWidget);
        expect(find.text('waiting for your answer'), findsOneWidget);
        expect(find.text('2 clash with trips'), findsOneWidget);
        expect(find.text('1 fit your dates'), findsOneWidget);
        expect(find.text('Going \u00b7 3'), findsOneWidget);
        expect(find.text('Pending \u00b7 3'), findsOneWidget);
        expect(find.text('Siargao Surf Week'), findsOneWidget);
        expect(find.text('Baguio Christmas Escape'), findsOneWidget);

        // Tap Dec 13 (clashing day with 2 pending invites)
        await tester.tap(find.byKey(const ValueKey('schedule-day-2026-12-13')));
        await tester.pumpAndSettle();

        expect(find.text('Sun, Dec 13'), findsOneWidget);
        expect(find.text('1 going \u00b7 2 pending'), findsOneWidget);
        expect(
          find.textContaining('2 invites overlap Siargao Surf Week'),
          findsOneWidget,
        );

        // Tap Accept on Baguio Christmas Escape (first Accept button in day sheet)
        await tester.tap(find.text('Accept').first);
        await tester.pumpAndSettle();

        // Clashing invite confirmation modal appears
        expect(find.text('Accept anyway?'), findsOneWidget);
        expect(
          find.textContaining('books you on both trips from Dec 12'),
          findsOneWidget,
        );

        await tester.tap(find.text('Accept anyway'));
        await tester.pumpAndSettle();

        expect(respondedTripId, 'baguio');
        expect(respondedAccept, isTrue);
        expect(find.text('Joined Baguio Christmas Escape!'), findsOneWidget);
      },
    );

    testWidgets(
      'Trip Invites opens from the section and filters Clashes and Fits',
      (tester) async {
        final scheduleRepo = ScheduleRepository(
          fetchTrips: () async => _sampleTrips(),
          fetchInvitations: () async => _sampleInviteRows(),
        );

        await pumpWidgetUnderTest(
          tester,
          MyScheduleScreen(
            repository: scheduleRepo,
            initialMonth: DateTime(2026, 12, 1),
            todayOverride: DateTime(2026, 12, 8),
          ),
        );

        await tester.tap(find.text('Needs Your Reply'));
        await tester.pumpAndSettle();

        expect(find.byType(TripInvitesScreen), findsOneWidget);
        expect(find.text('Waiting on You'), findsOneWidget);
        expect(find.text('Clashes 2'), findsOneWidget);
        expect(find.text('Fits 1'), findsOneWidget);
        expect(find.text('All 3'), findsNothing);

        // Initially on Clashes tab: Baguio + Siquijor visible, Camiguin hidden
        expect(find.text('Baguio Christmas Escape'), findsOneWidget);
        expect(find.text('Camiguin Weekend'), findsNothing);

        // The tile's padding opens the invitation details too.
        final invite = find.byKey(const ValueKey('schedule-invite-baguio'));
        await tester.tapAt(tester.getTopLeft(invite) + const Offset(4, 4));
        await tester.pumpAndSettle();
        expect(find.byType(BottomSheet), findsOneWidget);
        tester.state<NavigatorState>(find.byType(Navigator)).pop();
        await tester.pumpAndSettle();

        await tester.tap(find.text('Fits 1'));
        await tester.pumpAndSettle();

        expect(find.text('Camiguin Weekend'), findsOneWidget);
        expect(find.text('Baguio Christmas Escape'), findsNothing);

        // Tap "See on calendar" pops back to MyScheduleScreen
        await tester.tap(find.text('See on calendar'));
        await tester.pumpAndSettle();

        expect(find.byType(MyScheduleScreen), findsOneWidget);
        expect(find.text('December 2026'), findsOneWidget);
      },
    );
  });
}
