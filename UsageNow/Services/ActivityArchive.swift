import Foundation
import Observation

/// One local total per source and civil day. A new reading replaces the total,
/// including corrections downwards. Never serialise full sessions or snapshots.
@MainActor @Observable
final class ActivityArchive {
    typealias Metric = ActivityHistory.Metric

    struct Total: Equatable, Codable, Sendable {
        var tokens: Int64?
        var requests: Int64?
        var credits: Decimal?

        func value(_ metric: Metric) -> Decimal? {
            switch metric {
            case .tokens: tokens.map { Decimal($0) }
            case .requests: requests.map { Decimal($0) }
            case .credits: credits
            }
        }
        var hasData: Bool { tokens != nil || requests != nil || credits != nil }
    }

    struct Cell: Equatable, Identifiable, Sendable {
        let id: Date
        var total: Total
    }

    private static let key = "activityDailyTotals.v1"
    private typealias Records = [String: [Int: Total]]
    private let defaults: UserDefaults?
    private let calendar: Calendar
    private var records: Records
    @ObservationIgnored private var prunedDay: Int?

    init(defaults: UserDefaults? = nil, calendar: Calendar = .autoupdatingCurrent) {
        self.defaults = defaults
        self.calendar = calendar
        records = defaults?.data(forKey: Self.key)
            .flatMap { try? JSONDecoder().decode(Records.self, from: $0) } ?? [:]
    }

    // Persist a civil day, not a UTC midnight whose local date can change.
    private func day(_ date: Date) -> Int {
        // Apply the offset at this reading, including DST. Swift Foundation's
        // day-of-era ordinality can switch at UTC midnight in some zones.
        let localSeconds = date.timeIntervalSinceReferenceDate + Double(calendar.timeZone.secondsFromGMT(for: date))
        return Int(floor(localSeconds / 86_400))
    }

    func record(_ snapshot: ProviderSnapshot, for id: SourceKey, at now: Date) {
        let today = day(now)
        if today != prunedDay { prune(today: today) }
        guard snapshot.status == .available, snapshot.updatedAt <= now else { return }
        let activity = snapshot.activity
        guard activity.history != nil || activity.tokensToday != nil ||
                activity.requestsToday != nil || activity.creditsToday != nil else { return }
        let key = id.description
        var entries = records[key] ?? [:]
        if let history = activity.history {
            for sample in history.days where sample.hasObservation {
                let date = day(sample.start)
                guard date <= today, date > today - 90 else { continue }
                let value = Total(tokens: history.metric == .tokens ? sample.tokens : nil,
                                  requests: sample.isRequestCountKnown ? sample.requests : nil,
                                  credits: sample.credits)
                if value.hasData { entries[date] = value }
            }
        } else {
            let date = day(snapshot.updatedAt)
            guard date <= today, date > today - 90 else { return }
            entries[date] = Total(tokens: activity.tokensToday, requests: activity.requestsToday,
                                  credits: activity.creditsToday)
        }
        guard !entries.isEmpty, entries != records[key] else { return }
        records[key] = entries
        save()
    }

    func cells(for id: SourceKey, at now: Date, privacyMode: Bool) -> [Cell] {
        guard let entries = records[id.description], !entries.isEmpty else { return [] }
        let days = ActivityPeriod(now: now, calendar: calendar, days: 90).dayStarts
        return days.map { date in
            var total = entries[day(date)] ?? Total()
            if privacyMode { total.credits = nil }
            return Cell(id: date, total: total)
        }
    }

    func remove(_ id: SourceKey) {
        guard records.removeValue(forKey: id.description) != nil else { return }
        save()
    }

    func retain(_ ids: Set<SourceKey>, at now: Date) {
        prune(today: day(now), allowed: Set(ids.map(\.description)))
    }

    private func prune(today: Int, allowed: Set<String>? = nil) {
        prunedDay = today
        var result: Records = [:]
        for (key, days) in records where allowed?.contains(key) != false {
            let recent = days.filter { $0.key > today - 90 && $0.key <= today }
            if !recent.isEmpty { result[key] = recent }
        }
        guard result != records else { return }
        records = result
        save()
    }

    private func save() {
        guard let defaults else { return }
        if records.isEmpty { defaults.removeObject(forKey: Self.key) }
        else if let data = try? JSONEncoder().encode(records) { defaults.set(data, forKey: Self.key) }
    }
}
