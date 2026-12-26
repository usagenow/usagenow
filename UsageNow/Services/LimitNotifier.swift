import AppKit
import Observation
import UserNotifications

/// Where notices go. The system's notification center in the app; a
/// recorder in tests.
@MainActor
protocol LimitNoticeDelivering: AnyObject {
    func deliver(identifier: String, title: String, body: String, at date: Date?)
    func cancel(identifiers: [String])
    func cancelAll()
}

/// Sends notifications about limits: when little is left, and when a limit
/// the person was warned about resets.
///
/// Off unless turned on in Settings. Notifications are local — macOS shows
/// them, and nothing is sent anywhere. What has already been said is kept
/// in preferences, so relaunching the app doesn't say it again.
@Observable
@MainActor
final class LimitNotifier {
    enum Permission: Sendable, Equatable {
        case unknown
        case allowed
        /// Notifications are off for UsageNow in System Settings.
        case denied
    }

    private(set) var permission = Permission.unknown

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let delivery: any LimitNoticeDelivering
    @ObservationIgnored private let now: @Sendable () -> Date
    @ObservationIgnored private var memory: LimitNoticePlanner.Memory
    @ObservationIgnored private(set) var isEnabled = false
    @ObservationIgnored private var configuration: NotificationPolicy?
    @ObservationIgnored private var timeZone: String?

    @ObservationIgnored private var forecasts: ForecastAlerts
    private static let forecastKey = "limitNotifications.forecasts.v1"
    private static let memoryKey = "limitNotifications.memory"

    init(
        defaults: UserDefaults = .standard,
        delivery: any LimitNoticeDelivering = SystemNoticeDelivery(),
        now: @escaping @Sendable () -> Date = { .now }
    ) {
        self.defaults = defaults
        self.delivery = delivery
        self.now = now
        configuration = defaults.data(forKey: "limitNotifications.policy")
            .flatMap { try? JSONDecoder().decode(NotificationPolicy.self, from: $0) } ?? NotificationPolicy()
        timeZone = defaults.string(forKey: "limitNotifications.timeZone") ?? TimeZone.autoupdatingCurrent.identifier
        forecasts = defaults.data(forKey: Self.forecastKey)
            .flatMap { try? JSONDecoder().decode(ForecastAlerts.self, from: $0) } ?? ForecastAlerts()
        memory = defaults.data(forKey: Self.memoryKey)
            .flatMap { try? JSONDecoder().decode(LimitNoticePlanner.Memory.self, from: $0) } ?? [:]
    }

    /// Turning notifications off withdraws what was scheduled and forgets
    /// what was said, so turning them on again starts fresh.
    func setEnabled(_ enabled: Bool) {
        guard enabled != isEnabled else { return }
        isEnabled = enabled
        if !enabled {
            delivery.cancelAll()
            memory = [:]
            forecasts = ForecastAlerts()
            save()
        }
    }

    /// Preserve thresholds already announced and reschedule future resets on resume.
    func pauseForPrivacy() {
        isEnabled = false
        delivery.cancelAll()
        for key in memory.keys { memory[key]?.isResetScheduled = false }
        save()
    }

    /// A replacement credential keeps its SourceKey but changes its identity.
    func forget(_ source: SourceKey) {
        let keys = memory.keys.filter { $0.hasPrefix("\(source)|") }
        forecasts.forget(source)
        let scheduled = keys.filter { memory[$0]?.isResetScheduled == true }
        if !scheduled.isEmpty { delivery.cancel(identifiers: scheduled.map { "limit.reset.\($0)" }) }
        for key in keys { memory[key] = nil }
        save()
    }

    /// Looks at fresh readings and sends whatever they call for.
    func update(snapshots: [ProviderSnapshot], enabledProviders: Set<ProviderID>, style: UsageAmountStyle,
                policy: NotificationPolicy = NotificationPolicy(), forecastStates: [ProviderState] = [],
                activeSources: Set<SourceKey>? = nil) {
        guard isEnabled else { return }
        let date = now()
        let before = memory
        // Smart alerts are immediate. Toggling them must leave scheduled resets
        // intact even when a provider can't return a new snapshot.
        var priorSchedule = configuration
        priorSchedule?.smartAlertsEnabled = policy.smartAlertsEnabled
        if priorSchedule != policy || timeZone != TimeZone.autoupdatingCurrent.identifier {
            var previous = priorSchedule
            previous?.snoozedUntil = policy.snoozedUntil
            if previous == policy, timeZone == TimeZone.autoupdatingCurrent.identifier {
                // Changing a pause must preserve later scheduled notifications
                // even while a source is offline or its last reading is stale.
                var cancelled: [String] = []
                for (key, entry) in memory {
                    guard let reset = entry.resetsAt, reset > date else { continue }
                    if policy.isQuiet(at: reset) {
                        if entry.isResetScheduled { cancelled.append("limit.reset.\(key)") }
                        memory[key]?.isResetScheduled = false
                        memory[key]?.resetSuppressed = true
                    } else if entry.resetSuppressed == true {
                        memory[key]?.resetSuppressed = nil
                    }
                }
                if !cancelled.isEmpty { delivery.cancel(identifiers: cancelled) }
            } else {
                // Also reconciles schedules left by an earlier app version.
                delivery.cancelAll()
                for key in memory.keys {
                    if (memory[key]?.resetsAt ?? .distantFuture) > date {
                        memory[key]?.isResetScheduled = false
                        memory[key]?.resetSuppressed = nil
                    }
                }
            }
            configuration = policy
            timeZone = TimeZone.autoupdatingCurrent.identifier
            defaults.set(try? JSONEncoder().encode(policy), forKey: "limitNotifications.policy")
            defaults.set(timeZone, forKey: "limitNotifications.timeZone")
        }
        let notifying = enabledProviders.filter { policy.rule(for: $0).enabled }
        var actions = LimitNoticePlanner.forget(providersOtherThan: notifying, memory: &memory)
        // Deleted accounts cannot leave a reset scheduled for another identity.
        // The registry includes sources still loading after launch. An absent
        // snapshot is not evidence that its account was removed.
        let present = activeSources ?? Set(snapshots.map(\.id))
        for (key, entry) in memory {
            let source = key.split(separator: "|").first.map(String.init)
            if let source, !present.contains(where: { "\($0)" == source }) {
                if entry.isResetScheduled { actions.append(.cancel(identifier: "limit.reset.\(key)")) }
                memory[key] = nil
            }
        }
        actions += LimitNoticePlanner.plan(snapshots: snapshots, memory: &memory, now: date, policy: policy)
        let priorForecasts = forecasts
        let alerts = forecasts.plan(states: forecastStates, sources: present.filter { notifying.contains($0.provider) },
                                    policy: policy, now: date)
        if memory != before || forecasts != priorForecasts { save() }
        // One banner when the same reading also crosses a percentage threshold.
        var pending = Dictionary(alerts.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })

        for action in actions {
            switch action {
            case .deliver(let notice):
                var body = notice.body(now: date)
                if case .low = notice.kind, let alert = pending.removeValue(forKey: notice.windowKey) {
                    body = [alert.body, body].filter { !$0.isEmpty }.joined(separator: "\n")
                }
                delivery.deliver(identifier: notice.identifier, title: notice.title(style: style), body: body, at: nil)
            case .schedule(let notice, let at):
                delivery.deliver(identifier: notice.identifier, title: notice.title(style: style), body: notice.body(now: at), at: at)
            case .cancel(let identifier):
                delivery.cancel(identifiers: [identifier])
            }
        }
        for alert in pending.values {
            delivery.deliver(identifier: "limit.forecast.\(alert.key)", title: alert.title, body: alert.body, at: nil)
        }
    }

    private func save() {
        defaults.set(try? JSONEncoder().encode(forecasts), forKey: Self.forecastKey)
        defaults.set(try? JSONEncoder().encode(memory), forKey: Self.memoryKey)
    }

    // MARK: Permission

    /// Asks macOS for permission to show notifications. macOS asks the
    /// person once; after that this only reads the answer.
    func requestPermission() async {
        let center = UNUserNotificationCenter.current()
        _ = try? await center.requestAuthorization(options: [.alert, .sound])
        await refreshPermission()
    }

    func refreshPermission() async {
        let status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        permission = switch status {
        case .authorized, .provisional, .ephemeral: .allowed
        case .denied: .denied
        default: .unknown
        }
    }

    func openSystemSettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") else { return }
        NSWorkspace.shared.open(url)
    }
}

/// Delivers through `UNUserNotificationCenter`.
@MainActor
final class SystemNoticeDelivery: NSObject, LimitNoticeDelivering, UNUserNotificationCenterDelegate {
    private var isDelegateSet = false

    /// Touched only when there's something to deliver, so a build that
    /// never notifies never talks to the notification center.
    private var center: UNUserNotificationCenter {
        let center = UNUserNotificationCenter.current()
        if !isDelegateSet {
            center.delegate = self
            isDelegateSet = true
        }
        return center
    }

    func deliver(identifier: String, title: String, body: String, at date: Date?) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let trigger = date.map { UNTimeIntervalNotificationTrigger(timeInterval: max(1, $0.timeIntervalSinceNow), repeats: false) }
        // The same identifier replaces an earlier request for the same window.
        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: trigger)
        center.add(request) { error in
            if let error { Log.app.notice("Couldn’t post a limit notification: \(error.localizedDescription)") }
        }
    }

    func cancel(identifiers: [String]) {
        center.removePendingNotificationRequests(withIdentifiers: identifiers)
    }

    func cancelAll() {
        center.removeAllPendingNotificationRequests()
    }

    /// UsageNow has no windows to be "in front" with, but macOS counts it as
    /// frontmost while its menu bar window or Settings is open — and hides
    /// notifications from the frontmost app unless asked not to.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}
