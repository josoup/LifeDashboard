// Thin PostgREST client.
//
// Deliberately not supabase-js. The one write that matters here — "insert this
// source unless we already have it" — sits on a PARTIAL unique index
// (`... on sources(origin) where kind = 'email'`), and PostgREST's `on_conflict`
// parameter cannot express an index predicate, so a genuine upsert is not
// available. Doing select-then-insert-and-catch-23505 explicitly is clearer
// than a library call that quietly does not mean what it looks like.

export class DbError extends Error {
  constructor(msg: string, readonly status: number, readonly body: string) {
    super(msg);
  }
}

export interface DbConfig {
  url: string;
  key: string;
}

/** Postgres unique_violation. */
const UNIQUE_VIOLATION = "23505";

async function rest(
  cfg: DbConfig,
  path: string,
  init: RequestInit & { prefer?: string } = {},
): Promise<Response> {
  const { prefer, ...rest } = init;
  return await fetch(`${cfg.url}/rest/v1/${path}`, {
    ...rest,
    headers: {
      apikey: cfg.key,
      Authorization: `Bearer ${cfg.key}`,
      "Content-Type": "application/json",
      ...(prefer ? { Prefer: prefer } : {}),
      ...(rest.headers ?? {}),
    },
  });
}

async function readJson(res: Response, what: string): Promise<unknown> {
  const text = await res.text();
  if (!res.ok) throw new DbError(`${what} failed: ${res.status}`, res.status, text);
  return text ? JSON.parse(text) : null;
}

export interface SourceRow {
  kind: "email";
  origin: string;
  title: string;
  full_text: string;
  summary: string | null;
  received_at: string | null;
  bulk_score: number | null;
  intake_status: "extracted" | "skipped_transactional" | "error" | null;
  intake_note: string | null;
  linked_uri: string | null;
}

/** Returns the existing source id for this origin, or null. */
export async function findSource(cfg: DbConfig, origin: string): Promise<string | null> {
  const q = `sources?select=id&kind=eq.email&origin=eq.${encodeURIComponent(origin)}&limit=1`;
  const rows = await readJson(await rest(cfg, q), "findSource") as Array<{ id: string }>;
  return rows?.[0]?.id ?? null;
}

export interface InsertedSource {
  id: string;
  /** False when this origin was already in `sources` — the sweep has seen it before. */
  created: boolean;
}

/**
 * Insert a source, or return the existing one for the same origin.
 * Idempotent: re-running the same sweep window produces no duplicates.
 */
export async function insertSource(cfg: DbConfig, row: SourceRow): Promise<InsertedSource> {
  const existing = await findSource(cfg, row.origin);
  if (existing) return { id: existing, created: false };

  const res = await rest(cfg, "sources", {
    method: "POST",
    body: JSON.stringify(row),
    prefer: "return=representation",
  });

  if (!res.ok) {
    const body = await res.text();
    // Lost a race with a concurrent sweep; the other writer's row is just as good.
    if (body.includes(UNIQUE_VIOLATION)) {
      const id = await findSource(cfg, row.origin);
      if (id) return { id, created: false };
    }
    throw new DbError(`insertSource failed: ${res.status}`, res.status, body);
  }

  const rows = await res.json() as Array<{ id: string }>;
  return { id: rows[0].id, created: true };
}

export async function updateSource(
  cfg: DbConfig,
  id: string,
  patch: Partial<SourceRow>,
): Promise<void> {
  const res = await rest(cfg, `sources?id=eq.${id}`, {
    method: "PATCH",
    body: JSON.stringify(patch),
  });
  await readJson(res, "updateSource");
}

/** Replace this source's pending proposals. Used when reprocessing an email:
 *  superseding rather than deleting keeps the audit trail, and `superseded` is
 *  already one of the four values `extractions.status` allows. */
export async function supersedePending(cfg: DbConfig, sourceId: string): Promise<void> {
  const res = await rest(cfg, `extractions?source_id=eq.${sourceId}&status=eq.pending`, {
    method: "PATCH",
    body: JSON.stringify({ status: "superseded", reviewed_at: new Date().toISOString() }),
  });
  await readJson(res, "supersedePending");
}

export async function insertExtractions(
  cfg: DbConfig,
  rows: Array<Record<string, unknown>>,
): Promise<number> {
  if (rows.length === 0) return 0;
  const res = await rest(cfg, "extractions", {
    method: "POST",
    body: JSON.stringify(rows),
    prefer: "return=representation",
  });
  const out = await readJson(res, "insertExtractions") as unknown[];
  return out?.length ?? 0;
}
