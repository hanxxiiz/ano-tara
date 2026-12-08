import { test } from 'node:test';
import assert from 'node:assert/strict';
import { buildDayPlans } from './day-planning.mjs';
import { buildGroupProfile } from './preferences.mjs';
import { buildResearchPlan, externalTerm, minimizedRequirements, runTargetedResearch } from './targeted-research.mjs';
import { createCandidateRuntime } from './candidate-runtime.mjs';
import { phase4Context, phase4Config, phase4Options, mockCandidateFetch } from './fixtures/candidate-discovery.mjs';

test('targets separate activity and restaurant research using popular and minority interests', () => {
  const context = structuredClone(phase4Context);
  const plan = buildResearchPlan(context, buildDayPlans(context));
  assert.equal(plan.activityCount, 4);
  assert.equal(plan.mealCount, 3);
  assert.deepEqual(plan.goals, { restaurants: 6, activities: 8 });
  assert.match(plan.activityQueries[0], /Nature Trips.*Museums/);
  assert.match(plan.activityQueries[1], /Sightseeing/);
  assert.match(plan.restaurantQueries[0], /breakfast lunch dinner.*menus/);
  assert.match(plan.restaurantQueries[1], /Vegan and Peanuts allergy/);
  assert.match(plan.restaurantQueries[1], /Pescatarian and Shellfish allergy/);
  assert.equal(plan.budget.planningTarget, 8000);
  assert.equal(plan.budget.participantMinimum, 2000);
  assert.equal(plan.budget.preferredMinimum, 5000);
  assert.equal(plan.budget.preferredRangesOverlap, false);
  assert.equal(plan.budget.participantRanges, undefined);
  assert.ok(plan.discovery.some((job) => job.term === 'park'));
  assert.ok(plan.discovery.some((job) => job.term === 'museum'));
});

test('covered, inapplicable and capacity-blocked meals do not trigger restaurant research', () => {
  const context = structuredClone(phase4Context);
  const days = buildDayPlans(context);
  const statuses = ['covered_existing', 'not_applicable', 'unresolved'];
  days[0].meals.forEach((meal, index) => { meal.status = statuses[index]; meal.candidateIntervals = []; });
  const plan = buildResearchPlan(context, days);
  assert.equal(plan.mealCount, 0);
  assert.deepEqual(plan.restaurantQueries, []);
  assert.ok(plan.days[0].meals.some((meal) => meal.type === 'dinner' && !meal.needsCandidates));
  assert.ok(!plan.discovery.some((job) => job.kind === 'restaurant'));
});

test('range projections distinguish overlapping, conflicting and unknown preferences', () => {
  for (const [rows, minimum, upper, overlap] of [
    [[{ budget_min: 2000, budget_max: 10000 }, { budget_min: 500, budget_max: 5000 }], 2000, 5000, true],
    [[{ budget_min: 5000, budget_max: 10000 }, { budget_min: 0, budget_max: 2000 }], 5000, 2000, false],
    [[{ budget_min: null, budget_max: null }], null, null, null],
  ]) {
    const context = structuredClone(phase4Context);
    context.groupProfile = buildGroupProfile({ participantCount: rows.length, preferenceRows: rows });
    const plan = buildResearchPlan(context, buildDayPlans(context));
    assert.equal(plan.budget.preferredMinimum, minimum);
    assert.equal(plan.budget.participantMinimum, upper);
    assert.equal(plan.budget.preferredRangesOverlap, overlap);
    assert.equal(plan.budget.participantRanges, undefined);
  }
});

test('single-day scope preserves trip numbering and whole-trip shares queries and restaurant pool', () => {
  const context = structuredClone(phase4Context);
  context.trip.ends_at = '2027-01-17';
  const single = buildResearchPlan(context, buildDayPlans(context, { scope: 'day', selected_day: 2 }));
  const whole = buildResearchPlan(context, buildDayPlans(context));
  assert.equal(single.days[0].dayNumber, 2);
  assert.equal(single.days[0].date, '2027-01-16');
  assert.equal(whole.activityCount, 12);
  assert.equal(whole.mealCount, 9);
  assert.equal(whole.goals.restaurants, single.goals.restaurants);
  assert.equal(whole.goals.activities, 20);
  assert.deepEqual(whole.activityQueries, single.activityQueries);
  assert.deepEqual(whole.restaurantQueries, single.restaurantQueries);
});

test('research query limits are independent and zero activity budget does not consume restaurant allocation', () => {
  const context = structuredClone(phase4Context);
  const plan = buildResearchPlan(context, buildDayPlans(context), { tavilyActivity: 0, tavilyRestaurant: 1 });
  assert.deepEqual(plan.activityQueries, []);
  assert.equal(plan.restaurantQueries.length, 1);
});

test('external projections omit identities and risky custom details while retaining server-side requirements', () => {
  const context = structuredClone(phase4Context);
  context.groupProfile = buildGroupProfile({ participantCount: 2, preferenceRows: [{
    name: 'PRIVATE PERSON', email: 'private@example.test', user_id: 'private-id',
    preferred_activities: ['Museums', 'Email private@example.test', 'My name is PRIVATE PERSON'],
    dietary_preferences: ['Vegan', 'Contact private@example.test'], allergies: ['Peanuts', 'Call 09123456789'],
  }] });
  const plan = buildResearchPlan(context, buildDayPlans(context));
  const serialized = JSON.stringify(plan);
  for (const value of ['PRIVATE PERSON', 'private@example.test', 'private-id', '09123456789', 'participantCount', 'participantDistribution']) assert.ok(!serialized.includes(value));
  assert.equal(plan.privacy.suppressedCustomData, true);
  assert.equal(plan.privacy.incompletePreferences, true);
  assert.equal(context.groupProfile.requirementProfiles[0].allergies.length, 2);
  assert.equal(minimizedRequirements(context.groupProfile)[0].undisclosedRequirements, true);
  assert.equal(externalTerm('pottery workshops'), 'pottery workshops');
});

test('targeted research shares and bounds source results and uses basic search explicitly', async () => {
  const context = structuredClone(phase4Context), requests = [];
  const runtime = createCandidateRuntime(phase4Options.limits, { now: phase4Options.now });
  const original = globalThis.fetch;
  globalThis.fetch = mockCandidateFetch(requests);
  try {
    const plan = buildResearchPlan(context, buildDayPlans(context));
    const first = await runTargetedResearch(plan, phase4Config, runtime);
    const again = await runTargetedResearch(plan, phase4Config, runtime);
    assert.deepEqual(first, again);
    assert.equal(requests.length, 4);
    assert.equal(runtime.usage.tavilyActivity, 2);
    assert.equal(runtime.usage.tavilyRestaurant, 2);
    assert.ok(first.every((source) => source.id && source.url && source.excerpt && source.retrievedAt));
    assert.ok(requests.every(({ body }) => body.search_depth === 'basic' && body.auto_parameters === false && body.include_raw_content === false));
  } finally { globalThis.fetch = original; }
});

test('unconfigured Tavily leaves structured limitations and no fabricated research', async () => {
  const runtime = createCandidateRuntime(phase4Options.limits);
  const result = await runTargetedResearch(buildResearchPlan(phase4Context, buildDayPlans(phase4Context)), {}, runtime);
  assert.deepEqual(result, []);
  assert.equal(runtime.usage.tavilyActivity, 0);
  assert.ok(runtime.limitations.some((item) => item.code === 'tavily_unconfigured'));
});
