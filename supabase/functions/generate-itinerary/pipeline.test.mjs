import { test } from 'node:test';
import assert from 'node:assert/strict';

import { findPlace, groq, matchPlace } from './providers.mjs';

test('rejects wrong or remote TomTom matches', () => {
  const row = { id: '1', poi: { name: 'Magellan Cross' }, position: { lat: 10.3, lon: 123.9 }, address: { freeformAddress: 'Cebu City' } };
  assert.equal(matchPlace('Magellan Cross', 'Cebu City', row, { lat: 10.3, lon: 123.9 }), true);
  assert.equal(matchPlace('Different Place', 'Cebu City', row, { lat: 10.3, lon: 123.9 }), false);
  assert.equal(matchPlace('Magellan Cross', 'Cebu City', row, { lat: 14.6, lon: 121 }), false);
});

test('matches a city without requiring the full trip address when coordinates are absent', () => {
  const place = { id: 'p1', poi: { name: 'Burnham Park' }, position: { lat: 16.41, lon: 120.6 }, address: { municipality: 'Baguio', freeformAddress: 'Jose Abad Santos Drive, Baguio, Benguet' } };
  assert.equal(matchPlace('Burnham Park', 'Baguio City, Benguet, Philippines', place, null), true);
  assert.equal(matchPlace('Burnham Park', 'Baguio City, Benguet, Philippines', { ...place, address: { freeformAddress: 'Manila, Philippines' } }, null), false);
  assert.equal(matchPlace('Other Park', 'Baguio City, Benguet, Philippines', place, null), false);
});

test('deduplicates TomTom results and prefers a unique exact name', async () => {
  const original = globalThis.fetch;
  const base = { position: { lat: 16.41, lon: 120.6 }, address: { municipality: 'Baguio' } };
  const exact = { ...base, id: 'one', poi: { name: 'Burnham Park' } };
  globalThis.fetch = async () => Response.json({ results: [exact, exact, { ...base, id: 'two', poi: { name: 'Burnham Park Hotel' } }] });
  try {
    assert.equal((await findPlace({ tomtomKey: 'x' }, 'Burnham Park', 'Baguio City, Benguet, Philippines', null)).id, 'one');
  } finally { globalThis.fetch = original; }
});

test('uses a single fallback request for a rate-limited model', async () => {
  const original = globalThis.fetch;
  const models = [];
  globalThis.fetch = async (_url, options) => {
    models.push(JSON.parse(options.body).model);
    if (models.length === 1) return new Response('', { status: 429 });
    return Response.json({ choices: [{ message: { content: '{"queries":[]}' } }] });
  };
  try {
    await groq({ groqKey: 'x', fallbackModel: 'fallback' }, 'json', {}, 20, 'primary');
    assert.deepEqual(models, ['primary', 'fallback']);
  } finally { globalThis.fetch = original; }
});

test('uses fallback when Groq rejects model output as invalid JSON', async () => {
  const original = globalThis.fetch;
  const models = [];
  globalThis.fetch = async (_url, options) => {
    models.push(JSON.parse(options.body).model);
    if (models.length === 1) return Response.json({ error: { code: 'json_validate_failed' } }, { status: 400 });
    return Response.json({ choices: [{ message: { content: '{"queries":[]}' } }] });
  };
  try {
    assert.deepEqual(await groq({ groqKey: 'x', fallbackModel: 'fallback' }, 'json', {}, 20, 'primary', 'search_queries'), { queries: [] });
    assert.deepEqual(models, ['primary', 'fallback']);
  } finally { globalThis.fetch = original; }
});

test('does not retry other Groq bad requests', async () => {
  const original = globalThis.fetch;
  let calls = 0;
  globalThis.fetch = async () => { calls++; return Response.json({ error: { code: 'invalid_request_error' } }, { status: 400 }); };
  try {
    await assert.rejects(groq({ groqKey: 'x', fallbackModel: 'fallback' }, 'json', {}, 20, 'primary'), /400/);
    assert.equal(calls, 1);
  } finally { globalThis.fetch = original; }
});

