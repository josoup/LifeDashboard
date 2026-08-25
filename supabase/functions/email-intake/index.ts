// email-intake — the contract enforcer for email capture.
//
// Whatever produces the proposals, this function owns the parts that must not
// drift: the `sources` row, dedupe, provenance, validation against the type
// CHECK constraint, and status='pending'. Nothing here writes to cal_events,
// deliverables, people or opportunities. Everything lands in the review queue
// and waits for Josue's sweep.
//
// TWO MODES, one contract:
//
//   propose  (default)  Caller already extracted — `claude -p` on the Mac
//                       against Josue's subscription. Costs nothing per email.
//                       This is the path in use and the path that is verified.
//
//   extract             Function calls the Claude API itself. Runs when the Mac
//                       is asleep; costs credits. Requires ANTHROPIC_API_KEY as
//                       a Supabase secret. Wired but NOT verified against the
//                       live API — see extract.ts.
//
// Both produce byte-identical rows, so switching is a config change and never a
// migration.

import { type Evidence, type Proposal, toRow, validate } from "../_shared/extraction.ts";

/** Email provenance, carried alongside the contract's `quote`/`page`.
 *
 *  `Evidence` in ../_shared/extraction.ts is closed, and widening it there
 *  would be editing another session's contract. These keys are additive at
 *  runtime — jsonb keeps them, `validate()` only constrains `commit` keys, and
 *  a queue card reading quote/page is unaffected. So the widening lives here,
 *  as one named type and one cast, rather than as a change to the contract. */
type EmailEvidence = Evidence & {
  message_id: string;
  from: string;
  link?: string;
};

/** Raised when a supplied proposal fails the shared contract. Carried as a
 *  distinct type so the pre-flight pass can answer 400 for the whole request
 *  rather than filing a caller bug as a per-email runtime error. */
class ContractError extends Error {}

/** Run the authoritative validator and raise on the first bad proposal. */
function checkProposal(raw: unknown, i: number, messageId: string): Proposal {
  const p = raw as Proposal;
  const problems = validate(p);
  if (problems.length) {
    throw new ContractError(`${messageId} proposal[${i}]: ${problems.join("; ")}`);
  }
  return p;
}
import { bulkScore, type EmailHeaders, transactionalSkip } from "./rank.ts";
import { type DbConfig, insertExtractions, insertSource, supersedePending, updateSource } from "./db.ts";
import { extractViaApi } from "./extract.ts";

interface IncomingEmail {
  /** RFC822 / Gmail message id. Combined with `account` to form the origin. */
  message_id: string;
  account: string;
  from: string;
  to?: string[];
  cc?: string[];
  subject: string;
  date?: string;
  body: string;
  list_unsubscribe?: string;
  list_id?: string;
  precedence?: string;
  auto_submitted?: string;
  /** Text of a document the email linked to instead of attaching. */
  linked_text?: string;
  linked_uri?: string;
  /** Pre-extracted proposals (propose mode). */
  proposals?: unknown[];
}

interface IntakeRequest {
  mode?: "propose" | "extract";
  /** Re-extract emails already in `sources`, superseding their pending rows. */
  reprocess?: boolean;
  /** Validate and report without writing. */
  dry_run?: boolean;
  messages: IncomingEmail[];
}

interface PerEmailResult {
  message_id: string;
  subject: string;
  source_id: string | null;
  status: "extracted" | "skipped_transactional" | "already_seen" | "error";
  bulk_score: number;
  proposals: number;
  note?: string;
}

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body, null, 2), {
    status,
    headers: { "Content-Type": "application/json" },
  });

function summarise(body: string, subject: string): string {
  // Deterministic, not model-generated. The model's job is the proposals; a
  // summary that costs a second API call to produce is a summary that stops
  // being written the first time the budget gets tight.
  const flat = body.replace(/\s+/g, " ").trim();
  return flat.length <= 280 ? (flat || subject) : `${flat.slice(0, 277)}...`;
}

function headersOf(m: IncomingEmail): EmailHeaders {
  return {
    from: m.from,
    to: m.to,
    cc: m.cc,
    subject: m.subject,
    listUnsubscribe: m.list_unsubscribe,
    listId: m.list_id,
    precedence: m.precedence,
    autoSubmitted: m.auto_submitted,
  };
}

async function handleEmail(
  m: IncomingEmail,
  req: IntakeRequest,
  cfg: DbConfig,
  apiKey: string | undefined,
): Promise<PerEmailResult> {
  const origin = `gmail:${m.account}:${m.message_id}`;
  const rankInput = { headers: headersOf(m), body: m.body, account: m.account };
  const score = bulkScore(rankInput);
  const base: PerEmailResult = {
    message_id: m.message_id,
    subject: m.subject,
    source_id: null,
    status: "error",
    bulk_score: score,
    proposals: 0,
  };

  const skip = transactionalSkip(rankInput);

  if (req.dry_run) {
    return {
      ...base,
      status: skip ? "skipped_transactional" : "extracted",
      proposals: skip ? 0 : (m.proposals?.length ?? 0),
      note: skip ?? undefined,
    };
  }

  // The source row is written even for skipped mail. Over-capture is only
  // trustworthy if the things it declined to read are still findable.
  const { id, created } = await insertSource(cfg, {
    kind: "email",
    origin,
    title: m.subject || "(no subject)",
    full_text: m.linked_text ? `${m.body}\n\n--- linked: ${m.linked_uri} ---\n${m.linked_text}` : m.body,
    summary: summarise(m.body, m.subject),
    received_at: m.date ?? null,
    bulk_score: score,
    intake_status: skip ? "skipped_transactional" : null,
    intake_note: skip,
    linked_uri: m.linked_uri ?? null,
  });

  if (!created && !req.reprocess) {
    return { ...base, source_id: id, status: "already_seen", note: "origin already in sources" };
  }
  if (!created && req.reprocess) await supersedePending(cfg, id);

  if (skip) return { ...base, source_id: id, status: "skipped_transactional", note: skip };

  let proposals: Proposal[];
  try {
    if ((req.mode ?? "propose") === "extract") {
      if (!apiKey) throw new Error("mode=extract requires the ANTHROPIC_API_KEY secret");
      const out = await extractViaApi({
        from: m.from,
        to: m.to,
        subject: m.subject,
        date: m.date,
        body: m.body,
        linkedText: m.linked_text,
        linkedUri: m.linked_uri,
        bulkScore: score,
      }, { apiKey });
      proposals = out.proposals;
    } else {
      // Already validated in the pre-flight pass; re-read rather than re-checked.
      proposals = (m.proposals ?? []) as Proposal[];
    }
  } catch (e) {
    // A contract violation is the caller's bug and belongs to the whole request,
    // not to this one email. Pre-flight should have caught it; if it somehow
    // reaches here, let it out rather than filing it as a per-email runtime error.
    if (e instanceof ContractError) throw e;
    const note = e instanceof Error ? e.message : String(e);
    await updateSource(cfg, id, { intake_status: "error", intake_note: note });
    return { ...base, source_id: id, status: "error", note };
  }

  // Stamp provenance onto every proposal. Not left to the extractor: a model
  // that forgets the message id produces a row that cannot answer "where did
  // you get this?", and SPEC calls that non-negotiable. These keys sit
  // alongside the contract's quote/page — a queue card reading those two is
  // unaffected, and page stays null for email.
  const rows = proposals.map((p) => {
    const evidence: EmailEvidence = {
      ...p.evidence,
      message_id: m.message_id,
      from: m.from,
      ...(m.linked_uri ? { link: m.linked_uri } : {}),
    };
    return toRow({ ...p, evidence }, id);
  });

  const written = await insertExtractions(cfg, rows);
  await updateSource(cfg, id, { intake_status: "extracted", intake_note: null });
  return { ...base, source_id: id, status: "extracted", proposals: written };
}

/** The handler, exported so the whole flow can be integration-tested. Deno.serve
 *  is only called when this module is the entrypoint. */
export async function handleRequest(request: Request): Promise<Response> {
  if (request.method !== "POST") return json({ error: "POST only" }, 405);

  // This endpoint can spend money (mode=extract) and writes to the review
  // queue, so it carries its own shared secret. That is unrelated to the
  // wide-open RLS on the tables, which is a known accepted state for now and
  // deliberately not touched here.
  const expected = Deno.env.get("INTAKE_SHARED_SECRET");
  if (expected) {
    const got = (request.headers.get("Authorization") ?? "").replace(/^Bearer\s+/i, "");
    if (got !== expected) return json({ error: "unauthorized" }, 401);
  }

  const url = Deno.env.get("SUPABASE_URL");
  const key = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? Deno.env.get("SUPABASE_ANON_KEY");
  if (!url || !key) return json({ error: "SUPABASE_URL / key not configured" }, 500);
  const cfg: DbConfig = { url, key };

  let req: IntakeRequest;
  try {
    req = await request.json();
  } catch {
    return json({ error: "body must be JSON" }, 400);
  }
  if (!Array.isArray(req.messages)) return json({ error: "messages must be an array" }, 400);

  for (const m of req.messages) {
    if (!m?.message_id || !m?.account) {
      return json({ error: "each message needs message_id and account" }, 400);
    }
  }

  // Pre-flight. Every supplied proposal in the batch is validated BEFORE
  // anything is written, so a malformed payload is a clean 400 rather than a
  // batch that is half in the database and half rejected. Cheap: this is pure
  // in-memory validation over a payload already in hand.
  if ((req.mode ?? "propose") === "propose") {
    for (const m of req.messages) {
      try {
        (m.proposals ?? []).forEach((p, i) => checkProposal(p, i, m.message_id));
      } catch (e) {
        if (e instanceof ContractError) {
          return json({ error: e.message }, 400);
        }
        throw e;
      }
    }
  }

  const apiKey = Deno.env.get("ANTHROPIC_API_KEY");
  const results: PerEmailResult[] = [];

  for (const m of req.messages) {
    try {
      results.push(await handleEmail(m, req, cfg, apiKey));
    } catch (e) {
      // A contract violation is the caller's bug and worth a 400 rather than a
      // half-written batch reported as success.
      if (e instanceof ContractError) return json({ error: e.message }, 400);
      results.push({
        message_id: m.message_id,
        subject: m.subject ?? "",
        source_id: null,
        status: "error",
        bulk_score: 0,
        proposals: 0,
        note: e instanceof Error ? e.message : String(e),
      });
    }
  }

  const tally = (s: PerEmailResult["status"]) => results.filter((r) => r.status === s).length;
  return json({
    mode: req.mode ?? "propose",
    dry_run: req.dry_run ?? false,
    seen: results.length,
    extracted: tally("extracted"),
    skipped_transactional: tally("skipped_transactional"),
    already_seen: tally("already_seen"),
    errors: tally("error"),
    proposals_written: results.reduce((n, r) => n + r.proposals, 0),
    results,
  });
}

if (import.meta.main) Deno.serve(handleRequest);
