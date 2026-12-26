import Foundation
import Testing
@testable import UsageNow

@MainActor
struct OverviewExportTests {
    let calendar = TestDates.utc
    let now = TestDates.noon

    @Test func exportsSelectedRangeWithSeparateCostSources() throws {
        let today = calendar.startOfDay(for: now)
        let prior = today.addingTimeInterval(-8 * 86_400)
        var snapshot = Fixtures.snapshot(.codex, at: now)
        let records = [ActivityRecord(key: "private-session", timestamp: now, tokens: 1840, model: "private-model")]
        snapshot.activity.history = ActivityHistory(records: records, period: ActivityPeriod(now: now, calendar: calendar))
        snapshot.activity.history?.days[29].estimatedCost = Decimal(string: "0.00528")
        snapshot.activity.history?.days[29].isCostComplete = false
        snapshot.activity.history?.days[29].isRequestCountKnown = false
        snapshot.reportedCosts = ReportedCosts(days: [prior: 33, today: -2], today: today)
        let state = ProviderState(provider: .codex, snapshot: snapshot)
        let history = QuotaHistory(calendar: calendar)
        _ = history.observe(snapshot, at: now)
        func export(_ period: OverviewPeriod) throws -> String {
            let data = try #require(OverviewCSV.data(states: [state], history: history, period: period, now: now, calendar: calendar))
            return String(decoding: data, as: UTF8.self)
        }
        let week = try export(.week)
        let month = try export(.month)
        #expect(week.components(separatedBy: ",activity,").count == 8)
        #expect(month.components(separatedBy: ",activity,").count == 31)
        #expect(week.components(separatedBy: ",reported_cost,").count == 2)
        #expect(month.components(separatedBy: ",reported_cost,").count == 3)
        #expect(week.contains(",1840,,,0.00528,false,"))
        #expect(week.contains(",-2\r\n"))
        #expect(week.contains(",quota_peak,5h,"))
        #expect(week.contains(",quota_peak,weekly,"))
        #expect(!week.contains("private-"))
        #expect(week.components(separatedBy: "\r\n").dropLast().allSatisfy { $0.components(separatedBy: ",").count == 14 })
    }

    @Test func preservesCalendarBoundariesForUTCAndLocalDays() throws {
        var local = calendar
        local.timeZone = try #require(TimeZone(secondsFromGMT: 5 * 3600))
        let instant = Date(timeIntervalSince1970: 1_735_761_600) // Jan 1, 2025 20:00 UTC
        var source = Fixtures.snapshot(.codex, at: instant)
        source.reportedCosts = ReportedCosts(days: [calendar.startOfDay(for: instant): 2], today: instant)
        let history = QuotaHistory(calendar: local)
        _ = history.observe(source, at: instant)
        let bytes = try #require(OverviewCSV.data(states: [ProviderState(provider: .codex, snapshot: source)],
                                                 history: history, period: .week, now: instant, calendar: local))
        let csv = String(decoding: bytes, as: UTF8.self)
        #expect(csv.contains("2025-01-01,UTC,"))
        #expect(csv.contains("2025-01-02,\(local.timeZone.identifier),"))
    }

    @Test func protectsAccountAndScopeCellsAndExcludesIdentifiers() throws {
        let history = QuotaHistory(calendar: calendar)
        let account = AccountTag(id: "opaque-123", name: "\t=SUM(1,2) \"studio\"\n")
        var snapshot = Fixtures.snapshot(.codex, at: now)
        snapshot.account = account
        snapshot.windows[0].scope = "@formula"
        _ = history.observe(snapshot, at: now)
        let source = ProviderState(provider: .codex, account: account, snapshot: snapshot)
        let data = try #require(OverviewCSV.data(states: [source], history: history, period: .week, now: now, calendar: calendar))
        let csv = String(decoding: data, as: UTF8.self)
        #expect(csv.contains("\"' =SUM(1,2) \"\"studio\"\" \""))
        #expect(csv.contains("\"'@formula\""))
        #expect(!csv.contains("opaque-123"))
        #expect(csv.components(separatedBy: "\r\n").count == 4)
        let masked = source.presented(privacyMode: true, among: [source])
        #expect(OverviewCSV.data(states: [masked], history: history, period: .week, now: now, calendar: calendar) == nil)
        #expect(OverviewCSV.data(states: [source], history: history, period: .today, now: now, calendar: calendar) == nil)
        #expect(OverviewCSV.data(states: [], history: history, period: .month, now: now, calendar: calendar) == nil)
        history.remove(source.id)
        #expect(OverviewCSV.data(states: [source], history: history, period: .week, now: now, calendar: calendar) == nil)
    }

    @Test func includesOnlySelectedAccountsAndKnownMetrics() throws {
        let history = QuotaHistory(calendar: calendar)
        _ = history.observe(Fixtures.snapshot(.claudeCode, at: now), at: now)
        var source = Fixtures.snapshot(.codex, at: now)
        source.activity.history = ActivityHistory(credits: [(now, Decimal(string: "2.75")!)],
                                                  period: ActivityPeriod(now: now, calendar: calendar))
        let bytes = try #require(OverviewCSV.data(states: [ProviderState(provider: .codex, snapshot: source)],
                                                 history: history, period: .week, now: now, calendar: calendar))
        let text = String(decoding: bytes, as: UTF8.self)
        #expect(text.contains(",2.75,"))
        #expect(!text.contains("Claude") && !text.contains("quota_peak"))
    }
}
