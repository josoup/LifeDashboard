#!/usr/bin/env node
// Email intake, Mac side.
//
// Runs extraction through `claude -p` against Josue's Claude subscription
// rather than the Anthropic API, so a weekly sweep of a few hundred emails
// costs nothing beyond the subscription he already pays for. Finished
// proposals are POSTed to the email-intake edge function, which owns dedupe,
// validation and the writes.
//
// Node is not an extra dependency: Claude Code itself requires it, so if
// `claude -p` runs, this runs.
//
//   ./intake.mjs --fetch 'newer_than:7d -in:sent'   # Gmail via Claude's connector
//   ./intake.mjs --file messages.json               # a file you already have
//   ./intake.mjs --file messages.json --dry-run     # validate, write nothing
//
// Env:
//   INTAKE_URL             https://<ref>.supabase.co/functions/v1/email-intake
//   INTAKE_SHARED_SECRET   must match the function's secret
//   INTAKE_ACCOUNT         mailbox being swept, e.g. jlaurore@haverford.edu

import { execFile } from "node:child_process";
import { readFile } from "node:fs/promises";
import { promisify } from "node:util";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const execFileAsync = promisify(execFile);
const HERE = dirname(fileURLToPath(import.meta.url));
const MODEL = "claude-opus-5";

// `claude -p` can sit for a while on a long syllabus. Generous per-call ceiling;
// the sweep is weekly and unattended, so finishing matters more than being fast.
const CALL_TIMEOUT_MS = 10 * 60 * 1000;
const MAX_BUFFER = 32 * 1024 * 1024;

function arg(name, fallback = null) {
  const i = process.argv.indexOf(`--${name}`);
  if (i === -1) return fallback;
  const next = process.argv[i + 1];
  return next && !next.startsWith("--") ? next : true;
}

const log = (...a) => console.error("[intake]", ...a);

/** One headless Claude call with tools off. Extraction needs no tools, and
 *  leaving them on invites the model to go wandering mid-sweep. */
async function claude(prompt, { systemPromptFile, tools = "", timeout = CALL_TIMEOUT_MS } = {}) {
  const args = ["-p", "--model", MODEL, "--output-format", "json"];
  if (tools !== null) args.push("--tools", tools);
  if (systemPromptFile) args.push("--append-system-prompt-file", systemPromptFile);

  const { stdout } = await execFileAsync("claude", [...args, prompt], {
    timeout,
    maxBuffer: MAX_BUFFER,
  });

  // --output-format json wraps the reply in a result envelope.
  let envelope;
  try {
    envelope = JSON.parse(stdout);
  } catch {
    return stdout;
  }
  if (envelope.is_error) throw new Error(`claude reported an error: ${envelope.result ?? "?"}`);
  return envelope.result ?? "";
}

/** Pull the first JSON object out of a reply, tolerating a stray fence.
 *  `claude -p` has no constrained decoding, so this is where we absorb the
 *  difference from the API path's schema-enforced output. */
function parseJsonObject(text) {
  const trimmed = String(text).trim().replace(/^```(?:json)?\s*/i, "").replace(/\s*```$/, "");
  try {
    return JSON.parse(trimmed);
  } catch {
    const start = trimmed.indexOf("{");
    const end = trimmed.lastIndexOf("}");
    if (start === -1 || end <= start) throw new Error(`no JSON object in reply: ${trimmed.slice(0, 300)}`);
    return JSON.parse(trimmed.slice(start, end + 1));
  }
}

const FETCH_PROMPT = (query, account) => `
Search ${account}'s Gmail with this exact query: ${query}

For every matching message, read the full thread so you have the real body, not
just the preview snippet. If a message links to a Google Doc, Drive file or
Sheet that looks like course material, a schedule or a document the sender
expects to be read, follow the link and include its extracted text.

Return ONLY a JSON object:
{"messages":[{
  "message_id": "<gmail message id>",
  "account": "${account}",
  "from": "...", "to": ["..."], "cc": ["..."],
  "subject": "...", "date": "<ISO 8601>",
  "body": "<plain text body>",
  "list_unsubscribe": "<header if present, else omit>",
  "list_id": "<header if present, else omit>",
  "linked_uri": "<url followed, if any>",
  "linked_text": "<extracted text of that document, if any>"
}]}

Include EVERY match. Do not filter on whether it looks important — that
judgement happens later. No preamble, no markdown fence.
`.trim();

async function fetchMessages(query, account) {
  log(`fetching: ${query}`);
  // Tools stay ON here — this call is the one that needs Gmail and Drive.
  const reply = await claude(FETCH_PROMPT(query, account), { tools: null });
  const { messages } = parseJsonObject(reply);
  if (!Array.isArray(messages)) throw new Error("fetch did not return a messages array");
  log(`fetched ${messages.length} message(s)`);
  return messages;
}

function renderEmail(m) {
  const clip = (s, n) =>
    !s ? "" : s.length <= n ? s : `${s.slice(0, n)}\n[... truncated, ${s.length - n} more characters ...]`;
  const parts = [
    `From: ${m.from}`,
    m.to?.length ? `To: ${m.to.join(", ")}` : null,
    m.date ? `Date: ${m.date}` : null,
    `Subject: ${m.subject}`,
    "",
    clip(m.body ?? "", 12000),
  ].filter(Boolean);
  if (m.linked_text) {
    parts.push(
      "",
      `--- Linked document (${m.linked_uri ?? "unknown URI"}), followed from the email above ---`,
      clip(m.linked_text, 36000),
    );
  }
  return parts.join("\n");
}

async function extractOne(m, systemPromptFile) {
  const prompt =
    `${renderEmail(m)}\n\n` +
    `Return ONLY: {"proposals":[...]} — an array of proposal objects as specified. ` +
    `Return {"proposals":[]} if this email implies nothing worth capturing.`;

  // One retry. A malformed reply is usually a one-off formatting slip, and a
  // single retry costs a few seconds; looping would burn subscription limits
  // on an email that is never going to parse.
  for (let attempt = 1; attempt <= 2; attempt++) {
    try {
      const parsed = parseJsonObject(await claude(prompt, { systemPromptFile }));
      if (!Array.isArray(parsed.proposals)) throw new Error("no proposals array");
      return parsed.proposals;
    } catch (e) {
      if (attempt === 2) throw e;
      log(`  reply did not parse (${e.message}); retrying once`);
    }
  }
}

async function main() {
  const account = process.env.INTAKE_ACCOUNT ?? arg("account");
  if (!account) throw new Error("set INTAKE_ACCOUNT or pass --account");

  const file = arg("file");
  const query = arg("fetch");
  const dryRun = arg("dry-run") === true;
  const reprocess = arg("reprocess") === true;

  const messages = file
    ? JSON.parse(await readFile(file, "utf8")).messages ?? JSON.parse(await readFile(file, "utf8"))
    : await fetchMessages(query || "newer_than:7d -in:sent", account);

  const systemPromptFile = join(HERE, "prompt.txt");
  const out = [];

  for (const [i, m] of messages.entries()) {
    const label = `${i + 1}/${messages.length} ${String(m.subject ?? "").slice(0, 60)}`;
    try {
      const proposals = await extractOne(m, systemPromptFile);
      log(`  ${label} -> ${proposals.length} proposal(s)`);
      out.push({ ...m, account: m.account ?? account, proposals });
    } catch (e) {
      // Keep the message. The function still writes its sources row and marks
      // it intake_status='error', so a failed extraction is visible rather
      // than a silent hole in the week.
      log(`  ${label} -> EXTRACTION FAILED: ${e.message}`);
      out.push({ ...m, account: m.account ?? account, proposals: [] , _extract_error: e.message });
    }
  }

  const payload = { mode: "propose", dry_run: dryRun, reprocess, messages: out };

  if (arg("emit") === true) {
    process.stdout.write(JSON.stringify(payload, null, 2));
    return;
  }

  const url = process.env.INTAKE_URL;
  const secret = process.env.INTAKE_SHARED_SECRET;
  if (!url) throw new Error("set INTAKE_URL (or pass --emit to print the payload)");

  const res = await fetch(url, {
    method: "POST",
    headers: {
      "Content-Type": "application/json",
      ...(secret ? { Authorization: `Bearer ${secret}` } : {}),
    },
    body: JSON.stringify(payload),
  });
  const text = await res.text();
  if (!res.ok) throw new Error(`intake returned ${res.status}: ${text}`);
  console.log(text);
}

main().catch((e) => {
  log("FAILED:", e.message);
  process.exit(1);
});
