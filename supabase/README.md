# Backend

Supabase project **`vafufoksbubesiygmyri`** ("second brain"), region us-west-2.

```sh
supabase link --project-ref vafufoksbubesiygmyri
supabase db push          # apply pending migrations
supabase db dump --linked -f /tmp/live.sql   # check reality against this folder
```

**Do not touch `thgyopjeujkaskoxdeac`.** That's Hephaestus production with real
users on it. The two systems share a design pattern, not a database.

## The baseline

`migrations/20260821000000_baseline.sql` is the schema as it existed on
2026-08-21, reconstructed from the live database's catalogs — it had never been
in version control at all, having been built ad hoc through the API.

It is verified, not assumed. Applied to a clean Postgres 16 it produces a
database whose column signature — every name, type, nullability and default
across all 26 tables — hashes identically to production
(`d476d81c648af93c9fff22940d4a1594`), with matching counts for constraints (91),
indexes (49), policies (39), triggers (6), views (2) and functions (6).

From here: change the schema by adding a migration, never by hand.

## Two things this file records rather than endorses

**RLS is wide open.** Every dashboard table is `for all to anon, authenticated
using (true) with check (true)`. Anyone with the publishable key — which ships
inside the iOS app and sits in plain text in `semester-calendar.html` — has full
read and write. Replacing this is the top non-feature item, and it takes the web
file offline at the same moment unless that gets a sign-in too.

**~~Six tables aren't the dashboard's.~~ Resolved 2026-08-21.** The vault system
(`vaults`, `vault_members`, `vault_files`, `notes`, `locks`) was dropped in
`20260821120000_drop_vault_system.sql`. All five were empty, so nothing was
lost, and this project is now the Life Dashboard's alone: 21 tables, 21
policies, one function. `20260821130000_add_tasks.sql` then added `tasks`,
giving the current **22 tables, 22 policies**. `20260821140000_review_queue.sql`
then added the sweep's two verbs, so there are now **four functions**:
`touch_updated_at`, `approve_extraction`, `reject_extraction` and
`protected_column`.

Approving lives in the database rather than the app because it is one
transaction — resolve names to ids, insert into a destination table, mark the
extraction reviewed — and splitting it across PostgREST calls would let a
half-failure commit the same proposal twice. `docs/EXTRACTIONS.md` has the
detail. `seed_review_sample.sql` fills the queue with eight sample proposals so
the sweep can be exercised before any intake exists; it is demo data, not a
migration, and `delete from sources where title like 'SAMPLE %';` clears it.

The baseline still creates the vault tables — history is history, and a fresh
database replays all three migrations to the same end state. Read them in order;
no single file describes the schema.

A genuinely separate Supabase project was considered and rejected: the free tier
caps at two and both slots are in use (the other is Hephaestus production), so it
would have cost $25/mo to isolate the dashboard from five empty tables. Convex
was considered too — it has a real Swift client — but moving would have meant
re-expressing every CHECK constraint and both views as application code, and
losing the PostgREST property that lets `semester-calendar.html` be a first-class
editing surface with nothing but `fetch`.
