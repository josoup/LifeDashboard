import SwiftUI

/// Holds the two surfaces and the editor they share. Owning `editing` here —
/// rather than in either view — is what lets a block tapped in Today and a
/// block tapped in Week open the same sheet.
struct RootView: View {
    @Environment(Store.self) private var store
    @State private var surface: Surface = .today
    @State private var editing: EditorTarget?

    enum Surface: String, CaseIterable {
        case today, week, sweep
    }

    var body: some View {
        ZStack {
            Ink.ikb.ignoresSafeArea()
            VStack(spacing: 0) {
                SyncBanner()
                switch surface {
                case .today: TodayView(onSelect: edit)
                case .week:  WeekView(onSelect: edit, onAdd: create)
                case .sweep: ReviewQueue()
                }
                switcher
            }
            .animation(Motion.standard, value: store.error)
        }
        .sheet(item: $editing) { target in
            EventEditor(event: target.event)
                .environment(store)
                .preferredColorScheme(.dark)
        }
    }

    /// The queue's depth rides on the tab. A sweep you have to remember to go
    /// looking for is a sweep that stops happening, and SPEC puts that failure
    /// mode ahead of anything the extractor does.
    private func label(for s: Surface) -> String {
        let name = s.rawValue.uppercased()
        guard s == .sweep, !store.queue.isEmpty else { return name }
        return name + " " + String(store.queue.count)
    }

    private func edit(_ event: CalEvent) { editing = EditorTarget(event: event) }
    private func create(on day: Date) { editing = EditorTarget(event: .blank(on: day)) }

    /// Two words and a rule that slides. A stock segmented control would put
    /// system grey and a system tint into a palette that has neither.
    private var switcher: some View {
        HStack(spacing: 0) {
            ForEach(Surface.allCases, id: \.self) { s in
                let on = surface == s
                Button { withAnimation(Motion.standard) { surface = s } } label: {
                    VStack(spacing: 6) {
                        Text(label(for: s))
                            .font(.mono(10, weight: .semibold))
                            .tracking(1.4)
                            .foregroundStyle(on ? Ink.w100 : Ink.w45)
                        Rectangle()
                            .fill(on ? Ink.canvas : .clear)
                            .frame(height: 2)
                            .frame(maxWidth: 34)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: Metric.tap)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, Metric.margin)
        .padding(.top, Metric.base)
        .background { Ink.recess.ignoresSafeArea(edges: .bottom) }
    }
}

/// A wrapper so `.sheet(item:)` has a stable identity even for a new event,
/// whose `CalEvent.id` is nil until PostgREST assigns one.
struct EditorTarget: Identifiable {
    let id = UUID()
    var event: CalEvent
}
