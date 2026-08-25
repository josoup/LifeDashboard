# email-intake

Turns email into **proposals**, never into truth. One `sources` row per email,
typed rows into `extractions` as `pending`, and nothing written to
`cal_events` / `deliverables` / `people` / `opportunities` — those only ever
change through Josue's review sweep.

## Two extractor paths, one contract

| | `mode: "propose"` (default) | `mode: "extract"` |
|---|---|---|
| Who calls the model | `claude -p` on the Mac | this function, via the Claude API |
| Cost | nothing beyond the Claude subscription | ~$8–12/mo at Opus 5 rates for ~250 emails/wk |
| Runs with the Mac asleep | no | yes |
| Structured output | JSON by convention, validated + one retry | `output_config.format`, constrained decoding |
| Verified | **yes**, end to end on real mail | **no** — see below |

Both paths produce identical rows, so switching is a config change. The function
owns dedupe, provenance, validation and the writes either way.

## Design rules that are not negotiable

**Bulk mail is ranked, never filtered.** `bulk_score` orders the review queue and
nothing else. The reason is concrete: the only real syllabus in Josue's inbox on
2026-08-25 (POLS H171A) arrived from `noreply@haverford.edu` — a Moodle forum
digest, no attachment, the word "syllabus" appearing once mid-paragraph. Every
heuristic that says "no-reply robot, skip it" would have thrown away the most
useful email in the mailbox. `contract_test.ts` has a regression test that fails
if anything starts skipping it.

**The transactional short-circuit is narrow and auditable.** SPEC permits skipping
only *obviously* transactional mail, so the rules match on subject/body shape
(one-time codes, parcel lockers, sign-in notices, RSVP echoes) and never on the
sender being bulk or no-reply. A skipped email still gets a `sources` row with
`intake_status = 'skipped_transactional'` and the matched reason in
`intake_note`. Nothing is dropped silently.

**Provenance is stamped by the function, not trusted to the model.** Every
proposal gets `evidence.message_id`, `evidence.from`, and `evidence.link` when a
document was followed. `validateProposal` rejects any proposal with no
`evidence.quote`.

**Links are first-class.** When an email carries its payload by link rather than
attachment, the followed text is stored in `sources.full_text` and the URI in
`sources.linked_uri`.

## The payload contract

`../_shared/extraction.ts` is authoritative — see `docs/EXTRACTIONS.md`. This
function imports `validate()`, `toRow()` and `PROPOSALS_SCHEMA` from it rather
than keeping a second copy, and `prompt.ts` generates its per-type field lists
from `ALLOWED` so the prompt cannot fall behind the validator.

Email adds three keys inside `evidence` — `message_id`, `from`, `link` — stamped
by the function, not by the model. `Evidence` there is a closed type, so the
widening lives here as one named `EmailEvidence` type rather than as an edit to
another session's contract. `validate()` constrains `commit` keys only, jsonb
keeps the extra keys, and a queue card reading `quote`/`page` is unaffected.
`page` stays null for email.

## Request

```jsonc
POST /functions/v1/email-intake
Authorization: Bearer $INTAKE_SHARED_SECRET
{
  "mode": "propose",     // or "extract"
  "dry_run": false,      // validate and report, write nothing
  "reprocess": false,    // re-extract known emails, superseding their pending rows
  "messages": [{
    "message_id": "1a035935bc1dc6d9",
    "account": "jlaurore@haverford.edu",
    "from": "noreply@haverford.edu",
    "to": ["jlaurore@haverford.edu"],
    "subject": "...",
    "date": "2026-08-24T21:00:43Z",
    "body": "...",
    "linked_uri": "https://docs.google.com/document/d/...",
    "linked_text": "...",
    "proposals": [ /* propose mode only */ ]
  }]
}
```

Idempotent on `origin` = `gmail:<account>:<message_id>`. Re-running a sweep
window returns `already_seen` and writes nothing.

## Secrets

```sh
supabase secrets set INTAKE_SHARED_SECRET="$(openssl rand -hex 32)"
supabase secrets set ANTHROPIC_API_KEY=sk-ant-...   # only for mode=extract
```

The shared secret is not about the wide-open RLS (a known, accepted state that
this function deliberately does not touch) — it is because an unauthenticated
endpoint that calls a paid API lets anyone spend Josue's credits.

## Tests

```sh
deno test --allow-all --config supabase/functions/email-intake/deno.json \
  supabase/functions/email-intake/
```

18 tests: ranking, the transactional rules, `db.ts` against a PostgREST double,
and the whole flow end to end. Proposal validation is not retested here — it
belongs to `_shared/extraction_test.ts` (`node --experimental-strip-types`).

## What is NOT verified

- **`mode: "extract"`** has never run against the live Anthropic API — there was
  no key in the build environment. Typechecked and wired, not exercised.
- **Real PostgREST.** `db.ts` is tested against a double that reproduces the
  partial-unique-index behaviour, including the 23505 body. The live project's
  host was unreachable from the build environment (egress policy), so the
  function process itself has never spoken to real PostgREST. **Run one smoke
  test after deploying:** POST a single message with `dry_run: false` and check
  a `sources` row appears.

The migration and the real rows below WERE applied to the live project, just
through a different transport.
