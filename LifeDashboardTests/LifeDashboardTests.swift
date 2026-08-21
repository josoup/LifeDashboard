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
