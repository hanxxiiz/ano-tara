import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { PGlite } from '@electric-sql/pglite';

test('removed and left members can rejoin with an active code', async () => {
  const db = new PGlite();
  try {
    await db.exec(`
      create schema auth;
      create function auth.uid() returns uuid language sql as $$
        select '00000000-0000-0000-0000-000000000001'::uuid
      $$;
      create table public.anotara_code_redeem_attempts (
        user_id uuid primary key, window_started timestamptz,
        attempt_count integer, last_attempt_at timestamptz
      );
      create table public.groups (id uuid primary key, name text, archived_at timestamptz);
      create table public.group_invite_codes (group_id uuid, code text, expires_at timestamptz);
      create table public.group_members (
        group_id uuid, user_id uuid, status text, role text, joined_at timestamptz,
        primary key (group_id, user_id)
      );
      insert into groups values ('00000000-0000-0000-0000-000000000002', 'Friends', null);
      insert into group_invite_codes values ('00000000-0000-0000-0000-000000000002', 'ABCDE', now() + interval '1 day');
      insert into group_members values ('00000000-0000-0000-0000-000000000002', '00000000-0000-0000-0000-000000000001', 'removed', 'member', now());
    `);
    await db.exec(await readFile('supabase/migrations/20261208180000_allow_removed_members_to_rejoin_by_code.sql', 'utf8'));
    for (const status of ['removed', 'left']) {
      await db.query('update group_members set status = $1', [status]);
      const result = await db.query("select public.anotara_redeem_group_code('ABCDE') as result");
      assert.equal(result.rows[0].result.success, true);
      assert.equal((await db.query('select status from group_members')).rows[0].status, 'active');
    }
    const invalid = await db.query("select public.anotara_redeem_group_code('WRONG') as result");
    assert.equal(invalid.rows[0].result.success, false);
  } finally {
    await db.close();
  }
});
