import Charts
import SwiftUI

struct OverviewView: View {
    let store: UsageStore
    let accountSets: AccountSets
    var privacyMode = false
    @State private var comparing = false
    @State private var period: OverviewPeriod = .week
    @State private var manualSource: SourceKey?
    @State private var linkedID: String?
    @State private var selectedProvider: ProviderID?

    private var linkedState: ProviderState? {
        guard let linkedID else { return nil }
        return Self.destination(linkedID, among: store.states, enabled: store.enabledProviders)
    }

    static func destination(_ id: String, among states: [ProviderState], enabled: Set<ProviderID>) -> ProviderState? {
        states.first { enabled.contains($0.provider) && $0.snapshot?.status != .notInstalled &&
            WidgetSnapshotWriter.selectionID(for: $0) == id }
    }

    private var selectedSource: SourceKey? { linkedID == nil ? manualSource : linkedState?.id }

    private func select(_ source: SourceKey?) {
        comparing = false
        linkedID = nil
        manualSource = source
    }

    private var states: [ProviderState] {
        var displayed = accountSets.displaying(store.states, enabled: store.enabledProviders)
        // A personalized widget can show an account outside the current set.
        // This temporary selection must not switch the user's menu or widgets.
        if let linkedState, !displayed.contains(where: { $0.id == linkedState.id }) {
            displayed.append(linkedState)
        }
        return displayed
            .filter { $0.snapshot?.status != .notInstalled }
            .map { $0.presented(privacyMode: privacyMode, among: store.states) }
    }
    private var filteredStates: [ProviderState] { states.filter { selectedProvider == nil || $0.provider == selectedProvider } }

    private var visibleStates: [ProviderState] {
        filteredStates.filter { (selectedSource == nil && linkedID == nil) || $0.id == selectedSource }
    }

    var body: some View {
        NavigationSplitView {
            List {
                Picker("Providers", selection: Binding(get: { selectedProvider }, set: {
                    selectedProvider = $0
                    linkedID = nil
                    manualSource = nil
                })) {
                    Text("Providers").tag(nil as ProviderID?)
                    ForEach(Array(Set(states.map(\.provider))).sorted()) { provider in
                        Text(verbatim: provider.displayName).tag(Optional(provider))
                    }
                }.labelsHidden()
                Button { select(nil) } label: {
                    Label("All accounts", systemImage: "square.grid.2x2")
                        .fontWeight(!comparing && selectedSource == nil && linkedID == nil ? .semibold : .regular)
                }
                .buttonStyle(.plain)
                .listRowBackground(!comparing && selectedSource == nil && linkedID == nil ? Color.accentColor.opacity(0.12) : Color.clear)
                Button {
                    select(nil)
                    comparing = true
                } label: {
                    Label("Compare accounts", systemImage: "chart.bar.xaxis")
                        .fontWeight(comparing ? .semibold : .regular)
                }
                .buttonStyle(.plain)
                .listRowBackground(comparing ? Color.accentColor.opacity(0.12) : Color.clear)
                Section("Accounts") {
                    ForEach(filteredStates) { state in
                        Button { select(state.id) } label: {
                            HStack(spacing: 8) {
                                ProviderLogoTile(provider: state.provider)
                                Text(verbatim: state.displayName).lineLimit(2)
                                    .fontWeight(selectedSource == state.id ? .semibold : .regular)
                            }.padding(.vertical, 3)
                        }.buttonStyle(.plain)
                        .listRowBackground(selectedSource == state.id ? Color.accentColor.opacity(0.12) : Color.clear)
                    }
                }
            }
            .navigationSplitViewColumnWidth(min: 180, ideal: 220, max: 300)
        } detail: {
            TimelineView(.periodic(from: .now, by: 60)) { context in
                ScrollView {
                    if comparing {
                        VStack(alignment: .leading, spacing: 18) {
                            Text("Compare accounts").font(.largeTitle.bold())
                            AccountComparisonView(comparison: AccountComparison(states: filteredStates, now: context.date),
                                                  select: { select($0) })
                        }
                        .padding(24)
                    } else {
                        overview(at: context.date)
                    }
                }
            }
            .background(Color(nsColor: .windowBackgroundColor))
        }
        .toolbar {
            ToolbarItem { AccountSetsPicker(sets: accountSets, privacyMode: privacyMode).frame(maxWidth: 180) }
            if !comparing {
                ToolbarItem {
                    Picker("Period", selection: $period) {
                        ForEach(OverviewPeriod.allCases) { Text($0.title).tag($0) }
                    }.pickerStyle(.segmented).frame(width: 228)
                }
            }
            ToolbarItem {
                OverviewExport(states: visibleStates, history: store.quotaHistory, privacyMode: privacyMode)
            }
            ToolbarItem {
                Button { Task { await store.refresh(trigger: .manual) } } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }.disabled(store.isRefreshing)
            }
        }
        .onChange(of: states.map(\.id)) {
            if let manualSource, !states.contains(where: { $0.id == manualSource }) { self.manualSource = nil }
            if let selectedProvider, !states.contains(where: { $0.provider == selectedProvider }) { self.selectedProvider = nil }
        }
        .onChange(of: accountSets.selectedID) { linkedID = nil; manualSource = nil }
        .onOpenURL { url in
            guard let route = WidgetRoute(url: url) else { return }
            selectedProvider = nil
            comparing = false
            manualSource = nil
            linkedID = route.selectionID
        }
        #if DEBUG
        .onChange(of: selectedSource) {
            if MenuBarSmokeTest.isEnabled { MenuBarSmokeTest.widgetSelection = selectedSource }
        }
        #endif
        .frame(minWidth: 740, minHeight: 500)
    }

    private func overview(at now: Date) -> some View {
        LazyVStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Overview").font(.largeTitle.bold())
                Text("Local activity recorded on this Mac. History may be incomplete.")
                    .foregroundStyle(.secondary)
            }
            if linkedID != nil && linkedState == nil {
                ContentUnavailableView("Selected account unavailable", systemImage: "person.crop.circle.badge.questionmark")
            } else if states.isEmpty {
                ContentUnavailableView("No accounts in this set", systemImage: "square.stack.3d.up")
            }
            ForEach(visibleStates) { state in
                OverviewAccountCard(state: state, period: period, now: now, archive: store.heatmap,
                    history: period == .today ? [] : store.quotaHistory.series(for: state.id, period: period, at: now))
            }
        }.padding(24)
    }
}

private struct OverviewAccountCard: View {
    let state: ProviderState
    let period: OverviewPeriod
    let now: Date
    let archive: ActivityArchive
    var history: [QuotaSeries] = []

    @Environment(\.usageAmountStyle) private var usageAmountStyle
    @Environment(\.locale) private var locale

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            header
            if let retryAt = state.failure?.retryAt, retryAt > now {
                StatusMessage(text: RateLimitMessage.until(retryAt))
            } else if state.failure != nil {
                StatusMessage(text: String(localized: "Couldn’t refresh \(state.displayName)"))
            }
            if let snapshot = state.snapshot, snapshot.status == .available {
                readings(for: snapshot)
                if let reason = snapshot.quotaUnavailableReason {
                    StatusMessage(text: reason.message(for: state.provider))
                }
            } else if let message = state.connectionIssueMessage {
                StatusMessage(text: message)
            } else if state.isRefreshing {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    StatusMessage(text: String(localized: "Checking usage…"))
                }
            } else if state.failure == nil {
                StatusMessage(text: String(localized: "Waiting for update"))
            }
            if !history.isEmpty {
                QuotaHistoryView(series: history, period: period, now: now)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(.quaternary))
    }

    private var header: some View {
        HStack(spacing: 10) {
            ProviderLogoTile(provider: state.provider)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: state.displayName).font(.headline)
                if let plan = state.snapshot?.planName {
                    Text(verbatim: plan).font(.caption).foregroundStyle(.secondary)
                }
                if let source = state.snapshot?.sourceLabel {
                    Text(verbatim: source).font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            if let snapshot = state.snapshot, snapshot.status == .available {
                if snapshot.isStale(at: now) || state.failure != nil {
                    Label("Stale data", systemImage: "clock").font(.caption).foregroundStyle(.orange)
                }
                Group {
                    if now.timeIntervalSince(snapshot.dataDate) < 60 {
                        Text("Updated just now")
                    } else {
                        WidgetUpdatedLabel(updatedAt: snapshot.dataDate, now: now)
                    }
                }
                .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder private func readings(for snapshot: ProviderSnapshot) -> some View {
        let reading = OverviewReading(snapshot: snapshot, period: period, now: now)
        if let costs = snapshot.reportedCosts {
            if let total = costs.total(period: period, at: now) {
                metric("Reported API costs · UTC", ReportedCosts.formattedUSD(total, locale: locale))
            } else {
                Text("No costs reported for this period").foregroundStyle(.secondary)
            }
        } else if reading.hasActivity {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 26) { activityMetrics(reading) }
                VStack(alignment: .leading, spacing: 12) { activityMetrics(reading) }
            }
            if let metric = reading.metric, !reading.days.isEmpty {
                Chart(reading.days) { day in
                    BarMark(x: .value("Day", day.start, unit: .day), y: .value(metricName(metric), value(day, metric: metric)))
                        .foregroundStyle(Color.accentColor.gradient).cornerRadius(3)
                        .annotation(position: .overlay) { EmptyView() }
                        .accessibilityLabel(Text(day.start.formatted(date: .abbreviated, time: .omitted)))
                        .accessibilityValue(Text(value(day, metric: metric).formatted()))
                }
                .chartYAxis { AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) }
                .chartXAxis { AxisMarks(values: .automatic(desiredCount: 5)) }
                .frame(height: 110)
            }
        } else if state.isMasked {
            Label("Privacy Mode", systemImage: "eye.slash").foregroundStyle(.secondary)
        } else if snapshot.activity.history != nil && snapshot.quotaUnavailableReason != .permissionDenied {
            Text("No local activity for this period").foregroundStyle(.secondary)
        }
        if let history = snapshot.activity.history, history.hasActivity {
            OverviewInsightsView(insights: OverviewInsights(history: history, reading: reading, period: period, now: now),
                                 period: period)
        }
        let days = archive.cells(for: state.id, at: now, privacyMode: state.isMasked)
        UsageHeatmap(cells: days, preferred: snapshot.activity.history?.metric == .credits ? .credits : .tokens)
        if !reading.models.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("Models").font(.subheadline.weight(.semibold))
                ForEach(reading.models.prefix(10)) { model in
                    HStack {
                        Text(verbatim: model.displayName).lineLimit(1)
                        Spacer()
                        Text(verbatim: UsageFormatter.tokens(model.totalTokens, locale: locale)).monospacedDigit()
                        Text("tokens").foregroundStyle(.secondary)
                    }.font(.callout)
                }
            }
        }
        if snapshot.reportedCosts == nil, let balance = snapshot.balance {
            Divider()
            HStack(alignment: .top, spacing: 24) {
                if let value = balance.remaining { metric("Balance", UsageFormatter.money(value, currency: balance.currency)) }
                if let value = balance.spentToday { metric("Reported spend today", UsageFormatter.money(value, currency: balance.currency)) }
                if let value = balance.spentThisMonth { metric("Reported spend this month", UsageFormatter.money(value, currency: balance.currency)) }
            }
        }
        let windows = snapshot.windows.asOf(now).filter { $0.usage != nil }
        if !windows.isEmpty {
            Divider()
            ForEach(windows) { window in
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text(window.kind.titleKey)
                        if let scope = window.scope { Text(verbatim: scope).foregroundStyle(.secondary) }
                        Spacer()
                        if let usage = window.usage {
                            Text(verbatim: usageAmountStyle.percent(usage)).monospacedDigit()
                            usageAmountStyle.unit.foregroundStyle(.secondary)
                        }
                    }
                    if let reset = window.resetsAt {
                        WidgetResetLabel(resetsAt: reset, now: now).foregroundStyle(.secondary).font(.caption)
                    }
                    if let plan = state.plan(for: window, at: now) {
                        QuotaPaceView(plan: plan, now: now)
                    }
                }.font(.callout)
            }
        }
    }

    @ViewBuilder private func activityMetrics(_ reading: OverviewReading) -> some View {
        if let tokens = reading.tokens { metric("Tokens", UsageFormatter.tokens(tokens, locale: locale)) }
        if let requests = reading.requests { metric("Requests", UsageFormatter.count(requests, locale: locale)) }
        if let credits = reading.credits { metric("Credits", UsageFormatter.credits(credits, locale: locale)) }
        if let cost = reading.estimatedCost {
            metric("API price estimate", (reading.isCostComplete ? "" : "≥ ") + UsageFormatter.money(cost, locale: locale))
        }
    }

    private func metric(_ title: LocalizedStringKey, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(verbatim: value).font(.title3.weight(.semibold)).monospacedDigit()
        }
    }

    private func metricName(_ metric: ActivityHistory.Metric) -> String {
        switch metric { case .tokens: String(localized: "Tokens"); case .credits: String(localized: "Credits"); case .requests: String(localized: "Requests") }
    }

    private func value(_ day: ActivityHistory.Day, metric: ActivityHistory.Metric) -> Double {
        switch metric { case .tokens: Double(day.tokens); case .credits: NSDecimalNumber(decimal: day.credits ?? 0).doubleValue; case .requests: Double(day.requests) }
    }
}
