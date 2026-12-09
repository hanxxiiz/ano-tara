import { after, before, test } from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { PGlite } from '@electric-sql/pglite';

const db = new PGlite();
const base = new URL('../', import.meta.url);
const id = n => `00000000-0000-0000-0000-${String(n).padStart(12, '0')}`;
const [actor, second, third, outsider, trip, group] = [1, 2, 3, 4, 5, 6].map(id);
const members = [third, second, actor].map(user_id => ({ user_id }));

before(async () => {
  await db.exec(`
    CREATE ROLE anon;
    CREATE ROLE authenticated;
    CREATE SCHEMA auth;
    CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS
      $$ SELECT nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;
    CREATE TABLE groups (id uuid PRIMARY KEY, archived_at timestamptz);
    CREATE TABLE trips (id uuid PRIMARY KEY, group_id uuid, status text,
      starts_at timestamptz, ends_at timestamptz, timezone_name text);
    CREATE TABLE trip_members (trip_id uuid, user_id uuid, membership_status text);
    CREATE TABLE group_members (group_id uuid, user_id uuid, status text);
    CREATE TABLE profiles (id uuid, first_name text, last_name text, username text);
  `);
  const baseline = await readFile(new URL('documentation/anotara_v1_actual_pre_v2_schema.sql', base), 'utf8');
  for (const table of ['expenses', 'expense_shares', 'settlements']) {
    await db.exec(baseline.match(new RegExp(`CREATE TABLE IF NOT EXISTS "public"\\."${table}" \\([\\s\\S]*?\\n\\);`))[0]);
  }
  await db.exec(`
    ALTER TABLE expenses ADD PRIMARY KEY (id);
    ALTER TABLE expense_shares ADD PRIMARY KEY (expense_id, user_id);
    ALTER TABLE expense_shares ADD FOREIGN KEY (expense_id) REFERENCES expenses(id);
    ALTER TABLE settlements ADD COLUMN expense_id uuid REFERENCES expenses(id);
    ALTER TABLE expenses DROP CONSTRAINT expenses_split_method_check;
  `);
  const previous = await readFile(new URL('migrations/20261123000000_anotara_v2_production.sql', base), 'utf8');
  for (const name of ['is_trip_member', 'anotara_replace_expense_shares']) {
    await db.exec(previous.match(new RegExp(`CREATE OR REPLACE FUNCTION public\\.${name}\\([\\s\\S]*?\\$(?:body|fn)\\$;`))[0]);
  }
  await db.exec(await readFile(new URL('migrations/20261209000000_trip_expenses.sql', base), 'utf8'));
  await db.query('INSERT INTO groups(id) VALUES ($1)', [group]);
  await db.query(`INSERT INTO trips VALUES ($1,$2,'ongoing',
    '2026-12-08 17:00+00','2026-12-10 14:00+00','Asia/Manila')`, [trip, group]);
  for (const user of [actor, second, third]) {
    await db.query("INSERT INTO trip_members VALUES ($1,$2,'active')", [trip, user]);
    await db.query("INSERT INTO group_members VALUES ($1,$2,'active')", [group, user]);
  }
});
after(() => db.close());

async function asUser(user, callback) {
  await db.query("SELECT set_config('request.jwt.claim.sub',$1,false)", [user]);
  await db.exec('SET ROLE authenticated');
  try {
    return await callback();
  } finally {
    await db.exec('RESET ROLE');
  }
}

function create(expenseId, { payer = actor, split = 'equal', shares = members, day = 2, category = 'Food' } = {}) {
  return db.query(
    "SELECT anotara_create_trip_expense($1,'Lunch',10,$2,$3,$4,$5,$6,$7) AS id",
    [trip, payer, split, JSON.stringify(shares), category, day, expenseId],
  );
}

test('equal split rounds by member ID and retries create only one expense', async () => {
  const expense = id(10);
  await asUser(actor, async () => {
    assert.equal((await create(expense)).rows[0].id, expense);
    assert.equal((await create(expense)).rows[0].id, expense);
    const { rows } = await db.query(
      'SELECT user_id,eligible FROM anotara_expense_members($1) ORDER BY user_id', [trip],
    );
    assert.deepEqual(rows, [actor, second, third].map(user_id => ({ user_id, eligible: true })));
  });
  assert.deepEqual((await db.query(
    'SELECT day_number,created_by FROM expenses WHERE id=$1', [expense],
  )).rows, [{ day_number: 2, created_by: actor }]);
  assert.deepEqual((await db.query(
    'SELECT share_amount::text FROM expense_shares WHERE expense_id=$1 ORDER BY user_id', [expense],
  )).rows.map(row => row.share_amount), ['3.34', '3.33', '3.33']);
});

test('rejects invalid splits, payers, categories and days without partial records', async () => {
  const rejected = id(11);
  await asUser(actor, async () => {
    await assert.rejects(create(rejected, { day: 3 }), /Choose a day/);
    await assert.rejects(create(rejected, { category: '' }), /Invalid description, amount or category/);
    await assert.rejects(create(rejected, { payer: outsider }), /active expense payer/);
    await assert.rejects(create(rejected, { shares: [{ user_id: outsider }] }), /active trip\/group member/);
    await assert.rejects(create(rejected, {
      split: 'custom', shares: [{ user_id: second, amount: 9.99 }],
    }), /total the expense/);
  });
  assert.equal((await db.query('SELECT id FROM expenses WHERE id=$1', [rejected])).rows.length, 0);
  assert.equal((await db.query('SELECT user_id FROM expense_shares WHERE expense_id=$1', [rejected])).rows.length, 0);
});

test('saves unassigned custom expenses, allows payer changes, and persists repayment', async () => {
  const expense = id(12);
  const shares = [{ user_id: second, amount: 0.01 }, { user_id: third, amount: 9.99 }];
  await asUser(actor, async () => {
    await create(expense, { split: 'custom', shares, day: null });
    await db.query("SELECT anotara_edit_trip_expense($1,'Lunch',10,'custom',$2,'Food',1,$3)",
      [expense, JSON.stringify(shares), second]);
  });
  assert.deepEqual((await db.query('SELECT day_number,paid_by FROM expenses WHERE id=$1', [expense])).rows,
    [{ day_number: 1, paid_by: second }]);
  await asUser(second, () => db.query('SELECT anotara_confirm_repayment($1,$2)', [expense, third]));
  assert.deepEqual((await db.query('SELECT status,amount::text FROM settlements WHERE expense_id=$1', [expense])).rows,
    [{ status: 'paid', amount: '9.99' }]);
  await asUser(actor, () => assert.rejects(
    db.query("SELECT anotara_edit_trip_expense($1,'Lunch',10,'custom',$2,'Food',1,$3)",
      [expense, JSON.stringify(shares), second]),
    /repayment has been recorded/,
  ));
});

test('outsiders cannot create expenses or look up the expense roster', async () => {
  await asUser(outsider, async () => {
    await assert.rejects(create(id(13)), /active expense payer/);
    await assert.rejects(db.query('SELECT * FROM anotara_expense_members($1)', [trip]), /Trip membership/);
  });
});
