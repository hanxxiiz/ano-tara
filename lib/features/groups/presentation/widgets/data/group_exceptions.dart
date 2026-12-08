class GroupException implements Exception {
  final String message;
  const GroupException(this.message);
  @override
  String toString() => message;
}

class GroupLeaveBlockedException extends GroupException {
  const GroupLeaveBlockedException()
    : super('Settle your group trip debts and receivables before leaving.');
}

GroupException mapGroupError(Object e) {
  final raw = e.toString().toLowerCase();
  if (raw.contains('organizer_only')) {
    return const GroupException('Only the group organizer can do this.');
  }
  if (raw.contains('group_has_expenses')) {
    return const GroupException(
      'This group has recorded expenses, so it can\'t be deleted.',
    );
  }
  // Plan limits are enforced by the quota triggers. Run each action once on a
  // Free account that is over its limit and adjust these words to the real message.
  if (raw.contains('quota') || raw.contains('limit')) {
    return const GroupException(
      'You\'ve reached your plan limit for groups or members.',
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
