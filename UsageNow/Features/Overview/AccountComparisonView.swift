import SwiftUI

struct AccountComparison {
    enum Order { case remaining, reset }

    struct Row: Identifiable {
        let state: ProviderState
        let window: UsageWindow?
        var id: SourceKey { state.id }
    }

    /// Compare like windows, including model family. An account without
    /// a fresh reading stays in the table with an unknown value.
    let states: [ProviderState]
    let now: Date
    let windows: [UsageWindow]

    init(states: [ProviderState], now: Date) {
        self.states = states
        self.now = now
        var seen: Set<String> = []
        windows = states.flatMap { $0.snapshot?.windows ?? [] }
            .filter { seen.insert($0.id).inserted }.sortedForDisplay()
    }

    func rows(windowID: String, order: Order) -> [Row] {
        states.map { state in
            guard state.failure == nil, let snapshot = state.snapshot, snapshot.status == .available,
                  snapshot.quotaUnavailableReason == nil,
                  let window = snapshot.windows.first(where: { $0.id == windowID }),
                  snapshot.isCurrent(window, at: now) else { return Row(state: state, window: nil) }
            return Row(state: state, window: window)
        }.sorted { left, right in
            switch order {
            case .remaining:
                return (left.window?.usage?.value ?? .infinity) < (right.window?.usage?.value ?? .infinity)
            case .reset:
                return (left.window?.resetsAt ?? .distantFuture) < (right.window?.resetsAt ?? .distantFuture)
            }
        }
    }
}

struct AccountComparisonView: View {
    let comparison: AccountComparison
    let select: (SourceKey) -> Void
    @State private var limit: String?
    @State private var order: AccountComparison.Order = .remaining

    var body: some View {
        if let current = comparison.windows.first(where: { $0.id == limit }) ?? comparison.windows.first {
            VStack(alignment: .leading, spacing: 16) {
                ViewThatFits(in: .horizontal) {
                    HStack { controls }
                    VStack(alignment: .leading) { controls }
                }
                Divider()
                ForEach(comparison.rows(windowID: current.id, order: order)) { row in
                    Button { select(row.id) } label: {
                        HStack(spacing: 12) {
                            ProviderLogoTile(provider: row.state.provider)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(verbatim: row.state.displayName).font(.headline)
                                if let reset = row.window?.resetsAt {
                                    WidgetResetLabel(resetsAt: reset, now: comparison.now)
                                        .font(.callout).foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            if let usage = row.window?.usage {
                                VStack(alignment: .trailing, spacing: 5) {
                                    WidgetRemainingLabel(usage: usage, font: .body)
                                    UsageProgressView(usage: usage).frame(width: 100)
                                }
                            } else {
                                Text("No current reading").font(.callout).foregroundStyle(.secondary)
                            }
                            Image(systemName: "chevron.forward").foregroundStyle(.tertiary).accessibilityHidden(true)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(20)
            .background(.background, in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(.quaternary))
        } else {
            ContentUnavailableView("No current reading", systemImage: "chart.bar.xaxis")
        }
    }

    @ViewBuilder private var controls: some View {
        Picker("Limit", selection: Binding(get: {
            comparison.windows.first(where: { $0.id == limit })?.id ?? comparison.windows.first?.id ?? ""
        }, set: { limit = $0 })) {
            ForEach(comparison.windows) { window in
                window.scopedTitle.tag(window.id)
            }
        }
        Picker("Sort by", selection: $order) {
            Text("Most remaining").tag(AccountComparison.Order.remaining)
            Text("Soonest reset").tag(AccountComparison.Order.reset)
        }
    }
}
