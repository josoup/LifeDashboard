// db.ts against a PostgREST test double.
//
// The live project's host is not reachable from every build environment, and
// there is no local Postgres here, so this stub speaks the small slice of
// PostgREST that db.ts actually uses and enforces the same rule the real
// partial unique index does:
//
//   create unique index ... on sources(origin) where kind = 'email'
//
// including returning a body containing 23505 on violation, which is the exact
// string insertSource's race-recovery branch keys on. What this does NOT prove
// is that real PostgREST answers identically — that leg needs one smoke test
// after deploy, and is called out as such in the README.

import { strictEqual, ok as assertOk } from "node:assert/strict";
import {
  DbError,
  findSource,
  insertExtractions,
  insertSource,
  type SourceRow,
  supersedePending,
  updateSource,
} from "./db.ts";

interface Stub {
  cfg: { url: string; key: string };
  sources: Map<string, Record<string, unknown>>;
  extractions: Array<Record<string, unknown>>;
  stop: () => Promise<void>;
  authSeen: string[];
}

function startStub(): Promise<Stub> {
  const sources = new Map<string, Record<string, unknown>>();
  const extractions: Array<Record<string, unknown>> = [];
  const authSeen: string[] = [];
  let n = 0;

  const handler = async (req: Request): Promise<Response> => {
    const url = new URL(req.url);
    const path = url.pathname.replace("/rest/v1/", "");
    authSeen.push(req.headers.get("apikey") ?? "");
    const j = (b: unknown, s = 200) =>
      new Response(JSON.stringify(b), { status: s, headers: { "Content-Type": "application/json" } });

    if (path === "sources" && req.method === "GET") {
      const want = (url.searchParams.get("origin") ?? "").replace(/^eq\./, "");
      const hit = [...sources.values()].find((r) => r.origin === want && r.kind === "email");
      return j(hit ? [{ id: hit.id }] : []);
    }

    if (path === "sources" && req.method === "POST") {
      const row = await req.json() as Record<string, unknown>;
      // The partial unique index, reproduced.
      const clash = [...sources.values()].some(
        (r) => r.origin === row.origin && r.kind === "email" && row.kind === "email",
      );
      if (clash) {
        return new Response(
          JSON.stringify({ code: "23505", message: "duplicate key value violates unique constraint" }),
          { status: 409 },
        );
      }
      const id = `src-${++n}`;
      sources.set(id, { ...row, id });
      return j([{ id }], 201);
    }

    if (path === "sources" && req.method === "PATCH") {
      const id = (url.searchParams.get("id") ?? "").replace(/^eq\./, "");
      const patch = await req.json() as Record<string, unknown>;
      const cur = sources.get(id);
      if (cur) sources.set(id, { ...cur, ...patch });
      return j([]);
    }

    if (path === "extractions" && req.method === "POST") {
      const rows = await req.json() as Array<Record<string, unknown>>;
      extractions.push(...rows);
      return j(rows, 201);
    }

    if (path === "extractions" && req.method === "PATCH") {
      const sid = (url.searchParams.get("source_id") ?? "").replace(/^eq\./, "");
      const patch = await req.json() as Record<string, unknown>;
      for (const e of extractions) {
        if (e.source_id === sid && e.status === "pending") Object.assign(e, patch);
      }
      return j([]);
    }

    return new Response("not found", { status: 404 });
  };

  return new Promise((resolve) => {
    const server = Deno.serve({ port: 0, onListen: ({ port }) => {
      resolve({
        cfg: { url: `http://127.0.0.1:${port}`, key: "test-key" },
        sources, extractions, authSeen,
        stop: () => server.shutdown(),
      });
    } }, handler);
  });
}

const sourceRow = (origin: string): SourceRow => ({
  kind: "email",
  origin,
  title: "First Meeting POLS 171",
  full_text: "body",
  summary: "summary",
  received_at: "2026-08-24T21:00:43Z",
  bulk_score: 0.1,
  intake_status: null,
  intake_note: null,
  linked_uri: "https://docs.google.com/document/d/abc",
});

Deno.test("insertSource creates, then dedupes on the same origin", async () => {
  const s = await startStub();
  try {
    const first = await insertSource(s.cfg, sourceRow("gmail:a@b.c:m1"));
    strictEqual(first.created, true);

    // Re-running the same sweep window must not duplicate. This is the whole
    // reason the migration adds a unique index.
    const second = await insertSource(s.cfg, sourceRow("gmail:a@b.c:m1"));
    strictEqual(second.created, false);
    strictEqual(second.id, first.id);
    strictEqual(s.sources.size, 1);

    const other = await insertSource(s.cfg, sourceRow("gmail:a@b.c:m2"));
    strictEqual(other.created, true);
    strictEqual(s.sources.size, 2);
  } finally {
    await s.stop();
  }
});

Deno.test("insertSource recovers from a 23505 race", async () => {
  const s = await startStub();
  try {
    // Pre-seed as if a concurrent sweep won the race between our SELECT and INSERT.
    s.sources.set("src-existing", { id: "src-existing", origin: "gmail:a@b.c:race", kind: "email" });
    const r = await insertSource(s.cfg, sourceRow("gmail:a@b.c:race"));
    strictEqual(r.created, false);
    strictEqual(r.id, "src-existing");
  } finally {
    await s.stop();
  }
});

Deno.test("findSource returns null for an unseen origin", async () => {
  const s = await startStub();
  try {
    strictEqual(await findSource(s.cfg, "gmail:a@b.c:nope"), null);
  } finally {
    await s.stop();
  }
});

Deno.test("supersedePending only touches this source's pending rows", async () => {
  const s = await startStub();
  try {
    await insertExtractions(s.cfg, [
      { source_id: "s1", type: "task", payload: {}, confidence: 0.5, status: "pending" },
      { source_id: "s1", type: "fact", payload: {}, confidence: 0.5, status: "approved" },
      { source_id: "s2", type: "task", payload: {}, confidence: 0.5, status: "pending" },
    ]);
    await supersedePending(s.cfg, "s1");

    strictEqual(s.extractions[0].status, "superseded");
    // An already-approved row is truth Josue accepted; reprocessing must not undo it.
    strictEqual(s.extractions[1].status, "approved");
    // A different source is none of our business.
    strictEqual(s.extractions[2].status, "pending");
  } finally {
    await s.stop();
  }
});

Deno.test("insertExtractions is a no-op on an empty batch", async () => {
  const s = await startStub();
  try {
    strictEqual(await insertExtractions(s.cfg, []), 0);
    strictEqual(s.authSeen.length, 0, "must not issue a request for zero rows");
  } finally {
    await s.stop();
  }
});

Deno.test("errors surface as DbError with the status", async () => {
  const s = await startStub();
  try {
    let caught: unknown;
    try {
      await updateSource({ ...s.cfg, url: `${s.cfg.url}/nowhere` }, "x", { intake_note: "y" });
    } catch (e) {
      caught = e;
    }
    assertOk(caught instanceof DbError, "expected a DbError");
  } finally {
    await s.stop();
  }
});
