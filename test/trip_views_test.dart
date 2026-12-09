import 'package:anotara/components/atoms/app_button.dart';
import 'package:anotara/components/atoms/app_icon.dart';
import 'package:anotara/components/atoms/app_switch.dart';
import 'package:anotara/components/organisms/trip_members_summary_card.dart';
import 'package:anotara/screens/view_trip_members_screen.dart';
import 'package:anotara/features/trips/data/trip_detail_data.dart';
import 'package:anotara/features/trips/data/trip_expense_repository.dart';
import 'package:anotara/features/trips/data/trip_repository.dart'
    show TripDaySchedule, TripModel;
import 'package:anotara/features/trips/data/trip_repository.dart' as repository;
import 'package:anotara/features/trips/domain/trip_view_models.dart';
import 'package:anotara/features/trips/presentation/screens/trip_edit_expense_screen.dart';
import 'package:anotara/features/trips/presentation/screens/trip_expense_settlements_screen.dart';
import 'package:anotara/features/trips/presentation/screens/trip_expenses_screen.dart';
import 'package:anotara/features/trips/presentation/screens/trip_itinerary_readonly_screen.dart';
import 'package:anotara/features/trips/presentation/screens/trip_map_screen.dart';
import 'package:anotara/features/trips/presentation/screens/trip_members_screen.dart';
import 'package:anotara/features/trips/presentation/screens/completed_trip_screen.dart';
import 'package:anotara/features/trips/presentation/screens/cancelled_trip_screen.dart';
import 'package:anotara/features/trips/presentation/screens/trips_list_screen.dart';
import 'package:anotara/features/trips/presentation/widgets/trip_list_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iconsax/iconsax.dart';

class _TestTripExpenses extends TripExpenseRepository {
  _TestTripExpenses(this.tripId, {this.empty = false});

  final String tripId;
  final bool empty;
  static const _member = TripExpenseSettlement(
    id: 'member',
    memberName: 'Alex',
    isCurrentUser: true,
    amount: 0,
    isSettled: false,
  );
  final _expenses = [
    for (final title in ['Seafood dinner', 'Ferry tickets', 'Settled taxi'])
      TripExpenseItem(
        id: title,
        dayNumber: 2,
        category: title == 'Seafood dinner' ? 'Food' : 'Transport',
        title: title,
        canEdit: title != 'Settled taxi',
        totalAmount: 100,
        paidByName: 'Alex',
        settlements: [_member],
      ),
  ];

  @override
  Future<TripExpenseData> load(String id) async {
    expect(id, tripId);
    return (
      eligibleMembers: [_member],
      expenses: empty ? <TripExpenseItem>[] : List.of(_expenses),
      requiresMigration: false,
    );
  }

  @override
  Future<void> delete(String id) async {
    expect(id, isNot('Settled taxi'));
    _expenses.removeWhere((expense) => expense.id == id);
  }

  @override
  Future<void> save(
    String id,
    TripExpenseItem expense, {
    required bool isNew,
  }) async {
    expect(id, tripId);
    expect(isNew, isTrue);
    expect(expense.paidById, _member.id);
    expect(expense.isCustomSplit, isTrue);
    expect(expense.category, 'Food');
    expect(expense.settlements.single.amount, expense.totalAmount);
    _expenses.add(expense);
  }
}

void main() {
  testWidgets('cancelled member sees only the status and existing expenses', (
    tester,
  ) async {
    final trip = TripDetailData.cancelledSample();
    await tester.pumpWidget(
      MaterialApp(
        home: CancelledTripScreen(
          trip: trip,
          canManage: false,
          expenseRepository: _TestTripExpenses(trip.id),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('This trip is off'), findsOneWidget);
    expect(find.text('Itinerary'), findsNothing);
    expect(find.text('Members'), findsNothing);
    expect(find.text('Map'), findsNothing);
    expect(find.byTooltip('Leave trip'), findsNothing);
    final button = find.text('View Expenses');
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(find.byType(TripExpensesScreen), findsOneWidget);
    expect(find.text('Add Expense'), findsNothing);
    await tester.tap(find.byIcon(Iconsax.arrow_right_3));
    await tester.pumpAndSettle();
    expect(find.text('Seafood dinner'), findsOneWidget);
  });

  testWidgets('cancelled member without expenses has no expense link', (
    tester,
  ) async {
    final trip = tripDetailData(
      const TripModel(
        id: 'cancelled-empty',
        groupName: 'Weekend Crew',
        name: 'Cancelled trip',
        destination: 'Bantayan',
        startDate: 'Jul 1',
        endDate: 'Jul 3',
        meetingPlace: '',
        description: '',
        isAiGenerated: false,
        status: repository.TripStatus.cancelled,
        isOrganizer: false,
        members: [],
        itineraryItems: [],
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: CancelledTripScreen(
          trip: trip,
          canManage: false,
          expenseRepository: _TestTripExpenses(trip.id, empty: true),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Weekend Crew'), findsOneWidget);
    expect(find.text('This trip is off'), findsOneWidget);
    expect(find.text('View Expenses'), findsNothing);
    expect(find.text('Existing Expenses'), findsNothing);
    expect(find.text('Expenses'), findsNothing);
  });

  testWidgets('completed member has no map access or expense editing', (
    tester,
  ) async {
    final trip = TripDetailData.completedSample();
    await tester.pumpWidget(
      MaterialApp(home: CompletedTripScreen(trip: trip, canManage: false)),
    );
    await tester.tap(find.text('Map'));
    await tester.pumpAndSettle();
    expect(find.byType(TripMapScreen), findsNothing);
    await tester.tap(find.text('Itinerary'));
    await tester.pumpAndSettle();
    expect(find.byType(TripItineraryReadOnlyScreen), findsOneWidget);
    await tester.tap(find.byIcon(Iconsax.arrow_left));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Expenses'));
    await tester.pumpAndSettle();
    expect(find.text('Add Expense'), findsNothing);
  });

  testWidgets('completed member sees members without response statistics', (
    tester,
  ) async {
    final trip = TripDetailData.completedSample();
    await tester.pumpWidget(
      MaterialApp(home: CompletedTripScreen(trip: trip, canManage: false)),
    );
    expect(find.byTooltip('Leave trip'), findsNothing);
    await tester.tap(find.text('Members'));
    await tester.pumpAndSettle();
    expect(find.byType(ViewTripMembersScreen), findsOneWidget);
    expect(find.byType(TripMembersSummaryCard), findsNothing);
    expect(find.text('Invitation Responses'), findsNothing);
  });

  testWidgets('Trips cards use the bundled cover image', (tester) async {
    const trip = TripModel(
      id: 'trip-cover-test',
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
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TripListCard(trip: trip, onTap: () {}),
        ),
      ),
    );

    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is Image &&
            widget.image is AssetImage &&
            (widget.image as AssetImage).assetName == 'assets/cover.png',
      ),
      findsOneWidget,
    );
    final groupPill = find.text('Weekend Crew');
    expect(groupPill, findsOneWidget);
    expect(
      tester.getTopLeft(groupPill).dy,
      lessThan(tester.getTopLeft(find.text('Island Weekend')).dy),
    );
  });

  testWidgets('Expense flow at the reference phone size', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(375, 812);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final trip = TripModel(
      id: 'expense-trip',
      name: 'Island Weekend',
      groupName: 'Weekend Crew',
      destination: 'Siargao',
      startDate: 'Jul 1',
      endDate: 'Jul 3',
      startsAt: DateTime(2026, 7, 1),
      endsAt: DateTime(2026, 7, 3),
      meetingPlace: '',
      description: '',
      isAiGenerated: false,
      members: const [],
      itineraryItems: const [],
      days: const [
        TripDaySchedule(dayNumber: 1, dateLabel: 'Jul 1'),
        TripDaySchedule(dayNumber: 2, dateLabel: 'Jul 2'),
        TripDaySchedule(dayNumber: 3, dateLabel: 'Jul 3'),
      ],
    );
    await tester.pumpWidget(
      MaterialApp(
        home: TripExpensesScreen(
          trip: tripDetailData(trip),
          repository: _TestTripExpenses(trip.id),
        ),
      ),
    );

    await tester.pumpAndSettle();
    expect(find.text('No expenses yet'), findsOneWidget);
    expect(
      find.byWidgetPredicate(
        (widget) => widget is AppIcon && widget.icon == Iconsax.wallet_25,
      ),
      findsOneWidget,
    );
    expect(find.text('No day assigned'), findsNothing);
    expect(find.text('Add Expense'), findsOneWidget);
    await tester.tap(find.byIcon(Iconsax.arrow_right_3));
    await tester.pumpAndSettle();
    expect(find.text('Seafood dinner'), findsOneWidget);
    expect(find.text('Ferry tickets'), findsOneWidget);
    await tester.tap(find.byIcon(Iconsax.arrow_left_2));
    await tester.pumpAndSettle();

    final add = find.text('Add Expense');
    await tester.ensureVisible(add);
    await tester.tap(add);
    await tester.pumpAndSettle();
    expect(
      find.byWidgetPredicate(
        (widget) => widget is AppIcon && widget.icon == Iconsax.bag_25,
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('Food'));
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(find.byType(TripEditExpenseScreen), findsOneWidget);
    await tester.enterText(find.byType(TextField).at(0), 'Snacks');
    await tester.enterText(find.byType(TextField).at(1), '300');
    final custom = find.text('Custom Split');
    await tester.scrollUntilVisible(
      custom,
      150,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(custom);
    await tester.pumpAndSettle();
    final allocation = find.byKey(
      const Key('custom_split_amount_field_member'),
    );
    await tester.enterText(allocation, '299.99');
    await tester.pumpAndSettle();
    final save = find.byKey(const Key('save_expense_changes_button'));
    await tester.scrollUntilVisible(
      save,
      240,
      scrollable: find.byType(Scrollable).first,
    );
    expect(tester.widget<AppButton>(save).onPressed, isNull);
    expect(
      find.text('Custom shares must add up to the expense total.'),
      findsOneWidget,
    );
    await tester.enterText(allocation, '300.00');
    await tester.pumpAndSettle();
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(find.text('Expense Added!'), findsOneWidget);
    expect(
      find.byWidgetPredicate(
        (widget) => widget is AppIcon && widget.icon == Iconsax.wallet_add_15,
      ),
      findsOneWidget,
    );
    await tester.tap(find.widgetWithText(AppButton, 'View Expenses'));
    await tester.pumpAndSettle();
    expect(find.text('Snacks'), findsOneWidget);
    expect(find.text('No expenses yet'), findsNothing);

    await tester.tap(find.byIcon(Iconsax.arrow_right_3).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Filter'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Transport').last);
    await tester.pumpAndSettle();
    expect(find.text('Seafood dinner'), findsNothing);
    await tester.tap(find.text('Filter'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('All categories'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Select'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Select All'));
    await tester.pumpAndSettle();
    expect(find.text('2 selected'), findsOneWidget);
    expect(find.byIcon(Iconsax.lock_15), findsOneWidget);
    await tester.tap(find.text('Delete (2)'));
    await tester.pumpAndSettle();
    expect(find.text('Delete Expenses'), findsOneWidget);
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(find.text('Seafood dinner'), findsNothing);
    expect(find.text('Ferry tickets'), findsNothing);
    expect(find.text('Settled taxi'), findsOneWidget);
  });

  testWidgets(
    'Trips opens different screens for completed and cancelled trips',
    (tester) async {
      final notifier = repository.TripRepository.instance.tripsNotifier;
      final previousTrips = notifier.value;
      addTearDown(() => notifier.value = previousTrips);
      notifier.value = [
        for (final (title, status) in [
          ('Siargao Surf Trip', repository.TripStatus.completed),
          ('Baguio Pine Retreat', repository.TripStatus.cancelled),
        ])
          TripModel(
            id: title,
            name: title,
            groupName: 'Friends',
            destination: 'Philippines',
            startDate: 'Jul 1',
            endDate: 'Jul 3',
            meetingPlace: '',
            description: '',
            isAiGenerated: false,
            status: status,
            members: const [],
            itineraryItems: const [],
          ),
      ];
      await tester.pumpWidget(const MaterialApp(home: TripsListScreen()));
      for (final (title, screen) in [
        ('Siargao Surf Trip', CompletedTripScreen),
        ('Baguio Pine Retreat', CancelledTripScreen),
      ]) {
        final trip = find.text(title);
        await tester.enterText(
          find.byType(TextField).first,
          title.split(' ').first,
        );
        await tester.pumpAndSettle();
        await tester.ensureVisible(trip);
        await tester.tap(trip);
        await tester.pumpAndSettle();
        final overview = find.byType(screen);
        expect(overview, findsOneWidget);
        expect(find.text(title), findsOneWidget);
        expect(
          find.text('This trip is off'),
          screen == CancelledTripScreen ? findsOneWidget : findsNothing,
        );
        Navigator.of(tester.element(overview)).pop();
        await tester.pumpAndSettle();
      }
    },
  );

  testWidgets(
    'Trip Map requires a session and never substitutes sample markers',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: TripMapScreen(trip: TripDetailData.activeMapSample()),
        ),
      );

      expect(find.text('Trip Map'), findsOneWidget);
      expect(find.text('Share my live location'), findsOneWidget);
      expect(find.text('0 sharing'), findsOneWidget);
      expect(find.byKey(const Key('trip_map_member_count')), findsNothing);
      expect(
        find.text('Sign in to view this trip’s live map.'),
        findsOneWidget,
      );
      expect(
        tester.widget<AppSwitch>(find.byType(AppSwitch)).isDisabled,
        isTrue,
      );
    },
  );

  testWidgets(
    'Completed Trip Overview has delete icon, defaults View Itinerary to Day 1, and opens Members',
    (tester) async {
      final completed = TripDetailData.completedSample();

      await tester.pumpWidget(
        MaterialApp(home: CompletedTripScreen(trip: completed)),
      );

      expect(find.text('Completed'), findsOneWidget);
      expect(find.text('Bantayan Trip'), findsOneWidget);
      expect(find.byKey(const Key('delete_trip_button')), findsOneWidget);

      // Navigate to View Itinerary and verify Day 1 is displayed by default
      await tester.tap(find.text('Itinerary'));
      await tester.pumpAndSettle();

      expect(find.byType(TripItineraryReadOnlyScreen), findsOneWidget);
      expect(find.text('Day 1 of 3'), findsOneWidget);

      // Return to Overview and navigate to Members
      await tester.tap(find.byIcon(Iconsax.arrow_left));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Members'));
      await tester.pumpAndSettle();

      expect(find.byType(TripMembersScreen), findsOneWidget);
      expect(find.text('members responded'), findsOneWidget);
    },
  );

  testWidgets(
    'Cancelled Trip Overview has delete icon, edit icon on cancelled card, Day 1 itinerary, and Members label',
    (tester) async {
      final cancelled = TripDetailData.cancelledSample();

      await tester.pumpWidget(
        MaterialApp(home: CancelledTripScreen(trip: cancelled)),
      );

      expect(find.text('Cancelled'), findsOneWidget);
      expect(find.text('This trip is off'), findsOneWidget);
      expect(find.byKey(const Key('delete_trip_button')), findsOneWidget);
      expect(
        find.byKey(const Key('edit_cancelled_announcement_button')),
        findsOneWidget,
      );

      // Tap edit icon on cancelled card and verify Edit Cancellation Reason modal
      await tester.ensureVisible(
        find.byKey(const Key('edit_cancelled_announcement_button')),
      );
      await tester.tap(
        find.byKey(const Key('edit_cancelled_announcement_button')),
      );
      await tester.pumpAndSettle();

      expect(find.text('Edit Cancellation Reason'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      // Navigate to View Itinerary and verify Day 1 is displayed by default
      await tester.ensureVisible(find.text('Itinerary'));
      await tester.tap(find.text('Itinerary'));
      await tester.pumpAndSettle();

      expect(find.byType(TripItineraryReadOnlyScreen), findsOneWidget);
      expect(find.text('Day 1 of 3'), findsOneWidget);

      await tester.tap(find.byIcon(Iconsax.arrow_left));
      await tester.pumpAndSettle();

      // Navigate to Members
      await tester.tap(find.text('Members'));
      await tester.pumpAndSettle();

      expect(find.byType(TripMembersScreen), findsOneWidget);
      expect(
        find.text('members responded before trip was cancelled'),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'Member Settlements shows only Settled / Mark as Settled, confirms via modal, locks Settled, and opens Edit Expense screens',
    (tester) async {
      final completed = TripDetailData.completedSample();

      await tester.pumpWidget(
        MaterialApp(
          home: TripExpenseSettlementsScreen(
            expense: completed.expenses.first,
            tripStatus: completed.status,
            availableTripMembers: [
              ...completed.expenses.first.settlements,
              for (final (id, name, handle) in [
                ('marco', 'Marco Reyes', '@marco.r'),
                ('jessa', 'Jessa Cruz', '@jessa.c'),
                ('nico', 'Nico Tan', '@nico.t'),
              ])
                TripExpenseSettlement(
                  id: 'trip-mem-$id',
                  memberName: name,
                  username: handle,
                  amount: 0,
                  isSettled: false,
                ),
            ],
          ),
        ),
      );

      expect(find.text('View Expense Details'), findsOneWidget);
      expect(find.text('Member settlements'), findsOneWidget);

      // No "Paid" status should exist; only "Settled" and "Mark as Settled"
      expect(find.text('Paid'), findsNothing);
      expect(find.text('Settled'), findsNWidgets(2)); // Lizzie + Hannah
      expect(
        find.text('Mark as Settled'),
        findsNWidgets(3),
      ); // Olivia, Elle, Izzie

      // Tapping an already-Settled pill does nothing
      await tester.tap(find.text('Settled').first);
      await tester.pumpAndSettle();
      expect(find.text('Confirm Settlement'), findsNothing);
      expect(find.text('Settled'), findsNWidgets(2));

      // Tapping "Mark as Settled" opens the confirmation modal with expected values
      await tester.tap(find.text('Mark as Settled').first);
      await tester.pumpAndSettle();

      expect(
        find.text(
          "Confirm that you've received ₱120.00 from Olivia for the Balut expense.",
        ),
        findsOneWidget,
      );
      expect(
        find.text(
          'After confirmation, your remaining amount to receive will be ₱240.00.',
        ),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('confirm_settlement_button')),
        findsOneWidget,
      );

      // Confirm settlement
      await tester.tap(find.byKey(const Key('confirm_settlement_button')));
      await tester.pumpAndSettle();

      expect(find.text('Settled'), findsNWidgets(3));
      expect(find.text('Mark as Settled'), findsNWidgets(2));
      expect(find.text('₱240.00'), findsOneWidget);

      // Top-right Edit button is present in the header and navigates to Edit Expense screen
      expect(find.byKey(const Key('edit_expense_button')), findsOneWidget);
      expect(find.text('Edit'), findsOneWidget);
      await tester.tap(find.byKey(const Key('edit_expense_button')));
      await tester.pumpAndSettle();

      expect(find.byType(TripEditExpenseScreen), findsOneWidget);
      expect(find.text('Edit Expense'), findsOneWidget);
      expect(find.text('Expense Details'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Split among'),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Split among'), findsOneWidget);

      // Open Add Members modal and verify expense mockup elements
      final addMember = find.byKey(const Key('split_among_add_button'));
      await Scrollable.ensureVisible(tester.element(addMember), alignment: 0.4);
      await tester.pumpAndSettle();
      await tester.tap(addMember);
      await tester.pumpAndSettle();

      expect(find.text('Add Members'), findsOneWidget);
      expect(
        find.text('Choose trip members to include in this expense.'),
        findsOneWidget,
      );
      expect(find.text('Available to add'), findsOneWidget);
      expect(find.text('0 selected'), findsOneWidget);
      expect(find.text('Marco Reyes'), findsOneWidget);
      expect(find.text('@marco.r'), findsOneWidget);
      expect(find.text('Jessa Cruz'), findsOneWidget);
      expect(find.text('Nico Tan'), findsOneWidget);
      expect(
        find.text('Only members of this trip can be added.'),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('cancel_add_members_button')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('confirm_add_members_button')),
        findsOneWidget,
      );

      // Focus search field, filter & clear, select Marco Reyes -> "1 selected", then tap Add
      await tester.tap(find.byKey(const Key('add_members_search_field')));
      await tester.pump();
      await tester.enterText(
        find.byKey(const Key('add_members_search_field')),
        'Marco',
      );
      await tester.pump();
      expect(find.text('Marco Reyes'), findsOneWidget);
      expect(find.text('Jessa Cruz'), findsNothing);

      await tester.enterText(
        find.byKey(const Key('add_members_search_field')),
        '',
      );
      await tester.pump();
      expect(find.text('Jessa Cruz'), findsOneWidget);

      await tester.tap(find.byKey(const Key('add_member_tile_trip-mem-marco')));
      await tester.pumpAndSettle();
      expect(find.text('1 selected'), findsOneWidget);

      // Keep search field focused while closing via Add to verify controller stays alive during exit animation
      await tester.tap(find.byKey(const Key('add_members_search_field')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('confirm_add_members_button')));
      await tester.pump(const Duration(milliseconds: 120));
      await tester.pump(const Duration(milliseconds: 80));
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('Split method'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Split method'), findsOneWidget);
      expect(find.text('Split Equally'), findsOneWidget);
      expect(find.text('Custom Split'), findsOneWidget);
      expect(find.text('Marco Reyes'), findsOneWidget);

      // Switch to Custom Split and verify static peso sign + Assigned & Remaining cards
      await tester.tap(find.text('Custom Split'));
      await tester.pumpAndSettle();

      // Static peso prefix exists separately while TextField holds only numeric value
      expect(
        find.byKey(const Key('custom_split_peso_prefix_set-1')),
        findsOneWidget,
      );
      final firstSplitField = tester.widget<TextField>(
        find.byKey(const Key('custom_split_amount_field_set-1')),
      );
      expect(firstSplitField.controller?.text, '100.00');

      // Clearing the numeric input keeps the static peso sign intact
      await tester.enterText(
        find.byKey(const Key('custom_split_amount_field_set-1')),
        '',
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('custom_split_peso_prefix_set-1')),
        findsOneWidget,
      );

      await tester.scrollUntilVisible(
        find.text('Assigned'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Assigned'), findsOneWidget);
      expect(find.text('Remaining'), findsOneWidget);
      expect(find.text('₱500.00'), findsOneWidget);
      expect(find.text('₱100.00'), findsOneWidget);
    },
  );
}
