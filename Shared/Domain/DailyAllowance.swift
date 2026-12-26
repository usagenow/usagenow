import Foundation

/// A share of the full quota per 24 hours, capped at the remaining balance
/// for the last partial day. A guide, not an additional provider limit.
struct DailyAllowance: Equatable, Sendable {
    let percent: Double

    init?(window: UsageWindow, observedAt: Date, now: Date) {
        guard observedAt <= now, now.timeIntervalSince(observedAt) <= WidgetSnapshot.staleThreshold,
              let usage = window.usage, let reset = window.resetsAt, reset > now else { return nil }
        let day: TimeInterval = 86_400
        let maximum: TimeInterval
        switch window.kind {
        case .weekly: maximum = 7 * day
        case .monthly: maximum = 31 * day + 3600 // a calendar month crossing a clock change
        case .custom(let minutes) where minutes > 1440 && minutes <= 31 * 1440:
            maximum = Double(minutes) * 60
        default: return nil
        }
        guard reset.timeIntervalSince(observedAt) <= maximum + 60 else { return nil }
        percent = (100 - usage.value) / max(1, reset.timeIntervalSince(now) / day)
    }

    func formatted(locale: Locale) -> String {
        let tiny = percent > 0 && percent < 0.1
        let value = tiny ? 0.1 : percent
        return (tiny ? "<" : "") + (value / 100).formatted(
            .percent.precision(.fractionLength(0...1)).locale(locale))
    }
}
