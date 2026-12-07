import 'package:anotara/components/atoms/app_filter_button.dart';
import 'package:anotara/components/organisms/group_header_organism.dart';
import 'package:anotara/core/constants/app_colors.dart';
import 'package:anotara/features/trips/presentation/widgets/trip_actions_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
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
    expect(find.text('A few words about this group.'), findsOneWidget);
  });

  testWidgets('Group filter buttons share height and fit their labels', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppFilterButton(key: const Key('trip-filter'), onTap: () {}),
              const SizedBox(width: 8),
              AppFilterButton(
                key: const Key('availability-filter'),
                label: 'All members',
                onTap: () {},
              ),
            ],
          ),
        ),
      ),
    );

    final tripsSize = tester.getSize(find.byKey(const Key('trip-filter')));
    final availabilitySize = tester.getSize(
      find.byKey(const Key('availability-filter')),
    );
    expect(tripsSize.height, 44);
    expect(availabilitySize.height, tripsSize.height);
    expect(availabilitySize.width, greaterThan(tripsSize.width));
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
