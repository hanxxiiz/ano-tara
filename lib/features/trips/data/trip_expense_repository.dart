import 'package:supabase_flutter/supabase_flutter.dart';

import '../domain/trip_view_models.dart';

typedef TripExpenseData = ({
  List<TripExpenseSettlement> eligibleMembers,
  List<TripExpenseItem> expenses,
  bool requiresMigration,
});

class TripExpenseRepository {
  TripExpenseRepository({SupabaseClient? client}) : _client = client;

  final SupabaseClient? _client;
  SupabaseClient get _db => _client ?? Supabase.instance.client;

  static const _expenseFields =
      'id,category,description,amount,paid_by,created_by,split_method,'
      'expense_shares(user_id,share_amount,is_settled)';

  Future<TripExpenseData> load(String tripId) async {
    try {
      final rows = await _db
          .from('expenses')
          .select('$_expenseFields,day_number,settlements(id)')
          .eq('trip_id', tripId)
          .order('created_at', ascending: false);
      final roster =
          (await _db.rpc(
                    'anotara_expense_members',
                    params: {'p_trip_id': tripId},
                  )
                  as List)
              .cast<Map<String, dynamic>>();
      return _snapshot(rows, roster, requiresMigration: false);
    } on PostgrestException catch (error) {
      final missingDay =
          error.code == '42703' && error.message.contains('day_number');
      final missingRoster =
          error.code == 'PGRST202' &&
          error.message.contains('anotara_expense_members');
      if (!missingDay && !missingRoster) rethrow;

      final rows = await _db
          .from('expenses')
          .select(_expenseFields)
          .eq('trip_id', tripId)
          .order('created_at', ascending: false);
      final userIds = <String>{
        for (final row in rows) ...[
          row['paid_by'] as String,
          for (final share in row['expense_shares'] as List)
            share['user_id'] as String,
        ],
      };
      final profiles = userIds.isEmpty
          ? <Map<String, dynamic>>[]
          : await _db
                .from('profiles')
                .select('id,first_name,last_name,username')
                .inFilter('id', userIds.toList());
      return _snapshot(rows, [
        for (final profile in profiles)
          {
            'user_id': profile['id'],
            'name': [
              profile['first_name'],
              profile['last_name'],
            ].whereType<String>().join(' ').trim(),
            'username': profile['username'],
          },
      ], requiresMigration: true);
    }
  }

  TripExpenseData _snapshot(
    List<Map<String, dynamic>> rows,
    List<Map<String, dynamic>> roster, {
    required bool requiresMigration,
  }) {
    final currentUser = _db.auth.currentUser?.id;
    final members = {
      for (final row in roster)
        row['user_id'] as String: TripExpenseSettlement(
          id: row['user_id'] as String,
          memberName: (row['name'] as String).isNotEmpty
              ? row['name'] as String
              : row['username'] as String? ?? 'Trip member',
          username: row['username'] as String?,
          isCurrentUser: row['user_id'] == currentUser,
          amount: 0,
          isSettled: false,
        ),
    };
    return (
      eligibleMembers: [
        for (final row in roster)
          if (row['eligible'] == true) members[row['user_id']]!,
      ],
      expenses: [for (final row in rows) _expense(row, members, currentUser)],
      requiresMigration: requiresMigration,
    );
  }

  TripExpenseItem _expense(
    Map<String, dynamic> row,
    Map<String, TripExpenseSettlement> members,
    String? currentUser,
  ) {
    final payer = row['paid_by'] as String;
    final shares = [
      for (final share
          in (row['expense_shares'] as List).cast<Map<String, dynamic>>())
        (members[share['user_id']] ??
                TripExpenseSettlement(
                  id: share['user_id'] as String,
                  memberName: 'Trip member',
                  amount: 0,
                  isSettled: false,
                ))
            .copyWith(
              amount: (share['share_amount'] as num).toDouble(),
              isSettled: share['is_settled'] as bool,
              isPaidAtPurchase: share['user_id'] == payer,
            ),
    ];
    return TripExpenseItem(
      id: row['id'] as String,
      dayNumber: row['day_number'] as int? ?? 0,
      category: row['category'] as String? ?? 'Other',
      title: row['description'] as String,
      totalAmount: (row['amount'] as num).toDouble(),
      paidById: payer,
      paidByName: members[payer]?.memberName ?? 'Trip member',
      isPaidByYou: payer == currentUser,
      isCustomSplit: row['split_method'] == 'custom',
      canEdit:
          row['created_by'] == currentUser &&
          (row['settlements'] as List?)?.isEmpty == true &&
          !shares.any(
            (s) => !s.isPaidAtPurchase && s.isSettled && s.amount > 0,
          ),
      settlements: shares,
    );
  }

  Future<void> save(
    String tripId,
    TripExpenseItem expense, {
    required bool isNew,
  }) async {
    await _db.rpc(
      isNew ? 'anotara_create_trip_expense' : 'anotara_edit_trip_expense',
      params: {
        if (isNew) 'p_trip_id': tripId,
        'p_expense_id': expense.id,
        'p_description': expense.title,
        'p_amount': expense.totalAmount,
        'p_paid_by': expense.paidById,
        'p_category': expense.category,
        'p_day_number': expense.dayNumber == 0 ? null : expense.dayNumber,
        'p_split_method': expense.isCustomSplit ? 'custom' : 'equal',
        'p_members': [
          for (final share in expense.settlements)
            {
              'user_id': share.id,
              if (expense.isCustomSplit) 'amount': share.amount,
            },
        ],
      },
    );
  }

  Future<void> delete(String expenseId) async {
    await _db.rpc(
      'anotara_delete_expense',
      params: {'p_expense_id': expenseId},
    );
  }

  Future<void> confirmRepayment(String expenseId, String memberId) async {
    await _db.rpc(
      'anotara_confirm_repayment',
      params: {'p_expense_id': expenseId, 'p_debtor_id': memberId},
    );
  }
}

String tripExpenseError(Object error, String fallback) =>
    error is PostgrestException &&
        const {'22023', '42501', '28000'}.contains(error.code)
    ? error.message
    : fallback;
