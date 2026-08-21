import SwiftUI

/// The sweep.
///
/// SPEC is blunt about this screen: over-capture only works if pruning is fast,
/// and "if clearing the queue takes more than a few minutes it stops happening,
/// the queue rots, and you stop trusting the dashboard." So the design target is
/// seconds per item, not features per item.
///
/// One proposal at a time, full width. A list would mean scanning, tapping in,
/// reading, backing out — four actions to make one decision. Here the decision
/// is the only thing on screen, the evidence for it is already visible, and the
/// two verbs are permanently under your thumb.
struct ReviewQueue: View {
    @Environment(Store.self) private var store
    @State private var edited: [UUID: Commit] = [:]
    /// Proposals put off this session. Held here rather than by reordering
    /// `store.queue`, because the refresh loop re-sorts that every minute and
    /// would quietly undo the decision.
    @State private var deferred: Set<UUID> = []

    private var waiting: [Extraction] { store.queue.filter { !deferred.contains($0.id) } }
    private var current: Extraction? { waiting.first }

    var body: some View {
        VStack(alignment: .leading, spacing: Metric.gutter) {
            header
            if let item = current {
                ProposalCard(
                    item: item,
                    commit: binding(for: item),
                    onApprove: { approve(item) },
                    onReject:  { reject(item) },
                    onLater:   { postpone(item) })
                .id(item.id)                       // a new card, not a mutated one
                .transition(.opacity)
            } else if store.queue.isEmpty {
                cleared
            } else {
                allDeferred
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Metric.margin)
        .padding(.bottom, Metric.margin)
        .animation(Motion.standard, value: waiting.count)
        .task { await store.loadQueue() }
    }

    // MARK: - Chrome

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            MonoLabel(text: waiting.isEmpty
                      ? "nothing waiting"
                      : "\(waiting.count) waiting", size: 10)
                .foregroundStyle(Ink.w60)
            DisplayText(text: "Sweep", size: 40)
                .foregroundStyle(Ink.w100)
        }
        .padding(.top, Metric.base * 2)
        .padding(.bottom, Metric.base)
    }

    /// An empty queue is the goal state, so it reads as an achievement rather
    /// than as an error or a blank screen.
    private var cleared: some View {
        MaterialBlock(material: .outline) {
            VStack(alignment: .leading, spacing: 6) {
                MonoLabel(text: "queue clear", size: 9)
                    .foregroundStyle(Ink.w60)
                Text("Nothing is waiting on you.")
                    .font(.mono(12))
                    .foregroundStyle(Ink.w75)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Metric.base * 2)
        }
    }

    /// Reaching the end with items put off is not the same as an empty queue,
    /// and saying so is what stops "Later" from turning into a silent loop.
    private var allDeferred: some View {
        MaterialBlock(material: .outline) {
            VStack(alignment: .leading, spacing: 10) {
                MonoLabel(text: "end of the sweep", size: 9)
                    .foregroundStyle(Ink.w60)
                Text("\(store.queue.count) put off for later. They stay pending.")
                    .font(.mono(12))
                    .foregroundStyle(Ink.w75)
                Button {
                    withAnimation(Motion.standard) { deferred.removeAll() }
                } label: {
                    Text("BRING THEM BACK")
                        .font(.mono(10, weight: .semibold))
                        .tracking(1.2)
                        .foregroundStyle(Ink.canvas)
                        .frame(height: Metric.tap)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Metric.base * 2)
        }
    }

    // MARK: - Editing

    /// Edits are held per proposal so moving off a card and back does not lose
    /// them, and so approving sends the whole `Commit` rather than a patch —
    /// `approve_extraction` replaces the commit object, it does not merge it.
    private func binding(for item: Extraction) -> Binding<Commit> {
        Binding(
            get: { edited[item.id] ?? item.payload.commit },
            set: { edited[item.id] = $0 })
    }

    private func approve(_ item: Extraction) {
        let commit = edited[item.id]
        Task {
            await store.approve(item, commit: commit)
            edited[item.id] = nil
            deferred.remove(item.id)
        }
    }

    private func reject(_ item: Extraction) {
        Task {
            await store.reject(item)
            edited[item.id] = nil
            deferred.remove(item.id)
        }
    }

    /// Deciding later is a decision too. Nothing is written and the proposal
    /// stays pending in the database — it just stops being in the way. Without
    /// this the only way past a hard call is to guess at it, and a sweep that
    /// forces guesses is one you stop trusting.
    private func postpone(_ item: Extraction) {
        withAnimation(Motion.standard) { _ = deferred.insert(item.id) }
    }
}

// MARK: - The card

private struct ProposalCard: View {
    let item: Extraction
    @Binding var commit: Commit
    let onApprove: () -> Void
    let onReject: () -> Void
    let onLater: () -> Void

    @Environment(Store.self) private var store

    var body: some View {
        VStack(alignment: .leading, spacing: Metric.gutter) {
            MaterialBlock(material: .plate) {
                VStack(alignment: .leading, spacing: 10) {
                    typeRow
                    title
                    if let detail = item.payload.detail, !detail.isEmpty {
                        Text(detail)
                            .font(.mono(10))
                            .foregroundStyle(Ink.ikb.opacity(0.6))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if !commit.summary.isEmpty { summary }
                    if !item.payload.assumed.isEmpty { assumed }
                    evidence
                    destination
                }
                .padding(Metric.base * 2)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            actions
        }
    }

    private var typeRow: some View {
        HStack {
            MonoLabel(text: item.type, size: 9)
                .foregroundStyle(Ink.ikb.opacity(0.55))
            Spacer()
            if let c = item.confidence {
                MonoLabel(text: "\(Int((c * 100).rounded()))% sure", size: 9)
                    .foregroundStyle(Ink.ikb.opacity(0.45))
            }
        }
    }

    /// The title is editable in place. A wrong title is the most common thing
    /// worth fixing and it is the line you actually read, so correcting it
    /// should not require leaving the sweep.
    private var title: some View {
        TextField("Title", text: Binding(
            get: { commit.title ?? item.payload.title },
            set: { commit.title = $0 }), axis: .vertical)
            .textFieldStyle(.plain)
            .font(.display(22))
            .foregroundStyle(Ink.ikb)
            .tint(Ink.active)
            .lineLimit(1...3)
    }

    /// What approving would actually do, in the destination's own terms.
    private var summary: some View {
        Text(commit.summary)
            .font(.mono(10))
            .foregroundStyle(Ink.ikb.opacity(0.75))
            .padding(.vertical, 6)
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Ink.canvas)
            .clipShape(RoundedRectangle(cornerRadius: Metric.rSmall, style: .continuous))
    }

    /// The ▲ from `cal_events.source`, generalised. These are the fields the
    /// model inferred rather than read, and marking them is the whole mechanism
    /// that stops a guess from rendering as fact.
    private var assumed: some View {
        HStack(alignment: .top, spacing: 6) {
            Text("▲")
                .font(.mono(9))
                .foregroundStyle(Ink.active)
            Text("guessed, not read: " + item.payload.assumed.joined(separator: ", "))
                .font(.mono(9))
                .foregroundStyle(Ink.active)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// Verbatim from the source. The reason the sweep can be fast is that
    /// confirming a claim is reading one line, not opening the PDF.
    private var evidence: some View {
        VStack(alignment: .leading, spacing: 4) {
            MonoLabel(text: item.payload.evidence.page.map { "source, p.\($0)" } ?? "source",
                      size: 8)
                .foregroundStyle(Ink.ikb.opacity(0.4))
            HStack(alignment: .top, spacing: 8) {
                Rectangle()
                    .fill(Ink.ikb.opacity(0.25))
                    .frame(width: 2)
                Text(item.payload.evidence.quote)
                    .font(.mono(10))
                    .italic()
                    .foregroundStyle(Ink.ikb.opacity(0.7))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.top, 2)
    }

    private var destination: some View {
        MonoLabel(text: item.destination.map { "approving writes to \($0)" }
                        ?? "approving keeps this as a record",
                  size: 8)
            .foregroundStyle(Ink.ikb.opacity(0.4))
    }

    // MARK: - Verbs

    /// Approve is the one that should be effortless to hit — it is the answer
    /// most of the time, and the sweep is only fast if the common case is one
    /// unaimed tap. Reject and Later stay deliberate.
    private var actions: some View {
        HStack(spacing: Metric.gutter) {
            verb("Reject", material: .recess, action: onReject)
            verb("Later", material: .outline, action: onLater)
            verb("Approve", material: .active, expands: true, action: onApprove)
        }
        .disabled(store.reviewing)
        .opacity(store.reviewing ? 0.5 : 1)
    }

    private func verb(_ label: String, material: BlockMaterial,
                      expands: Bool = false,
                      action: @escaping () -> Void) -> some View {
        Button(action: action) {
            MaterialBlock(material: material) {
                Text(label.uppercased())
                    .font(.mono(11, weight: .semibold))
                    .tracking(1.2)
                    .padding(.horizontal, 16)
                    .frame(maxWidth: expands ? .infinity : nil)
                    .frame(height: Metric.tap)
                    .contentShape(Rectangle())
            }
        }
        .buttonStyle(.plain)
    }
}
