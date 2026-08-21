import SwiftUI
#if os(macOS)
import AppKit
#endif

@main
struct LifeDashboardApp: App {
    @State private var store = Store()

    var body: some Scene {
        mainWindow

        #if os(macOS)
        // The Spotify-shaped part: the app keeps running with no window open
        // and lives in the menu bar. Click it for what's next and what's due.
        MenuBarExtra {
            MenuBarView()
                .environment(store)
                .frame(width: 320)
        } label: {
            MenuBarLabel().environment(store)
        }
        .menuBarExtraStyle(.window)
        #endif
    }

    /// Split out because `.defaultSize` is macOS-only, and a `#if` inside a
    /// scene builder can't both continue a modifier chain and open a new
    /// statement. Each branch resolves `some Scene` independently.
    private var mainWindow: some Scene {
        let window = WindowGroup {
            RootView()
                .environment(store)
                .preferredColorScheme(.dark)
                .tint(Ink.canvas)
        }
        #if os(macOS)
        return window.defaultSize(width: 460, height: 820)
        #else
        return window
        #endif
    }
}

#if os(macOS)

/// What sits in the menu bar itself — deliberately one short line.
struct MenuBarLabel: View {
    @Environment(Store.self) private var store

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: glyph)
            if let n = store.next {
                Text(short(n.start)).font(.system(size: 11, weight: .medium))
            }
        }
    }

    private var glyph: String {
        guard let kind = store.next?.event.kind else { return "circle" }
        switch kind {
        case "class":    return "book.closed"
        case "practice": return "figure.run"
        case "study":    return "brain"
        case "meeting":  return "person.2"
        case "deadline": return "exclamationmark.triangle"
        default:         return "circle"
        }
    }

    private func short(_ d: Date) -> String {
        let mins = Int(d.timeIntervalSinceNow / 60)
        if mins < 0 { return "now" }
        if mins < 90 { return "\(mins)m" }
        let hrs = mins / 60
        if hrs < 24 { return "\(hrs)h" }
        return d.formatted(.dateTime.weekday(.abbreviated))
    }
}

struct MenuBarView: View {
    @Environment(Store.self) private var store

    /// Statements, not an inline concatenation — see the note on
    /// EventEditor.updatedLine.
    static func line(at: Date, place: String?) -> String {
        var s = at.formatted(date: .omitted, time: .shortened)
        if let place { s += " · " + place }
        return s
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Metric.gutter) {
            if let n = store.next {
                MonoLabel(text: "Next", size: 9).foregroundStyle(Ink.w60)
                MaterialBlock(material: n.event.material) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(n.event.title.uppercased()).font(.display(14)).lineLimit(2)
                        Text(Self.line(at: n.start, place: n.event.location))
                            .font(.mono(9)).opacity(0.6)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                }
            } else {
                MonoLabel(text: "Nothing scheduled", size: 9).foregroundStyle(Ink.w60)
            }

            if !store.soonest.isEmpty {
                MonoLabel(text: "Due", size: 9)
                    .foregroundStyle(Ink.w60)
                    .padding(.top, Metric.base)
                ForEach(store.soonest.prefix(3)) { d in
                    HStack {
                        Text(d.title).font(.mono(10)).lineLimit(1).foregroundStyle(Ink.w75)
                        Spacer()
                        Text(d.countdown)
                            .font(.mono(10, weight: .semibold))
                            .foregroundStyle(d.urgency == .critical ? Ink.canvas : Ink.w60)
                    }
                }
            }

            Divider().overlay(Ink.rule).padding(.vertical, 4)

            HStack {
                // Same rule as the banner: a stale figure must say it's stale.
                if store.error != nil {
                    MonoLabel(text: "can't reach supabase", size: 8)
                        .foregroundStyle(Ink.canvas)
                } else if let s = store.lastSync {
                    MonoLabel(text: "synced \(s.formatted(date: .omitted, time: .shortened))", size: 8)
                        .foregroundStyle(Ink.w45)
                }
                Spacer()
                Button("Quit") { NSApplication.shared.terminate(nil) }
                    .buttonStyle(.plain)
                    .font(.mono(9, weight: .semibold))
                    .foregroundStyle(Ink.w60)
            }
        }
        .padding(Metric.base * 2)
        .background(Ink.ikb)
    }
}
#endif
