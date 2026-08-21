-- Baseline schema for the "second brain" Supabase project (vafufoksbubesiygmyri).
--
-- Reconstructed from the live database's catalogs on 2026-08-21, because the
-- schema was created ad hoc through the API and had no source of truth in git
-- at all. This file is that source of truth from now on: change the schema by
-- adding a migration, never by hand.
--
-- Verify it before trusting it as authoritative. It is assembled from
-- pg_catalog rather than produced by pg_dump, so it is faithful to structure
-- but has not been round-tripped against a fresh database. `supabase db dump
-- --linked` is the check.
--
-- TWO THINGS TO KNOW:
--
-- 1. THE RLS POLICIES AT THE BOTTOM ARE WIDE OPEN. Every dashboard table is
--    `for all to anon, authenticated using (true) with check (true)` — anyone
--    holding the publishable key has full read/write. That was an accepted
--    trade for a single-user local client and it is recorded here as fact, not
--    endorsed. Replacing it is the highest-priority non-feature work, and it
--    breaks semester-calendar.html at the same moment.
--
-- 2. SIX TABLES ARE NOT THE DASHBOARD'S. vaults, vault_members, vault_files,
--    notes and locks (plus the functions and policies serving them) are earlier
--    Obsidian-vault work that happens to live in the same project. They are
--    included so this file reproduces the real database, not because the
--    dashboard uses them. vault_links IS the dashboard's.

-- Supabase keeps extensions out of public and puts `extensions` on the
-- database search_path, which is why the uuid_generate_v4() defaults below are
-- unqualified and still resolve. Installing into public instead would work but
-- would not match the live project.
create schema if not exists extensions;
create extension if not exists "uuid-ossp" with schema extensions;
create extension if not exists pgcrypto with schema extensions;

-- ---------------------------------------------------------------- tables

create table if not exists public.agent_runs (
  id uuid default gen_random_uuid() not null,
  project_id uuid,
  task text not null,
  status text default 'running'::text not null,
  waiting_on_user boolean default false not null,
  blocker text,
  branch text,
  started_at timestamp with time zone default now(),
  updated_at timestamp with time zone default now() not null
);

create table if not exists public.cal_events (
  id uuid default gen_random_uuid() not null,
  title text not null,
  kind text default 'admin'::text not null,
  location text,
  days text[],
  from_date date,
  to_date date,
  on_date date,
  all_day boolean default false not null,
  start_time time without time zone,
  end_time time without time zone,
  notes text,
  source text default 'josue'::text not null,
  dismissed boolean default false not null,
  created_at timestamp with time zone default now() not null,
  updated_at timestamp with time zone default now() not null,
  updated_by text default 'claude'::text not null,
  course_id uuid,
  source_id uuid
);

create table if not exists public.concept_state (
  concept_id uuid not null,
  confidence numeric(4,3) default 0.0 not null,
  last_reviewed timestamp with time zone,
  decay_per_day numeric(5,4) default 0.0100 not null,
  review_count integer default 0 not null,
  updated_at timestamp with time zone default now() not null
);

create table if not exists public.concepts (
  id uuid default gen_random_uuid() not null,
  course_id uuid not null,
  name text not null,
  parent_id uuid,
  source_id uuid,
  created_at timestamp with time zone default now() not null
);

create table if not exists public.conflict_dismissals (
  pattern_key text not null,
  scope text default 'pattern'::text not null,
  note text,
  dismissed_at timestamp with time zone default now() not null
);

create table if not exists public.conflicts (
  id uuid default gen_random_uuid() not null,
  event_a uuid,
  event_b uuid,
  occurs_on date,
  kind text not null,
  severity text default 'notice'::text not null,
  detail text,
  pattern_key text not null,
  detected_at timestamp with time zone default now() not null
);

create table if not exists public.courses (
  id uuid default gen_random_uuid() not null,
  code text not null,
  title text not null,
  term text default 'FA2026'::text not null,
  campus text,
  class_nbr text,
  instructor text,
  office_hours text,
  location text,
  meets_days text[],
  start_time time without time zone,
  end_time time without time zone,
  first_day date,
  last_day date,
  grade_basis text,
  requirement text,
  created_at timestamp with time zone default now() not null
);

create table if not exists public.deliverable_concepts (
  deliverable_id uuid not null,
  concept_id uuid not null,
  weight numeric(3,2) default 1.0 not null
);

create table if not exists public.deliverables (
  id uuid default gen_random_uuid() not null,
  title text not null,
  kind text default 'assignment'::text not null,
  course_id uuid,
  project_id uuid,
  due_at timestamp with time zone,
  weight numeric(5,2),
  est_hours numeric(5,2),
  spent_hours numeric(5,2) default 0 not null,
  status text default 'not_started'::text not null,
  source_id uuid,
  notes text,
  created_at timestamp with time zone default now() not null,
  updated_at timestamp with time zone default now() not null
);

create table if not exists public.extractions (
  id uuid default gen_random_uuid() not null,
  source_id uuid,
  type text not null,
  payload jsonb not null,
  confidence numeric(3,2),
  status text default 'pending'::text not null,
  committed_table text,
  committed_id uuid,
  reviewed_at timestamp with time zone,
  created_at timestamp with time zone default now() not null
);

create table if not exists public.materials (
  id uuid default gen_random_uuid() not null,
  kind text not null,
  title text not null,
  course_id uuid,
  deliverable_id uuid,
  uri text,
  extracted_text text,
  captured_on date,
  source_id uuid,
  created_at timestamp with time zone default now() not null
);

create table if not exists public.opportunities (
  id uuid default gen_random_uuid() not null,
  title text not null,
  kind text,
  opens_on date,
  closes_on date,
  happens_on date,
  url text,
  location text,
  notes text,
  status text default 'open'::text not null,
  source_id uuid,
  created_at timestamp with time zone default now() not null
);

create table if not exists public.people (
  id uuid default gen_random_uuid() not null,
  name text not null,
  email text,
  role text,
  org text,
  context text,
  owed text,
  last_contact date,
  source_id uuid,
  created_at timestamp with time zone default now() not null
);

create table if not exists public.project_milestones (
  id uuid default gen_random_uuid() not null,
  project_id uuid not null,
  title text not null,
  due_at timestamp with time zone,
  status text default 'open'::text not null,
  created_at timestamp with time zone default now() not null
);

create table if not exists public.projects (
  id uuid default gen_random_uuid() not null,
  name text not null,
  status text default 'active'::text not null,
  repo text,
  notes text,
  created_at timestamp with time zone default now() not null
);

create table if not exists public.recall_items (
  id uuid default gen_random_uuid() not null,
  session_id uuid,
  concept_id uuid,
  prompt text not null,
  expected text,
  response text,
  score numeric(3,2),
  answered_at timestamp with time zone,
  sleep_hours numeric(4,2),
  sleep_confidence text,
  created_at timestamp with time zone default now() not null
);

create table if not exists public.session_deliverables (
  session_id uuid not null,
  deliverable_id uuid not null
);

create table if not exists public.sleep (
  night_of date not null,
  hours numeric(4,2),
  bedtime time without time zone,
  wake_time time without time zone,
  confidence text default 'inferred'::text not null,
  method text,
  note text,
  updated_at timestamp with time zone default now() not null
);

create table if not exists public.sources (
  id uuid default gen_random_uuid() not null,
  kind text not null,
  title text not null,
  origin text,
  storage_path text,
  full_text text,
  summary text,
  page_count integer,
  received_at timestamp with time zone,
  created_at timestamp with time zone default now() not null
);

create table if not exists public.study_sessions (
  id uuid default gen_random_uuid() not null,
  planned_for timestamp with time zone not null,
  planned_minutes integer,
  event_id uuid,
  agenda jsonb,
  rationale text,
  generated_by text default 'deepseek'::text,
  started_at timestamp with time zone,
  ended_at timestamp with time zone,
  honored boolean,
  created_at timestamp with time zone default now() not null
);

create table if not exists public.vault_links (
  id uuid default gen_random_uuid() not null,
  table_name text not null,
  row_id uuid not null,
  note_path text not null,
  db_updated_at timestamp with time zone,
  vault_updated_at timestamp with time zone,
  last_synced_at timestamp with time zone
);

-- ---- pre-existing vault system, not the dashboard's (see header note 2) ----

create table if not exists public.vaults (
  id uuid default uuid_generate_v4() not null,
  name text not null,
  created_at timestamp with time zone default now()
);

create table if not exists public.vault_members (
  id uuid default uuid_generate_v4() not null,
  vault_id uuid,
  user_id uuid,
  role text default 'member'::text,
  joined_at timestamp with time zone default now()
);

create table if not exists public.vault_files (
  id uuid default uuid_generate_v4() not null,
  vault_id uuid,
  path text not null,
  size bigint default 0,
  hash text default ''::text,
  storage_path text not null,
  content_type text default ''::text,
  updated_at timestamp with time zone default now()
);

create table if not exists public.notes (
  id uuid default uuid_generate_v4() not null,
  vault_id uuid,
  path text not null,
  content text default ''::text,
  updated_at timestamp with time zone default now(),
  deleted boolean default false,
  updated_by uuid
);

create table if not exists public.locks (
  id uuid default uuid_generate_v4() not null,
  vault_id uuid,
  path text not null,
  user_id uuid,
  acquired_at timestamp with time zone default now(),
  expires_at timestamp with time zone not null
);

-- ------------------------------------------------------------ constraints

alter table public.agent_runs add constraint agent_runs_pkey primary key (id);
alter table public.cal_events add constraint cal_events_pkey primary key (id);
alter table public.concept_state add constraint concept_state_pkey primary key (concept_id);
alter table public.concepts add constraint concepts_pkey primary key (id);
alter table public.conflict_dismissals add constraint conflict_dismissals_pkey primary key (pattern_key);
alter table public.conflicts add constraint conflicts_pkey primary key (id);
alter table public.courses add constraint courses_pkey primary key (id);
alter table public.deliverable_concepts add constraint deliverable_concepts_pkey primary key (deliverable_id, concept_id);
alter table public.deliverables add constraint deliverables_pkey primary key (id);
alter table public.extractions add constraint extractions_pkey primary key (id);
alter table public.locks add constraint locks_pkey primary key (id);
alter table public.materials add constraint materials_pkey primary key (id);
alter table public.notes add constraint notes_pkey primary key (id);
alter table public.opportunities add constraint opportunities_pkey primary key (id);
alter table public.people add constraint people_pkey primary key (id);
alter table public.project_milestones add constraint project_milestones_pkey primary key (id);
alter table public.projects add constraint projects_pkey primary key (id);
alter table public.recall_items add constraint recall_items_pkey primary key (id);
alter table public.session_deliverables add constraint session_deliverables_pkey primary key (session_id, deliverable_id);
alter table public.sleep add constraint sleep_pkey primary key (night_of);
alter table public.sources add constraint sources_pkey primary key (id);
alter table public.study_sessions add constraint study_sessions_pkey primary key (id);
alter table public.vault_files add constraint vault_files_pkey primary key (id);
alter table public.vault_links add constraint vault_links_pkey primary key (id);
alter table public.vault_members add constraint vault_members_pkey primary key (id);
alter table public.vaults add constraint vaults_pkey primary key (id);

alter table public.concepts add constraint concepts_course_id_name_key unique (course_id, name);
alter table public.courses add constraint courses_code_term_key unique (code, term);
alter table public.locks add constraint locks_vault_id_path_key unique (vault_id, path);
alter table public.notes add constraint notes_vault_id_path_key unique (vault_id, path);
alter table public.projects add constraint projects_name_key unique (name);
alter table public.vault_files add constraint vault_files_vault_id_path_key unique (vault_id, path);
alter table public.vault_links add constraint vault_links_note_path_key unique (note_path);
alter table public.vault_links add constraint vault_links_table_name_row_id_key unique (table_name, row_id);
alter table public.vault_members add constraint vault_members_vault_id_user_id_key unique (vault_id, user_id);

alter table public.agent_runs add constraint agent_runs_status_check check ((status = any (array['queued'::text, 'running'::text, 'blocked'::text, 'done'::text, 'failed'::text])));
alter table public.cal_events add constraint cal_events_kind_check check ((kind = any (array['class'::text, 'practice'::text, 'study'::text, 'meeting'::text, 'project'::text, 'admin'::text, 'deadline'::text, 'break'::text])));
-- Satisfied by an EMPTY days array, so a weekly event with nothing ticked
-- saves clean and then never renders. The editor guards this, not the database.
alter table public.cal_events add constraint one_shape check (((days is not null) or (on_date is not null)));
alter table public.concept_state add constraint concept_state_confidence_check check (((confidence >= (0)::numeric) and (confidence <= (1)::numeric)));
alter table public.conflict_dismissals add constraint conflict_dismissals_scope_check check ((scope = any (array['pattern'::text, 'instance'::text])));
alter table public.conflicts add constraint conflicts_kind_check check ((kind = any (array['overlap'::text, 'turnaround'::text, 'load'::text, 'sleep'::text, 'travel'::text])));
alter table public.conflicts add constraint conflicts_severity_check check ((severity = any (array['notice'::text, 'warn'::text, 'serious'::text])));
alter table public.courses add constraint courses_campus_check check ((campus = any (array['HC'::text, 'BMC'::text, 'SW'::text, 'OTHER'::text])));
alter table public.deliverables add constraint deliverables_kind_check check ((kind = any (array['assignment'::text, 'problem_set'::text, 'exam'::text, 'quiz'::text, 'paper'::text, 'reading'::text, 'presentation'::text, 'milestone'::text, 'admin'::text])));
alter table public.deliverables add constraint deliverables_status_check check ((status = any (array['not_started'::text, 'in_progress'::text, 'submitted'::text, 'done'::text, 'dropped'::text])));
alter table public.deliverables add constraint owner_present check (((course_id is not null) or (project_id is not null)));
alter table public.extractions add constraint extractions_status_check check ((status = any (array['pending'::text, 'approved'::text, 'rejected'::text, 'superseded'::text])));
alter table public.extractions add constraint extractions_type_check check ((type = any (array['commitment'::text, 'deliverable'::text, 'task'::text, 'opportunity'::text, 'person'::text, 'fact'::text, 'idea'::text, 'change'::text])));
alter table public.materials add constraint materials_kind_check check ((kind = any (array['reading'::text, 'slides'::text, 'notability'::text, 'granola'::text, 'vault_note'::text, 'link'::text, 'handout'::text])));
alter table public.opportunities add constraint opportunities_kind_check check ((kind = any (array['hackathon'::text, 'internship'::text, 'job'::text, 'talk'::text, 'grant'::text, 'meetup'::text, 'other'::text])));
alter table public.opportunities add constraint opportunities_status_check check ((status = any (array['open'::text, 'applied'::text, 'accepted'::text, 'passed'::text, 'expired'::text])));
alter table public.project_milestones add constraint project_milestones_status_check check ((status = any (array['open'::text, 'done'::text, 'blocked'::text, 'dropped'::text])));
alter table public.projects add constraint projects_status_check check ((status = any (array['active'::text, 'paused'::text, 'shipped'::text, 'archived'::text])));
alter table public.recall_items add constraint recall_items_score_check check (((score >= (0)::numeric) and (score <= (1)::numeric)));
alter table public.recall_items add constraint recall_items_sleep_confidence_check check ((sleep_confidence = any (array['confirmed'::text, 'inferred'::text])));
alter table public.sleep add constraint sleep_confidence_check check ((confidence = any (array['confirmed'::text, 'inferred'::text])));
alter table public.sources add constraint sources_kind_check check ((kind = any (array['document'::text, 'email'::text, 'manual'::text, 'feed'::text])));
alter table public.vault_members add constraint vault_members_role_check check ((role = any (array['admin'::text, 'member'::text])));

alter table public.agent_runs add constraint agent_runs_project_id_fkey foreign key (project_id) references projects(id) on delete cascade;
alter table public.cal_events add constraint cal_events_course_id_fkey foreign key (course_id) references courses(id) on delete set null;
alter table public.cal_events add constraint cal_events_source_id_fkey foreign key (source_id) references sources(id) on delete set null;
alter table public.concept_state add constraint concept_state_concept_id_fkey foreign key (concept_id) references concepts(id) on delete cascade;
alter table public.concepts add constraint concepts_course_id_fkey foreign key (course_id) references courses(id) on delete cascade;
alter table public.concepts add constraint concepts_parent_id_fkey foreign key (parent_id) references concepts(id) on delete cascade;
alter table public.concepts add constraint concepts_source_id_fkey foreign key (source_id) references sources(id) on delete set null;
alter table public.conflicts add constraint conflicts_event_a_fkey foreign key (event_a) references cal_events(id) on delete cascade;
alter table public.conflicts add constraint conflicts_event_b_fkey foreign key (event_b) references cal_events(id) on delete cascade;
alter table public.deliverable_concepts add constraint deliverable_concepts_concept_id_fkey foreign key (concept_id) references concepts(id) on delete cascade;
alter table public.deliverable_concepts add constraint deliverable_concepts_deliverable_id_fkey foreign key (deliverable_id) references deliverables(id) on delete cascade;
alter table public.deliverables add constraint deliverables_course_id_fkey foreign key (course_id) references courses(id) on delete cascade;
alter table public.deliverables add constraint deliverables_project_id_fkey foreign key (project_id) references projects(id) on delete cascade;
alter table public.deliverables add constraint deliverables_source_id_fkey foreign key (source_id) references sources(id) on delete set null;
alter table public.extractions add constraint extractions_source_id_fkey foreign key (source_id) references sources(id) on delete cascade;
alter table public.locks add constraint locks_user_id_fkey foreign key (user_id) references auth.users(id) on delete cascade;
alter table public.locks add constraint locks_vault_id_fkey foreign key (vault_id) references vaults(id) on delete cascade;
alter table public.materials add constraint materials_course_id_fkey foreign key (course_id) references courses(id) on delete cascade;
alter table public.materials add constraint materials_deliverable_id_fkey foreign key (deliverable_id) references deliverables(id) on delete cascade;
alter table public.materials add constraint materials_source_id_fkey foreign key (source_id) references sources(id) on delete set null;
alter table public.notes add constraint notes_updated_by_fkey foreign key (updated_by) references auth.users(id);
alter table public.notes add constraint notes_vault_id_fkey foreign key (vault_id) references vaults(id) on delete cascade;
alter table public.opportunities add constraint opportunities_source_id_fkey foreign key (source_id) references sources(id) on delete set null;
alter table public.people add constraint people_source_id_fkey foreign key (source_id) references sources(id) on delete set null;
alter table public.project_milestones add constraint project_milestones_project_id_fkey foreign key (project_id) references projects(id) on delete cascade;
alter table public.recall_items add constraint recall_items_concept_id_fkey foreign key (concept_id) references concepts(id) on delete set null;
alter table public.recall_items add constraint recall_items_session_id_fkey foreign key (session_id) references study_sessions(id) on delete cascade;
alter table public.session_deliverables add constraint session_deliverables_deliverable_id_fkey foreign key (deliverable_id) references deliverables(id) on delete cascade;
alter table public.session_deliverables add constraint session_deliverables_session_id_fkey foreign key (session_id) references study_sessions(id) on delete cascade;
alter table public.study_sessions add constraint study_sessions_event_id_fkey foreign key (event_id) references cal_events(id) on delete set null;
alter table public.vault_files add constraint vault_files_vault_id_fkey foreign key (vault_id) references vaults(id) on delete cascade;
alter table public.vault_members add constraint vault_members_user_id_fkey foreign key (user_id) references auth.users(id) on delete cascade;
alter table public.vault_members add constraint vault_members_vault_id_fkey foreign key (vault_id) references vaults(id) on delete cascade;

-- --------------------------------------------------------------- indexes

create index if not exists agent_runs_attention_idx on public.agent_runs using btree (waiting_on_user, updated_at desc) where waiting_on_user;
create index if not exists cal_events_days_idx on public.cal_events using gin (days);
create index if not exists cal_events_on_date_idx on public.cal_events using btree (on_date);
create index if not exists conflicts_pattern_idx on public.conflicts using btree (pattern_key);
create index if not exists deliverables_due_idx on public.deliverables using btree (due_at) where (status <> 'done'::text);
create index if not exists extractions_status_idx on public.extractions using btree (status, created_at desc);
create index if not exists idx_locks_expires on public.locks using btree (expires_at);
create index if not exists idx_locks_vault_path on public.locks using btree (vault_id, path);
create index if not exists idx_notes_fts on public.notes using gin (to_tsvector('english'::regconfig, ((coalesce(path, ''::text) || ' '::text) || coalesce(content, ''::text))));
create index if not exists idx_notes_updated on public.notes using btree (vault_id, updated_at);
create index if not exists idx_notes_vault_path on public.notes using btree (vault_id, path);
create index if not exists idx_vault_files_vault on public.vault_files using btree (vault_id);
create index if not exists idx_vault_members_user on public.vault_members using btree (user_id);
create index if not exists idx_vault_members_vault on public.vault_members using btree (vault_id);

-- ------------------------------------------------------------- functions

create or replace function public.touch_updated_at()
 returns trigger
 language plpgsql
 set search_path to ''
as $function$
begin new.updated_at = now(); return new; end $function$;

create or replace function public.supsync_uid()
 returns uuid
 language sql
 stable
as $function$
    select (
        nullif(current_setting('request.jwt.claims', true), '')::jsonb
        ->> 'sub'
    )::uuid;
$function$;

create or replace function public.is_vault_member(p_vault_id uuid)
 returns boolean
 language plpgsql
 security definer
as $function$
begin
    return exists (
        select 1 from vault_members
        where vault_id = p_vault_id and user_id = supsync_uid()
    );
end;
$function$;

create or replace function public.make_creator_admin()
 returns trigger
 language plpgsql
as $function$
begin
    insert into vault_members (vault_id, user_id, role)
    values (new.id, supsync_uid(), 'admin');
    return new;
end;
$function$;

create or replace function public.cleanup_expired_locks()
 returns void
 language plpgsql
as $function$
begin
    delete from locks where expires_at <= now();
end;
$function$;

create or replace function public.search_notes(p_vault_id uuid, p_query text, p_limit integer default 10)
 returns table(path text, snippet text, rank real, updated_at timestamp with time zone)
 language sql
 stable
 set search_path to 'public', 'pg_catalog'
as $function$
    select
        n.path,
        ts_headline(
            'english',
            n.content,
            websearch_to_tsquery('english', p_query),
            'MaxFragments=3,MaxWords=28,MinWords=8,StartSel=**,StopSel=**,FragmentDelimiter=" … "'
        ) as snippet,
        ts_rank(
            to_tsvector('english', coalesce(n.path, '') || ' ' || coalesce(n.content, '')),
            websearch_to_tsquery('english', p_query)
        ) as rank,
        n.updated_at
    from notes n
    where n.vault_id = p_vault_id
      and n.deleted = false
      and to_tsvector('english', coalesce(n.path, '') || ' ' || coalesce(n.content, ''))
          @@ websearch_to_tsquery('english', p_query)
    order by rank desc, n.updated_at desc
    limit least(coalesce(p_limit, 10), 50);
$function$;

-- ----------------------------------------------------------------- views

create or replace view public.v_live_conflicts as
 select cf.id, cf.event_a, cf.event_b, cf.occurs_on, cf.kind,
        cf.severity, cf.detail, cf.pattern_key, cf.detected_at
   from conflicts cf
   left join conflict_dismissals cd on cd.pattern_key = cf.pattern_key
  where cd.pattern_key is null;

-- hours_left returns NULL for undated rows, not 0. greatest(0, null) is 0 in
-- Postgres, which made every undated deliverable render as critical.
create or replace view public.v_upcoming_deliverables as
 select d.id, d.title, d.kind, d.due_at, d.est_hours, d.spent_hours, d.status,
    coalesce(c.code, p.name) as owner,
    case when c.id is not null then 'course'::text else 'project'::text end as owner_kind,
    case when d.due_at is null then null::numeric
         else (greatest((0)::numeric, (extract(epoch from (d.due_at - now())) / (3600)::numeric)))::numeric(10,1)
    end as hours_left
   from deliverables d
   left join courses c on c.id = d.course_id
   left join projects p on p.id = d.project_id
  where d.status <> all (array['done'::text, 'dropped'::text])
  order by d.due_at;

-- -------------------------------------------------------------- triggers

create or replace trigger touch_agent_runs before update on public.agent_runs for each row execute function touch_updated_at();
create or replace trigger touch_cal_events before update on public.cal_events for each row execute function touch_updated_at();
create or replace trigger touch_concept_state before update on public.concept_state for each row execute function touch_updated_at();
create or replace trigger touch_deliverables before update on public.deliverables for each row execute function touch_updated_at();
create or replace trigger touch_sleep before update on public.sleep for each row execute function touch_updated_at();
create or replace trigger vault_creator_is_admin after insert on public.vaults for each row execute function make_creator_admin();

-- ------------------------------------------------------------------- rls
--
-- READ THE HEADER. Every dashboard table below is open to `anon` — full
-- read/write to anyone holding the publishable key, which is compiled into the
-- iOS app and sits in plain text in semester-calendar.html. This is recorded
-- because it is what the database currently does, not because it is right.
--
-- Replacing it takes the web file down at the same instant unless that gets a
-- sign-in too. They have to move together.

alter table public.agent_runs enable row level security;
alter table public.cal_events enable row level security;
alter table public.concept_state enable row level security;
alter table public.concepts enable row level security;
alter table public.conflict_dismissals enable row level security;
alter table public.conflicts enable row level security;
alter table public.courses enable row level security;
alter table public.deliverable_concepts enable row level security;
alter table public.deliverables enable row level security;
alter table public.extractions enable row level security;
alter table public.materials enable row level security;
alter table public.opportunities enable row level security;
alter table public.people enable row level security;
alter table public.project_milestones enable row level security;
alter table public.projects enable row level security;
alter table public.recall_items enable row level security;
alter table public.session_deliverables enable row level security;
alter table public.sleep enable row level security;
alter table public.sources enable row level security;
alter table public.study_sessions enable row level security;
alter table public.vault_links enable row level security;
alter table public.locks enable row level security;
alter table public.notes enable row level security;
alter table public.vault_files enable row level security;
alter table public.vault_members enable row level security;
alter table public.vaults enable row level security;

create policy "agent_runs_anon_all" on public.agent_runs as permissive for all to anon, authenticated using (true) with check (true);
create policy "cal_events_anon_all" on public.cal_events as permissive for all to anon, authenticated using (true) with check (true);
create policy "concept_state_anon_all" on public.concept_state as permissive for all to anon, authenticated using (true) with check (true);
create policy "concepts_anon_all" on public.concepts as permissive for all to anon, authenticated using (true) with check (true);
create policy "conflict_dismissals_anon_all" on public.conflict_dismissals as permissive for all to anon, authenticated using (true) with check (true);
create policy "conflicts_anon_all" on public.conflicts as permissive for all to anon, authenticated using (true) with check (true);
create policy "courses_anon_all" on public.courses as permissive for all to anon, authenticated using (true) with check (true);
create policy "deliverable_concepts_anon_all" on public.deliverable_concepts as permissive for all to anon, authenticated using (true) with check (true);
create policy "deliverables_anon_all" on public.deliverables as permissive for all to anon, authenticated using (true) with check (true);
create policy "extractions_anon_all" on public.extractions as permissive for all to anon, authenticated using (true) with check (true);
create policy "materials_anon_all" on public.materials as permissive for all to anon, authenticated using (true) with check (true);
create policy "opportunities_anon_all" on public.opportunities as permissive for all to anon, authenticated using (true) with check (true);
create policy "people_anon_all" on public.people as permissive for all to anon, authenticated using (true) with check (true);
create policy "project_milestones_anon_all" on public.project_milestones as permissive for all to anon, authenticated using (true) with check (true);
create policy "projects_anon_all" on public.projects as permissive for all to anon, authenticated using (true) with check (true);
create policy "recall_items_anon_all" on public.recall_items as permissive for all to anon, authenticated using (true) with check (true);
create policy "session_deliverables_anon_all" on public.session_deliverables as permissive for all to anon, authenticated using (true) with check (true);
create policy "sleep_anon_all" on public.sleep as permissive for all to anon, authenticated using (true) with check (true);
create policy "sources_anon_all" on public.sources as permissive for all to anon, authenticated using (true) with check (true);
create policy "study_sessions_anon_all" on public.study_sessions as permissive for all to anon, authenticated using (true) with check (true);
create policy "vault_links_anon_all" on public.vault_links as permissive for all to anon, authenticated using (true) with check (true);

-- Vault system policies. These are real membership checks, unlike the above.
-- Two of them look wrong and are reproduced as-is rather than quietly fixed,
-- since they are not this project's code:
--   members_delete_admin compares vault_members_1.vault_id to itself
--   vaults_update compares vault_members.vault_id to vault_members.id
-- Both make their EXISTS broader than intended. Flagged, not touched.

create policy "locks_select" on public.locks as permissive for select to public using (is_vault_member(vault_id));
create policy "locks_insert_no_conflict" on public.locks as permissive for insert to public with check ((is_vault_member(vault_id) and (user_id = supsync_uid()) and (not (exists ( select 1 from locks l where ((l.vault_id = locks.vault_id) and (l.path = locks.path) and (l.expires_at > now())))))));
create policy "locks_update_owner" on public.locks as permissive for update to public using ((user_id = supsync_uid()));
create policy "locks_delete_owner" on public.locks as permissive for delete to public using ((user_id = supsync_uid()));

create policy "notes_select" on public.notes as permissive for select to public using (is_vault_member(vault_id));
create policy "notes_insert_member" on public.notes as permissive for insert to public with check (is_vault_member(vault_id));
create policy "notes_update_member" on public.notes as permissive for update to public using (is_vault_member(vault_id));
create policy "notes_delete_member" on public.notes as permissive for delete to public using (is_vault_member(vault_id));

create policy "files_select" on public.vault_files as permissive for select to public using (is_vault_member(vault_id));
create policy "files_insert_member" on public.vault_files as permissive for insert to public with check (is_vault_member(vault_id));
create policy "files_update_member" on public.vault_files as permissive for update to public using (is_vault_member(vault_id));
create policy "files_delete_member" on public.vault_files as permissive for delete to public using (is_vault_member(vault_id));

create policy "members_select" on public.vault_members as permissive for select to public using ((is_vault_member(vault_id) or (user_id = auth.uid())));
create policy "members_insert_self" on public.vault_members as permissive for insert to public with check ((user_id = auth.uid()));
create policy "members_delete_admin" on public.vault_members as permissive for delete to public using ((exists ( select 1 from vault_members vault_members_1 where ((vault_members_1.vault_id = vault_members_1.vault_id) and (vault_members_1.user_id = supsync_uid()) and (vault_members_1.role = 'admin'::text)))));

create policy "vaults_select" on public.vaults as permissive for select to public using ((auth.uid() is not null));
create policy "vaults_insert" on public.vaults as permissive for insert to public with check (true);
create policy "vaults_update" on public.vaults as permissive for update to public using ((exists ( select 1 from vault_members where ((vault_members.vault_id = vault_members.id) and (vault_members.user_id = supsync_uid()) and (vault_members.role = 'admin'::text)))));
