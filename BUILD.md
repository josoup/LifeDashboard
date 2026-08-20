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

## Still open, in the handoff's own order

1. ~~Create the Xcode project~~ and ~~get it compiling~~ — both done. Fonts and
   a first run against live data remain.
2. **Replace the anon RLS policy with real auth.** Unchanged and still the
   highest-priority non-feature work. Every table is `using (true)` to `anon`.
   Note this breaks `semester-calendar.html` at the same time — it authenticates
   with the same publishable key — so the two have to move together.
3. Week view + event editor (parity with the HTML file).
4. Syllabus intake. `deliverables` is still **0 rows**; nothing downstream of it
   can be tested until syllabi exist.
5. Review queue UI, then email extraction.
6. Study engine.
