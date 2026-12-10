import { test } from 'node:test';
import assert from 'node:assert/strict';
import { buildGroupProfile } from './preferences.mjs';

const profile = (preferenceRows, options = {}) => buildGroupProfile({ participantCount: preferenceRows.length, preferenceRows, ...options });

test('counts identical selections once per participant and deduplicates identical requirement profiles', () => {
  const row = { preferred_activities: ['Museums'], dietary_preferences: ['Vegan'], allergies: ['Peanuts'] };
  const result = profile([row, row]);
  assert.deepEqual(result.activities, [{ value: 'Museums', count: 2, percentage: 100 }]);
  assert.deepEqual(result.dietaryCounts, [{ value: 'Vegan', count: 2 }]);
  assert.deepEqual(result.allergyCounts, [{ value: 'Peanuts', count: 2 }]);
  assert.deepEqual(result.requirementProfiles, [{ id: 'profile-1', dietaryRequirements: ['Vegan'], allergies: ['Peanuts'], count: 2 }]);
});

test('ranks activity popularity while retaining minority interests', () => {
  const result = profile([
    { preferred_activities: ['Hiking', 'Museums'] },
    { preferred_activities: ['Museums'] },
    { preferred_activities: ['Museums', 'Beaches'] },
  ]);
  assert.deepEqual(result.activities, [
    { value: 'Museums', count: 3, percentage: 100 },
    { value: 'Beaches', count: 1, percentage: 33.33 },
    { value: 'Hiking', count: 1, percentage: 33.33 },
  ]);
});

test('normalizes preset case and whitespace without inflating per-participant counts', () => {
  const result = profile([{
    preferred_activities: [' hiking ', 'HIKING', 'Hiking', 'food\ttrips', '', 7, null],
    dietary_preferences: ['vegan', 'Vegan', ' GLUTEN-FREE '],
    allergies: [' peanuts ', 'PEANUTS'],
  }]);
  assert.deepEqual(result.activities, [
    { value: 'Food Trips', count: 1, percentage: 100 }, { value: 'Hiking', count: 1, percentage: 100 },
  ]);
  assert.deepEqual(result.dietaryCounts, [{ value: 'Gluten-free', count: 1 }, { value: 'Vegan', count: 1 }]);
  assert.deepEqual(result.allergyCounts, [{ value: 'Peanuts', count: 1 }]);
});

test('preserves custom text, punctuation and accents with deterministic case-insensitive deduplication', () => {
  const result = profile([
    { preferred_activities: ['  pottery   workshops ', 'Pottery workshops', 'Cafe\u0301 tours'], dietary_preferences: ['No pork, please'], allergies: ['Tree nuts (incl. walnuts)'] },
    { preferred_activities: ['pottery workshops', 'Café tours'] },
  ]);
  assert.deepEqual(result.activities, [
    { value: 'Café tours', count: 2, percentage: 100 },
    { value: 'Pottery workshops', count: 2, percentage: 100 },
  ]);
  assert.deepEqual(result.dietaryCounts, [{ value: 'No pork, please', count: 1 }]);
  assert.deepEqual(result.allergyCounts, [{ value: 'Tree nuts (incl. walnuts)', count: 1 }]);
});

test('breaks popularity ties alphabetically independent of selection order', () => {
  assert.deepEqual(profile([{ preferred_activities: ['Shopping', 'Hiking', 'Beaches'] }]).activities.map((x) => x.value), ['Beaches', 'Hiking', 'Shopping']);
});

test('uses all eligible participants as the percentage denominator, including missing rows', () => {
  const result = profile([{ preferred_activities: ['Hiking'] }, {}], { participantCount: 4 });
  assert.deepEqual(result.activities, [{ value: 'Hiking', count: 1, percentage: 25 }]);
  assert.deepEqual(result.preferenceCoverage, {
    withPreferenceRows: 2, missingPreferenceRows: 2,
    participantsWithActivities: 1, participantsWithDietaryRequirements: 0,
    participantsWithAllergies: 0, participantsWithValidPace: 0, participantsWithValidBudget: 0,
  });
  assert.equal(result.requirementProfiles[0].count, 2);
});

test('distinguishes no preference rows from existing empty or null-valued rows', () => {
  const missing = profile([], { participantCount: 2 });
  const empty = profile([{ preferred_activities: [], dietary_preferences: [], allergies: [] }, { preferred_activities: null, dietary_preferences: null, allergies: null }]);
  assert.equal(missing.preferenceCoverage.missingPreferenceRows, 2);
  assert.deepEqual(missing.requirementProfiles, []);
  assert.equal(empty.preferenceCoverage.missingPreferenceRows, 0);
  assert.deepEqual(empty.activities, []);
  assert.deepEqual(empty.requirementProfiles, [{ id: 'profile-1', dietaryRequirements: [], allergies: [], count: 2 }]);
});

test('empty groups do not produce NaN percentages or invented budgets', () => {
  const result = profile([]);
  assert.deepEqual(result.activities, []);
  assert.equal(result.budget.planningTarget, null);
  assert.equal(result.pace.chosen, 'balanced');
});

test('invalid or null travel pace values default to balanced', () => {
  const result = profile([{}, { travel_pace: null }, { travel_pace: 'fast' }, { travel_pace: 'RELAXED' }, { travel_pace: 1 }]);
  assert.deepEqual(result.pace, { counts: { relaxed: 0, balanced: 0, packed: 0 }, chosen: 'balanced', method: 'default', defaulted: true });
});

test('uses the median for odd valid pace selections and ignores invalid selections', () => {
  const result = profile(['packed', 'balanced', 'relaxed', null].map((travel_pace) => ({ travel_pace })));
  assert.deepEqual(result.pace, { counts: { relaxed: 1, balanced: 1, packed: 1 }, chosen: 'balanced', method: 'lower_median', defaulted: false });
  assert.equal(result.preferenceCoverage.participantsWithValidPace, 3);
});

test('uses the slower middle pace for even selections', () => {
  assert.equal(profile(['packed', 'relaxed'].map((travel_pace) => ({ travel_pace }))).pace.chosen, 'relaxed');
  const result = profile(['packed', 'packed', 'balanced', 'relaxed'].map((travel_pace) => ({ travel_pace })));
  assert.equal(result.pace.chosen, 'balanced');
  assert.equal(result.pace.defaulted, false);
});

test('preserves multiple dietary and allergy requirements together without majority voting', () => {
  const result = profile([
    { dietary_preferences: ['Vegan', 'Gluten-free'], allergies: ['Peanuts', 'Sesame'] },
    { dietary_preferences: ['Pescatarian'], allergies: ['Shellfish'] },
    { dietary_preferences: [], allergies: [] },
    { dietary_preferences: ['Pescatarian'], allergies: ['Shellfish'] },
  ]);
  assert.equal(result.dietaryCounts.find((x) => x.value === 'Vegan').count, 1);
  assert.equal(result.allergyCounts.find((x) => x.value === 'Peanuts').count, 1);
  assert.deepEqual(result.requirementProfiles.map(({ id, ...rest }) => rest), [
    { dietaryRequirements: ['Gluten-free', 'Vegan'], allergies: ['Peanuts', 'Sesame'], count: 1 },
    { dietaryRequirements: ['Pescatarian'], allergies: ['Shellfish'], count: 2 },
    { dietaryRequirements: [], allergies: [], count: 1 },
  ]);
});

test('combination identity includes both dietary requirements and allergies', () => {
  const result = profile([
    { dietary_preferences: ['Vegan'], allergies: ['Peanuts'] },
    { dietary_preferences: ['Vegan'], allergies: ['Shellfish'] },
    { dietary_preferences: ['Pescatarian'], allergies: ['Peanuts'] },
  ]);
  assert.equal(result.requirementProfiles.length, 3);
  assert.ok(result.requirementProfiles.every((x) => x.count === 1));
});

test('identical normalized combinations deduplicate despite array order and spelling variants', () => {
  const result = profile([
    { dietary_preferences: [' vegan ', 'No pork'], allergies: ['Peanuts', 'Sesame'] },
    { dietary_preferences: ['no pork', 'Vegan', 'Vegan'], allergies: ['sesame', 'peanuts', 'peanuts'] },
  ]);
  assert.deepEqual(result.requirementProfiles, [{ id: 'profile-1', dietaryRequirements: ['No pork', 'Vegan'], allergies: ['Peanuts', 'Sesame'], count: 2 }]);
});

test('organizer budget takes precedence while preserving conflicting participant affordability', () => {
  const result = profile([2000, 5000, '2000.00', null].map((budget_preference) => ({ budget_preference })), { tripBudgetPerPerson: '8000.50' });
  assert.deepEqual(result.budget, {
    tripPerPerson: 8000.5, participantMinimum: 2000,
    participantDistribution: [{ amount: 2000, count: 2 }, { amount: 5000, count: 1 }],
    participantRanges: [{ min: 2000, max: 2000, count: 2 }, { min: 5000, max: 5000, count: 1 }],
    planningTarget: 8000.5, source: 'trip', scope: 'whole_trip_per_person',
  });
  assert.equal(result.preferenceCoverage.participantsWithValidBudget, 3);
});

test('uses the lowest participant budget when a valid trip budget is unavailable', () => {
  for (const tripBudgetPerPerson of [undefined, null, '', ' ', -1, 'bad', Infinity, false, [], '0x10']) {
    const result = profile([{ budget_preference: 5000 }, { budget_preference: '2000.00' }], { tripBudgetPerPerson });
    assert.equal(result.budget.tripPerPerson, null);
    assert.equal(result.budget.planningTarget, 2000);
    assert.equal(result.budget.source, 'participant_fallback');
  }
});

test('zero is a valid trip or participant budget and is distinct from null', () => {
  assert.equal(profile([{ budget_preference: 2000 }], { tripBudgetPerPerson: 0 }).budget.planningTarget, 0);
  assert.equal(profile([{ budget_preference: 0 }, { budget_preference: null }]).budget.planningTarget, 0);
  assert.equal(profile([{ budget_preference: '0.00' }]).budget.participantMinimum, 0);
  assert.equal(profile([{ budget_preference: null }]).budget.planningTarget, null);
});

test('invalid participant budgets are ignored and missing budgets stay unknown', () => {
  const result = profile([null, undefined, '', '  ', false, true, [], {}, -1, '-1', NaN, Infinity, 'Infinity', '0x10', '2000 pesos'].map((budget_preference) => ({ budget_preference })));
  assert.deepEqual(result.budget, { tripPerPerson: null, participantMinimum: null, participantDistribution: [], participantRanges: [], planningTarget: null, source: 'unknown', scope: 'whole_trip_per_person' });
  assert.equal(result.preferenceCoverage.participantsWithValidBudget, 0);
});

test('output is deterministic across participant and selection retrieval order without mutating inputs', () => {
  const rows = [
    { preferred_activities: ['Museums', 'pottery', 'Hiking'], dietary_preferences: ['vegan', 'No pork'], allergies: ['peanuts', 'sesame'], travel_pace: 'packed', budget_preference: 5000 },
    { preferred_activities: ['Pottery', 'Hiking'], dietary_preferences: ['no pork', 'Vegan'], allergies: ['Sesame', 'Peanuts'], travel_pace: 'relaxed', budget_preference: '2000' },
    {},
  ];
  const snapshot = structuredClone(rows);
  const expected = profile(rows, { participantCount: 4, tripBudgetPerPerson: 7000 });
  for (const order of [rows, [...rows].reverse(), [rows[1], rows[2], rows[0]]]) {
    const shuffled = order.map((row) => Object.fromEntries(Object.entries(row).map(([field, value]) => [field, Array.isArray(value) ? [...value].reverse() : value])));
    assert.deepEqual(profile(shuffled, { participantCount: 4, tripBudgetPerPerson: 7000 }), expected);
  }
  assert.deepEqual(rows, snapshot);
});

test('range upper bounds cap affordability while both bounds are retained deterministically', () => {
  const rows = [
    { budget_min: 2000, budget_max: 10000, budget_preference: 1 },
    { budget_min: '500.50', budget_max: '5000.75' },
    { budget_min: 2000, budget_max: 10000 },
    { budget_min: 0, budget_max: 0 },
  ];
  const result = profile(rows);
  assert.deepEqual(result.budget.participantRanges, [
    { min: 0, max: 0, count: 1 },
    { min: 500.5, max: 5000.75, count: 1 },
    { min: 2000, max: 10000, count: 2 },
  ]);
  assert.equal(result.budget.planningTarget, 0);
  assert.equal(profile(rows.slice(0, 3)).budget.planningTarget, 5000.75);
  assert.equal(result.preferenceCoverage.participantsWithValidBudget, 4);
  assert.deepEqual(profile([...rows].reverse()), result);
});

test('invalid or unknown explicit ranges never fall back to a stale scalar', () => {
  const invalid = [
    { budget_min: null, budget_max: null }, { budget_min: 500 },
    { budget_max: 2000 }, { budget_min: 500, budget_max: null },
    { budget_min: 3000, budget_max: 2000 }, { budget_min: -1, budget_max: 2000 },
    { budget_min: 0, budget_max: Infinity }, { budget_min: NaN, budget_max: 2000 },
    { budget_min: false, budget_max: 2000 }, { budget_min: '', budget_max: 2000 },
  ];
  const result = profile(invalid.map((row) => ({ ...row, budget_preference: 2000 })));
  assert.equal(result.budget.planningTarget, null);
  assert.deepEqual(result.budget.participantRanges, []);
  assert.equal(result.preferenceCoverage.participantsWithValidBudget, 0);
});

test('profiles omit database identities and use only local ordinal identifiers', () => {
  const result = profile([{ user_id: 'private-user-id', name: 'Private Person', email: 'private@example.test', preferred_activities: ['Museums'], dietary_preferences: ['Vegan'], allergies: ['Peanuts'] }]);
  const serialized = JSON.stringify(result);
  for (const identity of ['private-user-id', 'Private Person', 'private@example.test', 'user_id', 'email']) assert.ok(!serialized.includes(identity));
  assert.equal(result.requirementProfiles[0].id, 'profile-1');
});

test('invalid row coverage fails without including sensitive input in the error', () => {
  for (const input of [
    { participantCount: 0, preferenceRows: [{}] },
    { participantCount: -1, preferenceRows: [] },
    { participantCount: 1, preferenceRows: [null] },
    { participantCount: 1.5, preferenceRows: [] },
  ]) assert.throws(() => buildGroupProfile(input), /^TypeError: Invalid participant preference coverage$/);
});
