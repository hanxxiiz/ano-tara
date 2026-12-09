import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFile, readdir } from 'node:fs/promises';
import { PGlite } from '@electric-sql/pglite';

test('migration versions are unique', async () => {
  const files = (await readdir('supabase/migrations')).filter((name) => name.endsWith('.sql'));
  const versions = files.map((name) => name.split('_')[0]);
  assert.equal(new Set(versions).size, versions.length);
});

test('both preference changes apply regardless of which branch used the original version', async () => {
  const policy = await readFile('supabase/migrations/20261208170000_group_member_preferences.sql', 'utf8');
  const combined = await readFile('supabase/migrations/20261208171000_remove_usual_free_days.sql', 'utf8');
  for (const prior of [policy, 'ALTER TABLE public.member_preferences DROP COLUMN IF EXISTS usual_free_days;']) {
    const db = new PGlite();
    try {
      await db.exec(`
        CREATE ROLE authenticated;
        CREATE TABLE public.member_preferences (user_id uuid, usual_free_days text);
        CREATE TABLE public.group_members (user_id uuid, group_id uuid, status text);
        CREATE FUNCTION public.is_group_member(uuid) RETURNS boolean LANGUAGE sql AS $$ SELECT true $$;
      `);
      await db.exec(prior);
      await db.exec(combined);
      const columns = await db.query("SELECT column_name FROM information_schema.columns WHERE table_name = 'member_preferences'");
      assert.equal(columns.rows.some((row) => row.column_name === 'usual_free_days'), false);
      const policies = await db.query("SELECT policyname FROM pg_policies WHERE tablename = 'member_preferences'");
      assert.equal(policies.rows.filter((row) => row.policyname === 'preferences_select_group_members').length, 1);
    } finally {
      await db.close();
    }
  }
});
