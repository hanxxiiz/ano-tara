import 'package:supabase_flutter/supabase_flutter.dart';

typedef HomeTrip = ({
  String id,
  String name,
  String destination,
  String groupName,
  DateTime? startsAt,
  DateTime? endsAt,
  int goingCount,
});

typedef HomeActions = ({int invitations, bool hasUnsettledExpenses, int rsvps});

class HomeRepository {
  const HomeRepository();

  SupabaseClient get _client => Supabase.instance.client;

  String? get _userId => _client.auth.currentUser?.id;

  Future<List<String>> loadGroups() async {
    final userId = _userId;
    if (userId == null) return [];

    final rows = await _client
        .from('groups')
        .select('name, group_members!inner(user_id)')
        .eq('group_members.user_id', userId)
        .eq('group_members.status', 'active')
        .isFilter('archived_at', null)
        .order('name');
    return [for (final row in rows) row['name'] as String];
  }

  Future<List<HomeTrip>> loadUpcomingTrips() async {
    final userId = _userId;
    if (userId == null) return [];

    final rows = await _client
        .from('trips')
        .select(
          'id, name, destination_name, starts_at, ends_at, groups!inner(name), trip_members!inner(user_id)',
        )
        .eq('trip_members.user_id', userId)
        .eq('trip_members.membership_status', 'active')
        .neq('trip_members.response', 'not_going')
        .eq('status', 'upcoming')
        .isFilter('groups.archived_at', null)
        .order('starts_at');

    final tripIds = [for (final row in rows) row['id'] as String];

    final goingByTrip = <String, int>{};
    if (tripIds.isNotEmpty) {
      final goingRows = await _client
          .from('trip_members')
          .select('trip_id')
          .inFilter('trip_id', tripIds)
          .eq('membership_status', 'active')
          .eq('response', 'going');
      for (final r in goingRows) {
        final id = r['trip_id'] as String;
        goingByTrip[id] = (goingByTrip[id] ?? 0) + 1;
      }
    }

    return [
      for (final row in rows)
        (
          id: row['id'] as String,
          name: row['name'] as String,
          destination: row['destination_name'] as String? ?? '',
          groupName: row['groups']['name'] as String,
          startsAt: DateTime.tryParse(row['starts_at'] as String? ?? ''),
          endsAt: DateTime.tryParse(row['ends_at'] as String? ?? ''),
          goingCount: goingByTrip[row['id'] as String] ?? 0,
        ),
    ];
  }

  Future<HomeActions> loadActions() async {
    final userId = _userId;
    if (userId == null) {
      return (invitations: 0, hasUnsettledExpenses: false, rsvps: 0);
    }

    final (invitations, expenseShares, rsvps) = await (
      _client
          .from('group_invitations')
          .count()
          .eq('invitee_user_id', userId)
          .eq('status', 'pending')
          .gt('expires_at', DateTime.now().toUtc().toIso8601String()),
      _client
          .from('expense_shares')
          .select('expenses!inner(paid_by)')
          .eq('user_id', userId)
          .eq('is_settled', false)
          .gt('share_amount', 0)
          .neq('expenses.paid_by', userId)
          .limit(1),
      _client
          .from('trip_members')
          .select('trips!inner(status)')
          .eq('user_id', userId)
          .eq('response', 'pending')
          .eq('membership_status', 'active')
          .eq('trips.status', 'upcoming')
          .count(CountOption.exact),
    ).wait;

    return (
      invitations: invitations,
      hasUnsettledExpenses: expenseShares.isNotEmpty,
      rsvps: rsvps.count,
    );
  }
}
