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
      activities: [
        ...list('preferred_activities'),
        if (otherInterests != null) otherInterests,
      ],
      dietaryPreferences: [
        ...list('dietary_preferences'),
        if (otherDietary != null) otherDietary,
      ],
      allergies: [...list('allergies'), if (otherAllergy != null) otherAllergy],
      budget: (map['budget_preference'] as num?)?.toInt() ?? 2000,
      travelPace: map['travel_pace'] as String?,
      // Keep reads compatible with older records that still have this column.
      availableDays: list('usual_free_days'),
      notes: map['notes'] as String? ?? '',
    );
  }

  Map<String, dynamic> toMap() {
    String? customText(List<String> values, Set<String> presetOptions) {
      final customValues = values
          .where((value) => !presetOptions.contains(value))
          .map((value) => value.trim())
          .where((value) => value.isNotEmpty)
          .toList();

      return customValues.isEmpty ? null : customValues.join(', ');
    }

    return {
      'preferred_activities': activities
          .where(_activityOptions.contains)
          .toList(),
      'other_interests': customText(activities, _activityOptions),
      'dietary_preferences': dietaryPreferences
          .where(_dietaryOptions.contains)
          .toList(),
      'other_dietary_preference': customText(
        dietaryPreferences,
        _dietaryOptions,
      ),
      'allergies': allergies.where(_allergyOptions.contains).toList(),
      'other_allergy': customText(allergies, _allergyOptions),
      'budget_preference': budget,
      'travel_pace': travelPace,
      'notes': notes,
    };
  }
}

enum TravelPace { relaxed, balanced, packed }
