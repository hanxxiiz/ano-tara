import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anotara/components/atoms/app_avatar.dart';
import 'package:anotara/components/organisms/group_list_card.dart';
import 'package:anotara/features/groups/presentation/widgets/data/group_mappers.dart';

void main() {
  testWidgets('group card displays member profiles and latest trip', (
    tester,
  ) async {
    final group = groupSummaryFromRow({
      'groups': {'id': 'g', 'name': 'Friends', 'created_at': '2026-01-01'},
      'role': 'member',
      'member_rows': [
        {
          'profile': {
            'first_name': 'Ana',
            'avatar_url': 'https://example.com/ana.png',
          },
        },
        {
          'profile': {'first_name': 'Bo'},
        },
      ],
      'latest_trip': {'name': 'Beach', 'status': 'upcoming'},
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: GroupListCard(group: group, onTap: () {}),
        ),
      ),
    );
    expect(find.text('Latest: Beach'), findsOneWidget);
    final avatars = tester.widget<AppAvatarGroup>(find.byType(AppAvatarGroup));
    expect(avatars.names, ['Ana', 'Bo']);
    expect(avatars.imageUrls, ['https://example.com/ana.png', null]);
  });

  testWidgets('group card explains when there are no trips', (tester) async {
    final group = groupSummaryFromRow({
      'groups': {'id': 'g', 'name': 'Friends', 'created_at': '2026-01-01'},
      'role': 'member',
      'member_rows': [],
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: GroupListCard(group: group, onTap: () {}),
        ),
      ),
    );
    expect(find.text('No trips yet'), findsOneWidget);
  });
}
