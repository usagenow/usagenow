import Foundation
import Testing
@testable import UsageNow

@MainActor
struct QuotaPlanningTests {
    private let now = TestDates.noon
    private let day: TimeInterval = 86_400

    private func state(account: String? = nil, usage: Double = 70, reset: TimeInterval = 7200,
                       scope: String? = nil) -> ProviderState {
        let tag = account.map { AccountTag(id: $0, name: "Studio") }
        let history = QuotaHistory()
        var state = ProviderState(provider: .codex, account: tag)
        for offset in [2, 1, 0] {
            let date = now.addingTimeInterval(Double(-600 * offset))
            let windows = [
                UsageWindow(kind: .fiveHour, scope: scope, usage: UsagePercentage(percent: usage - Double(offset * 10)),
                            resetsAt: now.addingTimeInterval(reset)),
                UsageWindow(kind: .weekly, usage: UsagePercentage(percent: 58),
                            resetsAt: now.addingTimeInterval(3 * day))
            ]
            let snapshot = ProviderSnapshot(provider: .codex, status: .available,
                                             windows: windows, updatedAt: date, account: tag)
            state.snapshot = snapshot
            state.quotaPaces = history.observe(snapshot, at: date)
        }
        return state
    }

    private var policy: NotificationPolicy {
        var result = NotificationPolicy()
        result.smartAlertsEnabled = true
        return result
    }

    @Test func independentForecastsAndAllowance() throws {
        let source = state()
        let windows = try #require(source.snapshot?.windows)
        let five = try #require(source.plan(for: windows[0], at: now))
        let weekly = try #require(source.plan(for: windows[1], at: now))
        #expect(five.estimate == .exhaustsBeforeReset(now.addingTimeInterval(1800)))
        #expect(five.allowance == nil)
        #expect(weekly.estimate == .lastsUntilReset)
        #expect(weekly.allowance?.percent == 14)
        #expect(weekly.allowance?.formatted(locale: Locale(identifier: "en_US")) == "14%")
    }

    @Test func allowanceDoesNotRequireATrendOrExtrapolateTheLastDay() throws {
        var source = state()
        source.quotaPaces = []
        let window = try #require(source.snapshot?.windows.last)
        #expect(source.plan(for: window, at: now)?.estimate == nil)
        #expect(source.plan(for: window, at: now)?.allowance?.percent == 14)
        var last = window
        last.resetsAt = now.addingTimeInterval(60)
        #expect(DailyAllowance(window: last, observedAt: now, now: now)?.percent == 42)
        last.usage = UsagePercentage(percent: 99.99)
        #expect(DailyAllowance(window: last, observedAt: now, now: now)?.formatted(locale: Locale(identifier: "en_US")) == "<0.1%")
        last.usage = UsagePercentage(percent: 100)
        #expect(DailyAllowance(window: last, observedAt: now, now: now)?.percent == 0)
    }

    @Test func allowanceRequiresFreshKnownMultiDayLimits() {
        func allowance(_ kind: UsageWindowKind, days: Double?, age: Double = 0) -> Double? {
            let window = UsageWindow(kind: kind, usage: UsagePercentage(percent: 40),
                                     resetsAt: days.map { now.addingTimeInterval(day * $0) })
            return DailyAllowance(window: window, observedAt: now.addingTimeInterval(-age), now: now)?.percent
        }
        #expect(allowance(.weekly, days: 2.5) == 24)
        #expect(allowance(.custom(minutes: 4320), days: 2) == 30)
        #expect(allowance(.monthly, days: 20) == 3)
        #expect(allowance(.allowance, days: 2) == nil)
        #expect(allowance(.weekly, days: 8) == nil)
        #expect(allowance(.fiveHour, days: 0.1) == nil)
        #expect(allowance(.weekly, days: nil) == nil)
        #expect(allowance(.weekly, days: 0) == nil)
        #expect(allowance(.weekly, days: 1, age: -1) == nil)
        #expect(allowance(.weekly, days: 1, age: 601) == nil)
    }

    @Test func forecastsRequireCurrentMatchingSamples() throws {
        var source = state()
        let window = try #require(source.snapshot?.windows.first)
        #expect(source.plan(for: window, at: now.addingTimeInterval(601)) == nil)
        #expect(source.plan(for: window, at: now.addingTimeInterval(-1)) == nil)
        source.snapshot?.limitsUpdatedAt = now.addingTimeInterval(-120)
        #expect(source.plan(for: window, at: now) == nil)
        source.snapshot?.limitsUpdatedAt = nil
        source.snapshot?.quotaUnavailableReason = .signInExpired
        #expect(source.plan(for: window, at: now) == nil)
        source.snapshot?.quotaUnavailableReason = nil
        source.failure = RefreshFailure(message: "offline", date: now)
        #expect(source.plan(for: window, at: now) == nil)
        source.failure = nil
        source.quotaPaces[0].window.scope = "Opus"
        #expect(source.plan(for: window, at: now) == nil)
    }

    @Test func smartAlertsOptInHourlyAndScoped() throws {
        var alerts = ForecastAlerts()
        let a = state(usage: 40) // exactly one hour left at the observed rate
        let b = state(account: "work", scope: "Opus")
        let ids: Set<SourceKey> = [a.id, b.id]
        #expect(alerts.plan(states: [a, b], sources: ids, policy: .init(), now: now).isEmpty)
        #expect(alerts.plan(states: [state(usage: 39)], sources: ids, policy: policy, now: now).isEmpty)
        #expect(alerts.plan(states: [state(reset: 600)], sources: ids, policy: policy, now: now).isEmpty)
        let first = alerts.plan(states: [a, b], sources: ids, policy: policy, now: now)
        #expect(first.count == 2)
        #expect(first.last?.title.contains("Opus") == true)
        #expect(first.last?.title.contains("Studio") == true)
        #expect(alerts.plan(states: [a, b], sources: ids, policy: policy, now: now).isEmpty)
        let persisted = try JSONEncoder().encode(alerts)
        #expect(!String(decoding: persisted, as: UTF8.self).contains("Studio"))
        var restored = try JSONDecoder().decode(ForecastAlerts.self, from: persisted)
        #expect(restored.plan(states: [a, b], sources: ids, policy: policy, now: now).isEmpty)
        restored.forget(a.id)
        #expect(restored.plan(states: [a, b], sources: ids, policy: policy, now: now).count == 1)
        #expect(restored.plan(states: [state(reset: 7205)], sources: ids, policy: policy, now: now).isEmpty)
        #expect(restored.plan(states: [state(reset: 10_800)], sources: ids, policy: policy, now: now).count == 1)
    }

    @Test func togglingSmartAlertsDoesNotRepeatAWarningForTheSameCycle() {
        var alerts = ForecastAlerts()
        let source = state()
        #expect(alerts.plan(states: [source], sources: [source.id], policy: policy, now: now).count == 1)
        #expect(alerts.plan(states: [source], sources: [source.id], policy: .init(), now: now).isEmpty)
        #expect(alerts.plan(states: [source], sources: [source.id], policy: policy, now: now).isEmpty)
        let next = state(reset: 10_800)
        #expect(alerts.plan(states: [next], sources: [source.id], policy: policy, now: now).count == 1)
    }

    @Test func quietAndSnoozedForecastsAreConsumed() {
        var quiet = policy
        quiet.quietHoursEnabled = true
        let hour = Calendar.current.component(.hour, from: now)
        quiet.quietStart = hour * 60
        quiet.quietEnd = ((hour + 1) % 24) * 60
        var snoozed = policy
        snoozed.snoozedUntil = now.addingTimeInterval(300)
        let source = state()
        for muted in [quiet, snoozed] {
            var alerts = ForecastAlerts()
            #expect(alerts.plan(states: [source], sources: [source.id], policy: muted, now: now).isEmpty)
            #expect(alerts.plan(states: [source], sources: [source.id], policy: policy, now: now).isEmpty)
        }
    }

    @Test func excludedOrUnreliableForecastsStaySilent() {
        let source = state()
        var alerts = ForecastAlerts()
        var disabled = policy
        disabled.providers[ProviderID.codex.rawValue] = .init(enabled: false)
        #expect(alerts.plan(states: [source], sources: [source.id], policy: disabled, now: now).isEmpty)
        #expect(alerts.plan(states: [source], sources: [], policy: policy, now: now).isEmpty)
        #expect(alerts.plan(states: [source], sources: [source.id], policy: policy, now: now.addingTimeInterval(605)).isEmpty)
        var failed = source
        failed.failure = RefreshFailure(message: "offline", date: now)
        let masked = source.presented(privacyMode: true, among: [source])
        #expect(alerts.plan(states: [failed, masked], sources: [source.id], policy: policy, now: now).isEmpty)
    }

    @Test func previousNotificationPreferencesRemainIntact() throws {
        let old = Data(#"{"providers":{"codex":{"enabled":true,"warning":30,"critical":6,"resets":false}},"quietStart":1380,"quietEnd":420,"quietHoursEnabled":true}"#.utf8)
        var decoded = try JSONDecoder().decode(NotificationPolicy.self, from: old)
        #expect(!decoded.smartAlertsEnabled)
        #expect(decoded.quietStart == 1380 && decoded.rule(for: .codex).warning == 30)
        decoded.smartAlertsEnabled = true
        let roundTrip = try JSONDecoder().decode(NotificationPolicy.self, from: JSONEncoder().encode(decoded))
        #expect(roundTrip.smartAlertsEnabled)
        #expect(!roundTrip.rule(for: .codex).resets)
    }

    private final class Recorder: LimitNoticeDelivering {
        var immediate: [(String, String)] = []
        func deliver(identifier: String, title: String, body: String, at date: Date?) {
            if date == nil { immediate.append((identifier, body)) }
        }
        func cancel(identifiers: [String]) {}
        func cancelAll() {}
    }

    @Test func forecastCanWarnBeforeThresholdAndRespectsPrivacyAndReplacement() throws {
        let domain = "Planning.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: domain))
        defer { defaults.removePersistentDomain(forName: domain) }
        let recorder = Recorder()
        let source = state(usage: 70)
        let reading = try #require(source.snapshot)
        let notifier = LimitNotifier(defaults: defaults, delivery: recorder, now: { [now] in now })
        func refresh() {
            notifier.update(snapshots: [reading], enabledProviders: [.codex], style: .remaining,
                            policy: policy, forecastStates: [source])
        }
        notifier.setEnabled(true)
        refresh()
        #expect(recorder.immediate.count == 1)
        #expect(recorder.immediate.first?.0.hasPrefix("limit.forecast.") == true)
        notifier.pauseForPrivacy()
        notifier.forget(source.id)
        refresh()
        #expect(recorder.immediate.count == 1)
        notifier.setEnabled(true)
        refresh()
        refresh()
        #expect(recorder.immediate.count == 2)
    }

    @Test func simultaneousWarningsShareOneBannerAndSurviveRelaunch() throws {
        let domain = "Planning.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: domain))
        defer { defaults.removePersistentDomain(forName: domain) }
        let recorder = Recorder()
        let source = state(usage: 83)
        let snapshot = try #require(source.snapshot)
        for _ in 0..<2 {
            let notifier = LimitNotifier(defaults: defaults, delivery: recorder, now: { [now] in now })
            notifier.setEnabled(true)
            notifier.update(snapshots: [snapshot], enabledProviders: [.codex], style: .remaining,
                            policy: policy, forecastStates: [source])
        }
        #expect(recorder.immediate.count == 1)
        #expect(recorder.immediate.first?.0.hasPrefix("limit.low.") == true)
        #expect(recorder.immediate.first?.1.contains("\n") == true)
    }

    @Test func compareOnlyMatchingWindowsAndPlaceUnknownLast() throws {
        let work = state(account: "work", usage: 78, reset: 3600)
        let personal = state(usage: 41)
        let scoped = state(account: "other", scope: "Opus")
        let comparison = AccountComparison(states: [work, scoped, personal], now: now)
        let id = try #require(personal.snapshot?.windows.first?.id)
        #expect(comparison.windows.count == 3)
        let amount = comparison.rows(windowID: id, order: .remaining)
        #expect(amount.map(\.id) == [personal.id, work.id, scoped.id])
        #expect(amount.last?.window == nil)
        #expect(comparison.rows(windowID: id, order: .reset).first?.id == work.id)
        let later = AccountComparison(states: [work], now: now.addingTimeInterval(601))
        #expect(later.rows(windowID: id, order: .remaining).first?.window == nil)
    }
}
