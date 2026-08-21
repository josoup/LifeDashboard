# The extractions contract

Every intake path — syllabus, email, anything later — proposes into
`extractions`. Nothing an intake produces is truth until it survives the review
sweep.

`supabase/functions/_shared/extraction.ts` is **authoritative**.
`LifeDashboard/Extraction.swift` mirrors it. If they disagree, the TypeScript
is right and the Swift is stale.

## The row

`type`, `confidence`, `status` and `source_id` are **columns**, not payload —
the column is what the CHECK constraint and the indexes see, and storing them
twice invites the copies to disagree. Everything else lives in `payload` jsonb:

```json
{
  "v": 1,
  "title": "Problem Set 3",
  "detail": "Weighted 10% of the final grade.",
  "evidence": { "quote": "Problem Set 3 — due Thursday, 24 September, 11:59pm (10%)", "page": 2 },
  "assumed": ["est_hours"],
  "commit": {
    "title": "Problem Set 3", "kind": "problem_set",
    "course_code": "MATH H215A", "due_at": "2026-09-24T23:59:00+00:00",
    "weight": 10, "est_hours": 4,
    "concepts": ["eigenvalues", "diagonalisation"]
  }
}
```

## Four rules that are not negotiable

**1. `commit` mirrors the destination table's columns.** Approving is then a
mechanical insert, not a translation. It also keeps the extractor honest: if a
thing cannot be expressed in the target table's columns, it cannot be proposed.

**2. The model never emits a UUID.** It cannot know one, and an invented id
produces a row that looks committed and points nowhere. Courses arrive as
`course_code` ("MATH H215A"), change targets as `target_title`. The review queue
resolves both at approve time. `validate()` rejects anything uuid-shaped.

**3. `evidence.quote` is verbatim.** Never a paraphrase. SPEC requires every due
date to answer "where did you get this?" — a quoted span means the reviewer
confirms it in one glance instead of opening the PDF. This is what makes the
sweep fast, and the sweep's speed is the health metric for the whole design.

**4. `assumed` lists every field the model inferred rather than read.** This is
the ▲ from `cal_events.source` generalised. The review card marks exactly these,
so a guess cannot render as fact. An empty array is a positive claim that every
field was read verbatim — don't pad it and don't omit it.

## Where each type lands

| type | destination |
|---|---|
| `commitment` | `cal_events` |
| `deliverable` | `deliverables` (+ `deliverable_concepts` from `commit.concepts`) |
| `opportunity` | `opportunities` |
| `person` | `people` |
| `task` | `tasks` |
| `change` | edits an existing row — no insert |
| `fact` `idea` | **nothing — see below** |

### `task` vs `deliverable`

Both are work you owe. The line between them is drawn by the schema, not by
taste: `deliverables.owner_present` is a CHECK demanding a `course_id` or a
`project_id`, and `course_code` is the only one of the two the model is able to
name. So:

- work a course or project **owns** — graded, weighted, on a syllabus →
  `deliverable`
- everything else you owe → `task`

`validate()` enforces exactly this: a `deliverable` with no `course_code` is
rejected, because it could never satisfy `owner_present` at approve time. The
message tells the caller to propose a task instead.

A task may still carry a `due_at` and a `course_code`. SPEC calls a task "an
undated action you owe someone", and undated is the common shape, but throwing
away a deadline the source actually stated ("reply by Friday") loses
information the sweep wants. `tasks.due_at` is nullable for that reason —
undated is the default, not a requirement. `tasks.course_id` likewise attaches
a task to a course without claiming the course owns it as graded work.

`owed_to` names the person, because a task with no one on the other end of it
is just a note. The queue resolves the name to `tasks.person_id` at approve
time, the same way `course_code` resolves to a `course_id` — the model never
emits an id.

### The two types with no table

`fact` and `idea` are in SPEC's taxonomy and in `extractions_type_check`, but no
table exists for either, and none should.

They stay in `extractions`: approved, `committed_table` null, still carrying
`source_id` and full provenance. SPEC wants facts "findable later", and an
indexed table with a jsonb payload is findable.

This is safe precisely because neither is actionable. `task` used to sit in
this bucket too, and that was the problem: leaving actionable rows in the queue
makes the queue double as a to-do list, which makes the sweep slow, which makes
the sweep stop happening. Nothing you can *do* stays in `extractions`.

## Approving

`approve_extraction(p_id, p_commit, p_by)` is a Postgres function, not client
code, because approving is not one write: it resolves names to ids, inserts into
a destination table, sometimes creates concepts, and marks the extraction
reviewed. Split across separate PostgREST calls, a failure between them leaves
the item pending *after* its row was written — and the next tap commits it
twice. A duplicate deadline on the calendar is exactly how you stop trusting the
dashboard. One function is one transaction.

It returns `{committed_table, committed_id}`, both null for `fact` and `idea`.
`reject_extraction(p_id)` is its counterpart; nothing is deleted, because a
rejected proposal is the record of what the extractor got wrong.

What it does beyond the insert:

- **Names become ids here.** `course_code` resolves against `courses.code`, and
  a name that matches nothing is an error rather than a null — a deliverable
  filed under no course is worse than a refusal. `owed_to` resolves *softly*
  against `people.name`: people enter through their own proposals, and
  inventing one would be a row you never reviewed.
- **`person` merges rather than duplicates.** The same advisor turns up in many
  sources, and two rows for one person is worse than a stale field.
- **`deliverable` populates `deliverable_concepts`**, creating the concepts it
  needs, scoped to the course and carrying the same `source_id`. SPEC calls that
  join load-bearing: it is what lets deliverable-driven planning reach a
  concept-level model.
- **`cal_events.source`** is set to the source's `kind`, never `assumed`. That
  value means "this is a guess", and approving is precisely what settles it.
- **`change` is dynamic SQL, so it is fenced.** The table must be on a fixed
  allowlist, the column must exist in the catalog and must not be `id`,
  `source_id`, `created_at` or `updated_at`, and the value is cast to the
  column's own declared type. Identity and provenance are the system's, not the
  model's.
- **Approving twice is impossible.** The row is taken `FOR UPDATE` and a
  non-pending status raises, so a double tap cannot commit two rows.

`p_commit` **replaces** the stored commit rather than patching it, which is what
makes edit-then-approve a single call. Send the whole object — a partial one
drops the fields it omits rather than inheriting them.

## The sweep

Confidence sorts the queue and never gates it. Over-capture is the chosen
failure mode, so a low-confidence proposal is still seen; it is just seen last,
once the obvious ones are cleared.

Best-first ordering has a second effect worth keeping: a `person` proposal
usually outranks the task that owes them, so by the time the task is approved
the person exists and `owed_to` resolves to a real row instead of null.

## Validation

`validate()` in `extraction.ts` rejects what the database would reject, before
it gets there: unknown types, confidence outside 0–1, missing evidence, commit
fields illegal for the type, uuid-shaped values, `assumed` naming a field that
isn't in `commit`, kinds failing `cal_events_kind_check` /
`deliverables_kind_check`, a `commitment` with neither `on_date` nor `days`
— which would satisfy `one_shape` and then render on no day at all — and a
`deliverable` with no `course_code`, which could never satisfy `owner_present`.
Kinds are checked for every type that has a kind CHECK, `opportunity` included:
catching one here costs nothing, while catching it at approve time means a card
the reviewer cannot approve and cannot fix.

Deterministic checks first, model second.

## Structured output

`PROPOSALS_SCHEMA` is the JSON Schema for `output_config.format`. Strict mode:
`additionalProperties: false` and `required` throughout. Nullable fields are
typed `[T, "null"]` rather than omitted, so the model has to decide rather than
quietly skip.
