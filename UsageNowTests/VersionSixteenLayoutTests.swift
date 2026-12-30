import AppKit
import SwiftUI
import Testing
import WidgetKit
@testable import UsageNow

@MainActor
struct VersionSixteenLayoutTests {
    private var folder: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "build/Previews/1.6.0", directoryHint: .isDirectory)
    }

    @Test func settingsAndHeatmapAcrossLanguagesAndThemes() throws {
        let suite = "Preview16.\(UUID())"
        let save = UserDefaults(suiteName: suite)!
        defer { save.removePersistentDomain(forName: suite) }
        let preferences = AppPreferences(defaults: save, languageDomain: nil)
        let providers = ProviderPreferences(defaults: save)
        let sets = AccountSets(defaults: save)
        let ids: [ProviderID] = [.codex, .claudeCode, .antigravity, .cursor]
        for provider in ProviderCatalog.availableIDs { providers.setEnabled(ids.contains(provider), for: provider) }
        providers.togglePin(.claudeCode)
        let now = Date.now
        var states = ids.map { ProviderState(provider: $0, snapshot: Fixtures.snapshot($0, at: now)) }
        states[1].snapshot?.quotaUnavailableReason = .signInExpired
        states[1].lastSuccessfulAt = now.addingTimeInterval(-1600)
        states[2].failure = RefreshFailure(message: "hidden", date: now, cause: .offline)
        states[3].failure = RefreshFailure(message: "hidden", date: now, retryAt: now.addingTimeInterval(120))
        preferences.menuBarItems = .init(layout: .providers, sources: states.map(\.id))
        preferences.menuBarItems.setMode(.both, for: states[0].id)
        preferences.menuBarItems.setMode(.reset, for: states[2].id)
        preferences.menuBarItems.setMode(.icon, for: states[3].id)
        preferences.menuBarStyle = .init(size: .large, highlightsLowUsage: true)
        let store = UsageStore(providers: [], enabledProviders: Set(ids), states: states, hasCompletedInitialLoad: true)
        let dates = ActivityPeriod(now: now, calendar: .current, days: 90).dayStarts
        let cells = dates.enumerated().map { index, date in
            let total = ActivityArchive.Total(tokens: Int64((index * 73) % 47) * 5462, requests: Int64(index % 31))
            return ActivityArchive.Cell(id: date, total: index % 13 == 0 ? .init() : total)
        }
        for language in AppLanguage.allCases where language != .system {
            for dark in [false, true] {
                let theme: NSAppearance.Name = dark ? .darkAqua : .aqua
                let dest = folder.appending(path: dark ? "dark" : "light")
                try FileManager.default.createDirectory(at: dest, withIntermediateDirectories: true)
                try autoreleasepool {
                    @MainActor func render(_ view: some View, _ name: String, _ height: CGFloat) throws {
                        try renderOffscreen(view.appLanguage(language), width: 510, height: height, appearance: theme,
                            to: dest.appending(path: "\(name)-\(language.rawValue).png"))
                    }
                    let map = UsageHeatmap(cells: cells, initialRange: 90).padding(18)
                    let host = NSHostingView(rootView: map.appLanguage(language).frame(width: 440)
                        .fixedSize(horizontal: false, vertical: true))
                    #expect(host.fittingSize.height <= 300)
                    try render(map, "heatmap", 281)
                    try render(UsageHeatmap(cells: cells).padding(18), "month", 281)
                    try render(MenuBarSettingsView(preferences: preferences, providerPreferences: providers,
                        store: store, accountSets: sets), "menubar", 640)
                    try render(ProvidersSettingsView(preferences: providers, accountSets: sets, accountStates: states,
                        healthStore: store), "providers", 640)
                    try render(ConnectionHealthSheet(store: store, makeReport: { "sample" }), "health", 480)
                }
            }
        }
    }

    @Test func fourStatusItemsIncludeANonColorCueAndFitTheMenuBar() throws {
        let now = Date.now
        let states = [ProviderID.codex, .claudeCode, .cursor, .antigravity].map {
            ProviderState(provider: $0, snapshot: Fixtures.snapshot($0, fiveHour: $0 == .codex ? 88 : 50, at: now))
        }
        let low = MenuBarValue(text: "12%", low: true)
        #expect(low.displayText == "↓12%")
        #expect(MenuBarValue(text: "50%", low: false).displayText == "50%")
        for scheme in [ColorScheme.light, .dark] {
            #expect(low.tint(in: scheme, contrast: .standard, prominence: .standard) != .primary)
            #expect(low.tint(in: scheme, contrast: .increased, prominence: .standard) == .primary)
            #expect(low.tint(in: scheme, contrast: .standard, prominence: .increased) == .primary)
        }
        let dest = folder.appending(path: "contrast")
        try FileManager.default.createDirectory(at: dest, withIntermediateDirectories: true)
        for size in MenuBarStyle.Size.allCases {
            let style = MenuBarStyle(size: size, highlightsLowUsage: true)
            let labels = HStack(spacing: 12) {
                ForEach(states) { state in
                    ProviderMenuBarReadingLabel(reading: ProviderMenuBarReading(state: state, at: now),
                        style: .remaining, now: now, appearance: style)
                }
            }.fixedSize()
            let view = NSHostingView(rootView: labels)
            #expect(view.fittingSize.height <= 22)
            let examples = VStack(spacing: 10) {
                labels
                // Offscreen windows are inactive. Only use increased prominence on
                // the active selection color, never on the inactive gray background.
                labels.padding(4).background(.selection, in: RoundedRectangle(cornerRadius: 5))
                labels.environment(\.backgroundProminence, .increased).padding(4)
                    .background(Color(nsColor: .selectedContentBackgroundColor), in: RoundedRectangle(cornerRadius: 5))
            }
            for theme in [NSAppearance.Name.aqua, .darkAqua] {
                try renderOffscreen(examples, width: 360, height: 124, appearance: theme,
                    to: dest.appending(path: "\(size.rawValue)-\(theme.rawValue).png"))
            }
        }
    }

    @Test func existingWidgetSelectionsSurviveAnUpgradeAndWake() async throws {
        // Fixed 1.5 wire payload. Do not encode with the new app before decoding it.
        let payload = Data("""
        {"schemaVersion":1,"generatedAt":"2026-10-10T12:00:00Z","followedSelectionIDs":["codex"],
         "state":{"providers":{"_0":[
          {"provider":"codex","windows":[]},
          {"provider":"codex","selectionID":"opaque-work","accountName":"Work",
           "updatedAt":"2026-10-10T11:59:00Z","windows":[
             {"kind":300,"usage":25,"resetsAt":"2026-10-10T13:00:00Z"},
             {"kind":10080,"usage":60,"resetsAt":"2026-10-14T12:00:00Z"}]}
         ]}}}
        """.utf8)
        let suite = "Upgrade16.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        func installation(_ build: String) -> WidgetInstallation {
            let app = URL(filePath: "/Applications/UsageNow.app")
            let ext = app.appending(path: "Contents/PlugIns/UsageNowWidget.appex")
            return .init(appURL: app, extensionURL: ext, executableURL: ext.appending(path: "Contents/MacOS/UsageNowWidget"), build: build)
        }
        defaults.set(installation("26").key, forKey: WidgetUpgradeRecovery.completedBuildKey)
        let old = try JSONDecoder.widget.decode(WidgetSnapshot.self, from: payload)
        let directory = try TemporaryDirectory()
        let store = WidgetSnapshotStore(directory: directory.url)
        try store.write(old)
        var repairs = 0
        var reloads = 0
        for _ in 0..<2 {
            await WidgetUpgradeRecovery(defaults: defaults).recover(installation: installation("27"),
                repair: { _ in repairs += 1; return true }, reload: { reloads += 1 }, pause: {})
        }
        #expect(repairs == 1 && reloads == 2)
        let saved = try #require(store.read())
        #expect(saved.selecting([]).providers.map(\.id) == ["codex"])
        let selected = saved.selecting(["opaque-work"])
        #expect(selected.providers.map(\.id) == ["opaque-work"])
        let now = old.generatedAt
        #expect(selected.providers.first?.updatedAt == now.addingTimeInterval(-60))
        #expect(selected.planningRows(for: .allowance, at: now).count == 1)
        #expect(selected.planningRows(for: .resets, at: now).count == 2)
        let wake = now.addingTimeInterval(3700)
        let stale = selected.asOf(wake)
        #expect(stale.providers.first?.isStale(at: wake) == true)
        #expect(stale.providers.first?.windows.first?.usage == nil)
        #expect(stale.planningRows(for: .allowance, at: wake).isEmpty)
        #expect(stale.planningRows(for: .resets, at: wake).count == 1)
        var restored = try #require(stale.providers.first)
        restored.updatedAt = wake
        let fresh = WidgetSnapshot(generatedAt: wake, state: .providers([restored]))
        #expect(fresh.needsReload(comparedTo: stale, at: wake))
        #expect(fresh.planningRows(for: .allowance, at: wake).count == 1)
        let dest = folder.appending(path: "widgets")
        try FileManager.default.createDirectory(at: dest, withIntermediateDirectories: true)
        let sizes: [(WidgetFamily, CGFloat, CGFloat, String)] = [
            (.systemSmall, 158, 158, "small"), (.systemMedium, 329, 158, "medium"), (.systemLarge, 329, 345, "large")
        ]
        for (family, width, height, name) in sizes {
            @ViewBuilder var regular: some View {
                switch family {
                case .systemSmall: SmallUsageWidgetView(providers: selected.providers, snapshot: selected, now: now)
                case .systemLarge: LargeUsageWidgetView(snapshot: selected, now: now)
                default: MediumUsageWidgetView(providers: selected.providers, snapshot: selected, now: now)
                }
            }
            try renderOffscreen(regular.padding(16), width: width, height: height, appearance: .aqua,
                                to: dest.appending(path: "usage-\(name).png"))
            for kind in PlanningWidgetKind.allCases {
                let view = PlanningWidgetView(kind: kind, snapshot: selected, now: now, family: family)
                try renderOffscreen(view.padding(16), width: width, height: height, appearance: .aqua,
                                    to: dest.appending(path: "\(kind)-\(name).png"))
            }
        }
    }
}
