# Email intake — Mac side

Extraction runs through `claude -p` against Josue's Claude subscription rather
than the Anthropic API, so a weekly sweep costs nothing per email. Finished
proposals are POSTed to the `email-intake` edge function, which does the
validating and writing.

Node is not an extra dependency — Claude Code requires it, so if `claude -p`
runs, `intake.mjs` runs.

## Setup

```sh
export INTAKE_URL="https://vafufoksbubesiygmyri.supabase.co/functions/v1/email-intake"
export INTAKE_ACCOUNT="jlaurore@haverford.edu"
export INTAKE_SHARED_SECRET="…"     # must match the function's secret
```

## Use

```sh
./intake.mjs --fetch 'newer_than:7d -in:sent'   # fetch via Claude's Gmail connector
./intake.mjs --file messages.json               # a payload you already have
./intake.mjs --file messages.json --dry-run     # validate, write nothing
./intake.mjs --file messages.json --emit        # print the payload, POST nothing
./intake.mjs --fetch '…' --reprocess            # re-extract, superseding old proposals
```

`--fetch` uses Claude's Gmail and Drive connectors, so no Google OAuth client and
no stored refresh token are needed. It follows Google Doc / Drive links that look
like course material — which is how the POLS H171A syllabus gets in at all, since
it was a link in a Moodle digest rather than an attachment.

## Scheduling

`com.josoup.lifedashboard.email-intake.plist` runs it Sundays at 09:00. Edit the
path inside it to wherever the repo lives, then:

```sh
cp com.josoup.lifedashboard.email-intake.plist ~/Library/LaunchAgents/
launchctl load ~/Library/LaunchAgents/com.josoup.lifedashboard.email-intake.plist
```

`StartCalendarInterval` will not wake a sleeping Mac — if the laptop is shut at
09:00 the job runs at the next wake. For a weekly prune that is fine; if it stops
being fine, that is what `mode: "extract"` is for.

## prompt.txt is generated

It comes from `supabase/functions/email-intake/prompt.ts` so the Mac path and the
API path cannot send the model different instructions. Do not edit it by hand:

```sh
deno run --allow-write supabase/functions/email-intake/emit-prompt.ts
```

`prompt_drift_test.ts` fails the suite if the committed copy falls behind.

## Second inbox

Personal Gmail is not connected yet — the connector reaches
`jlaurore@haverford.edu` only. When it is, run `intake.mjs` a second time with
`INTAKE_ACCOUNT` set to the personal address. `origin` is namespaced per account,
so the two inboxes cannot collide.
