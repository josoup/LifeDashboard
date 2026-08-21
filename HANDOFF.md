# Life Dashboard — handoff to Claude Code

Written 2026-08-20. Everything below is real and deployed unless it says otherwise.
Read this first, then `README.md` for the Swift setup, then `SPEC.md` for why things
are the way they are.

---

## The blocker, and it is the only one that matters right now

> **Update, 2026-08-20 (later):** the `.xcodeproj` now exists — hand-authored,
> checked in, and **compiling clean on both iOS and macOS in CI**. See
> **`BUILD.md`**, which supersedes steps 1–7 below. Only the fonts step still
> needs a human at a Mac. The section is kept for the record.
>
> That also settles "none of this Swift has ever been compiled" further down:
> it has now, and it needed exactly one fix (the scene-builder `#if`).
>
> **Superseded again (Xcode 26.6).** The hand-authored project was replaced
> with the real one Josue created in Xcode, and macOS was then re-enabled on it
> (`SDKROOT = auto`, macOS 14 floor, sandbox entitlement), so the `MenuBarExtra`
> surface builds. One target, both platforms. See BUILD.md.

**There is no `.xcodeproj`.** The Swift files were opened as a plain folder in Xcode,
which shows the code but has no target, no scheme, and nothing to build. Step one is
creating a real project:

1. Xcode → New Project → **Multiplatform → App**, product name `LifeDashboard`,
   interface SwiftUI, language Swift. Save it *outside* this folder, then add these
   sources to it.
2. Delete Xcode's generated `ContentView.swift` and `LifeDashboardApp.swift` — this
   folder supplies both.
3. Add `Sources/` to the target (Xcode 16: drag it in and choose *Create folder
   references* + add to target, or use a synchronized group).
4. Deployment targets: **iOS 17 / macOS 14 minimum**. `@Observable` and `MenuBarExtra`
   both require them.
5. macOS target → Signing & Capabilities → App Sandbox → tick
   **Outgoing Connections (Client)**, or every network call fails silently.
6. Fonts are *not* bundled. Download Archivo Black and IBM Plex Mono from Google Fonts,
   add to the target, and register:
   - iOS: `UIAppFonts` in Info.plist
   - macOS: `ATSApplicationFontsPath` = `.`
   - Code expects PostScript names `ArchivoBlack-Regular` and `IBMPlexMono-Medium`.
     If they don't resolve, SwiftUI silently falls back to system font — check this
     before assuming the design is wrong.
7. Optional: `LSUIElement = YES` on the Mac target for a menu-bar-only app.

**None of this Swift has ever been compiled.** It was written in an environment with
no Xcode. Expect real errors on first build. The brace/paren balance was checked, the
API usage is conservative, but that's not the same as compiling.

---

## Backend — live, do not re-create

Supabase project **`vafufoksbubesiygmyri`** (named "second brain"), region us-west-2.
It was restored from a paused state on 2026-08-20.

- URL: `https://vafufoksbubesiygmyri.supabase.co`
- Publishable key: `sb_publishable_AEEkro90LGjxR2FEyYkd5A_fas6enBj`
- 26 tables in `public`. Two views: `v_upcoming_deliverables`, `v_live_conflicts`.
  > **Update, 2026-08-21:** now **22 tables** — the five vault tables were
  > dropped and `tasks` was added. The schema lives in `supabase/migrations/`
  > now; see `supabase/README.md`.
- `cal_events` holds **28 real rows** — Josue's actual Fall 2026 schedule.
- `courses` holds his four real courses; all five class blocks in `cal_events` are
  linked to them via `course_id`.

**Do NOT touch project `thgyopjeujkaskoxdeac`.** That's Hephaestus production with
~50 real users on it. The two systems share a design pattern, not a database.

### Security debt, tracked deliberately

RLS is enabled on every table but the policy is `for all to anon, authenticated
using (true) with check (true)` — i.e. wide open to anyone holding the publishable
key. That was an accepted trade for a single-user local client. **It must be replaced
with real auth before the app ships anywhere, before the web file is hosted, and
before anything else reads these tables.** This is the highest-priority piece of
non-feature work.

Pre-existing advisor warnings (`supsync_uid`, `is_vault_member`, `make_creator_admin`,
`cleanup_expired_locks` with mutable search_path) come from earlier vault work in this
same project and are unrelated to these tables.

---

## What exists

| Thing | State |
|---|---|
| Supabase schema (22 tables, 2 views) | **Deployed, seeded, and in migrations** |
| `semester-calendar.html` | **Working.** Reads/writes `cal_events` over PostgREST. Open locally — it can't reach Supabase from a sandboxed preview |
| `Sources/*.swift` (6 files) | Written, patched, **never compiled** |
| `.xcodeproj` | **Does not exist** |
| Fonts | Not bundled |
| Week view, editor, doc intake, review queue, study engine | Not started |

---

## Fixes already applied (don't redo them)

1. `enum Material` collided with `SwiftUI.Material` → renamed `BlockMaterial`.
2. `struct Timeline` renamed `DayTimeline` to avoid confusion with `TimelineView`.
3. `MaterialBlock` got an explicit `init` so the trailing-closure call site is
   unambiguous.
4. `import AppKit` added under `#if os(macOS)` for `NSApplication.terminate`.
5. The refresh loop moved into `Store.init()`. The menu bar item renders before any
   window exists, so it can't wait on a view's `.task` to load data.
6. **SQL:** `v_upcoming_deliverables.hours_left` returned `0` for undated deliverables,
   because Postgres `greatest(0, null)` ignores nulls and returns `0` — which made
   every undated item render as critical. Now returns `null`. Fixed and deployed.

---

## Known-unknowns / likely first failures

- Font PostScript names may differ from what the code expects.
- `Deliverable` decodes from a **view**, not a table — writes must target the
  `deliverables` table directly.
- `time` columns arrive as `"08:30:00"`; `CalEvent.minutes(from:)` handles both that
  and `"08:30"`. Don't "fix" it to assume one.
- `CalEvent.id` is `UUID?` so new rows can omit it. Swift's synthesized encoder uses
  `encodeIfPresent` for optionals, so a nil id is omitted rather than sent as null —
  which is what PostgREST needs. Don't add an explicit `encode(to:)` without keeping
  that behaviour.
- Break suppression is hardcoded in two places — `Term.breaks` in Swift and `BREAKS`
  in the HTML. They must stay in sync, or better, move into a table.

---

## Design rules that are not negotiable

Colour and type come from a design the taste app produced. Structure, spacing, motion
and touch targets follow Apple HIG (github.com/Tamoza4/apple-ui-design).

- IKB monochrome: `#002FA7` field, `#001E73` recess, `#1C4CD6` active, `#FFFFFF`
  plate, `#F4F2EC` mat, `#E4DAC6` canvas. **No greys** — white at 100/75/60/45.
- Archivo Black for display (uppercase, .9 leading). IBM Plex Mono 500 for everything
  else. No serif anywhere.
- 8pt grid, 22px screen margin, 8px gutters where the blue shows through.
- 44px minimum touch target. 300ms `cubic-bezier(.25,.1,.25,1)`, hover 1.02, tap 0.96.
- **Category is carried by material, not hue.** A monochrome palette can't encode
  eight categories with colour, so: white plate = class, canvas = track, active blue =
  anything the system authored, mat = meetings, recess = breaks, outline = admin. A
  mono label above the title confirms it. Don't "fix" this by adding colours.

---

## Principles the system is built on

These came out of a long interview and should survive refactors:

1. **Provenance is mandatory.** Every row records where it came from. `cal_events.source`
   is already doing this — two rows are marked `assumed` (track practice times, indoor
   season start) because I guessed them, and the UI shows a ▲ on those. Never let a
   guess render as fact.
2. **Better safe than sorry, with a mute button.** Conflicts over-flag; dismissal is
   per *pattern*, not per instance, so muting once mutes the recurring series.
   `conflicts.pattern_key` + `conflict_dismissals` implement this.
3. **Over-capture, prune weekly.** Email intake has no sender whitelist. The review
   queue's usability is the health metric for the whole design — if clearing it takes
   more than a few minutes, the system dies.
4. **Deliverables drive scheduling; concepts carry knowledge.** `deliverable_concepts`
   is load-bearing — without it the concept model stays empty and the study engine is
   just a to-do list with good timing.
5. **Sleep is tracked, never enforced.** The planner won't block scheduling, but it
   also shouldn't author blocks it doesn't believe can be honoured.
6. **Deterministic facts first, model second.** Compute hours, deadlines and concept
   state in code; hand that brief to the model. The model never invents a deadline.

---

## Suggested order of work

1. Create the Xcode project, bundle fonts, get it compiling and running against live data.
2. Replace the anon RLS policy with real auth.
3. Week view + the event editor in SwiftUI (parity with the HTML file).
4. Syllabus intake — this is what unblocks `deliverables` and `concepts`, and Josue
   doesn't have the syllabi yet.
5. Review queue UI, then email extraction into it.
6. Study engine last. It depends on everything above.
