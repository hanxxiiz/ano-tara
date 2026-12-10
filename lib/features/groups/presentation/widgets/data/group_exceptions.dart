import 'package:supabase_flutter/supabase_flutter.dart';

class GroupException implements Exception {
  final String message;
  const GroupException(this.message);
  @override
  String toString() => message;
}

class GroupQuotaException extends GroupException {
  const GroupQuotaException(super.message);
}

class GroupLeaveBlockedException extends GroupException {
  const GroupLeaveBlockedException()
    : super('Settle your group trip debts and receivables before leaving.');
}

GroupException mapGroupError(Object e) {
  if (e is PostgrestException) {
    switch (e.hint) {
      case 'quota_exceeded:groups':
        return const GroupQuotaException(
          'You have reached your plan limit for groups. Upgrade your plan to create more.',
        );
      case 'quota_exceeded:members_per_group':
        return const GroupQuotaException(
          'This group is full under the organizer’s plan.',
        );
    }
  }
  final raw = e.toString().toLowerCase();
  if (raw.contains('organizer_only')) {
    return const GroupException('Only the group organizer can do this.');
  }
  if (raw.contains('group_has_expenses')) {
    return const GroupException(
      'This group has recorded expenses, so it can\'t be deleted.',
    );
  }
  if (raw.contains('settle all group trip debts')) {
    return const GroupException(
      'Settle your group trip debts and receivables before leaving.',
    );
  }
  if (raw.contains('unsettled') || raw.contains('expense')) {
    return const GroupException(
      'Blocked because of unsettled or recorded expenses.',
    );
  }
  if (raw.contains('not_authenticated') || raw.contains('jwt')) {
    return const GroupException('Please sign in again.');
  }
  return const GroupException('Something went wrong. Please try again.');
}
