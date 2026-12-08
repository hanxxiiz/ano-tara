import 'package:anotara/components/atoms/app_filter_button.dart';
import 'package:anotara/components/atoms/app_avatar.dart';
import 'package:anotara/components/molecules/app_group_name_pill.dart';
import 'package:anotara/components/organisms/group_header_organism.dart';
import 'package:anotara/components/organisms/group_trip_card.dart';
import 'package:anotara/core/constants/app_colors.dart';
import 'package:anotara/features/trips/presentation/widgets/trip_actions_sheet.dart';
import 'package:anotara/models/group_models.dart' show GroupTrip, TripStatus;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('group header actions follow the current role', (tester) async {
    var left = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: GroupHeaderOrganism(
            groupName: 'Weekend Crew',
            onLeaveTap: () => left = true,
          ),
        ),
      ),
    );
    expect(find.text('Plan a Trip'), findsNothing);
    await tester.tap(find.byTooltip('Leave group'));
    expect(left, isTrue);

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: GroupHeaderOrganism(
            groupName: 'Weekend Crew',
            isOrganizer: true,
          ),
        ),
      ),
    );
    expect(find.text('Plan a Trip'), findsOneWidget);
    expect(find.byTooltip('Leave group'), findsNothing);
  });

  testWidgets('member initials stay aligned with the organizer layout', (
    tester,
  ) async {
    Future<double> initialsTop(bool isOrganizer) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: GroupHeaderOrganism(
          groupName: 'Weekend Crew',
          memberNames: const ['Alex'],
          isOrganizer: isOrganizer,
          onLeaveTap: () {},
        )),
      ));
      return tester.getTopLeft(find.byType(AppInitialsTokenRow)).dy;
    }

    final organizerTop = await initialsTop(true);
    final memberTop = await initialsTop(false);
    expect(memberTop, organizerTop);
  });

  testWidgets('Group header includes the group description', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: GroupHeaderOrganism(
            groupName: 'Weekend Crew',
            description: 'A few words about this group.',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('ABOUT THIS GROUP'), findsOneWidget);
    final description = find.text('A few words about this group.');
    expect(description, findsOneWidget);
    final aboutHeading = tester.widget<Text>(find.text('ABOUT THIS GROUP'));
    expect(aboutHeading.style?.fontSize, 10);
    expect(tester.widget<Text>(description).style?.fontSize, 13);

    final descriptionCard = find.ancestor(
      of: description,
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is Container &&
            widget.decoration is BoxDecoration &&
            (widget.decoration as BoxDecoration).borderRadius ==
                BorderRadius.circular(12),
      ),
    );
    final container = tester.widget<Container>(descriptionCard);
    expect(container.padding, const EdgeInsets.all(12));
    expect(container.constraints?.minHeight, 84);
    expect(container.constraints?.maxHeight, double.infinity);
    expect(tester.getSize(descriptionCard).height, 84);
  });

  testWidgets('group name pill appears above the group trip title', (
    tester,
  ) async {
    final trip = GroupTrip(
      id: 'group-trip-pill',
      title: 'Island Escape',
      location: 'Siargao',
      startDate: DateTime(2026, 12, 10),
      endDate: DateTime(2026, 12, 12),
      status: TripStatus.upcoming,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: GroupTripCard(trip: trip, groupName: 'Weekend Crew'),
        ),
      ),
    );

    final pill = find.byType(AppGroupNamePill);
    expect(find.text('Weekend Crew'), findsOneWidget);
    expect(find.text('Island Escape'), findsOneWidget);
    expect(
      tester.getTopLeft(pill).dy,
      lessThan(tester.getTopLeft(find.text('Island Escape')).dy),
    );
  });

  testWidgets('group header can place its group pill above the selected trip', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: GroupHeaderOrganism(
            groupName: 'Island Escape',
            groupPillName: 'Weekend Crew',
          ),
        ),
      ),
    );

    final pill = find.byType(AppGroupNamePill);
    expect(pill, findsOneWidget);
    expect(find.text('Weekend Crew'), findsOneWidget);
    expect(find.text('Island Escape'), findsOneWidget);
    expect(
      tester.getTopLeft(pill).dy,
      lessThan(tester.getTopLeft(find.text('Island Escape')).dy),
    );
  });

  testWidgets('Group filter buttons share height and fit their labels', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 320,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AppFilterButton(key: const Key('trip-filter'), onTap: () {}),
                  AppFilterButton(
                    key: const Key('availability-filter'),
                    label: 'All members',
                    onTap: () {},
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    Finder pill(String key) => find.descendant(
      of: find.byKey(Key(key)),
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is Container &&
            widget.decoration is BoxDecoration &&
            (widget.decoration as BoxDecoration).color ==
                const Color(0xFFE9E7E7),
      ),
    );

    final tripsSize = tester.getSize(pill('trip-filter'));
    final availabilitySize = tester.getSize(pill('availability-filter'));
    expect(tripsSize.height, 36);
    expect(availabilitySize.height, tripsSize.height);
    expect(availabilitySize.width, greaterThan(tripsSize.width));
    expect(availabilitySize.width, lessThan(320));
  });

  testWidgets(
    'Trip action row fades to gray while pressed and resets on cancel',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: TripActionsSheet())),
      );

      Finder actionRow(Color color) => find.ancestor(
        of: find.text('Edit Trip'),
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is AnimatedContainer &&
              widget.decoration is BoxDecoration &&
              (widget.decoration as BoxDecoration).color == color,
        ),
      );

      final gesture = await tester.startGesture(
        tester.getCenter(find.text('Edit Trip')),
      );
      await tester.pump();
      expect(actionRow(AppColors.surfaceLight), findsOneWidget);

      await gesture.cancel();
      await tester.pumpAndSettle();
      expect(actionRow(Colors.transparent), findsOneWidget);
    },
  );
}
