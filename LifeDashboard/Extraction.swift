import Foundation

/// A proposal waiting in the review sweep. Mirrors
/// `supabase/functions/_shared/extraction.ts`, which is authoritative — if the
/// two disagree, that file is right and this one is stale.
struct Extraction: Codable, Identifiable, Hashable, Sendable {
    var id: UUID
    var sourceId: UUID?
    var type: String
    var payload: Payload
    var confidence: Double?
    var status: String
    var committedTable: String?
    var committedId: UUID?
    var reviewedAt: Date?
    var createdAt: Date?

    enum CodingKeys: String, CodingKey {
        case id, type, payload, confidence, status
        case sourceId = "source_id", committedTable = "committed_table"
        case committedId = "committed_id", reviewedAt = "reviewed_at"
        case createdAt = "created_at"
    }

    /// Where approving sends it. Nil for fact / idea — no table exists, so the
    /// extraction row IS the record — and for `change`, which edits a row that
    /// already exists rather than creating one.
    var destination: String? {
        switch type {
        case "commitment":  return "cal_events"
        case "deliverable": return "deliverables"
        case "task":        return "tasks"
        case "opportunity": return "opportunities"
        case "person":      return "people"
        default:            return nil
        }
    }

    var isPending: Bool { status == "pending" }
}

struct Payload: Codable, Hashable, Sendable {
    var v: Int
    var title: String
    var detail: String?
    var evidence: Evidence
    var assumed: [String]
    var commit: Commit

    /// Did the model infer this field rather than read it? The review card marks
    /// exactly these, which is the whole mechanism by which a guess is stopped
    /// from rendering as fact.
    func inferred(_ field: String) -> Bool { assumed.contains(field) }
}

struct Evidence: Codable, Hashable, Sendable {
    /// Verbatim from the source. Never paraphrased — the reviewer confirms the
    /// claim from this line without opening the original.
    var quote: String
    var page: Int?
}

/// Superset of the destination tables' columns. Every field optional; which
/// ones are legal per type is enforced in extraction.ts before insert.
///
/// No field ever holds a UUID. Courses arrive as `courseCode` ("MATH H215A"),
/// change targets as `targetTitle`; the queue resolves both at approve time,
/// because the model cannot know an id and an invented one points nowhere.
struct Commit: Codable, Hashable, Sendable {
    var title: String?
    var kind: String?
    var notes: String?
    var location: String?
    var url: String?

    var days: [String]?
    var fromDate: String?
    var toDate: String?
    var onDate: String?
    var allDay: Bool?
    var startTime: String?
    var endTime: String?

    var courseCode: String?
    var dueAt: String?
    var weight: Double?
    var estHours: Double?
    var concepts: [String]?

    var opensOn: String?
    var closesOn: String?
    var happensOn: String?

    var name: String?
    var email: String?
    var role: String?
    var org: String?
    var context: String?
    var owed: String?
    var lastContact: String?

    /// Who a task is owed to, by name — resolved to tasks.person_id at approve
    /// time. `owed` above is the mirror: what a person is owed by you.
    var owedTo: String?

    var targetTable: String?
    var targetTitle: String?
    var setField: String?
    var setValue: String?

    enum CodingKeys: String, CodingKey {
        case title, kind, notes, location, url, days, concepts, weight
        case name, email, role, org, context, owed
        case fromDate = "from_date", toDate = "to_date", onDate = "on_date"
        case allDay = "all_day", startTime = "start_time", endTime = "end_time"
        case courseCode = "course_code", dueAt = "due_at", estHours = "est_hours"
        case opensOn = "opens_on", closesOn = "closes_on", happensOn = "happens_on"
        case lastContact = "last_contact", owedTo = "owed_to"
        case targetTable = "target_table"
        case targetTitle = "target_title", setField = "set_field", setValue = "set_value"
    }

    /// The line the sweep reads under the title — what this would actually do.
    var summary: String {
        var bits: [String] = []
        if let courseCode { bits.append(courseCode) }
        if let owedTo { bits.append("→ " + owedTo) }
        if let dueAt { bits.append("due " + String(dueAt.prefix(10))) }
        if let onDate { bits.append(onDate) }
        if let days, !days.isEmpty { bits.append(days.joined(separator: "/")) }
        if let startTime { bits.append(startTime) }
        if let location { bits.append(location) }
        if let estHours { bits.append("\(Int(estHours))h") }
        return bits.joined(separator: " · ")
    }
}
