# Build

The `.xcodeproj` now exists. Open `LifeDashboard.xcodeproj` and press Run.

**It compiles.** The project was hand-authored on Linux without Xcode, so this
was the open question — it's now answered by CI rather than asserted. Run
[32408777767](https://github.com/josoup/Hephaestus/actions/runs/32408777767)
on `macos-15` / Xcode 16.4 built **both platforms clean on the first attempt**:
all six source files through `SwiftCompile`, linked, `** BUILD SUCCEEDED **`.

So the Swift in this folder — which the handoff correctly warned had never been
through a compiler — is no longer an unknown. What has *not* happened is a
human opening the project in the Xcode UI or running the app against live data.
Nothing has rendered a pixel yet.

## What the project is

One target, `LifeDashboard`, that builds for **both iOS and macOS** — the Xcode 16
"Multiplatform App" shape, not two targets. `SDKROOT = auto` with
`SUPPORTED_PLATFORMS = "iphoneos iphonesimulator macosx"`.

| Setting | Value | Why |
|---|---|---|
| iOS deployment | 17.0 | `@Observable`, `@Environment(Store.self)` |
| macOS deployment | 14.0 | `MenuBarExtra` with `.menuBarExtraStyle(.window)` |
| Swift version | 5.0 | Swift 6 strict concurrency rejects `@State private var store = Store()` on a `@MainActor` class. Raise it deliberately, not by accident |
| Bundle id | `com.josuelaurore.lifedashboard` | Distinct from Hephaestus (`com.josuelaurore.hephaestus`) |
| Team | SGL8MGZNZV | Same team as Hephaestus |
| Device family | `1,2` | iPhone + iPad, per the three-surfaces plan |

`Sources/` and `Resources/` are **file-system synchronized groups** (Xcode 16,
`objectVersion = 77`). Any file you drop into either folder joins the target
automatically — no dragging, no target-membership checkbox, no pbxproj edit.
That is the whole reason the fonts step below is one action instead of six.

## The two things a human at a Mac still has to do

### 1. Fonts — the only real setup step

Not bundled; they're licensed downloads, not mine to commit.

1. Download **Archivo Black** and **IBM Plex Mono** from Google Fonts.
2. Drop `ArchivoBlack-Regular.ttf` and `IBMPlexMono-Medium.ttf` into
   `Resources/Fonts/`.

That's it. `Config/Info.plist` already declares both under `UIAppFonts`, and
`ATSApplicationFontsPath` is set for macOS. The synchronized group adds them to
the resources phase on its own.

**Verify they actually resolved.** If a PostScript name doesn't match, SwiftUI
falls back to the system font *silently* and the design looks wrong for a reason
that has nothing to do with the design. Check before blaming the layout:

```swift
// iOS
print(UIFont.fontNames(forFamilyName: "Archivo Black"))
// macOS
print(NSFontManager.shared.availableMembers(ofFontFamily: "Archivo Black") ?? [])
```

The code asks for `ArchivoBlack-Regular` and `IBMPlexMono-Medium` in
`Theme.swift`. If the real names differ, fix them there.

### 2. Signing

`CODE_SIGN_STYLE = Automatic` with the team set, so it should resolve on first
open. If it doesn't, it's a device/provisioning prompt, not a project problem.

## Already handled — don't redo

- **macOS sandbox → outgoing connections.** `Config/LifeDashboard.entitlements`
  sets `com.apple.security.network.client`, applied via
  `CODE_SIGN_ENTITLEMENTS[sdk=macosx*]` so the iOS build never sees a macOS-only
  entitlement (which would fail provisioning).
- **`LSUIElement`** is present in Info.plist set to `false`. Flip it to `true`
  for a menu-bar-only Mac app with no Dock icon.
- **Asset catalog** exists with `AppIcon` (empty) and `AccentColor` (`#E4DAC6`,
  the canvas tone the app tints with). No icon art yet — that's a warning, not
  an error.
- **Shared scheme** is checked in at
  `LifeDashboard.xcodeproj/xcshareddata/xcschemes/LifeDashboard.xcscheme`, so
  `xcodebuild -scheme LifeDashboard` works from the CLI.

## Source change made here

`LifeDashboardApp.swift` — the scene builder had a `#if os(macOS)` block that
both continued a modifier chain (`.defaultSize`) *and* opened a new statement
(`MenuBarExtra`) inside one conditional. A result builder won't accept that, and
`.defaultSize` isn't available on iOS at all. The window scene moved into a
private `mainWindow` property where each platform branch resolves `some Scene`
on its own. Behaviour is identical.

Everything else is as handed off, and everything else compiled unchanged.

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
