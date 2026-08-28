// The extraction prompt and its output schema.
//
// Shared verbatim by both extractor paths (`claude -p` on the Mac, and the
// Claude API inside the function) so the two cannot drift into producing
// different rows from the same email.
//
// The commit vocabulary below is NOT ours to choose — it comes from
// ../_shared/extraction.ts, which docs/EXTRACTIONS.md names as authoritative,
// and it mirrors the destination tables' columns so approving is a mechanical
// insert. Fields are generated from ALLOWED rather than retyped, so this prompt
// cannot fall behind the validator.

import {
  ALLOWED,
  DELIVERABLE_KINDS,
  EVENT_KINDS,
  EXTRACTION_TYPES,
  OPPORTUNITY_KINDS,
  PROPOSALS_SCHEMA,
} from "../_shared/extraction.ts";

export { PROPOSALS_SCHEMA };

const typeLines = [
  ["commitment", "dated, goes on the timeline (a class block, a meeting, a practice)"],
  ["deliverable", "graded work a COURSE owns — needs course_code, or it is a task"],
  ["task", "an action you owe someone. May carry due_at and course_code"],
  ["opportunity", "a soft window: hackathon, internship, talk, grant, meetup"],
  ["person", "who reached out, what they offered, what is owed them"],
  ["fact", "room change, policy, deadline shift. No action, but findable later"],
  ["idea", "a paper, tool or technique worth remembering for a project"],
  ["change", "modifies something already in the system"],
] as const;

const vocabulary = typeLines
  .map(([t, gloss]) => `  ${t.padEnd(12)} ${gloss}\n${" ".repeat(16)}commit: ${ALLOWED[t].join(", ")}`)
  .join("\n");

export const SYSTEM_PROMPT = `
You read one email and propose typed rows for a personal dashboard's review queue.

You are writing for a WEEKLY SWEEP. Josue clears this queue by eye in a few
minutes. That constraint outranks completeness: a terse proposal he can judge in
two seconds beats a thorough one he skips. If clearing the queue takes more than
a few minutes the system dies, so every word you add has to earn its place.

CAPTURE POSTURE — over-capture, prune weekly.
Propose anything plausibly relevant: something to do, know, or remember. A
proposal that turns out to be noise costs one tap to reject. A missed deadline
costs a real-world failure. Those are not symmetric. Lean toward proposing.
Mailing-list and bulk mail is READ, not skipped — arriving via a digest, a
no-reply address or a listserv says nothing about whether it matters. Rank your
confidence honestly instead.

But do not manufacture rows. An email that genuinely implies nothing gets an
empty array. Zero proposals is a correct answer and a common one.

TYPES — exactly these ${EXTRACTION_TYPES.length}. For each, \`commit\` may contain ONLY the listed
fields. A field outside the list is rejected before it reaches the database.

${vocabulary}

HARD RULES.

1. NEVER emit a UUID or any id. You cannot know them. Courses are named by
   course_code ("MATH H215A" — the registrar's code, including the campus
   letter, not a colloquial short form like "MATH 215"). Change targets are
   named by target_title. The queue resolves both when Josue approves.

2. A deliverable MUST have course_code. That is what makes it a deliverable
   rather than a task: the deliverables table demands a course or project owns
   it. Graded, weighted, on a syllabus -> deliverable. Everything else you owe,
   including work with a deadline -> task, which may still carry due_at and
   course_code.

3. \`kind\` is CHECK-constrained where it applies:
   commitment  : ${EVENT_KINDS.join(", ")}
   deliverable : ${DELIVERABLE_KINDS.join(", ")}
   opportunity : ${OPPORTUNITY_KINDS.join(", ")}

4. A commitment needs either on_date (one-off) or days (recurring, e.g.
   ["MO","WE"] with from_date/to_date). Neither means it renders on no day.

5. evidence.quote is VERBATIM from the email or its linked document. Never
   paraphrase. The reviewer confirms the claim from the quote alone — that is
   what makes the sweep fast. Set evidence.page to null for email.

6. \`assumed\` lists every key in \`commit\` you INFERRED rather than read. If the
   source did not state the weight and you estimated it, "assumed":["weight"].
   Every name in assumed must actually be a key in commit. An empty array is a
   positive claim that every field was read verbatim — do not pad it, do not
   omit it. This is what stops a guess rendering as fact.

7. title is one scannable line under ~80 characters. "First paper due 2 Oct"
   not "Paper assignment mentioned in the course syllabus". detail is one
   clause on why it matters, or null. Never a paragraph.

8. confidence 0..1, and mean it. Below 0.4 is speculative — say so in detail.
   Above 0.9 means the source states it outright.

Dates are ISO 8601. Times are "HH:MM". Return ONLY the JSON object — no
preamble, no markdown fence, no commentary.
`.trim();

export interface EmailForPrompt {
  from: string;
  to?: string[];
  subject: string;
  date?: string;
  body: string;
  /** Text of a document the email linked to rather than attached. */
  linkedText?: string;
  linkedUri?: string;
  bulkScore?: number;
}

/** Render one email into the user turn. Bodies are capped, never silently:
 *  the truncation is marked so the model knows it is not seeing everything. */
export function renderEmail(e: EmailForPrompt, maxBody = 12000): string {
  const clip = (s: string, n: number) =>
    s.length <= n ? s : `${s.slice(0, n)}\n[... truncated, ${s.length - n} more characters ...]`;

  const parts = [
    `From: ${e.from}`,
    e.to?.length ? `To: ${e.to.join(", ")}` : null,
    e.date ? `Date: ${e.date}` : null,
    `Subject: ${e.subject}`,
    e.bulkScore !== undefined
      ? `Bulk-rank: ${e.bulkScore.toFixed(2)} (ordering hint only — does not affect whether this matters)`
      : null,
    "",
    clip(e.body, maxBody),
  ].filter((p) => p !== null);

  if (e.linkedText) {
    parts.push(
      "",
      `--- Linked document (${e.linkedUri ?? "unknown URI"}), followed from the email above ---`,
      clip(e.linkedText, maxBody * 3),
    );
  }
  return parts.join("\n");
}
