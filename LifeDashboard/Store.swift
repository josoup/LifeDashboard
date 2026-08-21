import Foundation
import SwiftUI

@MainActor
@Observable
final class Store {
    var events: [CalEvent] = []
    var courses: [Course] = []
    var deliverables: [Deliverable] = []

    /// Proposals waiting to be swept, best-first. Kept separate from `events`
    /// and the rest: nothing in here is truth yet.
    var queue: [Extraction] = []

    var lastSync: Date?
    var error: String?
    var loading = false

    /// One review at a time. Approve is not idempotent from the client's side
    /// — the server rejects a second attempt, but a double tap would still show
    /// the reviewer an error for work that actually succeeded.
    var reviewing = false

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
                await self?.loadQueue()
                try? await Task.sleep(for: .seconds(seconds))
            }
        }
    }

    func stopRefreshLoop() { ticker?.cancel(); ticker = nil }

    // MARK: - The sweep

    /// Confidence sorts the queue; it never gates it. Over-capture is the
    /// chosen failure mode, so a low-confidence proposal still gets seen — it
    /// just gets seen last, once the obvious ones are already cleared.
    ///
    /// Ordering has a second effect worth keeping: a `person` proposal usually
    /// outranks the task that owes them, so by the time the task is approved
    /// the person exists and `owed_to` resolves to a real row instead of null.
    ///
    /// This reaches past the `Supa` facade on purpose — filtering and ordering
    /// is exactly what `client` is exposed for.
    func loadQueue() async {
        do {
            queue = try await Supa.client
                .from("extractions")
                .select()
                .eq("status", value: "pending")
                .order("confidence", ascending: false, nullsFirst: false)
                .order("created_at", ascending: true)
                .execute()
                .value
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    /// Approve one proposal. `commit` overrides what the model proposed, so
    /// editing and approving is a single call rather than a save followed by an
    /// approve that could fail on its own.
    func approve(_ item: Extraction, commit: Commit? = nil) async {
        guard !reviewing else { return }
        reviewing = true
        defer { reviewing = false }
        error = nil
        do {
            try await Supa.rpc("approve_extraction",
                               ApproveParams(id: item.id, commit: commit, by: Self.author))
            queue.removeAll { $0.id == item.id }
            // The committed row belongs on the calendar now, so the surfaces
            // behind the sweep should already be showing it when you go back.
            await load()
        } catch {
            self.error = error.localizedDescription
        }
    }

    /// Reject one proposal. The row stays — a rejected proposal is the record
    /// of what the extractor got wrong, which is how the extractor gets tuned.
    func reject(_ item: Extraction) async {
        guard !reviewing else { return }
        reviewing = true
        defer { reviewing = false }
        error = nil
        do {
            try await Supa.rpc("reject_extraction", RejectParams(id: item.id))
            queue.removeAll { $0.id == item.id }
        } catch {
            self.error = error.localizedDescription
        }
    }

    /// Parameter names are the Postgres function's, so they are spelled the
    /// way the function declares them rather than the way Swift would. Not
    /// private, because the wire names are worth a test: a typo here does not
    /// fail loudly, it just silently gets the function's defaults.
    struct ApproveParams: Encodable {
        let id: UUID
        let commit: Commit?
        let by: String
        enum CodingKeys: String, CodingKey {
            case id = "p_id", commit = "p_commit", by = "p_by"
        }
    }

    struct RejectParams: Encodable {
        let id: UUID
        enum CodingKeys: String, CodingKey { case id = "p_id" }
    }

    // MARK: - Write

    /// Who edits from this app. `cal_events.updated_by` defaults to 'claude',
    /// so without stamping this every hand edit would be filed as machine work.
    static let author = "josue"

    func save(_ event: CalEvent) async {
        var row = event
        row.updatedBy = Self.author
        // Editing a guess is how a guess gets confirmed — the same promotion the
        // web editor does. After this the ▲ is gone, because it's yours now.
        if row.source == "assumed" { row.source = Self.author }
        // `touch_cal_events` owns updated_at on UPDATE and the column default
        // owns it on INSERT. Sending the value we decoded would be noise at best.
        row.updatedAt = nil

        // A stale error from an earlier poll would otherwise read as this
        // save failing, and the editor would refuse to close.
        error = nil
        do {
            if let id = row.id {
                try await Supa.update("cal_events", id: id, row)
            } else {
                try await Supa.insert("cal_events", row)
            }
            await load()
        } catch { self.error = error.localizedDescription }
    }

    func delete(_ event: CalEvent) async {
        guard let id = event.id else { return }
        error = nil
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

    /// Monday-anchored week containing `day`.
    func week(of day: Date, calendar: Calendar = .current) -> [Date] {
        let monday = DateKey.monday(of: day, calendar: calendar)
        return (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: monday) }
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
