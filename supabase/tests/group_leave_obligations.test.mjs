import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { PGlite } from '@electric-sql/pglite';

test('leave breakdown is private and matches unsettled debts and receivables', async () => {
  const db = new PGlite();
  try {
    await db.exec(`CREATE ROLE anon; CREATE ROLE authenticated;
      CREATE SCHEMA auth;
      CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS
        $$ SELECT nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;
      CREATE TABLE public.groups(id uuid, archived_at timestamptz);
      CREATE TABLE public.group_members(group_id uuid, user_id uuid, status text, role text);
      CREATE TABLE public.trips(id uuid, group_id uuid, name text);
      CREATE TABLE public.expenses(id uuid, trip_id uuid, currency text, paid_by uuid);
      CREATE TABLE public.expense_shares(expense_id uuid, user_id uuid, is_settled boolean, share_amount numeric);
      INSERT INTO groups VALUES ('00000000-0000-0000-0000-000000000001', NULL);
      INSERT INTO group_members VALUES ('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000002','active','member');
      INSERT INTO trips VALUES ('00000000-0000-0000-0000-000000000003','00000000-0000-0000-0000-000000000001','Island Trip');
      INSERT INTO expenses VALUES
        ('00000000-0000-0000-0000-000000000004','00000000-0000-0000-0000-000000000003','PHP','00000000-0000-0000-0000-000000000005'),
        ('00000000-0000-0000-0000-000000000006','00000000-0000-0000-0000-000000000003','PHP','00000000-0000-0000-0000-000000000002');
      INSERT INTO expense_shares VALUES
        ('00000000-0000-0000-0000-000000000004','00000000-0000-0000-0000-000000000002',false,1250),
        ('00000000-0000-0000-0000-000000000006','00000000-0000-0000-0000-000000000005',false,300),
        ('00000000-0000-0000-0000-000000000006','00000000-0000-0000-0000-000000000002',false,100);`);
    await db.exec(await readFile(new URL('../migrations/20261209120000_group_leave_obligations.sql', import.meta.url), 'utf8'));
    const call = () => db.query("SELECT * FROM public.anotara_group_leave_obligations('00000000-0000-0000-0000-000000000001')");
    await db.exec("SELECT set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',false)");
    const { rows } = await call();
    assert.deepEqual(rows.map(r => [r.direction, Number(r.amount), Number(r.expense_count)]), [['owed',1250,1],['receivable',300,1]]);
    await db.exec("SELECT set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000005',false)");
    await assert.rejects(call, /Active group member required/);
  } finally { await db.close(); }
});
