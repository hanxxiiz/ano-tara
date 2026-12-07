import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createCandidateRuntime, phase4Limits } from './candidate-runtime.mjs';

async function withFetch(fetch, work) {
  const original = globalThis.fetch;
  globalThis.fetch = fetch;
  try { await work(); } finally { globalThis.fetch = original; }
}

test('identical request promises are reused and only one request is charged', async () => {
  let calls = 0;
  await withFetch(async () => { calls++; return Response.json({ ok: true }); }, async () => {
    const runtime = createCandidateRuntime({ tavilyActivity: 1, minProviderIntervalMs: 0 });
    const responses = await Promise.all(Array.from({ length: 5 }, () => runtime.request('tavilyActivity', 'same', 'https://api.tavily.com/search')));
    assert.equal(calls, 1);
    assert.equal(runtime.usage.tavilyActivity, 1);
    assert.ok(responses.every((response) => response.data.ok));
  });
});

test('concurrent distinct requests cannot exceed a bucket ceiling, including after pacing waits', async () => {
  let calls = 0;
  await withFetch(async () => { calls++; return Response.json({ ok: true }); }, async () => {
    const runtime = createCandidateRuntime({ tomtomIdentity: 1, minProviderIntervalMs: 2 });
    await Promise.all(Array.from({ length: 5 }, (_, i) => runtime.request('tomtomIdentity', `match-${i}`, 'https://api.tomtom.com/search')));
    assert.equal(calls, 1);
    assert.equal(runtime.usage.tomtomIdentity, 1);
    assert.ok(runtime.limitations.some((item) => item.code === 'request_ceiling'));
  });
});

test('global concurrency is bounded across providers', async () => {
  let active = 0, maximum = 0;
  await withFetch(async () => {
    active++; maximum = Math.max(maximum, active);
    await new Promise((resolve) => setTimeout(resolve, 2));
    active--; return Response.json({ ok: true });
  }, async () => {
    const runtime = createCandidateRuntime({ concurrency: 2, minProviderIntervalMs: 0 });
    await Promise.all(['tavilyActivity', 'tomtomActivity', 'tavilyRestaurant', 'tomtomRestaurant'].map((bucket) => runtime.request(bucket, bucket, 'https://example.test')));
    assert.equal(maximum, 2);
  });
});

test('429 stops that provider without consuming the other provider budget', async () => {
  let calls = 0;
  await withFetch(async () => { calls++; return calls === 1 ? Response.json({}, { status: 429 }) : Response.json({ ok: true }); }, async () => {
    const runtime = createCandidateRuntime({ minProviderIntervalMs: 0 });
    await runtime.request('tavilyActivity', 'first', 'https://example.test');
    await runtime.request('tavilyRestaurant', 'second', 'https://example.test');
    const other = await runtime.request('tomtomActivity', 'third', 'https://example.test');
    assert.equal(calls, 2);
    assert.equal(other.data.ok, true);
    assert.equal(runtime.usage.tavilyRestaurant, 0);
    assert.ok(runtime.limitations.some((item) => item.code === 'rate_limited'));
  });
});

test('configured transient retries consume request ceilings and remain bounded', async () => {
  let calls = 0;
  await withFetch(async () => { calls++; return calls === 1 ? Response.json({}, { status: 503 }) : Response.json({ ok: true }); }, async () => {
    const runtime = createCandidateRuntime({ tavilyActivity: 2, retries: 1, minProviderIntervalMs: 0 });
    assert.equal((await runtime.request('tavilyActivity', 'retry', 'https://example.test')).data.ok, true);
    assert.equal(calls, 2);
    assert.equal(runtime.usage.tavilyActivity, 2);
  });
});

test('provider timeout aborts requests and returns a structured limitation', async () => {
  let aborted = false;
  await withFetch((_url, options) => new Promise(() => { options.signal.addEventListener('abort', () => { aborted = true; }); }), async () => {
    const runtime = createCandidateRuntime({ timeoutMs: 5, minProviderIntervalMs: 0 });
    const result = await runtime.request('tomtomIdentity', 'hang', 'https://example.test');
    assert.equal(result.error, true);
    assert.equal(aborted, true);
    assert.ok(runtime.limitations.some((item) => item.code === 'provider_timeout'));
  });
});

test('execution deadline preserves response margin and starts no further requests', async () => {
  let now = 1000, calls = 0;
  await withFetch(async () => { calls++; return Response.json({}); }, async () => {
    const runtime = createCandidateRuntime({ deadlineMs: 10, reserveMs: 2, minProviderIntervalMs: 0 }, { now: () => now });
    now = 1009;
    assert.equal(await runtime.request('groq', 'late', 'https://example.test'), null);
    assert.equal(calls, 0);
    assert.ok(runtime.limitations.some((item) => item.code === 'execution_deadline'));
  });
});

test('large or malformed provider responses fail safely without retaining response details', async () => {
  for (const body of ['x'.repeat(500), '{bad json']) await withFetch(async () => new Response(body), async () => {
    const runtime = createCandidateRuntime({ maxResponseBytes: 100, minProviderIntervalMs: 0 });
    const response = await runtime.request('tomtomIdentity', body, 'https://example.test');
    assert.equal(response.error, true);
    assert.ok(!JSON.stringify(runtime.limitations).includes(body));
  });
});

test('configuration rejects unsafe limits and distinguishes zero request allocation', () => {
  assert.equal(phase4Limits({ tavilyActivity: 0 }).tavilyActivity, 0);
  for (const overrides of [{ unknown: 1 }, { concurrency: 0 }, { concurrency: 5 }, { retries: 2 }, { timeoutMs: 0 }, { resultsPerSearch: 101 }, { deadlineMs: 150000 }, { maxCandidates: 1000 }]) assert.throws(() => phase4Limits(overrides), /Phase 4 limit/);
});
