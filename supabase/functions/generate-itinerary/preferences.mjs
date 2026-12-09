// Server-only Phase 2 profile. Never spread this object into provider payloads
// or return it to Flutter: anonymous requirement combinations remain sensitive.
const PRESETS = {
  preferred_activities: ['Beaches', 'Food Trips', 'Sightseeing', 'Hiking', 'Museums', 'Shopping', 'Nightlife', 'Nature Trips'],
  dietary_preferences: ['Gluten-free', 'Vegan', 'Pescatarian', 'Keto', 'Vegetarian'],
  allergies: ['Seafood', 'Peanuts', 'Dairy', 'Gluten', 'Eggs', 'Shellfish', 'Soy', 'Sesame'],
};
const PACES = ['relaxed', 'balanced', 'packed'];
const compare = (a, b) => a < b ? -1 : a > b ? 1 : 0;
const clean = (value) => typeof value === 'string' ? value.normalize('NFC').trim().replace(/\s+/gu, ' ') : '';
const key = (value) => value.toLowerCase();

function normalizeSelections(value, field) {
  const selections = new Map();
  for (const raw of Array.isArray(value) ? value : []) {
    const text = clean(raw);
    if (!text) continue;
    const canonical = PRESETS[field].find((preset) => key(preset) === key(text)) ?? text;
    const token = key(canonical);
    // Choose a stable display spelling for custom case variants. Do not split,
    // translate, infer synonyms, or strip punctuation from custom requirements.
    if (!selections.has(token) || compare(canonical, selections.get(token)) < 0) selections.set(token, canonical);
  }
  return selections;
}

function countSelections(rows, field) {
  const counts = new Map();
  for (const row of rows) {
    for (const [token, value] of row[field]) {
      const current = counts.get(token);
      counts.set(token, { value: current && compare(current.value, value) < 0 ? current.value : value, count: (current?.count ?? 0) + 1 });
    }
  }
  return [...counts.values()].sort((a, b) => b.count - a.count || compare(key(a.value), key(b.value)) || compare(a.value, b.value));
}

function budgetAmount(value) {
  // Supabase numeric fields can be numbers or decimal strings. Avoid Number()
  // coercing null, blanks, booleans, arrays, or hex notation to valid budgets.
  if (typeof value !== 'number' && !(typeof value === 'string' && /^[+-]?(?:\d+(?:\.\d*)?|\.\d+)(?:e[+-]?\d+)?$/i.test(value.trim()))) return null;
  const amount = Number(value);
  return Number.isFinite(amount) && amount >= 0 ? (amount === 0 ? 0 : amount) : null;
}

function budgetRange(row) {
  if ('budget_min' in row || 'budget_max' in row) {
    const min = budgetAmount(row.budget_min);
    const max = budgetAmount(row.budget_max);
    return min !== null && max !== null && min <= max ? { min, max } : null;
  }
  const amount = budgetAmount(row.budget_preference);
  return amount === null ? null : { min: amount, max: amount };
}

/**
 * Build an order-independent profile from one database row per eligible member.
 * Missing rows are represented by participantCount minus preferenceRows.length;
 * empty/null fields in an existing row are not treated as a missing row.
 * Identity fields, if supplied, are ignored and never copied into the result.
 */
export function buildGroupProfile({ participantCount, preferenceRows, tripBudgetPerPerson = null }) {
  if (!Number.isInteger(participantCount) || participantCount < 0 || !Array.isArray(preferenceRows) || preferenceRows.length > participantCount || preferenceRows.some((row) => !row || typeof row !== 'object' || Array.isArray(row))) {
    throw new TypeError('Invalid participant preference coverage');
  }
  const rows = preferenceRows.map((row) => ({
    preferred_activities: normalizeSelections(row.preferred_activities, 'preferred_activities'),
    dietary_preferences: normalizeSelections(row.dietary_preferences, 'dietary_preferences'),
    allergies: normalizeSelections(row.allergies, 'allergies'),
    pace: PACES.includes(row.travel_pace) ? row.travel_pace : null,
    budget: budgetRange(row),
  }));
  const dietaryCounts = countSelections(rows, 'dietary_preferences');
  const allergyCounts = countSelections(rows, 'allergies');
  const dietaryLabels = new Map(dietaryCounts.map(({ value }) => [key(value), value]));
  const allergyLabels = new Map(allergyCounts.map(({ value }) => [key(value), value]));
  const profiles = new Map();
  for (const row of rows) {
    const dietaryRequirements = [...row.dietary_preferences.keys()].sort(compare).map((token) => dietaryLabels.get(token));
    const allergies = [...row.allergies.keys()].sort(compare).map((token) => allergyLabels.get(token));
    const signature = JSON.stringify([dietaryRequirements, allergies]);
    const existing = profiles.get(signature);
    profiles.set(signature, { dietaryRequirements, allergies, count: (existing?.count ?? 0) + 1 });
  }
  // Local ordinal IDs contain no user IDs or hashes and are not persistent.
  const requirementProfiles = [...profiles.entries()].sort(([a], [b]) => compare(a, b))
    .map(([, profile], index) => ({ id: `profile-${index + 1}`, ...profile }));

  const paceCounts = Object.fromEntries(PACES.map((pace) => [pace, rows.filter((row) => row.pace === pace).length]));
  const validPaces = PACES.flatMap((pace) => Array(paceCounts[pace]).fill(pace));
  const defaulted = validPaces.length === 0;
  const distribution = new Map();
  const ranges = new Map();
  for (const { budget } of rows) {
    if (budget === null) continue;
    // Affordability is capped by the upper bound, not the preferred minimum.
    distribution.set(budget.max, (distribution.get(budget.max) ?? 0) + 1);
    const signature = JSON.stringify([budget.min, budget.max]);
    const existing = ranges.get(signature);
    ranges.set(signature, { ...budget, count: (existing?.count ?? 0) + 1 });
  }
  const participantRanges = [...ranges.values()].sort((a, b) => a.min - b.min || a.max - b.max);
  const participantDistribution = [...distribution].sort(([a], [b]) => a - b).map(([amount, count]) => ({ amount, count }));
  const participantMinimum = participantDistribution[0]?.amount ?? null;
  const tripPerPerson = budgetAmount(tripBudgetPerPerson);

  return {
    participantCount,
    preferenceCoverage: {
      withPreferenceRows: rows.length,
      missingPreferenceRows: participantCount - rows.length,
      participantsWithActivities: rows.filter((row) => row.preferred_activities.size > 0).length,
      participantsWithDietaryRequirements: rows.filter((row) => row.dietary_preferences.size > 0).length,
      participantsWithAllergies: rows.filter((row) => row.allergies.size > 0).length,
      participantsWithValidPace: validPaces.length,
      participantsWithValidBudget: participantDistribution.reduce((sum, { count }) => sum + count, 0),
    },
    activities: countSelections(rows, 'preferred_activities').map((item) => ({
      ...item, percentage: Math.round(item.count / participantCount * 10000) / 100,
    })),
    dietaryCounts,
    allergyCounts,
    requirementProfiles,
    pace: {
      counts: paceCounts,
      chosen: defaulted ? 'balanced' : validPaces[Math.floor((validPaces.length - 1) / 2)],
      method: defaulted ? 'default' : 'lower_median',
      defaulted,
    },
    budget: {
      tripPerPerson,
      participantMinimum,
      participantDistribution,
      participantRanges,
      planningTarget: tripPerPerson ?? participantMinimum,
      source: tripPerPerson !== null ? 'trip' : participantMinimum !== null ? 'participant_fallback' : 'unknown',
      scope: 'whole_trip_per_person',
    },
  };
}
