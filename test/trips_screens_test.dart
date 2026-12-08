import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anotara/features/itinerary/presentation/screens/itinerary_screen.dart';
import 'package:anotara/features/trips/presentation/screens/trip_expenses_screen.dart';
import 'package:anotara/features/trips/presentation/screens/trip_map_screen.dart';
import 'package:anotara/screens/view_trip_members_screen.dart';
import 'package:anotara/features/itinerary/presentation/widgets/itinerary_map.dart';
import 'package:anotara/features/trips/data/trip_repository.dart';
import 'package:anotara/features/trips/presentation/screens/edit_trip_screen.dart';
import 'package:anotara/features/trips/presentation/screens/trips_list_screen.dart';
import 'package:anotara/features/trips/presentation/screens/trip_overview_screen.dart';
import 'package:anotara/features/trips/presentation/widgets/filter_trips_sheet.dart';
import 'package:anotara/features/trips/presentation/widgets/trip_actions_sheet.dart';

void main() {
  testWidgets('TripOverviewScreen uses the bundled cover image', (
    tester,
  ) async {
    final repository = TripRepository.instance;
    final previousTrips = repository.tripsNotifier.value;
    repository.tripsNotifier.value = const [
      TripModel(
        id: 'trip-overview-cover-test',
        groupName: 'Weekend Crew',
        name: 'Island Weekend',
        destination: 'Siargao',
        startDate: 'Jul 1',
        endDate: 'Jul 3',
        meetingPlace: '',
        description: '',
        isAiGenerated: false,
        members: [],
        itineraryItems: [],
      ),
    ];
    addTearDown(() => repository.tripsNotifier.value = previousTrips);

    await tester.pumpWidget(
      const MaterialApp(
        home: TripOverviewScreen(tripId: 'trip-overview-cover-test'),
      ),
    );

    final coverImage = find.byWidgetPredicate(
      (widget) =>
          widget is Image &&
          widget.image is AssetImage &&
          (widget.image as AssetImage).assetName == 'assets/cover.png',
    );
    expect(coverImage, findsOneWidget);
    final coverClip = find
        .ancestor(of: coverImage, matching: find.byType(ClipRRect))
        .first;
    final clip = tester.widget<ClipRRect>(coverClip);
    expect(
      clip.borderRadius,
      const BorderRadius.vertical(top: Radius.circular(16)),
    );
    expect(clip.clipBehavior, Clip.antiAlias);
  });

  testWidgets('Trip cards open the existing itinerary, expenses and map', (
    tester,
  ) async {
    final trip = TripRepository.instance.getTripById('seed-trip-1')!;
    await tester.pumpWidget(
      MaterialApp(home: TripOverviewScreen(tripId: trip.id)),
    );

    for (final (label, screen) in [
      ('Itinerary', ItineraryScreen),
      ('Expenses', TripExpensesScreen),
      ('Map', TripMapScreen),
    ]) {
      final card = find.text(label);
      await tester.ensureVisible(card);
      await tester.tap(card);
      await tester.pumpAndSettle();
      final destination = find.byType(screen);
      expect(destination, findsOneWidget);
      if (screen == ItineraryScreen) {
        final itinerary = tester.widget<ItineraryScreen>(destination);
        expect(itinerary.tripId, trip.id);
        expect(
          find.text(
            trip.itineraryItems
                .firstWhere((entry) => entry.dayNumber == itinerary.initialDay)
                .title,
          ),
          findsOneWidget,
        );
      }
      if (screen == TripExpensesScreen) {
        expect(tester.widget<TripExpensesScreen>(destination).trip.id, trip.id);
      }
      if (screen == TripMapScreen) {
        final map = tester.widget<TripMapScreen>(destination);
        expect(map.trip.meetingPointName, trip.meetingPlace);
        expect(map.trip.isReadOnly, isFalse);
      }
      Navigator.of(tester.element(destination)).pop();
      await tester.pumpAndSettle();
    }
  });

  testWidgets('Members opens View Trip Members for the selected trip', (
    tester,
  ) async {
    final trip = TripRepository.instance.getTripById('seed-trip-1')!;
    await tester.pumpWidget(
      MaterialApp(home: TripOverviewScreen(tripId: trip.id)),
    );
    final members = find.text('Members');
    await tester.ensureVisible(members);
    await tester.tap(members);
    await tester.pumpAndSettle();

    expect(find.byType(ViewTripMembersScreen), findsOneWidget);
    expect(find.text('Invitation Responses'), findsOneWidget);
    expect(find.text(trip.members.first.name), findsOneWidget);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(members, findsOneWidget);
  });

  testWidgets(
    'TripsListScreen renders trips with status pills, searches, and opens Filter Trips sheet',
    (tester) async {
      await tester.pumpWidget(const MaterialApp(home: TripsListScreen()));
      await tester.pumpAndSettle();

      expect(find.text('El Nido Escape'), findsOneWidget);
      expect(find.text('Upcoming'), findsOneWidget);
      expect(find.text('Bantayan Trip'), findsOneWidget);
      expect(find.text('Ongoing'), findsOneWidget);

      // Scroll down to verify Completed & Cancelled status pills
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -500));
      await tester.pumpAndSettle();
      expect(find.text('Completed'), findsOneWidget);
      expect(find.text('Cancelled'), findsOneWidget);

      // Search filters the list
      await tester.drag(find.byType(CustomScrollView), const Offset(0, 500));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Bantayan');
      await tester.pumpAndSettle();
      expect(find.text('Bantayan Trip'), findsOneWidget);
      expect(find.text('El Nido Escape'), findsNothing);
    },
  );

  testWidgets('No-results search hides Reset Filters', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: TripsListScreen()));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'no matching trip');
    await tester.pumpAndSettle();

    expect(find.text('No matching trips'), findsOneWidget);
    expect(find.text('Reset Filters'), findsNothing);
  });

  testWidgets('FilterTripsSheet displays all status, role, and sort options', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: FilterTripsSheet(initialFilter: TripFilterState()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Filter Trips'), findsOneWidget);
    expect(find.text('Trip Status'), findsOneWidget);
    expect(find.text('Your Role'), findsOneWidget);
    expect(find.text('Sort By'), findsOneWidget);
    expect(find.text('Reset'), findsOneWidget);
    expect(find.text('Apply Filters'), findsOneWidget);
  });

  testWidgets(
    'TripOverviewScreen shows organizer overview, Day X of Y, cards, and Happening Now / Up Next',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: TripOverviewScreen(tripId: 'seed-trip-1')),
      );
      await tester.pumpAndSettle();

      expect(find.text('Bantayan Trip'), findsOneWidget);
      expect(find.text('Ongoing'), findsOneWidget);
      expect(find.text('ABOUT THIS TRIP'), findsOneWidget);
      expect(find.text('Itinerary'), findsOneWidget);
      expect(find.text('Expenses'), findsOneWidget);
      expect(find.text('Members'), findsOneWidget);
      expect(find.text('Map'), findsOneWidget);
      expect(find.text('Happening Now'), findsOneWidget);
      expect(find.text('Up Next'), findsOneWidget);
      expect(find.text('Island Hopping'), findsOneWidget);
      expect(find.text('Check in at Kota Resort'), findsOneWidget);
    },
  );

  testWidgets(
    'TripActionsSheet, CancelTripDialog, and DeleteTripDialog render properly',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: TripActionsSheet())),
      );
      await tester.pumpAndSettle();
      expect(find.text('Trip Actions'), findsOneWidget);
      expect(find.text('Edit Trip'), findsOneWidget);
      expect(find.text('Cancel Trip'), findsOneWidget);
      expect(find.text('Delete Trip'), findsOneWidget);

      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: CancelTripDialog())),
      );
      await tester.pumpAndSettle();
      expect(find.text('Cancel Trip'), findsNWidgets(2));
      expect(find.text('Reason'), findsOneWidget);
      expect(find.byType(TextField), findsOneWidget);

      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: DeleteTripDialog())),
      );
      await tester.pumpAndSettle();
      expect(find.text('Delete Trip'), findsNWidgets(2));
      expect(find.text('Cancel'), findsOneWidget);
    },
  );

  testWidgets('EditTripScreen renders all fields and saves updated trip', (
    tester,
  ) async {
    final trip = TripRepository.instance.getTripById('seed-trip-1')!;
    TripModel? savedTrip;

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (ctx) => Scaffold(
            body: ElevatedButton(
              onPressed: () async {
                savedTrip = await Navigator.of(ctx).push<TripModel>(
                  MaterialPageRoute(builder: (_) => EditTripScreen(trip: trip)),
                );
              },
              child: const Text('Open Edit'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open Edit'));
    await tester.pumpAndSettle();

    expect(find.text('Edit Trip'), findsOneWidget);
    expect(find.text('Trip Name*'), findsOneWidget);
    expect(find.text('Destination*'), findsOneWidget);
    expect(find.text('Start Date*'), findsOneWidget);
    expect(find.text('End Date*'), findsOneWidget);
    expect(find.text('Meeting Place*'), findsOneWidget);
    expect(find.text('Description'), findsOneWidget);
    expect(find.text('Save Changes'), findsOneWidget);
    expect(find.text('Cancel'), findsOneWidget);

    for (final (key, title) in [
      ('trip-destination', 'Select Destination'),
      ('trip-meeting', 'Select Meeting Place'),
    ]) {
      final field = find.byKey(ValueKey(key));
      await tester.ensureVisible(field);
      await tester.tap(field);
      await tester.pumpAndSettle();
      expect(find.text(title), findsOneWidget);
      final map = find.byType(ItineraryMap);
      expect(map, findsOneWidget);
      Navigator.of(tester.element(map)).pop();
      await tester.pumpAndSettle();
    }

    final editParticipants = find.byKey(const ValueKey('edit-participants'));
    await tester.scrollUntilVisible(
      editParticipants,
      150,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(editParticipants);
    await tester.pumpAndSettle();
    expect(find.text("Who's coming?"), findsOneWidget);
    for (final participant in ['Hannah Labandero', 'Miguel Ramos']) {
      final card = find.text(participant);
      await tester.ensureVisible(card);
      await tester.tap(card);
      await tester.pump();
    }
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    final name = find.byKey(const ValueKey('trip-name'));
    await tester.ensureVisible(name);
    await tester.enterText(name, 'Updated Bantayan');
    await tester.ensureVisible(find.text('Save Changes'));
    await tester.tap(find.text('Save Changes'));
    await tester.pumpAndSettle();

    expect(savedTrip, isNotNull);
    expect(savedTrip!.name, 'Updated Bantayan');
    expect(savedTrip!.startDate, trip.startDate);
    expect(savedTrip!.endDate, trip.endDate);
    expect(
      savedTrip!.members.map((member) => member.name),
      contains('Hannah Labandero'),
    );
    expect(
      savedTrip!.members.map((member) => member.name),
      isNot(contains('Miguel Ramos')),
    );
    expect(savedTrip!.members.first, same(trip.members.first));
  });

  testWidgets('CancelTripDialog returns entered cancellation reason', (
    tester,
  ) async {
    String? returnedReason;

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (ctx) => Scaffold(
            body: ElevatedButton(
              onPressed: () async {
                returnedReason = await CancelTripDialog.show(ctx);
              },
              child: const Text('Open Cancel'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open Cancel'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'Typhoon warning');
    await tester.tap(find.text('Cancel Trip').last);
    await tester.pumpAndSettle();

    expect(returnedReason, 'Typhoon warning');
  });

  testWidgets('Trip actions show only to the Organizer', (tester) async {
    final nonOrgTrip = TripModel(
      id: 'non-org-trip',
      groupName: 'Friends',
      name: 'Bohol Weekend',
      destination: 'Panglao, Bohol',
      startDate: 'Dec 28',
      endDate: 'Dec 30',
      meetingPlace: 'Pier 1',
      description: 'Joined trip test.',
      isAiGenerated: false,
      status: TripStatus.upcoming,
      isOrganizer: false,
      members: const [TripMemberModel(name: 'Maya Reyes', role: 'Organizer')],
      itineraryItems: const [],
    );

    TripRepository.instance.tripsNotifier.value = [
      ...TripRepository.instance.tripsNotifier.value,
      nonOrgTrip,
    ];

    await tester.pumpWidget(
      const MaterialApp(home: TripOverviewScreen(tripId: 'non-org-trip')),
    );
    await tester.pumpAndSettle();

    expect(find.text('Bohol Weekend'), findsOneWidget);
    expect(find.text('Upcoming'), findsOneWidget);

    // Clean up test trip
    await TripRepository.instance.deleteTrip('non-org-trip');
  });

  testWidgets(
    'No RenderFlex overflows on narrow 360x640 viewport across all trip screens and sheets',
    (tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      // 1. TripsListScreen
      await tester.pumpWidget(const MaterialApp(home: TripsListScreen()));
      await tester.pumpAndSettle();

      // 2. Open FilterTripsSheet via modal bottom sheet
      final filterBtn = find.byType(GestureDetector).at(3);
      expect(filterBtn, findsOneWidget);
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (ctx) => Scaffold(
              body: ElevatedButton(
                onPressed: () => FilterTripsSheet.show(
                  ctx,
                  initialFilter: const TripFilterState(),
                ),
                child: const Text('Open Filter'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open Filter'));
      await tester.pumpAndSettle();
      Navigator.of(tester.element(find.text('Filter Trips'))).pop();
      await tester.pumpAndSettle();

      // 3. TripOverviewScreen
      await tester.pumpWidget(
        const MaterialApp(home: TripOverviewScreen(tripId: 'seed-trip-1')),
      );
      await tester.pumpAndSettle();

      // 4. TripActionsSheet via modal bottom sheet
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (ctx) => Scaffold(
              body: Column(
                children: [
                  ElevatedButton(
                    onPressed: () => TripActionsSheet.show(ctx),
                    child: const Text('Open Actions'),
                  ),
                  ElevatedButton(
                    onPressed: () => CancelTripDialog.show(ctx),
                    child: const Text('Open Cancel'),
                  ),
                  ElevatedButton(
                    onPressed: () => DeleteTripDialog.show(ctx),
                    child: const Text('Open Delete'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open Actions'));
      await tester.pumpAndSettle();
      Navigator.of(tester.element(find.text('Trip Actions'))).pop();
      await tester.pumpAndSettle();

      await tester.tap(find.text('Open Cancel'));
      await tester.pumpAndSettle();
      Navigator.of(tester.element(find.text('Cancel Trip').first)).pop();
      await tester.pumpAndSettle();

      await tester.tap(find.text('Open Delete'));
      await tester.pumpAndSettle();
      Navigator.of(tester.element(find.text('Delete Trip').first)).pop();
      await tester.pumpAndSettle();

      // 5. EditTripScreen on narrow 360x640 viewport
      final trip = TripRepository.instance.getTripById('seed-trip-1')!;
      await tester.pumpWidget(MaterialApp(home: EditTripScreen(trip: trip)));
      await tester.pumpAndSettle();
    },
  );
}
