// Bulk ranking and the transactional short-circuit.
//
// THE GOVERNING RULE, from SPEC: "Bulk senders aren't blocked, just ranked
// down." Nothing in this file may prevent an email reaching the extractor on
// the grounds that it looks like bulk mail. `bulkScore` produces a number for
// ORDERING the review queue and nothing else.
//
// The reason is not abstract. The single highest-value email in Josue's actual
// inbox on 2026-08-25 — the POLS H171A syllabus, the only real syllabus he had
// — arrived from `noreply@haverford.edu`, a Moodle forum-digest robot, with no
// attachment and the word "syllabus" appearing once mid-paragraph. Every
// instinct that says "no-reply address, bulk digest, skip it" would have thrown
// away the most useful thing in the mailbox. So sender shape is a RANKING
// signal here and never an admission test.

export interface EmailHeaders {
  from: string;
  to?: string[];
  cc?: string[];
  subject: string;
  listUnsubscribe?: string;
  listId?: string;
  precedence?: string;
  autoSubmitted?: string;
}

export interface RankInput {
  headers: EmailHeaders;
  body: string;
  /** The mailbox being swept, so "addressed directly to me" can be judged. */
  account: string;
}

/**
 * 0..1, higher = more bulk-like = sorts lower in the sweep.
 *
 * Weights are deliberately gentle and additive rather than a hard classifier:
 * this number decides what Josue reads third versus tenth, not what exists.
 */
export function bulkScore({ headers, account }: RankInput): number {
  let score = 0;

  if (headers.listUnsubscribe) score += 0.3;
  if (headers.listId) score += 0.2;

  const precedence = (headers.precedence ?? "").toLowerCase();
  if (precedence === "bulk" || precedence === "list" || precedence === "junk") score += 0.2;

  if ((headers.autoSubmitted ?? "").toLowerCase().startsWith("auto-")) score += 0.1;

  // Addressed to a list rather than to Josue. `undisclosed-recipients` and
  // bcc-blasts land here too, which is right — they are announcements.
  const recipients = [...(headers.to ?? []), ...(headers.cc ?? [])].map((r) => r.toLowerCase());
  const directlyAddressed = recipients.some((r) => r.includes(account.toLowerCase()));
  if (!directlyAddressed) score += 0.2;

  // A big cc pile is a broadcast even when he is on it by name.
  if (recipients.length > 15) score += 0.15;
  else if (recipients.length > 5) score += 0.05;

  // Being written to personally by a human is the strongest counter-signal.
  if (directlyAddressed && recipients.length === 1) score -= 0.2;

  return Math.max(0, Math.min(1, Math.round(score * 100) / 100));
}

/**
 * The ONE case an email may skip extraction.
 *
 * SPEC permits this precisely once: "Everything that isn't obviously
 * transactional gets read." So the bar here is *obviously* — machine-generated
 * mail with no informational half at all. Every pattern below is matched on
 * SUBJECT AND BODY SHAPE, never on the sender being a no-reply or bulk address,
 * for the reason in this file's header comment.
 *
 * A skipped email still gets a `sources` row with intake_status =
 * 'skipped_transactional' and the matched reason in intake_note. Nothing is
 * dropped silently; the short-circuit stays auditable and can be measured
 * against what it should have caught.
 *
 * Returns the reason string when it matches, or null to extract normally.
 */
export function transactionalSkip({ headers, body }: RankInput): string | null {
  const subject = headers.subject.toLowerCase();
  const head = body.slice(0, 900).toLowerCase();

  // `where` is explicit per rule and matters. A subject line is the email's own
  // description of itself, so a subject match is a strong signal. A body match
  // is much weaker — "tracking number" can appear inside a real message — so
  // only the unambiguous one-time-code patterns are allowed to fire on body
  // text, and only within the opening ~900 characters.
  const rules: Array<{ reason: string; re: RegExp; where: "subject" | "both" }> = [
    // One-time codes. Useless the moment they are read, and they expire.
    {
      reason: "one-time security code",
      re: /\b(security|verification|confirmation|one[- ]time|2fa|otp)\s+code\b/,
      where: "both",
    },
    {
      reason: "one-time passcode",
      re: /\byour\s+(code|passcode|pin)\s+is\b/,
      where: "both",
    },
    {
      reason: "password reset",
      re: /\b(password reset|reset your password|forgot your password)\b/,
      where: "subject",
    },
    // Sign-in notices. Pure noise; the account is his and he was the one signing in.
    {
      reason: "new sign-in notice",
      re: /\bnew sign[- ]?in\b|\bsign[- ]?in from a new (device|location)\b/,
      where: "subject",
    },
    // Parcel lockers. Josue's inbox had five in one thread on Aug 24 alone.
    {
      reason: "package/delivery notification",
      re: /\bpackage (is ready|placed|has arrived)\b|\bready for pickup\b|\bout for delivery\b/,
      where: "subject",
    },
    // Delivery-status and vacation robots.
    {
      reason: "automatic reply",
      re: /\b(out of office|automatic reply|autoreply)\b/,
      where: "subject",
    },
    {
      reason: "mail delivery failure",
      re: /\b(undeliverable|delivery status notification|mail delivery (failed|subsystem))\b/,
      where: "subject",
    },
  ];

  for (const { reason, re, where } of rules) {
    if (re.test(subject)) return reason;
    if (where === "both" && re.test(head)) return reason;
  }

  // Calendar method replies (someone accepted/declined). The invitation itself
  // is NOT transactional and must still be read — only the RSVP echo is skipped.
  if (/^(accepted|declined|tentative):/i.test(headers.subject.trim())) {
    return "calendar RSVP echo";
  }

  return null;
}
