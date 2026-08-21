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

**Six tables aren't the dashboard's.** `vaults`, `vault_members`, `vault_files`,
`notes` and `locks`, plus the functions and policies serving them, are earlier
Obsidian-vault work sharing the project. They're included so the migration
reproduces the real database. Two of their policies have self-comparing EXISTS
clauses that look like bugs; they're reproduced as-is and flagged in the SQL
rather than quietly fixed, since they aren't this project's code.

That second point is worth a decision: the dashboard could have a Supabase
project of its own, holding only its 21 tables. Nothing forces the split, but
"second brain" is currently two systems in one database.
