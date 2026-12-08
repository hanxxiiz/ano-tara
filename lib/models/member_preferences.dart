/// Answers collected during onboarding, stored in the `member_preferences`
/// table (one row per member, keyed by `member_id`).
class MemberPreferences {
  const MemberPreferences({
    this.activities = const [],
    this.dietaryPreferences = const [],
    this.allergies = const [],
    this.budget = 2000,
    this.travelPace,
    this.availableDays = const [],
    this.notes = '',
  });

  final List<String> activities;
  final List<String> dietaryPreferences;
  final List<String> allergies;

  /// Budget in pesos. 10000 means "10,000+".
  final int budget;

  /// One of [TravelPace.values] names, or null if not picked yet.
  final String? travelPace;
  /// Legacy value read from older rows. The current Supabase schema no longer
  /// stores this field, so [toMap] intentionally omits it.
  final List<String> availableDays;
  final String notes;

  MemberPreferences copyWith({
    List<String>? activities,
    List<String>? dietaryPreferences,
    List<String>? allergies,
    int? budget,
    String? travelPace,
    List<String>? availableDays,
    String? notes,
  }) => MemberPreferences(
    activities: activities ?? this.activities,
    dietaryPreferences: dietaryPreferences ?? this.dietaryPreferences,
    allergies: allergies ?? this.allergies,
    budget: budget ?? this.budget,
    travelPace: travelPace ?? this.travelPace,
    availableDays: availableDays ?? this.availableDays,
    notes: notes ?? this.notes,
  );

  factory MemberPreferences.fromMap(Map<String, dynamic> map) {
    List<String> list(String key) => (map[key] as List<dynamic>? ?? const [])
        .map((e) => e.toString())
        .toList();

    return MemberPreferences(
      activities: list('preferred_activities'),
      dietaryPreferences: list('dietary_preferences'),
      allergies: list('allergies'),
      budget: (map['budget_preference'] as num?)?.toInt() ?? 2000,
      travelPace: map['travel_pace'] as String?,
      // Keep reads compatible with older records that still have this column.
      availableDays: list('usual_free_days'),
      notes: map['notes'] as String? ?? '',
    );
  }

  Map<String, dynamic> toMap() => {
    'preferred_activities': activities,
    'dietary_preferences': dietaryPreferences,
    'allergies': allergies,
    'budget_preference': budget,
    'travel_pace': travelPace,
    'notes': notes,
  };
}

enum TravelPace { relaxed, balanced, packed }
