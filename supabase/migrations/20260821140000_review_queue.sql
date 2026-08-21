-- The review sweep's two verbs, server-side.
--
-- Approving is not one write. It resolves names to ids, inserts into a
-- destination table, sometimes creates concepts, and marks the extraction
-- reviewed. Done from the client that is three or four round trips with no
-- transaction around them: if the insert lands and the status update does not,
-- the item is still pending and the next tap commits it twice. A duplicate
-- deadline on the calendar is exactly how you stop trusting the dashboard.
--
-- So it lives here, where it is one transaction, and the web surface gets the
-- same button for free.

-- The sweep's only query: pending, best-first. Confidence sorts the queue, it
-- never gates it — over-capture is the chosen failure mode, and the ordering is
-- what keeps the sweep fast rather than what keeps items out.
create index if not exists extractions_pending_idx
  on public.extractions (confidence desc nulls last, created_at)
  where status = 'pending';

-- Columns no proposal may ever write, on any table. Identity and provenance are
-- the system's, not the model's.
create or replace function public.protected_column(p_column text)
returns boolean language sql immutable as $$
  select p_column in ('id', 'source_id', 'created_at', 'updated_at')
$$;

/**
 * Approve one proposal and commit it to truth.
 *
 * p_commit REPLACES the stored payload's `commit` object rather than patching
 * it, so editing a proposal and approving it is one call rather than a
 * write-then-approve pair that can half-fail. Send the whole object: a partial
 * one does not inherit the missing fields, it drops them.
 *
 * Returns {committed_table, committed_id}. Both are null for `fact` and `idea`,
 * which have no destination table — for those the extraction row is the record.
 */
create or replace function public.approve_extraction(
  p_id uuid,
  p_commit jsonb default null,
  p_by text default 'josue'
) returns jsonb
language plpgsql
security invoker
set search_path = public, pg_temp
as $$
declare
  e            public.extractions;
  c            jsonb;
  v_course     uuid;
  v_person     uuid;
  v_src_kind   text;
  v_table      text;
  v_id         uuid;
  v_concept    text;
  v_concept_id uuid;
  v_target     uuid;
  v_key_col    text;
  v_col_type   text;
  v_tbl        text;
  v_fld        text;
begin
  -- FOR UPDATE, so two taps on the same card cannot both pass the status check.
  select * into e from public.extractions where id = p_id for update;
  if not found then
    raise exception 'extraction % not found', p_id using errcode = 'P0002';
  end if;
  if e.status <> 'pending' then
    raise exception 'extraction % was already %', p_id, e.status using errcode = 'P0001';
  end if;

  c := coalesce(p_commit, e.payload -> 'commit', '{}'::jsonb);

  -- The model never emits ids, so names resolve here. A named course that does
  -- not exist is an error rather than a null: silently dropping the link would
  -- produce a deliverable filed under nothing.
  if nullif(c ->> 'course_code', '') is not null then
    select id into v_course from public.courses
     where lower(code) = lower(c ->> 'course_code');
    if v_course is null then
      raise exception 'no course matches "%"', c ->> 'course_code' using errcode = 'P0001';
    end if;
  end if;

  -- A person, by contrast, resolves softly. People enter through their own
  -- proposals; inventing one here would be a row you never reviewed. The name
  -- stays visible on the task either way.
  if nullif(c ->> 'owed_to', '') is not null then
    select id into v_person from public.people
     where lower(name) = lower(c ->> 'owed_to');
  end if;

  -- cal_events.source is descriptive free text ('peoplesoft', 'cohen-email'),
  -- so an approved row says where it came from. Never 'assumed' — that value
  -- means "this is a guess", and approving is precisely what settles that.
  select kind into v_src_kind from public.sources where id = e.source_id;

  case e.type

  when 'commitment' then
    v_table := 'cal_events';
    insert into public.cal_events (
      title, kind, location, days, from_date, to_date, on_date,
      all_day, start_time, end_time, notes, course_id, source_id, source, updated_by)
    values (
      coalesce(nullif(c ->> 'title', ''), e.payload ->> 'title'),
      coalesce(nullif(c ->> 'kind', ''), 'admin'),
      nullif(c ->> 'location', ''),
      case when jsonb_typeof(c -> 'days') = 'array'
           then (select array_agg(x) from jsonb_array_elements_text(c -> 'days') x) end,
      (nullif(c ->> 'from_date', ''))::date,
      (nullif(c ->> 'to_date', ''))::date,
      (nullif(c ->> 'on_date', ''))::date,
      coalesce((nullif(c ->> 'all_day', ''))::boolean, false),
      (nullif(c ->> 'start_time', ''))::time,
      (nullif(c ->> 'end_time', ''))::time,
      nullif(c ->> 'notes', ''),
      v_course, e.source_id, coalesce(v_src_kind, 'proposed'), p_by)
    returning id into v_id;

  when 'deliverable' then
    v_table := 'deliverables';
    -- owner_present demands one, and course_code is the only owner a proposal
    -- can name. Without it this should have been proposed as a task.
    if v_course is null then
      raise exception 'a deliverable needs a course — propose a task instead'
        using errcode = 'P0001';
    end if;
    insert into public.deliverables (
      title, kind, course_id, due_at, weight, est_hours, notes, source_id)
    values (
      coalesce(nullif(c ->> 'title', ''), e.payload ->> 'title'),
      coalesce(nullif(c ->> 'kind', ''), 'assignment'),
      v_course,
      (nullif(c ->> 'due_at', ''))::timestamptz,
      (nullif(c ->> 'weight', ''))::numeric,
      (nullif(c ->> 'est_hours', ''))::numeric,
      nullif(c ->> 'notes', ''), e.source_id)
    returning id into v_id;

    -- deliverable_concepts is the join SPEC calls load-bearing: it is what lets
    -- deliverable-driven planning update a concept-level model. Concepts are
    -- created on demand, scoped to the course, and carry the same provenance.
    if jsonb_typeof(c -> 'concepts') = 'array' then
      for v_concept in select x from jsonb_array_elements_text(c -> 'concepts') x loop
        if nullif(trim(v_concept), '') is null then continue; end if;
        select id into v_concept_id from public.concepts
         where course_id = v_course and lower(name) = lower(trim(v_concept));
        if v_concept_id is null then
          insert into public.concepts (course_id, name, source_id)
          values (v_course, trim(v_concept), e.source_id)
          returning id into v_concept_id;
        end if;
        if not exists (select 1 from public.deliverable_concepts
                        where deliverable_id = v_id and concept_id = v_concept_id) then
          insert into public.deliverable_concepts (deliverable_id, concept_id)
          values (v_id, v_concept_id);
        end if;
      end loop;
    end if;

  when 'task' then
    v_table := 'tasks';
    insert into public.tasks (title, notes, due_at, person_id, course_id, source_id)
    values (
      coalesce(nullif(c ->> 'title', ''), e.payload ->> 'title'),
      nullif(c ->> 'notes', ''),
      (nullif(c ->> 'due_at', ''))::timestamptz,
      v_person, v_course, e.source_id)
    returning id into v_id;

  when 'opportunity' then
    v_table := 'opportunities';
    insert into public.opportunities (
      title, kind, opens_on, closes_on, happens_on, url, location, notes, source_id)
    values (
      coalesce(nullif(c ->> 'title', ''), e.payload ->> 'title'),
      nullif(c ->> 'kind', ''),
      (nullif(c ->> 'opens_on', ''))::date,
      (nullif(c ->> 'closes_on', ''))::date,
      (nullif(c ->> 'happens_on', ''))::date,
      nullif(c ->> 'url', ''), nullif(c ->> 'location', ''), nullif(c ->> 'notes', ''),
      e.source_id)
    returning id into v_id;

  when 'person' then
    v_table := 'people';
    -- Merge rather than duplicate. The same person turns up across many
    -- sources, and two rows for one advisor is worse than a stale field.
    select id into v_person from public.people
     where lower(name) = lower(coalesce(nullif(c ->> 'name', ''), e.payload ->> 'title'));
    if v_person is not null then
      update public.people set
        email        = coalesce(nullif(c ->> 'email', ''), email),
        role         = coalesce(nullif(c ->> 'role', ''), role),
        org          = coalesce(nullif(c ->> 'org', ''), org),
        context      = coalesce(nullif(c ->> 'context', ''), context),
        owed         = coalesce(nullif(c ->> 'owed', ''), owed),
        last_contact = coalesce((nullif(c ->> 'last_contact', ''))::date, last_contact)
      where id = v_person
      returning id into v_id;
    else
      insert into public.people (name, email, role, org, context, owed, last_contact, source_id)
      values (
        coalesce(nullif(c ->> 'name', ''), e.payload ->> 'title'),
        nullif(c ->> 'email', ''), nullif(c ->> 'role', ''), nullif(c ->> 'org', ''),
        nullif(c ->> 'context', ''), nullif(c ->> 'owed', ''),
        (nullif(c ->> 'last_contact', ''))::date, e.source_id)
      returning id into v_id;
    end if;

  when 'change' then
    -- One field, one row. Dynamic SQL, so everything is checked against the
    -- catalog and an allowlist before it reaches format().
    v_tbl := c ->> 'target_table';
    v_fld := c ->> 'set_field';
    if v_tbl not in ('cal_events', 'deliverables', 'tasks', 'opportunities', 'people', 'courses') then
      raise exception '% is not a table a change may edit', coalesce(v_tbl, '(null)')
        using errcode = 'P0001';
    end if;
    if v_fld is null or public.protected_column(v_fld) then
      raise exception '% is not a field a change may set', coalesce(v_fld, '(null)')
        using errcode = 'P0001';
    end if;
    -- format_type gives the real declared type, arrays included, so the cast
    -- below is the column's own type rather than a guess.
    select format_type(a.atttypid, a.atttypmod) into v_col_type
      from pg_attribute a
     where a.attrelid = ('public.' || quote_ident(v_tbl))::regclass
       and a.attname = v_fld and a.attnum > 0 and not a.attisdropped;
    if v_col_type is null then
      raise exception '%.% does not exist', v_tbl, v_fld using errcode = 'P0001';
    end if;

    v_key_col := case v_tbl when 'people' then 'name' when 'courses' then 'code' else 'title' end;
    execute format('select id from public.%I where lower(%I) = lower($1)', v_tbl, v_key_col)
      into v_target using c ->> 'target_title';
    if v_target is null then
      raise exception 'no row in % matches "%"', v_tbl, coalesce(c ->> 'target_title', '(null)')
        using errcode = 'P0001';
    end if;

    execute format('update public.%I set %I = $1::%s where id = $2', v_tbl, v_fld, v_col_type)
      using nullif(c ->> 'set_value', ''), v_target;
    v_table := v_tbl;
    v_id := v_target;

  when 'fact', 'idea' then
    -- No table, on purpose. Neither is actionable, so the extraction row is the
    -- permanent record and stays findable by source and payload.
    v_table := null;
    v_id := null;

  else
    raise exception 'unknown extraction type "%"', e.type using errcode = 'P0001';
  end case;

  update public.extractions
     set status = 'approved', committed_table = v_table, committed_id = v_id,
         reviewed_at = now()
   where id = p_id;

  return jsonb_build_object('committed_table', v_table, 'committed_id', v_id);
end;
$$;

/** Reject one proposal. Nothing is deleted — a rejected row is still evidence
 *  of what the extractor proposed, which is how the extractor gets tuned. */
create or replace function public.reject_extraction(p_id uuid)
returns jsonb
language plpgsql
security invoker
set search_path = public, pg_temp
as $$
declare e public.extractions;
begin
  select * into e from public.extractions where id = p_id for update;
  if not found then
    raise exception 'extraction % not found', p_id using errcode = 'P0002';
  end if;
  if e.status <> 'pending' then
    raise exception 'extraction % was already %', p_id, e.status using errcode = 'P0001';
  end if;
  update public.extractions
     set status = 'rejected', reviewed_at = now() where id = p_id;
  return jsonb_build_object('status', 'rejected');
end;
$$;
