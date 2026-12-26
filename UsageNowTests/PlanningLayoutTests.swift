import AppKit
import SwiftUI
import Testing
import WidgetKit
@testable import UsageNow

@MainActor
struct PlanningLayoutTests {
    private let now = Date()
    private let sizes: [(WidgetFamily, CGFloat, CGFloat, String)] = [
        (.systemSmall, 126, 126, "small"), (.systemMedium, 297, 126, "medium"), (.systemLarge, 297, 313, "large")
    ]

    private func sources() -> [ProviderState] {
        let providers: [ProviderID] = [.codex, .claudeCode, .cursor, .copilot, .windsurf]
        let history = QuotaHistory()
        return providers.enumerated().map { index, provider in
            let tag = index == 1 ? AccountTag(id: "local-example", name: "Studio") : nil
            var state = ProviderState(provider: provider, account: tag)
            for offset in [2, 1, 0] {
                let date = now.addingTimeInterval(-Double(offset * 600))
                let windows = [
                    UsageWindow(kind: .fiveHour, usage: UsagePercentage(percent: Double(70 - index * 8 - offset * 10)),
                                resetsAt: now.addingTimeInterval(5400 + Double(1200 * index))),
                    UsageWindow(kind: .weekly, usage: UsagePercentage(percent: Double(58 + index * 7)),
                                resetsAt: now.addingTimeInterval(3 * 86_400 + Double(index * 1800)))
                ]
                let snapshot = ProviderSnapshot(provider: provider, status: .available, windows: windows,
                                                updatedAt: date, account: tag)
                state.snapshot = snapshot
                state.quotaPaces = history.observe(snapshot, at: date)
            }
            return state
        }
    }

    private func snapshot(_ sources: [ProviderState]) -> WidgetSnapshot {
        WidgetSnapshotWriter.makeSnapshot(states: sources, enabledProviders: Set(sources.map(\.provider)), generatedAt: now)
    }

    @Test func bothVariantsFitAllFamiliesAndLanguages() {
        let data = snapshot(sources())
        for language in AppLanguage.allCases where language != .system {
            for (family, width, height, name) in sizes {
                for kind in PlanningWidgetKind.allCases {
                    let content = PlanningWidgetView(kind: kind, snapshot: data, now: now, family: family)
                        .appLanguage(language).frame(width: width).fixedSize(horizontal: false, vertical: true)
                    let host = NSHostingView(rootView: content)
                    let fit = host.fittingSize
                    #expect(fit.height <= height, "\(language) \(name) \(kind) needs \(fit.height) pt")
                }
            }
        }
    }

    @Test func renderPlanningExamples() throws {
        let states = sources()
        let selected = try #require(states.first)
        let data = snapshot(states)
        let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "build/Previews/1.5.0", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // Set TEST_RUNNER_USAGENOW_LAYOUT_MATRIX=1 for the full release review.
        let full = ProcessInfo.processInfo.environment["USAGENOW_LAYOUT_MATRIX"] == "1"
        let languages = full ? AppLanguage.allCases.filter { $0 != .system } : [.en, .ru, .de, .he]
        for language in languages {
            let preferred: NSAppearance.Name = language == .en || language == .he ? .aqua : .darkAqua
            for theme in full ? [NSAppearance.Name.aqua, .darkAqua] : [preferred] {
                let destination = full ? folder.appending(path: theme == .aqua ? "light" : "dark") : folder
                try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
                try autoreleasepool {
                    try renderExamples(sources: states, selected: selected, data: data, language: language,
                                       theme: theme, folder: destination)
                }
            }
        }
    }

    private func renderExamples(sources states: [ProviderState], selected: ProviderState, data: WidgetSnapshot,
                                language: AppLanguage, theme: NSAppearance.Name, folder: URL) throws {
        for (family, width, height, name) in sizes {
            for kind in PlanningWidgetKind.allCases {
                let view = PlanningWidgetView(kind: kind, snapshot: data, now: now, family: family)
                    .appLanguage(language).padding(16)
                try renderOffscreen(view, width: width + 32, height: height + 32, appearance: theme,
                                    to: folder.appending(path: "\(kind)-\(name)-\(language.rawValue).png"))
            }
        }
        let compare = AccountComparisonView(comparison: AccountComparison(states: states, now: now), select: { _ in })
            .appLanguage(language).padding(18)
        try renderOffscreen(compare, width: 530, height: 400, appearance: theme,
                            to: folder.appending(path: "comparison-\(language.rawValue).png"))
        let menu = ProviderUsageView(state: selected, now: now, onRetry: {})
            .appLanguage(language)
        try renderOffscreen(menu, width: 340, height: 224, appearance: theme,
                            to: folder.appending(path: "forecast-\(language.rawValue).png"))
    }
}
