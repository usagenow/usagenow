import SwiftUI

/// One provider's section in the popover. Shows only the data the
/// provider actually has; see `ProviderSnapshot.capabilities`.
struct ProviderUsageView: View {
    let state: ProviderState
    let now: Date
    var serviceHealth: ServiceHealth? = nil
    var compact = false
    var providerPreferences: ProviderPreferences? = nil
    @State private var expanded = false
    let onRetry: () -> Void

    private let formatter = ResetTimeFormatter()
    @Environment(\.showsActivityHistory) private var showsActivityHistory

    var body: some View {
        presentation.contextMenu {
            if let providerPreferences {
                ProviderPinButton(provider: state.provider, preferences: providerPreferences)
            }
        }
    }

    @ViewBuilder private var presentation: some View {
        if compact && !expanded {
            Button { expanded = true } label: {
                CompactProviderRow(state: state, now: now, serviceHealth: serviceHealth,
                                   pinned: providerPreferences?.pinned.contains(state.provider) == true)
            }.buttonStyle(.plain)
        } else {
            details
        }
    }

    private var header: some View {
        ProviderHeaderView(
            provider: state.provider,
            name: state.displayName,
            model: snapshot?.recentModel,
            planName: snapshot?.planName,
            note: staleNote
        )
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 10) {
            if compact {
                Button { expanded = false } label: {
                    HStack {
                        header
                        Image(systemName: "chevron.up").font(.caption).foregroundStyle(.secondary)
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain)
            } else {
                HStack(spacing: 6) {
                    header
                    if let providerPreferences {
                        ProviderPinButton(provider: state.provider, preferences: providerPreferences)
                            .labelStyle(.iconOnly).buttonStyle(.borderless)
                    }
                }
            }
            if let sourceLabel = snapshot?.sourceLabel {
                Text(verbatim: sourceLabel)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if let health = serviceHealth {
                if health.isFresh(at: now), health.condition == .incident {
                    Link(destination: health.source.page) {
                        Label("\(health.source.name): service incident", systemImage: "exclamationmark.icloud")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                    .help("Overall service status. Your account connection and usage limits are checked separately.")
                } else if health.condition == .unknown || !health.isFresh(at: now) {
                    Link(destination: health.source.page) {
                        Label("\(health.source.name): status unavailable", systemImage: "questionmark.circle")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            if let failure = state.failure {
                RefreshFailureView(name: state.displayName, isRetrying: state.isRefreshing,
                                   retryAt: failure.retryAt, now: now, onRetry: onRetry)
            }
            content
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }

    private var snapshot: ProviderSnapshot? { state.snapshot }

    @ViewBuilder
    private var content: some View {
        if let snapshot {
            switch snapshot.status {
            case .available:
                if let costs = snapshot.reportedCosts {
                    Text("Reported API costs · UTC").font(.caption).foregroundStyle(.secondary)
                    if !ReportedCosts.utc.isDate(costs.today, inSameDayAs: now) {
                        Label("Stale data", systemImage: "clock").font(.caption).foregroundStyle(.secondary)
                    } else if costs.balance.spentThisMonth == nil {
                        Text("No costs reported for this period").font(.callout)
                    } else {
                        AccountBalanceView(balance: costs.balance, isReport: true)
                    }
                } else if let balance = snapshot.balance {
                    AccountBalanceView(balance: balance)
                }
                if !snapshot.windows.isEmpty {
                    UsageWindowsView(windows: snapshot.windows.asOf(now), now: now, source: state)
                }
                // Also under windows that are only known to have reset, so the fix stays visible.
                // A balance is the reading for API accounts, so its absence of windows isn't news.
                if state.isMasked && snapshot.windows.isEmpty {
                    Label("Privacy Mode", systemImage: "eye.slash").font(.caption).foregroundStyle(.secondary)
                } else if (snapshot.windows.isEmpty && snapshot.balance == nil && snapshot.totals.isEmpty) || snapshot.quotaUnavailableReason != nil {
                    StatusMessage(text: snapshot.quotaUnavailableReason?.message(for: state.provider) ?? String(localized: "Usage limits unavailable"))
                }
                ForEach(snapshot.totals) { total in
                    HStack {
                        Text(total.kind.title).foregroundStyle(.secondary)
                        Spacer()
                        Text(UsageFormatter.credits(total.value)).monospacedDigit()
                    }
                    .font(.callout)
                }
                ProviderActivityView(activity: snapshot.activity)
                if showsActivityHistory, let history = snapshot.activity.history {
                    ActivityHistoryView(history: history)
                }
                ModelActivityView(models: snapshot.modelActivity)
            case .notAuthenticated, .unavailable, .notInstalled:
                if let message = state.connectionIssueMessage {
                    StatusMessage(text: message)
                }
            }
        }
    }

    /// "Updated 18m ago" when the shown data is old.
    private var staleNote: String? {
        guard let snapshot, snapshot.status == .available,
              snapshot.isStale(at: now) || state.failure != nil else { return nil }
        return formatter.updatedDescription(snapshot.dataDate, now: now)
    }
}

private struct ProviderHeaderView: View {
    let provider: ProviderID
    /// "Codex", or "Codex · Work" for an added account.
    let name: String
    let model: String?
    let planName: String?
    let note: String?

    var body: some View {
        HStack(spacing: 8) {
            ProviderLogoTile(provider: provider)
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: name)
                    .font(.headline)
                    .lineLimit(1)
                if let model {
                    Text(verbatim: ModelNameFormatter.displayName(for: model))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .help(model)
                }
            }
            Spacer(minLength: 8)
            if let note {
                Text(note)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            if let planName {
                Text(verbatim: planName)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Palette.badgeFill, in: .capsule)
                    .accessibilityLabel(Text("\(planName) plan"))
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

struct StatusMessage: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.callout)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

private struct RefreshFailureView: View {
    let name: String
    let isRetrying: Bool
    let retryAt: Date?
    let now: Date
    let onRetry: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
                .imageScale(.small)
                .accessibilityHidden(true)
            if let retryAt {
                Text(RateLimitMessage.until(retryAt))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text("Couldn’t refresh \(name)")
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            TextButton(title: "Retry", action: onRetry)
                .disabled(isRetrying || (retryAt.map { $0 > now } ?? false))
                .padding(.vertical, -3) // Keep the hover area from growing the row.
                .padding(.trailing, -7) // Align the label, not the highlight, with the content edge.
                .accessibilityLabel(Text("Retry refreshing \(name)"))
        }
        .font(.subheadline)
    }
}

/// Local activity. Each value appears only if the provider can observe it;
/// the row disappears when neither is available.
private struct ProviderActivityView: View {
    let activity: LocalActivity

    var body: some View {
        if activity.tokensToday != nil || activity.requestsToday != nil || activity.creditsToday != nil {
            // When everything doesn't fit on one line, the cost drops its
            // unit rather than the row wrapping; the tooltip still explains it.
            ViewThatFits(in: .horizontal) {
                row(showsCostUnit: true)
                row(showsCostUnit: false)
            }
            .padding(.top, 2)
        }
    }

    private func row(showsCostUnit: Bool) -> some View {
        HStack(spacing: 14) {
            if let tokens = activity.tokensToday {
                MetricLabel(
                    value: UsageFormatter.tokens(tokens),
                    unit: "tokens today",
                    spokenValue: UsageFormatter.count(tokens)
                )
            }
            if let credits = activity.creditsToday {
                MetricLabel(
                    value: UsageFormatter.credits(credits),
                    unit: activity.isCreditsComplete ? "credits today" : "credits today, partial"
                )
            }
            if let requests = activity.requestsToday {
                MetricLabel(
                    value: UsageFormatter.count(requests),
                    unit: nil,
                    // The word alone, in the form the count takes: "request",
                    // "requests" — and in Russian, three forms.
                    verbatimUnit: UsageFormatter.requestsUnit(requests)
                )
            }
            if let cost = activity.estimatedCostToday {
                // "≈" and "at API prices" together say this is what the
                // tokens would have cost, not what anyone was charged.
                MetricLabel(
                    value: "≈ " + UsageFormatter.money(cost) + (showsCostUnit || activity.isCostComplete ? "" : "+"),
                    unit: showsCostUnit ? (activity.isCostComplete ? "at API prices" : "at API prices, partial") : nil,
                    spokenValue: String(localized: "about \(UsageFormatter.money(cost))")
                )
                .help(activity.isCostComplete
                      ? Text("What today's tokens would cost at published API prices. Your subscription doesn't charge per token.")
                      : Text("What today's tokens would cost at published API prices, for the models UsageNow has a price for. Your subscription doesn't charge per token."))
            }
            Spacer(minLength: 0)
        }
    }
}

/// Money on an API account, as its provider reports it — never estimated.
private struct AccountBalanceView: View {
    let balance: AccountBalance
    var isReport = false

    private func spend(_ amount: Decimal) -> String {
        isReport ? ReportedCosts.formattedUSD(amount) : UsageFormatter.money(amount, currency: balance.currency)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 14) {
                if let remaining = balance.remaining {
                    MetricLabel(value: UsageFormatter.money(remaining, currency: balance.currency), unit: "left")
                }
                if let today = balance.spentToday {
                    MetricLabel(value: spend(today), unit: "spent today")
                }
                if let month = balance.spentThisMonth {
                    MetricLabel(value: spend(month), unit: "this month")
                }
                Spacer(minLength: 0)
            }
            if !balance.canMakeRequests {
                Label("The balance can’t pay for more requests.", systemImage: "exclamationmark.triangle.fill")
                    .font(.callout)
                    .foregroundStyle(.orange)
            }
        }
        .padding(.top, 2)
    }
}

/// Today's activity per model, most active first. Activity only — account
/// limits apply to the account, so no row shows a percentage.
///
/// Hidden when a single model was used: the header already names it and the
/// totals above are its totals.
struct ModelActivityView: View {
    /// Keeps the popover compact; the rest are summarized in one line.
    nonisolated static let maxRows = 3

    let models: [ModelActivity]

    var body: some View {
        if models.count > 1 {
            VStack(alignment: .leading, spacing: 4) {
                Text("Models today")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityAddTraits(.isHeader)
                ForEach(models.prefix(Self.maxRows)) { model in
                    row(model)
                }
                if models.count > Self.maxRows {
                    let hidden = models.count - Self.maxRows
                    Text("+\(hidden) more", comment: "Models not listed, e.g. +2 more")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(.top, 2)
        }
    }

    private func row(_ model: ModelActivity) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(verbatim: model.displayName)
                .lineLimit(1)
                .truncationMode(.tail)
                .help(model.modelID)
            Spacer(minLength: 8)
            Text(verbatim: UsageFormatter.tokens(model.totalTokens))
                .monospacedDigit()
            Text(verbatim: model.isRequestCountKnown ? UsageFormatter.count(model.requests) : "")
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(minWidth: 28, alignment: .trailing)
        }
        .font(.subheadline)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: model.displayName))
        .accessibilityValue(model.isRequestCountKnown
            ? Text(
                "\(UsageFormatter.count(model.totalTokens)) tokens, \(UsageFormatter.count(model.requests)) requests",
                comment: "Model activity, e.g. 72,400,000 tokens, 148 requests"
            )
            : Text("\(UsageFormatter.count(model.totalTokens)) tokens", comment: "Model activity without a request count"))
    }
}

private struct MetricLabel: View {
    let value: String
    let unit: LocalizedStringKey?
    /// A unit already localized, used in place of `unit`.
    var verbatimUnit: String?
    var spokenValue: String?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(verbatim: value)
                .font(.callout.weight(.medium))
                .monospacedDigit()
                .contentTransition(.numericText())
            if let label = unitText {
                label
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(unitText ?? Text("Estimated cost at API prices"))
        .accessibilityValue(spokenValue ?? value)
    }

    private var unitText: Text? {
        if let verbatimUnit { return Text(verbatim: verbatimUnit) }
        return unit.map { Text($0) }
    }
}
