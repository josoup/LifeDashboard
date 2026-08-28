// Ranking and the transactional short-circuit. Proposal validation is not
// tested here — it belongs to ../_shared/extraction.ts and its own suite.
//
// node:assert is built into Deno — no registry fetch, so the suite runs in a
// sandbox with no network and in CI without a warm module cache.
import { strictEqual as assertEquals } from "node:assert/strict";

import { bulkScore, transactionalSkip } from "./rank.ts";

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
