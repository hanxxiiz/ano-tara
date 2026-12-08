import { before, after, beforeEach, test } from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { PGlite } from '@electric-sql/pglite';
const db = new PGlite();
const root = new URL('../', import.meta.url);
const uid = '00000000-0000-0000-0000-000000000001';
const other = '00000000-0000-0000-0000-000000000002';
const requestId = 'pr-00000000-0000-0000-0000-000000000001';
const call = async (fn, args = []) => (await db.query(`SELECT public.${fn}(${args.map((_, i) => `$${i + 1}`).join(',')}) AS value`, args)).rows[0].value;
const user = async (id = uid) => { await db.exec('RESET ROLE'); await db.query("SELECT set_config('request.jwt.claim.sub',$1,false)", [id]); await db.exec('SET ROLE authenticated'); };
const record = async (p, status = 'SUCCEEDED', amount = p.amount, id = requestId) => {
  await db.exec('RESET ROLE; SET ROLE service_role');
  return call('anotara_record_xendit', [p.reference, id, amount, 'PHP', status, 'dynamic-qr', p.expires_at]);
};
before(async () => {
  await db.exec(`CREATE ROLE anon; CREATE ROLE authenticated; CREATE ROLE service_role;
    CREATE SCHEMA auth; CREATE TABLE auth.users(id uuid PRIMARY KEY);
    CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS $$ SELECT nullif(current_setting('request.jwt.claim.sub',true),'')::uuid $$;
    GRANT USAGE ON SCHEMA auth TO authenticated; GRANT EXECUTE ON FUNCTION auth.uid() TO authenticated;
    CREATE TABLE public.groups(id uuid PRIMARY KEY DEFAULT gen_random_uuid(), created_by uuid, archived_at timestamptz);`);
  const baseline = await readFile(new URL('documentation/anotara_v1_actual_pre_v2_schema.sql', root), 'utf8');
  for (const table of ['subscription_plans', 'subscriptions']) {
    await db.exec(baseline.match(new RegExp(`CREATE TABLE IF NOT EXISTS "public"\\."${table}" \\([\\s\\S]*?\\n\\);`))[0]);
    await db.exec(`ALTER TABLE public.${table} ADD PRIMARY KEY(id)`);
  }
  await db.exec('ALTER TABLE public.subscriptions ADD UNIQUE(user_id)');
  await db.exec("INSERT INTO public.subscription_plans(id,name,monthly_price,trip_pass_price) VALUES ('free','Free',0,NULL),('plus','Plus',199,NULL),('trip_pass','Trip Pass',NULL,99)");
  const quota = await readFile(new URL('migrations/20261127091612_subscription_quota_enforcement.sql', root), 'utf8');
  await db.exec(quota.match(/CREATE OR REPLACE FUNCTION public\.anotara_entitlements_for\([\s\S]*?\$fn\$;/)[0]);
  for (const migration of ['20261207120000_qrph_payments.sql','20261208000000_xendit_test_payments.sql']) await db.exec(await readFile(new URL(`migrations/${migration}`, root), 'utf8'));
});
beforeEach(async () => {
  await db.exec(`RESET ROLE; TRUNCATE public.payments,public.subscriptions,public.groups,auth.users CASCADE;
    INSERT INTO auth.users VALUES ('${uid}'),('${other}'); INSERT INTO public.groups(created_by) VALUES ('${uid}')`);
  await user();
});
after(() => db.close());
test('backend pricing, organizer checks, pending retry reuses transaction', async () => {
  const p = await call('anotara_create_payment', ['plus']);
  assert.equal(p.amount,199); assert.equal(p.create_required,true);
  const retry = await call('anotara_create_payment',['plus']);
  assert.equal(retry.reference,p.reference); assert.equal(retry.create_required,false);
  await assert.rejects(call('anotara_create_payment',['trip_pass']), /pending payment/);
  await user(other); await assert.rejects(call('anotara_create_payment',['plus']), /organizers/);
  await assert.rejects(call('anotara_get_payment_status',[p.payment_id]), /not found/);
});
test('verified success activates once even on duplicate or reordered events', async () => {
  const p = await call('anotara_create_payment',['plus']);
  const paid = await record(p);
  assert.equal(paid.status,'paid');
  const duplicate = await record(p);
  assert.equal(duplicate.plan_period_end,paid.plan_period_end);
  await db.exec('RESET ROLE');
  assert.equal((await db.query("SELECT current_period_end = current_period_start + interval '1 month' AS correct FROM subscriptions")).rows[0].correct,true);
  assert.equal((await record(p,'FAILED')).status,'paid');
  await user(); await assert.rejects(call('anotara_create_payment',['plus']), /active until/);
});
test('mismatched amount or request identity cannot activate', async () => {
  const p = await call('anotara_create_payment',['trip_pass']); assert.equal(p.amount,99);
  await assert.rejects(record(p,'SUCCEEDED',1), /mismatch/);
  await record(p,'REQUIRES_ACTION');
  await assert.rejects(record(p,'SUCCEEDED',99,'pr-00000000-0000-0000-0000-000000000002'), /mismatch/);
  await db.exec('RESET ROLE'); assert.equal((await db.query('SELECT count(*) FROM subscriptions')).rows[0].count,0);
});
test('expiry and failure do not activate; delayed confirmed capture can activate', async () => {
  const p = await call('anotara_create_payment',['trip_pass']);
  assert.equal((await record(p,'EXPIRED')).status,'expired');
  await db.exec('RESET ROLE');
  assert.equal((await db.query('SELECT count(*) FROM subscriptions')).rows[0].count,0);
  const paid = await record(p); assert.equal(paid.status,'paid');
  await db.exec('RESET ROLE');
  const s = (await db.query('SELECT extract(epoch from current_period_end-current_period_start) AS seconds FROM subscriptions')).rows[0];
  assert.equal(Number(s.seconds),30*86400);
});
test('failed requests allow a fresh unique transaction; failure never activates', async () => {
  const first = await call('anotara_create_payment',['plus']);
  assert.equal((await record(first,'FAILED')).status,'failed');
  await db.exec('RESET ROLE');
  assert.equal((await db.query('SELECT count(*) FROM subscriptions')).rows[0].count,0);
  await user(); const next = await call('anotara_create_payment',['plus']);
  assert.notEqual(next.reference,first.reference);
});
test('local expiry clock cannot expire a provider request', async () => {
  const p = await call('anotara_create_payment',['plus']);
  await db.exec('RESET ROLE');
  await db.query("UPDATE payments SET expires_at=now()-interval '1 hour' WHERE id=$1",[p.payment_id]);
  await user(); assert.equal((await call('anotara_get_payment_status',[p.payment_id])).status,'pending');
  assert.equal((await record(p)).status,'paid');
});
test('late older capture preserves newer subscription', async () => {
  const old = await call('anotara_create_payment',['trip_pass']);
  await record(old,'EXPIRED');
  await db.exec('RESET ROLE');
  await db.query("UPDATE payments SET created_at=now()-interval '1 hour' WHERE id=$1",[old.payment_id]);
  await user(); const next = await call('anotara_create_payment',['plus']);
  const paid = await record(next,'SUCCEEDED',199,'pr-00000000-0000-0000-0000-000000000002');
  await record(old);
  await db.exec('RESET ROLE');
  const s=(await db.query('SELECT plan_id,current_period_end FROM subscriptions')).rows[0];
  assert.equal(s.plan_id,'plus'); assert.equal(new Date(s.current_period_end).toISOString(),new Date(paid.plan_period_end).toISOString());
});
test('clients cannot settle, simulate locally, record provider data or change prices', async () => {
  await assert.rejects(call('anotara_settle_payment',['ref',true]), /permission denied/);
  await assert.rejects(call('anotara_simulate_payment',[uid,'paid']), /permission denied/);
  await assert.rejects(call('anotara_record_xendit',['ref',requestId,199,'PHP','SUCCEEDED']), /permission denied/);
  await assert.rejects(db.exec('UPDATE payments SET amount=1'), /permission denied/);
});
