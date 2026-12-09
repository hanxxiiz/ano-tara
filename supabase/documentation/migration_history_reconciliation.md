# Production migration history reconciliation

For project `mfeoezkjndigezqrcehh` (Ano Tara), the following local versions
were recorded as applied on 2026-12-10 after comparing their installed database
objects with the migration files. Their SQL was not rerun during reconciliation:

- `20261204140000`, `20261204160000`, `20261204161000`
- `20261205110000`, `20261206080000`
- `20261208090000`, `20261208130000`
- `20261208171000`, `20261208180000`, `20261209000000`

`20261206083000_trip_status_cron.sql` is superseded: its SQL refers to
`anotara_sync_trip_statuses`, which is not installed in production. Production
instead has the active `anotara-trip-status-sync` job from the trips migration,
running `anotara_apply_trip_status_rules()` every five minutes. Its most recent
recorded run succeeded during this audit. With user approval, the obsolete
version was recorded as applied to prevent the CLI from attempting to run it.
That history entry does not mean its SQL was executed.

The group-leave obligations and invitation-avatar migrations were not applied
as part of this reconciliation.
