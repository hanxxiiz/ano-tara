import { before, after, beforeEach, test } from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { PGlite } from '@electric-sql/pglite';

const db = new PGlite();
const root = new URL('../', import.meta.url);
const member = '00000000-0000-0000-0000-000000000001';
const empty = '00000000-0000-0000-0000-000000000002';
let migratedBudget;
let migratedUnknown;
const snapshot = async (id = member) => (await db.query(
  'SELECT budget_min::float8, budget_max::float8, budget_preference::float8, notes FROM public.member_preferences WHERE user_id=$1', [id],
)).rows[0];

before(async () => {
  const baseline = await readFile(new URL('documentation/anotara_v1_actual_pre_v2_schema.sql', root), 'utf8');
  const ddl = baseline.match(/CREATE TABLE IF NOT EXISTS "public"\."member_preferences" \([\s\S]*?\n\);/)[0];
  await db.exec(ddl);
  await db.exec('ALTER TABLE public.member_preferences ADD PRIMARY KEY (user_id)');
  await db.query('INSERT INTO public.member_preferences(user_id,budget_preference) VALUES ($1,2000.25),($2,NULL)', [member, empty]);
  await db.exec(await readFile(new URL('migrations/20261206010000_member_budget_range.sql', root), 'utf8'));
  migratedBudget = await snapshot();
  migratedUnknown = await snapshot(empty);
});
after(async () => { await db.close(); });
beforeEach(async () => {
  await db.exec(`DELETE FROM public.member_preferences WHERE user_id NOT IN ('${member}','${empty}')`);
  await db.query('UPDATE public.member_preferences SET budget_min=2000.25,budget_max=2000.25,notes=NULL WHERE user_id=$1', [member]);
});

test('migration preserves existing budgets and unknown values', async () => {
  assert.deepEqual(migratedBudget, { budget_min: 2000.25, budget_max: 2000.25, budget_preference: 2000.25, notes: null });
  assert.deepEqual(migratedUnknown, { budget_min: null, budget_max: null, budget_preference: null, notes: null });
});

test('range inserts, updates and Supabase-style upserts synchronize the legacy maximum', async () => {
  await db.query(`INSERT INTO public.member_preferences(user_id,budget_min,budget_max) VALUES ($1,500.50,10000.75)
    ON CONFLICT(user_id) DO UPDATE SET budget_min=excluded.budget_min,budget_max=excluded.budget_max`, [member]);
  assert.deepEqual(await snapshot(), { budget_min: 500.5, budget_max: 10000.75, budget_preference: 10000.75, notes: null });
  await db.query('UPDATE public.member_preferences SET notes=$1 WHERE user_id=$2', ['Changed', member]);
  assert.equal((await snapshot()).budget_min, 500.5);
  await db.query(`INSERT INTO public.member_preferences(user_id,budget_min,budget_max) VALUES ($1,0,0)`, ['00000000-0000-0000-0000-000000000003']);
  assert.equal((await snapshot('00000000-0000-0000-0000-000000000003')).budget_preference, 0);
});

test('legacy inserts and updates still save equal-bound ranges', async () => {
  await db.query('INSERT INTO public.member_preferences(user_id,budget_preference) VALUES ($1,5000)', ['00000000-0000-0000-0000-000000000003']);
  assert.equal((await snapshot('00000000-0000-0000-0000-000000000003')).budget_min, 5000);
  await db.query('UPDATE public.member_preferences SET budget_preference=0 WHERE user_id=$1', [member]);
  assert.deepEqual(await snapshot(), { budget_min: 0, budget_max: 0, budget_preference: 0, notes: null });
  await db.query('UPDATE public.member_preferences SET budget_preference=NULL WHERE user_id=$1', [member]);
  assert.equal((await snapshot()).budget_min, null);
  assert.equal((await snapshot()).budget_max, null);
});

test('partial range edits, range clearing and unchanged legacy saves preserve consistency', async () => {
  await db.query('UPDATE public.member_preferences SET budget_min=500 WHERE user_id=$1', [member]);
  await db.query('UPDATE public.member_preferences SET budget_preference=budget_preference,notes=$1 WHERE user_id=$2', ['Changed', member]);
  assert.equal((await snapshot()).budget_min, 500);
  await db.query('UPDATE public.member_preferences SET budget_min=NULL,budget_max=NULL WHERE user_id=$1', [member]);
  assert.equal((await snapshot()).budget_preference, null);
});

test('negative, reversed, partial and NaN bounds fail atomically', async () => {
  for (const [min, max] of [[-1, 2000], [2000, -1], [5000, 2000], [null, 2000], [500, null], ['NaN', 2000], [500, 'NaN']]) {
    await assert.rejects(db.query('UPDATE public.member_preferences SET budget_min=$1,budget_max=$2 WHERE user_id=$3', [min, max, member]), /violates check constraint/);
    assert.equal((await snapshot()).budget_min, 2000.25);
  }
});
