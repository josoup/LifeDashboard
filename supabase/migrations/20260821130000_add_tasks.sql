-- Tasks: the actions you owe someone that are not graded work.
--
-- SPEC defines a `task` extraction as "an undated action you owe someone", but
-- until now no table existed for one, so an approved task would have stayed in
-- `extractions` as its own record. That makes the review queue double as a
-- to-do list, and a slow sweep is a sweep that stops happening.
--
-- Not folded into `deliverables`: that table's `owner_present` CHECK requires a
-- course_id or a project_id, and having neither is the defining trait of a task.
-- Anything with a course belongs in `deliverables`; anything without one that
-- you still owe belongs here.

create table if not exists public.tasks (
  id          uuid not null default gen_random_uuid(),
  title       text not null,
  notes       text,
  status      text not null default 'open',
  -- Nullable on purpose: undated is the default shape. A stated deadline is
  -- still worth keeping ("reply by Friday"), it just is not what makes it a task.
  due_at      timestamptz,
  -- Who it is owed to. Set null on delete: losing the person must not lose the
  -- obligation, which would silently drop work off the list.
  person_id   uuid,
  course_id   uuid,
  -- Cascade: a project's tasks have no meaning once the project is gone. This
  -- matches how deliverables treat project_id.
  project_id  uuid,
  source_id   uuid,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);

alter table public.tasks add constraint tasks_pkey primary key (id);

alter table public.tasks add constraint tasks_status_check
  check (status = any (array['open', 'doing', 'done', 'dropped']));

alter table public.tasks add constraint tasks_person_id_fkey
  foreign key (person_id) references public.people(id) on delete set null;
alter table public.tasks add constraint tasks_course_id_fkey
  foreign key (course_id) references public.courses(id) on delete set null;
alter table public.tasks add constraint tasks_project_id_fkey
  foreign key (project_id) references public.projects(id) on delete cascade;
alter table public.tasks add constraint tasks_source_id_fkey
  foreign key (source_id) references public.sources(id) on delete set null;

-- The only query the app makes often: what is still open, newest first.
create index if not exists tasks_open_idx
  on public.tasks using btree (status, created_at desc)
  where status <> 'done';

create or replace trigger touch_tasks
  before update on public.tasks
  for each row execute function public.touch_updated_at();

alter table public.tasks enable row level security;

-- Matches every other table in this project: single user, anon key, no auth yet.
create policy "tasks_anon_all" on public.tasks
  as permissive for all to anon, authenticated
  using (true) with check (true);
