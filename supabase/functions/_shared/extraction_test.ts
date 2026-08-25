// Checks on the extractions contract. Run: node --experimental-strip-types
// supabase/functions/_shared/extraction_test.ts
//
// These exist because the contract is duplicated: this file, Extraction.swift
// and the live schema all have to agree, and only this half is cheap to test.
// The Swift half is covered in LifeDashboardTests.

import {
  ALLOWED, COMMIT_FIELDS, DESTINATION, EXTRACTION_TYPES,
  PROPOSALS_SCHEMA, validate, type Proposal,
} from "./extraction.ts";

// Every kind a proposal can carry is a CHECK constraint on the destination
// table. Catching one here costs nothing; catching it at approve time means a
// card that cannot be approved and a reviewer with nothing to do about it.

let failures = 0;
function check(name: string, got: unknown, want: unknown) {
  if (JSON.stringify(got) === JSON.stringify(want)) {
    console.log(`ok   ${name}`);
  } else {
    failures++;
    console.log(`FAIL ${name}\n  got  ${JSON.stringify(got)}\n  want ${JSON.stringify(want)}`);
  }
}

const evidence = { quote: "Email Dr. Chen about the add code by Friday.", page: null };
const base = { confidence: 0.8, detail: null, evidence, assumed: [] as string[] };

// --- the map every type must appear in -------------------------------------

check("every type has a DESTINATION entry",
  Object.keys(DESTINATION).sort(), [...EXTRACTION_TYPES].sort());
check("every type has an ALLOWED entry",
  Object.keys(ALLOWED).sort(), [...EXTRACTION_TYPES].sort());
check("task lands in tasks", DESTINATION.task, "tasks");
// fact and idea have no table on purpose: neither is actionable, so neither
// turns the review queue into a to-do list by staying in `extractions`.
check("fact and idea have no table", [DESTINATION.fact, DESTINATION.idea], [null, null]);

// An ALLOWED field the schema never exposes is a field the model cannot emit
// and the validator would then accept — the two lists must not drift.
for (const [type, fields] of Object.entries(ALLOWED)) {
  for (const f of fields) {
    if (!COMMIT_FIELDS.includes(f)) {
      failures++;
      console.log(`FAIL ALLOWED.${type} names "${f}", absent from COMMIT_FIELDS`);
    }
  }
}
console.log("ok   ALLOWED ⊆ COMMIT_FIELDS");
check("the JSON schema exposes every commit field",
  COMMIT_FIELDS.filter((f) =>
    !(f in PROPOSALS_SCHEMA.properties.proposals.items.properties.commit.properties)), []);

// --- tasks -----------------------------------------------------------------

const task: Proposal = {
  ...base, type: "task",
  title: "Email Dr. Chen about the add code",
  commit: {
    title: "Email Dr. Chen about the add code",
    owed_to: "Dr. Chen",
    due_at: "2026-08-28T17:00:00Z",
    notes: "needs the add code before the drop deadline",
  },
};
check("a task with a deadline and a person validates", validate(task), []);
check("a task cannot carry a grade weight",
  validate({ ...task, commit: { ...task.commit, weight: 0.2 } }),
  ['"weight" is not valid on a task']);
check("owed_to must be a name, never an id",
  validate({ ...task, commit: { ...task.commit, owed_to: "3f2b9c1a-77de-4f10-9a21-0b6e2d4c8a55" } }),
  ['"owed_to" looks like a uuid — the model must not emit ids']);
check("owed_to may be marked assumed", validate({ ...task, assumed: ["owed_to"] }), []);
check("assumed still cannot name a field that isn't there",
  validate({ ...task, assumed: ["course_code"] }),
  ['assumed names "course_code", absent from commit']);

// --- the task / deliverable line -------------------------------------------
// deliverables.owner_present demands a course_id or project_id, and course_code
// is the only one the model can name. Without it the row is uncommittable.

check("a deliverable with no course is rejected as a deliverable",
  validate({
    ...base, type: "deliverable", title: "Problem Set 3",
    commit: { title: "Problem Set 3", due_at: "2026-09-24T00:00:00Z" },
  }),
  ["deliverable has no course_code — it cannot satisfy owner_present; propose a task"]);
check("a deliverable that names its course passes",
  validate({
    ...base, type: "deliverable", title: "Problem Set 3",
    commit: { title: "Problem Set 3", course_code: "MATH H215A", due_at: "2026-09-24T00:00:00Z" },
  }), []);

check("a bad opportunity kind is caught before it reaches the CHECK",
  validate({
    ...base, type: "opportunity", title: "Some event",
    commit: { title: "Some event", kind: "conference" },
  }),
  ['kind "conference" fails opportunities_kind_check']);
check("a good opportunity kind passes",
  validate({
    ...base, type: "opportunity", title: "Some event",
    commit: { title: "Some event", kind: "hackathon" },
  }), []);
check("a bad event kind is still caught",
  validate({
    ...base, type: "commitment", title: "Lecture",
    commit: { title: "Lecture", kind: "lecture", on_date: "2026-09-01" },
  }),
  ['kind "lecture" fails cal_events_kind_check']);

console.log(failures ? `\n${failures} failure(s)` : "\nall green");
if (failures) process.exit(1);
