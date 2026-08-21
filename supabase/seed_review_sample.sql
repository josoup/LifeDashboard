-- Sample proposals, so the review sweep can be exercised before any intake
-- exists. Not a migration: this is demo data, and migrations are schema.
--
-- Everything here hangs off one source titled "SAMPLE — ...", so clearing it is
-- one statement and nothing real gets caught in it:
--
--   delete from sources where title like 'SAMPLE %';
--
-- extractions.source_id is ON DELETE CASCADE, so the proposals go with it.
-- Rows already approved out of the queue are NOT removed by that — they are
-- real rows in truth by then, which is the point of approving them.

insert into public.sources (id, kind, title, origin, summary)
values ('5a3f7c10-0000-4000-8000-000000000001', 'document',
        'SAMPLE — MATH H215A syllabus',
        'sample', 'Sample source for exercising the review sweep.')
on conflict (id) do nothing;

insert into public.extractions (source_id, type, confidence, payload) values

('5a3f7c10-0000-4000-8000-000000000001', 'commitment', 0.96, jsonb_build_object(
  'v', 1, 'title', 'Real Analysis meets MWF 10:00',
  'detail', 'Recurring class block for the whole term',
  'evidence', jsonb_build_object('quote', 'MATH H215A meets Monday, Wednesday, Friday 10:00–10:50 in Park 245.', 'page', 1),
  'assumed', jsonb_build_array(),
  'commit', jsonb_build_object('title','Real Analysis','kind','class','days',jsonb_build_array('MO','WE','FR'),
    'start_time','10:00','end_time','10:50','location','Park 245',
    'from_date','2026-09-01','to_date','2026-12-11','course_code','MATH H215A'))),

('5a3f7c10-0000-4000-8000-000000000001', 'deliverable', 0.91, jsonb_build_object(
  'v', 1, 'title', 'Problem Set 3',
  'detail', 'Ten percent of the grade',
  'evidence', jsonb_build_object('quote', 'Problem Set 3 is due 24 September and is worth 10% of the final grade.', 'page', 2),
  -- est_hours was inferred, not read: the card marks it and the queue must not
  -- let it render as fact.
  'assumed', jsonb_build_array('est_hours'),
  'commit', jsonb_build_object('title','Problem Set 3','kind','problem_set','course_code','MATH H215A',
    'due_at','2026-09-24T23:59:00Z','weight',0.1,'est_hours',4,
    'concepts',jsonb_build_array('Compactness','Uniform continuity')))),

('5a3f7c10-0000-4000-8000-000000000001', 'deliverable', 0.88, jsonb_build_object(
  'v', 1, 'title', 'Midterm exam',
  'detail', null,
  'evidence', jsonb_build_object('quote', 'The midterm will be held in class on 16 October.', 'page', 2),
  'assumed', jsonb_build_array('weight'),
  'commit', jsonb_build_object('title','Midterm exam','kind','exam','course_code','MATH H215A',
    'due_at','2026-10-16T10:00:00Z','weight',0.25))),

('5a3f7c10-0000-4000-8000-000000000001', 'task', 0.83, jsonb_build_object(
  'v', 1, 'title', 'Email Dr. Chen for an add code',
  'detail', 'Needed before the drop deadline',
  'evidence', jsonb_build_object('quote', 'Students not yet enrolled should email me for an add code before 28 August.', 'page', 1),
  'assumed', jsonb_build_array(),
  'commit', jsonb_build_object('title','Email Dr. Chen for an add code','owed_to','Dr. Chen',
    'due_at','2026-08-28T17:00:00Z','course_code','MATH H215A',
    'notes','Before the drop deadline'))),

('5a3f7c10-0000-4000-8000-000000000001', 'person', 0.94, jsonb_build_object(
  'v', 1, 'title', 'Dr. Chen',
  'detail', 'Instructor for MATH H215A',
  'evidence', jsonb_build_object('quote', 'Instructor: Dr. Chen, Park 320, office hours Tuesday 2–4.', 'page', 1),
  'assumed', jsonb_build_array(),
  'commit', jsonb_build_object('name','Dr. Chen','role','Instructor','org','Haverford',
    'context','MATH H215A instructor, office Park 320'))),

('5a3f7c10-0000-4000-8000-000000000001', 'opportunity', 0.61, jsonb_build_object(
  'v', 1, 'title', 'Coffee & Code Philly AI agent hackathon',
  'detail', 'The kind of thing over-capture exists to catch',
  'evidence', jsonb_build_object('quote', 'Coffee & Code Philly is running an AI agent hackathon on 20 September at Pennovation.', 'page', null),
  'assumed', jsonb_build_array('kind'),
  'commit', jsonb_build_object('title','Coffee & Code Philly AI agent hackathon','kind','hackathon',
    'happens_on','2026-09-20','location','Pennovation'))),

('5a3f7c10-0000-4000-8000-000000000001', 'fact', 0.72, jsonb_build_object(
  'v', 1, 'title', 'Late work loses one letter grade per day',
  'detail', null,
  'evidence', jsonb_build_object('quote', 'Late problem sets lose one letter grade per day, no exceptions.', 'page', 3),
  'assumed', jsonb_build_array(),
  'commit', jsonb_build_object('title','Late work loses one letter grade per day',
    'notes','MATH H215A policy'))),

-- Low confidence on purpose. Confidence sorts the sweep; it never gates it, so
-- this one still shows up — last.
('5a3f7c10-0000-4000-8000-000000000001', 'idea', 0.34, jsonb_build_object(
  'v', 1, 'title', 'Build a spaced-repetition deck from the concept list',
  'detail', 'Speculative — the syllabus does not say this',
  'evidence', jsonb_build_object('quote', 'A rough concept list for the term follows.', 'page', 3),
  'assumed', jsonb_build_array(),
  'commit', jsonb_build_object('title','Build a spaced-repetition deck from the concept list')));
