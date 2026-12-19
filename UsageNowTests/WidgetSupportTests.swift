import Darwin
import Foundation
import Testing
@testable import UsageNow

@MainActor
struct WidgetSupportTests {
    private let installation = WidgetInstallation(appURL: URL(filePath: "/example/UsageNow.app"),
        extensionURL: URL(filePath: "/example/widget.appex"), executableURL: URL(filePath: "/example/widget"), build: "23")

    @Test func widgetKitTimeoutIsDifferentFromHavingNoWidget() async {
        #expect(await WidgetDiagnostics.placement(query: { $0(.added) }) == .added)
        #expect(await WidgetDiagnostics.placement(query: { $0(.notFound) }) == .notFound)
        #expect(await WidgetDiagnostics.placement(query: { $0(.unknown) }) == .unknown)
        #expect(await WidgetDiagnostics.placement(timeout: .milliseconds(5), query: { _ in }) == .unknown)
    }

    @Test func onlyDiagnosesAvailableDataAndNeverWritesDuringChecks() throws {
        let directory = try TemporaryDirectory()
        let store = WidgetSnapshotStore(directory: directory.url)
        #expect(WidgetDiagnostics.dataState(in: nil) == .storageUnavailable)
        #expect(WidgetDiagnostics.dataState(in: store) == .missing)
        #expect(!FileManager.default.fileExists(atPath: store.fileURL.path))
        try Data("bad".utf8).write(to: store.fileURL)
        #expect(WidgetDiagnostics.dataState(in: store) == .unreadable)
        #expect(try Data(contentsOf: store.fileURL) == Data("bad".utf8))
        try store.write(WidgetSnapshot(generatedAt: .now, state: .noProvidersEnabled))
        #expect(WidgetDiagnostics.dataState(in: store) == .disabled)
        try store.write(WidgetSnapshot(generatedAt: .now, state: .noProvidersDetected))
        #expect(WidgetDiagnostics.dataState(in: store) == .empty)
    }

    @Test func onlyOffersHostTroubleshootingWhenThereIsSomethingToDisplay() {
        let reading = WidgetDiagnostics.DataState.reading(TestDates.noon)
        #expect(WidgetDiagnostics(placement: .added, data: reading).canTroubleshootDisplay)
        #expect(WidgetDiagnostics(placement: .unknown, data: reading).canTroubleshootDisplay)
        #expect(!WidgetDiagnostics(placement: .notFound, data: reading).canTroubleshootDisplay)
        for state in [WidgetDiagnostics.DataState.missing, .storageUnavailable, .unreadable, .disabled, .empty] {
            #expect(!WidgetDiagnostics(placement: .added, data: state).canTroubleshootDisplay)
        }
    }

    @Test func repairRecreatesAnUnchangedFileWithoutMakingTheReadingsLookNewer() throws {
        let directory = try TemporaryDirectory()
        let store = WidgetSnapshotStore(directory: directory.url)
        let clock = TestClock(TestDates.noon)
        let writer = WidgetSnapshotWriter(store: store, reloadTimelines: {}, now: { clock.now })
        let states = [ProviderState(provider: .codex,
            snapshot: Fixtures.snapshot(.codex, fiveHour: 60, weekly: 71, at: TestDates.noon))]
        writer.update(states: states, enabledProviders: [.codex])
        store.removeSnapshot()
        clock.advance(by: 30)
        #expect(writer.update(states: states, enabledProviders: [.codex], forRepair: true))
        #expect(store.read()?.generatedAt == clock.now)
        #expect(WidgetDiagnostics.dataState(in: store) == .reading(TestDates.noon))
        #expect(writer.update(states: states, enabledProviders: [.codex], language: .ru, privacyMode: true,
                              followedSelectionIDs: ["codex"], forRepair: true))
        let reading = try #require(store.read())
        #expect(reading.language == "ru" && reading.followedSelectionIDs == ["codex"])
        #expect(reading.providers.count == 1 && reading.providers.first?.planName == nil)
        #expect(reading.providers.first?.totals == nil)
    }

    @Test func explicitRepairOnTheSameBuildIsSerializedAndDoesNotUndoStartupRecovery() async throws {
        let suite = "WidgetRepairTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(installation.key, forKey: WidgetUpgradeRecovery.completedBuildKey)
        let recovery = WidgetUpgradeRecovery(defaults: defaults, installation: installation)
        var steps: [String] = []
        let repaired = await recovery.recover(installation: installation, republish: {
            steps.append("publish")
            return true
        }, repair: { _ in
            steps.append("register")
            let duplicate = await recovery.recover(installation: installation, republish: { true },
                repair: { _ in Issue.record("Concurrent registration"); return false }, reload: {}, pause: {})
            #expect(!duplicate)
            return true
        }, reload: { steps.append("reload") }, pause: { steps.append("settle") })
        #expect(repaired && !recovery.isRunning)
        #expect(steps == ["publish", "register", "settle", "reload"])
        #expect(defaults.string(forKey: WidgetUpgradeRecovery.completedBuildKey) == installation.key)
        let failed = await recovery.recover(installation: installation, republish: { false },
            repair: { _ in Issue.record("No registration on write error"); return false },
            reload: { Issue.record("No reload on write error") }, pause: {})
        #expect(!failed && !recovery.isRunning)
    }

    @Test func debugOrMissingGroupCannotTriggerProductionRepairs() async throws {
        let directory = try TemporaryDirectory()
        let noInstall = WidgetSupport(recovery: WidgetUpgradeRecovery(installation: nil),
            store: WidgetSnapshotStore(directory: directory.url)) { Issue.record("Unexpected publish"); return false }
        let noStore = WidgetSupport(recovery: WidgetUpgradeRecovery(installation: installation),
            store: nil) { Issue.record("Unexpected publish"); return false }
        #expect(await !noInstall.repair())
        #expect(await !noStore.repair())
    }

    private func host(_ pid: pid_t, owner: uid_t = geteuid(), path: String? = nil, start: UInt64 = 1) -> WidgetExtensionProcess {
        WidgetExtensionProcess(pid: pid, owner: owner, executablePath: path ?? NotificationCenterRestart.executable.path,
                               startedSeconds: start, startedMicroseconds: 0)
    }

    @Test func restartRequiresConsentAndAStableSystemProcessOwnedByThisUser() async {
        let expected = host(42)
        for (consent, installed, first, second) in [
            (false, true, expected, expected), (true, false, expected, expected),
            (true, true, expected, host(42, start: 2)),
            (true, true, host(42, owner: geteuid() + 1), host(42, owner: geteuid() + 1)),
            (true, true, host(42, path: "/tmp/NotificationCenter"), host(42, path: "/tmp/NotificationCenter")),
            (true, true, host(1), host(1))
        ] {
            var values = [first, second]
            let result = await NotificationCenterRestart.run(confirmed: consent, installation: installed ? installation : nil,
                find: { values.removeFirst() }, terminate: { _ in Issue.record("Invalid target"); return -1 },
                pause: {}, reload: { Issue.record("Unexpected reload") })
            #expect(!result)
        }
    }

    @Test func rejectedRestartStopsImmediatelyWithoutRetryOrReload() async {
        var attempts = 0
        let result = await NotificationCenterRestart.run(confirmed: true, installation: installation,
            find: { self.host(41) }, terminate: { _ in attempts += 1; return -1 },
            pause: { Issue.record("Unexpected wait") }, reload: { Issue.record("Unexpected reload") })
        #expect(!result && attempts == 1)
    }

    @Test func restartWaitsForADifferentVerifiedInstanceAndNeverRetriesTheSignal() async {
        for replacement in [nil, host(45), host(46, path: "/tmp/NotificationCenter"), host(47, owner: geteuid() + 1)] {
            var signals: [pid_t] = []
            var reloads = 0
            var waits = 0
            let result = await NotificationCenterRestart.run(confirmed: true, installation: installation,
                find: { waits < 2 ? self.host(45) : replacement }, terminate: { signals.append($0); return 0 },
                pause: { waits += 1 }, reload: { reloads += 1 })
            #expect(!result && signals == [45] && reloads == 0 && waits == 20)
        }
        var signals: [pid_t] = []
        var reloaded = false
        var waits = 0
        let success = await NotificationCenterRestart.run(confirmed: true, installation: installation,
            find: { waits == 0 ? self.host(41) : (waits == 1 ? nil : self.host(42)) },
            terminate: { signals.append($0); return 0 }, pause: { waits += 1 }, reload: { reloaded = true })
        #expect(success && reloaded && signals == [41] && waits == 2)
    }
}
