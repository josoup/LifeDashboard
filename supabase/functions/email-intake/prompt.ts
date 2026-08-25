// The extraction prompt and its output schema.
//
// Shared verbatim by both extractor paths (`claude -p` on the Mac, and the
// Claude API inside the function) so the two cannot drift into producing
// different rows from the same email.

import { EXTRACTION_TYPES } from "./contract.ts";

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
Mailing-list and bulk mail is READ, not skipped — the fact that something
arrived via a digest, a no-reply address or a listserv says nothing about
whether it matters. Rank your confidence honestly instead.

But do not manufacture rows. An email that genuinely implies nothing gets an
empty array. Zero proposals is a correct answer and a common one.

TYPES — exactly these ${EXTRACTION_TYPES.length}, no others:
  commitment  - dated, belongs on the timeline (a class block, a meeting, a practice)
  deliverable - has a due date and effort (assignment, exam, paper, milestone)
  task        - an undated action owed to someone
  opportunity - a soft window: hackathon, internship, talk, grant, meetup
  person      - who reached out, what they offered, what is owed them
  fact        - room change, policy, deadline shift. No action, but findable later
  idea        - a paper, tool or technique worth remembering for a project
  change      - modifies something already in the system

FIELDS.
title     One line, scannable, specific. "First paper due 2 Oct" not
          "Paper assignment mentioned in course syllabus". This IS the queue row.
commit    The typed fields for this type. Use ISO 8601 for dates and datetimes.
          Include course_code when the email names a course. Omit what you
          do not know rather than guessing a filler value.
detail    One clause of context, or null. Not a sentence, never a paragraph.
assumed   Names of fields in commit you INFERRED rather than read. If the
          source did not state the weight and you estimated it, "weight" goes
          here. This is load-bearing: it is how a guess is stopped from
          rendering as fact.
evidence  quote: a VERBATIM span from the email or its linked document that
          supports this proposal. Never paraphrase it. A proposal whose quote
          does not actually appear in the source is worse than no proposal.
confidence 0..1, and mean it. Below 0.4 = speculative, flag it in detail.
          Above 0.9 = the source states this outright.

Return ONLY the JSON object. No preamble, no markdown fence, no commentary.
`.trim();

/** JSON Schema for the proposal batch. Used as `output_config.format` on the
 *  API path, and inlined into the prompt on the `claude -p` path where
 *  constrained decoding is not available. */
export const OUTPUT_SCHEMA = {
  type: "object",
  additionalProperties: false,
  required: ["proposals"],
  properties: {
    proposals: {
      type: "array",
      items: {
        type: "object",
        additionalProperties: false,
        required: ["type", "title", "commit", "detail", "assumed", "evidence", "confidence"],
        properties: {
          type: { type: "string", enum: [...EXTRACTION_TYPES] },
          title: { type: "string", minLength: 1 },
          commit: { type: "object", additionalProperties: true },
          detail: { type: ["string", "null"] },
          assumed: { type: "array", items: { type: "string" } },
          evidence: {
            type: "object",
            additionalProperties: true,
            required: ["quote"],
            properties: {
              quote: { type: "string", minLength: 1 },
              page: { type: ["number", "null"] },
            },
          },
          confidence: { type: "number", minimum: 0, maximum: 1 },
        },
      },
    },
  },
} as const;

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
