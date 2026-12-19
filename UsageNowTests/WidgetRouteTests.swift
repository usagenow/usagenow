import Foundation
import Testing
@testable import UsageNow

@MainActor
struct WidgetRouteTests {
    @Test func routesToExactEnabledAccountWithoutExposingNamesOrLocalIdentifiers() throws {
        let now = TestDates.noon
        let first = ProviderState(provider: .codex, snapshot: Fixtures.snapshot(.codex, at: now))
        let second = ProviderState(provider: .codex, account: AccountTag(id: "local-uuid", name: "Secret label"), snapshot: first.snapshot)
        let states = [first, second]
        let widget = WidgetSnapshotWriter.makeSnapshot(states: states, enabledProviders: [.codex], generatedAt: now, privacyMode: true)
        let provider = try #require(widget.providers.last)
        let url = WidgetRoute.destination(for: provider)
        #expect(!url.absoluteString.contains("local-uuid"))
        #expect(!url.absoluteString.contains("Secret"))
        let id = try #require(WidgetRoute(url: url)?.selectionID)
        #expect(id == WidgetSnapshotWriter.selectionID(for: second))
        #expect(OverviewView.destination(id, among: states, enabled: [.codex])?.id == second.id)
        #expect(OverviewView.destination(id, among: [first], enabled: [.codex]) == nil)
        #expect(OverviewView.destination(id, among: states, enabled: []) == nil)
        let mainURL = WidgetRoute.destination(for: try #require(widget.providers.first))
        #expect(WidgetRoute(url: mainURL)?.selectionID == "codex")
        #expect(WidgetRoute(url: WidgetRoute.base) != nil)
        #expect(WidgetRoute(url: WidgetRoute.base)?.selectionID == nil)
    }

    @Test func legacyLabelsAndMalformedRoutesDoNotSelectAnAccount() throws {
        let state = ProviderState(provider: .claudeCode, snapshot: Fixtures.snapshot(.claudeCode, at: .now))
        let widget = WidgetSnapshotWriter.makeSnapshot(states: [state], enabledProviders: [.claudeCode], generatedAt: .now)
        var provider = try #require(widget.providers.first)
        provider.accountName = "Confidential"
        provider.selectionID = nil
        #expect(WidgetRoute.destination(for: provider) == WidgetRoute.base)
        for wrong in ["codex", "claudeCode:Account", "../settings", "claudeCode:" + String(repeating: "z", count: 64)] {
            provider.selectionID = wrong
            #expect(WidgetRoute.destination(for: provider) == WidgetRoute.base)
        }
        for path in ["/unlisted", "/codex?refresh=true", "/codex#key", "/codex%2Fwork", "/codex/extra", "/claudeCode:1234"] {
            let url = try #require(URL(string: WidgetRoute.base.absoluteString + path))
            #expect(WidgetRoute(url: url) == nil)
        }
        #expect(WidgetRoute(url: URL(string: "https://overview/codex")!) == nil)
    }
}
