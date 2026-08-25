// The extractions contract.
//
// This shape is NOT ours. It is the payload envelope the syllabus/document
// intake session established, read back off the live `extractions` table on
// 2026-08-25 (source "SAMPLE — MATH H215A syllabus", 8 rows, all 8 types).
// We consume it; we do not change it. If it needs to change, that is a
// conversation with that session, not an edit here.
//
//   { v, title, commit{...}, detail, assumed[], evidence{page, quote} }
//
// One additive extension, documented so it reads as deliberate rather than
// drift: email evidence carries `message_id`, `from` and `link` alongside
// `page`/`quote`. A renderer keyed on page/quote is unaffected — it sees the
// same two fields it already reads, and `page` stays null for email.

/** The eight values `extractions.type` is CHECK-constrained to. A ninth is a 400. */
export const EXTRACTION_TYPES = [
  "commitment",
  "deliverable",
  "task",
  "opportunity",
  "person",
  "fact",
  "idea",
  "change",
] as const;

export type ExtractionType = (typeof EXTRACTION_TYPES)[number];

export interface Evidence {
  /** Null for email. Present so the queue renderer's page/quote path is unchanged. */
  page: number | null;
  /** Verbatim span from the source. A proposal with no quote cannot be checked. */
  quote: string;
  /** Additive, email-only: the RFC822 message this came from. */
  message_id?: string;
  /** Additive, email-only: sender, so the sweep can judge the claim's weight. */
  from?: string;
  /** Additive, email-only: set when the payload was behind a link, not in the body. */
  link?: string;
}

export interface Proposal {
  v: 1;
  type: ExtractionType;
  /** One scannable line. This IS the queue row — terse beats complete. */
  title: string;
  /** Typed fields for this type. Shape varies by type; the queue reads what it knows. */
  commit: Record<string, unknown>;
  /** One clause of context, or null. Not a paragraph. */
  detail: string | null;
  /** Field names in `commit` the model inferred rather than read. Never silently. */
  assumed: string[];
  evidence: Evidence;
  /** 0..1. Drives queue ordering, never admission. */
  confidence: number;
}

export class ContractError extends Error {}

const isObj = (v: unknown): v is Record<string, unknown> =>
  typeof v === "object" && v !== null && !Array.isArray(v);

/**
 * Validate one proposal from an untrusted extractor.
 *
 * Deliberately strict about the two things the database will reject anyway —
 * `type` and the 0-1 confidence range — so a bad batch fails here with a
 * readable message instead of as a Postgres CHECK violation halfway through
 * an insert. `commit` is intentionally NOT schema-checked per type: the
 * taxonomy is described in SPEC as open and growing, and rejecting an
 * unfamiliar field would make this function the thing that stops it growing.
 */
export function validateProposal(raw: unknown, i: number): Proposal {
  const at = `proposal[${i}]`;
  if (!isObj(raw)) throw new ContractError(`${at}: not an object`);

  const type = raw.type;
  if (typeof type !== "string" || !EXTRACTION_TYPES.includes(type as ExtractionType)) {
    throw new ContractError(
      `${at}: type ${JSON.stringify(type)} is not one of ${EXTRACTION_TYPES.join(", ")}`,
    );
  }

  const title = raw.title;
  if (typeof title !== "string" || title.trim() === "") {
    throw new ContractError(`${at}: title must be a non-empty string`);
  }

  const confidence = raw.confidence;
  if (typeof confidence !== "number" || !Number.isFinite(confidence) ||
      confidence < 0 || confidence > 1) {
    throw new ContractError(`${at}: confidence must be a number in 0..1, got ${confidence}`);
  }

  if (!isObj(raw.commit)) throw new ContractError(`${at}: commit must be an object`);

  if (!isObj(raw.evidence)) throw new ContractError(`${at}: evidence must be an object`);
  const quote = (raw.evidence as Record<string, unknown>).quote;
  if (typeof quote !== "string" || quote.trim() === "") {
    // Provenance is principle 1 in SPEC. A proposal that cannot point at the
    // text it came from is exactly the thing that makes over-capture untrustworthy.
    throw new ContractError(`${at}: evidence.quote is required and must be non-empty`);
  }

  const assumed = raw.assumed ?? [];
  if (!Array.isArray(assumed) || assumed.some((a) => typeof a !== "string")) {
    throw new ContractError(`${at}: assumed must be an array of strings`);
  }

  const detail = raw.detail ?? null;
  if (detail !== null && typeof detail !== "string") {
    throw new ContractError(`${at}: detail must be a string or null`);
  }

  const ev = raw.evidence as Record<string, unknown>;
  return {
    v: 1,
    type: type as ExtractionType,
    title: title.trim(),
    commit: raw.commit as Record<string, unknown>,
    detail,
    assumed: assumed as string[],
    evidence: {
      page: typeof ev.page === "number" ? ev.page : null,
      quote: quote.trim(),
      ...(typeof ev.message_id === "string" ? { message_id: ev.message_id } : {}),
      ...(typeof ev.from === "string" ? { from: ev.from } : {}),
      ...(typeof ev.link === "string" ? { link: ev.link } : {}),
    },
    // Round to the numeric(3,2) the column actually stores, so what we send is
    // what comes back. Otherwise 0.615 silently becomes 0.62 on read and a
    // confidence-ordered queue looks like it is lying.
    confidence: Math.round(confidence * 100) / 100,
  };
}

/** The row shape written to `extractions`. `status` is always pending — nothing
 *  this function produces is truth, and only Josue's sweep can promote it. */
export function toExtractionRow(p: Proposal, sourceId: string) {
  const { type, confidence, ...payload } = p;
  return {
    source_id: sourceId,
    type,
    payload,
    confidence,
    status: "pending" as const,
  };
}
