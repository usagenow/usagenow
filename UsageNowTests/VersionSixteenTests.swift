import AppKit
import Testing
@testable import UsageNow

@MainActor
struct VersionSixteenTests {
    private let now = TestDates.noon
    private let codex = SourceKey(provider: .codex)

    @Test func pinsArePersistentAndSeparateFromManualAndWidgetOrder() {
        let suite = "PinOrder.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let prefs = ProviderPreferences(defaults: defaults)
        let initial = prefs.order
        let enabled = prefs.enabledProviders
        prefs.togglePin(.cursor)
        prefs.togglePin(.claudeCode)
        let loaded = ProviderPreferences(defaults: defaults)
        #expect(loaded.pinned == [.cursor, .claudeCode])
        #expect(loaded.order == initial)
        #expect(loaded.enabledProviders == enabled)
        let ordered = loaded.pinsFirst(initial, id: \.self)
        #expect(Set(ordered.prefix(2)) == loaded.pinned)
        #expect(!loaded.move(.codex, to: .cursor, visible: ordered))
        #expect(loaded.move(.cursor, to: .claudeCode, visible: ordered))
        #expect(loaded.order.filter { !loaded.pinned.contains($0) } == initial.filter { !loaded.pinned.contains($0) })
        prefs.togglePin(.cursor)
        prefs.togglePin(.claudeCode)
        #expect(prefs.pinsFirst(initial, id: \.self) == initial)
    }

    @Test func searchAndAttentionRespectDisabledToolsAndAccountSets() {
        let suite = "Search.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let prefs = ProviderPreferences(defaults: defaults)
        prefs.togglePin(.claudeCode)
        prefs.setEnabled(false, for: .cursor)
        let added = AccountTag(id: "test", name: "Office")
        let states = [
            ProviderState(provider: .codex, snapshot: Fixtures.snapshot(.codex, at: now)),
            ProviderState(provider: .claudeCode, snapshot: .notAuthenticated(.claudeCode, at: now)),
            ProviderState(provider: .claudeCode, account: added, snapshot: .notAuthenticated(.claudeCode, at: now)),
            ProviderState(provider: .gemini, snapshot: .notInstalled(.gemini, at: now)),
            ProviderState(provider: .cursor, snapshot: .notAuthenticated(.cursor, at: now))
        ]
        func find(_ filter: ProviderListFilter, _ query: String = "") -> [ProviderID] {
            filter.results(query: query, preferences: prefs, states: states, at: now)
        }
        #expect(find(.all, "  cLaUde  ") == [.claudeCode])
        #expect(find(.enabled, "Cursor").isEmpty)
        #expect(find(.pinned) == [.claudeCode])
        #expect(find(.attention) == [.claudeCode])
        #expect(find(.all, "no such tool").isEmpty)
        let sets = AccountSets(defaults: defaults)
        sets.setMembership(true, source: codex, in: "work")
        sets.selectedID = "work"
        let active = sets.displaying(states, enabled: prefs.enabledProviders)
        #expect(prefs.pinsFirst(active, id: \.provider).map(\.id) == [codex])
        let group = prefs.pinsFirst(Array(states.prefix(3)), id: \.provider)
        #expect(group.map(\.id) == [states[1].id, states[2].id, codex])
        #expect(ProviderMenuBarReading.focusing(codex, in: group).first?.id == codex)
    }

    @Test func lowStatusUsesSelectedWindowsAndRejectsStaleOrUnknownValues() {
        var state = ProviderState(provider: .codex, snapshot: Fixtures.snapshot(.codex, fiveHour: 84, weekly: 85, at: now))
        let style = MenuBarStyle(size: .large, highlightsLowUsage: true)
        func read(_ mode: ProviderIconMode) -> ProviderMenuBarReading {
            .init(state: state, at: now, mode: mode)
        }
        #expect(!MenuBarStyle().warns(for: read(.both)))
        #expect(style.warns(for: read(.both)))
        #expect(!style.warns(for: read(.fiveHour)))
        #expect(style.warns(for: read(.weekly)))
        #expect(style.warns(for: read(.reset)))
        #expect(!style.warns(for: read(.icon)))
        state.failure = RefreshFailure(message: "offline", date: now)
        #expect(!style.warns(for: read(.automatic)))
        state.failure = nil
        state.snapshot?.limitsUpdatedAt = now.addingTimeInterval(-601)
        #expect(!style.warns(for: read(.both)))
        state.snapshot?.windows = []
        #expect(!style.warns(for: read(.automatic)))
    }

    @Test func iconChangesAreBoundedAndDoNotResetAccountModes() {
        let suite = "Appearance.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let prefs = AppPreferences(defaults: defaults, languageDomain: nil)
        #expect(prefs.menuBarStyle.size.rawValue == 15)
        prefs.menuBarItems = .init(layout: .providers, sources: [codex])
        prefs.menuBarItems.setMode(.both, for: codex)
        for size in MenuBarStyle.Size.allCases {
            prefs.menuBarStyle = MenuBarStyle(size: size, highlightsLowUsage: true)
            let same = AppPreferences(defaults: defaults, languageDomain: nil)
            #expect(same.menuBarStyle == prefs.menuBarStyle)
            for provider in ProviderCatalog.available {
                let image = ProviderMenuBarArtwork.image(for: provider.id, size: size)
                #expect(image.isTemplate && image.size.width == CGFloat(size.rawValue))
                #expect(image === ProviderMenuBarArtwork.image(for: provider.id, size: size))
            }
        }
        prefs.menuBarStyle = .init()
        #expect(prefs.menuBarItems.mode(for: codex) == .both)
    }

    @Test func partialClaudeReportsAndNetworkErrorsHaveSafeGuidance() {
        var state = ProviderState(provider: .claudeCode, snapshot: Fixtures.snapshot(.claudeCode, at: now))
        for reason in [QuotaUnavailableReason.signInExpired, .permissionDenied, .temporarilyUnavailable] {
            state.snapshot?.quotaUnavailableReason = reason
            let health = ConnectionHealth(state, at: now)
            #expect(health.guidance(for: state) != nil)
        }
        for code in [URLError.Code.timedOut, .notConnectedToInternet, .networkConnectionLost] {
            let cause = RefreshFailure.Cause(error: URLError(code))
            #expect(cause == (code == .timedOut ? .timeout : .offline))
            state.failure = RefreshFailure(message: "/Users/fake/private-password", date: now, cause: cause)
            let message = ConnectionHealth(state, at: now).message(for: state)
            #expect(!String(localized: message).contains("private-password"))
        }
    }

    @Test func combinedIconUsesTheRightAccountAndDisplayThreshold() {
        let personal = ProviderState(provider: .codex, snapshot: Fixtures.snapshot(.codex, fiveHour: 42, at: now))
        let work = ProviderState(provider: .codex, account: AccountTag(id: "work", name: "Work"),
            snapshot: Fixtures.snapshot(.codex, fiveHour: 84.6, at: now))
        let choose = MenuBarChoice(mode: .mostCriticalPercentage)
        let style = MenuBarStyle(highlightsLowUsage: true)
        let current = choose.statusReading(in: [personal, work], at: now)
        #expect(current?.source == work.id)
        #expect(current?.usage?.remainingDisplayValue == 15)
        #expect(current.map { style.warns(for: $0) } == true)
        #expect(choose.statusReading(in: [personal, work], at: now.addingTimeInterval(3660))?.usage?.remainingDisplayValue == 50)
        #expect(MenuBarChoice(mode: .iconOnly).statusReading(in: [work], at: now) == nil)
        #expect(RefreshFailure.Cause(error: APIKeyClient.Failure.invalidCredential) == .authentication)
        #expect(RefreshFailure.Cause(error: APIKeyClient.Failure.permissionDenied) == .permission)
        #expect(RefreshFailure.Cause(error: APIKeyClient.Failure.unexpectedStatus(503)) == .service)
        #expect(RefreshFailure.Cause(error: CocoaError(.fileReadUnknown)) == .unknown)
    }

    @Test func recentForecastIgnoresIdleBurstsAndFollowsSustainedChanges() {
        func estimate(_ values: [Double]) -> QuotaPace.Estimate? {
            let points = values.enumerated().map { i, value in
                QuotaPace.Point(date: now.addingTimeInterval(Double(i + 1 - values.count) * 600),
                                used: UsagePercentage(percent: value)!)
            }
            let window = UsageWindow(kind: .fiveHour, usage: points.last?.used, resetsAt: now.addingTimeInterval(7200))
            return QuotaPace(window: window, points: points).estimate(at: now)
        }
        #expect(estimate([10, 20, 85, 85, 85]) == .lastsUntilReset)
        #expect(estimate([10, 10, 10, 80]) == nil)
        #expect(estimate([20, 20, 20, 20, 30, 40, 50]) == .exhaustsBeforeReset(now.addingTimeInterval(3000)))
        #expect(estimate([10, 35, 60, 65, 70, 75]) == .exhaustsBeforeReset(now.addingTimeInterval(3000)))
        #expect(estimate([85, 90, 2, 3]) == nil)
    }
}
