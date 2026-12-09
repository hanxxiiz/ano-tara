import 'package:anotara/features/trips/data/trip_expense_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  test('loads an empty trip from the live schema before the migration', () async {
    final selects = <String>[];
    final client = SupabaseClient(
      'https://example.test',
      'test-key',
      httpClient: MockClient((request) async {
        expect(request.url.path, '/rest/v1/expenses');
        expect(request.url.queryParameters['trip_id'], 'eq.trip-1');
        final select = request.url.queryParameters['select']!;
        selects.add(select);
        if (select.contains('day_number')) {
          return http.Response(
            '{"code":"42703","message":"column expenses.day_number does not exist"}',
            400,
            request: request,
            headers: const {'content-type': 'application/json'},
          );
        }
        expect(select, contains('expense_shares('));
        return http.Response(
          '[]',
          200,
          request: request,
          headers: const {'content-type': 'application/json'},
        );
      }),
    );
    addTearDown(client.dispose);

    final result = await TripExpenseRepository(client: client).load('trip-1');

    expect(result.expenses, isEmpty);
    expect(result.eligibleMembers, isEmpty);
    expect(result.requiresMigration, isTrue);
    expect(selects, hasLength(2));
  });

  test('keeps authorization failures visible', () async {
    final client = SupabaseClient(
      'https://example.test',
      'test-key',
      httpClient: MockClient((request) async {
        expect(request.url.queryParameters['select'], contains('day_number'));
        return http.Response(
          '{"code":"42501","message":"Access denied"}',
          403,
          request: request,
          headers: const {'content-type': 'application/json'},
        );
      }),
    );
    addTearDown(client.dispose);

    await expectLater(
      TripExpenseRepository(client: client).load('trip-1'),
      throwsA(
        isA<PostgrestException>().having(
          (error) => error.code,
          'code',
          '42501',
        ),
      ),
    );
  });
}
