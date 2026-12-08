import 'package:supabase_flutter/supabase_flutter.dart';

class AvailabilityRepository {
  AvailabilityRepository({SupabaseClient? client})
    : _db = client ?? Supabase.instance.client;

  final SupabaseClient _db;

  String get _userId {
    final user = _db.auth.currentUser;
    if (user == null) {
      throw StateError('You must be signed in to edit availability.');
    }
    return user.id;
  }

  static String dateKey(DateTime day) {
    final date = DateTime(day.year, day.month, day.day);
    return '${date.year.toString().padLeft(4, '0')}-'
        '${date.month.toString().padLeft(2, '0')}-'
        '${date.day.toString().padLeft(2, '0')}';
  }

  Future<List<Map<String, dynamic>>> loadMonth(
    String groupId,
    DateTime month,
  ) async {
    final start = DateTime(month.year, month.month, 1);
    final end = DateTime(month.year, month.month + 1, 1);

    final rows = await _db
        .from('member_availability')
        .select('group_id, user_id, available_on, status')
        .eq('group_id', groupId)
        .gte('available_on', dateKey(start))
        .lt('available_on', dateKey(end));

    return List<Map<String, dynamic>>.from(rows);
  }

  Future<void> saveAvailableDates(
    String groupId,
    DateTime month,
    Set<DateTime> selectedDates,
  ) async {
    final userId = _userId;
    final start = DateTime(month.year, month.month, 1);
    final end = DateTime(month.year, month.month + 1, 1);

    // This sheet represents only two states: selected = available,
    // deselected = no availability row for this date.
    final existingRows = await _db
        .from('member_availability')
        .select('available_on')
        .eq('group_id', groupId)
        .eq('user_id', userId)
        .gte('available_on', dateKey(start))
        .lt('available_on', dateKey(end));

    final existingDates = <String>{
      for (final row in existingRows) row['available_on'] as String,
    };

    final selectedKeys = <String>{
      for (final day in selectedDates) dateKey(day),
    };

    for (final key in selectedKeys) {
      await _db.from('member_availability').upsert({
        'group_id': groupId,
        'user_id': userId,
        'available_on': key,
        'status': 'available',
      }, onConflict: 'group_id,user_id,available_on');
    }

    for (final key in existingDates.difference(selectedKeys)) {
      await _db
          .from('member_availability')
          .delete()
          .eq('group_id', groupId)
          .eq('user_id', userId)
          .eq('available_on', key);
    }
  }
}
