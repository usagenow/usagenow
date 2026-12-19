import Foundation

/// What a provider's official balance or usage endpoint says.
struct APIKeyReading: Sendable, Equatable {
    var balance: AccountBalance?
    var windows: [UsageWindow] = []
    var planName: String? = nil
    var quotaUnavailableReason: QuotaUnavailableReason? = nil
    var totals: [UsageTotal] = []
    var reportedCosts: ReportedCosts?
}

/// A provider read through its official API with the person's own key.
///
/// Without a key the provider stays out of sight, like a tool that isn't
/// installed. A rejected key shows as signed out, with the fix in Settings.
/// Any other failure is left to the store, which keeps the last reading and
/// says the refresh failed.
struct APIKeyProvider: UsageProvider {
    let id: ProviderID
    var account: ProviderAccount?
    private let keys: any APIKeyStoring
    private let client: APIKeyClient
    private let read: @Sendable (APIKeyClient, String) async throws -> APIKeyReading
    private let now: @Sendable () -> Date

    init(
        id: ProviderID,
        account: ProviderAccount? = nil,
        keys: any APIKeyStoring,
        transport: (any HTTPTransport)? = nil,
        now: @escaping @Sendable () -> Date = { .now },
        read: @escaping @Sendable (APIKeyClient, String) async throws -> APIKeyReading
    ) {
        let connection = ProviderCatalog.definition(for: id).apiKey
            // Only catalog providers with a connection reach here; this keeps it total.
            ?? APIKeyConnection(host: "invalid.invalid", keysPage: URL(string: "https://usagenow.com")!)
        self.id = id
        self.account = account
        self.keys = keys
        self.client = transport.map { APIKeyClient(connection: connection, transport: $0) } ?? APIKeyClient(connection: connection)
        self.read = read
        self.now = now
    }

    func fetchSnapshot(trigger: RefreshTrigger) async throws -> ProviderSnapshot {
        let date = now()
        guard let key = try keys.key(for: id, account: account?.id), !key.isEmpty else {
            return .notInstalled(id, at: date)
        }
        do {
            let reading = try await read(client, key)
            return ProviderSnapshot(provider: id, status: .available, planName: reading.planName,
                                    windows: reading.windows.asOf(date), quotaUnavailableReason: reading.quotaUnavailableReason,
                                    balance: reading.balance, totals: reading.totals, updatedAt: date,
                                    reportedCosts: reading.reportedCosts)
        } catch APIKeyClient.Failure.rejectedKey {
            return .notAuthenticated(id, at: date)
        } catch APIKeyClient.Failure.permissionDenied {
            return ProviderSnapshot(provider: id, status: .available, quotaUnavailableReason: .permissionDenied, updatedAt: date)
        }
    }

    /// The same provider, reading an added account with that account's key.
    func reading(_ account: ProviderAccount) -> APIKeyProvider {
        var copy = self
        copy.account = account
        return copy
    }

    /// The same request and parser used for refresh, without reading or
    /// writing Keychain. A response must parse before a connection is saved.
    func verifyCredential(_ credential: String) async throws -> String {
        let normalized = try client.connection.normalizedCredential(credential)
        try Task.checkCancellation()
        _ = try ConnectedUsage.requireReading(await read(client, normalized))
        try Task.checkCancellation()
        return normalized
    }

    /// One factory for runtime accounts and pre-save connection checks.
    static func connected(_ id: ProviderID, keys: any APIKeyStoring,
                          transport: (any HTTPTransport)? = nil) -> APIKeyProvider? {
        switch id {
        case .deepseek: .deepSeek(keys: keys, transport: transport)
        case .kimi: .kimi(keys: keys, transport: transport)
        case .openrouter: .openRouter(keys: keys, transport: transport)
        case .ollama: .ollama(keys: keys, transport: transport)
        case .cursor: .cursor(keys: keys, transport: transport)
        case .copilot: .copilot(keys: keys, transport: transport)
        case .perplexity: .perplexity(keys: keys, transport: transport)
        case .elevenlabs: .elevenLabs(keys: keys, transport: transport)
        case .zai: .zai(keys: keys, transport: transport)
        case .minimax: .miniMax(keys: keys, transport: transport)
        case .v0: .v0(keys: keys, transport: transport)
        case .openAIAPI, .anthropicAPI: .organizationCosts(id, keys: keys, transport: transport)
        default: nil
        }
    }

    // MARK: Providers

    static func deepSeek(keys: any APIKeyStoring, transport: (any HTTPTransport)? = nil) -> APIKeyProvider {
        APIKeyProvider(id: .deepseek, keys: keys, transport: transport) { client, key in
            try DeepSeekBalance.parse(try await client.get("/user/balance", key: key))
        }
    }

    static func kimi(keys: any APIKeyStoring, transport: (any HTTPTransport)? = nil) -> APIKeyProvider {
        APIKeyProvider(id: .kimi, keys: keys, transport: transport) { client, key in
            try KimiBalance.parse(try await client.get("/v1/users/me/balance", key: key))
        }
    }

    static func openRouter(keys: any APIKeyStoring, transport: (any HTTPTransport)? = nil) -> APIKeyProvider {
        APIKeyProvider(id: .openrouter, keys: keys, transport: transport) { client, key in
            try OpenRouterKey.parse(try await client.get("/api/v1/key", key: key))
        }
    }

    /// Experimental: Ollama doesn't document this endpoint.
    static func ollama(keys: any APIKeyStoring, transport: (any HTTPTransport)? = nil) -> APIKeyProvider {
        APIKeyProvider(id: .ollama, keys: keys, transport: transport) { client, key in
            try OllamaCloudUsage.parse(try await client.get("/api/usage", key: key))
        }
    }
}

/// Exact decimals from JSON numbers or strings, without binary rounding noise.
enum APIAmount {
    static func decimal(_ value: Double?) -> Decimal? {
        guard let value, value.isFinite else { return nil }
        return Decimal(string: String(value))
    }

    static func decimal(_ value: String?) -> Decimal? {
        value.flatMap { Decimal(string: $0.trimmingCharacters(in: .whitespaces)) }
    }
}

/// `GET https://api.deepseek.com/user/balance`
///
/// `{"is_available": true, "balance_infos": [{"currency": "CNY",
/// "total_balance": "110.00", "granted_balance": "10.00",
/// "topped_up_balance": "100.00"}]}` — amounts are strings.
enum DeepSeekBalance {
    static func parse(_ data: Data) throws -> APIKeyReading {
        guard let response = try? JSONDecoder().decode(Response.self, from: data) else {
            throw APIKeyClient.Failure.unreadableResponse
        }
        let infos = response.balance_infos ?? []
        // One account can hold both; dollars first, since prices are published in them.
        guard let info = infos.first(where: { $0.currency == "USD" }) ?? infos.first,
              let currency = info.currency,
              let total = APIAmount.decimal(info.total_balance)
        else { throw APIKeyClient.Failure.unreadableResponse }

        return APIKeyReading(balance: AccountBalance(
            currency: currency,
            remaining: total,
            canMakeRequests: response.is_available ?? (total > 0)
        ))
    }

    private struct Response: Decodable {
        struct Info: Decodable {
            var currency: String?
            var total_balance: String?
        }

        var is_available: Bool?
        var balance_infos: [Info]?
    }
}

/// `GET https://api.moonshot.ai/v1/users/me/balance`
///
/// `{"code": 0, "data": {"available_balance": 49.58, "voucher_balance": 46.58,
/// "cash_balance": 3.00}, "status": true}` — keys from platform.moonshot.ai
/// are billed in US dollars.
enum KimiBalance {
    static func parse(_ data: Data) throws -> APIKeyReading {
        guard let response = try? JSONDecoder().decode(Response.self, from: data),
              response.status != false,
              let available = APIAmount.decimal(response.data?.available_balance)
        else { throw APIKeyClient.Failure.unreadableResponse }

        return APIKeyReading(balance: AccountBalance(
            currency: "USD",
            remaining: available,
            // Kimi refuses requests once the available balance reaches zero.
            canMakeRequests: available > 0
        ))
    }

    private struct Response: Decodable {
        struct Balance: Decodable {
            var available_balance: Double?
        }

        var status: Bool?
        var data: Balance?
    }
}

/// `GET https://openrouter.ai/api/v1/key`
///
/// Spending in OpenRouter credits, which are US dollars, for today, this
/// week, and this month, plus the key's own limit when one is set.
enum OpenRouterKey {
    static func parse(_ data: Data) throws -> APIKeyReading {
        guard let key = try? JSONDecoder().decode(Response.self, from: data).data else {
            throw APIKeyClient.Failure.unreadableResponse
        }

        var windows: [UsageWindow] = []
        let remaining = APIAmount.decimal(key.limit_remaining)
        if let limit = key.limit, limit > 0, let left = key.limit_remaining,
           let kind = windowKind(key.limit_reset) {
            windows.append(UsageWindow(kind: kind, usage: UsagePercentage(used: limit - left, limit: limit)))
        }

        return APIKeyReading(
            balance: AccountBalance(
                currency: "USD",
                remaining: remaining,
                spentToday: APIAmount.decimal(key.usage_daily),
                spentThisMonth: APIAmount.decimal(key.usage_monthly),
                canMakeRequests: remaining.map { $0 > 0 } ?? true,
                spendingTimeZoneID: "UTC"
            ),
            windows: windows
        )
    }

    /// A limit without a reset is a lifetime cap, which isn't a window; its
    /// remainder still shows as the balance.
    static func windowKind(_ reset: String?) -> UsageWindowKind? {
        switch reset?.lowercased() {
        case "daily": .custom(minutes: 24 * 60)
        case "weekly": .weekly
        case "monthly": .monthly
        default: nil
        }
    }

    private struct Response: Decodable {
        struct Key: Decodable {
            var limit: Double?
            var limit_remaining: Double?
            var limit_reset: String?
            var usage_daily: Double?
            var usage_monthly: Double?
        }

        var data: Key?
    }
}

/// `GET ollama.com/api/usage` — Ollama Cloud's session and weekly limits for
/// the account a Cloud API key belongs to.
///
/// EXPERIMENTAL: the endpoint isn't documented. Each limit is a used
/// fraction from 0 to 1; no reset time is given, so none is shown. Plans
/// started after August 2026 may have no session window, and then only the
/// weekly one appears.
///
/// Only the two fractions are read. The per-model request counts and the
/// activity summary beside them aren't decoded — their shape has changed
/// before. An answer that no longer carries the limits shows them as
/// unavailable instead of guessing.
enum OllamaCloudUsage {
    private struct Body: Decodable {
        struct Limit: Decodable {
            var usage: Double?

            /// A value that isn't a number reads as unknown, not as a failure
            /// of the whole answer.
            init(from decoder: any Decoder) throws {
                let container = try decoder.container(keyedBy: CodingKeys.self)
                usage = try? container.decode(Double.self, forKey: .usage)
            }

            private enum CodingKeys: String, CodingKey {
                case usage
            }
        }

        struct Limits: Decodable {
            var session: Limit?
            var weekly: Limit?
        }

        var limits: Limits?
    }

    static func parse(_ data: Data) throws -> APIKeyReading {
        guard let body = try? JSONDecoder().decode(Body.self, from: data) else {
            throw APIKeyClient.Failure.unreadableResponse
        }
        let windows: [UsageWindow] = [
            (UsageWindowKind.fiveHour, body.limits?.session?.usage),
            (UsageWindowKind.weekly, body.limits?.weekly?.usage),
        ].compactMap { kind, fraction in
            guard let usage = fraction.flatMap(UsagePercentage.init(fraction:)) else { return nil }
            return UsageWindow(kind: kind, usage: usage, resetsAt: nil)
        }
        return APIKeyReading(windows: windows)
    }
}
