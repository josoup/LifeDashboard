-- Remove the Obsidian-vault system, leaving this project as the Life
-- Dashboard's database and nothing else's.
--
-- All five tables were empty (verified immediately before running), so no data
-- is lost. The alternative considered was a separate Supabase project; the free
-- tier caps at two and both slots are in use, and the isolation would have been
-- isolation from empty tables.
--
-- vault_links is deliberately KEPT — despite the name it is the dashboard's,
-- carrying the row <-> Obsidian note mapping that SPEC's two-way sync needs.

drop table if exists public.locks cascade;
drop table if exists public.notes cascade;
drop table if exists public.vault_files cascade;
drop table if exists public.vault_members cascade;
drop table if exists public.vaults cascade;

-- Functions serving only those tables. Postgres does not record dependencies
-- for string-bodied functions, so cascade from the tables would have left these
-- behind, present but broken.
drop function if exists public.search_notes(uuid, text, integer) cascade;
drop function if exists public.is_vault_member(uuid) cascade;
drop function if exists public.make_creator_admin() cascade;
drop function if exists public.cleanup_expired_locks() cascade;
drop function if exists public.supsync_uid() cascade;
-- touch_updated_at stays — five dashboard tables have BEFORE UPDATE triggers on it.
