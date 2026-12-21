import Foundation
import Synchronization

/// The experimental limits source of each added Claude Code account.
///
/// Every account has its own switch, off until the person turns that account
/// on: allowing the default sign-in never allows another one. Kept by account
/// ID, so renaming an account keeps its source.
final class ClaudeAccountLimits: Sendable {
    typealias Control = AppState.ClaudeLimitsControl

    private let controls = Mutex<[String: Control]>([:])
    private let makeClient: @Sendable (ProviderAccount) -> ClaudeUsageLimitsClient

    init(makeClient: @escaping @Sendable (ProviderAccount) -> ClaudeUsageLimitsClient) {
        self.makeClient = makeClient
    }

    func control(for account: ProviderAccount) -> Control {
        controls.withLock { controls in
            if let control = controls[account.id] { return control }
            let control = Control(isEnabled: FeatureSwitch(false), client: makeClient(account))
            controls[account.id] = control
            return control
        }
    }

    /// Turns on exactly the accounts in `ids`, and returns those that changed.
    func allow(_ ids: Set<String>) -> (turnedOn: Set<String>, turnedOff: Set<String>) {
        controls.withLock { controls in
            var changes = (turnedOn: Set<String>(), turnedOff: Set<String>())
            for (id, control) in controls where control.isEnabled.isOn != ids.contains(id) {
                control.isEnabled.isOn.toggle()
                if control.isEnabled.isOn { changes.turnedOn.insert(id) } else { changes.turnedOff.insert(id) }
            }
            return changes
        }
    }

    /// Forgets the sign-in and last known limits of every account that's off.
    func resetDisabled() async {
        for control in controls.withLock({ Array($0.values) }) where !control.isEnabled.isOn {
            await control.client.reset()
        }
    }

    /// Stops a removed account for good. Its switch goes off first and never
    /// comes back on, so a refresh already under way can't read its sign-in,
    /// send a request, or save its limits again.
    func remove(_ id: String) async {
        guard let control = controls.withLock({ $0.removeValue(forKey: id) }) else { return }
        control.isEnabled.isOn = false
        await control.client.reset()
    }
}
