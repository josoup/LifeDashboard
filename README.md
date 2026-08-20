# Life Dashboard — client layer

Reads and writes the live `second brain` Supabase project (`vafufoksbubesiygmyri`).
The schema is already deployed and seeded with your real Fall 2026 schedule.

## Files

| File | What it is |
|---|---|
| `Theme.swift` | IKB palette, Archivo Black / IBM Plex Mono type, 8pt metrics, HIG motion, and the **material system** that carries event category |
| `Models.swift` | `CalEvent`, `Course`, `Deliverable`, term calendar and break suppression |
| `Supa.swift` | Zero-dependency PostgREST client over `URLSession` |
| `Store.swift` | `@Observable` store, 60s refresh loop, derived `next` / `soonest` |
| `TodayView.swift` | Today timeline, now-marker, all-day chips, deliverable rail |
| `LifeDashboardApp.swift` | App entry + **macOS `MenuBarExtra`** — the dormant-on-your-Mac part |

## Setup

1. New Xcode project → **Multiplatform → App**, name it `LifeDashboard`.
   Targets: iOS 17 / macOS 14 or later (`@Observable` and `MenuBarExtra` need these).
2. Delete the generated `ContentView.swift` and `*App.swift`, drag in `Sources/`.
3. Add the two fonts to the target and register them:
   - **Archivo Black** and **IBM Plex Mono** (both free on Google Fonts)
   - iOS: `Info.plist` → `UIAppFonts` → the filenames
   - macOS: `Info.plist` → `ATSApplicationFontsPath` → `.`
   - PostScript names the code expects: `ArchivoBlack-Regular`, `IBMPlexMono-Medium`
4. macOS target → **Signing & Capabilities** → App Sandbox → tick **Outgoing Connections (Client)**.
5. For a true menu-bar-only app on Mac, set `Info.plist` → `LSUIElement` = `YES`
   (drops the Dock icon; the window is still reachable from the menu bar).

## The three surfaces

- **iPhone** — this SwiftUI target.
- **iPad + Mac** — the same target builds natively for both, so the web app isn't
  strictly required for them. Keep `semester-calendar.html` as the any-browser
  surface and as the thing I edit through.
- **Menu bar** — `MenuBarExtra` with `.menuBarExtraStyle(.window)`. Shows one line
  ("`14m`" + an SF Symbol for what's next), opens to next-up and what's due.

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
