import SwiftUI

/// A failed load used to render as an empty calendar, which reads as "you have
/// nothing on" rather than "I couldn't ask". Given the system's first principle
/// is that a guess must never render as fact, an absence of data must never
/// render as an absence of events.
struct SyncBanner: View {
    @Environment(Store.self) private var store

    var body: some View {
        if let message = store.error {
            MaterialBlock(material: .deadline) {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 3) {
                        MonoLabel(text: headline, size: 8.5)
                            .foregroundStyle(Ink.ikb.opacity(0.55))
                        Text(message)
                            .font(.mono(9))
                            .foregroundStyle(Ink.ikb)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 8)
                    Button {
                        Task { await store.load() }
                    } label: {
                        Text("Retry")
                            .font(.mono(10, weight: .semibold))
                            .tracking(1)
                            .foregroundStyle(Ink.active)
                            .padding(.horizontal, 12)
                            .frame(minHeight: Metric.tap)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(store.loading)
                    .opacity(store.loading ? 0.4 : 1)
                }
                .padding(.leading, 12)
                .padding(.trailing, 2)
                .padding(.vertical, 6)
            }
            .padding(.horizontal, Metric.margin)
            .padding(.top, Metric.base)
        }
    }

    /// Stale data on screen is a different problem from no data at all, and the
    /// difference decides whether what you're reading can be trusted.
    private var headline: String {
        guard let at = store.lastSync else { return "Can't reach Supabase — nothing loaded" }
        return "Can't refresh — showing " + at.formatted(date: .omitted, time: .shortened)
    }
}
