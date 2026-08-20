import Foundation
import CoreGraphics

// MARK: - Rows

struct CalEvent: Codable, Identifiable, Hashable, Sendable {
    var id: UUID?
    var title: String
    var kind: String
    var location: String?
    var days: [String]?          // ["MO","WE","FR"] when recurring
    var fromDate: String?        // recurrence window, yyyy-MM-dd
    var toDate: String?
    var onDate: String?          // one-off
    var allDay: Bool
    var startTime: String?       // "08:30" or "08:30:00"
    var endTime: String?
    var notes: String?
    var source: String
    var dismissed: Bool
    var courseId: UUID?
    var updatedAt: Date?
    /// `cal_events.updated_by` is NOT NULL DEFAULT 'claude', so a row written
    /// without this field is attributed to the machine. Store.save stamps it.
    var updatedBy: String?

    enum CodingKeys: String, CodingKey {
        case id, title, kind, location, days, notes, source, dismissed
        case fromDate = "from_date", toDate = "to_date", onDate = "on_date"
        case allDay = "all_day", startTime = "start_time", endTime = "end_time"
        case courseId = "course_id", updatedAt = "updated_at"
        case updatedBy = "updated_by"
    }

    var isRecurring: Bool { !(days ?? []).isEmpty }
    var material: BlockMaterial { BlockMaterial.forKind(kind) }
    var isAssumed: Bool { source == "assumed" }

    var startMinutes: Int? { CalEvent.minutes(from: startTime) }
    var endMinutes: Int? {
        CalEvent.minutes(from: endTime) ?? startMinutes.map { $0 + 60 }
    }

    static func minutes(from t: String?) -> Int? {
        guard let t else { return nil }
        let parts = t.split(separator: ":").compactMap { Int($0) }
        guard parts.count >= 2 else { return nil }
        return parts[0] * 60 + parts[1]
    }

    /// Does this event occur on the given day?
    func occurs(on day: Date, calendar: Calendar = .current) -> Bool {
        if dismissed { return false }
        let ds = DateKey.string(day)
        if let onDate { return onDate == ds }
        guard let days, days.contains(DateKey.weekdayCode(day, calendar: calendar)) else { return false }
        if let fromDate, ds < fromDate { return false }
        if let toDate,   ds > toDate   { return false }
        if kind != "break" && Term.isBreak(ds) { return false }   // classes don't meet over break
        return true
    }

    /// A new one-off on `day`, shaped to satisfy the `one_shape` check.
    static func blank(on day: Date) -> CalEvent {
        CalEvent(id: nil, title: "", kind: "study", location: nil,
                 days: nil, fromDate: nil, toDate: nil, onDate: DateKey.string(day),
                 allDay: false, startTime: "09:00", endTime: "10:00",
                 notes: nil, source: "josue", dismissed: false,
                 courseId: nil, updatedAt: nil, updatedBy: nil)
    }
}

/// The eight values `cal_events_kind_check` permits. Anything else is a 400
/// from PostgREST, so the editor picks from this list rather than free text.
enum EventKind {
    static let all = ["class", "practice", "study", "meeting",
                      "project", "admin", "deadline", "break"]
}

struct Course: Codable, Identifiable, Hashable, Sendable {
    var id: UUID
    var code: String
    var title: String
    var campus: String?
    var instructor: String?
    var officeHours: String?
    var location: String?

    enum CodingKeys: String, CodingKey {
        case id, code, title, campus, instructor, location
        case officeHours = "office_hours"
    }
}

struct Deliverable: Codable, Identifiable, Hashable, Sendable {
    var id: UUID
    var title: String
    var kind: String
    var dueAt: Date?
    var estHours: Double?
    var spentHours: Double?
    var status: String
    var owner: String?          // course code or project name, from the view
    var ownerKind: String?
    var hoursLeft: Double?

    enum CodingKeys: String, CodingKey {
        case id, title, kind, status, owner
        case dueAt = "due_at", estHours = "est_hours", spentHours = "spent_hours"
        case ownerKind = "owner_kind", hoursLeft = "hours_left"
    }

    /// Short countdown for the rail: "22h", "6d", "—"
    var countdown: String {
        guard let h = hoursLeft else { return "—" }
        if h < 48 { return "\(Int(h.rounded()))h" }
        return "\(Int((h / 24).rounded()))d"
    }

    var urgency: Urgency {
        guard let h = hoursLeft else { return .none }
        if h < 24  { return .critical }
        if h < 168 { return .soon }
        return .none
    }
    enum Urgency { case critical, soon, none }
}

// MARK: - Term calendar

enum Term {
    static let start = "2026-08-31"
    static let end   = "2026-12-18"

    /// Ranges where classes don't meet.
    static let breaks: [(String, String)] = [
        ("2026-10-12", "2026-10-18"),   // fall break
        ("2026-11-26", "2026-11-29"),   // Thanksgiving
        ("2026-12-19", "2027-01-10")
    ]

    static func isBreak(_ ds: String) -> Bool {
        breaks.contains { ds >= $0.0 && ds <= $0.1 }
    }
}

enum DateKey {
    static let codes = ["MO","TU","WE","TH","FR","SA","SU"]

    private static let fmt: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    static func string(_ d: Date) -> String { fmt.string(from: d) }
    static func date(_ s: String) -> Date? { fmt.date(from: s) }

    static func weekdayCode(_ d: Date, calendar: Calendar = .current) -> String {
        // Calendar.weekday is 1=Sunday
        let w = calendar.component(.weekday, from: d)
        return codes[(w + 5) % 7]
    }

    static func monday(of d: Date, calendar: Calendar = .current) -> Date {
        let w = calendar.component(.weekday, from: d)
        let back = (w + 5) % 7
        return calendar.date(byAdding: .day, value: -back, to: calendar.startOfDay(for: d)) ?? d
    }
}


// MARK: - Day grid

/// Shared by the day timeline and the week grid so the two can't drift.
/// Same numbers as `H0`, `H1`, `PX` in semester-calendar.html.
enum DayGrid {
    static let startHour = 8
    static let endHour = 21
    static var height: CGFloat { CGFloat(endHour - startHour) * Metric.hourHeight }

    static func offset(forMinute m: Int) -> CGFloat {
        CGFloat(m - startHour * 60) / 60 * Metric.hourHeight
    }

    static func label(_ h: Int) -> String {
        "\(h % 12 == 0 ? 12 : h % 12)\(h >= 12 ? "PM" : "AM")"
    }

    /// 12-hour clock for a minutes-since-midnight value: 570 -> "9:30AM".
    static func clock(_ m: Int) -> String {
        let h = m / 60, mm = m % 60
        let hh = h % 12 == 0 ? 12 : h % 12
        let ampm = h >= 12 ? "PM" : "AM"
        return mm == 0 ? "\(hh)\(ampm)" : "\(hh):\(String(format: "%02d", mm))\(ampm)"
    }
}

/// Side-by-side placement for events that overlap.
enum DayLayout {
    struct Slot: Hashable {
        let event: CalEvent
        let column: Int
        let columns: Int
    }

    /// Greedy column packing, applied per cluster of transitively-overlapping
    /// events. The web version widths every block by the *day's* total column
    /// count, so a single 8am collision narrows an unrelated 7pm block to half
    /// width. Clustering keeps the narrowing local to events that actually
    /// collide, which is the only visible difference from the HTML.
    static func slots(for events: [CalEvent]) -> [Slot] {
        let sorted = events.sorted {
            let a = $0.startMinutes ?? 0, b = $1.startMinutes ?? 0
            if a != b { return a < b }
            return ($0.endMinutes ?? 0) < ($1.endMinutes ?? 0)
        }

        var out: [Slot] = []
        var cluster: [CalEvent] = []
        var clusterEnd = Int.min

        func flush() {
            guard !cluster.isEmpty else { return }
            var colEnds: [Int] = []
            var placed: [(CalEvent, Int)] = []
            for e in cluster {
                let s = e.startMinutes ?? 0
                let x = e.endMinutes ?? (s + 60)
                if let i = colEnds.firstIndex(where: { $0 <= s }) {
                    colEnds[i] = x
                    placed.append((e, i))
                } else {
                    colEnds.append(x)
                    placed.append((e, colEnds.count - 1))
                }
            }
            let n = colEnds.count
            out += placed.map { Slot(event: $0.0, column: $0.1, columns: n) }
            cluster.removeAll()
            clusterEnd = Int.min
        }

        for e in sorted {
            let s = e.startMinutes ?? 0
            let x = e.endMinutes ?? (s + 60)
            if !cluster.isEmpty && s >= clusterEnd { flush() }
            cluster.append(e)
            clusterEnd = max(clusterEnd, x)
        }
        flush()
        return out
    }
}

enum TimeKey {
    /// "08:30" — what Postgres `time` wants, and what the web editor sends.
    static func string(_ d: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.hour, .minute], from: d)
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }

    /// Parses "08:30" or "08:30:00" onto today's date, for a DatePicker to bind to.
    static func date(_ t: String?, fallback: Int, calendar: Calendar = .current) -> Date {
        let m = CalEvent.minutes(from: t) ?? fallback
        let base = calendar.startOfDay(for: Date())
        return calendar.date(byAdding: .minute, value: m, to: base) ?? base
    }
}
