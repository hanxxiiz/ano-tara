import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createCandidateRuntime } from './candidate-runtime.mjs';
import { prepareRankedCandidates } from './candidate-workflow.mjs';
import { constructSchedule } from './scheduling.mjs';
import { replaceCandidates } from './replacement.mjs';
import { phase4Context, phase4Config, mockCandidateFetch, poi } from './fixtures/candidate-discovery.mjs';

function closed(candidate) {
  const claim = candidate.evidence.find((item) => item.claim === 'reported_opening_hours');
  Object.assign(claim, { status: 'confirmed', basis: 'provider', retrievedAt: '2027-01-15T00:00:00+08:00', details: {
    mode: 'nextSevenDays', timeZone: 'Asia/Manila', ranges: [{ start: { date: '2027-01-18', hour: 9, minute: 0 }, end: { date: '2027-01-18', hour: 17, minute: 0 } }],
  } });
}

function focus(prepared, count = 1, { start = 540, end = 960 } = {}) {
  for (const day of prepared.dayPlans) {
    day.boundaries = { start, end, source: 'test_boundaries' };
    day.availableIntervals = [{ start, end }];
    day.activityTarget.remainingCount = count;
    day.activityTarget.adjustedTarget = count;
    day.capacity.estimatedRestMinutes = 0;
    day.meals.forEach((meal) => { meal.status = 'not_applicable'; });
  }
}

async function scenario(work, { context = structuredClone(phase4Context), limits = {}, newPlacesClosed = false, research = false } = {}) {
  const requests = [], routes = [], original = globalThis.fetch;
  let clock = Date.parse('2027-01-15T00:00:00+08:00'), fail = null;
  const runtime = createCandidateRuntime({ minProviderIntervalMs: 0, tavilyActivity: 6, tavilyRestaurant: 6, tomtomActivity: 9, tomtomRestaurant: 6, groq: 3, ...limits }, { now: () => clock });
  const config = { ...phase4Config, ...(!research ? { tavilyKey: undefined } : {}) };
  const base = mockCandidateFetch(requests);
  globalThis.fetch = async (url, options) => {
    const parsed = new URL(url);
    if (parsed.pathname.includes('/routing/')) { routes.push(String(url)); return Response.json({ routes: [{ summary: { travelTimeInSeconds: 600 } }] }); }
    if (fail && parsed.hostname !== 'api.groq.com') { requests.push({ url: String(url), failed: true }); return Response.json({}, { status: fail }); }
    if (parsed.hostname === 'api.tomtom.com' && Number(parsed.searchParams.get('ofs')) > 0) {
      requests.push({ url: String(url) });
      const page = Number(parsed.searchParams.get('ofs')) / runtime.limits.resultsPerSearch;
      const restaurant = parsed.searchParams.has('categorySet');
      const rows = Array.from({ length: 4 }, (_, i) => {
        const row = poi(`extra-${restaurant ? 'r' : 'a'}-${page}-${i}`, `Additional ${restaurant ? 'Restaurant' : 'Museum'} ${page} ${i}`, restaurant ? 'RESTAURANT' : 'MUSEUM', { position: { lat: 16.42 + i / 1000, lon: 120.61 } });
        if (newPlacesClosed) {
          row.poi.openingHours = { mode: 'nextSevenDays', timeRanges: [{ startTime: { date: '2027-01-18', hour: 9, minute: 0 }, endTime: { date: '2027-01-18', hour: 17, minute: 0 } }] };
          row.poi.timeZone = { ianaId: 'Asia/Manila' };
        }
        return row;
      });
      return Response.json({ results: rows });
    }
    if (parsed.hostname === 'api.tavily.com') {
      requests.push({ url: String(url), body: JSON.parse(options.body) });
      return Response.json({ results: research ? [{ title: 'Venue guide', url: 'https://example.test/shared', content: 'Additional Museum 1 0 and Additional Museum 1 1 are listed in Baguio.' }] : [] });
    }
    return await base(url, options);
  };
  try {
    const prepared = await prepareRankedCandidates(context, {}, config, { runtime });
    await work({ context, prepared, runtime, config, requests, routes,
      initial: () => constructSchedule(context, prepared, config, { runtime }),
      replace: (schedule, options = {}, updated = prepared) => replaceCandidates(context, updated, schedule, config, { runtime, ...options }),
      failProviders: (status) => { fail = status; }, expire: () => { clock += 100000; },
    });
  } finally { globalThis.fetch = original; }
}

test('unused ranked alternatives fill a gap first and preserve already accepted entries and inputs', async () => {
  await scenario(async ({ prepared, initial, replace, requests, context }) => {
    focus(prepared, 2);
    const rows = prepared.rankings.activities;
    prepared.rankings.activities = rows.slice(0, 2);
    prepared.rankings.alternatives.activities = [];
    closed(prepared.pool.find((candidate) => candidate.id === rows[1].candidateId));
    const original = await initial(); assert.equal(original.acceptedEntries.length, 1);
    prepared.rankings.alternatives.activities = [rows[2].candidateId];
    const before = structuredClone({ context, prepared, original }), calls = requests.length;
    const result = await replace(original);
    assert.equal(result.acceptedEntries.length, 2);
    assert.deepEqual(result.acceptedEntries.find((entry) => entry.id === original.acceptedEntries[0].id), original.acceptedEntries[0]);
    assert.equal(result.replacement.roundsUsed, 0);
    assert.equal(requests.length, calls);
    assert.ok(result.replacement.cachedFailuresSkipped > 0);
    assert.deepEqual({ context, prepared, original }, before);
  });
});

test('exhausted unchanged alternatives are cached instead of retried repeatedly', async () => {
  await scenario(async ({ prepared, initial, replace, runtime }) => {
    focus(prepared);
    prepared.pool.filter((candidate) => candidate.kind === 'attraction').forEach(closed);
    const original = await initial();
    const first = await replace(original, { maxAdditionalRounds: 0 });
    const ledgerSize = runtime.schedulingFailures.size;
    const second = await replace(first, { maxAdditionalRounds: 0 });
    assert.equal(second.replacement.roundsUsed, 0);
    assert.ok(second.replacement.cachedFailuresSkipped > 0);
    assert.equal(runtime.schedulingFailures.size, ledgerSize);
    assert.equal(second.rejectedCandidates.length, first.rejectedCandidates.length);
    assert.equal(second.acceptedEntries.length, 0);
    assert.equal(second.replacement.stopReason, 'additional_discovery_disabled');
  });
});

test('changed opening-hour conditions permit a previously rejected candidate to be checked again', async () => {
  await scenario(async ({ prepared, initial, replace }) => {
    focus(prepared); prepared.pool.filter((candidate) => candidate.kind === 'attraction').forEach(closed);
    const original = await initial();
    const candidate = prepared.pool.find((item) => item.id === prepared.rankings.activities[0].candidateId);
    const range = candidate.evidence.find((claim) => claim.claim === 'reported_opening_hours').details.ranges[0];
    range.start.date = range.end.date = '2027-01-15';
    const result = await replace(original, { maxAdditionalRounds: 0 });
    assert.equal(result.acceptedEntries.length, 1);
    assert.equal(result.acceptedEntries[0].candidateId, candidate.id);
    assert.equal(result.replacement.roundsUsed, 0);
  });
});

test('targeted additional discovery ranks and validates a fresh candidate after exhausting the existing pool', async () => {
  await scenario(async ({ prepared, initial, replace, requests, runtime }) => {
    focus(prepared);
    prepared.pool.filter((candidate) => candidate.kind === 'attraction').forEach(closed);
    const original = await initial(); assert.equal(original.remainingFeasibleRequirements.length, 1);
    const result = await replace(original);
    assert.equal(result.acceptedEntries.length, 1);
    assert.equal(result.replacement.roundsUsed, 1);
    assert.equal(result.replacement.stopReason, 'fulfilled');
    assert.ok(result.acceptedEntries[0].candidateId.startsWith('replacement-1:'));
    assert.equal(result.remainingRequirements.length, 0);
    assert.ok(requests.some(({ url }) => new URL(url).searchParams.get('ofs') === '8'));
    assert.ok(!requests.some(({ url }) => new URL(url).searchParams.get('ofs') === '16'));
    assert.ok(result.usage.groq <= runtime.limits.groq);
    assert.equal(new Set(result.pool.map((candidate) => candidate.id)).size, result.pool.length);
  }, { research: true });
});

test('replacement restaurant discovery targets only the unfilled applicable meal', async () => {
  await scenario(async ({ prepared, initial, replace, requests }) => {
    focus(prepared, 0);
    prepared.dayPlans[0].meals.find((meal) => meal.type === 'lunch').status = 'planned';
    prepared.pool.filter((candidate) => candidate.kind === 'restaurant').forEach(closed);
    const original = await initial();
    const offset = requests.length;
    const result = await replace(original);
    assert.equal(result.acceptedEntries.length, 1);
    assert.equal(result.acceptedEntries[0].mealType, 'lunch');
    const queries = requests.slice(offset).filter((request) => request.body?.query).map((request) => request.body.query);
    assert.ok(queries.some((query) => query.includes('restaurants lunch')));
    assert.ok(queries.every((query) => !query.includes('breakfast') && !query.includes('dinner')));
    assert.ok(result.acceptedEntries[0].warnings.some((warning) => warning.code === 'allergen_handling_requires_direct_confirmation'));
  }, { research: true });
});

test('no estimated feasible capacity means no additional discovery', async () => {
  await scenario(async ({ prepared, initial, replace, requests }) => {
    focus(prepared, 1, { start: 540, end: 570 });
    const original = await initial(); assert.equal(original.remainingFeasibleRequirements.length, 0);
    const count = requests.length, result = await replace(original);
    assert.equal(requests.length, count);
    assert.equal(result.replacement.roundsUsed, 0);
    assert.equal(result.replacement.stopReason, 'no_estimated_feasible_capacity');
  });
});

test('hitting the scheduling attempt ceiling is not treated as exhaustion of existing alternatives', async () => {
  await scenario(async ({ prepared, initial, replace, requests }) => {
    focus(prepared, 4);
    const bad = prepared.rankings.activities[0].candidateId;
    prepared.pool.filter((candidate) => candidate.kind === 'attraction' && candidate.id !== bad).forEach(closed);
    const original = await initial();
    // Restore unused alternatives; one placement is permitted in this resume.
    prepared.pool.filter((candidate) => candidate.kind === 'attraction' && candidate.id !== bad).forEach((candidate) => {
      candidate.evidence.find((claim) => claim.claim === 'reported_opening_hours').status = 'unknown';
    });
    const count = requests.length;
    const result = await replace(original, { schedulingOptions: { maxPlacementAttempts: 1 } });
    assert.equal(result.replacement.roundsUsed, 0);
    assert.equal(result.replacement.stopReason, 'scheduling_attempt_ceiling');
    assert.equal(requests.length, count);
  });
});

test('feasibility estimates never override known closure or routing constraints for new candidates', async () => {
  await scenario(async ({ prepared, initial, replace }) => {
    focus(prepared);
    prepared.pool.filter((candidate) => candidate.kind === 'attraction').forEach(closed);
    const original = await initial(); assert.equal(original.remainingFeasibleRequirements.length, 1);
    const result = await replace(original);
    assert.equal(result.acceptedEntries.length, 0);
    assert.equal(result.replacement.roundsUsed, 2);
    assert.ok(result.rejectedCandidates.some((record) => record.candidateId.startsWith('replacement-') && record.reasons.includes('outside_reported_opening_hours_or_no_capacity')));
    assert.ok(result.remainingRequirements[0].reasons.includes('replacement:request_wide_round_limit'));
  }, { newPlacesClosed: true });
});

test('two discovery rounds apply to the entire multi-day request and cannot be reset by another call', async () => {
  const context = structuredClone(phase4Context); context.trip.ends_at = '2027-01-17';
  await scenario(async ({ prepared, initial, replace, requests }) => {
    focus(prepared);
    prepared.pool.filter((candidate) => candidate.kind === 'attraction').forEach(closed);
    const result = await replace(await initial());
    assert.equal(result.replacement.roundsUsed, 2);
    assert.equal(result.replacement.roundsThisCall, 2);
    assert.equal(result.remainingRequirements.length, 3);
    const count = requests.length;
    const updated = { ...prepared, pool: result.pool, rankings: result.rankings, usage: result.usage };
    const again = await replace(result, {}, updated);
    assert.equal(again.replacement.roundsUsed, 2);
    assert.equal(again.replacement.roundsThisCall, 0);
    assert.equal(requests.length, count);
    assert.ok(!requests.some(({ url }) => new URL(url).searchParams.get('ofs') === '24'));
  }, { context, newPlacesClosed: true });
});

test('provider failures return partial results and preserve all previously accepted recommendations', async () => {
  await scenario(async ({ prepared, initial, replace, failProviders }) => {
    focus(prepared, 2);
    const first = prepared.rankings.activities[0].candidateId;
    prepared.pool.filter((candidate) => candidate.kind === 'attraction' && candidate.id !== first).forEach(closed);
    const original = await initial(); assert.equal(original.acceptedEntries.length, 1);
    failProviders(503);
    const result = await replace(original);
    assert.deepEqual(result.acceptedEntries, original.acceptedEntries);
    assert.equal(result.replacement.roundsUsed, 2);
    assert.ok(result.limitations.some((item) => item.code === 'provider_failure'));
    assert.ok(result.remainingRequirements.length > 0);
  });
});

test('rate limits stop further discovery rounds rather than resetting provider budgets', async () => {
  await scenario(async ({ prepared, initial, replace, failProviders }) => {
    focus(prepared); prepared.pool.filter((candidate) => candidate.kind === 'attraction').forEach(closed);
    const original = await initial(); failProviders(429);
    const result = await replace(original);
    assert.equal(result.replacement.roundsUsed, 1);
    assert.equal(result.replacement.stopReason, 'provider_discovery_budget_unavailable');
    assert.ok(result.limitations.some((item) => item.code === 'rate_limited'));
  });
});

test('exhausted discovery ceilings and expired deadlines perform no additional research', async () => {
  await scenario(async ({ prepared, initial, replace, requests, expire }) => {
    focus(prepared); prepared.pool.filter((candidate) => candidate.kind === 'attraction').forEach(closed);
    const original = await initial(), count = requests.length;
    let result = await replace(original);
    assert.equal(result.replacement.roundsUsed, 0);
    assert.equal(result.replacement.stopReason, 'provider_discovery_budget_unavailable');
    expire(); result = await replace(original);
    assert.equal(result.replacement.roundsUsed, 0);
    assert.equal(result.replacement.stopReason, 'execution_deadline');
    assert.equal(requests.length, count);
  }, { limits: { tomtomActivity: 3, tomtomIdentity: 0 } });
});

test('shared routing ceilings remain cumulative through replacement and cached route results are reused', async () => {
  await scenario(async ({ prepared, initial, replace, runtime, routes }) => {
    const first = prepared.rankings.activities[0].candidateId;
    prepared.pool.filter((candidate) => candidate.kind === 'attraction' && candidate.id !== first).forEach(closed);
    const original = await initial(); assert.ok(original.remainingRequirements.length > 0);
    const result = await replace(original);
    assert.ok(result.usage.tomtomRouting <= 1);
    assert.equal(result.usage.tomtomRouting, routes.length);
    assert.equal(runtime.limits.tomtomRouting, 1);
    assert.ok(result.warnings.some((warning) => warning.code === 'routing_unknown_planning_buffer_used'));
    for (const entry of original.acceptedEntries) {
      const retained = result.acceptedEntries.find((item) => item.id === entry.id);
      assert.equal(retained.starts_at, entry.starts_at); assert.equal(retained.ends_at, entry.ends_at);
    }
  }, { limits: { tomtomRouting: 1 } });
});

test('pool bounds retire unused candidates while retaining accepted candidates and stable references', async () => {
  await scenario(async ({ prepared, initial, replace, runtime }) => {
    focus(prepared, 2);
    const original = await initial(); assert.equal(original.acceptedEntries.length, 1);
    const result = await replace(original);
    assert.equal(result.acceptedEntries.length, 2);
    assert.ok(result.pool.length <= runtime.limits.maxCandidates);
    assert.deepEqual(result.acceptedEntries.find((entry) => entry.id === original.acceptedEntries[0].id), original.acceptedEntries[0]);
    assert.ok(result.acceptedEntries.every((entry) => result.pool.some((candidate) => candidate.id === entry.candidateId)));
  }, { limits: { maxCandidates: 2 } });
});

test('additional source IDs are namespaced once and all evidence references remain valid', async () => {
  await scenario(async ({ prepared, initial, replace }) => {
    focus(prepared); prepared.pool.filter((candidate) => candidate.kind === 'attraction').forEach(closed);
    const result = await replace(await initial());
    for (const candidate of result.pool) {
      assert.ok(candidate.sources.every((source) => !source.id.includes('replacement-1:replacement-1:')));
      for (const claim of candidate.evidence) assert.ok(claim.sourceIds.every((id) => candidate.sources.some((source) => source.id === id)));
    }
  }, { research: true, limits: { tomtomIdentity: 0 } });
});

test('rejects invalid round limits and requires the original cumulative runtime even for a complete schedule', async () => {
  await scenario(async ({ context, prepared, initial, config, replace }) => {
    const original = await initial();
    await assert.rejects(replace(original, { maxAdditionalRounds: 3 }), /between zero and two/);
    await assert.rejects(replaceCandidates(context, prepared, original, config, { runtime: createCandidateRuntime() }), /preserve request-wide runtime usage/);
  });
});
