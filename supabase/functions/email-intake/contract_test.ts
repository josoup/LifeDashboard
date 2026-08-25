// node:assert is built into Deno — no registry fetch, so the suite runs in a
// sandbox with no network and in CI without a warm module cache.
import { strictEqual as assertEquals, throws } from "node:assert/strict";

function assertThrows(fn: () => unknown, _ctor?: unknown, includes?: string) {
  throws(fn, (e: unknown) => {
    if (includes && !(e as Error).message.includes(includes)) {
      throw new Error(`expected message to include ${JSON.stringify(includes)}, got ${JSON.stringify((e as Error).message)}`);
    }
    return true;
  });
}
import { ContractError, toExtractionRow, validateProposal } from "./contract.ts";
import { bulkScore, transactionalSkip } from "./rank.ts";

const ok = {
  type: "deliverable",
  title: "First paper due 2 Oct",
  commit: { course_code: "POLS H171A", due_at: "2026-10-02T23:59:00Z", weight: 0.3 },
  detail: "7 pages",
  assumed: [],
  evidence: { page: null, quote: "First Paper due Friday, 2 October." },
  confidence: 0.95,
};

Deno.test("accepts a well-formed proposal", () => {
  const p = validateProposal(ok, 0);
  assertEquals(p.type, "deliverable");
  assertEquals(p.v, 1);
});

Deno.test("rejects a ninth type", () => {
  // The DB CHECK would reject this anyway; failing here gives a readable error
  // instead of a Postgres constraint violation mid-batch.
  assertThrows(() => validateProposal({ ...ok, type: "reminder" }, 0), ContractError, "not one of");
});

Deno.test("rejects out-of-range confidence", () => {
  assertThrows(() => validateProposal({ ...ok, confidence: 1.4 }, 0), ContractError, "0..1");
  assertThrows(() => validateProposal({ ...ok, confidence: "high" }, 0), ContractError);
});

Deno.test("rejects a proposal with no evidence quote", () => {
  // Provenance is principle 1: a proposal that cannot point at its source is
  // exactly what makes an over-capturing system untrustworthy.
  assertThrows(
    () => validateProposal({ ...ok, evidence: { page: null, quote: "  " } }, 0),
    ContractError,
    "evidence.quote",
  );
  assertThrows(() => validateProposal({ ...ok, evidence: {} }, 0), ContractError);
});

Deno.test("rounds confidence to the numeric(3,2) the column stores", () => {
  // Otherwise 0.615 reads back as 0.62 and a confidence-ordered queue lies.
  assertEquals(validateProposal({ ...ok, confidence: 0.615 }, 0).confidence, 0.62);
});

Deno.test("preserves email-only evidence fields", () => {
  const p = validateProposal(
    { ...ok, evidence: { ...ok.evidence, message_id: "abc", from: "x@y.z", link: "http://d" } },
    0,
  );
  assertEquals(p.evidence.message_id, "abc");
  assertEquals(p.evidence.link, "http://d");
});

Deno.test("extraction rows are always pending and carry source_id", () => {
  const row = toExtractionRow(validateProposal(ok, 0), "src-1");
  assertEquals(row.status, "pending");
  assertEquals(row.source_id, "src-1");
  assertEquals(row.type, "deliverable");
  // type and confidence are columns, not payload keys
  assertEquals("type" in row.payload, false);
  assertEquals("confidence" in row.payload, false);
  assertEquals((row.payload as { title: string }).title, "First paper due 2 Oct");
});

// ------------------------------------------------------------------ ranking

const ACCOUNT = "jlaurore@haverford.edu";

Deno.test("a personal one-to-one email ranks lowest", () => {
  const s = bulkScore({
    headers: { from: "vnaresh@haverford.edu", to: [ACCOUNT], subject: "your paper" },
    body: "Hi Josue",
    account: ACCOUNT,
  });
  assertEquals(s, 0);
});

Deno.test("a listserv blast ranks high", () => {
  const s = bulkScore({
    headers: {
      from: "info@email.meetup.com",
      to: ["hc-allstudents@haverford.edu"],
      subject: "See you at",
      listUnsubscribe: "<mailto:u@meetup.com>",
      listId: "meetup",
      precedence: "bulk",
    },
    body: "event",
    account: ACCOUNT,
  });
  assertEquals(s > 0.8, true);
});

Deno.test("REGRESSION: the Moodle syllabus digest is ranked, never skipped", () => {
  // The real POLS H171A syllabus arrived 2026-08-24 from a no-reply Moodle
  // forum robot, with no attachment, "syllabus" appearing once mid-paragraph.
  // It was the only real syllabus in the mailbox. Any change that makes
  // transactionalSkip return non-null here has broken the core design promise.
  const email = {
    headers: {
      from: "noreply@haverford.edu",
      to: [ACCOUNT],
      subject: "POLSH171A01.F26: First Meeting POLS 171",
    },
    body:
      "Hi everyone, I write to share some information for our first class meeting on 31 " +
      "August, 1.30pm in Founders 220. Second, we have reading from our first meeting, " +
      "which you can find in the course syllabus here: https://docs.google.com/document/d/1z5",
    account: ACCOUNT,
  };
  assertEquals(transactionalSkip(email), null);
  // It may rank as mildly bulk — that is fine, ranking only orders the sweep.
  assertEquals(bulkScore(email) < 0.5, true);
});

Deno.test("skips genuinely transactional mail", () => {
  const t = (subject: string, body = "") =>
    transactionalSkip({ headers: { from: "x@y.z", to: [ACCOUNT], subject }, body, account: ACCOUNT });

  assertEquals(t("Package placed in locker"), "package/delivery notification");
  assertEquals(t("Security code for your application to ACLU"), "one-time security code");
  assertEquals(t("New sign in to your Haverford Moodle account"), "new sign-in notice");
  assertEquals(t("Accepted: Team meeting @ Mon Sep 1"), "calendar RSVP echo");
  assertEquals(t("Re: anything", "Your code is 483920, valid for 10 minutes"), "one-time passcode");
});

Deno.test("does NOT skip mail that merely looks administrative", () => {
  const t = (subject: string) =>
    transactionalSkip({ headers: { from: "x@y.z", to: [ACCOUNT], subject }, body: "", account: ACCOUNT });

  // A calendar invitation is not an RSVP echo — it implies a commitment.
  assertEquals(t("Invitation: Josue / Ray @ Thu Jul 23, 2026 4:30pm"), null);
  // Athletics admin made the cut in the Aug 20 sweep and should keep making it.
  assertEquals(t("Returning Athlete Medical Paperwork 2026 - Please complete by August 1st"), null);
  assertEquals(t("POLS H171A Lottery Results - Notification (Enrolled)"), null);
});
