import Foundation
import Synchronization
import Testing
@testable import UsageNow

@MainActor
struct ConnectionSafetyTests {
    @Test func failedDeletionKeepsTheAccountUntilAnExplicitRetry() async throws {
        let suite = "Cleanup.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let preferences = ProviderPreferences(defaults: defaults)
        let work = ProviderAccount(provider: .deepseek, name: "Work")
        preferences.addAccount(work)
        let source = SourceKey(provider: .deepseek, account: work.id)
        let keys = RecordingKeys()
        let connections = ProviderConnections(keys: keys, defaults: defaults, enabled: [.deepseek, .codex])
        #expect(connections.newlyDisabled(in: [.deepseek]).isEmpty)
        #expect(connections.newlyDisabled(in: []).contains(.deepseek))
        #expect(connections.newlyDisabled(in: []).isEmpty)
        await connections.removeDisabled(.deepseek, preferences: preferences)
        #expect(preferences.accounts == [work])
        #expect(connections.pending == [.deepseek])
        #expect(keys.removals == [SourceKey(provider: .deepseek), source])
        let relaunched = ProviderConnections(keys: keys, defaults: defaults, enabled: [])
        #expect(relaunched.pending == [.deepseek])
        keys.allowRemoval()
        await relaunched.removeDisabled(.deepseek, preferences: preferences)
        #expect(relaunched.pending.isEmpty)
        #expect(preferences.accounts.isEmpty)
        #expect(keys.removals.allSatisfy { $0.provider == .deepseek })
    }

    @Test func checkingStatusUsesOnlyMetadata() async {
        let keys = RecordingKeys()
        let suite = "Metadata.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let source = SourceKey(provider: .deepseek)
        let connections = ProviderConnections(keys: keys, defaults: defaults, enabled: [.deepseek])
        await connections.refresh([source])
        #expect(connections.saved == [source])
        #expect(keys.secretReads == 0)
        #if DEBUG
        #expect(KeychainAPIKeyStore.service == "com.usagenow.UsageNow.Debug.api-keys")
        #else
        #expect(KeychainAPIKeyStore.service == "com.usagenow.UsageNow.api-keys")
        #endif
    }

    @Test func processDiscoveryRequestsOnlyMatchingArguments() {
        let metadata = """
            501 12 language_server
            501 13 language_server
            502 14 language_server
            501 15 editor
            501 16 language_server
            """
        var requested: [Int32] = []
        let output = AntigravityProcessScan.candidateCommands(metadata: metadata, uid: 501, executable: { pid in
            switch pid {
            case 12: "/Applications/Antigravity IDE.app/Contents/Resources/bin/language_server_macos_arm"
            case 13: "/Applications/Windsurf.app/Contents/Resources/bin/language_server"
            case 16: nil
            default: "/Applications/Antigravity.app/Contents/language_server"
            }
        }, arguments: { pid in
            requested.append(pid)
            return "\(pid) /Applications/Antigravity IDE.app/Contents/language_server --ide_name=antigravity"
        })
        #expect(requested == [12])
        #expect(AntigravityProcessScan.candidates(psOutput: output).map(\.pid) == [12])
    }

    @Test func redirectsAreRejectedBeforeAnotherRequest() async throws {
        let session = URLSessionTransport.ephemeral(timeout: 1).session
        defer { session.invalidateAndCancel() }
        let delegate = try #require(session.delegate as? RedirectRefusal)
        let url = URL(string: "https://provider.example.invalid/usage")!
        let redirect = URL(string: "https://other.example.invalid/redirect")!
        let task = session.dataTask(with: url)
        defer { task.cancel() }
        let response = HTTPURLResponse(url: url, statusCode: 302, httpVersion: nil,
                                       headerFields: ["Location": redirect.absoluteString])!
        let next = await delegate.urlSession(session, task: task, willPerformHTTPRedirection: response,
                                             newRequest: URLRequest(url: redirect))
        #expect(next == nil)
    }

    @Test func oldResponseCannotClearAnInFlightReplacement() async {
        let cache = QuotaCache<Int>(minimumInterval: 0)
        let gate = TestPause()
        let first = Task {
            await cache.value(trigger: .manual, now: { TestDates.noon }) {
                await gate.pause()
                return .value(1)
            }
        }
        await gate.waitUntilStarted()
        await cache.clear()
        let second = await cache.value(trigger: .manual, now: { TestDates.noon }) { .value(2) }
        #expect(second?.value == 2)
        await gate.resume()
        #expect(await first.value == nil)
        let retained = await cache.value(trigger: .manual, now: { TestDates.noon }) { .unavailable }
        #expect(retained?.value == 2)
    }
}

private final class RecordingKeys: APIKeyStoring {
    enum Failure: Error { case locked }
    private let allow = Mutex(false)
    private let deleted = Mutex<[SourceKey]>([])
    private let reads = Mutex(0)
    var secretReads: Int { reads.withLock { $0 } }
    var removals: [SourceKey] { deleted.withLock { $0 } }
    func allowRemoval() { allow.withLock { $0 = true } }
    func containsKey(for provider: ProviderID, account: String?) throws -> Bool { true }
    func key(for provider: ProviderID, account: String?) throws -> String? {
        reads.withLock { $0 += 1 }
        return nil
    }
    func setKey(_ key: String, for provider: ProviderID, account: String?) throws {}
    func removeKey(for provider: ProviderID, account: String?) throws {
        deleted.withLock { $0.append(SourceKey(provider: provider, account: account)) }
        if account != nil && !allow.withLock({ $0 }) { throw Failure.locked }
    }
}
