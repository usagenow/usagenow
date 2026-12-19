import Foundation
import Testing
@testable import UsageNow

@MainActor
struct QuotaHistoryTests {
    let today = TestDates.noon
    let source = SourceKey(provider: .codex)

    @Test func recordsPeaksByDayAndWindowWithoutCombiningCyclesOrFillingGaps() {
        let history = QuotaHistory(calendar: TestDates.utc)
        for (days, use) in [(-7, 10.0), (-4, 45), (0, 95)] {
            let date = today.addingTimeInterval(Double(days * 86_400))
            _ = history.observe(Fixtures.snapshot(.codex, fiveHour: use, weekly: 3, at: date), at: date)
        }
        let reset = today.addingTimeInterval(4_000)
        _ = history.observe(Fixtures.snapshot(.codex, fiveHour: 8, weekly: 12, at: reset), at: reset)
        let week = history.series(for: source, period: .week, at: reset)
        #expect(week.map(\.kind) == [.fiveHour, .weekly])
        #expect(week.first?.points.map(\.used.value) == [45, 95])
        #expect(week.last?.points.map(\.used.value) == [3, 12])
        #expect(history.series(for: source, period: .month, at: reset).first?.points.count == 3)
    }

    @Test func staleAndFailedReadingsNeverCountAsToday() {
        let history = QuotaHistory(calendar: TestDates.utc)
        let snapshot = Fixtures.snapshot(.codex, at: today)
        _ = history.observe(snapshot, at: today.addingTimeInterval(601))
        _ = history.observe(snapshot, at: today.addingTimeInterval(-1))
        var denied = snapshot
        denied.quotaUnavailableReason = .signInExpired
        _ = history.observe(denied, at: today)
        #expect(history.series(for: source, period: .month, at: today).isEmpty)
        var midnight = snapshot
        let start = TestDates.utc.startOfDay(for: today)
        midnight.limitsUpdatedAt = start.addingTimeInterval(-60)
        _ = history.observe(midnight, at: start)
        #expect(history.series(for: source, period: .today, at: start).isEmpty)
        #expect(history.series(for: source, period: .week, at: start).count == 2)
    }

    @Test func retainsThirtyDaysLocallyWithNoNamesAndPurgesInactiveAccounts() throws {
        let suite = "DailyPeaks.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let history = QuotaHistory(defaults: defaults, calendar: TestDates.utc)
        var inactive = Fixtures.snapshot(.codex, at: today)
        inactive.account = AccountTag(id: "uuid", name: "Private label")
        _ = history.observe(inactive, at: today)
        let initial = try #require(defaults.data(forKey: "quotaDailyPeaks.v1"))
        #expect(!String(decoding: initial, as: UTF8.self).contains("Private label"))
        #expect(history.series(for: source, period: .month, at: today).isEmpty)
        for i in 0...34 {
            let date = today.addingTimeInterval(Double(i * 86_400))
            _ = history.observe(Fixtures.snapshot(.codex, at: date), at: date)
        }
        let date = today.addingTimeInterval(34 * 86_400)
        let restored = QuotaHistory(defaults: defaults, calendar: TestDates.utc)
        #expect(restored.series(for: source, period: .month, at: date).first?.points.count == 30)
        #expect(restored.series(for: inactive.id, period: .month, at: today).isEmpty)
        restored.remove(source)
        #expect(QuotaHistory(defaults: defaults).series(for: source, period: .month, at: date).isEmpty)
    }
}
