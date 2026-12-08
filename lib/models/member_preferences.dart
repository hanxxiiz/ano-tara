/// Answers collected during onboarding, stored in the `member_preferences`
/// table (one row per member, keyed by `user_id`).
class MemberPreferences {
  const MemberPreferences({
    this.activities = const [],
    this.dietaryPreferences = const [],
    this.allergies = const [],
    int budget = 2000,
    num? budgetMin,
    num? budgetMax,
    this.travelPace,
    this.availableDays = const [],
    this.notes = '',
  }) : assert((budgetMin == null) == (budgetMax == null)),
       assert(budgetMin == null || budgetMin >= 0),
       assert(budgetMin == null || budgetMax == null || budgetMax >= budgetMin),
       budgetMin = budgetMin ?? budget,
       budgetMax = budgetMax ?? budget;

  final List<String> activities;
  final List<String> dietaryPreferences;
  final List<String> allergies;

  /// Inclusive preferred budget bounds in pesos, retaining numeric precision.
  final num budgetMin;
  final num budgetMax;

  /// Compatibility value for the existing single-value UI.
  int get budget => budgetMax.toInt();

  /// One of [TravelPace.values] names, or null if not picked yet.
  final String? travelPace;
  /// Legacy value read from older rows. The current Supabase schema no longer
  /// stores this field, so [toMap] intentionally omits it.
  final List<String> availableDays;
  final String notes;

  static const Set<String> _activityOptions = {
    'Beaches',
    'Food Trips',
    'Sightseeing',
    'Hiking',
    'Museums',
    'Shopping',
    'Nightlife',
    'Nature Trips',
  };

  static const Set<String> _dietaryOptions = {
    'Gluten-free',
    'Vegan',
    'Pescatarian',
    'Keto',
    'Vegetarian',
  };

  static const Set<String> _allergyOptions = {
    'Seafood',
    'Peanuts',
    'Dairy',
    'Gluten',
    'Eggs',
    'Shellfish',
    'Soy',
    'Sesame',
  };

  MemberPreferences copyWith({
    List<String>? activities,
    List<String>? dietaryPreferences,
    List<String>? allergies,
    int? budget,
    num? budgetMin,
    num? budgetMax,
    String? travelPace,
    List<String>? availableDays,
    String? notes,
  }) => MemberPreferences(
    activities: activities ?? this.activities,
    dietaryPreferences: dietaryPreferences ?? this.dietaryPreferences,
    allergies: allergies ?? this.allergies,
    // Saving the unchanged compatibility value must not collapse a saved range.
    budgetMin:
        budgetMin ??
        (budget != null && budget != this.budget ? budget : this.budgetMin),
    budgetMax:
        budgetMax ??
        (budget != null && budget != this.budget ? budget : this.budgetMax),
    travelPace: travelPace ?? this.travelPace,
    availableDays: availableDays ?? this.availableDays,
    notes: notes ?? this.notes,
  );

  factory MemberPreferences.fromMap(Map<String, dynamic> map) {
    List<String> list(String key) => (map[key] as List<dynamic>? ?? const [])
        .map((value) => value.toString())
        .toList();

    String? other(String key) {
      final value = map[key]?.toString().trim();
      return value == null || value.isEmpty ? null : value;
    }

    final otherInterests = other('other_interests');
    final otherDietary = other('other_dietary_preference');
    final otherAllergy = other('other_allergy');

    return MemberPreferences(
      activities: list('preferred_activities'),
      dietaryPreferences: list('dietary_preferences'),
      allergies: list('allergies'),
      budgetMin:
          (map['budget_min'] as num?) ??
          (map['budget_preference'] as num?) ??
          2000,
      budgetMax:
          (map['budget_max'] as num?) ??
          (map['budget_preference'] as num?) ??
          2000,
      travelPace: map['travel_pace'] as String?,
      // Keep reads compatible with older records that still have this column.
      availableDays: list('usual_free_days'),
      notes: map['notes'] as String? ?? '',
    );
  }

  Map<String, dynamic> toMap() {
    if (!budgetMin.isFinite ||
        !budgetMax.isFinite ||
        budgetMin < 0 ||
        budgetMax < budgetMin) {
      throw ArgumentError(
        'Budget must have finite, nonnegative, ordered bounds.',
      );
    }
    return {
      'preferred_activities': activities,
      'dietary_preferences': dietaryPreferences,
      'allergies': allergies,
      'budget_min': budgetMin,
      'budget_max': budgetMax,
      'travel_pace': travelPace,
      'usual_free_days': availableDays,
      'notes': notes,
    };
  }
}

enum TravelPace { relaxed, balanced, packed }
