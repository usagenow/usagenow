import AppKit
import SwiftUI
import Testing
@testable import UsageNow

@MainActor
struct WidgetSupportLayoutTests {
    @Test func diagnosticSheetFitsEveryLanguageInBothThemes() throws {
        let directory = try TemporaryDirectory()
        let installation = WidgetInstallation(appURL: directory.url, extensionURL: directory.url,
                                              executableURL: directory.url, build: "fixture")
        let support = WidgetSupport(recovery: WidgetUpgradeRecovery(installation: installation),
                                    store: .init(directory: directory.url)) { Issue.record("Unexpected repair"); return false }
        let diagnostics = WidgetDiagnostics(placement: .added, data: .reading(.now.addingTimeInterval(-120)))
        let output = URL(filePath: "/private/tmp/usagenow-1.4-ui", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        for language in AppLanguage.allCases where language != .system {
            for dark in [false, true] {
                let sheet = WidgetDiagnosticsSheet(support: support, diagnostics: diagnostics, outcome: .requested)
                    .appLanguage(language)
                    .environment(\.colorScheme, dark ? .dark : .light)
                    .background(Color(nsColor: .windowBackgroundColor))
                let host = NSHostingView(rootView: sheet)
                host.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                let size = host.fittingSize
                #expect(size.width <= 480 && size.height > 200 && size.height < 620)
                host.frame = NSRect(origin: .zero, size: size)
                host.layoutSubtreeIfNeeded()
                let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
                host.cacheDisplay(in: host.bounds, to: bitmap)
                let image = try #require(bitmap.representation(using: .png, properties: [:]))
                let name = language.rawValue + (dark ? "-dark.png" : "-light.png")
                try image.write(to: output.appending(path: name), options: .atomic)
            }
        }
    }
}
