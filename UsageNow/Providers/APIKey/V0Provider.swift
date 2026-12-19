import Foundation

extension APIKeyProvider {
    static func v0(keys: any APIKeyStoring, transport: (any HTTPTransport)? = nil) -> APIKeyProvider {
        APIKeyProvider(id: .v0, keys: keys, transport: transport) { client, key in
            try V0Billing.parse(await client.get("/v1/user/billing", key: key))
        }
    }
}

/// v0 Platform API, UserGetBillingResponse. Only compare like units within
/// the included pool. Purchased on-demand credits have a separate lifetime.
enum V0Billing {
    private struct Billing: Decodable {
        struct Values: Decodable {
            struct Balance: Decodable { let remaining, total: Double }
            struct Cycle: Decodable { let start, end: Double }
            let balance: Balance?
            let billingCycle: Cycle?
            let plan: String?
            let remaining, limit, reset: Double?
        }
        let billingType: String?
        let data: Values
    }

    static func parse(_ data: Data) throws -> APIKeyReading {
        let billing = try ConnectedUsage.decode(Billing.self, from: data)
        let values = billing.data
        let remaining, total: Double
        var reset: Date?
        var kind = UsageWindowKind.allowance
        switch billing.billingType {
        case "token":
            guard let balance = values.balance else { throw APIKeyClient.Failure.unreadableResponse }
            remaining = balance.remaining
            total = balance.total
            if let cycle = values.billingCycle {
                guard let start = timestamp(cycle.start), let end = timestamp(cycle.end), end > start else {
                    throw APIKeyClient.Failure.unreadableResponse
                }
                reset = end
                if (27...32).contains(end.timeIntervalSince(start) / 86_400) { kind = .monthly }
            }
        case "legacy", nil:
            // The legacy response can omit its discriminator. Accept it only
            // when it is unambiguously a remaining/limit pair.
            guard values.balance == nil, values.billingCycle == nil, let left = values.remaining, let limit = values.limit else { throw APIKeyClient.Failure.unreadableResponse }
            remaining = left
            total = limit
            reset = values.reset.flatMap(timestamp)
        default: throw APIKeyClient.Failure.unreadableResponse
        }
        guard remaining >= 0, remaining <= total, let usage = UsagePercentage(used: total - remaining, limit: total)
        else { throw APIKeyClient.Failure.unreadableResponse }
        return APIKeyReading(balance: nil, windows: [UsageWindow(kind: kind, usage: usage, resetsAt: reset)],
                             planName: values.plan)
    }

    private static func timestamp(_ value: Double) -> Date? {
        let seconds = value >= 1_000_000_000_000 ? value / 1000 : value
        return seconds >= 1_000_000_000 ? ConnectedUsage.unix(seconds) : nil
    }
}
