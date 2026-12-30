#if DEBUG
import AppKit

/// Exercises the real menu bar scenes with fixtures, isolated preferences, and
/// no live providers, updates, telemetry, credentials, or widget publication.
/// Run through scripts/test-menubar-runtime.py, which supplies a watchdog even
/// when a SwiftUI render loop prevents the main actor from making progress.
@MainActor
enum MenuBarSmokeTest {
    static var isEnabled: Bool { CommandLine.arguments.contains("--menubar-smoke-test") || isPreview }
    private static var isPreview: Bool { CommandLine.arguments.contains("--menubar-preview") }

    static func makeState() -> AppState {
        let suite = "com.usagenow.MenuBarSmokeTest.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        let fixtures: [any UsageProvider] = isPreview ? [
            PreviewProvider(id: .codex, remaining: 58), PreviewProvider(id: .claudeCode, remaining: 72),
            PreviewProvider(id: .antigravity, remaining: 70), PreviewProvider(id: .cursor, remaining: 83),
            PreviewProvider(id: .windsurf, remaining: 81), PreviewProvider(id: .copilot, remaining: 46),
        ] : [MockCodexProvider(), MockClaudeProvider(), MockGeminiProvider(), MockAntigravityProvider()]
        let state = AppState(providers: fixtures, defaults: defaults,
            widgetSnapshots: WidgetSnapshotWriter(store: nil))
        state.firstRun.complete()
        if CommandLine.arguments.contains("--start-with-provider-icons") {
            state.preferences.menuBarItems = .init(layout: .providers, sources: [SourceKey(provider: .codex)])
        }
        state.startMenuBarClock()
        Task {
            if isPreview { await preview(state, defaults: defaults, suite: suite) }
            else { await run(state, defaults: defaults, suite: suite) }
        }
        return state
    }

    private struct PreviewProvider: UsageProvider {
        let id: ProviderID
        let remaining: Double
        func fetchSnapshot(trigger: RefreshTrigger) async throws -> ProviderSnapshot {
            let now = Date.now
            return ProviderSnapshot(provider: id, status: .available,
                windows: [UsageWindow(kind: .fiveHour, usage: UsagePercentage(percent: 100 - remaining),
                    resetsAt: now.addingTimeInterval(7200))], updatedAt: now)
        }
    }

    private static func preview(_ state: AppState, defaults: UserDefaults, suite: String) async {
        let ids: [ProviderID] = CommandLine.arguments.contains("--preview-second-set")
            ? [.codex, .claudeCode, .windsurf, .copilot] : [.codex, .claudeCode, .antigravity, .cursor]
        await state.store.setEnabledProviders(Set(ids))
        state.preferences.menuBarItems = .init(layout: .providers, sources: ids.map { SourceKey(provider: $0) })
        await state.store.refresh()
        report("preview: \(ids.map(\.rawValue).joined(separator: ", ")) — synthetic percentages")
        try? await Task.sleep(for: .seconds(180))
        defaults.removePersistentDomain(forName: suite)
        NSApplication.shared.terminate(nil)
    }

    static var widgetSelection: SourceKey?

    // Exercise the same Get URL event as a widget click, addressed directly
    // to the fixture process. Never open another installed copy of the app.
    private static func checkWidgetLinks() async throws -> Bool {
        for provider in [ProviderID.codex, .claudeCode] {
            let target = NSAppleEventDescriptor(processIdentifier: ProcessInfo.processInfo.processIdentifier)
            let event = NSAppleEventDescriptor(eventClass: AEEventClass(kInternetEventClass),
                eventID: AEEventID(kAEGetURL), targetDescriptor: target,
                returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
            let url = WidgetRoute.base.appendingPathComponent(provider.rawValue)
            event.setParam(NSAppleEventDescriptor(string: url.absoluteString), forKeyword: AEKeyword(keyDirectObject))
            _ = try event.sendEvent(options: .noReply, timeout: 1)
            let expected = SourceKey(provider: provider)
            for _ in 0..<10 where widgetSelection != expected { try await pause() }
            guard widgetSelection == expected else { return false }
            report("widget-overview-\(provider.rawValue)")
        }
        return true
    }

    private static func report(_ event: String) {
        print("MENUBAR_SMOKE \(event)")
        fflush(stdout)
    }

    private static func pause() async throws { try await Task.sleep(for: .milliseconds(350)) }

    private static func run(_ state: AppState, defaults: UserDefaults, suite: String) async {
        let heartbeat = Task {
            while !Task.isCancelled {
                report("heartbeat")
                do { try await Task.sleep(for: .milliseconds(200)) } catch { return }
            }
        }
        defer {
            heartbeat.cancel()
            defaults.removePersistentDomain(forName: suite)
        }
        do {
            let ids: [ProviderID] = [.codex, .claudeCode, .gemini, .antigravity]
            let sources = ids.map { SourceKey(provider: $0) }
            await state.store.setEnabledProviders(Set(ids))
            await state.store.refresh()
            try await pause()
            if CommandLine.arguments.contains("--test-widget-links") {
                let linked = try await checkWidgetLinks()
                report(linked ? "passed" : "failed: Overview did not select the expected account")
                NSApplication.shared.terminate(nil)
                return
            }
            report("single-provider")
            state.preferences.menuBarItems = .init(layout: .providers, sources: [sources[0]])
            try await pause()
            var iconsOnly = MenuBarItemsConfiguration(layout: .providers, sources: sources)
            for source in sources { iconsOnly.setMode(.icon, for: source) }
            state.preferences.menuBarItems = iconsOnly
            try await pause()
            guard !state.menuBarClock.isRunning else {
                report("failed: clock remained active for icons without readings")
                NSApplication.shared.terminate(nil)
                return
            }
            report("icons-only-clock-paused")
            for iteration in 0..<8 {
                report("four-providers-\(iteration)")
                var items = MenuBarItemsConfiguration(layout: .providers, sources: sources)
                let modes = ProviderIconMode.allCases
                for (index, source) in sources.enumerated() {
                    items.setMode(modes[(index + iteration) % modes.count], for: source)
                }
                state.preferences.menuBarItems = items
                let sizes = MenuBarStyle.Size.allCases
                state.preferences.menuBarStyle = MenuBarStyle(size: sizes[iteration % sizes.count],
                    highlightsLowUsage: iteration.isMultiple(of: 2))
                state.preferences.privacyMode = iteration.isMultiple(of: 2)
                try await pause()
                state.preferences.menuBarItems.move(sources[3], by: -3)
                try await pause()
                state.accountSets.selectedID = "work" // Empty set: original icon fallback.
                try await pause()
                state.accountSets.selectedID = AccountSets.allID
                try await pause()
                await state.store.setEnabledProviders([])
                try await pause()
                await state.store.setEnabledProviders(Set(ids))
                try await pause()
                state.preferences.menuBarItems.layout = .usageNow
                try await pause()
                guard state.preferences.menuBarItems.sources.count == 4 else {
                    report("failed: switching modes lost selected accounts")
                    NSApplication.shared.terminate(nil)
                    return
                }
            }
            state.preferences.menuBarItems.layout = .providers
            report("waiting-for-clock")
            let beforeTick = state.menuBarClock.now
            try await Task.sleep(for: .seconds(16))
            guard state.menuBarClock.now > beforeTick else {
                report("failed: provider icon clock did not advance")
                NSApplication.shared.terminate(nil)
                return
            }
            report("passed")
            NSApplication.shared.terminate(nil)
        } catch {
            report("failed: \(error)")
            NSApplication.shared.terminate(nil)
        }
    }
}
#endif
