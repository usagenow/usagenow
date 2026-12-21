import Foundation
import Testing
@testable import UsageNow

private struct NoKeys: APIKeyStoring {
    func key(for provider: ProviderID, account: String?) throws -> String? { nil }
    func setKey(_ key: String, for provider: ProviderID, account: String?) throws {}
    func removeKey(for provider: ProviderID, account: String?) throws {}
}

/// Added Claude Code accounts through the app: off until allowed, and
/// stopped for good once removed.
@MainActor
struct ClaudeAccountLimitsTests {
    /// An app with one added account whose sign-in and transport are stubs.
    @MainActor private final class Harness {
        let suite = "ClaudeAccountLimitsTests." + UUID().uuidString
        let defaults: UserDefaults
        let folder: TemporaryDirectory
        let account: ProviderAccount
        let credentials = StubCredentials(token: "work-token")
        let transport = StubTransport(status: 200, body: ClaudeUsageFixture.full)
        let stored = MemoryQuotaStore()
        let app: AppState

        /// - Parameter whileDiscovering: Runs during local discovery, before any sign-in is read.
        init(allowed: Bool, whileDiscovering: @escaping @Sendable () -> Void = {}) throws {
            defaults = UserDefaults(suiteName: suite)!
            folder = try TemporaryDirectory()
            try folder.write(".claude.json", text: ClaudeProfileFixture.pro)
            let path = folder.url.path
            account = ProviderAccount(id: "work", provider: .claudeCode, name: "Work", folder: path)
            // As saved by a version that only knew the setting for the default sign-in.
            defaults.set(true, forKey: "experimental.fetchClaudeUsageLimits")
            defaults.set(try JSONEncoder().encode([account]), forKey: "providerAccounts")
            if allowed { defaults.set([account.id], forKey: "experimental.claudeLimitsAccounts") }

            let limits = ClaudeAccountLimits { [credentials, transport, stored] _ in
                ClaudeUsageLimitsClient(credentials: credentials, transport: transport, lastKnownLimits: stored.store)
            }
            app = AppState(
                providers: [], defaults: defaults, claudeAccountLimits: limits,
                widgetSnapshots: WidgetSnapshotWriter(store: nil), apiKeys: NoKeys(),
                accountProvider: { account in
                    let control = limits.control(for: account)
                    return ClaudeCodeProvider(
                        account: account,
                        discover: {
                            whileDiscovering()
                            return .discover(environment: ["CLAUDE_CONFIG_DIR": path])
                        },
                        limitsClient: control.client, limitsEnabled: control.isEnabled
                    )
                }
            )
            app.updateClaudeAccountLimits()
        }

        var windows: [UsageWindow] { app.store.states.first { $0.account?.id == "work" }?.snapshot?.windows ?? [] }

        deinit { UserDefaults.standard.removePersistentDomain(forName: suite) }
    }

    @Test func accountConfiguredBeforeTheUpgradeStaysLocalOnly() async throws {
        let harness = try Harness(allowed: false)
        await harness.app.store.refresh(trigger: .manual)
        #expect(harness.app.preferences.fetchClaudeUsageLimits)
        #expect(harness.windows.isEmpty)
        #expect(await harness.credentials.reads == 0)
        #expect(await harness.transport.requests.isEmpty)
    }

    @Test func allowedAccountIsFetchedUntilItIsTurnedOff() async throws {
        let harness = try Harness(allowed: true)
        await harness.app.store.refresh(trigger: .manual)
        #expect(harness.windows.count == 3)
        #expect(await harness.transport.requests.count == 1)

        harness.app.preferences.claudeLimitsAccounts = []
        harness.app.applyClaudeLimitsAccounts()
        #expect(harness.windows.isEmpty)
        await harness.app.store.refresh(trigger: .manual)
        #expect(harness.windows.isEmpty)
        #expect(await harness.transport.requests.count == 1)
    }

    @Test func turningTheFeatureOffStopsAllowedAccounts() async throws {
        let harness = try Harness(allowed: true)
        harness.app.preferences.fetchClaudeUsageLimits = false
        harness.app.updateClaudeAccountLimits()
        await harness.app.store.refresh(trigger: .manual)
        #expect(await harness.credentials.reads == 0)
        // The choice itself is kept for when the feature comes back on.
        #expect(harness.app.preferences.claudeLimitsAccounts == ["work"])
    }

    /// A refresh paused in local discovery while its account is removed must
    /// not read the sign-in, send a request, or save limits when it resumes.
    @Test func removingAnAccountStopsAPendingRefresh() async throws {
        let (started, startedContinuation) = AsyncStream.makeStream(of: Void.self)
        let resume = DispatchSemaphore(value: 0)
        let harness = try Harness(allowed: true) {
            startedContinuation.yield()
            _ = resume.wait(timeout: .now() + 10)
        }
        let refresh = Task { await harness.app.store.refresh(trigger: .manual) }
        for await _ in started { break }
        try await harness.app.removeAccount(harness.account)
        resume.signal()
        await refresh.value

        #expect(await harness.credentials.reads == 0)
        #expect(await harness.transport.requests.isEmpty)
        #expect(harness.stored.stored == nil)
        #expect(harness.app.preferences.claudeLimitsAccounts.isEmpty)
    }

    @Test func removingAnAccountDropsAResponseAlreadyOnItsWay() async throws {
        let transport = StubTransport(status: 200, body: ClaudeUsageFixture.full, delay: .milliseconds(200))
        let stored = MemoryQuotaStore()
        let limits = ClaudeAccountLimits { _ in
            ClaudeUsageLimitsClient(credentials: StubCredentials(token: "work-token"), transport: transport, lastKnownLimits: stored.store)
        }
        let control = limits.control(for: ProviderAccount(id: "work", provider: .claudeCode, name: "Work", folder: "/tmp/work"))
        _ = limits.allow(["work"])
        let request = Task { await control.client.windows(trigger: .manual, ifEnabled: control.isEnabled, now: { .now }) }
        while await transport.requests.isEmpty { await Task.yield() }
        await limits.remove("work")

        #expect(await request.value == nil)
        #expect(stored.stored == nil)
        #expect(await control.client.windows(trigger: .manual, ifEnabled: control.isEnabled, now: { .now }) == nil)
        #expect(await transport.requests.count == 1)
    }

    @Test func renamingAnAccountKeepsItsSource() {
        let limits = ClaudeAccountLimits { _ in ClaudeUsageLimitsClient(credentials: StubCredentials(token: nil)) }
        var account = ProviderAccount(id: "work", provider: .claudeCode, name: "Work", folder: "/tmp/work")
        let before = limits.control(for: account)
        account.name = "Office"
        #expect(limits.control(for: account).client === before.client)
    }
}
