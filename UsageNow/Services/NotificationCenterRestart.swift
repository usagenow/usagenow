import AppKit
import Darwin
import WidgetKit

/// Last resort for a stuck widget host. Only the explicit confirmation in
/// Settings may invoke this. Never part of startup, upgrades or widget repair.
@MainActor
enum NotificationCenterRestart {
    static let bundleID = "com.apple.notificationcenterui"
    static let bundlePath = "/System/Library/CoreServices/NotificationCenter.app"
    static let executable = URL(filePath: bundlePath + "/Contents/MacOS/NotificationCenter")

    private static func current() -> WidgetExtensionProcess? {
        let apps = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
            .filter { !$0.isTerminated && $0.bundleURL?.path == bundlePath && $0.executableURL?.path == executable.path }
        guard apps.count == 1 else { return nil }
        return WidgetExtensionProcess.read(apps[0].processIdentifier)
    }

    /// Recheck owner, executable and birth time right before the single TERM.
    /// macOS relaunches its UI agent. Never escalate or start an extra copy.
    static func run(
        confirmed: Bool,
        installation: WidgetInstallation?,
        find: @MainActor () -> WidgetExtensionProcess? = current,
        terminate: (pid_t) -> Int32 = { kill($0, SIGTERM) },
        pause: () async -> Void = { try? await Task.sleep(for: .milliseconds(250)) },
        reload: () -> Void = { WidgetCenter.shared.reloadTimelines(ofKind: WidgetSnapshot.widgetKind) }
    ) async -> Bool {
        guard confirmed, installation != nil, !Task.isCancelled,
              let target = find(), target.belongs(to: executable, owner: geteuid()),
              target == find(), terminate(target.pid) == 0 else { return false }

        for _ in 0..<20 {
            await pause()
            guard !Task.isCancelled else { return false }
            if let next = find(), next != target, next.belongs(to: executable, owner: geteuid()) {
                reload()
                return true
            }
        }
        return false
    }
}
