// The extractions contract. Authoritative — LifeDashboard/Extraction.swift and
// docs/EXTRACTIONS.md follow this file, not the other way round.
//
// Every intake path (syllabus, email, anything later) proposes into `extractions`
// using these shapes. Nothing an intake writes goes straight into truth.

/** Exactly the values `extractions_type_check` permits. A ninth is a 400. */
export const EXTRACTION_TYPES = [
  "commitment", "deliverable", "task", "opportunity",
  "person", "fact", "idea", "change",
] as const;
export type ExtractionType = (typeof EXTRACTION_TYPES)[number];

/** Where an approved proposal of each type lands. */
export const DESTINATION: Record<ExtractionType, string | null> = {
  commitment: "cal_events",
  deliverable: "deliverables",
  opportunity: "opportunities",
  person: "people",
  task: "tasks",
  change: null,   // modifies a row that already exists; see `target_*` below
  // No table exists for these two. They stay in `extractions` as the record
  // itself — approved, committed_table null, still carrying source_id and
  // full provenance. SPEC wants facts "findable later", and this is findable.
  // Neither is actionable, which is why leaving them here is safe: the review
  // queue must not double as a to-do list.
  fact: null,
  idea: null,
};

export interface Evidence {
  /** Verbatim span from sources.full_text. Never paraphrased — the point is
   *  that the reviewer can confirm the claim without opening the original. */
  quote: string;
  /** 1-indexed page for paginated sources, else null. */
  page: number | null;
}

export interface Commit {
  // shared
  title?: string;
  kind?: string;
  notes?: string;
  location?: string;
  url?: string;
  // cal_events
  days?: string[];            // ["MO","WE","FR"]
  from_date?: string;         // yyyy-MM-dd
  to_date?: string;
  on_date?: string;
  all_day?: boolean;
  start_time?: string;        // "08:30"
  end_time?: string;
  // deliverables
  course_code?: string;       // "MATH H215A" — never a uuid, see below
  due_at?: string;            // ISO 8601
  weight?: number;
  est_hours?: number;
  concepts?: string[];        // populates deliverable_concepts on approve
  // opportunities
  opens_on?: string;
  closes_on?: string;
  happens_on?: string;
  // people
  name?: string;
  email?: string;
  role?: string;
  org?: string;
  context?: string;
  owed?: string;
  last_contact?: string;
  // tasks — who the action is owed to, by name. Resolved to tasks.person_id at
  // approve time; `owed` above is the mirror field on a person.
  owed_to?: string;
  // change — one field, one row, per proposal. Keeps a change reviewable at a
  // glance instead of being a diff you have to reason about.
  target_table?: string;
  target_title?: string;      // natural key; the queue resolves it to an id
  set_field?: string;
  set_value?: string;
}

export interface Proposal {
  type: ExtractionType;
  /** 0–1. Low confidence still gets proposed — over-capture is the chosen
   *  failure mode. It sorts the sweep, it does not gate it. */
  confidence: number;
  /** The one line the review sweep reads. Keep under ~80 chars. */
  title: string;
  /** One clause on why it matters, or null. Not a summary of the source. */
  detail: string | null;
  evidence: Evidence;
  /** Keys in `commit` the model INFERRED rather than read. This is the ▲ from
   *  cal_events generalised: the queue marks exactly these fields so a guess
   *  can never render as fact. An empty array is a claim that every field was
   *  read verbatim — do not pad it, and do not leave it out. */
  assumed: string[];
  commit: Commit;
}

/**
 * THE MODEL NEVER EMITS A UUID.
 * It cannot know them, and inventing one produces a row that looks committed
 * and points nowhere. Courses are named by `course_code`, change targets by
 * `target_title`; the review queue resolves both at approve time.
 */
export const COMMIT_FIELDS: (keyof Commit)[] = [
  "title", "kind", "notes", "location", "url",
  "days", "from_date", "to_date", "on_date", "all_day", "start_time", "end_time",
  "course_code", "due_at", "weight", "est_hours", "concepts",
  "opens_on", "closes_on", "happens_on",
  "name", "email", "role", "org", "context", "owed", "last_contact", "owed_to",
  "target_table", "target_title", "set_field", "set_value",
];

/** Which commit fields are meaningful for each type. Code enforces this after
 *  the model returns — deterministic checks first, model second. */
export const ALLOWED: Record<ExtractionType, (keyof Commit)[]> = {
  commitment: ["title", "kind", "location", "notes", "days", "from_date", "to_date",
               "on_date", "all_day", "start_time", "end_time"],
  deliverable: ["title", "kind", "notes", "course_code", "due_at", "weight",
                "est_hours", "concepts"],
  opportunity: ["title", "kind", "notes", "location", "url", "opens_on",
                "closes_on", "happens_on"],
  person: ["name", "email", "role", "org", "context", "owed", "last_contact"],
  change: ["target_table", "target_title", "set_field", "set_value"],
  // A task may carry a deadline and a course without becoming a deliverable —
  // what makes it a task is that no course or project OWNS it as graded work.
  task: ["title", "notes", "due_at", "owed_to", "course_code"],
  fact: ["title", "notes"],
  idea: ["title", "notes", "url"],
};

/** cal_events_kind_check. A ninth value is a 400 at insert time. */
export const EVENT_KINDS = ["class", "practice", "study", "meeting",
                            "project", "admin", "deadline", "break"] as const;
/** deliverables_kind_check. */
export const DELIVERABLE_KINDS = ["assignment", "problem_set", "exam", "quiz",
                                  "paper", "reading", "presentation",
                                  "milestone", "admin"] as const;
/** opportunities_kind_check. */
export const OPPORTUNITY_KINDS = ["hackathon", "internship", "job", "talk",
                                  "grant", "meetup", "other"] as const;

/** Rejects what the database would reject, before it reaches the database.
 *  Returns [] when the proposal is clean. */
export function validate(p: Proposal): string[] {
  const bad: string[] = [];
  if (!EXTRACTION_TYPES.includes(p.type)) bad.push(`unknown type "${p.type}"`);
  if (!(p.confidence >= 0 && p.confidence <= 1)) bad.push("confidence outside 0–1");
  if (!p.title?.trim()) bad.push("empty title");
  if (!p.evidence?.quote?.trim()) bad.push("no evidence quote");
  if (!Array.isArray(p.assumed)) bad.push("assumed must be an array");

  const allowed = ALLOWED[p.type] ?? [];
  for (const k of Object.keys(p.commit ?? {}) as (keyof Commit)[]) {
    if (!allowed.includes(k)) bad.push(`"${k}" is not valid on a ${p.type}`);
    if (typeof p.commit[k] === "string" && /^[0-9a-f]{8}-[0-9a-f]{4}-/i.test(p.commit[k] as string)) {
      bad.push(`"${k}" looks like a uuid — the model must not emit ids`);
    }
  }
  for (const k of p.assumed ?? []) {
    if (!(k in (p.commit ?? {}))) bad.push(`assumed names "${k}", absent from commit`);
  }
  if (p.type === "commitment" && p.commit.kind &&
      !EVENT_KINDS.includes(p.commit.kind as typeof EVENT_KINDS[number]))
    bad.push(`kind "${p.commit.kind}" fails cal_events_kind_check`);
  if (p.type === "deliverable" && p.commit.kind &&
      !DELIVERABLE_KINDS.includes(p.commit.kind as typeof DELIVERABLE_KINDS[number]))
    bad.push(`kind "${p.commit.kind}" fails deliverables_kind_check`);
  if (p.type === "opportunity" && p.commit.kind &&
      !OPPORTUNITY_KINDS.includes(p.commit.kind as typeof OPPORTUNITY_KINDS[number]))
    bad.push(`kind "${p.commit.kind}" fails opportunities_kind_check`);
  // one_shape: a recurring cal_event with no days renders on no day at all.
  if (p.type === "commitment" && !p.commit.on_date && !(p.commit.days?.length))
    bad.push("commitment has neither on_date nor days");
  // owner_present on deliverables requires a course_id or a project_id, and
  // course_code is the only one of those the model can name. A deliverable
  // without it is uncommittable, and what it describes is a task — so this is
  // where the task/deliverable line actually gets drawn, by the schema rather
  // than by taste.
  if (p.type === "deliverable" && !p.commit.course_code?.trim())
    bad.push("deliverable has no course_code — it cannot satisfy owner_present; propose a task");
  return bad;
}

/** What actually goes in the jsonb column.
 *
 *  `type`, `confidence`, `source_id` and `status` are COLUMNS — they are not
 *  repeated here. Storing them twice invites the two copies to disagree, and
 *  the column is the one the CHECK constraint and the indexes see. */
export interface Payload {
  v: 1;
  title: string;
  detail: string | null;
  evidence: Evidence;
  assumed: string[];
  commit: Commit;
}

/** The seam between what the model returns and what gets inserted.
 *  Always insert with status "pending" — nothing an intake produces is truth
 *  until it survives the review sweep. */
export function toRow(p: Proposal, sourceId: string) {
  const payload: Payload = {
    v: 1,
    title: p.title,
    detail: p.detail,
    evidence: p.evidence,
    assumed: p.assumed,
    commit: p.commit,
  };
  return {
    source_id: sourceId,
    type: p.type,
    confidence: p.confidence,
    status: "pending" as const,
    payload,
  };
}

/** JSON Schema for output_config.format. Strict mode: additionalProperties
 *  false and required everywhere. Nullable fields are typed [T,"null"] rather
 *  than omitted, so the model must decide rather than quietly skip. */
export const PROPOSALS_SCHEMA = {
  type: "object",
  additionalProperties: false,
  required: ["proposals"],
  properties: {
    proposals: {
      type: "array",
      items: {
        type: "object",
        additionalProperties: false,
        required: ["type", "confidence", "title", "detail", "evidence", "assumed", "commit"],
        properties: {
          type: { type: "string", enum: [...EXTRACTION_TYPES] },
          confidence: { type: "number", minimum: 0, maximum: 1 },
          title: { type: "string" },
          detail: { type: ["string", "null"] },
          evidence: {
            type: "object",
            additionalProperties: false,
            required: ["quote", "page"],
            properties: {
              quote: { type: "string" },
              page: { type: ["integer", "null"] },
            },
          },
          assumed: { type: "array", items: { type: "string" } },
          commit: {
            type: "object",
            additionalProperties: false,
            properties: Object.fromEntries(COMMIT_FIELDS.map((f) => [
              f,
              f === "days" || f === "concepts" ? { type: "array", items: { type: "string" } }
              : f === "all_day" ? { type: "boolean" }
              : f === "weight" || f === "est_hours" ? { type: "number" }
              : { type: "string" },
            ])),
          },
        },
      },
    },
  },
} as const;
