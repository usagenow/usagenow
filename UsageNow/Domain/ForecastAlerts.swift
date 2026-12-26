import Foundation

/// Forecasts are delivered on a new observation, never scheduled from a
/// projection. The reset is the expiry of the deduplication record.
struct ForecastAlerts: Codable, Equatable {
    private var warned: [String: Date] = [:]

    struct Alert {
        let key: String
        let title: String
        let body: String
    }

    mutating func forget(_ source: SourceKey) {
        warned = warned.filter { !$0.key.hasPrefix("\(source)|") }
    }

    mutating func plan(states: [ProviderState], sources: Set<SourceKey>, policy: NotificationPolicy,
                       now: Date) -> [Alert] {
        guard policy.smartAlertsEnabled || !warned.isEmpty else { return [] }
        let enabled = sources.filter { policy.rule(for: $0.provider).enabled }
        let prefixes = Set(enabled.map(\.description))
        warned = warned.filter { key, reset in
            reset > now && prefixes.contains(String(key.prefix { $0 != "|" }))
        }
        // Keep an existing warning until reset even if the switch is toggled.
        guard policy.smartAlertsEnabled else { return [] }
        var alerts: [Alert] = []
        for state in states where enabled.contains(state.id) && !state.isMasked && !state.isRefreshing {
            guard let snapshot = state.snapshot else { continue }
            for window in snapshot.windows {
                guard let reset = window.resetsAt,
                      case .exhaustsBeforeReset(let end) = state.plan(for: window, at: now)?.estimate,
                      end.timeIntervalSince(snapshot.observedAt(window)) <= 3600 else { continue }
                let key = LimitNoticePlanner.key(state.id, kind: window.kind, scope: window.scope)
                if let previous = warned[key], abs(previous.timeIntervalSince(reset)) <= LimitNoticePlanner.resetTolerance {
                    continue
                }
                warned[key] = reset
                // A quiet alert is consumed, not replayed after the pause.
                guard !policy.isQuiet(at: now) else { continue }
                let limit = window.scope.map { "\(window.kind.title) · \($0)" } ?? window.kind.title
                let time = ResetTimeFormatter().countdown(from: now, to: end)
                alerts.append(Alert(key: key, title: "\(state.displayName) · \(limit)",
                                    body: String(localized: "May run out in \(time)")))
            }
        }
        return alerts
    }
}
