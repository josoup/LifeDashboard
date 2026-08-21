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
| `change` | edits an existing row — no insert |
| `task` `fact` `idea` | **nothing — see below** |

### The three types with no table

`task`, `fact` and `idea` are in SPEC's taxonomy and in the `extractions_type_check`
constraint, but no table exists for any of them.

They stay in `extractions`: approved, `committed_table` null, still carrying
`source_id` and full provenance. For `fact` and `idea` this is a fine permanent
home — SPEC wants facts "findable later", and an indexed table with a jsonb
payload is findable.

**`task` is the uncomfortable one.** SPEC calls it "an undated action you owe
someone", which is actionable, and leaving actionable items in the review queue
means the queue doubles as a to-do list — exactly the kind of thing that makes a
sweep slow and therefore makes the sweep stop happening. Options, none taken
yet:

- add a `tasks` table (cleanest, additive, ~6 columns)
- fold tasks into `deliverables` — blocked today by the `owner_present` CHECK,
  which demands a `course_id` or `project_id`
- leave them in `extractions` and accept the queue as a to-do list

This needs a decision before email intake starts producing tasks in volume.

## Validation

`validate()` in `extraction.ts` rejects what the database would reject, before
it gets there: unknown types, confidence outside 0–1, missing evidence, commit
fields illegal for the type, uuid-shaped values, `assumed` naming a field that
isn't in `commit`, kinds failing `cal_events_kind_check` /
`deliverables_kind_check`, and a `commitment` with neither `on_date` nor `days`
— which would satisfy `one_shape` and then render on no day at all.

Deterministic checks first, model second.

## Structured output

`PROPOSALS_SCHEMA` is the JSON Schema for `output_config.format`. Strict mode:
`additionalProperties: false` and `required` throughout. Nullable fields are
typed `[T, "null"]` rather than omitted, so the model has to decide rather than
quietly skip.
