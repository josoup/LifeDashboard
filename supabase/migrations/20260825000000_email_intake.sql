-- Email intake: make re-running the sweep safe, and make skipped mail auditable.
--
-- Additive only. Every column here is nullable with no default change, so rows
-- written by document/syllabus intake are unaffected and keep inserting exactly
-- as they do today.
--
-- The one constraint added is a PARTIAL unique index scoped to kind='email'.
-- Scoped deliberately: document intake sets `origin` too, and a global unique
-- index would constrain a table this migration has no business constraining.

-- ---------------------------------------------------------------- sources

alter table public.sources add column if not exists bulk_score numeric(3,2);
alter table public.sources add column if not exists intake_status text;
alter table public.sources add column if not exists intake_note text;
alter table public.sources add column if not exists linked_uri text;

comment on column public.sources.bulk_score is
  'Deterministic 0-1 bulk-mail rank from headers (List-Unsubscribe, Precedence, '
  'list-vs-direct). RANKS DOWN, NEVER FILTERS: SPEC mandates over-capture with a '
  'weekly prune, and the worked example (a hackathon buried in Meetup noise) is '
  'exactly the row a filter would have dropped. Sorts the review queue only.';

comment on column public.sources.intake_status is
  'What intake did with this row: extracted | skipped_transactional | error. '
  'A skipped email still gets a sources row so nothing vanishes silently.';

comment on column public.sources.intake_note is
  'Why it was skipped, or the error detail. Human-readable, for auditing the '
  'transactional short-circuit.';

comment on column public.sources.linked_uri is
  'When the email carried its payload by link rather than attachment (a Google '
  'Doc syllabus, a Drive folder), the URI that was followed. Provenance is '
  'mandatory: the body alone does not explain where the extraction came from.';

alter table public.sources drop constraint if exists sources_intake_status_check;
alter table public.sources add constraint sources_intake_status_check
  check (intake_status is null or intake_status = any (array[
    'extracted'::text, 'skipped_transactional'::text, 'error'::text
  ]));

-- Idempotency. origin is 'gmail:<account>:<rfc822 message id>'. Without this a
-- second sweep of the same window duplicates every source and every proposal
-- hanging off it.
create unique index if not exists sources_email_origin_key
  on public.sources (origin)
  where kind = 'email' and origin is not null;

create index if not exists sources_intake_status_idx
  on public.sources (intake_status, received_at desc)
  where kind = 'email';
