import SwiftUI

struct TodayView: View {
    @Environment(Store.self) private var store
    var onSelect: (CalEvent) -> Void = { _ in }
    private let day = Date()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Metric.gutter) {
                header
                ForEach(store.allDay(on: day), id: \.self) { e in
                    ChipRow(event: e).onTapGesture { onSelect(e) }
                }
                DayTimeline(events: store.timed(on: day), onSelect: onSelect)
                DeliverableRail(items: Array(store.soonest.prefix(5)))
                    .padding(.top, Metric.base * 2)
            }
            .padding(.horizontal, Metric.margin)
            .padding(.bottom, Metric.margin)
        }
        .task { await store.load() }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            MonoLabel(text: day.formatted(.dateTime.weekday(.wide).month(.wide).day()), size: 10)
                .foregroundStyle(Ink.w60)
            DisplayText(text: "Today", size: 40)
                .foregroundStyle(Ink.w100)
        }
        .padding(.top, Metric.base * 2)
        .padding(.bottom, Metric.base)
    }
}

// MARK: - Timeline

struct DayTimeline: View {
    let events: [CalEvent]
    var onSelect: (CalEvent) -> Void = { _ in }

    var body: some View {
        HStack(alignment: .top, spacing: Metric.gutter) {
            HourGutter()
            ZStack(alignment: .topLeading) {
                GridLines()
                DayColumn(events: events, onSelect: onSelect)
                NowLine()
            }
            .frame(maxWidth: .infinity)
            .frame(height: DayGrid.height)
        }
    }
}

/// The hour labels down the left edge. Shared by the day and week grids.
struct HourGutter: View {
    var body: some View {
        VStack(alignment: .trailing, spacing: 0) {
            ForEach(DayGrid.startHour..<DayGrid.endHour, id: \.self) { h in
                Text(h == DayGrid.startHour ? "" : DayGrid.label(h))
                    .font(.mono(9))
                    .foregroundStyle(Ink.w45)
                    .frame(height: Metric.hourHeight, alignment: .top)
                    .offset(y: -5)
            }
        }
        .frame(width: 34)
    }
}

struct GridLines: View {
    var body: some View {
        VStack(spacing: 0) {
            ForEach(DayGrid.startHour..<DayGrid.endHour, id: \.self) { _ in
                VStack(spacing: 0) {
                    Spacer()
                    Rectangle().fill(Ink.w100.opacity(0.10)).frame(height: 1)
                }
                .frame(height: Metric.hourHeight)
            }
        }
    }
}

struct NowLine: View {
    var body: some View {
        let cal = Calendar.current
        let m = cal.component(.hour, from: .now) * 60 + cal.component(.minute, from: .now)
        if m >= DayGrid.startHour * 60 && m <= DayGrid.endHour * 60 {
            HStack(spacing: 6) {
                Circle().fill(Ink.canvas).frame(width: 7, height: 7)
                Rectangle().fill(Ink.canvas).frame(height: 1)
            }
            .offset(y: DayGrid.offset(forMinute: m))
        }
    }
}

/// One day's timed events, placed side by side where they collide.
struct DayColumn: View {
    let events: [CalEvent]
    var dense = false
    var onSelect: (CalEvent) -> Void = { _ in }

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                ForEach(DayLayout.slots(for: events), id: \.self) { slot in
                    let w = geo.size.width / CGFloat(slot.columns)
                    let inset: CGFloat = slot.columns > 1 ? 3 : 0
                    EventBlock(event: slot.event, dense: dense)
                        .frame(width: max(1, w - inset), height: height(slot.event), alignment: .top)
                        .offset(x: w * CGFloat(slot.column),
                                y: DayGrid.offset(forMinute: slot.event.startMinutes ?? 0))
                        .contentShape(Rectangle())
                        .onTapGesture { onSelect(slot.event) }
                }
            }
        }
    }

    private func height(_ e: CalEvent) -> CGFloat {
        let s = e.startMinutes ?? 0
        let x = e.endMinutes ?? (s + 60)
        return max(30, CGFloat(x - s) / 60 * Metric.hourHeight - 4)
    }
}

// MARK: - Blocks

struct EventBlock: View {
    let event: CalEvent
    /// Week columns are ~44pt wide — too narrow for the kind label and the
    /// time/location line, so those drop and only the title survives.
    var dense = false

    private var compact: Bool {
        let s = event.startMinutes ?? 0, e = event.endMinutes ?? (s + 60)
        return (e - s) < 70
    }

    // Pulled out of the modifier arguments: nested ternaries inline are slow to
    // type-check and no clearer here.
    private var titleSize: CGFloat {
        if dense { return 8.5 }
        return compact ? 10 : 11
    }

    private var verticalPad: CGFloat {
        if dense { return 4 }
        return compact ? 6 : 8
    }

    var body: some View {
        MaterialBlock(material: event.material) {
            VStack(alignment: .leading, spacing: 3) {
                if !compact && !dense { MonoLabel(text: event.kind, size: 8, opacity: 0.5) }
                Text(event.title.uppercased())
                    .font(.display(titleSize))
                    .lineLimit(dense ? 3 : 2)
                    .multilineTextAlignment(.leading)
                if !compact, !dense, let meta = metaLine {
                    Text(meta).font(.mono(9)).opacity(0.55).lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, dense ? 4 : 10)
            .padding(.vertical, verticalPad)
        }
        .overlay(alignment: .topTrailing) {
            // I guessed this one — say so rather than letting it pass as fact.
            if event.isAssumed {
                Text("▲").font(.mono(dense ? 7 : 8, weight: .semibold))
                    .foregroundStyle(event.material.foreground.opacity(0.7))
                    .padding(dense ? 3 : 7)
            }
        }
    }

    private var metaLine: String? {
        var bits: [String] = []
        if let m = event.startMinutes { bits.append(DayGrid.clock(m)) }
        if let l = event.location { bits.append(l) }
        return bits.isEmpty ? nil : bits.joined(separator: " · ")
    }
}

struct ChipRow: View {
    let event: CalEvent
    var dense = false

    var body: some View {
        MaterialBlock(material: event.material) {
            HStack(spacing: 3) {
                Text(event.title.uppercased())
                    .font(.mono(dense ? 7.5 : 9.5, weight: .semibold))
                    .tracking(dense ? 0.2 : 0.6)
                    .lineLimit(dense ? 2 : 1)
                    .multilineTextAlignment(.leading)
                if event.isAssumed && !dense {
                    Text("▲").font(.mono(7, weight: .semibold)).opacity(0.7)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, dense ? 4 : 10)
            .frame(minHeight: dense ? 18 : 34)
        }
        .contentShape(Rectangle())
    }
}

// MARK: - Deliverables

struct DeliverableRail: View {
    let items: [Deliverable]

    var body: some View {
        VStack(alignment: .leading, spacing: Metric.gutter) {
            MonoLabel(text: "Bearing down", size: 10).foregroundStyle(Ink.w60)
            ForEach(items) { d in
                MaterialBlock(material: .plate) {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(d.title.uppercased()).font(.display(11)).lineLimit(1)
                            Text(subtitle(d)).font(.mono(9)).opacity(0.55)
                        }
                        Spacer(minLength: 8)
                        Text(d.countdown)
                            .font(.mono(11, weight: .semibold))
                            .foregroundStyle(d.urgency == .critical ? Ink.active : Ink.ikb.opacity(0.55))
                    }
                    .padding(.horizontal, 12)
                    .frame(minHeight: Metric.tap)
                }
            }
        }
    }

    private func subtitle(_ d: Deliverable) -> String {
        var bits: [String] = []
        if let o = d.owner { bits.append(o) }
        if let est = d.estHours {
            let spent = d.spentHours ?? 0
            bits.append("\(Int(max(0, est - spent)))h left of \(Int(est))h")
        }
        return bits.joined(separator: " · ")
    }
}
