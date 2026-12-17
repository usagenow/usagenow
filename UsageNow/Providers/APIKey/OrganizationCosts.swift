import Foundation

/// Amounts reported by the organization, in USD and UTC. No project, user
/// or API key identifiers are requested or retained.
struct ReportedCosts: Equatable, Sendable {
    let days: [Date: Decimal]
    let today: Date

    static var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }

    /// Reports can include adjustments or fractional cents. Never fold a
    /// negative adjustment into the formatter for prepaid balances.
    static func formattedUSD(_ amount: Decimal, locale: Locale = AppLocale.current) -> String {
        amount.formatted(.currency(code: "USD").precision(.fractionLength(2...8)).locale(locale))
    }

    var balance: AccountBalance {
        let month = Self.utc.dateInterval(of: .month, for: today)!.start
        let inMonth = days.filter { $0.key >= month && $0.key <= today }
        return AccountBalance(currency: "USD", remaining: nil, spentToday: days[today],
                              spentThisMonth: inMonth.isEmpty ? nil : inMonth.values.reduce(0, +),
                              spendingTimeZoneID: "UTC")
    }

    func total(period: OverviewPeriod, at date: Date? = nil) -> Decimal? {
        let end = date.map { Self.utc.startOfDay(for: $0) } ?? today
        let start = end.addingTimeInterval(-Double(period.rawValue - 1) * 86_400)
        let rows = days.filter { $0.key >= start && $0.key <= end }
        return rows.isEmpty ? nil : rows.values.reduce(0, +)
    }
}

extension APIKeyProvider {
    static func organizationCosts(_ provider: ProviderID, keys: any APIKeyStoring,
                                  transport: (any HTTPTransport)? = nil,
                                  now: @escaping @Sendable () -> Date = { .now }) -> Self {
        Self(id: provider, keys: keys, transport: transport, now: now) { client, key in
            let costs = try await OrganizationCostReport.fetch(provider, client: client, key: key, now: now())
            return APIKeyReading(balance: costs.balance, reportedCosts: costs)
        }
    }
}

private enum OrganizationCostReport {
    private struct Page<Row: Decodable>: Decodable {
        let data: [Row]
        let has_more: Bool
        let next_page: String?
    }

    private struct OpenAIBucket: Decodable {
        struct Result: Decodable {
            struct Amount: Decodable { let value: Decimal; let currency: String }
            let amount: Amount
        }
        let start_time: Int
        let results: [Result]
    }

    private struct AnthropicRow: Decodable {
        struct Amount: Decodable { let amount: String; let currency: String }
        let starting_at: String
        let cost: Amount
    }

    private static let malformed = APIKeyClient.Failure.unreadableResponse

    static func fetch(_ provider: ProviderID, client: APIKeyClient, key: String, now: Date) async throws -> ReportedCosts {
        let today = ReportedCosts.utc.startOfDay(for: now)
        let start = today.addingTimeInterval(-30 * 86_400)
        let end = today.addingTimeInterval(86_400)
        let path: String
        var query = [URLQueryItem(name: "limit", value: "31")]
        switch provider {
        case .openAIAPI:
            path = "/v1/organization/costs"
            query += [.init(name: "start_time", value: String(Int(start.timeIntervalSince1970))),
                      .init(name: "end_time", value: String(Int(end.timeIntervalSince1970))),
                      .init(name: "bucket_width", value: "1d")]
        case .anthropicAPI:
            path = "/v1/organizations/analytics/cost"
            query += [.init(name: "starting_at", value: start.ISO8601Format()),
                      .init(name: "ending_at", value: end.ISO8601Format()),
                      .init(name: "time_bucket_width", value: "1d")]
            // Exclude Console, Chat and Claude Code seat usage.
            for product in ["messages_api", "message_batches_api", "managed_agents_api"] {
                query.append(.init(name: "products[]", value: product))
            }
        default: throw APIKeyClient.Failure.refusedDestination
        }

        var days: [Date: Decimal] = [:]
        var visited = Set<String>()
        var cursor: String?
        // Neither request groups by project, user, key or line item. Each
        // calendar day can occur only once, including across pages.
        for _ in 0..<8 {
            try Task.checkCancellation()
            var params = query
            if let cursor { params.append(.init(name: "page", value: cursor)) }
            let data = try await client.get(path, key: key, query: params)
            let more: Bool
            let next: String?
            func record(_ date: Date, _ amount: Decimal) throws {
                guard date >= start, date < end, ReportedCosts.utc.startOfDay(for: date) == date,
                      days[date] == nil, !amount.isNaN else { throw malformed }
                days[date] = amount
            }
            if provider == .openAIAPI {
                guard let page = try? JSONDecoder().decode(Page<OpenAIBucket>.self, from: data) else { throw malformed }
                for bucket in page.data {
                    var sum: Decimal = 0
                    for result in bucket.results {
                        guard result.amount.currency.uppercased() == "USD" else { throw malformed }
                        sum += result.amount.value
                    }
                    try record(Date(timeIntervalSince1970: Double(bucket.start_time)), sum)
                }
                more = page.has_more
                next = page.next_page
            } else {
                guard let page = try? JSONDecoder().decode(Page<AnthropicRow>.self, from: data) else { throw malformed }
                for row in page.data {
                    let raw = row.cost.amount
                    guard row.cost.currency.uppercased() == "USD",
                          raw.wholeMatch(of: /-?[0-9]+(?:\.[0-9]+)?/) != nil,
                          let cents = Decimal(string: raw, locale: Locale(identifier: "en_US_POSIX")),
                          let date = try? Date(row.starting_at, strategy: .iso8601) else { throw malformed }
                    try record(date, cents / 100)
                }
                more = page.has_more
                next = page.next_page
            }
            if !more { return ReportedCosts(days: days, today: today) }
            guard let next, !next.isEmpty, next.utf8.count <= 2048, visited.insert(next).inserted else { throw malformed }
            cursor = next
        }
        throw malformed
    }
}
