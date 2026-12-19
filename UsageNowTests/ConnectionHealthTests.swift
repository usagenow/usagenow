import Foundation
import Testing
@testable import UsageNow

@MainActor
struct ConnectionHealthTests {
    private let now = TestDates.noon

    @Test func healthDistinguishesFailuresAndDoesNotShowServerDetails() {
        var state = ProviderState(provider: .v0)
        #expect(ConnectionHealth(state, at: now) == .waiting)
        state.isRefreshing = true
        #expect(ConnectionHealth(state, at: now) == .checking)
        state.isRefreshing = false
        state.snapshot = .notInstalled(.v0, at: now)
        #expect(ConnectionHealth(state, at: now) == .disconnected)
        state.snapshot = .notAuthenticated(.v0, at: now)
        #expect(ConnectionHealth(state, at: now) == .authentication)
        state.snapshot = Fixtures.snapshot(.v0, at: now)
        #expect(ConnectionHealth(state, at: now) == .current)
        #expect(ConnectionHealth(state, at: now.addingTimeInterval(601)) == .stale)
        state.snapshot?.quotaUnavailableReason = .permissionDenied
        #expect(ConnectionHealth(state, at: now) == .authentication)
        state.failure = RefreshFailure(message: "private payload", date: now, retryAt: now.addingTimeInterval(30))
        #expect(ConnectionHealth(state, at: now) == .limited)
        let failed = ConnectionHealth(state, at: now.addingTimeInterval(31))
        #expect(failed == .failed)
        #expect(!String(localized: failed.message(for: state)).contains("private payload"))
    }

    @Test func retryTouchesOnlyChosenAccountAndKeepsLastSuccessfulSync() async throws {
        let date = now
        let snapshot = Fixtures.snapshot(.codex, at: date)
        let first = StubProvider(.codex, .success(snapshot))
        let added = ProviderAccount(provider: .codex, name: "Example")
        let second = StubProvider(.codex, .success(snapshot), account: added)
        let store = UsageStore(providers: [first, second], now: { date })
        let id = SourceKey(provider: .codex, account: added.id)
        await store.refresh(sources: [id], trigger: .manual)
        #expect(await first.fetchCount == 0)
        #expect(await second.fetchCount == 1)
        #expect(await second.lastTrigger == .manual)
        await second.setResult(.success(.notAuthenticated(.codex, at: date.addingTimeInterval(60))))
        await store.refresh(sources: [id], trigger: .manual)
        #expect(store.states.first { $0.id == id }?.lastSuccessfulAt == date)
        #expect(store.quotaHistory.series(for: id, period: .week, at: date).isEmpty)
        store.connectionDidChange(provider: .codex, account: added.id)
        #expect(store.states.first { $0.id == id }?.lastSuccessfulAt == nil)
    }

    @Test func compactModeStartsOffPersistsAndHidesSpendingInPrivacyMode() throws {
        let suite = "Compact.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let preferences = AppPreferences(defaults: defaults)
        #expect(!preferences.compactMode)
        preferences.compactMode = true
        #expect(AppPreferences(defaults: defaults).compactMode)
        let snapshot = ProviderSnapshot(provider: .deepseek, status: .available,
            balance: AccountBalance(currency: "USD", remaining: 25), updatedAt: now)
        let state = ProviderState(provider: .deepseek, snapshot: snapshot)
        #expect(CompactProviderRow(state: state, now: now).metric != nil)
        let masked = state.presented(privacyMode: true, among: [state])
        #expect(CompactProviderRow(state: masked, now: now).metric == nil)
    }
}
