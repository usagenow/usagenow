import Foundation
import Observation

/// Serializes settings operations away from the main thread. No secret is
/// returned to the view, even for a connected account.
private actor ConnectionStorage {
    private let keys: any APIKeyStoring
    init(_ keys: any APIKeyStoring) { self.keys = keys }

    func contains(_ source: SourceKey) throws -> Bool {
        try keys.containsKey(for: source.provider, account: source.account)
    }

    func save(_ value: String?, for source: SourceKey) throws {
        try Task.checkCancellation()
        if let value {
            try keys.setKey(value, for: source.provider, account: source.account)
        } else {
            try keys.removeKey(for: source.provider, account: source.account)
        }
    }
}

@Observable @MainActor
final class ProviderConnections {
    private let storage: ConnectionStorage
    private let defaults: UserDefaults
    private static let pendingKey = "provider.pendingKeyRemoval"
    private var revision = 0
    private var enabled: Set<ProviderID>
    private(set) var saved = Set<SourceKey>()
    private(set) var unreadable = Set<SourceKey>()
    private(set) var pending: Set<ProviderID> {
        didSet { defaults.set(pending.map(\.rawValue).sorted(), forKey: Self.pendingKey) }
    }
    private(set) var removing = Set<ProviderID>()

    init(keys: any APIKeyStoring, defaults: UserDefaults, enabled: Set<ProviderID>) {
        storage = ConnectionStorage(keys)
        self.defaults = defaults
        self.enabled = enabled
        pending = Set((defaults.stringArray(forKey: Self.pendingKey) ?? []).compactMap(ProviderID.init(rawValue:)))
            .subtracting(enabled)
    }

    func refresh(_ sources: Set<SourceKey>) async {
        for source in sources {
            guard !Task.isCancelled else { return }
            let before = revision
            do {
                let value = try await storage.contains(source)
                guard !Task.isCancelled, revision == before else { continue }
                if value { saved.insert(source) } else { saved.remove(source) }
                unreadable.remove(source)
            } catch {
                if revision == before { unreadable.insert(source) }
            }
        }
    }

    func save(_ value: String?, for source: SourceKey) async throws {
        guard !pending.contains(source.provider) else { throw CancellationError() }
        try await storage.save(value, for: source)
        revision &+= 1
        unreadable.remove(source)
        if value == nil { saved.remove(source) } else { saved.insert(source) }
    }

    /// Remember failed cleanup across relaunches without storing any credentials.
    func newlyDisabled(in selection: Set<ProviderID>) -> Set<ProviderID> {
        let disabled = enabled.subtracting(selection).filter { ProviderCatalog.definition(for: $0).apiKey != nil }
        enabled = selection
        pending.formUnion(disabled)
        return disabled
    }

    func removeDisabled(_ provider: ProviderID, preferences: ProviderPreferences) async {
        guard pending.contains(provider), !preferences.isEnabled(provider),
              ProviderCatalog.definition(for: provider).apiKey != nil, removing.insert(provider).inserted else { return }
        defer { removing.remove(provider) }
        let accounts = preferences.accounts(for: provider)
        let sources = [SourceKey(provider: provider)] + accounts.map { SourceKey(provider: provider, account: $0.id) }
        for source in sources {
            guard !preferences.isEnabled(provider) else { return }
            do {
                try await storage.save(nil, for: source)
                revision &+= 1
                saved.remove(source)
                unreadable.remove(source)
            } catch {
                // Keep account IDs and a retry action until deletion succeeds.
                return
            }
        }
        preferences.removeAccounts(of: provider)
        pending.remove(provider)
    }
}
