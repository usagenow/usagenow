import AppKit
import SwiftUI
import Testing
@testable import UsageNow

@MainActor
struct VersionFourteenLayoutTests {
    @Test func compactHistoryHealthAndLinkedWidgetsRender() throws {
        let destination = URL(filePath: "/private/tmp/usagenow-1.4-ui", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        let now = Date.now
        let states = [
            ProviderState(provider: .codex, snapshot: Fixtures.snapshot(.codex, fiveHour: 25, weekly: 46, at: now)),
            ProviderState(provider: .claudeCode, snapshot: Fixtures.snapshot(.claudeCode, fiveHour: 86, at: now)),
            ProviderState(provider: .v0, snapshot: ProviderSnapshot(provider: .v0, status: .available, windows: [
                UsageWindow(kind: .monthly, usage: UsagePercentage(percent: 29), resetsAt: now.addingTimeInterval(900_000))
            ], updatedAt: now)),
            ProviderState(provider: .openrouter, snapshot: ProviderSnapshot(provider: .openrouter, status: .available,
                balance: AccountBalance(currency: "USD", remaining: 28), updatedAt: now)),
            ProviderState(provider: .cursor, snapshot: .notAuthenticated(.cursor, at: now))
        ]
        let enabled = Set(states.map(\.provider))
        let store = UsageStore(providers: [], enabledProviders: enabled, states: states, hasCompletedInitialLoad: true)
        let history = QuotaHistory()
        for day in (0..<30).reversed() where day != 3 && day != 6 {
            let date = try #require(Calendar.current.date(byAdding: .day, value: -day, to: now))
            _ = history.observe(Fixtures.snapshot(.codex, fiveHour: Double(90 - (day % 7) * 11), at: date), at: date)
        }
        let series = history.series(for: states[0].id, period: .month, at: now)
        let snapshot = WidgetSnapshotWriter.makeSnapshot(states: states, enabledProviders: enabled, generatedAt: now)
        let compact = VStack(spacing: 0) {
            ForEach(states) { state in
                ProviderUsageView(state: state, now: now, compact: true) {}
                Divider()
            }
        }
        let linked = MediumUsageWidgetView(providers: snapshot.providers, snapshot: snapshot, now: now).padding()
        for language in [AppLanguage.en, .ru, .he] {
            for dark in [false, true] {
                let suffix = language.rawValue + (dark ? "-dark" : "-light") + ".png"
                let appearance: NSAppearance.Name = dark ? .darkAqua : .aqua
                let chart = QuotaHistoryView(series: series, period: .month, now: now, isExpanded: true).padding().frame(width: 500, height: 250)
                try renderOffscreen(compact.appLanguage(language), width: 360, height: 295, appearance: appearance,
                    to: destination.appending(path: "compact-" + suffix))
                try renderOffscreen(chart.appLanguage(language), width: 500, height: 250, appearance: appearance,
                    to: destination.appending(path: "quota-" + suffix))
                try renderOffscreen(ConnectionHealthSheet(store: store).appLanguage(language), width: 540, height: 480,
                    appearance: appearance, to: destination.appending(path: "health-" + suffix))
                try renderOffscreen(linked.appLanguage(language), width: 344, height: 164, appearance: appearance,
                    to: destination.appending(path: "medium-" + suffix))
            }
        }
    }
}
