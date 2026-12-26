import Foundation

/// Local notification choices. Provider rules apply to all of its accounts.
struct NotificationPolicy: Codable, Equatable, Sendable {
    struct Rule: Codable, Equatable, Sendable {
        var enabled = true
        var warning = 20
        var critical = 5
        var resets = true

        var thresholds: [Int] {
            Array(Set([warning, critical].map { min(99, max(1, $0)) })).sorted(by: >)
        }
    }

    var providers: [String: Rule] = [:]
    /// An absolute deadline also applies to already scheduled reset notices.
    var snoozedUntil: Date?
    // Older policies omit this key and keep all existing preferences.
    private(set) var smartAlerts: Bool?
    var smartAlertsEnabled: Bool {
        get { smartAlerts == true }
        set { smartAlerts = newValue ? true : nil }
    }
    var quietHoursEnabled = false
    /// Minutes after midnight in the Mac's current time zone.
    var quietStart = 22 * 60
    var quietEnd = 8 * 60

    func rule(for provider: ProviderID) -> Rule { providers[provider.rawValue] ?? Rule() }

    enum Pause { case hour, today, nextReset }

    func deadline(for pause: Pause, states: [ProviderState], at now: Date,
                  calendar: Calendar = .autoupdatingCurrent) -> Date? {
        switch pause {
        case .hour: return now.addingTimeInterval(3600)
        case .today: return calendar.dateInterval(of: .day, for: now)?.end
        case .nextReset:
            // Callers supply all enabled accounts, independent of the current set.
            return states.compactMap { state -> Date? in
                guard rule(for: state.provider).enabled, state.failure == nil,
                      let snapshot = state.snapshot, snapshot.status == .available,
                      snapshot.quotaUnavailableReason == nil else { return nil }
                return snapshot.windows.compactMap { window in
                    snapshot.isCurrent(window, at: now) ? window.resetsAt : nil
                }.min()
            }.min()
        }
    }

    func isQuiet(at date: Date, calendar: Calendar = .autoupdatingCurrent) -> Bool {
        if let snoozedUntil, date < snoozedUntil { return true }
        guard quietHoursEnabled else { return false }
        let start = min(1439, max(0, quietStart))
        let end = min(1439, max(0, quietEnd))
        // Equal times mean no quiet interval, rather than silencing a day.
        guard start != end else { return false }
        let minute = calendar.component(.hour, from: date) * 60 + calendar.component(.minute, from: date)
        return start < end ? (start..<end).contains(minute) : minute >= start || minute < end
    }
}
