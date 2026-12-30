import Foundation
import Testing
@testable import UsageNow

@MainActor
struct ActivityArchiveTests {
    private let now = TestDates.noon
    private let source = SourceKey(provider: .codex)

    @Test func importsOnlyObservedDaysAndStoresCountsWithoutSessions() throws {
        let suite = "Archive.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let archive = ActivityArchive(defaults: defaults)
        let period = ActivityPeriod(now: now, calendar: .current)
        var snapshot = Fixtures.snapshot(.codex, at: now)
        snapshot.account = AccountTag(id: "123", name: "secret account")
        let work = SourceKey(provider: .codex, account: "123")
        let records = [ActivityRecord(key: "secret message", timestamp: period.start, tokens: 123, model: "secret model")]
        snapshot.activity = LocalActivity(history: ActivityHistory(records: records, period: period))
        archive.record(snapshot, for: work, at: now)
        archive.record(snapshot, for: work, at: now)
        let cells = ActivityArchive(defaults: defaults).cells(for: work, at: now, privacyMode: false)
        #expect(cells.count == 90)
        #expect(cells.suffix(30).first?.id == period.start)
        #expect(cells.suffix(30).first?.total.tokens == 123)
        #expect(cells.last?.total.tokens == 0)
        #expect(cells.filter { $0.total.hasData }.count == 2)
        #expect(archive.cells(for: source, at: now, privacyMode: false).isEmpty)
        let data = try #require(defaults.data(forKey: "activityDailyTotals.v1"))
        #expect(!String(decoding: data, as: UTF8.self).contains("secret"))
        snapshot.activity = LocalActivity(tokensToday: 18)
        archive.record(snapshot, for: work, at: now)
        snapshot.activity.tokensToday = 9
        archive.record(snapshot, for: work, at: now)
        #expect(archive.cells(for: work, at: now, privacyMode: false).last?.total.tokens == 9)
        archive.remove(work)
        #expect(defaults.data(forKey: "activityDailyTotals.v1") == nil)
    }

    @Test func retentionUsesLocalCalendarAndPreservesMissingDays() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
        let end = try #require(calendar.date(from: DateComponents(year: 2026, month: 3, day: 9, hour: 1)))
        let archive = ActivityArchive(calendar: calendar)
        let starts = ActivityPeriod(now: end, calendar: calendar, days: 91).dayStarts
        for (index, date) in starts.enumerated() where index != 88 {
            var value = Fixtures.snapshot(.codex, at: date)
            value.activity.tokensToday = Int64(index)
            archive.record(value, for: source, at: date)
        }
        let cells = archive.cells(for: source, at: end, privacyMode: false)
        #expect(cells.map(\.id) == Array(starts.dropFirst()))
        #expect(cells.first?.total.tokens == 1)
        #expect(cells[87].total.tokens == nil)
        #expect(cells[88].total.tokens == 89)
        #expect(cells[89].id.timeIntervalSince(cells[88].id) == 82_800)
        let expired = try #require(calendar.date(byAdding: .day, value: 90, to: end))
        archive.retain([source], at: expired)
        #expect(archive.cells(for: source, at: expired, privacyMode: false).isEmpty)
    }

    @Test func timezoneChangeKeepsCivilDayAndDoesNotMoveYesterdayToToday() throws {
        let suite = "Zone.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        var first = Calendar(identifier: .gregorian)
        first.timeZone = try #require(TimeZone(secondsFromGMT: -8 * 3600))
        var second = first
        second.timeZone = try #require(TimeZone(secondsFromGMT: 9 * 3600))
        let date = try #require(first.date(from: DateComponents(year: 2026, month: 12, day: 2, hour: 20)))
        let local = ActivityArchive(defaults: defaults, calendar: first)
        local.record(Fixtures.snapshot(.codex, at: date), for: source, at: date)
        let away = ActivityArchive(defaults: defaults, calendar: second)
        let cells = away.cells(for: source, at: date, privacyMode: false)
        #expect(cells.dropLast().last?.total.tokens == 1_000_000)
        #expect(cells.last?.total.tokens == nil)
    }

    @Test func noUnknownTokensOrCreditDisclosure() throws {
        let archive = ActivityArchive()
        let period = ActivityPeriod(now: now, calendar: .current)
        var value = Fixtures.snapshot(.codex, at: now)
        value.activity = .unknown
        archive.record(value, for: source, at: now)
        #expect(archive.cells(for: source, at: now, privacyMode: false).isEmpty)
        let amount = try #require(Decimal(string: "0.00125"))
        value.activity.history = ActivityHistory(credits: [(now, amount)], period: period)
        archive.record(value, for: source, at: now)
        let masked = archive.cells(for: source, at: now, privacyMode: true)
        #expect(masked.allSatisfy { $0.total.credits == nil && $0.total.tokens == nil })
        #expect(masked.last?.total.requests == 1)
        #expect(archive.cells(for: source, at: now, privacyMode: false).last?.total.credits == amount)
        value.activity.history = ActivityHistory(requests: [now, now], period: period)
        archive.record(value, for: source, at: now)
        #expect(archive.cells(for: source, at: now, privacyMode: false).last?.total == .init(requests: 2))
    }

    @Test func offlineKeepsTotalsWhileAccountRemovalReplacementAndDisableClearThem() async {
        let fixed = now
        let account = ProviderAccount(id: "work", provider: .codex, name: "Office")
        let value = Fixtures.snapshot(.codex, at: fixed)
        let stub = StubProvider(.codex, .success(value))
        let extra = StubProvider(.codex, .success(value), account: account)
        let store = UsageStore(providers: [stub, extra], now: { fixed })
        func recorded(_ id: SourceKey) -> Bool {
            !store.heatmap.cells(for: id, at: fixed, privacyMode: false).isEmpty
        }
        await store.refresh()
        #expect(recorded(source) && recorded(extra.sourceKey))
        await store.setAccounts([])
        #expect(recorded(source) && !recorded(extra.sourceKey))
        await stub.setResult(.failure(URLError(.notConnectedToInternet)))
        await store.refresh()
        #expect(recorded(source))
        store.connectionDidChange(provider: .codex, account: nil)
        #expect(!recorded(source))
        await stub.setResult(.success(value))
        await store.refresh()
        #expect(recorded(source))
        await store.setEnabledProviders([])
        #expect(!recorded(source))
        await store.setEnabledProviders([.codex])
        await stub.setResult(.success(.notAuthenticated(.codex, at: now)))
        await store.refresh()
        #expect(!recorded(source))
    }

    @Test func aReplacedConnectionsLateReadingCannotRepopulateHistory() async throws {
        let fixed = now
        let slow = StubProvider(.codex, .success(Fixtures.snapshot(.codex, at: fixed)), delay: .milliseconds(80))
        let store = UsageStore(providers: [slow], now: { fixed })
        let task = Task { await store.refresh() }
        for _ in 0..<100 {
            if await slow.fetchCount > 0 { break }
            try await Task.sleep(for: .milliseconds(2))
        }
        #expect(await slow.fetchCount == 1)
        store.connectionDidChange(provider: .codex, account: nil)
        await task.value
        #expect(store.heatmap.cells(for: source, at: fixed, privacyMode: false).isEmpty)
    }

    @Test func layoutMapsWeeksAndIgnoresPaddingForEveryStartDay() {
        for weekday in 1...7 {
            var calendar = Calendar(identifier: .gregorian)
            calendar.firstWeekday = weekday
            for count in [30, 90] {
                let layout = HeatmapLayout(first: now, count: count, calendar: calendar)
                let covered = (0..<layout.weeks).flatMap { column in
                    (0..<7).compactMap { layout.index(column: column, row: $0) }
                }
                #expect(covered == Array(0..<count))
                for index in covered {
                    let pos = layout.position(index)
                    #expect(layout.index(column: pos.column, row: pos.row) == index)
                }
            }
        }
    }
}
