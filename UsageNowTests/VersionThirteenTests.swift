import AppIntents
import Foundation
import Testing
@testable import UsageNow

private struct ReportKeys: APIKeyStoring {
    var key: String? = "test-only"
    func key(for provider: ProviderID, account: String?) throws -> String? { key }
    func setKey(_ key: String, for provider: ProviderID, account: String?) throws { Issue.record("Unexpected write") }
    func removeKey(for provider: ProviderID, account: String?) throws { Issue.record("Unexpected deletion") }
}

private actor CostPages: HTTPTransport {
    private var pages: [String]
    private(set) var requests: [URLRequest] = []
    init(_ pages: [String]) { self.pages = pages }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        requests.append(request)
        guard !pages.isEmpty else { throw URLError(.badServerResponse) }
        return (Data(pages.removeFirst().utf8), HTTPURLResponse(url: request.url!, statusCode: 200,
                                                               httpVersion: nil, headerFields: nil)!)
    }
}

struct OrganizationReportTests {
    private let day = try! Date("2026-12-01T00:00:00Z", strategy: .iso8601)

    @Test func openAIPagesKeepOrgCostsSeparateFromEstimatesAndRespectUTC() async throws {
        let time = Int(day.timeIntervalSince1970)
        let pages = CostPages([
            #"{"data":[{"start_time":\#(time-86400),"results":[{"amount":{"currency":"usd","value":8}}]}],"has_more":true,"next_page":"p&2"}"#,
            #"{"data":[{"start_time":\#(time),"results":[{"amount":{"currency":"usd","value":1.25}},{"amount":{"currency":"usd","value":0.05}}]}],"has_more":false}"#
        ])
        let source = APIKeyProvider.organizationCosts(.openAIAPI, keys: ReportKeys(), transport: pages, now: { day.addingTimeInterval(143) })
        let snapshot = try await source.fetchSnapshot(trigger: .manual)
        let costs = try #require(snapshot.reportedCosts)
        #expect(snapshot.balance?.spentToday == Decimal(string: "1.30"))
        #expect(snapshot.balance?.spentThisMonth == snapshot.balance?.spentToday)
        #expect(snapshot.balance?.spendingTimeZoneID == "UTC")
        #expect(snapshot.balance?.remaining == nil)
        #expect(costs.total(period: .week) == Decimal(string: "9.30"))
        #expect(costs.total(period: .today) == costs.balance.spentToday)
        #expect(snapshot.activity.estimatedCostToday == nil)
        #expect(snapshot.windows.isEmpty)
        let requests = await pages.requests
        #expect(requests.count == 2)
        let request = try #require(requests.last)
        let url = try #require(request.url)
        #expect(url.host == "api.openai.com")
        #expect(url.path == "/v1/organization/costs")
        #expect(request.httpMethod == "GET")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer test-only")
        #expect(request.value(forHTTPHeaderField: "x-api-key") == nil)
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        #expect(query.contains(.init(name: "page", value: "p&2")))
        #expect(query.contains(.init(name: "end_time", value: String(time + 86_400))))
        #expect(!url.absoluteString.contains("test-only"))
    }

    @Test func anthropicFractionalCentsAndProductFilters() async throws {
        let stub = StubTransport(status: 200, body:
            #"{"data":[{"starting_at":"2026-12-01T00:00:00Z","cost":{"amount":"41280.000001","currency":"USD"}}],"has_more":false}"#)
        let source = APIKeyProvider.organizationCosts(.anthropicAPI, keys: ReportKeys(), transport: stub, now: { day })
        let reading = try await source.fetchSnapshot(trigger: .automatic)
        #expect(reading.balance?.spentToday == Decimal(string: "412.80000001"))
        let request = try #require(await stub.requests.first)
        let url = try #require(request.url)
        #expect(url.host == "api.anthropic.com")
        #expect(url.path == "/v1/organizations/analytics/cost")
        #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
        #expect(request.value(forHTTPHeaderField: "x-api-key") == "test-only")
        #expect(request.value(forHTTPHeaderField: "anthropic-beta") == "analytics-usage-cost-2026-08-24")
        let params = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let products = params.filter { $0.name == "products[]" }.compactMap(\.value)
        #expect(Set(products) == ["messages_api", "message_batches_api", "managed_agents_api"])
        #expect(params.contains(.init(name: "starting_at", value: "2026-11-01T00:00:00Z")))
    }

    @Test func reportRejectsCurrencyInvalidCentsDuplicateDaysAndStuckPagination() async throws {
        let row = #"{"starting_at":"2026-12-01T00:00:00Z","cost":{"amount":"100","currency":"USD"}}"#
        let more = #"{"data":[],"has_more":true,"next_page":"loop"}"#
        for body in [
            #"{"data":[\#(row),\#(row)],"has_more":false}"#,
            #"{"data":[\#(row)],"has_more":false}"#.replacingOccurrences(of: "USD", with: "EUR"),
            #"{"data":[\#(row)],"has_more":false}"#.replacingOccurrences(of: "100", with: "1.2USD"),
            #"{"data":[\#(row)],"has_more":false}"#.replacingOccurrences(of: "12-01", with: "12-02"),
            #"{"data":[],"has_more":true}"#, more
        ] {
            let source = APIKeyProvider.organizationCosts(.anthropicAPI, keys: ReportKeys(),
                transport: CostPages([body, body]), now: { day })
            await #expect(throws: APIKeyClient.Failure.unreadableResponse) {
                _ = try await source.fetchSnapshot(trigger: .manual)
            }
        }
    }

    @Test func creditsAndTinyAmountsKeepTheirSignAndMidnightDoesNotCarrySpendOver() {
        let costs = ReportedCosts(days: [day: -1], today: day)
        let locale = Locale(identifier: "en_US")
        #expect(ReportedCosts.formattedUSD(-1, locale: locale) == "-$1.00")
        #expect(ReportedCosts.formattedUSD(Decimal(string: "0.000017")!, locale: locale) == "$0.000017")
        #expect(costs.total(period: .today, at: day.addingTimeInterval(86_400)) == nil)
        #expect(costs.total(period: .week, at: day.addingTimeInterval(86_400)) == -1)
        #expect(MenuBarItemsConfiguration().mode(for: SourceKey(provider: .anthropicAPI)) == .icon)
        #expect(MenuBarItemsConfiguration().mode(for: SourceKey(provider: .openAIAPI)) == .icon)
    }

    @Test func emptyReportsStayUnknownAndCredentialsAreOptIn() async throws {
        for id in [ProviderID.openAIAPI, .anthropicAPI] {
            let stub = StubTransport(status: 200, body: #"{"data":[],"has_more":false}"#)
            let missing = APIKeyProvider.organizationCosts(id, keys: ReportKeys(key: nil), transport: stub)
            #expect(try await missing.fetchSnapshot(trigger: .manual).status == .notInstalled)
            #expect(await stub.requests.isEmpty)
            let provider = try #require(APIKeyProvider.connected(id, keys: ReportKeys(), transport: stub))
            let success = try await provider.fetchSnapshot(trigger: .manual)
            #expect(success.reportedCosts?.days.isEmpty == true)
            #expect(success.reportedCosts?.total(period: .month) == nil)
            #expect(success.balance?.spentThisMonth == nil)
            await stub.setStatus(403)
            #expect(try await provider.fetchSnapshot(trigger: .manual).quotaUnavailableReason == .permissionDenied)
            await stub.setStatus(401)
            #expect(try await provider.fetchSnapshot(trigger: .manual).status == .notAuthenticated)
        }
    }
}

struct OverviewAndIconTests {
    @Test func sixModesUseTheRequestedWindowAndAvoidExpiredUsage() throws {
        let now = Date.now
        var state = ProviderState(provider: .codex, snapshot: Fixtures.snapshot(.codex, fiveHour: 8, weekly: 22, at: now))
        func label(_ mode: ProviderIconMode, _ style: UsageAmountStyle = .remaining) -> String? {
            ProviderMenuBarReading(state: state, at: now, mode: mode).text(style: style, at: now)
        }
        #expect(label(.automatic) == "78%")
        #expect(label(.both) == "92% · 78%")
        #expect(label(.both, .used) == "8% · 22%")
        #expect(label(.fiveHour) == "92%")
        #expect(label(.weekly) == "78%")
        #expect(label(.icon) == nil)
        #expect(label(.reset) == ResetTimeFormatter().countdown(from: now, to: now.addingTimeInterval(3 * 86_400)))
        state.snapshot?.windows[0].resetsAt = now
        state.snapshot?.windows.append(UsageWindow(kind: .fiveHour, scope: "Scoped", usage: UsagePercentage(percent: 99)))
        #expect(label(.both) == "— · 78%")
        #expect(label(.automatic) == "1%")
    }

    @Test func iconChoicesMigrateSurviveMoveAndAreRemovedWithTheSource() throws {
        let first = SourceKey(provider: .codex)
        let second = SourceKey(provider: .claudeCode)
        let legacy = #"{"layout":"providers","sources":[{"provider":"codex"},{"provider":"claudeCode"}]}"#
        var selection = try JSONDecoder().decode(MenuBarItemsConfiguration.self, from: Data(legacy.utf8))
        #expect(selection.mode(for: first) == .automatic)
        selection.setMode(.both, for: first)
        selection.setMode(.reset, for: second)
        selection.move(first, by: 1)
        let data = try JSONEncoder().encode(selection)
        selection = try JSONDecoder().decode(MenuBarItemsConfiguration.self, from: data).validated(against: [])
        #expect(selection.sources == [second, first])
        #expect(selection.mode(for: first) == .both)
        #expect(selection.mode(for: second) == .reset)
        selection.select(first, included: false)
        selection.select(first, included: true)
        #expect(selection.mode(for: first) == .automatic)
    }

    @Test func weeklyComparisonUsesLocalCalendarAcrossClockChange() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
        let now = try Date("2026-03-10T14:00:00Z", strategy: .iso8601)
        let period = ActivityPeriod(now: now, calendar: calendar)
        let starts = period.dayStarts
        var snapshot = Fixtures.snapshot(.codex, at: now)
        let records = [ActivityRecord(key: "previous", timestamp: starts[16], tokens: 70, model: "A"),
                       ActivityRecord(key: "first", timestamp: starts[23], tokens: 110, model: "B"),
                       ActivityRecord(key: "latest", timestamp: starts[29], tokens: 30, model: "A")]
        let history = ActivityHistory(records: records, period: period)
        snapshot.activity.history = history
        let reading = OverviewReading(snapshot: snapshot, period: .week, now: now, calendar: calendar)
        let insights = OverviewInsights(history: history, reading: reading, period: .week, now: now, calendar: calendar)
        #expect(insights.cells.map(\.id) == starts)
        #expect(insights.cells.count == 30)
        #expect(insights.previousWeek == 70)
        #expect(insights.weeklyChange == 1)
        #expect(insights.average == 20)
        #expect(insights.peak?.id == starts[23])
        #expect(insights.topModel == "B")
    }

    @Test func unknownDaysAndZeroBaselinesDoNotInventPercentages() {
        let now = Date.now
        let period = ActivityPeriod(now: now, calendar: .current)
        var history = ActivityHistory(requests: [now], period: period)
        let reading = OverviewReading(snapshot: Fixtures.snapshot(.codex, at: now), period: .week, now: now)
        func insights() -> OverviewInsights { OverviewInsights(history: history, reading: reading, period: .week, now: now) }
        #expect(insights().previousWeek == 0)
        #expect(insights().weeklyChange == nil)
        history.days[17].isRequestCountKnown = false
        #expect(insights().previousWeek == nil)
        history = ActivityHistory(credits: [(now, 2), (period.dayStarts[16], 4)], period: period)
        #expect(insights().weeklyChange == -0.5)
        history.days.removeLast()
        #expect(insights().weeklyChange == nil)
        #expect(insights().cells.last?.value == nil)
    }
}

@MainActor
struct PrivacyAndShortcutsTests {
    @Test func presentationMasksCostsAndNamesButLeavesReadingsAndSourceIntact() throws {
        let now = Date.now
        var snapshot = Fixtures.snapshot(.codex, at: now)
        snapshot.account = AccountTag(id: "id", name: "Private Name")
        snapshot.balance = AccountBalance(currency: "USD", remaining: 80)
        snapshot.reportedCosts = ReportedCosts(days: [now: 10], today: now)
        snapshot.activity.estimatedCostToday = 10
        snapshot.activity.creditsToday = 30
        let model = ModelActivity(modelID: "model", totalTokens: 55, requests: 2, estimatedCost: 15)
        snapshot.modelActivity = [model]
        var history = ActivityHistory(credits: [(now, 30)], period: .init(now: now, calendar: .current))
        history.days[29].models = [model]
        history.days[29].estimatedCost = 15
        history.estimatedCost = 15
        snapshot.activity.history = history
        let original = ProviderState(provider: .codex, account: snapshot.account, snapshot: snapshot)
        let masked = original.presented(privacyMode: true, among: [original])
        let safe = try #require(masked.snapshot)
        #expect(masked.id == original.id)
        #expect(safe.windows == snapshot.windows)
        #expect(masked.account?.name == "#1")
        #expect(safe.displayName == masked.displayName)
        #expect(safe.planName == nil && safe.balance == nil && safe.reportedCosts == nil)
        #expect(safe.modelActivity.first?.estimatedCost == nil)
        #expect(safe.activity.estimatedCostToday == nil && safe.activity.creditsToday == nil)
        #expect(safe.activity.history?.estimatedCost == nil && safe.activity.history?.credits == nil)
        #expect(safe.activity.history?.days.last?.estimatedCost == nil)
        #expect(safe.activity.history?.days.last?.models.first?.estimatedCost == nil)
        #expect(safe.activity.history?.days.last?.credits == nil)
        #expect(original.presented(privacyMode: false, among: [original]).snapshot == snapshot)
    }

    @Test func widgetRemasksRestoredDataAndOmitsBillingOnlyAccounts() throws {
        let now = Date.now
        var snapshot = Fixtures.snapshot(.codex, at: now)
        snapshot.activity.creditsToday = 5
        let tag = AccountTag(id: "sample", name: "Secret")
        var state = ProviderState(provider: .codex, account: tag, snapshot: snapshot)
        let previous = WidgetSnapshotWriter.makeSnapshot(states: [state], enabledProviders: [.codex], generatedAt: now)
        let old = try #require(previous.providers.first)
        #expect(old.accountName == "Secret")
        for cold in [false, true] {
            if cold { state.snapshot = nil }
            let states = [state, ProviderState(provider: .openAIAPI, snapshot: Fixtures.snapshot(.openAIAPI, at: now)),
                          ProviderState(provider: .anthropicAPI, snapshot: Fixtures.snapshot(.anthropicAPI, at: now))]
            let snapshot = WidgetSnapshotWriter.makeSnapshot(states: states, enabledProviders: [.codex, .openAIAPI, .anthropicAPI],
                generatedAt: now, previous: previous, privacyMode: true)
            let row = try #require(snapshot.providers.first)
            #expect(snapshot.providers.count == 1)
            #expect(row.id == old.id && row.windows == old.windows)
            #expect(row.accountName == "#1" && row.planName == nil && row.creditsToday == nil)
            #expect(!String(decoding: try JSONEncoder().encode(snapshot), as: UTF8.self).contains("Secret"))
        }
    }

    @Test func privacyPersistsAndWithdrawsScheduledAlerts() {
        let suite = "PrivacyTests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let preferences = AppPreferences(defaults: defaults)
        #expect(!preferences.privacyMode)
        preferences.privacyMode = true
        #expect(AppPreferences(defaults: defaults).privacyMode)
        let delivery = PrivacyDelivery()
        let notifier = LimitNotifier(defaults: defaults, delivery: delivery)
        notifier.setEnabled(true)
        notifier.pauseForPrivacy()
        notifier.update(snapshots: [Fixtures.snapshot(.codex, fiveHour: 99, at: .now)], enabledProviders: [.codex], style: .remaining)
        #expect(!notifier.isEnabled)
        #expect(delivery.cancelled)
    }

    @Test func missingExpiredFailedAndStaleWindowsNeverReturnAReading() {
        let now = Date.now
        var state = ProviderState(provider: .codex, snapshot: Fixtures.snapshot(.codex, at: now))
        #expect(throws: UsageShortcutError.limit) {
            _ = try UsageShortcutRuntime.currentWindow(in: state, limit: .automatic, now: now.addingTimeInterval(601))
        }
        state.snapshot?.windows.removeLast()
        #expect(throws: UsageShortcutError.limit) {
            _ = try UsageShortcutRuntime.currentWindow(in: state, limit: .weekly, now: now)
        }
        state.failure = RefreshFailure(message: "failed", date: now)
        #expect(throws: UsageShortcutError.limit) {
            _ = try UsageShortcutRuntime.currentWindow(in: state, limit: .automatic, now: now)
        }
        state.failure = nil
        state.snapshot?.windows[0].resetsAt = now
        #expect(throws: UsageShortcutError.limit) {
            _ = try UsageShortcutRuntime.currentWindow(in: state, limit: .fiveHour, now: now)
        }
    }

    @Test func actionsUseOneStoreAndRespectSelectionAndPrivacy() async throws {
        let suite = "IntentsTests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let now = Date.now
        let provider = StubProvider(.codex, .success(Fixtures.snapshot(.codex, fiveHour: 8, weekly: 22, at: now)))
        let app = AppState(providers: [provider], defaults: defaults, widgetSnapshots: WidgetSnapshotWriter(store: nil), apiKeys: ReportKeys())
        let old = UsageShortcutRuntime.state
        UsageShortcutRuntime.state = app
        defer { UsageShortcutRuntime.state = old }
        #expect(throws: UsageShortcutError.setup) { _ = try UsageShortcutRuntime.ready() }
        app.firstRun.complete()
        app.preferences.usageAmountStyle = .used
        _ = try await RefreshUsageIntent().perform()
        let entities = try await UsageAccountQuery().suggestedEntities()
        let entity = try #require(entities.first)
        let remaining = RemainingUsageIntent()
        remaining.account = entity
        remaining.limit = .automatic
        let percent = try await remaining.perform()
        #expect(percent.value == 78)
        let reset = UsageResetTimeIntent()
        reset.account = entity
        reset.limit = .fiveHour
        let time = try await reset.perform()
        #expect(time.value == now.addingTimeInterval(3600))
        let setID = try #require(app.accountSets.create(name: "Private set"))
        app.preferences.privacyMode = true
        let sets = try await UsageSetQuery().suggestedEntities()
        let selected = try #require(sets.first { $0.id == setID })
        #expect(selected.name.hasPrefix("#"))
        let change = SwitchUsageSetIntent()
        change.accountSet = selected
        _ = try await change.perform()
        #expect(app.accountSets.selectedID == setID)
        var opened = false
        app.openOverview = { opened = true }
        _ = try await OpenUsageOverviewIntent().perform()
        #expect(opened)
        #expect(await provider.fetchCount == 1)
        #expect(await provider.lastTrigger == .manual)
        app.accountSets.remove(id: setID)
        #expect(throws: UsageShortcutError.set) { try UsageShortcutRuntime.select(setID, in: app.accountSets) }
        await app.store.setEnabledProviders([])
        #expect(throws: UsageShortcutError.account) { _ = try UsageShortcutRuntime.resolve(entity.id, in: app.store) }
    }

    private final class PrivacyDelivery: LimitNoticeDelivering {
        var cancelled = false
        func deliver(identifier: String, title: String, body: String, at date: Date?) { Issue.record("Alert leaked") }
        func cancel(identifiers: [String]) {}
        func cancelAll() { cancelled = true }
    }
}
