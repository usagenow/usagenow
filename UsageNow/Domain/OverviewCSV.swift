import Foundation

/// Rows reflect the same account selection as Overview. Unknown values stay
/// blank. Each record has its own date basis, metric and provenance.
enum OverviewCSV {
    private static let header = "date,time_zone,provider,account,record,window,scope,peak_used_percent,tokens,requests,credits,estimated_api_usd,estimate_complete,reported_usd"

    @MainActor
    static func data(states: [ProviderState], history: QuotaHistory, period: OverviewPeriod,
                     now: Date, calendar: Calendar = .autoupdatingCurrent) -> Data? {
        guard period != .today, !states.contains(where: \.isMasked) else { return nil }
        let local = ActivityPeriod(now: now, calendar: calendar, days: period.rawValue)
        let utc = ActivityPeriod(now: now, calendar: ReportedCosts.utc, days: period.rawValue)
        let localDate = formatter(zone: calendar.timeZone)
        let utcDate = formatter(zone: ReportedCosts.utc.timeZone)
        var lines = [header]
        for state in states {
            let provider = text(state.provider.displayName)
            let account = text(state.account?.name ?? "")
            func row(_ date: Date, _ type: String, window: String = "", scope: String = "", peak: String = "",
                     tokens: String = "", requests: String = "", credits: String = "",
                     estimate: String = "", complete: String = "", reported: String = "") {
                let isUTC = type == "reported_cost"
                let cells = [(isUTC ? utcDate : localDate).string(from: date),
                             isUTC ? "UTC" : calendar.timeZone.identifier, provider, account,
                             type, window, text(scope), peak, tokens, requests, credits, estimate, complete, reported]
                lines.append(cells.joined(separator: ","))
            }
            if let activity = state.snapshot?.activity.history {
                for day in activity.days where day.start >= local.start && day.start <= local.today {
                    row(day.start, "activity",
                        tokens: activity.metric == .tokens ? String(day.tokens) : "",
                        requests: day.isRequestCountKnown ? String(day.requests) : "",
                        credits: number(day.credits), estimate: number(day.estimatedCost),
                        complete: day.estimatedCost == nil ? "" : String(day.isCostComplete))
                }
            }
            for series in history.series(for: state.id, period: period, at: now) {
                for point in series.points {
                    row(point.day, "quota_peak", window: series.kind.csvName, scope: series.scope ?? "",
                        peak: String(point.used.value))
                }
            }
            if let costs = state.snapshot?.reportedCosts {
                for day in costs.days.keys.sorted() where day >= utc.start && day <= utc.today {
                    row(day, "reported_cost", reported: number(costs.days[day]))
                }
            }
        }
        guard lines.count > 1 else { return nil }
        return Data((lines.joined(separator: "\r\n") + "\r\n").utf8)
    }

    private static func formatter(zone: TimeZone) -> DateFormatter {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.calendar = Calendar(identifier: .gregorian)
        format.timeZone = zone
        format.dateFormat = "yyyy-MM-dd"
        return format
    }

    private static func number(_ value: Decimal?) -> String {
        value.map { NSDecimalNumber(decimal: $0).stringValue } ?? ""
    }

    /// Quote textual fields and neutralize spreadsheet formulas in labels
    /// supplied by the user or a provider. Numeric adjustments stay numeric.
    private static func text(_ input: String) -> String {
        let clean = input.components(separatedBy: .controlCharacters).joined(separator: " ")
        let first = clean.trimmingCharacters(in: .whitespacesAndNewlines).first
        let prefix = first.map { "=+-@＝＋－＠".contains($0) } == true ? "'" : ""
        return "\"" + prefix + clean.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
}

private extension UsageWindowKind {
    var csvName: String {
        switch self {
        case .fiveHour: "5h"
        case .weekly: "weekly"
        case .monthly: "monthly"
        case .allowance: "allowance"
        case .custom(let minutes): "\(minutes)m"
        }
    }
}
