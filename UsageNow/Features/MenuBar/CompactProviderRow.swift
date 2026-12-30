import SwiftUI

/// The incoming state has already passed through privacy presentation.
struct CompactProviderRow: View {
    let state: ProviderState
    let now: Date
    var serviceHealth: ServiceHealth?
    var pinned = false

    @Environment(\.locale) private var locale

    var body: some View {
        let health = ConnectionHealth(state, at: now)
        let window = state.snapshot?.mostCriticalWindow(at: now)
        HStack(spacing: 10) {
            ProviderLogoTile(provider: state.provider)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(verbatim: state.displayName).font(.headline)
                    if pinned { Image(systemName: "pin.fill").font(.caption).foregroundStyle(.tint) }
                    if let serviceHealth, serviceHealth.isFresh(at: now), serviceHealth.condition == .incident {
                        Image(systemName: "exclamationmark.icloud").foregroundStyle(.orange)
                    }
                }
                if health != .current {
                    Label {
                        switch health {
                        case .authentication, .disconnected: Text("Not connected")
                        case .failed: Text("Usage limits unavailable")
                        case .limited: Text("Waiting for update")
                        default: Text(health.message(for: state))
                        }
                    } icon: { Image(systemName: health.symbol) }
                        .foregroundStyle(health == .checking || health == .waiting ? Color.secondary : .orange)
                        .help(Text(health.message(for: state)))
                } else if let window {
                    HStack(spacing: 4) {
                        Text(window.kind.titleKey)
                        if let reset = window.resetsAt {
                            Text(verbatim: "·").accessibilityHidden(true)
                            WidgetResetLabel(resetsAt: reset, now: now)
                        }
                    }.foregroundStyle(.secondary)
                } else if let metric = metric {
                    metric.label.foregroundStyle(.secondary)
                } else {
                    Text(state.isMasked ? "Privacy Mode" : "Usage limits unavailable").foregroundStyle(.secondary)
                }
            }
            .font(.caption).lineLimit(1)
            Spacer(minLength: 0)
            if let usage = window?.usage {
                VStack(alignment: .trailing, spacing: 4) {
                    WidgetRemainingLabel(usage: usage, font: .callout.bold(), compact: true)
                    UsageProgressView(usage: usage, height: 3).frame(width: 72)
                }.fixedSize()
            } else if let metric {
                Text(verbatim: metric.value).font(.callout.weight(.medium)).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.8)
            }
            Image(systemName: "chevron.down").font(.caption).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 14).padding(.vertical, 9)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    var metric: (label: Text, value: String)? {
        guard let snapshot = state.snapshot, snapshot.status == .available else { return nil }
        if !state.isMasked {
            let costs = snapshot.reportedCosts
            if let costs, !ReportedCosts.utc.isDate(costs.today, inSameDayAs: now) { return nil }
            if let balance = costs?.balance ?? snapshot.balance {
                if let remaining = balance.remaining {
                    return (Text("left"), UsageFormatter.money(remaining, currency: balance.currency, locale: locale))
                }
                if let spent = balance.spentThisMonth {
                    return (Text("this month"), UsageFormatter.money(spent, currency: balance.currency, locale: locale))
                }
                if let spent = balance.spentToday {
                    return (Text("spent today"), UsageFormatter.money(spent, currency: balance.currency, locale: locale))
                }
            }
            if let total = snapshot.totals.first {
                return (Text(total.kind.title), UsageFormatter.credits(total.value))
            }
            if let credits = snapshot.activity.creditsToday {
                let label = snapshot.activity.isCreditsComplete ? Text("credits today") : Text("credits today, partial")
                return (label, UsageFormatter.credits(credits))
            }
        }
        if let tokens = snapshot.activity.tokensToday {
            return (Text("tokens today"), UsageFormatter.tokens(tokens))
        }
        if let requests = snapshot.activity.requestsToday {
            return (Text(verbatim: UsageFormatter.requestsUnit(requests)), UsageFormatter.count(requests))
        }
        return nil
    }
}
