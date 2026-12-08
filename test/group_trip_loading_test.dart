import 'dart:convert';

import 'package:anotara/components/atoms/app_avatar.dart';
import 'package:anotara/components/organisms/group_list_card.dart';
import 'package:anotara/features/groups/presentation/widgets/data/group_mappers.dart';
import 'package:anotara/features/groups/presentation/widgets/data/group_repository.dart';
import 'package:anotara/models/group_models.dart';
import 'package:anotara/features/itinerary/data/manual_itinerary_repository.dart';
import 'package:anotara/features/trips/data/trip_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  test(
    'loads group member photos and all group trips, ordered by creation',
    () async {
      final payload = base64Url
          .encode(utf8.encode(jsonEncode({'sub': 'user-1', 'exp': 4102444800})))
          .replaceAll('=', '');
      final group = {
        'id': 'group-1',
        'name': 'Friends',
        'created_at': '2026-01-01T00:00:00Z',
      };
      final emptyGroup = {
        'id': 'group-2',
        'name': 'New group',
        'created_at': '2026-02-01T00:00:00Z',
      };
      var tripPages = 0;
      final client = SupabaseClient(
        'https://example.test',
        'test-key',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
        httpClient: MockClient((request) async {
          final query = request.url.queryParameters;
          final Object data;
          switch (request.url.path) {
            case '/auth/v1/token':
              data = {
                'access_token': 'e30.$payload.signature',
                'refresh_token': 'refresh',
                'token_type': 'bearer',
                'expires_in': 3600,
                'user': {
                  'id': 'user-1',
                  'aud': 'authenticated',
                  'created_at': '2026-01-01T00:00:00Z',
                },
              };
            case '/rest/v1/groups':
              data = query['id'] == 'eq.group-1' ? group : [group, emptyGroup];
            case '/rest/v1/group_members':
              data = [
                {
                  'group_id': 'group-1',
                  'user_id': 'user-1',
                  'role': 'organizer',
                },
                if (query['group_id'] != 'eq.group-1')
                  {
                    'group_id': 'group-2',
                    'user_id': 'user-1',
                    'role': 'organizer',
                  },
              ];
            case '/rest/v1/profiles':
              expect(query['select'], contains('avatar_url'));
              data = [
                {
                  'id': 'user-1',
                  'first_name': 'Bea',
                  'last_name': 'Tan',
                  'avatar_url': 'user-1/avatar.jpg',
                },
              ];
            case '/rest/v1/trips':
              final isDetails = query['select']!.contains('trip_members');
              expect(
                query['group_id']?.replaceAll(String.fromCharCode(34), ''),
                isDetails ? 'in.(group-1)' : 'in.(group-1,group-2)',
              );
              expect(query['order'], startsWith('created_at.desc'));
              final offset = int.parse(query['offset'] ?? '0');
              if (isDetails) tripPages++;
              data = [
                for (var i = offset; i < (offset + 100).clamp(0, 101); i++)
                  {
                    'id': 'trip-$i',
                    'group_id': 'group-1',
                    'name': i == 0 ? 'Latest trip' : 'Trip $i',
                    'status': i == 0 ? 'completed' : 'upcoming',
                    'starts_at': '2026-12-01T17:00:00Z',
                    'ends_at': '2026-12-03T15:00:00Z',
                    'created_at': '2026-11-20T00:00:00Z',
                    if (i == 1 && isDetails)
                      'trip_members': [
                        {'user_id': 'user-1', 'membership_status': 'active'},
                      ],
                  },
              ];
            default:
              throw StateError('Unexpected endpoint ${request.url.path}');
          }
          return http.Response(
            jsonEncode(data),
            200,
            request: request,
            headers: {'content-type': 'application/json'},
          );
        }),
      );
      addTearDown(client.dispose);
      await client.auth.signInWithPassword(
        email: 'user@example.test',
        password: 'test',
      );
      final repository = GroupRepository(client: client);
      final summaries = (await repository.myGroupsDetailed())
          .map(groupSummaryFromRow)
          .toList();
      expect(summaries.first.memberNames, ['Bea Tan']);
      expect(
        summaries.first.memberAvatarUrls.single,
        'https://example.test/storage/v1/object/public/profile-avatars/user-1/avatar.jpg',
      );
      expect(summaries.first.latestTripTitle, 'Latest trip');
      expect(summaries.first.activity, GroupActivity.upcomingTrip);
      expect(summaries.last.latestTripTitle, isNull);

      final details = groupDetailsFrom(await repository.loadGroup('group-1'));
      expect(tripPages, 2);
      expect(details.trips, hasLength(101));
      expect(details.trips.first.startDate, DateTime(2026, 12, 2));
      expect(details.trips.first.memberNames, isEmpty);
      expect(details.trips[1].memberNames, ['Bea Tan']);
    },
  );

  test(
    'unjoined group trip loads details without entering the personal trip cache',
    () async {
      final client = SupabaseClient(
        'https://example.test',
        'test-key',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
        httpClient: MockClient((request) async {
          final Object result = switch (request.url.path) {
            '/rest/v1/rpc/anotara_refresh_trip_statuses' => 0,
            '/rest/v1/rpc/anotara_my_trips' => [],
            '/rest/v1/trips' => {
              'id': 'trip-1',
              'group_id': 'group-1',
              'name': 'Upcoming Beach Trip',
              'status': 'upcoming',
              'description': 'Day out by the coast.',
              'starts_at': '2026-12-20T00:00:00Z',
              'ends_at': '2026-12-20T15:00:00Z',
              'groups': {'name': 'Friends'},
            },
            _ => throw StateError('Unexpected endpoint ${request.url.path}'),
          };
          if (request.url.path == '/rest/v1/trips') {
            expect(request.url.queryParameters['group_id'], 'eq.group-1');
            expect(request.url.queryParameters['id'], 'eq.trip-1');
            expect(
              request.url.queryParameters['groups.archived_at'],
              'is.null',
            );
          }
          return http.Response(
            jsonEncode(result),
            200,
            request: request,
            headers: {'content-type': 'application/json'},
          );
        }),
      );

      final repository = TripRepository.forTesting(
        itineraryBackend: ManualItineraryRepository(client),
      );
      addTearDown(client.dispose);
      final result = await repository.loadTripFromGroup('trip-1', 'group-1');
      expect(result.groupOnly, isTrue);
      expect(result.trip.name, 'Upcoming Beach Trip');
      expect(result.trip.description, 'Day out by the coast.');
      expect(repository.tripsNotifier.value, isEmpty);
    },
  );

  testWidgets('group items show profile avatars and the no-trips label', (
    tester,
  ) async {
    const avatar = 'https://example.test/bea.jpg';
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: GroupListCard(
            group: GroupSummary(
              id: 'group-2',
              name: 'New group',
              organizerName: 'Bea',
              role: GroupRole.organizer,
              memberNames: const ['Bea Tan'],
              memberAvatarUrls: const [avatar],
              activity: GroupActivity.noActiveTrip,
              createdAt: DateTime(2026),
            ),
            onTap: () {},
          ),
        ),
      ),
    );
    expect(find.text('No trips yet'), findsOneWidget);
    expect(
      find.byWidgetPredicate(
        (widget) => widget is AppAvatar && widget.imageUrl == avatar,
      ),
      findsOneWidget,
    );
  });
}
