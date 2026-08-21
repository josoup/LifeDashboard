# Build

Open `LifeDashboard.xcodeproj` and press Run.

## Whose project this is

This is **your** Xcode 26.6 project, not the one I hand-authored on Linux. That
one has been deleted — keeping two `.xcodeproj` files named the same thing in
one folder is how people spend an afternoon debugging the wrong target. Its
history is in git if anything needs recovering.

Migrating to it changed three things that matter:

| | Mine (deleted) | Yours (now live) |
|---|---|---|
| Platforms | iOS and macOS | iOS + macOS (macOS re-added) |
| iOS deployment | 17.0 | **26.5** |
| Test targets | none | unit + UI |

### macOS is back on

`SDKROOT = auto` with `SUPPORTED_PLATFORMS = "iphoneos iphonesimulator macosx"`,
so one target builds both. The `MenuBarExtra` surface — `MenuBarLabel`,
`MenuBarView`, the "what's next" line — compiles again, and CI builds the Mac
slice on every push so it can't rot unnoticed.

| | |
|---|---|
| macOS deployment | **14.0** |
| iOS deployment | 26.5 (yours, unchanged) |

14.0 is the real floor for this code: `@Observable` needs macOS 14, `MenuBarExtra`
needs 13. Matching the iOS floor at 26.0 would have been tidier and also risked
locking you out of your own app on an older Mac, so the permissive direction won.

`LifeDashboard.entitlements` turns on the App Sandbox's outgoing connections.
Without it every Supabase call fails **silently** on Mac — no error, just no
data. It's applied as `CODE_SIGN_ENTITLEMENTS[sdk=macosx*]` so the iOS build
never sees a Mac-only entitlement, which would fail provisioning.

For a menu-bar-only app with no Dock icon, add `LSUIElement = YES` to
`Info.plist`. Deliberately not set — right now it's a normal windowed app that
*also* lives in the menu bar.

### iOS 26.5 is a high floor

Your choice, and the code is compatible — everything it uses landed in iOS 17.
Worth knowing it means the app only installs on iOS 26.5 or newer, and that it
forces CI onto an Xcode 26 runner image.

## What I kept from your project

Everything. Your build settings are untouched except for one added line
(`INFOPLIST_FILE`, below). `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor` and
`SWIFT_APPROACHABLE_CONCURRENCY = YES` are yours and they're a better answer to
the concurrency problem than the Swift 5 mode I'd picked — with default MainActor
isolation, `@State private var store = Store()` against a `@MainActor` class
stops being a fight.

One consequence worth noting: under default MainActor isolation, `Supa`'s static
methods are MainActor-isolated too, so JSON decoding happens on the main actor.
At 28 rows that is not worth fixing. If a table ever gets big, mark those
methods `nonisolated`.

## Layout

Your synchronized root group is `path = LifeDashboard`, so sources live one
level below the project:

```
LifeDashboard/                  <- project dir
├── LifeDashboard.xcodeproj/
├── LifeDashboard/              <- synchronized group, app target
│   ├── *.swift  (9 files)
│   ├── Assets.xcassets/
│   └── Fonts/                  <- fonts go here
├── LifeDashboardTests/         <- synchronized group, unit tests
├── LifeDashboardUITests/       <- synchronized group, UI tests
└── Info.plist                  <- partial, merged
```

Synchronized groups mean **any file dropped into those folders joins the target
automatically** — no dragging, no target-membership checkbox. That's what makes
the fonts step one action.

`Info.plist` sits *outside* the synchronized folder on purpose, so it's never
picked up as a bundle resource.

## The one project change I made

`GENERATE_INFOPLIST_FILE` stays `YES`, and `INFOPLIST_FILE = Info.plist` was
added to both app-target configurations. Xcode merges the two: your generated
keys still get produced, and the file supplies what generation can't.

That's needed for exactly one key. `UIAppFonts` is an **array**, and there is no
`INFOPLIST_KEY_` build setting that produces an array, so bundled fonts cannot be
registered from build settings alone.

## The one thing a human at a Mac still has to do

Fonts. They're licensed downloads, not mine to commit.

1. Download **Archivo Black** and **IBM Plex Mono** from Google Fonts.
2. Drop `ArchivoBlack-Regular.ttf` and `IBMPlexMono-Medium.ttf` into
   `LifeDashboard/Fonts/`.

`Info.plist` already declares both filenames. The synchronized group adds them
to the resources phase on its own.

**Verify they actually resolved.** If a PostScript name doesn't match, SwiftUI
falls back to the system font *silently*, and the design looks wrong for a reason
that has nothing to do with the design. Check before blaming the layout:

```swift
print(UIFont.fontNames(forFamilyName: "Archivo Black"))
```

`Theme.swift` asks for `ArchivoBlack-Regular` and `IBMPlexMono-Medium`. If the
real names differ, fix them there.

## Dependencies

`supabase-swift`, pinned `upToNextMajorVersion` from **2.55.1** (latest at time of
writing, released 2026-08-13). The package's own floors are iOS 16 / macOS 13,
comfortably under this project's.

Only the umbrella `Supabase` product is linked. The package also vends `Auth`,
`PostgREST`, `Realtime`, `Storage` and `Functions` individually if the link ever
needs narrowing.

`Supa.swift` now runs on it. The four verbs (`select` / `insert` / `update` /
`delete`) kept their shape so `Store` barely changed, and `Supa.client` is
exposed for the things a facade would only obstruct: auth, storage, realtime.

**On timestamps.** Postgres emits `timestamptz` two ways — with a six-digit
fraction, and with none at all when it is zero. `.withFractionalSeconds`
*requires* a fraction, so a whole-second timestamp returns nil from it; that is
why `Supa.date(from:)` has a no-fraction fallback, and it is the branch that
actually matters.

I originally claimed the six-digit case was a latent bug that would have made
every load throw, and wrote a test asserting Foundation could not parse it. CI
disproved that: Foundation parses six digits fine, truncating to milliseconds.
The old client was not broken. The test now records the real behaviour, so the
day it changes is visible instead of silent, and `clampFraction` stays only as
a cheap fallback for toolchains where it might not hold.

Why it's being added at all: auth. Session persistence in the Keychain, token
refresh before expiry, and retrying a 401 are all security-sensitive things not
worth hand-rolling, and they're what replacing the anon RLS policy needs.
Storage is the other one — document intake has to put original syllabi
somewhere.

## Tests

`LifeDashboardTests` covers the pure logic — time parsing, occurrence and break
suppression, the overlap layout, deliverable countdowns. Two of those exist
because HANDOFF.md flags them as things not to "fix":

- `CalEvent.minutes(from:)` must accept both `"08:30"` and `"08:30:00"`.
- `v_upcoming_deliverables.hours_left` is null for undated rows, and null must
  not render as critical.

`LifeDashboardUITests` only asserts the app launches. Anything more would be
asserting against your real schedule over the network.

CI runs the unit bundle and compiles both. It does **not** run the UI test —
that launches the app against live Supabase.

## Signing

`CODE_SIGN_STYLE = Automatic`, team SGL8MGZNZV. Bundle id is `me.LifeDashboard`,
which is Xcode's default from your org identifier rather than something chosen —
rename it if you care, but nothing depends on it while this stays personal.

## Source change made here

`LifeDashboardApp.swift` — the scene builder had a `#if os(macOS)` block that
both continued a modifier chain (`.defaultSize`) *and* opened a new statement
(`MenuBarExtra`) inside one conditional. A result builder won't accept that, and
`.defaultSize` isn't available on iOS at all. The window scene moved into a
private `mainWindow` property where each platform branch resolves `some Scene`
on its own. Behaviour is identical.

Everything else is as handed off.

## Checked against the live schema

Compiling proves the types agree with each other, not that they agree with the
database — a `CodingKey` pointing at a column that doesn't exist compiles
perfectly and fails at runtime. So the models were also read against
`vafufoksbubesiygmyri` directly. Every `CodingKey` in `CalEvent`, `Course` and
`Deliverable` maps to a real column of a compatible type.

Two findings worth recording:

- **`cal_events` defaults cover every field a nil-id insert omits** — `id`,
  `kind`, `all_day`, `source`, `dismissed`, `created_at`, `updated_at`,
  `updated_by` all have defaults. The `encodeIfPresent`-for-optionals behaviour
  the handoff flags as load-bearing is confirmed safe.
- **`updated_at` is server-owned.** A `touch_updated_at` BEFORE UPDATE trigger
  on `cal_events` overwrites whatever the client sends. `Supa.update` encoding a
  stale `updated_at` therefore does no harm — it looks like a bug and isn't.
  Worth knowing before the Obsidian last-write-wins sync gets built on top of it.

`courses` carries columns the `Course` struct doesn't decode (`term`,
`class_nbr`, `meets_days`, `start_time`, `end_time`, `first_day`, `last_day`,
`grade_basis`, `requirement`). Extra JSON keys are ignored by `Codable`, so this
is fine — but `Supa.select` uses `select=*`, and SPEC.md calls out free-tier
egress as something that already bit Hephaestus. Narrow the column lists when
the row count stops being 28.

## The two surfaces

`RootView` owns the Today/Week switch and the editor sheet both surfaces open,
which is why a block tapped in either place lands in the same editor.

**WeekView** is Monday-anchored, seven columns, prev/today/next, with an all-day
chip row above the grid and break weeks stepped back into `recess`. It opens
clamped into the term, so out of season it shows week one rather than an empty
grid five weeks out. The now-line is drawn only in today's column.

**EventEditor** has every field the web editor has and writes through
`Store.save`. Kind is eight chips rather than a menu, because those eight values
are a CHECK constraint — showing all of them beats hiding them behind a control
that can also produce a ninth.

Shared so the two grids can't drift: `DayGrid` (the same 8 / 21 / 56 as the
HTML's `H0` / `H1` / `PX`), `DayLayout`, `HourGutter`, `GridLines`, `NowLine`,
`DayColumn`, `EventBlock`.

One deliberate difference from the HTML: `DayLayout` clusters overlapping events
before packing them into columns. The web version widths every block by the
*day's* total column count, so a single 8am collision narrows an unrelated 7pm
block to half width.

### Three things the schema forced

- **`cal_events.updated_by` is `NOT NULL DEFAULT 'claude'`.** A row written
  without it is filed as machine work, so `CalEvent` carries `updatedBy` and
  `Store.save` stamps it. Provenance being mandatory is principle 1; attributing
  hand edits to Claude would quietly break it.
- **`one_shape` is satisfied by an empty array.** The check is `days IS NOT NULL
  OR on_date IS NOT NULL`, so a weekly event with no days ticked saves cleanly
  and then never renders on any day. The editor refuses it.
- **`touch_cal_events` owns `updated_at` on UPDATE**, so the client stops
  sending back the value it decoded.

The editor also blocks an end time at or before the start, which would otherwise
clamp to a 30pt block that lies about its length.

## Still open, in the handoff's own order

1. ~~Create the Xcode project~~ and ~~get it compiling~~ — both done. Fonts and
   a first run against live data remain.
2. ~~Week view + the event editor~~ — done. Compiles; never run.
3. **Replace the anon RLS policy with real auth.** Unchanged and still the
   highest-priority non-feature work. Every table is `using (true)` to `anon`.
   Note this breaks `semester-calendar.html` at the same time — it authenticates
   with the same publishable key — so the two have to move together.
4. Syllabus intake. `deliverables` is still **0 rows**; nothing downstream of it
   can be tested until syllabi exist.
5. Review queue UI, then email extraction.
6. Study engine.
