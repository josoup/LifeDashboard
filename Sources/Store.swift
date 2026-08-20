import Foundation
import SwiftUI

@MainActor
@Observable
final class Store {
    var events: [CalEvent] = []
    var courses: [Course] = []
    var deliverables: [Deliverable] = []

    var lastSync: Date?
    var error: String?
    var loading = false

    private var ticker: Task<Void, Never>?

    init() {
        // The menu bar item renders before any window exists, so the store
        // can't wait for a view's .task to kick things off.
        startRefreshLoop()
    }

    // MARK: - Load

    func load() async {
        loading = true
        defer { loading = false }
        do {
            async let e: [CalEvent]    = Supa.select("cal_events")
            async let c: [Course]      = Supa.select("courses")
            async let d: [Deliverable] = Supa.select("v_upcoming_deliverables")
            (events, courses, deliverables) = try await (e, c, d)
            lastSync = Date()
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    /// Spotify-style dormant presence: the app stays resident and refreshes
    /// quietly. Polling rather than WebSockets on purpose — a menu bar item
    /// showing "what's next" doesn't need sub-second latency, and this keeps
    /// the dependency count at zero. Move to supabase-swift Realtime when
    /// something actually needs to react instantly.
    func startRefreshLoop(every seconds: UInt64 = 60) {
        ticker?.cancel()
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                await self?.load()
                try? await Task.sleep(for: .seconds(seconds))
            }
        }
    }

    func stopRefreshLoop() { ticker?.cancel(); ticker = nil }

    // MARK: - Write

    func save(_ event: CalEvent) async {
        do {
            if let id = event.id {
                _ = try await Supa.update("cal_events", id: id, event)
            } else {
                _ = try await Supa.insert("cal_events", event)
            }
            await load()
        } catch { self.error = error.localizedDescription }
    }

    func delete(_ event: CalEvent) async {
        guard let id = event.id else { return }
        do { try await Supa.delete("cal_events", id: id); await load() }
        catch { self.error = error.localizedDescription }
    }

    // MARK: - Derived

    func events(on day: Date) -> [CalEvent] {
        events.filter { $0.occurs(on: day) }
    }

    func timed(on day: Date) -> [CalEvent] {
        events(on: day)
            .filter { !$0.allDay && $0.startMinutes != nil }
            .sorted { ($0.startMinutes ?? 0) < ($1.startMinutes ?? 0) }
    }

    func allDay(on day: Date) -> [CalEvent] {
        events(on: day).filter { $0.allDay || $0.startMinutes == nil }
    }

    /// The single line the menu bar shows.
    var next: (event: CalEvent, start: Date)? {
        let cal = Calendar.current
        let now = Date()
        for offset in 0..<7 {
            guard let day = cal.date(byAdding: .day, value: offset, to: now) else { continue }
            for e in timed(on: day) {
                guard let m = e.startMinutes else { continue }
                let start = cal.date(bySettingHour: m / 60, minute: m % 60, second: 0,
                                     of: cal.startOfDay(for: day)) ?? day
                if start > now { return (e, start) }
            }
        }
        return nil
    }

    var soonest: [Deliverable] {
        deliverables
            .filter { $0.status != "done" }
            .sorted { ($0.hoursLeft ?? .greatestFiniteMagnitude) < ($1.hoursLeft ?? .greatestFiniteMagnitude) }
    }
}
