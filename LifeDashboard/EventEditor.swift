import SwiftUI

/// Create / edit / delete one `cal_events` row. Field-for-field parity with the
/// editor in semester-calendar.html, plus the two validations the database
/// would otherwise accept as silently-broken data.
struct EventEditor: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var draft: CalEvent
    @State private var repeats: Bool
    @State private var picked: Set<String>
    @State private var onDate: Date
    @State private var fromDate: Date
    @State private var toDate: Date
    @State private var start: Date
    @State private var end: Date
    @State private var problem: String?
    @State private var working = false
    @State private var confirmingDelete = false

    private let isNew: Bool

    init(event: CalEvent) {
        _draft = State(initialValue: event)
        isNew = event.id == nil
        let days = event.days ?? []
        _repeats = State(initialValue: !days.isEmpty)
        _picked = State(initialValue: Set(days))
        _onDate = State(initialValue: DateKey.date(event.onDate ?? "") ?? Date())
        _fromDate = State(initialValue: DateKey.date(event.fromDate ?? "") ?? (DateKey.date(Term.start) ?? Date()))
        _toDate = State(initialValue: DateKey.date(event.toDate ?? "") ?? (DateKey.date(Term.end) ?? Date()))
        _start = State(initialValue: TimeKey.date(event.startTime, fallback: 9 * 60))
        _end = State(initialValue: TimeKey.date(event.endTime, fallback: 10 * 60))
    }

    var body: some View {
        ZStack {
            Ink.ikb.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: Metric.base * 1.5) {
                    title
                    identity
                    schedule
                    timing
                    notes
                    complaint
                    actions
                    provenance
                }
                .padding(Metric.margin)
            }
        }
        .tint(Ink.canvas)
    }

    // MARK: Pieces

    // The form in four sections: what it is, when it repeats, what time it
    // runs, and the free text. Grouping is for reading, not for the compiler —
    // ViewBuilder's buildPartialBlock means a flat list would compile too.
    @ViewBuilder private var identity: some View {
        field("Title") {
            PlateField(text: $draft.title, placeholder: "Untitled")
        }
        field("Kind") { kindPicker }
        field("Where") {
            PlateField(text: Binding($draft.location, replacingNilWith: ""),
                       placeholder: "Room, building, campus")
        }
    }

    @ViewBuilder private var schedule: some View {
        SwitchRow(label: "Repeats weekly", isOn: $repeats)
        if repeats {
            field("Days") { dayPicker }
            HStack(spacing: Metric.gutter) {
                field("From") { DateField(date: $fromDate) }
                field("To") { DateField(date: $toDate) }
            }
        } else {
            field("Date") { DateField(date: $onDate) }
        }
    }

    @ViewBuilder private var timing: some View {
        SwitchRow(label: "All day", isOn: $draft.allDay)
        if !draft.allDay {
            HStack(spacing: Metric.gutter) {
                field("Start") { TimeField(date: $start) }
                field("End") { TimeField(date: $end) }
            }
        }
    }

    private var notes: some View {
        field("Notes") {
            PlateField(text: Binding($draft.notes, replacingNilWith: ""),
                       placeholder: "", multiline: true)
        }
    }

    @ViewBuilder private var complaint: some View {
        if let problem {
            Text(problem.uppercased())
                .font(.mono(9, weight: .semibold))
                .tracking(0.6)
                .foregroundStyle(Ink.canvas)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var title: some View {
        DisplayText(text: isNew ? "New" : "Edit", size: 32)
            .foregroundStyle(Ink.w100)
            .padding(.bottom, Metric.base * 0.5)
    }

    private func field<C: View>(_ label: String, @ViewBuilder content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            MonoLabel(text: label, size: 8.5).foregroundStyle(Ink.w60)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var kindPicker: some View {
        // Eight chips rather than a system Menu: the whole set is visible, and
        // it stays inside the palette instead of borrowing UIKit's grey.
        FlowRow(spacing: 5) {
            ForEach(EventKind.all, id: \.self) { k in
                let on = draft.kind == k
                Button { draft.kind = k } label: {
                    Text(k.uppercased())
                        .font(.mono(8.5, weight: .semibold))
                        .tracking(0.8)
                        .foregroundStyle(on ? Ink.ikb : Ink.w75)
                        .padding(.horizontal, 9)
                        .frame(height: 30)
                        .background(on ? Ink.plate : Ink.recess)
                        .clipShape(RoundedRectangle(cornerRadius: Metric.rSmall, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var dayPicker: some View {
        HStack(spacing: 4) {
            ForEach(DateKey.codes, id: \.self) { code in
                let on = picked.contains(code)
                Button {
                    if on { picked.remove(code) } else { picked.insert(code) }
                } label: {
                    Text(code)
                        .font(.mono(9, weight: .semibold))
                        .foregroundStyle(on ? Ink.ikb : Ink.w75)
                        .frame(maxWidth: .infinity)
                        .frame(height: Metric.tap)
                        .background(on ? Ink.plate : Ink.recess)
                        .clipShape(RoundedRectangle(cornerRadius: Metric.rSmall, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var actions: some View {
        HStack(spacing: Metric.gutter) {
            Button { Task { await commit() } } label: {
                Text("Save").font(.mono(11, weight: .semibold)).tracking(1)
                    .foregroundStyle(Ink.ikb)
                    .frame(maxWidth: .infinity).frame(height: Metric.tap)
                    .background(Ink.plate)
                    .clipShape(RoundedRectangle(cornerRadius: Metric.rButton, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(working)
            .opacity(working ? 0.5 : 1)

            Button { dismiss() } label: {
                Text("Cancel").font(.mono(11, weight: .semibold)).tracking(1)
                    .foregroundStyle(Ink.w75)
                    .frame(maxWidth: .infinity).frame(height: Metric.tap)
                    .background(Ink.recess)
                    .clipShape(RoundedRectangle(cornerRadius: Metric.rButton, style: .continuous))
            }
            .buttonStyle(.plain)

            if !isNew {
                Button { confirmingDelete = true } label: {
                    Text("Delete").font(.mono(11, weight: .semibold)).tracking(1)
                        .foregroundStyle(Ink.canvas)
                        .frame(maxWidth: .infinity).frame(height: Metric.tap)
                        .background(Ink.recess)
                        .clipShape(RoundedRectangle(cornerRadius: Metric.rButton, style: .continuous))
                }
                .buttonStyle(.plain)
                .confirmationDialog("Delete this event?", isPresented: $confirmingDelete, titleVisibility: .visible) {
                    Button("Delete", role: .destructive) { Task { await remove() } }
                    Button("Keep", role: .cancel) {}
                }
            }
        }
        .padding(.top, Metric.base)
    }

    private var provenance: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("Source · \(draft.source.uppercased())")
                .font(.mono(8.5, weight: .semibold)).tracking(0.8)
                .foregroundStyle(Ink.w60)
            if draft.isAssumed {
                Text("I guessed this. Saving marks it confirmed by you.")
                    .font(.mono(8.5)).foregroundStyle(Ink.canvas)
            }
            if let u = draft.updatedAt {
                Text(updatedLine(u))
                    .font(.mono(8.5)).foregroundStyle(Ink.w45)
            }
        }
        .padding(.top, Metric.base)
    }

    /// Built with statements rather than inline in the `Text`. Interpolation
    /// concatenated with `optional.map { } ?? ""` is a well-known way to send
    /// Swift's type checker exponential inside a ViewBuilder.
    private func updatedLine(_ at: Date) -> String {
        var line = "Updated " + at.formatted(date: .abbreviated, time: .shortened)
        if let by = draft.updatedBy { line += " by " + by }
        return line
    }

    // MARK: Commit

    /// The two rules the database can't enforce for us. `one_shape` is satisfied
    /// by an empty `days` array, so a weekly event with nothing ticked saves
    /// cleanly and then never appears on any day — silent data loss. And a
    /// negative duration clamps to a 30pt block that lies about its length.
    private func validate() -> String? {
        if repeats && picked.isEmpty { return "Pick at least one day, or turn off repeats." }
        if !draft.allDay && TimeKey.string(end) <= TimeKey.string(start) {
            return "Ends before it starts."
        }
        return nil
    }

    private func commit() async {
        if let bad = validate() { withAnimation(Motion.standard) { problem = bad }; return }
        problem = nil
        working = true
        defer { working = false }

        var row = draft
        row.title = draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "Untitled" : draft.title.trimmingCharacters(in: .whitespacesAndNewlines)
        row.location = blankToNil(draft.location)
        row.notes = blankToNil(draft.notes)

        if repeats {
            row.days = DateKey.codes.filter { picked.contains($0) }   // stable MO…SU order
            row.fromDate = DateKey.string(fromDate)
            row.toDate = DateKey.string(toDate)
            row.onDate = nil
        } else {
            row.days = nil
            row.fromDate = nil
            row.toDate = nil
            row.onDate = DateKey.string(onDate)
        }

        if draft.allDay {
            row.startTime = nil
            row.endTime = nil
        } else {
            row.startTime = TimeKey.string(start)
            row.endTime = TimeKey.string(end)
        }

        await store.save(row)
        if store.error == nil { dismiss() } else { problem = store.error }
    }

    private func remove() async {
        working = true
        defer { working = false }
        await store.delete(draft)
        if store.error == nil { dismiss() } else { problem = store.error }
    }

    private func blankToNil(_ s: String?) -> String? {
        let t = (s ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : t
    }
}

// MARK: - Controls
// Hand-built so the sheet stays in the IKB palette. A stock TextField or Toggle
// drops system grey and a system tint into a design that has neither.

struct PlateField: View {
    @Binding var text: String
    var placeholder = ""
    var multiline = false

    var body: some View {
        Group {
            if multiline {
                TextField(placeholder, text: $text, axis: .vertical)
                    .lineLimit(3...6)
            } else {
                TextField(placeholder, text: $text)
            }
        }
        .textFieldStyle(.plain)
        .font(.mono(11))
        .foregroundStyle(Ink.ikb)
        .padding(.horizontal, 10)
        .padding(.vertical, 11)
        .frame(minHeight: Metric.tap, alignment: .leading)
        .background(Ink.plate)
        .clipShape(RoundedRectangle(cornerRadius: Metric.rSmall, style: .continuous))
    }
}

struct DateField: View {
    @Binding var date: Date
    var body: some View {
        DatePicker("", selection: $date, displayedComponents: .date)
            .labelsHidden()
            .font(.mono(11))
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(minHeight: Metric.tap)
    }
}

struct TimeField: View {
    @Binding var date: Date
    var body: some View {
        DatePicker("", selection: $date, displayedComponents: .hourAndMinute)
            .labelsHidden()
            .font(.mono(11))
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(minHeight: Metric.tap)
    }
}

struct SwitchRow: View {
    let label: String
    @Binding var isOn: Bool

    var body: some View {
        Button { withAnimation(Motion.standard) { isOn.toggle() } } label: {
            HStack(spacing: 10) {
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(isOn ? Ink.plate : .clear)
                    .frame(width: 18, height: 18)
                    .overlay {
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .strokeBorder(isOn ? .clear : Ink.rule, lineWidth: 1)
                    }
                    .overlay {
                        if isOn {
                            Text("✓").font(.mono(10, weight: .semibold)).foregroundStyle(Ink.ikb)
                        }
                    }
                Text(label.uppercased())
                    .font(.mono(9.5, weight: .semibold)).tracking(0.8)
                    .foregroundStyle(Ink.w75)
                Spacer()
            }
            .frame(minHeight: Metric.tap)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Wraps chips onto as many rows as they need. The kind list is eight items
/// and won't fit one line on a phone.
struct FlowRow: Layout {
    var spacing: CGFloat = 5

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x + s.width > maxWidth && x > 0 {
                x = 0; y += rowHeight + spacing; rowHeight = 0
            }
            x += s.width + spacing
            rowHeight = max(rowHeight, s.height)
        }
        return CGSize(width: maxWidth == .infinity ? x : maxWidth, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x + s.width > bounds.maxX && x > bounds.minX {
                x = bounds.minX; y += rowHeight + spacing; rowHeight = 0
            }
            v.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(s))
            x += s.width + spacing
            rowHeight = max(rowHeight, s.height)
        }
    }
}

extension Binding where Value == String {
    /// Lets a `String?` column bind to a TextField without the view knowing.
    init(_ source: Binding<String?>, replacingNilWith fallback: String) {
        self.init(get: { source.wrappedValue ?? fallback },
                  set: { source.wrappedValue = $0 })
    }
}
