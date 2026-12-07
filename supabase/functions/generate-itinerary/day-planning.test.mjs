import { test } from 'node:test';
import assert from 'node:assert/strict';
import { buildDayPlans, DEFAULT_DAY_PLANNING_CONFIG } from './day-planning.mjs';
import { buildGroupProfile } from './preferences.mjs';
import { balancedFullDay, balancedWithExisting } from './fixtures/day-planning.mjs';

const makeContext = (overrides = {}) => ({ ...structuredClone(balancedFullDay), ...overrides });
const day = (context = makeContext(), options = {}) => buildDayPlans(context, { scope: 'trip' }, options)[0];
const entry = (id, category, title, start, end, description = '') => ({ id, category, title, starts_at: `2027-01-15T${start}:00+08:00`, ends_at: `2027-01-15T${end}:00+08:00`, description });
const meal = (plan, type) => plan.meals.find((item) => item.type === type);
const minutes = (intervals) => intervals.reduce((sum, item) => sum + item.end - item.start, 0);

for (const [pace, start, end, range, target] of [
  ['relaxed', 480, 1140, [2, 3], 2],
  ['balanced', 420, 1200, [3, 5], 4],
  ['packed', 420, 1260, [5, 7], 6],
]) test(`${pace} full-day planning uses separate activity and meal targets`, () => {
  const context = makeContext({ groupProfile: buildGroupProfile({ participantCount: 1, preferenceRows: [{ travel_pace: pace }] }) });
  const plan = day(context);
  assert.deepEqual(plan.boundaries, { start, end, source: 'pace_defaults' });
  assert.deepEqual(plan.activityTarget.fullDayRange, range);
  assert.equal(plan.activityTarget.adjustedTarget, target);
  assert.equal(plan.activityTarget.remainingCount, target);
  assert.equal(plan.meals.filter((item) => item.status === 'planned').length, 3);
  assert.ok(plan.activityTarget.adjustedTarget + 3 > 4);
  assert.equal(plan.capacity.availableMinutes, end - start);
});

test('default balanced group profile gives four activities and three meal requirements', () => {
  const context = makeContext({ groupProfile: buildGroupProfile({ participantCount: 2, preferenceRows: [] }) });
  const plan = day(context);
  assert.equal(context.groupProfile.pace.defaulted, true);
  assert.equal(plan.pace, 'balanced');
  assert.equal(plan.activityTarget.adjustedTarget, 4);
  assert.deepEqual(plan.meals.map((item) => item.status), ['planned', 'planned', 'planned']);
  assert.equal(plan.capacity.estimatedMealMinutes, 180);
  assert.equal(plan.capacity.estimatedTravelBufferMinutes, 175);
  assert.equal(plan.capacity.estimatedRestMinutes, 45);
});

test('arrival restricts the first day only; breakfast becomes inapplicable', () => {
  const context = makeContext({ trip: { starts_at: '2027-01-15', ends_at: '2027-01-16' } });
  const plans = buildDayPlans(context, {}, { arrivalAt: '2027-01-15T10:00:00+08:00' });
  assert.equal(plans[0].boundaries.start, 600);
  assert.equal(plans[1].boundaries.start, 420);
  assert.equal(meal(plans[0], 'breakfast').status, 'not_applicable');
  assert.ok(plans[0].activityTarget.reasons.includes('reduced_by_known_boundaries'));
});

test('departure restricts the last day only and does not force dinner', () => {
  const context = makeContext({ trip: { starts_at: '2027-01-15', ends_at: '2027-01-16' } });
  const plans = buildDayPlans(context, {}, { departureAt: '2027-01-16T14:00:00+08:00' });
  assert.equal(plans[0].boundaries.end, 1200);
  assert.equal(plans[1].boundaries.end, 840);
  assert.equal(meal(plans[1], 'dinner').status, 'not_applicable');
});

test('trip timestamps do not imply partial first/last days without explicit arrival and departure', () => {
  const plans = buildDayPlans(makeContext({ trip: { starts_at: '2027-01-15T15:00:00+08:00', ends_at: '2027-01-17T10:00:00+08:00' } }));
  assert.ok(plans.every((plan) => plan.boundaries.start === 420 && plan.boundaries.end === 1200));
  assert.ok(plans.every((plan) => plan.boundaryAssumptions.includes('arrival_time_unavailable_no_partial_day_inferred')));
  assert.ok(plans.every((plan) => plan.boundaryAssumptions.includes('departure_time_unavailable_no_partial_day_inferred')));
});

test('Asia/Manila dates and explicit timing are independent of timestamp input offset', () => {
  const context = makeContext({ trip: { starts_at: '2027-01-14T16:00:00Z', ends_at: '2027-01-15T16:00:00Z' } });
  const plans = buildDayPlans(context, {}, { arrivalAt: '2027-01-15T02:00:00Z', departureAt: '2027-01-16T06:00:00Z' });
  assert.deepEqual(plans.map((plan) => plan.date), ['2027-01-15', '2027-01-16']);
  assert.equal(plans[0].boundaries.start, 600);
  assert.equal(plans[1].boundaries.end, 840);
  assert.ok(plans.every((plan) => plan.timeZone === 'Asia/Manila'));
});

test('existing breakfasts, lunches and dinners cover each meal exactly once', () => {
  const context = makeContext({ existingItems: [
    entry('b', 'Food', 'Breakfast', '07:00', '08:00'),
    entry('l', 'Dining', 'Lunch at a restaurant', '12:00', '13:00'),
    entry('d', 'Food', 'Dinner', '18:00', '19:00'),
    entry('second-l', 'Food', 'Lunch', '12:00', '12:30'),
  ] });
  const plan = day(context);
  assert.equal(plan.meals.length, 3);
  assert.deepEqual(plan.meals.map((item) => item.status), ['covered_existing', 'covered_existing', 'covered_existing']);
  assert.equal(meal(plan, 'lunch').existingEntryId, 'second-l');
  assert.equal(plan.capacity.estimatedMealMinutes, 0);
  assert.equal(plan.activityTarget.existingCount, 0);
});

test('generic restaurant, coffee and snack visits do not automatically cover meals', () => {
  const plan = day(makeContext({ existingItems: [entry('r', 'Food', 'Restaurant visit for coffee', '12:00', '12:30')] }));
  assert.notEqual(meal(plan, 'lunch').status, 'covered_existing');
  assert.ok(plan.warnings.some((warning) => warning.code === 'ambiguous_existing_meal' && warning.mealType === 'lunch'));
});

test('explicit meal title still needs a compatible time', () => {
  const plan = day(makeContext({ existingItems: [entry('b', 'Food', 'Breakfast', '14:00', '15:00')] }));
  assert.notEqual(meal(plan, 'breakfast').status, 'covered_existing');
});

test('hotel reservation without explicit included meals does not cover breakfast', () => {
  const plan = day(makeContext({ existingItems: [entry('hotel', 'Accommodation', 'Hotel check-in', '08:00', '09:00')] }));
  assert.notEqual(meal(plan, 'breakfast').status, 'covered_existing');
  assert.equal(plan.activityTarget.existingCount, 0);
});

test('explicit included breakfast is recognized only while the arrangement overlaps its meal window', () => {
  const plan = day(makeContext({ existingItems: [entry('hotel', 'Accommodation', 'Hotel stay', '07:00', '09:00', 'Breakfast included.')] }));
  assert.equal(meal(plan, 'breakfast').status, 'covered_existing');
  assert.equal(meal(plan, 'breakfast').existingEntryId, 'hotel');
  assert.notEqual(meal(day(makeContext({ existingItems: [entry('hotel', 'Accommodation', 'Hotel stay', '14:00', '15:00', 'Breakfast included.')] })), 'breakfast').status, 'covered_existing');
});

test('negative or uncertain meal descriptions do not establish coverage', () => {
  for (const description of ['No breakfast included.', 'Breakfast is not included.', 'Breakfast included?', 'Maybe breakfast included.', 'Not including breakfast.', 'Breakfast included on request.', 'Breakfast included, subject to availability.']) {
    const plan = day(makeContext({ existingItems: [entry('hotel', 'Accommodation', 'Hotel', '07:00', '09:00', description)] }));
    assert.equal(meal(plan, 'breakfast').status, 'unresolved', description);
  }
});

test('cancelled meals and descriptions of meal options do not establish coverage', () => {
  for (const title of ['Breakfast cancelled', 'Breakfast options', 'Breakfast optional', 'Breakfast TBD']) {
    const plan = day(makeContext({ existingItems: [entry('b', 'Food', title, '07:00', '09:00')] }));
    assert.equal(meal(plan, 'breakfast').status, 'unresolved');
  }
});

test('long activities blocking meal windows leave unresolved meals without assuming arrangements', () => {
  const plan = day(makeContext({ existingItems: [entry('tour', 'Activity', 'Full-day excursion', '09:00', '17:30')] }));
  assert.equal(meal(plan, 'lunch').status, 'unresolved');
  assert.equal(plan.activityTarget.existingCount, 1);
  assert.equal(plan.activityTarget.remainingCount, 0);
  assert.ok(plan.activityTarget.reasons.includes('long_existing_activities_reduce_capacity'));
});

test('an explicitly provided tour meal can cover its corresponding window', () => {
  const plan = day(makeContext({ existingItems: [entry('tour', 'Activity', 'Excursion', '09:00', '17:30', 'Lunch included.')] }));
  assert.equal(meal(plan, 'lunch').status, 'covered_existing');
  assert.equal(plan.activityTarget.existingCount, 1);
});

test('existing fixture reduces four activities to two additions and three meals to one addition', () => {
  const plan = day(balancedWithExisting);
  assert.equal(plan.activityTarget.adjustedTarget, 4);
  assert.equal(plan.activityTarget.existingCount, 2);
  assert.equal(plan.activityTarget.remainingCount, 2);
  assert.deepEqual(plan.meals.map((item) => item.status), ['covered_existing', 'covered_existing', 'planned']);
  assert.equal(plan.capacity.availableMinutes, 540);
  assert.equal(plan.capacity.estimatedMealMinutes, 60);
  assert.deepEqual(plan.availableIntervals, [{ start: 480, end: 540 }, { start: 600, end: 720 }, { start: 780, end: 840 }, { start: 900, end: 1200 }]);
});

test('fully occupied days do not force new meals or activities', () => {
  const plan = day(makeContext({ existingItems: [entry('full', 'Activity', 'Existing full-day event', '07:00', '20:00')] }));
  assert.deepEqual(plan.availableIntervals, []);
  assert.equal(plan.capacity.availableMinutes, 0);
  assert.equal(plan.capacity.estimatedActivityCapacity, 0);
  assert.equal(plan.activityTarget.remainingCount, 0);
  assert.equal(plan.activityTarget.adjustedTarget, 1);
  assert.ok(plan.meals.every((item) => item.status === 'unresolved'));
});

test('overlapping and touching intervals merge without double-counting occupied time', () => {
  const plan = day(makeContext({ existingItems: [
    entry('b', 'Activity', 'Second', '10:00', '13:00'),
    entry('a', 'Activity', 'First', '09:00', '12:00'),
    entry('c', 'Travel', 'Transfer', '13:00', '14:00'),
  ] }));
  assert.deepEqual(plan.occupiedIntervals, [{ start: 540, end: 840, existingEntryIds: ['a', 'b', 'c'] }]);
  assert.equal(plan.capacity.availableMinutes, 480);
  assert.equal(plan.activityTarget.existingCount, 2);
});

test('missing, malformed, zero-length and reversed entry times warn without inventing occupied time', () => {
  const items = [
    { id: 'missing', category: 'Activity', title: 'Unknown schedule' },
    { ...entry('invalid', 'Activity', 'Invalid', '10:00', '11:00'), ends_at: 'bad time' },
    entry('zero', 'Activity', 'Zero', '10:00', '10:00'),
    entry('reversed', 'Activity', 'Reversed', '12:00', '10:00'),
    { ...entry('no-zone', 'Food', 'Lunch', '12:00', '13:00'), starts_at: '2027-01-15T12:00:00', ends_at: '2027-01-15T13:00:00' },
  ];
  const plan = day(makeContext({ existingItems: items }));
  assert.equal(plan.capacity.uncertain, true);
  assert.equal(plan.warnings.filter((warning) => ['invalid_existing_entry_times', 'unplaced_existing_entry'].includes(warning.code)).length, 5);
  assert.deepEqual(plan.occupiedIntervals, []);
  assert.equal(plan.activityTarget.existingCount, 0);
});

test('invalid calendar dates are not silently rolled into a valid scheduled day', () => {
  const plan = day(makeContext({ existingItems: [{ id: 'bad-date', starts_at: '2027-02-30T08:00:00+08:00', ends_at: '2027-02-30T09:00:00+08:00' }] }));
  assert.equal(plan.capacity.uncertain, true);
  assert.deepEqual(plan.occupiedIntervals, []);
});

test('cross-midnight entries are clipped into each affected local day', () => {
  const plans = buildDayPlans(makeContext({
    trip: { starts_at: '2027-01-15', ends_at: '2027-01-16' },
    existingItems: [{ id: 'overnight', category: 'Activity', starts_at: '2027-01-15T19:00:00+08:00', ends_at: '2027-01-16T08:00:00+08:00' }],
  }));
  assert.deepEqual(plans[0].occupiedIntervals, [{ start: 1140, end: 1200, existingEntryIds: ['overnight'] }]);
  assert.deepEqual(plans[1].occupiedIntervals, [{ start: 420, end: 480, existingEntryIds: ['overnight'] }]);
  assert.ok(plans.every((plan) => plan.activityTarget.existingCount === 1));
});

test('insufficient contiguous meal capacity remains unresolved even with free time elsewhere', () => {
  const plan = day(makeContext({ existingItems: [entry('middle', 'Activity', 'Meeting', '07:30', '08:30')] }));
  assert.equal(meal(plan, 'breakfast').status, 'unresolved');
  assert.ok(plan.capacity.availableMinutes > 600);
  assert.ok(meal(plan, 'breakfast').candidateIntervals.every((interval) => interval.end - interval.start < 60));
});

test('partial-day timing can leave insufficient time for any new activity', () => {
  const plan = day(makeContext(), { arrivalAt: '2027-01-15T18:45:00+08:00', departureAt: '2027-01-15T19:30:00+08:00' });
  assert.equal(plan.capacity.availableMinutes, 45);
  assert.equal(plan.activityTarget.remainingCount, 0);
  assert.equal(meal(plan, 'dinner').status, 'unresolved');
});

test('no time within pace boundaries produces a valid empty day', () => {
  const plan = day(makeContext(), { arrivalAt: '2027-01-15T22:00:00+08:00' });
  assert.equal(plan.boundaries.start, plan.boundaries.end);
  assert.equal(plan.activityTarget.adjustedTarget, 0);
  assert.equal(plan.capacity.availableMinutes, 0);
  assert.ok(plan.meals.every((item) => item.status === 'not_applicable'));
});

test('single-day scope preserves actual day numbering and ignores unrelated scheduled entries', () => {
  const context = makeContext({ trip: { starts_at: '2027-01-15', ends_at: '2027-01-17' }, existingItems: [entry('first-only', 'Activity', 'First day', '07:00', '20:00')] });
  const plans = buildDayPlans(context, { scope: 'day', selected_day: 2 });
  assert.equal(plans.length, 1);
  assert.equal(plans[0].date, '2027-01-16');
  assert.equal(plans[0].dayNumber, 2);
  assert.equal(plans[0].activityTarget.remainingCount, 4);
  assert.deepEqual(plans[0].occupiedIntervals, []);
});

test('whole-trip days calculate independent capacity', () => {
  const plans = buildDayPlans(makeContext({ trip: { starts_at: '2027-01-15', ends_at: '2027-01-17' }, existingItems: [entry('busy-first', 'Activity', 'First day', '07:00', '20:00')] }));
  assert.deepEqual(plans.map((plan) => plan.capacity.availableMinutes), [0, 780, 780]);
  assert.deepEqual(plans.map((plan) => plan.activityTarget.remainingCount), [0, 4, 4]);
});

test('legacy supported categories are recognized without mapping unknown or travel categories to activities', () => {
  const plan = day(makeContext({ existingItems: [
    entry('s', 'Sightseeing', 'Visit', '09:00', '09:30'), entry('p', 'Place', 'Visit', '10:00', '10:30'),
    entry('c', 'Check-in', 'Hotel', '14:00', '14:30'), entry('pc', 'Place/Check-in', 'Hotel', '15:00', '15:30'),
    entry('t', 'Travel', 'Transfer', '16:00', '16:30'), entry('u', 'Custom', 'Something', '17:00', '17:15'),
  ] }));
  assert.equal(plan.activityTarget.existingCount, 2);
  assert.ok(plan.warnings.some((warning) => warning.code === 'unknown_existing_category' && warning.existingEntryId === 'u'));
});

test('long accommodation reservations warn rather than assuming all-day availability or included meals', () => {
  const plan = day(makeContext({ existingItems: [entry('hotel', 'Accommodation', 'Stay', '07:00', '20:00')] }));
  assert.equal(plan.capacity.availableMinutes, 0);
  assert.ok(plan.warnings.some((warning) => warning.code === 'accommodation_interval_blocks_planning'));
  assert.ok(plan.meals.every((item) => item.status === 'unresolved'));
});

test('existing activity counts above a planning target are preserved without adding more', () => {
  const items = Array.from({ length: 6 }, (_, i) => entry(`a${i}`, 'Activity', 'Existing', `${String(9 + i).padStart(2, '0')}:00`, `${String(9 + i).padStart(2, '0')}:15`));
  const plan = day(makeContext({ existingItems: items }));
  assert.equal(plan.activityTarget.adjustedTarget, 6);
  assert.equal(plan.activityTarget.existingCount, 6);
  assert.equal(plan.activityTarget.remainingCount, 0);
  assert.ok(plan.activityTarget.reasons.includes('existing_activities_exceed_planning_target'));
});

test('all planning defaults can be overridden without mutating the exported defaults', () => {
  const plan = day(makeContext(), { config: { paces: { balanced: { start: 540, end: 1080, activityRange: [1, 2], activityMinutes: 120, mealMinutes: 30, travelBufferMinutes: 10, restMinutes: 20 } }, mealWindows: { breakfast: { start: 540, end: 600 } }, minimumMealCoverageMinutes: 20 } });
  assert.equal(plan.boundaries.start, 540);
  assert.equal(plan.boundaries.end, 1080);
  assert.deepEqual(plan.activityTarget.fullDayRange, [1, 2]);
  assert.equal(meal(plan, 'breakfast').estimatedDuration, 30);
  assert.equal(meal(plan, 'breakfast').window.start, 540);
  assert.equal(plan.capacity.defaultActivityDuration, 120);
  assert.equal(DEFAULT_DAY_PLANNING_CONFIG.paces.balanced.start, 420);
});

test('invalid config, scope, selected days and explicit timing fail clearly', () => {
  for (const config of [
    { paces: { balanced: { activityMinutes: 0 } } },
    { paces: { balanced: { start: 1200, end: 420 } } },
    { paces: { balanced: { activityRange: [7, 2] } } },
    { mealWindows: { lunch: { start: 500, end: 800 } } },
  ]) assert.throws(() => day(makeContext(), { config }), /Invalid day planning configuration/);
  assert.throws(() => buildDayPlans(makeContext(), { scope: 'other' }), /Invalid generation scope/);
  for (const selected_day of [0, 2, 1.5, '1', undefined]) assert.throws(() => buildDayPlans(makeContext(), { scope: 'day', selected_day }), /Invalid selected day/);
  assert.throws(() => day(makeContext(), { arrivalAt: '2027-01-15T10:00:00' }), /Invalid explicit trip timing/);
  assert.throws(() => day(makeContext(), { arrivalAt: '2027-01-15T19:00:00+08:00', departureAt: '2027-01-15T08:00:00+08:00' }), /Invalid explicit trip timing/);
});

test('respects the existing 14-day supported trip duration and validates dates', () => {
  assert.equal(buildDayPlans(makeContext({ trip: { starts_at: '2027-01-01', ends_at: '2027-01-14' } })).length, 14);
  assert.throws(() => day(makeContext({ trip: { starts_at: '2027-01-01', ends_at: '2027-01-15' } })), /between 1 and 14 days/);
  for (const trip of [{}, { starts_at: '2027-02-30', ends_at: '2027-03-01' }, { starts_at: '2027-01-16', ends_at: '2027-01-15' }, { starts_at: '2027-01-15T12:00:00+08:00', ends_at: '2027-01-15T10:00:00+08:00' }]) assert.throws(() => day(makeContext({ trip })), /Trip dates/);
});

test('deterministic planning preserves inputs, maintains interval accounting and calls no providers', () => {
  const context = structuredClone(balancedWithExisting);
  const snapshot = structuredClone(context);
  const originalFetch = globalThis.fetch;
  globalThis.fetch = () => { throw new Error('Phase 3 must not call a provider'); };
  try {
    const expected = day(context);
    assert.deepEqual(day({ ...context, existingItems: [...context.existingItems].reverse() }), expected);
    assert.deepEqual(day(context), expected);
    assert.deepEqual(context, snapshot);
    assert.equal(minutes(expected.occupiedIntervals) + minutes(expected.availableIntervals), expected.boundaries.end - expected.boundaries.start);
    const output = JSON.stringify(expected);
    assert.ok(!output.includes('groupProfile'));
    assert.ok(!output.includes('requirementProfiles'));
  } finally { globalThis.fetch = originalFetch; }
});
