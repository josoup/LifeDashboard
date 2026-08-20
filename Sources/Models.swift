import Foundation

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

    enum CodingKeys: String, CodingKey {
        case id, title, kind, location, days, notes, source, dismissed
        case fromDate = "from_date", toDate = "to_date", onDate = "on_date"
        case allDay = "all_day", startTime = "start_time", endTime = "end_time"
        case courseId = "course_id", updatedAt = "updated_at"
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
