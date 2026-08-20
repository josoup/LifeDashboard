import SwiftUI

struct TodayView: View {
    @Environment(Store.self) private var store
    private let day = Date()

    var body: some View {
        ZStack {
            Ink.ikb.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: Metric.gutter) {
                    header
                    ForEach(store.allDay(on: day), id: \.self) { e in
                        ChipRow(event: e)
                    }
                    DayTimeline(events: store.timed(on: day))
                    DeliverableRail(items: Array(store.soonest.prefix(5)))
                        .padding(.top, Metric.base * 2)
                }
                .padding(.horizontal, Metric.margin)
                .padding(.bottom, Metric.margin)
            }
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
    private let startHour = 8
    private let endHour = 21

    var body: some View {
        HStack(alignment: .top, spacing: Metric.gutter) {
            hours
            ZStack(alignment: .topLeading) {
                gridLines
                ForEach(events, id: \.self) { e in
                    EventBlock(event: e)
                        .frame(height: height(for: e), alignment: .top)
                        .offset(y: offset(for: e))
                }
                nowLine
            }
            .frame(maxWidth: .infinity)
            .frame(height: CGFloat(endHour - startHour) * Metric.hourHeight)
        }
    }

    private var hours: some View {
        VStack(alignment: .trailing, spacing: 0) {
            ForEach(startHour..<endHour, id: \.self) { h in
                Text(h == startHour ? "" : label(h))
                    .font(.mono(9))
                    .foregroundStyle(Ink.w45)
                    .frame(height: Metric.hourHeight, alignment: .top)
                    .offset(y: -5)
            }
        }
        .frame(width: 34)
    }

    private var gridLines: some View {
        VStack(spacing: 0) {
            ForEach(startHour..<endHour, id: \.self) { _ in
                VStack(spacing: 0) {
                    Spacer()
                    Rectangle().fill(Ink.w100.opacity(0.10)).frame(height: 1)
                }
                .frame(height: Metric.hourHeight)
            }
        }
    }

    @ViewBuilder private var nowLine: some View {
        let cal = Calendar.current
        let m = cal.component(.hour, from: .now) * 60 + cal.component(.minute, from: .now)
        if m >= startHour * 60 && m <= endHour * 60 {
            HStack(spacing: 6) {
                Circle().fill(Ink.canvas).frame(width: 7, height: 7)
                Rectangle().fill(Ink.canvas).frame(height: 1)
            }
            .offset(y: CGFloat(m - startHour * 60) / 60 * Metric.hourHeight)
        }
    }

    private func label(_ h: Int) -> String {
        let ampm = h >= 12 ? "PM" : "AM"
        return "\(h % 12 == 0 ? 12 : h % 12)\(ampm)"
    }
    private func offset(for e: CalEvent) -> CGFloat {
        CGFloat((e.startMinutes ?? 0) - startHour * 60) / 60 * Metric.hourHeight
    }
    private func height(for e: CalEvent) -> CGFloat {
        let s = e.startMinutes ?? 0, x = e.endMinutes ?? (s + 60)
        return max(30, CGFloat(x - s) / 60 * Metric.hourHeight - 4)
    }
}

// MARK: - Blocks

struct EventBlock: View {
    let event: CalEvent

    private var compact: Bool {
        let s = event.startMinutes ?? 0, e = event.endMinutes ?? (s + 60)
        return (e - s) < 70
    }

    var body: some View {
        MaterialBlock(material: event.material) {
            VStack(alignment: .leading, spacing: 3) {
                if !compact { MonoLabel(text: event.kind, size: 8, opacity: 0.5) }
                Text(event.title.uppercased())
                    .font(.display(compact ? 10 : 11))
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                if !compact, let meta = metaLine {
                    Text(meta).font(.mono(9)).opacity(0.55).lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 10)
            .padding(.vertical, compact ? 6 : 8)
        }
        .overlay(alignment: .topTrailing) {
            // I guessed this one — say so rather than letting it pass as fact.
            if event.isAssumed {
                Text("▲").font(.mono(8, weight: .semibold))
                    .foregroundStyle(event.material.foreground.opacity(0.7))
                    .padding(7)
            }
        }
    }

    private var metaLine: String? {
        var bits: [String] = []
        if let m = event.startMinutes {
            let h = m / 60, mm = m % 60
            let ampm = h >= 12 ? "PM" : "AM"
            let hh = h % 12 == 0 ? 12 : h % 12
            bits.append(mm == 0 ? "\(hh)\(ampm)" : "\(hh):\(String(format: "%02d", mm))\(ampm)")
        }
        if let l = event.location { bits.append(l) }
        return bits.isEmpty ? nil : bits.joined(separator: " · ")
    }
}

struct ChipRow: View {
    let event: CalEvent
    var body: some View {
        MaterialBlock(material: event.material) {
            Text(event.title.uppercased())
                .font(.mono(9.5, weight: .semibold))
                .tracking(0.6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 10)
                .frame(minHeight: 34)
        }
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
