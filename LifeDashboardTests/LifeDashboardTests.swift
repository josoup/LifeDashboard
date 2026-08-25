import Testing
import Foundation
@testable import LifeDashboard

/// Convenience builder — the memberwise init is long and most fields don't
/// matter to any one test.
private func event(kind: String = "class",
                   days: [String]? = nil,
                   onDate: String? = nil,
                   from: String? = nil,
                   to: String? = nil,
                   start: String? = "09:00",
                   end: String? = "10:00",
                   allDay: Bool = false,
                   dismissed: Bool = false) -> CalEvent {
    CalEvent(id: nil, title: "T", kind: kind, location: nil,
             days: days, fromDate: from, toDate: to, onDate: onDate,
             allDay: allDay, startTime: start, endTime: end,
             notes: nil, source: "test", dismissed: dismissed,
             courseId: nil, updatedAt: nil, updatedBy: nil)
}

private func day(_ s: String) -> Date { DateKey.date(s)! }

// MARK: - Time parsing

@Suite("Time parsing")
struct TimeParsing {
    /// Postgres `time` comes back as "08:30:00", the editor writes "08:30".
    /// Both have to work — HANDOFF.md flags this as a don't-"fix"-it.
    @Test("accepts both the padded and unpadded forms")
    func bothFormats() {
        #expect(CalEvent.minutes(from: "08:30") == 510)
        #expect(CalEvent.minutes(from: "08:30:00") == 510)
        #expect(CalEvent.minutes(from: nil) == nil)
        #expect(CalEvent.minutes(from: "garbage") == nil)
    }

    @Test("end defaults to an hour after start when absent")
    func impliedEnd() {
        #expect(event(start: "09:00", end: nil).endMinutes == 600)
    }

    @Test("round-trips through the DatePicker representation")
    func roundTrip() {
        #expect(TimeKey.string(TimeKey.date("08:30:00", fallback: 0)) == "08:30")
    }
}

// MARK: - Occurrence

@Suite("Occurrence")
struct Occurrence {
    // 2026-08-31 is the Monday the term starts; 09-02 is that Wednesday.
    @Test("weekday codes are Monday-indexed")
    func weekdayCodes() {
        #expect(DateKey.weekdayCode(day("2026-08-31")) == "MO")
        #expect(DateKey.weekdayCode(day("2026-09-02")) == "WE")
        #expect(DateKey.weekdayCode(day("2026-09-06")) == "SU")
    }

    @Test("Sunday belongs to the week that just ended")
    func mondayOf() {
        #expect(DateKey.string(DateKey.monday(of: day("2026-09-06"))) == "2026-08-31")
        #expect(DateKey.string(DateKey.monday(of: day("2026-08-31"))) == "2026-08-31")
    }

    @Test("a recurring event lands only on its own weekdays")
    func recurring() {
        let mwf = event(days: ["MO", "WE", "FR"])
        #expect(mwf.occurs(on: day("2026-09-02")))
        #expect(!mwf.occurs(on: day("2026-09-03")))
    }

    @Test("the recurrence window clips both ends")
    func window() {
        let e = event(days: ["WE"], from: "2026-09-09", to: "2026-09-16")
        #expect(!e.occurs(on: day("2026-09-02")))
        #expect(e.occurs(on: day("2026-09-09")))
        #expect(e.occurs(on: day("2026-09-16")))
        #expect(!e.occurs(on: day("2026-09-23")))
    }

    /// Classes don't meet over fall break, but the block marking the break does.
    @Test("break suppresses classes but not the break itself")
    func breaks() {
        let wednesday = day("2026-10-14")          // inside 10-12 … 10-18
        #expect(Term.isBreak("2026-10-14"))
        #expect(!event(kind: "class", days: ["WE"]).occurs(on: wednesday))
        #expect(event(kind: "break", days: ["WE"]).occurs(on: wednesday))
    }

    @Test("a one-off ignores weekdays entirely")
    func oneOff() {
        let e = event(onDate: "2026-09-01")
        #expect(e.occurs(on: day("2026-09-01")))
        #expect(!e.occurs(on: day("2026-09-08")))
    }

    @Test("dismissed events never occur")
    func dismissed() {
        #expect(!event(days: ["WE"], dismissed: true).occurs(on: day("2026-09-02")))
    }
}

// MARK: - Layout

@Suite("Day layout")
struct Layout {
    @Test("events that don't collide each get the full width")
    func disjoint() {
        let slots = DayLayout.slots(for: [
            event(start: "09:00", end: "10:00"),
            event(start: "11:00", end: "12:00"),
        ])
        #expect(slots.count == 2)
        #expect(slots.allSatisfy { $0.columns == 1 })
    }

    @Test("overlapping events split into side-by-side columns")
    func overlap() {
        let slots = DayLayout.slots(for: [
            event(start: "09:00", end: "10:00"),
            event(start: "09:30", end: "10:30"),
        ])
        #expect(slots.count == 2)
        #expect(slots.allSatisfy { $0.columns == 2 })
        #expect(Set(slots.map(\.column)) == [0, 1])
    }

    /// The reason this doesn't just copy the web version's algorithm: there,
    /// every block is widthed by the *day's* column count, so this 7pm event
    /// would render at half width because of a collision that morning.
    @Test("narrowing stays local to the events that actually collide")
    func clustersAreIndependent() {
        let slots = DayLayout.slots(for: [
            event(start: "09:00", end: "10:00"),
            event(start: "09:30", end: "10:30"),
            event(start: "19:00", end: "20:00"),
        ])
        let evening = try! #require(slots.first { $0.event.startMinutes == 19 * 60 })
        #expect(evening.columns == 1)
        #expect(slots.filter { $0.event.startMinutes != 19 * 60 }.allSatisfy { $0.columns == 2 })
    }

    @Test("a freed column is reused rather than adding a new one")
    func columnReuse() {
        // 9–10 and 10–11 don't overlap each other, but both overlap 9–11,
        // so the cluster needs two columns, not three.
        let slots = DayLayout.slots(for: [
            event(start: "09:00", end: "11:00"),
            event(start: "09:00", end: "10:00"),
            event(start: "10:00", end: "11:00"),
        ])
        #expect(slots.allSatisfy { $0.columns == 2 })
    }
}

// MARK: - Deliverables

@Suite("Deliverable countdown")
struct Countdown {
    private func d(_ hoursLeft: Double?) -> Deliverable {
        Deliverable(id: UUID(), title: "T", kind: "assignment", dueAt: nil,
                    estHours: nil, spentHours: nil, status: "open",
                    owner: nil, ownerKind: nil, hoursLeft: hoursLeft)
    }

    /// v_upcoming_deliverables returns null hours_left for undated rows —
    /// the fix noted in HANDOFF.md. Null must not read as urgent.
    @Test("an undated deliverable is not critical")
    func undated() {
        #expect(d(nil).countdown == "—")
        #expect(d(nil).urgency == .none)
    }

    @Test("under two days counts in hours, beyond that in days")
    func units() {
        #expect(d(22).countdown == "22h")
        #expect(d(144).countdown == "6d")
    }

    @Test("urgency steps at a day and a week")
    func thresholds() {
        #expect(d(12).urgency == .critical)
        #expect(d(100).urgency == .soon)
        #expect(d(400).urgency == .none)
    }
}

// MARK: - Postgres timestamps

@Suite("Postgres timestamps")
struct Timestamps {
    /// The exact string PostgREST returns for a timestamptz column, taken from
    /// cal_events.updated_at rather than invented.
    static let micro = "2026-08-21T07:56:00.063797+00:00"

    @Test("the six-digit fraction Postgres actually sends is parsed")
    func microseconds() throws {
        let d = try #require(Supa.date(from: Self.micro))
        // Clamped to milliseconds, so 1787298960.063 not .063797.
        #expect(abs(d.timeIntervalSince1970 - 1787298960.063) < 0.0005)
    }

    /// Written the other way round first, on the belief that
    /// .withFractionalSeconds accepts exactly three digits. CI disproved it:
    /// Foundation on this toolchain parses six digits and truncates to
    /// milliseconds. Recorded as the fact it is, so the day it changes is
    /// visible rather than silent.
    @Test("Foundation does parse the six-digit fraction, truncating to ms")
    func foundationHandlesMicroseconds() throws {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let d = try #require(f.date(from: Self.micro))
        #expect(abs(d.timeIntervalSince1970 - 1787298960.063) < 0.0005)
    }

    /// The branch that is genuinely load-bearing. Postgres omits the fraction
    /// entirely when it is zero, and .withFractionalSeconds *requires* one —
    /// so the no-fraction fallback in Supa.date is what stops a whole-second
    /// timestamp from failing to decode.
    @Test("a whole-second timestamp has no fraction and still parses")
    func wholeSecond() {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        #expect(f.date(from: "2026-08-21T07:56:00+00:00") == nil)
        #expect(Supa.date(from: "2026-08-21T07:56:00+00:00") != nil)
    }

    @Test("three digits and no fraction both still work")
    func otherShapes() {
        #expect(Supa.date(from: "2026-08-21T07:56:00.063+00:00") != nil)
        #expect(Supa.date(from: "2026-08-21T07:56:00+00:00") != nil)
        #expect(Supa.date(from: "2026-08-21T07:56:00Z") != nil)
    }

    @Test("garbage stays nil rather than becoming a wrong date")
    func garbage() {
        #expect(Supa.date(from: "not a date") == nil)
        #expect(Supa.date(from: "") == nil)
    }

    @Test("clamping only fires when there is something to clamp")
    func clamping() {
        #expect(Supa.clampFraction(Self.micro) == "2026-08-21T07:56:00.063+00:00")
        #expect(Supa.clampFraction("2026-08-21T07:56:00.063+00:00") == nil)
        #expect(Supa.clampFraction("2026-08-21T07:56:00+00:00") == nil)
    }

    /// The round trip Store.save depends on: decode a row, send it back.
    @Test("a decoded timestamp survives the encoder")
    func roundTrip() throws {
        struct Row: Codable { var at: Date }
        let json = Data("{\"at\":\"\(Self.micro)\"}".utf8)
        let row = try Supa.decoder.decode(Row.self, from: json)
        let back = try Supa.encoder.encode(row)
        let again = try Supa.decoder.decode(Row.self, from: back)
        #expect(abs(again.at.timeIntervalSince1970 - row.at.timeIntervalSince1970) < 0.0005)
    }
}

// MARK: - The extractions contract

@Suite("Extractions contract")
struct Extractions {
    /// Shaped exactly as an intake would write it — the row, with type and
    /// confidence as columns and the rest inside payload.
    static let row = """
    {
      "id": "3f1b6a2e-0c44-4f8a-9c1d-8e2b5a7d9f10",
      "source_id": "8a2c1d4e-5f60-4718-9b3a-2c4d6e8f0a12",
      "type": "deliverable",
      "confidence": 0.82,
      "status": "pending",
      "committed_table": null,
      "committed_id": null,
      "reviewed_at": null,
      "created_at": "2026-08-21T07:56:00.063797+00:00",
      "payload": {
        "v": 1,
        "title": "Problem Set 3",
        "detail": "Weighted 10% of the final grade.",
        "evidence": {
          "quote": "Problem Set 3 — due Thursday, 24 September, 11:59pm (10%)",
          "page": 2
        },
        "assumed": ["est_hours"],
        "commit": {
          "title": "Problem Set 3",
          "kind": "problem_set",
          "course_code": "MATH H215A",
          "due_at": "2026-09-24T23:59:00+00:00",
          "weight": 10,
          "est_hours": 4,
          "concepts": ["eigenvalues", "diagonalisation"]
        }
      }
    }
    """

    private func decoded() throws -> Extraction {
        try Supa.decoder.decode(Extraction.self, from: Data(Self.row.utf8))
    }

    @Test("a realistic proposal decodes end to end")
    func decodes() throws {
        let e = try decoded()
        #expect(e.type == "deliverable")
        #expect(e.confidence == 0.82)
        #expect(e.isPending)
        #expect(e.payload.commit.courseCode == "MATH H215A")
        #expect(e.payload.commit.concepts == ["eigenvalues", "diagonalisation"])
        #expect(e.payload.evidence.page == 2)
    }

    /// The whole point of `assumed`. est_hours was inferred; weight was read.
    /// If this ever stops working, guesses start rendering as fact.
    @Test("inferred fields are distinguishable from read ones")
    func assumedMarking() throws {
        let p = try decoded().payload
        #expect(p.inferred("est_hours"))
        #expect(!p.inferred("weight"))
        #expect(!p.inferred("due_at"))
    }

    @Test("evidence is a verbatim span, not a paraphrase")
    func evidenceIsQuoted() throws {
        let q = try decoded().payload.evidence.quote
        #expect(q.contains("Problem Set 3"))
        #expect(q.contains("24 September"))
    }

    /// Two of the eight types have no destination table, and `change` edits a
    /// row instead of inserting one. That is by design — the extraction row is
    /// the record — but it has to be explicit, or approve tries to insert into
    /// a table that isn't there.
    ///
    /// `task` used to be in that bucket. It is not any more: an approved task
    /// is actionable, and leaving actionable rows in the queue makes the queue
    /// a to-do list. `fact` and `idea` stay because neither is something you
    /// can do.
    @Test("types map to the right destination, including the empty ones")
    func destinations() throws {
        func dest(_ t: String) -> String? {
            var e = try! decoded(); e.type = t; return e.destination
        }
        #expect(dest("commitment") == "cal_events")
        #expect(dest("deliverable") == "deliverables")
        #expect(dest("task") == "tasks")
        #expect(dest("opportunity") == "opportunities")
        #expect(dest("person") == "people")
        #expect(dest("fact") == nil)
        #expect(dest("idea") == nil)
        #expect(dest("change") == nil)
        // An unknown type must not silently pick a table.
        #expect(dest("nonsense") == nil)
    }

    // MARK: - The sweep's wire format
    //
    // approve_extraction and reject_extraction are called by name with named
    // parameters. Postgres applies its own defaults for anything it is not
    // sent, so a misspelled key does not raise — it quietly approves with the
    // stored payload instead of the reviewer's edits. These pin the names.

    private func encode(_ v: some Encodable) throws -> [String: Any] {
        let data = try Supa.encoder.encode(v)
        return try #require(
            JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    @Test("approve sends exactly the parameter names the function declares")
    func approveParams() throws {
        let id = UUID()
        var commit = Commit()
        commit.title = "Corrected title"
        let json = try encode(
            Store.ApproveParams(id: id, commit: commit, by: "josue"))

        #expect(json.keys.sorted() == ["p_by", "p_commit", "p_id"])
        #expect(json["p_id"] as? String == id.uuidString)
        #expect(json["p_by"] as? String == "josue")
        let sent = try #require(json["p_commit"] as? [String: Any])
        #expect(sent["title"] as? String == "Corrected title")
        // Unset fields must not be sent as nulls: p_commit REPLACES the stored
        // commit, so a null here would erase a field rather than leave it.
        #expect(sent.keys.sorted() == ["title"])
    }

    /// No edits means no `p_commit` at all, which is what makes the function
    /// fall back to the payload it already has. Sending an explicit null would
    /// do the same thing here, but sending an empty object would wipe it.
    @Test("approving an unedited proposal omits p_commit entirely")
    func approveWithoutEdits() throws {
        let json = try encode(
            Store.ApproveParams(id: UUID(), commit: nil, by: "josue"))
        #expect(json.keys.sorted() == ["p_by", "p_id"])
    }

    @Test("reject sends only the id")
    func rejectParams() throws {
        let id = UUID()
        let json = try encode(Store.RejectParams(id: id))
        #expect(json.keys.sorted() == ["p_id"])
        #expect(json["p_id"] as? String == id.uuidString)
    }

    /// The card reads its summary off the edited commit, not the stored one, so
    /// a correction is visible before you commit to it.
    @Test("editing the commit changes what the card says approving will do")
    func editedSummary() throws {
        var commit = try decoded().payload.commit
        #expect(commit.summary.contains("MATH H215A"))
        commit.courseCode = "POLS B245"
        #expect(commit.summary.contains("POLS B245"))
        #expect(!commit.summary.contains("MATH H215A"))
    }

    /// owed_to is the field the tasks table added, and it is the one a task
    /// most needs on screen: a task with no owed-to is just a note.
    @Test("owed_to decodes and reaches the summary line")
    func owedTo() throws {
        var e = try decoded()
        e.payload.commit.owedTo = "Dr. Chen"
        #expect(e.payload.commit.summary.contains("Dr. Chen"))

        let back = try Supa.decoder.decode(
            Extraction.self, from: try Supa.encoder.encode(e))
        #expect(back.payload.commit.owedTo == "Dr. Chen")
    }

    @Test("the summary line says what approving would do")
    func summary() throws {
        let s = try decoded().payload.commit.summary
        #expect(s.contains("MATH H215A"))
        #expect(s.contains("due 2026-09-24"))
        #expect(s.contains("4h"))
    }

    @Test("a payload survives a round trip")
    func roundTrip() throws {
        let original = try decoded()
        let back = try Supa.decoder.decode(
            Extraction.self, from: try Supa.encoder.encode(original))
        #expect(back.payload == original.payload)
        #expect(back.type == original.type)
    }

    /// The model must never emit an id. A uuid in course_code means it invented
    /// one, and the row would point at nothing.
    @Test("courses are named, not identified")
    func noUUIDs() throws {
        let code = try #require(decoded().payload.commit.courseCode)
        #expect(!code.contains("-") || code.split(separator: "-").count < 5)
    }
}
