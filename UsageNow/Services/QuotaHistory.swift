import Foundation
import Observation

/// Small, bounded local quota history. Window labels may name a model group;
/// no credentials, paths, account names, prompts or activity records are kept.
/// Never sent to telemetry or the widget.
@MainActor
@Observable
final class QuotaHistory {
    private static let key = "quotaObservations.v1"
    private let defaults: UserDefaults?
    @ObservationIgnored private var readings: [String: [QuotaPace]]
    private static let dailyKey = "quotaDailyPeaks.v1"
    private var daily: [String: [QuotaSeries]]
    private let calendar: Calendar
    @ObservationIgnored private var lastPruned: Date?

    /// Tests and previews use memory only; the live app supplies its domain.
    init(defaults: UserDefaults? = nil, calendar: Calendar = .autoupdatingCurrent) {
        self.calendar = calendar
        daily = defaults?.data(forKey: Self.dailyKey)
            .flatMap { try? JSONDecoder().decode([String: [QuotaSeries]].self, from: $0) } ?? [:]
        self.defaults = defaults
        readings = defaults?.data(forKey: Self.key)
            .flatMap { try? JSONDecoder().decode([String: [QuotaPace]].self, from: $0) } ?? [:]
    }

    func observe(_ snapshot: ProviderSnapshot, at now: Date) -> [QuotaPace] {
        pruneDailyPeaks(at: now)
        let key = snapshot.id.description
        let old = readings[key] ?? []
        guard snapshot.status == .available, snapshot.quotaUnavailableReason == nil else { return [] }
        recordPeaks(snapshot, at: now)
        let current = snapshot.windows.compactMap { window -> QuotaPace? in
            let date = snapshot.observedAt(window)
            guard snapshot.isCurrent(window, at: now), let duration = QuotaPace.duration(of: window.kind),
                  let reset = window.resetsAt, reset > now,
                  reset.timeIntervalSince(date) <= duration + 60,
                  let used = window.usage else { return nil }
            // A relative reset reported in whole seconds can move by a fraction
            // of a second when recomputed from the next capture timestamp.
            var pace = old.first { previous in
                guard previous.id == window.id, let prior = previous.window.resetsAt else { return false }
                return prior > date && abs(prior.timeIntervalSince(reset)) < 1
            } ?? QuotaPace(window: window, points: [])
            pace.window = window
            if let last = pace.points.last {
                // A cached timestamp is not a new independent observation.
                if date <= last.date {
                    // A correction at the same capture time is not a new
                    // measurement and invalidates the old trend.
                    if used != last.used { pace.points = [.init(date: date, used: used)] }
                    return pace
                }
                if used < last.used || date.timeIntervalSince(last.date) > QuotaPace.maximumGap {
                    pace.points = []
                } else if floor(date.timeIntervalSinceReferenceDate / 60) == floor(last.date.timeIntervalSinceReferenceDate / 60) {
                    // Only coalesce within a fixed minute. A sliding interval
                    // would overwrite the same point forever at a 30 s cadence.
                    pace.points.removeLast()
                }
            }
            pace.points.append(.init(date: date, used: used))
            pace.points = Array(pace.points.suffix(QuotaPace.maximumPoints))
            return pace
        }
        // Local-only providers and cached replies used to re-encode all
        // accounts on every refresh, even with no new quota observation.
        guard current != old || readings.values.contains(where: { values in
            values.contains { ($0.window.resetsAt ?? .distantPast) <= now }
        }) else { return current }
        readings[key] = current
        // Account count and window count are not controlled by remote data.
        readings = readings.mapValues { Array($0.filter { ($0.window.resetsAt ?? .distantPast) > now }.prefix(12)) }
            .filter { !$0.value.isEmpty }
        if readings.count > 128 { readings = [key: current] }
        persist()
        return current
    }

    func remove(_ key: SourceKey) {
        if daily.removeValue(forKey: key.description) != nil { savePeaks() }
        if readings.removeValue(forKey: key.description) != nil { persist() }
    }

    func retain(_ keys: Set<SourceKey>) {
        let allowed = Set(keys.map(\.description))
        let retained = daily.filter { allowed.contains($0.key) }
        if retained.count != daily.count { daily = retained; savePeaks() }
        if !readings.keys.allSatisfy(allowed.contains) {
            readings = readings.filter { allowed.contains($0.key) }
            persist()
        }
    }

    func series(for source: SourceKey, period: OverviewPeriod, at date: Date) -> [QuotaSeries] {
        let today = calendar.startOfDay(for: date)
        guard let start = calendar.date(byAdding: .day, value: 1 - period.rawValue, to: today) else { return [] }
        return (daily[source.description] ?? []).compactMap { series in
            var series = series
            series.points = series.points.filter { $0.day >= start && $0.day <= today }
            return series.points.isEmpty ? nil : series
        }
    }

    // Bound storage for inactive sources too, even when all current
    // attempts fail or a provider stops reporting a particular window.
    private func pruneDailyPeaks(at date: Date) {
        let today = calendar.startOfDay(for: date)
        guard lastPruned != today, let start = calendar.date(byAdding: .day, value: -29, to: today) else { return }
        lastPruned = today
        let kept = daily.mapValues { entries in
            entries.compactMap { entry -> QuotaSeries? in
                var entry = entry
                entry.points.removeAll { $0.day < start || $0.day > today }
                return entry.points.isEmpty ? nil : entry
            }
        }.filter { !$0.value.isEmpty }
        if daily != kept { daily = kept; savePeaks() }
    }

    // One observed high per window and local calendar day, including across
    // resets. Gaps are unknown. Never add together successive percentages.
    private func recordPeaks(_ snapshot: ProviderSnapshot, at now: Date) {
        let key = snapshot.id.description
        var series = daily[key] ?? []
        for window in snapshot.windows.prefix(12) where snapshot.isCurrent(window, at: now) {
            guard let used = window.usage, (window.scope?.utf8.count ?? 0) <= 128 else { continue }
            let day = calendar.startOfDay(for: snapshot.observedAt(window))
            let index = series.firstIndex { $0.id == window.id }
            var item = index.map { series[$0] } ?? QuotaSeries(kind: window.kind, scope: window.scope)
            if let i = item.points.firstIndex(where: { $0.day == day }) {
                item.points[i].used = max(item.points[i].used, used)
            } else {
                item.points.append(.init(day: day, used: used))
                item.points.sort { $0.day < $1.day }
            }
            if let index { series[index] = item } else { series.append(item) }
        }
        if series.count > 12 {
            series.sort { ($0.points.last?.day ?? .distantPast) > ($1.points.last?.day ?? .distantPast) }
            series = Array(series.prefix(12))
        }
        guard series != (daily[key] ?? []), daily[key] != nil || daily.count < 128 else { return }
        daily[key] = series.isEmpty ? nil : series
        savePeaks()
    }

    private func savePeaks() {
        guard let defaults, let data = try? JSONEncoder().encode(daily) else { return }
        defaults.set(data, forKey: Self.dailyKey)
    }

    private func persist() {
        guard let defaults, let data = try? JSONEncoder().encode(readings) else { return }
        defaults.set(data, forKey: Self.key)
    }
}
