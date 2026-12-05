import { test } from 'node:test';
import assert from 'node:assert/strict';
import { constructSchedule } from './scheduling.mjs';
import { createCandidateRuntime } from './candidate-runtime.mjs';
import { prepareRankedCandidates } from './candidate-workflow.mjs';
import { phase4Context, phase4Config, phase4Options, mockCandidateFetch } from './fixtures/candidate-discovery.mjs';

async function scenario(work, { context = structuredClone(phase4Context), routeMinutes = 10, route, limits = {}, input = {}, dayPlanning } = {}) {
  const requests = [], routing = [], original = globalThis.fetch;
  let clock = phase4Options.now();
  const runtime = createCandidateRuntime({ minProviderIntervalMs: 0, ...limits }, { now: () => clock });
  const search = mockCandidateFetch(requests);
  globalThis.fetch = async (url, options) => {
    if (!String(url).includes('/routing/')) return await search(url, options);
    routing.push({ url: String(url), options });
    return route ? await route(new URL(url), routing.length) : Response.json({ routes: [{ summary: { travelTimeInSeconds: routeMinutes * 60 } }] });
  };
  try {
    const prepared = await prepareRankedCandidates(context, input, phase4Config, { runtime, dayPlanning });
    await work({ context, prepared, runtime, routing, requests, expire: () => { clock += 100000; }, schedule: (options = {}, config = phase4Config) => constructSchedule(context, prepared, config, { runtime, ...options }) });
  } finally { globalThis.fetch = original; }
}

function focus(prepared, { start = 540, end = 960, activities = 1, rest = 0, mealTypes = [] } = {}) {
  const day = prepared.dayPlans[0];
  day.boundaries = { start, end, source: 'test_boundaries' };
  day.availableIntervals = day.availableIntervals.map((interval) => ({ start: Math.max(start, interval.start), end: Math.min(end, interval.end) })).filter((interval) => interval.start < interval.end);
  day.activityTarget.remainingCount = activities;
  day.activityTarget.adjustedTarget = day.activityTarget.existingCount + activities;
  day.capacity.estimatedRestMinutes = rest;
  day.meals.forEach((meal) => { meal.status = mealTypes.includes(meal.type) ? 'planned' : 'not_applicable'; });
  return day;
}

function keep(prepared, key, count = 1) {
  prepared.rankings[key] = prepared.rankings[key].slice(0, count);
  prepared.rankings.alternatives[key] = [];
  return prepared.pool.find((candidate) => candidate.id === prepared.rankings[key][0]?.candidateId);
}

function hours(candidate, ranges, retrievedAt = '2027-01-15T00:00:00+08:00') {
  const claim = candidate.evidence.find((item) => item.claim === 'reported_opening_hours');
  Object.assign(claim, { status: 'confirmed', basis: 'provider', retrievedAt, details: { mode: 'nextSevenDays', timeZone: 'Asia/Manila', ranges: ranges.map(([date, start, endDate, end]) => ({ start: { date, hour: start / 60 | 0, minute: start % 60 }, end: { date: endDate, hour: end / 60 | 0, minute: end % 60 } })) } });
}

const existing = (id, start, end, extra = {}) => ({ id, category: 'Activity', title: id, location_name: id, starts_at: `2027-01-15T${start}:00+08:00`, ends_at: `2027-01-15T${end}:00+08:00`, latitude: 16.5, longitude: 120.7, ...extra });

test('balanced day fits four activities and three meals with rest and provider-reported travel', async () => {
  await scenario(async ({ prepared, schedule, routing, runtime }) => {
    const result = await schedule();
    assert.equal(result.acceptedEntries.filter((entry) => entry.kind === 'attraction').length, 4);
    assert.deepEqual(result.acceptedEntries.filter((entry) => entry.kind === 'restaurant').map((entry) => entry.mealType), ['breakfast', 'lunch', 'dinner']);
    assert.deepEqual(result.remainingRequirements, []);
    assert.equal(result.restAllowances[0].reservedMinutes, 45);
    assert.equal(result.restAllowances[0].missingMinutes, 0);
    const all = [...result.acceptedEntries.map((entry) => ({ start: entry.startMinute, end: entry.endMinute })), ...result.restIntervals].sort((a, b) => a.start - b.start);
    for (let i = 1; i < all.length; i++) assert.ok(all[i - 1].end <= all[i].start);
    assert.ok(result.travelLegs.every((leg) => leg.status === 'provider_reported' && leg.minutes === 10));
    assert.equal(runtime.usage.tomtomRouting, routing.length);
    assert.ok(routing.length <= runtime.limits.tomtomRouting);
    assert.equal(result.usage.groq, prepared.usage.groq);
    assert.equal(result.usage.tomtomActivity, prepared.usage.tomtomActivity);
  });
});

test('existing activities and meals reduce additions without modifying context', async () => {
  const context = structuredClone(phase4Context);
  context.existingItems = [existing('first', '09:00', '10:00'), existing('second', '14:00', '15:00'), existing('b', '07:00', '08:00', { category: 'Food', title: 'Breakfast' }), existing('l', '12:00', '13:00', { category: 'Food', title: 'Lunch' })];
  await scenario(async ({ schedule, context, prepared }) => {
    const snapshot = structuredClone({ context, prepared });
    const result = await schedule();
    assert.equal(result.acceptedEntries.filter((entry) => entry.kind === 'attraction').length, 2);
    assert.deepEqual(result.acceptedEntries.filter((entry) => entry.kind === 'restaurant').map((entry) => entry.mealType), ['dinner']);
    for (const entry of result.acceptedEntries) for (const original of context.existingItems) assert.ok(Date.parse(entry.ends_at) <= Date.parse(original.starts_at) || Date.parse(entry.starts_at) >= Date.parse(original.ends_at));
    assert.deepEqual({ context, prepared }, snapshot);
  }, { context, routeMinutes: 5 });
});

test('validates both predecessor and successor travel and rejects insufficient outgoing travel', async () => {
  const context = structuredClone(phase4Context);
  context.existingItems = [existing('before', '09:00', '10:00'), existing('after', '11:30', '12:30')];
  await scenario(async ({ prepared, schedule, routing }) => {
    focus(prepared, { start: 600, end: 690 }); keep(prepared, 'activities');
    const result = await schedule();
    assert.equal(result.acceptedEntries.length, 0);
    assert.ok(result.rejectedCandidates.some((item) => item.reasons.includes('insufficient_travel_to_successor')));
    assert.ok(routing.length >= 2);
  }, { context, routeMinutes: 20 });
});

test('earliest fit shifts after predecessor travel while preserving successor feasibility', async () => {
  const context = structuredClone(phase4Context);
  context.existingItems = [existing('before', '09:00', '10:00'), existing('after', '12:00', '13:00')];
  await scenario(async ({ prepared, schedule }) => {
    focus(prepared, { start: 600, end: 720 }); keep(prepared, 'activities');
    const result = await schedule();
    assert.equal(result.acceptedEntries[0].startMinute, 620);
    assert.equal(result.acceptedEntries[0].endMinute, 680);
  }, { context, routeMinutes: 20 });
});

test('cannot fit a visit when travel from the predecessor consumes its interval', async () => {
  const context = structuredClone(phase4Context); context.existingItems = [existing('before', '09:00', '10:00')];
  await scenario(async ({ prepared, schedule }) => {
    focus(prepared, { start: 600, end: 690 }); keep(prepared, 'activities');
    const result = await schedule();
    assert.equal(result.acceptedEntries.length, 0);
    assert.ok(result.rejectedCandidates[0].reasons.includes('insufficient_travel_from_predecessor'));
  }, { context, routeMinutes: 60 });
});

test('missing routing uses planning buffers with explicit per-entry uncertainty', async () => {
  await scenario(async ({ schedule, routing, runtime }) => {
    const result = await schedule({}, { ...phase4Config, tomtomKey: undefined });
    assert.equal(routing.length, 0);
    assert.equal(runtime.usage.tomtomRouting, 0);
    assert.equal(result.acceptedEntries.length, 7);
    assert.ok(result.travelLegs.every((leg) => leg.status === 'unknown' && leg.minutes === 25));
    assert.ok(result.acceptedEntries.every((entry) => entry.provisional));
    assert.ok(result.warnings.some((warning) => warning.code === 'routing_unknown_planning_buffer_used'));
    for (const entry of result.acceptedEntries) assert.equal(entry.warnings.filter((warning) => warning.code === 'routing_unknown_planning_buffer_used').length, 1);
  });
});

test('routing ceilings preserve Phase 4 usage and cache directional results', async () => {
  await scenario(async ({ schedule, routing, runtime, prepared }) => {
    const first = await schedule();
    const count = routing.length;
    const again = await constructSchedule(phase4Context, prepared, phase4Config, { runtime });
    assert.deepEqual(again.acceptedEntries, first.acceptedEntries);
    assert.equal(routing.length, count);
    assert.ok(count <= 2);
    assert.equal(first.usage.groq, prepared.usage.groq);
    assert.ok(first.warnings.some((warning) => warning.code === 'routing_unknown_planning_buffer_used'));
  }, { limits: { tomtomRouting: 2 } });
});

test('a routing rate limit stops launches and returns provisional entries and limitations', async () => {
  await scenario(async ({ schedule, routing }) => {
    const result = await schedule();
    assert.equal(routing.length, 1);
    assert.ok(result.limitations.some((item) => item.code === 'rate_limited' && item.bucket === 'tomtomRouting'));
    assert.ok(result.travelLegs.every((leg) => leg.status === 'unknown'));
  }, { route: async () => Response.json({}, { status: 429 }) });
});

test('known hours constrain a visit; no time outside the interval is used', async () => {
  await scenario(async ({ prepared, schedule }) => {
    focus(prepared, { start: 540, end: 720 });
    const candidate = keep(prepared, 'activities');
    hours(candidate, [['2027-01-15', 600, '2027-01-15', 660]]);
    const result = await schedule();
    assert.equal(result.acceptedEntries[0].startMinute, 600);
    assert.equal(result.acceptedEntries[0].endMinute, 660);
    assert.equal(result.acceptedEntries[0].openingHoursStatus, 'provider_reported');
    assert.ok(!result.acceptedEntries[0].warnings.some((warning) => warning.code === 'opening_hours_unknown_for_date'));
  });
});

test('a closed day inside the reported horizon rejects the candidate but preserves a feasible requirement', async () => {
  await scenario(async ({ prepared, schedule }) => {
    focus(prepared); const candidate = keep(prepared, 'activities');
    hours(candidate, [['2027-01-16', 540, '2027-01-16', 1020]]);
    const result = await schedule();
    assert.equal(result.acceptedEntries.length, 0);
    assert.ok(result.rejectedCandidates[0].reasons.includes('outside_reported_opening_hours_or_no_capacity'));
    assert.equal(result.remainingFeasibleRequirements.length, 1);
  });
});

test('hours outside their actual reporting horizon stay unknown instead of closing a future date', async () => {
  await scenario(async ({ prepared, schedule }) => {
    focus(prepared); const candidate = keep(prepared, 'activities');
    hours(candidate, [['2027-01-01', 540, '2027-01-01', 1020]], '2027-01-01T00:00:00+08:00');
    const result = await schedule();
    assert.equal(result.acceptedEntries.length, 1);
    assert.equal(result.acceptedEntries[0].openingHoursStatus, 'unknown');
  });
});

test('cross-midnight hours are clipped correctly and split ranges cannot be combined into a continuous visit', async () => {
  await scenario(async ({ prepared, schedule }) => {
    focus(prepared, { start: 540, end: 720 }); const candidate = keep(prepared, 'activities');
    hours(candidate, [['2027-01-14', 1380, '2027-01-15', 600]], '2027-01-14T00:00:00+08:00');
    let result = await schedule();
    assert.equal(result.acceptedEntries[0].endMinute, 600);
    candidate.estimatedVisitDuration.minutes = 90;
    hours(candidate, [['2027-01-15', 540, '2027-01-15', 600], ['2027-01-15', 630, '2027-01-15', 660]]);
    result = await schedule(); assert.equal(result.acceptedEntries.length, 0);
  });
});

test('backend ineligibility and documented dietary contradictions cannot be overridden by rankings', async () => {
  await scenario(async ({ prepared, schedule }) => {
    focus(prepared, { activities: 0, mealTypes: ['lunch'] });
    const candidate = keep(prepared, 'restaurants'); candidate.suitability.eligible = false;
    let result = await schedule(); assert.equal(result.acceptedEntries.length, 0);
    assert.deepEqual(result.rejectedCandidates[0].reasons, ['backend_ineligible']);
    candidate.suitability.eligible = true;
    candidate.evidence.push({ claim: 'allergen_handling', status: 'contradicted' });
    result = await schedule(); assert.equal(result.acceptedEntries.length, 0);
    assert.deepEqual(result.rejectedCandidates[0].reasons, ['documented_incompatibility']);
  });
});

test('restaurant entries retain dietary, allergen and current-service confirmation warnings', async () => {
  await scenario(async ({ schedule }) => {
    const result = await schedule();
    for (const entry of result.acceptedEntries.filter((item) => item.kind === 'restaurant')) {
      assert.ok(entry.warnings.some((warning) => warning.code === 'dietary_suitability_requires_confirmation'));
      assert.ok(entry.warnings.some((warning) => warning.code === 'allergen_handling_requires_direct_confirmation'));
      assert.ok(entry.warnings.some((warning) => warning.code === 'confirm_current_menu_and_service'));
      assert.equal(entry.provisional, true);
    }
  });
});

test('same-day restaurant reuse requires explicit permission for that meal', async () => {
  await scenario(async ({ prepared, schedule }) => {
    focus(prepared, { start: 420, end: 1200, activities: 0, mealTypes: ['breakfast', 'lunch', 'dinner'] });
    const candidate = keep(prepared, 'restaurants');
    const result = await schedule({ repeatVisits: [{ providerPlaceId: candidate.providerPlaceId, dayNumber: 1, mealType: 'lunch' }] });
    assert.deepEqual(result.acceptedEntries.map((entry) => entry.mealType), ['breakfast', 'lunch']);
    assert.equal(result.acceptedEntries[1].intentionalRepeat, true);
    assert.ok(result.remainingFeasibleRequirements.some((requirement) => requirement.type === 'dinner'));
  });
});

test('restaurants can repeat on different days while attractions remain distinct', async () => {
  const context = structuredClone(phase4Context); context.trip.ends_at = '2027-01-16';
  await scenario(async ({ schedule }) => {
    const result = await schedule();
    assert.equal(result.acceptedEntries.filter((entry) => entry.kind === 'restaurant').length, 6);
    assert.ok(result.acceptedEntries.filter((entry) => entry.kind === 'restaurant' && entry.dayNumber === 2).every((entry) => entry.intentionalRepeat));
    const activities = result.acceptedEntries.filter((entry) => entry.kind === 'attraction');
    assert.equal(new Set(activities.map((entry) => entry.providerPlaceId)).size, activities.length);
  }, { context });
});

test('provider aliases cannot bypass duplicate detection; separate branches remain separate', async () => {
  await scenario(async ({ prepared, schedule }) => {
    focus(prepared, { activities: 2 }); keep(prepared, 'activities', 2);
    const [a, b] = prepared.rankings.activities.map((row) => prepared.pool.find((candidate) => candidate.id === row.candidateId));
    b.providerPlaceIds.push(a.providerPlaceId);
    let result = await schedule(); assert.equal(result.acceptedEntries.length, 1);
    b.providerPlaceIds = [b.providerPlaceId]; b.name = a.name; b.position = { lat: a.position.lat + 0.0003, lon: a.position.lon };
    result = await schedule(); assert.equal(result.acceptedEntries.length, 2);
  });
});

test('backend duration cannot be shortened by a model estimate', async () => {
  await scenario(async ({ prepared, schedule }) => {
    focus(prepared, { start: 540, end: 660 }); const candidate = keep(prepared, 'activities');
    candidate.estimatedVisitDuration.minutes = 90;
    prepared.rankings.activities[0].estimatedDurationMinutes = 15;
    const result = await schedule(); assert.equal(result.acceptedEntries[0].duration.minutes, 90);
  });
});

test('rest is reserved outside meals and cannot be consumed by travel', async () => {
  const context = structuredClone(phase4Context); context.existingItems = [existing('before', '11:00', '12:00')];
  await scenario(async ({ prepared, schedule }) => {
    focus(prepared, { start: 720, end: 960, rest: 60 }); keep(prepared, 'activities');
    const result = await schedule();
    assert.equal(result.restAllowances[0].reservedMinutes, 60);
    // Rest 14:00–15:00 splits the 12:00–16:00 gap. A continuous 150-minute
    // drive plus visit cannot coexist with it, even though wall time alone fits.
    assert.equal(result.acceptedEntries.length, 0);
  }, { context, routeMinutes: 150 });
});

test('unmet rest blocks adding activities and physically insufficient slots are not called feasible', async () => {
  await scenario(async ({ prepared, schedule }) => {
    focus(prepared, { start: 690, end: 810, rest: 45, mealTypes: ['lunch'] });
    const result = await schedule();
    assert.equal(result.restAllowances[0].missingMinutes, 45);
    assert.equal(result.acceptedEntries.filter((entry) => entry.kind === 'attraction').length, 0);
    assert.ok(!result.remainingFeasibleRequirements.some((requirement) => requirement.type === 'activity'));
  });
});

test('remaining feasible requirements preserve phase metadata for Phase 5B without discovery', async () => {
  await scenario(async ({ prepared, schedule, requests }) => {
    focus(prepared); prepared.rankings.activities = []; prepared.rankings.alternatives.activities = [];
    prepared.unresolved.push({ dayNumber: 1, type: 'activity', reason: 'test_previous_gap' });
    prepared.limitations.push({ code: 'test_prior_limitation' });
    const calls = requests.length, result = await schedule();
    assert.equal(result.remainingFeasibleRequirements.length, 1);
    assert.ok(result.remainingFeasibleRequirements[0].availableIntervals.length);
    assert.ok(result.priorUnresolved.some((item) => item.reason === 'test_previous_gap'));
    assert.ok(result.limitations.some((item) => item.code === 'test_prior_limitation'));
    assert.equal(requests.length, calls);
  });
});

test('multiple remaining requirements do not all claim the same estimated free capacity', async () => {
  await scenario(async ({ prepared, schedule }) => {
    focus(prepared, { start: 540, end: 660, activities: 4 });
    const candidate = keep(prepared, 'activities');
    hours(candidate, [['2027-01-16', 540, '2027-01-16', 1020]]);
    const result = await schedule();
    assert.equal(result.remainingRequirements.length, 4);
    assert.equal(result.remainingFeasibleRequirements.length, 1);
  });
});

test('missing existing coordinates retain an explicit unknown route instead of inventing one', async () => {
  const context = structuredClone(phase4Context);
  context.existingItems = [existing('before', '09:00', '10:00', { latitude: null, longitude: null })];
  await scenario(async ({ prepared, schedule, routing }) => {
    focus(prepared, { start: 600, end: 720 }); keep(prepared, 'activities');
    const result = await schedule();
    assert.equal(result.acceptedEntries[0].startMinute, 625);
    assert.equal(routing.length, 0);
    assert.equal(result.travelLegs[0].status, 'unknown');
  }, { context });
});

test('final leg warnings omit a failed direct leg superseded by an intervening accepted activity', async () => {
  const restaurantPosition = '16.41012,120.6';
  await scenario(async ({ schedule }) => {
    const result = await schedule();
    assert.equal(result.acceptedEntries.length, 7);
    assert.ok(result.travelLegs.every((leg) => leg.status === 'provider_reported'));
    assert.ok(!result.warnings.some((warning) => warning.code === 'routing_unknown_planning_buffer_used'));
  }, { route: async (url) => decodeURIComponent(url.pathname).includes(`${restaurantPosition}:${restaurantPosition}`) ? Response.json({}, { status: 503 }) : Response.json({ routes: [{ summary: { travelTimeInSeconds: 600 } }] }) });
});

test('execution deadline and placement ceilings return partial results', async () => {
  await scenario(async ({ schedule, expire, routing }) => {
    const result = await schedule({ maxPlacementAttempts: 2 });
    assert.ok(result.acceptedEntries.length <= 2);
    assert.ok(result.remainingRequirements.some((requirement) => requirement.reasons.includes('placement_attempt_ceiling')));
    const count = routing.length; expire();
    const expired = await schedule(); assert.equal(expired.acceptedEntries.length, 0); assert.equal(routing.length, count);
    assert.ok(expired.remainingRequirements.some((requirement) => requirement.reasons.includes('execution_deadline')));
  });
});

test('requires the shared runtime and prevents resetting consumed Phase 4 budgets', async () => {
  await scenario(async ({ context, prepared }) => {
    await assert.rejects(constructSchedule(context, prepared, phase4Config), /Shared candidate runtime/);
    await assert.rejects(constructSchedule(context, prepared, phase4Config, { runtime: createCandidateRuntime() }), /usage must be preserved/);
  });
});

test('deterministic single-day scheduling preserves day numbering and external routing payloads contain only coordinates', async () => {
  const context = structuredClone(phase4Context); context.trip.ends_at = '2027-01-17';
  await scenario(async ({ prepared, schedule, routing }) => {
    const before = structuredClone(prepared);
    const first = await schedule(); const again = await schedule();
    assert.deepEqual(first.acceptedEntries, again.acceptedEntries);
    assert.ok(first.acceptedEntries.every((entry) => entry.dayNumber === 2 && entry.date === '2027-01-16'));
    assert.deepEqual(prepared, before);
    assert.ok(routing.every(({ url, options }) => !options.body && !url.includes('candidate-') && !url.includes('profile-') && !url.includes('Vegan') && !url.includes('Peanuts')));
  }, { context, input: { scope: 'day', selected_day: 2 } });
});
