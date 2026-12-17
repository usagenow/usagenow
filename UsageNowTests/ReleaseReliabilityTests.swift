import Foundation
import Testing

@testable import UsageNow

/// Regression tests use local fixtures and controlled suspension points.
struct ReleaseReliabilityTests {
    private let noon = TestDates.noon

    @MainActor @Test func afterWindowReset() {
        var snapshot = Fixtures.snapshot(.codex, fiveHour: 98, weekly: 22, at: noon)
        snapshot.windows[0].resetsAt = noon.addingTimeInterval(10)
        let later = noon.addingTimeInterval(30)
        let state = ProviderState(provider: .codex, snapshot: snapshot)
        let common = MenuBarDisplayMode.codexPercentage.usage(in: [snapshot], at: later)
        let single = ProviderMenuBarReading(state: state, at: later)
        let widget = WidgetSnapshotWriter.makeSnapshot(states: [state], enabledProviders: [.codex], generatedAt: noon)
            .asOf(later)
        #expect(common?.remainingDisplayValue == 78)
        #expect(single.usage?.remainingDisplayValue == 78)
        #expect(widget.providers.first?.mostRelevantWindow?.usage?.remainingDisplayValue == 78)
        #expect(!snapshot.isStale(at: later))
    }
    @Test func overwrittenFile() async throws {
        let dir = try TemporaryDirectory()
        let reader = CodexSessionReader()
        let period = ActivityPeriod(now: noon, calendar: TestDates.utc)
        try dir.writeJSONL(
            "a.jsonl", lines: [CodexFixture.usageRecord(noon, responseID: "aa", total: 222)], modified: noon)
        let a = await reader.activity(roots: [dir.url], period: period)
        try dir.writeJSONL(
            "a.jsonl", lines: [CodexFixture.usageRecord(noon, responseID: "bb", total: 777)],
            modified: noon.addingTimeInterval(5))
        let b = await reader.activity(roots: [dir.url], period: period)
        let c = await CodexSessionReader().activity(roots: [dir.url], period: period)
        #expect(a.activity.tokens == 222 && b.activity.tokens == 777 && c.activity.tokens == 777)
    }
    @Test func changedLoginBeforeUnauthorized() async throws {
        let creds = SequencedCredentials([.found(.init(value: "test-a", expiresAt: nil))], modified: noon)
        let stub = StubTransport(status: 200, body: ClaudeUsageFixture.full)
        let client = ClaudeUsageLimitsClient(credentials: creds, transport: stub, minimumInterval: 0)
        _ = await client.windows(trigger: .automatic, now: { TestDates.noon })
        await creds.save(.found(.init(value: "test-b", expiresAt: nil)), at: noon.addingTimeInterval(60))
        await stub.setStatus(401)
        _ = await client.windows(trigger: .automatic, now: { TestDates.noon.addingTimeInterval(301) })
        await stub.setStatus(200)
        _ = await client.windows(trigger: .automatic, now: { TestDates.noon.addingTimeInterval(602) })
        #expect(await creds.reads == 2)
        #expect(await stub.requests.count == 3)
        #expect(await client.availability == .available)
        _ = await client.windows(trigger: .manual, now: { TestDates.noon.addingTimeInterval(680) })
        #expect(await creds.reads == 2)
        #expect(await client.availability == .available)
    }
    @Test func resetWhileReading() async throws {
        let memory = MemoryQuotaStore()
        let transport = PausedTransport()
        let client = ClaudeUsageLimitsClient(
            credentials: StubCredentials(token: "test"), transport: transport, lastKnownLimits: memory.store)
        let pending = Task { await client.windows(trigger: .automatic, now: { TestDates.noon }) }
        await transport.gate.waitUntilStarted()
        await client.reset()
        #expect(memory.stored == nil)
        await transport.gate.resume()
        #expect(await pending.value == nil)
        #expect(memory.stored == nil)
        #expect(await client.availability == .disabled)
    }
    @Test func changedResponseShape() async throws {
        let memory = MemoryQuotaStore()
        memory.store.save(.init(value: Fixtures.snapshot(.claudeCode, at: noon).windows, fetchedAt: noon))
        let client = ClaudeUsageLimitsClient(
            credentials: StubCredentials(token: "test"), transport: StubTransport(status: 200, body: "{}"),
            lastKnownLimits: memory.store)
        let data = await client.windows(trigger: .automatic, now: { TestDates.noon.addingTimeInterval(100) })
        #expect(data?.fetchedAt == noon)
        #expect(memory.stored?.value.isEmpty == false)
        #expect(await client.availability == .unsupportedResponse)
        #expect(ClaudeUsageLimitsParser.windows(from: Data(#"{"five_hour":null,"seven_day":null}"#.utf8)) == [])
        #expect(ClaudeUsageLimitsParser.windows(from: Data(#"{"five_hour":{"utilization":true}}"#.utf8)) == nil)
    }
    @Test func claudeRespectsRetryAfterEvenOnManualRefresh() async {
        let transport = RateLimitedStub()
        let client = ClaudeUsageLimitsClient(credentials: StubCredentials(token: "test"), transport: transport)
        _ = await client.windows(trigger: .automatic, now: { TestDates.noon })
        _ = await client.windows(trigger: .manual, now: { TestDates.noon.addingTimeInterval(1) })
        _ = await client.windows(trigger: .automatic, now: { TestDates.noon.addingTimeInterval(302) })
        #expect(await transport.calls == 1)
        _ = await client.windows(trigger: .automatic, now: { TestDates.noon.addingTimeInterval(3600) })
        #expect(await transport.calls == 2)
    }
    @Test func localHitDoesNotRefreshOldWeeklyQuota() async throws {
        let dir = try TemporaryDirectory()
        try dir.write(".claude.json", text: ClaudeProfileFixture.pro)
        let root = dir.url
        let env = ClaudeCodeEnvironment(
            configDirectory: root.appending(path: ".claude"), globalConfigFile: root.appending(path: ".claude.json"),
            configDirectoryExists: true, configDirectoryIsReadable: true, globalConfigExists: true, executable: nil)
        let hit =
            #"{"timestamp":"\#(TestDates.iso(noon))","quotaLimits":{"status":"rejected","rateLimitType":"five_hour","resetsAt":\#(Int(noon.timeIntervalSince1970 + 900))}}"#
        try dir.writeJSONL(".claude/projects/a/session.jsonl", lines: [hit], modified: noon)
        let memory = MemoryQuotaStore()
        memory.store.save(
            .init(
                value: [
                    UsageWindow(
                        kind: .weekly, usage: UsagePercentage(percent: 93), resetsAt: noon.addingTimeInterval(3600))
                ], fetchedAt: noon.addingTimeInterval(-7200)))
        let client = ClaudeUsageLimitsClient(
            credentials: StubCredentials(token: nil), transport: StubTransport(status: 200, body: "{}"),
            lastKnownLimits: memory.store)
        let provider = ClaudeCodeProvider(
            discover: { env }, limitsClient: client, limitsEnabled: FeatureSwitch(true), now: { TestDates.noon },
            calendar: TestDates.utc)
        let snapshot = try await provider.fetchSnapshot(trigger: .automatic)
        #expect(snapshot.isStale(at: noon))
        var m: LimitNoticePlanner.Memory = [:]
        let actions = LimitNoticePlanner.plan(snapshots: [snapshot], memory: &m, now: noon)
        let weekly = actions.contains {
            if case .deliver(let notice) = $0 { return notice.window == .weekly }
            return false
        }
        #expect(!weekly)
        #expect(
            actions.contains {
                if case .deliver(let notice) = $0 { return notice.window == .fiveHour }
                return false
            })
    }
    @Test @MainActor func loadingRetainsOnlyPermittedWidgetAccounts() {
        let initial = ProviderState(provider: .codex, snapshot: Fixtures.snapshot(.codex, at: noon))
        let good = WidgetSnapshotWriter.makeSnapshot(states: [initial], enabledProviders: [.codex], generatedAt: noon)
        let loading = ProviderState(provider: .codex, isRefreshing: true)
        let now = noon.addingTimeInterval(15)
        let pending = WidgetSnapshotWriter.makeSnapshot(
            states: [loading], enabledProviders: [.codex], generatedAt: now, previous: good)
        #expect(good.providers.count == 1)
        #expect(pending.providers == good.providers)
        #expect(!pending.needsReload(comparedTo: good, at: now))
        var changed = loading
        changed.canRestoreWidgetReading = false
        #expect(
            WidgetSnapshotWriter.makeSnapshot(
                states: [changed], enabledProviders: [.codex], generatedAt: now, previous: good
            ).providers.isEmpty)
        #expect(
            WidgetSnapshotWriter.makeSnapshot(states: [loading], enabledProviders: [], generatedAt: now, previous: good)
                .providers.isEmpty)
    }
    @Test @MainActor func localSourcesOffline() {
        let s = ProviderState(
            provider: .mistral, snapshot: ProviderSnapshot(provider: .mistral, status: .available, updatedAt: noon),
            lastAttemptAt: noon)
        var policy = AdaptiveRefreshPolicy()
        policy.observe([s], enabled: [.mistral])
        let later = noon.addingTimeInterval(3600)
        #expect(!policy.dueSources([s], enabled: [.mistral], at: later, conditions: .init(online: false)).isEmpty)
        #expect(!policy.dueSources([s], enabled: [.mistral], at: later, conditions: .init(online: true)).isEmpty)
    }
    @Test func repeatedClaudeMessageCrossingMidnight() async throws {
        let dir = try TemporaryDirectory()
        let midnight = TestDates.utc.startOfDay(for: noon)
        let messages = [-1.0, 1.0].map {
            ClaudeFixture.assistant(midnight.addingTimeInterval($0), messageID: "m", requestID: "r")
        }
        try dir.writeJSONL("a.jsonl", lines: messages, modified: noon)
        let activity = await ClaudeSessionReader().activity(
            roots: [dir.url], period: ActivityPeriod(now: noon, calendar: TestDates.utc))
        var s = Fixtures.snapshot(.claudeCode, at: noon)
        s.activity.history = activity.history
        let overview = OverviewReading(snapshot: s, period: .month, now: noon, calendar: TestDates.utc)
        #expect(activity.history.tokens == 100 && activity.history.requests == 1)
        #expect(overview.tokens == 100 && overview.requests == 1)
    }
    @Test func temporaryKeychainFailurePreservesReading() async throws {
        let provider = APIKeyProvider.deepSeek(keys: LockedKeys(), transport: StubTransport(status: 503, body: "{}"))
        await #expect(throws: LockedKeys.Failure.self) {
            _ = try await provider.fetchSnapshot(trigger: .automatic)
        }
    }
    @Test @MainActor func interruptedSetup() {
        let id = "app-audit-\(UUID())"
        let store = UserDefaults(suiteName: id)!
        defer { store.removePersistentDomain(forName: id) }
        let initial = FirstRunSetup(defaults: store)
        _ = AppPreferences(defaults: store)
        _ = ProviderPreferences(defaults: store)
        #expect(initial.needsSetup)
        #expect(FirstRunSetup(defaults: store).needsSetup)
    }
    @Test @MainActor func midnightWithoutRefresh() {
        let snapshot = Fixtures.snapshot(.codex, at: noon)
        let later = noon.addingTimeInterval(24 * 3600)
        let state = ProviderState(provider: .codex, snapshot: snapshot)
        let widget = WidgetSnapshotWriter.makeSnapshot(states: [state], enabledProviders: [.codex], generatedAt: noon)
        #expect(widget.asOf(later).providers.first?.tokensToday == nil)
        let midnight = Calendar.current.dateInterval(of: .day, for: noon)!.end
        #expect(WidgetRefreshSchedule.entryDates(after: noon, snapshot: widget).contains(midnight))
        #expect(!OverviewReading(snapshot: snapshot, period: .today, now: later, calendar: TestDates.utc).hasActivity)
    }
}
private actor RateLimitedStub: HTTPTransport {
    private(set) var calls = 0
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        calls += 1
        return (
            Data(),
            HTTPURLResponse(
                url: request.url!, statusCode: 429, httpVersion: nil, headerFields: ["Retry-After": "3600"])!
        )
    }
}
private struct LockedKeys: APIKeyStoring {
    enum Failure: Error { case temporarilyUnavailable }
    func key(for provider: ProviderID, account: String?) throws -> String? { throw Failure.temporarilyUnavailable }
    func setKey(_ key: String, for provider: ProviderID, account: String?) throws {
        throw Failure.temporarilyUnavailable
    }
    func removeKey(for provider: ProviderID, account: String?) throws { throw Failure.temporarilyUnavailable }
}

extension ReleaseReliabilityTests {
    @MainActor @Test func actualWidgetWriteOnColdStart() async throws {
        let folder = try TemporaryDirectory()
        let disk = WidgetSnapshotStore(directory: folder.url)
        let provider = PausedCodex()
        let store = UsageStore(providers: [provider], enabledProviders: [.codex])
        let writer = WidgetSnapshotWriter(store: disk, reloadTimelines: {}, now: { TestDates.noon })
        try disk.write(
            WidgetSnapshotWriter.makeSnapshot(
                states: [ProviderState(provider: .codex, snapshot: Fixtures.snapshot(.codex, at: noon))],
                enabledProviders: [.codex], generatedAt: noon))
        let task = Task { await store.refresh() }
        await provider.gate.waitUntilStarted()
        try #require(store.states.first?.isRefreshing == true)
        writer.update(states: store.states, enabledProviders: store.enabledProviders)
        #expect(disk.read()?.providers.first?.provider == .codex)
        await provider.gate.resume()
        await task.value
        writer.update(states: store.states, enabledProviders: store.enabledProviders)
        #expect(disk.read()?.providers.count == 1)
    }
    @Test func unusableIDEFallsBackToHealthyCLI() async throws {
        let unknown =
            #"{"groups":[{"displayName":"Models","buckets":[{"bucketId":"unknown","remainingFraction":0.1}]}]}"#
        let transport = StubTransport(status: 200, body: unknown)
        let env = AntigravityEnvironment(
            home: URL(filePath: "/test"), homeExists: true, executable: URL(filePath: "/test/agy"))
        let server = AntigravityLocalServer(
            discover: { .init(endpoints: [.init(port: 52431, csrf: "fake")], hasHostBridgeServer: true) },
            transport: transport)
        let cli = AntigravityCLI(run: { _, args in
            Data((args == ["--version"] ? "1.2.2" : AntigravityCLITests.report).utf8)
        })
        let provider = AntigravityProvider(discover: { env }, server: server, cli: cli, now: { TestDates.noon })
        let snapshot = try await provider.fetchSnapshot(trigger: .automatic)
        #expect(await server.reachability == .requiresCLI)
        #expect(snapshot.windows.count == 2 && snapshot.sourceLabel == "Antigravity CLI")
        #expect(
            await cli.windows(executable: URL(filePath: "/test/agy"), trigger: .manual, now: { TestDates.noon })?.value
                .count == 2)
    }
    @Test func mistralAllRecordsUnreadable() async throws {
        let dir = try TemporaryDirectory()
        try dir.write(".vibe/logs/session/session-x/meta.json", text: "{incomplete")
        let provider = MistralProvider(
            homeDirectory: dir.url, environment: [:], now: { TestDates.noon }, calendar: TestDates.utc)
        let s = try await provider.fetchSnapshot(trigger: .automatic)
        #expect(s.status == .unavailable && s.activity.tokensToday == nil)

    }
    @Test @MainActor func diagnosticLinkHasNoReport() {
        #expect(ReportProblemView.issuesURL.query == nil)
    }
    @Test @MainActor func consentRevokedWhileWaiting() async throws {
        let id = "audit-telemetry-\(UUID())"
        let defaults = UserDefaults(suiteName: id)!
        defer { defaults.removePersistentDomain(forName: id) }
        let prefs = AnalyticsPreferences(defaults: defaults)
        prefs.isSharingEnabled = true
        let telemetry = PendingTelemetry()
        let identity = InstallationIdentity(store: InMemorySecureStore())
        let reporter = TelemetryReporter(client: telemetry, preferences: prefs, identity: identity, defaults: defaults)
        let pending = Task { await reporter.providersDetected([.codex, .claudeCode]) }
        await telemetry.gate.waitUntilStarted()
        prefs.isSharingEnabled = false
        await reporter.sharingDidChange(detectedProviders: [])
        #expect(defaults.object(forKey: "telemetry.reportedProviders") == nil)
        await telemetry.gate.resume()
        await pending.value
        #expect(defaults.stringArray(forKey: "telemetry.reportedProviders") == nil)
        #expect(await telemetry.count == 1)
    }
    @Test @MainActor func replaceCredentialWhileResetIsScheduled() async throws {
        let id = "audit-reset-\(UUID())"
        let defaults = UserDefaults(suiteName: id)!
        defer { defaults.removePersistentDomain(forName: id) }
        let recording = CaptureDelivery()
        let notifier = LimitNotifier(defaults: defaults, delivery: recording, now: { TestDates.noon })
        notifier.setEnabled(true)
        let first = Fixtures.snapshot(.cursor, fiveHour: 99, weekly: 22, at: noon)
        let store = UsageStore(
            providers: [], enabledProviders: [.cursor], states: [.init(provider: .cursor, snapshot: first)])
        func update() {
            notifier.update(
                snapshots: store.snapshots, enabledProviders: store.enabledProviders, style: .remaining,
                activeSources: Set(store.states.map(\.id)))
        }
        update()
        try #require(recording.pending.count == 1)
        store.connectionDidChange(provider: .cursor, account: nil)
        notifier.forget(SourceKey(provider: .cursor))
        update()
        #expect(store.snapshots.isEmpty)
        #expect(recording.pending.isEmpty)
    }
    @MainActor @Test func overlappingDisjointAccounts() async throws {
        let a = PausedCodex()
        let b = StubProvider(.claudeCode, .success(Fixtures.snapshot(.claudeCode, at: noon)))
        let store = UsageStore(providers: [a, b], enabledProviders: [.codex, .claudeCode])
        let first = Task { await store.refresh(only: [.codex], trigger: .manual) }
        await a.gate.waitUntilStarted()
        try #require(store.isRefreshing)
        let second = Task { await store.refresh(sources: [SourceKey(provider: .claudeCode)]) }
        await a.gate.resume()
        await second.value
        await first.value
        #expect(await a.fetchCount == 1)
        #expect(await b.fetchCount == 1)
    }
}
private actor PendingTelemetry: TelemetryClient {
    let gate = TestPause()
    private(set) var count = 0
    func send(_ event: TelemetryEvent) async {
        count += 1
        if count == 1 { await gate.pause() }
    }
}
@MainActor private final class CaptureDelivery: LimitNoticeDelivering {
    var pending = Set<String>()
    func deliver(identifier: String, title: String, body: String, at date: Date?) {
        if date != nil { pending.insert(identifier) }
    }
    func cancel(identifiers: [String]) { pending.subtract(identifiers) }
    func cancelAll() { pending.removeAll() }
}

actor TestPause {
    private var started = false
    private var released = false
    private var startWaiter: CheckedContinuation<Void, Never>?
    private var releaseWaiter: CheckedContinuation<Void, Never>?

    func pause() async {
        started = true
        startWaiter?.resume()
        startWaiter = nil
        if !released { await withCheckedContinuation { releaseWaiter = $0 } }
    }
    func waitUntilStarted() async {
        if !started { await withCheckedContinuation { startWaiter = $0 } }
    }
    func resume() {
        released = true
        releaseWaiter?.resume()
        releaseWaiter = nil
    }
}

private struct PausedTransport: HTTPTransport {
    let gate = TestPause()
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        await gate.pause()
        return (
            Data(ClaudeUsageFixture.full.utf8),
            HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
        )
    }
}

private actor PausedCodex: UsageProvider {
    let id = ProviderID.codex
    let gate = TestPause()
    private(set) var fetchCount = 0
    func fetchSnapshot(trigger: RefreshTrigger) async throws -> ProviderSnapshot {
        fetchCount += 1
        await gate.pause()
        return Fixtures.snapshot(.codex, at: TestDates.noon)
    }
}
