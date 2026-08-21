import SwiftUI

/// Seven-day grid, Monday anchored — parity with semester-calendar.html.
struct WeekView: View {
    @Environment(Store.self) private var store
    var onSelect: (CalEvent) -> Void = { _ in }
    var onAdd: (Date) -> Void = { _ in }

    @State private var anchor = WeekView.startAnchor()

    private var days: [Date] { store.week(of: anchor) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            dayHeads
            allDayRow
            ScrollView {
                HStack(alignment: .top, spacing: 0) {
                    HourGutter()
                    grid
                }
                .padding(.bottom, Metric.margin)
            }
        }
        .padding(.horizontal, Metric.margin)
        .task { await store.load() }
    }

    // MARK: Header

    private var header: some View {
        VStack(alignment: .leading, spacing: Metric.base) {
            VStack(alignment: .leading, spacing: 2) {
                MonoLabel(text: rangeLabel, size: 10).foregroundStyle(Ink.w60)
                DisplayText(text: "Week", size: 40).foregroundStyle(Ink.w100)
            }
            HStack(spacing: Metric.gutter) {
                navButton("‹", "Previous week") { shift(-7) }
                navButton("Today", "This week") { withAnimation(Motion.standard) { anchor = Self.startAnchor() } }
                navButton("›", "Next week") { shift(7) }
                Spacer()
                navButton("+", "New event") { onAdd(addTarget) }
            }
        }
        .padding(.top, Metric.base * 2)
        .padding(.bottom, Metric.base * 1.5)
    }

    private func navButton(_ label: String, _ hint: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label.uppercased())
                .font(.mono(10, weight: .semibold))
                .tracking(1.2)
                .foregroundStyle(Ink.w75)
                .frame(minWidth: Metric.tap, minHeight: Metric.tap)
                .background(Ink.recess)
                .clipShape(RoundedRectangle(cornerRadius: Metric.rSmall, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(hint)
    }

    private var rangeLabel: String {
        guard let first = days.first, let last = days.last else { return "" }
        let a: String = first.formatted(.dateTime.month(.abbreviated).day())
        let b: String = last.formatted(.dateTime.month(.abbreviated).day().year())
        return a + " — " + b
    }

    /// A new event lands on today when today is on screen, otherwise on the
    /// Monday you're looking at — never silently on a week you can't see.
    private var addTarget: Date {
        let today = DateKey.string(Date())
        return days.first { DateKey.string($0) == today } ?? anchor
    }

    private func shift(_ d: Int) {
        guard let next = Calendar.current.date(byAdding: .day, value: d, to: anchor) else { return }
        withAnimation(Motion.standard) { anchor = next }
    }

    // MARK: Rows

    private var dayHeads: some View {
        HStack(alignment: .bottom, spacing: 0) {
            Color.clear.frame(width: 34, height: 1)
            ForEach(days, id: \.self) { d in
                let today = DateKey.string(d) == DateKey.string(Date())
                VStack(spacing: 1) {
                    Text(d.formatted(.dateTime.weekday(.abbreviated)).uppercased())
                        .font(.mono(7.5, weight: .semibold)).tracking(0.6)
                    Text(d.formatted(.dateTime.day()))
                        .font(.display(13))
                }
                .foregroundStyle(today ? Ink.ikb : (isBreak(d) ? Ink.w45 : Ink.w75))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 5)
                .background(today ? Ink.plate : .clear)
                .clipShape(RoundedRectangle(cornerRadius: Metric.rSmall, style: .continuous))
            }
        }
        .padding(.bottom, 6)
    }

    @ViewBuilder private var allDayRow: some View {
        let cols = days.map { store.allDay(on: $0) }
        if cols.contains(where: { !$0.isEmpty }) {
            HStack(alignment: .top, spacing: 0) {
                Color.clear.frame(width: 34, height: 1)
                ForEach(days.indices, id: \.self) { i in
                    VStack(spacing: 2) {
                        ForEach(cols[i], id: \.self) { e in
                            ChipRow(event: e, dense: true).onTapGesture { onSelect(e) }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .top)
                    .padding(.horizontal, 1)
                }
            }
            .padding(.bottom, 6)
        }
    }

    private var grid: some View {
        ZStack(alignment: .topLeading) {
            GridLines()
            HStack(spacing: 0) {
                ForEach(days.indices, id: \.self) { i in
                    let d = days[i]
                    ZStack(alignment: .topLeading) {
                        // Classes don't meet over break, so the column reads as
                        // stepped-back rather than merely empty.
                        if isBreak(d) { Ink.recess.opacity(0.5) }
                        DayColumn(events: store.timed(on: d), dense: true, onSelect: onSelect)
                        if DateKey.string(d) == DateKey.string(Date()) { NowLine() }
                    }
                    .frame(maxWidth: .infinity)
                    .overlay(alignment: .leading) {
                        if i > 0 { Rectangle().fill(Ink.rule).frame(width: 1) }
                    }
                }
            }
        }
        .frame(height: DayGrid.height)
    }

    private func isBreak(_ d: Date) -> Bool { Term.isBreak(DateKey.string(d)) }

    /// Opens on the current week, clamped into the term — in July that's the
    /// first week of classes, not an empty grid five weeks out.
    static func startAnchor() -> Date {
        let now = Date()
        guard let a = DateKey.date(Term.start), let b = DateKey.date(Term.end) else {
            return DateKey.monday(of: now)
        }
        return DateKey.monday(of: now < a ? a : (now > b ? b : now))
    }
}
