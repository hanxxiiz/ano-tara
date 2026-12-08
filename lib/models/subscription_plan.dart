/// One plan from the `subscription_plans` table (Free, Trip Pass, Plus).
///
/// A null limit means unlimited.
class SubscriptionPlan {
  const SubscriptionPlan({
    required this.id,
    required this.name,
    required this.price,
    this.maxGroups,
    this.maxMembersPerGroup,
    this.maxActiveTrips,
    this.aiGenerations,
  });

  static const freeId = 'free';
  static const tripPassId = 'trip_pass';
  static const plusId = 'plus';

  final String id;
  final String name;

  /// Pesos. Trip Pass is a one-time price; Plus is per month.
  final num price;
  final int? maxGroups;
  final int? maxMembersPerGroup;
  final int? maxActiveTrips;
  final int? aiGenerations;

  bool get isFree => id == freeId;
  bool get isTripPass => id == tripPassId;
  bool get isPaid => !isFree;

  /// e.g. "₱199"
  String get priceText => formatPeso(price);

  /// e.g. "₱0", "₱99 one-time", "₱199 / month"
  String get priceLabel {
    if (isFree) return priceText;
    if (isTripPass) return '$priceText one-time';
    return '$priceText / month';
  }

  /// How long one payment lasts, e.g. "1 month".
  String get durationLabel => isTripPass ? '30 days' : '1 month';

  /// The two rows of "✓" features shown on a plan card.
  List<List<String>> get featureLines => [
    [
      _count(maxGroups, 'group'),
      _count(maxMembersPerGroup, 'member'),
      _count(maxActiveTrips, 'active trip'),
    ],
    if (isTripPass)
      [_aiText, '30 days access only']
    else
      ['$_aiText / month'],
  ];

  String get _aiText => aiGenerations == null
      ? 'Unlimited AI itineraries'
      : '$aiGenerations AI itineraries';

  static String _count(int? value, String noun) {
    if (value == null) return 'Unlimited ${noun}s';
    return '$value ${value == 1 ? noun : '${noun}s'}';
  }

  /// Builds a plan from a `subscription_plans` row.
  factory SubscriptionPlan.fromMap(Map<String, dynamic> row) {
    final id = row['id'].toString();
    final price = id == tripPassId ? row['trip_pass_price'] : row['monthly_price'];
    return SubscriptionPlan(
      id: id,
      name: (row['name'] ?? id).toString(),
      price: price is num ? price : num.tryParse('$price') ?? 0,
      maxGroups: _toInt(row['max_groups']),
      maxMembersPerGroup: _toInt(row['max_members_per_group']),
      maxActiveTrips: _toInt(row['max_active_trips']),
      aiGenerations: _toInt(row['ai_generations_per_month']),
    );
  }

  /// Used when the plan list cannot be loaded (offline, tests).
  /// Values match docs/ANOTARA_V2_DATABASE_DOCUMENTATION.md.
  static const fallbackCatalog = [
    SubscriptionPlan(
      id: freeId,
      name: 'Free',
      price: 0,
      maxGroups: 1,
      maxMembersPerGroup: 8,
      maxActiveTrips: 1,
      aiGenerations: 3,
    ),
    SubscriptionPlan(
      id: tripPassId,
      name: 'Trip Pass',
      price: 99,
      maxGroups: 1,
      maxMembersPerGroup: 8,
      maxActiveTrips: 1,
      aiGenerations: 5,
    ),
    SubscriptionPlan(
      id: plusId,
      name: 'Plus',
      price: 199,
      maxGroups: 10,
      maxMembersPerGroup: 20,
      maxActiveTrips: 5,
      aiGenerations: 20,
    ),
  ];

  /// Free, then Trip Pass, then Plus (the order on Choose a Plan).
  static List<SubscriptionPlan> sorted(List<SubscriptionPlan> plans) {
    const order = [freeId, tripPassId, plusId];
    int rank(SubscriptionPlan p) {
      final i = order.indexOf(p.id);
      return i < 0 ? order.length : i;
    }

    return [...plans]..sort((a, b) => rank(a).compareTo(rank(b)));
  }

  /// Finds [id] in [plans], falling back to the built-in catalog.
  static SubscriptionPlan find(List<SubscriptionPlan> plans, String id) {
    for (final p in [...plans, ...fallbackCatalog]) {
      if (p.id == id) return p;
    }
    return fallbackCatalog.first;
  }
}

/// "₱199" for whole pesos, "₱199.50" otherwise.
String formatPeso(num amount) => amount == amount.roundToDouble()
    ? '₱${amount.round()}'
    : '₱${amount.toStringAsFixed(2)}';

int? _toInt(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value);
  return null;
}
