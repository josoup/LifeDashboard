# Life Dashboard

An agentically iterating dashboard — Supabase as truth, a SwiftUI app as the
surface. See `SPEC.md` for what it's for, `BUILD.md` for how to build it, and
`supabase/` for the schema.

Split out of the Hephaestus repo on 2026-08-21 with its history intact; the two
share a design pattern, not a codebase and not a database.

## Client layer

Reads and writes the live `second brain` Supabase project (`vafufoksbubesiygmyri`).
The schema is already deployed and seeded with your real Fall 2026 schedule.

## Files

| File | What it is |
|---|---|
| `LifeDashboard/Theme.swift` | IKB palette, Archivo Black / IBM Plex Mono type, 8pt metrics, HIG motion, and the **material system** that carries event category |
| `Models.swift` | `CalEvent`, `Course`, `Deliverable`, term calendar and break suppression |
| `Supa.swift` | Zero-dependency PostgREST client over `URLSession` |
| `Store.swift` | `@Observable` store, 60s refresh loop, derived `next` / `soonest` |
| `TodayView.swift` | Today timeline, now-marker, all-day chips, deliverable rail |
| `LifeDashboardApp.swift` | App entry + **macOS `MenuBarExtra`** — the dormant-on-your-Mac part |

## Setup

Open `LifeDashboard.xcodeproj` and Run. Fonts are checked in; there is no
setup step. See **`BUILD.md`** for what the project is doing.

## The three surfaces

- **iPhone + iPad** — this SwiftUI target (`TARGETED_DEVICE_FAMILY = "1,2"`).
- **Mac** — the same target builds natively for macOS 14+.
- **Menu bar** — `MenuBarExtra` with `.menuBarExtraStyle(.window)`. Shows one line
  ("`14m`" + an SF Symbol for what's next), opens to next-up and what's due.
- **Any browser** — `semester-calendar.html`, and the surface I edit through.

## Why polling, not Realtime

`Store.startRefreshLoop()` polls every 60 seconds. That's deliberate: a menu bar
item showing "what's next" doesn't need sub-second latency, and it keeps the
dependency count at zero so this compiles the moment you drop it in.

When something genuinely needs to react instantly — the review queue, or a shared
surface with Hephaestus — add `supabase-swift` and swap the loop for a Realtime
channel on `cal_events`. Nothing else has to change.

## Security, unchanged from before

RLS is on but the policy is open to `anon`, and the publishable key is in
`Supa.swift`. Fine while this is only your own client. **Must** be replaced with
real auth before the app ships anywhere or before anything else reads the tables.

## What isn't built yet

Week view, the editor, document intake, the review queue, the study engine.
`TodayView` and the menu bar are the spine — everything else hangs off `Store`.
