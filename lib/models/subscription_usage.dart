/// One quota on the Manage Subscription screen, e.g. "Groups: 1 of 1".
///
/// [limit] is null when the plan has no limit (unlimited).
class QuotaUsage {
  const QuotaUsage({required this.used, this.limit});

  final int used;
  final int? limit;

  bool get isUnlimited => limit == null;
  bool get isAtLimit => limit != null && used >= limit!;

  /// 0.0 - 1.0, for a progress bar. Unlimited quotas show as empty.
  double get fraction {
    if (limit == null || limit == 0) return 0;
    return (used / limit!).clamp(0, 1).toDouble();
  }

  /// "1 / 1" style count. Unlimited shows as "4 / ∞".
  String get label => '$used / ${limit ?? '∞'}';

  factory QuotaUsage.fromMap(Map<String, dynamic>? map) =>
      QuotaUsage(used: _toInt(map?['used']) ?? 0, limit: _toInt(map?['limit']));
}

/// Member count for one group the user owns.
class GroupMemberUsage {
  const GroupMemberUsage({
    required this.groupId,
    required this.groupName,
    required this.members,
  });

  final String groupId;
  final String groupName;
  final QuotaUsage members;
}

/// Result of the `anotara_get_subscription_usage` database function.
class SubscriptionUsage {
  const SubscriptionUsage({
    required this.planId,
    required this.planName,
    this.periodEnd,
    this.periodStart,
    required this.groups,
    required this.activeTrips,
    required this.aiGenerations,
    this.aiResetsAt,
    this.membersPerGroupLimit,
    this.groupMembers = const [],
    this.lastExpiredPlanId,
    this.lastExpiredAt,
  });

  final String planId;
  final String planName;
  final DateTime? periodEnd;
  final DateTime? periodStart;
  final QuotaUsage groups;
  final QuotaUsage activeTrips;
  final QuotaUsage aiGenerations;
  final DateTime? aiResetsAt;
  final int? membersPerGroupLimit;
  final List<GroupMemberUsage> groupMembers;
  final String? lastExpiredPlanId;
  final DateTime? lastExpiredAt;

  /// Evaluate expiry locally between server refreshes; the server still owns
  /// quotas and purchase eligibility.
  String effectivePlanId([DateTime? now]) =>
      planId != 'free' &&
          periodEnd != null &&
          !periodEnd!.isAfter(now ?? DateTime.now())
      ? 'free'
      : planId;

  String? renewalPlanId([DateTime? now]) {
    if (effectivePlanId(now) != 'free') return null;
    if (planId != 'free' &&
        periodEnd != null &&
        !periodEnd!.isAfter(now ?? DateTime.now()) &&
        (lastExpiredAt == null || !lastExpiredAt!.isAfter(periodEnd!))) {
      return planId;
    }
    return lastExpiredPlanId;
  }

  bool get isFree => planId == 'free';

  /// Only organizers see billing (upgrade card, Choose a Plan, payments).
  /// A group's creator is its organizer, and [groupMembers] lists the
  /// groups this user created, so any entry means "organizer".
  bool get canManageBilling => groupMembers.isNotEmpty;

  factory SubscriptionUsage.fromMap(Map<String, dynamic> map) {
    final ai = _asMap(map['ai_generations']);
    final members = _asMap(map['members_per_group']);
    final memberLimit = _toInt(members?['limit']);
    final memberGroups = (members?['groups'] as List?) ?? const [];

    return SubscriptionUsage(
      planId: (map['plan_id'] ?? 'free').toString(),
      planName: (map['plan_name'] ?? 'Free').toString(),
      periodEnd: _toDate(map['period_end']),
      periodStart: _toDate(map['period_start']),
      lastExpiredPlanId: map['last_expired_plan_id']?.toString(),
      lastExpiredAt: _toDate(map['last_expired_at']),
      groups: QuotaUsage.fromMap(_asMap(map['groups'])),
      activeTrips: QuotaUsage.fromMap(_asMap(map['active_trips'])),
      aiGenerations: QuotaUsage.fromMap(ai),
      aiResetsAt: _toDate(ai?['resets_at']),
      membersPerGroupLimit: memberLimit,
      groupMembers: [
        for (final g in memberGroups.whereType<Map>())
          GroupMemberUsage(
            groupId: g['group_id'].toString(),
            groupName: (g['group_name'] ?? 'Group').toString(),
            members: QuotaUsage(
              used: _toInt(g['used']) ?? 0,
              limit: memberLimit,
            ),
          ),
      ],
    );
  }
}

Map<String, dynamic>? _asMap(Object? value) =>
    value is Map ? Map<String, dynamic>.from(value) : null;

int? _toInt(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value);
  return null;
}

DateTime? _toDate(Object? value) =>
    value == null ? null : DateTime.tryParse(value.toString())?.toLocal();
