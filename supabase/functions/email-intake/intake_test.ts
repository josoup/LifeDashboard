// Whole-flow test: a real email in, rows out, against the PostgREST double.
//
// The fixture is the actual POLS H171A message from Josue's inbox on
// 2026-08-24 — the no-reply Moodle digest whose syllabus lived behind a Google
// Docs link. It is here because it is the email this design nearly missed.

import { strictEqual, ok as assertOk } from "node:assert/strict";
import { handleRequest } from "./index.ts";

const ACCOUNT = "jlaurore@haverford.edu";
const SECRET = "test-secret";

interface Stub {
  url: string;
  sources: Map<string, Record<string, unknown>>;
  extractions: Array<Record<string, unknown>>;
  stop: () => Promise<void>;
}

function startStub(): Promise<Stub> {
  const sources = new Map<string, Record<string, unknown>>();
  const extractions: Array<Record<string, unknown>> = [];
  let n = 0;
  const handler = async (req: Request): Promise<Response> => {
    const url = new URL(req.url);
    const path = url.pathname.replace("/rest/v1/", "");
    const j = (b: unknown, s = 200) =>
      new Response(JSON.stringify(b), { status: s, headers: { "Content-Type": "application/json" } });

    if (path === "sources" && req.method === "GET") {
      const want = (url.searchParams.get("origin") ?? "").replace(/^eq\./, "");
      const hit = [...sources.values()].find((r) => r.origin === want && r.kind === "email");
      return j(hit ? [{ id: hit.id }] : []);
    }
    if (path === "sources" && req.method === "POST") {
      const row = await req.json() as Record<string, unknown>;
      if ([...sources.values()].some((r) => r.origin === row.origin && r.kind === "email")) {
        return new Response(JSON.stringify({ code: "23505" }), { status: 409 });
      }
      const id = `src-${++n}`;
      sources.set(id, { ...row, id });
      return j([{ id }], 201);
    }
    if (path === "sources" && req.method === "PATCH") {
      const id = (url.searchParams.get("id") ?? "").replace(/^eq\./, "");
      const cur = sources.get(id);
      if (cur) sources.set(id, { ...cur, ...(await req.json()) });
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
      resolve({ url: `http://127.0.0.1:${port}`, sources, extractions, stop: () => server.shutdown() });
    } }, handler);
  });
}

async function withStub(fn: (s: Stub) => Promise<void>) {
  const s = await startStub();
  Deno.env.set("SUPABASE_URL", s.url);
  Deno.env.set("SUPABASE_ANON_KEY", "test-key");
  Deno.env.set("INTAKE_SHARED_SECRET", SECRET);
  try {
    await fn(s);
  } finally {
    await s.stop();
  }
}

const post = (body: unknown, token: string | null = SECRET) =>
  handleRequest(new Request("http://localhost/email-intake", {
    method: "POST",
    headers: {
      "Content-Type": "application/json",
      ...(token ? { Authorization: `Bearer ${token}` } : {}),
    },
    body: JSON.stringify(body),
  }));

const POLS171 = {
  message_id: "1a035935bc1dc6d9",
  account: ACCOUNT,
  from: "noreply@haverford.edu",
  to: [ACCOUNT],
  subject: "POLSH171A01.F26: First Meeting POLS 171",
  date: "2026-08-24T21:00:43Z",
  body: "Hi everyone, I write to share some information for our first class meeting on 31 " +
    "August, 1.30pm in Founders 220. Second, we have reading from our first meeting, which " +
    "you can find in the course syllabus here: https://docs.google.com/document/d/1z5A3sR5",
  linked_uri: "https://docs.google.com/document/d/1z5A3sR5/edit",
  linked_text: "Political Science 171 ... First Paper due Friday, 2 October.",
  proposals: [{
    type: "deliverable",
    title: "POLS H171A first paper due Fri 2 Oct",
    // commit mirrors the deliverables columns, per docs/EXTRACTIONS.md — kind
    // from DELIVERABLE_KINDS, course_code never a uuid, weight/est_hours as the
    // table names them.
    commit: {
      title: "First paper",
      kind: "paper",
      course_code: "POLS H171A",
      due_at: "2026-10-02T23:59:00Z",
      weight: 30,
      est_hours: 12,
    },
    detail: "7 pages, submitted by email",
    assumed: ["est_hours"],
    evidence: { page: null, quote: "First Paper due Friday, 2 October." },
    confidence: 0.95,
  }],
};

Deno.test("writes a source and its proposals, then dedupes on re-run", async () => {
  await withStub(async (s) => {
    const first = await (await post({ mode: "propose", messages: [POLS171] })).json();
    strictEqual(first.extracted, 1);
    strictEqual(first.proposals_written, 1);
    strictEqual(s.sources.size, 1);

    const src = [...s.sources.values()][0];
    strictEqual(src.origin, `gmail:${ACCOUNT}:1a035935bc1dc6d9`);
    strictEqual(src.intake_status, "extracted");
    // The followed link is recorded, not just the body it was mentioned in.
    strictEqual(src.linked_uri, "https://docs.google.com/document/d/1z5A3sR5/edit");
    assertOk(String(src.full_text).includes("First Paper due Friday"),
      "linked document text must be stored with the source");

    const row = s.extractions[0];
    strictEqual(row.status, "pending");
    strictEqual(row.type, "deliverable");
    strictEqual(row.confidence, 0.95);
    // Provenance is stamped by the function, never trusted to the extractor.
    const ev = (row.payload as { evidence: Record<string, string> }).evidence;
    strictEqual(ev.message_id, "1a035935bc1dc6d9");
    strictEqual(ev.from, "noreply@haverford.edu");
    strictEqual(ev.link, "https://docs.google.com/document/d/1z5A3sR5/edit");

    // Second sweep of the same window: no duplicate source, no duplicate rows.
    const again = await (await post({ mode: "propose", messages: [POLS171] })).json();
    strictEqual(again.already_seen, 1);
    strictEqual(again.proposals_written, 0);
    strictEqual(s.sources.size, 1);
    strictEqual(s.extractions.length, 1);
  });
});

Deno.test("reprocess supersedes rather than duplicating", async () => {
  await withStub(async (s) => {
    await post({ mode: "propose", messages: [POLS171] });
    await post({ mode: "propose", reprocess: true, messages: [POLS171] });
    strictEqual(s.sources.size, 1);
    strictEqual(s.extractions.length, 2);
    strictEqual(s.extractions[0].status, "superseded");
    strictEqual(s.extractions[1].status, "pending");
  });
});

Deno.test("transactional mail still gets a source row, with a reason", async () => {
  await withStub(async (s) => {
    const res = await (await post({ mode: "propose", messages: [{
      message_id: "pkg-1", account: ACCOUNT, from: "no-reply@pb.com", to: [ACCOUNT],
      subject: "Package placed in locker", body: "Your package has arrived.", proposals: [],
    }] })).json();

    strictEqual(res.skipped_transactional, 1);
    // Nothing vanishes silently: the row exists and says why it was skipped.
    strictEqual(s.sources.size, 1);
    const src = [...s.sources.values()][0];
    strictEqual(src.intake_status, "skipped_transactional");
    strictEqual(src.intake_note, "package/delivery notification");
    strictEqual(s.extractions.length, 0);
  });
});

Deno.test("a bad proposal is a 400, not a half-written batch", async () => {
  await withStub(async (s) => {
    const res = await post({
      mode: "propose",
      messages: [{ ...POLS171, proposals: [{ ...POLS171.proposals[0], type: "reminder" }] }],
    });
    strictEqual(res.status, 400);
    strictEqual(s.extractions.length, 0);
  });
});

Deno.test("rejects a wrong or missing shared secret", async () => {
  await withStub(async () => {
    strictEqual((await post({ messages: [] }, "wrong")).status, 401);
    strictEqual((await post({ messages: [] }, null)).status, 401);
  });
});

Deno.test("dry_run validates and writes nothing", async () => {
  await withStub(async (s) => {
    const res = await (await post({ mode: "propose", dry_run: true, messages: [POLS171] })).json();
    strictEqual(res.proposals_written, 1);
    strictEqual(s.sources.size, 0);
    strictEqual(s.extractions.length, 0);
  });
});
