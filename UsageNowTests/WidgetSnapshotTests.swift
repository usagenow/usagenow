import Foundation
import Synchronization
import Testing
@testable import UsageNow

@MainActor
struct WidgetSnapshotWriterTests {
    private let now = TestDates.noon

    private func state(_ provider: ProviderID, windows: [UsageWindow], status: ProviderStatus = .available) -> ProviderState {
        ProviderState(
            provider: provider,
            snapshot: ProviderSnapshot(
                provider: provider,
                status: status,
                planName: "Pro",
                recentModel: "example-model-1",
                windows: windows,
                activity: LocalActivity(tokensToday: 1_000_000, requestsToday: 10),
                updatedAt: now
            )
        )
    }

    private func window(_ kind: UsageWindowKind, used: Double, resetsIn seconds: TimeInterval = 3_600) -> UsageWindow {
        UsageWindow(kind: kind, usage: UsagePercentage(percent: used), resetsAt: now.addingTimeInterval(seconds))
    }

    @Test func convertsEnabledProviders() {
        let snapshot = WidgetSnapshotWriter.makeSnapshot(
            states: [state(.codex, windows: [window(.weekly, used: 42)]), state(.claudeCode, windows: [window(.fiveHour, used: 89)])],
            enabledProviders: [.codex, .claudeCode],
            generatedAt: now
        )
        #expect(snapshot.schemaVersion == WidgetSnapshot.currentSchemaVersion)
        #expect(snapshot.providers.map(\.provider) == [.codex, .claudeCode])
        #expect(snapshot.providers.first?.planName == "Pro")
        #expect(snapshot.providers.first?.windows.first?.usage?.remainingDisplayValue == 58)
    }

    @Test func dropsDisabledProviders() {
        let snapshot = WidgetSnapshotWriter.makeSnapshot(
            states: [state(.codex, windows: []), state(.claudeCode, windows: [])],
            enabledProviders: [.claudeCode],
            generatedAt: now
        )
        #expect(snapshot.providers.map(\.provider) == [.claudeCode])
    }

    @Test func dropsProvidersThatArentInstalled() {
        let snapshot = WidgetSnapshotWriter.makeSnapshot(
            states: [state(.codex, windows: [], status: .notInstalled), state(.claudeCode, windows: [window(.weekly, used: 10)])],
            enabledProviders: [.codex, .claudeCode],
            generatedAt: now
        )
        #expect(snapshot.providers.map(\.provider) == [.claudeCode])
    }

    @Test func noProvidersEnabledState() {
        let snapshot = WidgetSnapshotWriter.makeSnapshot(states: [state(.codex, windows: [])], enabledProviders: [], generatedAt: now)
        #expect(snapshot.state == .noProvidersEnabled)
        #expect(snapshot.providers.isEmpty)
    }

    @Test func noProvidersDetectedState() {
        let snapshot = WidgetSnapshotWriter.makeSnapshot(
            states: [state(.codex, windows: [], status: .notInstalled)],
            enabledProviders: [.codex],
            generatedAt: now
        )
        #expect(snapshot.state == .noProvidersDetected)
    }

    @Test func keepsTheReasonWhenQuotaIsMissing() {
        var missing = state(.claudeCode, windows: [])
        missing.snapshot?.quotaUnavailableReason = .signInExpired
        let snapshot = WidgetSnapshotWriter.makeSnapshot(states: [missing], enabledProviders: [.claudeCode], generatedAt: now)
        #expect(snapshot.providers.first?.quotaUnavailableReason == .signInExpired)
        #expect(snapshot.providers.first?.tokensToday == 1_000_000)
    }

    @Test func mostRelevantWindowIsTheTightestThenSoonest() {
        let provider = WidgetSnapshotWriter.makeSnapshot(
            states: [state(.claudeCode, windows: [
                window(.weekly, used: 34, resetsIn: 3 * 86_400),
                window(.fiveHour, used: 89, resetsIn: 3_600),
            ])],
            enabledProviders: [.claudeCode],
            generatedAt: now
        ).providers.first

        #expect(provider?.mostRelevantWindow?.kind == .fiveHour)

        // Equal remaining: the one resetting sooner wins.
        let tie = [
            UsageWindow(kind: .weekly, usage: UsagePercentage(percent: 50), resetsAt: now.addingTimeInterval(86_400)),
            UsageWindow(kind: .fiveHour, usage: UsagePercentage(percent: 50), resetsAt: now.addingTimeInterval(600)),
        ]
        #expect(tie.mostRelevant?.kind == .fiveHour)

        // Windows with unknown usage are ignored.
        let unknown = [UsageWindow(kind: .weekly, usage: nil, resetsAt: nil), window(.fiveHour, used: 10)]
        #expect(unknown.mostRelevant?.kind == .fiveHour)
    }

    @Test func nextResetIsTheSoonestUpcoming() {
        let snapshot = WidgetSnapshotWriter.makeSnapshot(
            states: [
                state(.codex, windows: [window(.weekly, used: 42, resetsIn: 4 * 86_400)]),
                state(.claudeCode, windows: [window(.fiveHour, used: 20, resetsIn: 3_600)]),
            ],
            enabledProviders: [.codex, .claudeCode],
            generatedAt: now
        )
        let next = snapshot.nextReset(after: now)
        #expect(next?.provider == .claudeCode)
        #expect(next?.resetsAt == now.addingTimeInterval(3_600))
        // Resets already in the past don't count.
        #expect(snapshot.nextReset(after: now.addingTimeInterval(5 * 86_400)) == nil)
    }

    @Test func staleness() {
        let snapshot = WidgetSnapshotWriter.makeSnapshot(states: [], enabledProviders: [.codex], generatedAt: now)
        #expect(!snapshot.isStale(at: now.addingTimeInterval(5 * 60)))
        #expect(snapshot.isStale(at: now.addingTimeInterval(18 * 60)))
    }

    @Test func writesAndReloadsOnlyWhenTheContentChanges() throws {
        let directory = try TemporaryDirectory()
        let store = WidgetSnapshotStore(directory: directory.url)
        let reloads = Counter()
        let writer = WidgetSnapshotWriter(store: store, reloadTimelines: { reloads.increment() }, now: { self.now })

        writer.update(states: [state(.codex, windows: [window(.weekly, used: 42)])], enabledProviders: [.codex])
        #expect(reloads.value == 1)

        // Same content again: no rewrite, no reload.
        writer.update(states: [state(.codex, windows: [window(.weekly, used: 42)])], enabledProviders: [.codex])
        #expect(reloads.value == 1)

        writer.update(states: [state(.codex, windows: [window(.weekly, used: 43)])], enabledProviders: [.codex])
        #expect(reloads.value == 2)
        #expect(store.read()?.providers.first?.windows.first?.usage?.displayValue == 43)
    }

    @Test func unchangedValuesStillPublishTheirNewReadingDate() throws {
        let directory = try TemporaryDirectory()
        let store = WidgetSnapshotStore(directory: directory.url)
        let clock = TestClock(now)
        let reloads = Counter()
        let writer = WidgetSnapshotWriter(store: store, reloadTimelines: { reloads.increment() }, now: { clock.now })
        var reading = state(.codex, windows: [window(.weekly, used: 42)])
        writer.update(states: [reading], enabledProviders: [.codex])

        clock.advance(by: 300)
        reading.snapshot?.updatedAt = clock.now
        writer.update(states: [reading], enabledProviders: [.codex])
        #expect(store.read()?.providers.first?.updatedAt == clock.now)
        #expect(store.read()?.generatedAt == clock.now)
        #expect(reloads.value == 1, "A timestamp-only update while still fresh needn't reload")

        clock.advance(by: 900)
        reading.snapshot?.updatedAt = clock.now
        writer.update(states: [reading], enabledProviders: [.codex])
        #expect(reloads.value == 2, "Recovery from stale data needs a new timeline even if the percentage is unchanged")
    }

    @Test func repeatedFreshReadingsEventuallyReplaceTheOldTimeline() throws {
        let directory = try TemporaryDirectory()
        let store = WidgetSnapshotStore(directory: directory.url)
        let clock = TestClock(now)
        let reloads = Counter()
        let writer = WidgetSnapshotWriter(store: store, reloadTimelines: { reloads.increment() }, now: { clock.now })
        var reading = state(.codex, windows: [window(.weekly, used: 42)])
        writer.update(states: [reading], enabledProviders: [.codex])

        for _ in 0..<5 {
            clock.advance(by: 120)
            reading.snapshot?.updatedAt = clock.now
            writer.update(states: [reading], enabledProviders: [.codex])
        }
        #expect(reloads.value == 1)

        clock.advance(by: 120)
        reading.snapshot?.updatedAt = clock.now
        writer.update(states: [reading], enabledProviders: [.codex])
        #expect(reloads.value == 2, "The first timeline is now stale, even though each file write was fresh")
        #expect(store.read()?.providers.first?.updatedAt == clock.now)
    }

    @Test func theOldestWindowDoesNotHideAFreshWeeklyAllowance() throws {
        var old = window(.fiveHour, used: 80)
        old.observedAt = now.addingTimeInterval(-1_200)
        let week = window(.weekly, used: 58, resetsIn: 3 * 86_400)
        var mixed = state(.codex, windows: [old, week])
        mixed.snapshot?.limitsUpdatedAt = now
        let data = WidgetSnapshotWriter.makeSnapshot(states: [mixed], enabledProviders: [.codex], generatedAt: now)
        let saved = try JSONDecoder.widget.decode(WidgetSnapshot.self, from: JSONEncoder.widget.encode(data))
        #expect(saved.providers.first?.updatedAt == old.observedAt)
        #expect(saved.planningRows(for: .allowance, at: now).first?.allowance?.percent == 14)
        #expect(saved.planningRows(for: .allowance, at: now.addingTimeInterval(601)).isEmpty)
    }

    @Test func timestampOnlyChangesReloadWhenAnIndividualWindowRecovers() {
        var weekly = window(.weekly, used: 50, resetsIn: 3 * 86_400)
        weekly.observedAt = now.addingTimeInterval(-240)
        var other = window(.fiveHour, used: 30)
        other.observedAt = now.addingTimeInterval(-1_200)
        func saved(_ window: UsageWindow) -> WidgetSnapshot {
            WidgetSnapshotWriter.makeSnapshot(states: [state(.codex, windows: [other, window])],
                                              enabledProviders: [.codex], generatedAt: now)
        }
        let before = saved(weekly)
        weekly.observedAt = now
        let fresh = saved(weekly)
        #expect(!fresh.needsReload(comparedTo: before, at: now))
        #expect(fresh.needsReload(comparedTo: before, at: now.addingTimeInterval(361)))
        weekly.usage = UsagePercentage(percent: 60)
        #expect(saved(weekly).needsReload(comparedTo: fresh, at: now))
    }

    @Test func anotherProviderCannotMakeCachedClaudeLimitsLookFresh() {
        var claude = state(.claudeCode, windows: [window(.weekly, used: 70)])
        let capturedAt = now.addingTimeInterval(-4 * 3600)
        claude.snapshot?.limitsUpdatedAt = capturedAt
        claude.snapshot?.quotaUnavailableReason = .signInExpired
        let snapshot = WidgetSnapshotWriter.makeSnapshot(
            states: [state(.codex, windows: [window(.weekly, used: 42)]), claude],
            enabledProviders: [.codex, .claudeCode], generatedAt: now
        )
        #expect(snapshot.providers[0].updatedAt == now)
        #expect(!snapshot.providers[0].isStale(at: now))
        #expect(snapshot.providers[1].updatedAt == capturedAt)
        #expect(snapshot.providers[1].isStale(at: now))
        #expect(snapshot.providers[1].quotaUnavailableReason == .signInExpired)
    }

    /// Switching between "left" and "used" redraws the widget even when the
    /// numbers are the same.
    @Test func carriesTheUsageAmountStyle() throws {
        let directory = try TemporaryDirectory()
        let store = WidgetSnapshotStore(directory: directory.url)
        let reloads = Counter()
        let writer = WidgetSnapshotWriter(store: store, reloadTimelines: { reloads.increment() }, now: { self.now })
        let states = [state(.codex, windows: [window(.weekly, used: 42)])]

        writer.update(states: states, enabledProviders: [.codex], style: .remaining)
        writer.update(states: states, enabledProviders: [.codex], style: .used)
        #expect(reloads.value == 2)
        #expect(store.read()?.usageAmountStyle == .used)
    }

    /// Tools that meter in credits show them where there are no limits.
    @Test func carriesCreditsForProvidersWithoutTokens() {
        var qoder = ProviderState(provider: .qoder)
        qoder.snapshot = ProviderSnapshot(
            provider: .qoder,
            status: .available,
            activity: LocalActivity(requestsToday: 7, creditsToday: Decimal(string: "2.2325")),
            updatedAt: now
        )
        let snapshot = WidgetSnapshotWriter.makeSnapshot(states: [qoder], enabledProviders: [.qoder], generatedAt: now)
        let provider = snapshot.providers.first
        #expect(provider?.creditsToday == Decimal(string: "2.2325"))
        #expect(provider?.activityText(short: true)?.contains("credits") == true)
    }

    /// A newer app may name a provider, window, or reason this widget
    /// doesn't know. Those are skipped; everything else still shows.
    @Test func readsASnapshotFromANewerApp() throws {
        var codex = ProviderState(provider: .codex)
        codex.snapshot = ProviderSnapshot(
            provider: .codex,
            status: .available,
            windows: [UsageWindow(kind: .weekly, usage: UsagePercentage(percent: 42), resetsAt: now.addingTimeInterval(86_400))],
            updatedAt: now
        )
        let snapshot = WidgetSnapshotWriter.makeSnapshot(states: [codex], enabledProviders: [.codex], generatedAt: now)
        var json = try #require(try JSONSerialization.jsonObject(with: JSONEncoder.widget.encode(snapshot)) as? [String: Any])
        var state = try #require(json["state"] as? [String: Any])
        var payload = try #require(state["providers"] as? [String: Any])
        var providers = try #require(payload["_0"] as? [[String: Any]])
        var known = providers[0]
        var windows = try #require(known["windows"] as? [Any])
        windows.append(["kind": "decade", "usage": 10])
        known["windows"] = windows
        known["quotaUnavailableReason"] = "somethingNew"
        providers[0] = known
        providers.append(["provider": "futuretool", "windows": []])
        payload["_0"] = providers
        state["providers"] = payload
        json["state"] = state

        let decoded = try JSONDecoder.widget.decode(WidgetSnapshot.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(decoded.providers.map(\.provider) == [.codex])
        #expect(decoded.providers.first?.windows.map(\.kind) == [.weekly])
        #expect(decoded.providers.first?.quotaUnavailableReason == nil)
    }

    /// Reading got more forgiving; writing didn't change, so an older widget
    /// still reads what this app writes.
    @Test func theWrittenShapeIsUnchanged() throws {
        var codex = ProviderState(provider: .codex)
        codex.snapshot = ProviderSnapshot(provider: .codex, status: .available, updatedAt: now)
        let snapshot = WidgetSnapshotWriter.makeSnapshot(states: [codex], enabledProviders: [.codex], generatedAt: now)
        let json = try #require(try JSONSerialization.jsonObject(with: JSONEncoder.widget.encode(snapshot)) as? [String: Any])
        let state = try #require(json["state"] as? [String: Any])
        let payload = try #require(state["providers"] as? [String: Any])
        #expect(Set(payload.keys) == ["_0"])
        #expect(try JSONDecoder.widget.decode(WidgetSnapshot.self, from: JSONEncoder.widget.encode(snapshot)) == snapshot)

        for empty in [WidgetSnapshot.State.noProvidersEnabled, .noProvidersDetected] {
            let other = WidgetSnapshot(generatedAt: now, state: empty)
            #expect(try JSONDecoder.widget.decode(WidgetSnapshot.self, from: JSONEncoder.widget.encode(other)) == other)
        }
    }

    /// A snapshot written before the choice existed still reads, as "left".
    @Test func olderSnapshotsHaveNoStyle() throws {
        var snapshot = WidgetSnapshot(generatedAt: now, state: .noProvidersEnabled)
        snapshot.usageAmountStyle = .used
        var json = try #require(try JSONSerialization.jsonObject(with: JSONEncoder.widget.encode(snapshot)) as? [String: Any])
        json["usageAmountStyle"] = nil
        let data = try JSONSerialization.data(withJSONObject: json)
        let decoded = try JSONDecoder.widget.decode(WidgetSnapshot.self, from: data)
        #expect(decoded.usageAmountStyle == nil)
    }

    @Test func missingAppGroupIsNotFatal() {
        let writer = WidgetSnapshotWriter(store: nil, reloadTimelines: { Issue.record("Must not reload without a store") }, now: { self.now })
        writer.update(states: [state(.codex, windows: [])], enabledProviders: [.codex])
    }
}

struct WidgetSnapshotStoreTests {
    private let now = TestDates.noon

    private func makeSnapshot() -> WidgetSnapshot {
        WidgetSnapshot(generatedAt: now, state: .providers([
            WidgetProviderSnapshot(
                provider: .codex,
                planName: "Plus",
                modelName: "example-model-1",
                windows: [UsageWindow(kind: .weekly, usage: UsagePercentage(percent: 42), resetsAt: now.addingTimeInterval(3_600))],
                tokensToday: 12_800_000,
                requestsToday: 47
            ),
        ]))
    }

    @Test func roundTrip() throws {
        let directory = try TemporaryDirectory()
        let store = WidgetSnapshotStore(directory: directory.url)
        let snapshot = makeSnapshot()
        try store.write(snapshot)
        #expect(store.read() == snapshot)
    }

    @Test func missingFileReadsAsNil() throws {
        let directory = try TemporaryDirectory()
        #expect(WidgetSnapshotStore(directory: directory.url).read() == nil)
    }

    @Test func corruptFileReadsAsNil() throws {
        let directory = try TemporaryDirectory()
        let store = WidgetSnapshotStore(directory: directory.url)
        try Data("{ not json".utf8).write(to: store.fileURL)
        #expect(store.read() == nil)
    }

    @Test func newerSchemaIsRefused() throws {
        let directory = try TemporaryDirectory()
        let store = WidgetSnapshotStore(directory: directory.url)
        var snapshot = makeSnapshot()
        snapshot.schemaVersion = WidgetSnapshot.currentSchemaVersion + 1
        try store.write(snapshot)
        #expect(store.read() == nil, "A newer snapshot must send the user to the app instead of being guessed at")
    }

    @Test func replacingASnapshotLeavesNoPartialFile() throws {
        let directory = try TemporaryDirectory()
        let store = WidgetSnapshotStore(directory: directory.url)
        try store.write(makeSnapshot())
        var second = makeSnapshot()
        second.generatedAt = now.addingTimeInterval(60)
        try store.write(second)
        #expect(store.read()?.generatedAt == second.generatedAt)
    }

    /// The widget gets the last two weeks' shape — shares of the busiest
    /// day — and nothing when the app's charts are turned off.
    @MainActor @Test func carriesTheRecentDaysShapeOnlyWhenChartsAreOn() {
        let calendar = TestDates.utc
        let period = ActivityPeriod(now: now, calendar: calendar)
        let records = [
            ActivityRecord(key: "a", timestamp: now, tokens: 400, model: "m"),
            ActivityRecord(key: "b", timestamp: now.addingTimeInterval(-86_400), tokens: 1_000, model: "m"),
            ActivityRecord(key: "c", timestamp: now.addingTimeInterval(-20 * 86_400), tokens: 9_000, model: "m"),
        ]
        var snapshot = ProviderSnapshot(provider: .gemini, status: .available, updatedAt: now)
        snapshot.activity = LocalActivity(tokensToday: 400, requestsToday: 1, history: ActivityHistory(records: records, period: period))
        let states = [ProviderState(provider: .gemini, snapshot: snapshot)]

        let days = WidgetSnapshotWriter.makeSnapshot(states: states, enabledProviders: [.gemini], generatedAt: now).providers.first?.recentDays
        #expect(days?.count == 14)
        // The 20-day-old peak is outside the two weeks, so yesterday is the busiest.
        #expect(days?.suffix(2) == [1, 0.4])
        #expect(days?.dropLast(2).allSatisfy { $0 == 0 } == true)

        let off = WidgetSnapshotWriter.makeSnapshot(states: states, enabledProviders: [.gemini], generatedAt: now, includesRecentDays: false)
        #expect(off.providers.first?.recentDays == nil)
    }

    /// The snapshot file is the app's only channel to the widget, so its
    /// shape is pinned: nothing outside this list may ever be written.
    @Test func onlySafeFieldsAreSerialized() throws {
        var snapshot = makeSnapshot()
        snapshot.usageAmountStyle = .used
        if case .providers(var providers) = snapshot.state, !providers.isEmpty {
            providers[0].totals = [UsageTotal(kind: .creditsUsed, value: 12)]
            snapshot.state = .providers(providers)
        }
        let data = try JSONEncoder.widget.encode(snapshot)
        let json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(Set(json.keys) == ["schemaVersion", "generatedAt", "state", "usageAmountStyle"])

        var keys = Set<String>()
        collectKeys(json, into: &keys)
        let allowed: Set<String> = [
            "schemaVersion", "generatedAt", "state", "usageAmountStyle", "language", "providers", "_0",
            "provider", "selectionID", "accountName", "planName", "modelName", "windows", "observedAt", "activityDay", "tokensToday", "requestsToday", "creditsToday",
            "quotaUnavailableReason", "kind", "scope", "usage", "resetsAt", "recentDays", "updatedAt", "totals", "value",
        ]
        #expect(keys.subtracting(allowed).isEmpty, "Unexpected fields: \(keys.subtracting(allowed))")

        // Aggregate counts like "tokensToday" are fine; secrets and
        // identifiers are not.
        let text = String(decoding: data, as: UTF8.self)
        let forbidden = ["accessToken", "refreshToken", "credential", "Bearer", "apiKey", "sk-", "@", "/Users/", "sessionId", "projectPath", "prompt", "cwd"]
        for needle in forbidden {
            #expect(!text.contains(needle), "Snapshot JSON must not contain \(needle)")
        }
    }

    private func collectKeys(_ value: Any, into keys: inout Set<String>) {
        if let object = value as? [String: Any] {
            keys.formUnion(object.keys)
            object.values.forEach { collectKeys($0, into: &keys) }
        } else if let array = value as? [Any] {
            array.forEach { collectKeys($0, into: &keys) }
        }
    }
}

struct WidgetTimelineTests {
    private let now = TestDates.noon

    @Test func anExpiredWindowIsUnknownWithoutAnotherAppRefresh() {
        let reset = now.addingTimeInterval(300)
        let snapshot = WidgetSnapshot(generatedAt: now, state: .providers([
            WidgetProviderSnapshot(provider: .claudeCode, windows: [
                UsageWindow(kind: .fiveHour, usage: UsagePercentage(percent: 100), resetsAt: reset),
                UsageWindow(kind: .weekly, usage: UsagePercentage(percent: 40), resetsAt: now.addingTimeInterval(3 * 86_400)),
            ], updatedAt: now),
        ]))
        let later = snapshot.asOf(reset)
        #expect(later.providers[0].windows[0].usage == nil)
        #expect(later.providers[0].windows[0].resetsAt == reset)
        #expect(later.providers[0].mostRelevantWindow?.kind == .weekly)
        #expect(later.providers[0].updatedAt == now)
        #expect(snapshot.providers[0].windows[0].usage?.displayValue == 100, "The source snapshot is unchanged")
    }

    @Test func timelinePreparesResetsAndStalenessEvenIfReloadIsDelayed() {
        let reset = now.addingTimeInterval(300)
        let snapshot = WidgetSnapshot(generatedAt: now, state: .providers([
            WidgetProviderSnapshot(provider: .codex, windows: [
                UsageWindow(kind: .fiveHour, usage: UsagePercentage(percent: 100), resetsAt: reset),
                UsageWindow(kind: .weekly, usage: UsagePercentage(percent: 20), resetsAt: now.addingTimeInterval(25 * 3600)),
            ], updatedAt: now.addingTimeInterval(-120)),
        ]))
        let dates = WidgetRefreshSchedule.entryDates(after: now, snapshot: snapshot)
        #expect(dates.first == now)
        #expect(dates.contains(reset))
        #expect(dates.contains(now.addingTimeInterval(481)), "This provider becomes stale before the shared file")
        #expect(dates.contains(now.addingTimeInterval(601)))
        #expect(dates.contains(now.addingTimeInterval(3601)), "The weekly reset enters the live countdown range")
        #expect(dates == dates.sorted())
        #expect(Set(dates).count == dates.count)
        #expect(dates.allSatisfy { $0 <= now.addingTimeInterval(86_400) })
    }

    @Test func oldSnapshotsWithoutReadingDatesStillDecode() throws {
        let data = Data("""
            {"schemaVersion":1,"generatedAt":"2026-10-10T12:00:00Z", "state":{"providers":{"_0":[
              {"provider":"codex","windows":[{"kind":300,"usage":25,"resetsAt":"2026-10-10T13:00:00Z"}]}
            ]}}}
            """.utf8)
        let snapshot = try JSONDecoder.widget.decode(WidgetSnapshot.self, from: data)
        #expect(snapshot.providers.count == 1)
        #expect(snapshot.providers[0].updatedAt == nil)
        #expect(snapshot.providers[0].windows[0].usage == UsagePercentage(percent: 25))
        #expect(snapshot.asOf(snapshot.generatedAt.addingTimeInterval(7200)).providers[0].windows[0].usage == nil)
    }

    @Test func refreshesAtTheIdleIntervalWithoutResets() {
        let snapshot = WidgetSnapshot(generatedAt: now, state: .noProvidersEnabled)
        let next = WidgetRefreshSchedule.next(after: now, snapshot: snapshot)
        #expect(next == now.addingTimeInterval(WidgetRefreshSchedule.idleInterval))
    }

    @Test func refreshesJustAfterANearReset() {
        let snapshot = WidgetSnapshot(generatedAt: now, state: .providers([
            WidgetProviderSnapshot(
                provider: .codex,
                windows: [UsageWindow(kind: .fiveHour, usage: UsagePercentage(percent: 50), resetsAt: now.addingTimeInterval(300))]
            ),
        ]))
        let next = WidgetRefreshSchedule.next(after: now, snapshot: snapshot)
        #expect(next == now.addingTimeInterval(300 + WidgetRefreshSchedule.minimumInterval))
    }

    @Test func neverSchedulesTighterThanTheMinimum() {
        let snapshot = WidgetSnapshot(generatedAt: now, state: .providers([
            WidgetProviderSnapshot(
                provider: .codex,
                windows: [UsageWindow(kind: .fiveHour, usage: UsagePercentage(percent: 50), resetsAt: now.addingTimeInterval(1))]
            ),
        ]))
        let next = WidgetRefreshSchedule.next(after: now, snapshot: snapshot)
        #expect(next >= now.addingTimeInterval(WidgetRefreshSchedule.minimumInterval))
    }

    @Test func noSnapshotStillSchedules() {
        #expect(WidgetRefreshSchedule.next(after: now, snapshot: nil) > now)
    }
}

/// A tiny thread-safe counter for callbacks.
final class Counter: Sendable {
    private let count = Mutex(0)

    var value: Int { count.withLock { $0 } }

    func increment() { count.withLock { $0 += 1 } }
}
