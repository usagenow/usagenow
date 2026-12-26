import Foundation

/// Matches a trend to one account's current observation, including any model
/// scope. A recent cached value after an error must not produce a new forecast.
struct WindowPlan: Equatable, Sendable {
    let pace: QuotaPace?
    let estimate: QuotaPace.Estimate?
    let allowance: DailyAllowance?
}

extension ProviderState {
    func plan(for window: UsageWindow, at now: Date) -> WindowPlan? {
        guard failure == nil, let snapshot, snapshot.id == id, snapshot.status == .available,
              snapshot.quotaUnavailableReason == nil, snapshot.windows.contains(window),
              snapshot.isCurrent(window, at: now), let usage = window.usage else { return nil }
        let observed = snapshot.observedAt(window)
        let pace = quotaPaces.first {
            $0.window == window && $0.points.last?.date == observed && $0.points.last?.used == usage
        }
        let estimate = pace?.estimate(at: now)
        let allowance = DailyAllowance(window: window, observedAt: observed, now: now)
        guard estimate != nil || allowance != nil else { return nil }
        return WindowPlan(pace: pace, estimate: estimate, allowance: allowance)
    }
}
