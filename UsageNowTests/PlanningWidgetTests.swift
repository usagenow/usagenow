import Foundation
import Testing
@testable import UsageNow

struct PlanningWidgetTests {
    private let now = TestDates.noon

    private var snapshot: WidgetSnapshot {
        let personal = WidgetProviderSnapshot(provider: .codex, selectionID: "home", windows: [
            UsageWindow(kind: .weekly, usage: UsagePercentage(percent: 58), resetsAt: now.addingTimeInterval(3 * 86_400)),
            UsageWindow(kind: .fiveHour, usage: UsagePercentage(percent: 28), resetsAt: now.addingTimeInterval(5400))
        ], updatedAt: now)
        let work = WidgetProviderSnapshot(provider: .claudeCode, selectionID: "work", windows: [
            UsageWindow(kind: .fiveHour, usage: UsagePercentage(percent: 78), resetsAt: now.addingTimeInterval(2400))
        ], updatedAt: now)
        return WidgetSnapshot(generatedAt: now, state: .providers([personal, work]))
    }

    @Test func additiveKindsKeepInstalledWidgetAndSnapshotCompatible() throws {
        #expect(WidgetSnapshot.widgetKind == "UsageNowWidget")
        #expect(Set(WidgetSnapshot.widgetKinds).count == 3)
        let data = try JSONEncoder.widget.encode(snapshot)
        #expect(!String(decoding: data, as: UTF8.self).contains("quotaPaces"))
        #expect(!String(decoding: data, as: UTF8.self).contains("dailyAllowance"))
        #expect(snapshot.schemaVersion == 1)
    }

    @Test func sortsResetsAndSkipsElapsedWindows() {
        let rows = snapshot.planningRows(for: .resets, at: now)
        #expect(rows.map(\.provider.id) == ["work", "home", "home"])
        #expect(snapshot.planningRows(for: .resets, at: now.addingTimeInterval(2400)).count == 2)
        #expect(snapshot.planningRows(for: .resets, at: now.addingTimeInterval(4 * 86_400)).isEmpty)
        #expect(snapshot.planningRows(for: .allowance, at: now).first?.allowance?.percent == 14)
    }

    @Test func neverSwitchesSelectionsOrRevivesStaleAllowances() {
        var data = snapshot
        data.followedSelectionIDs = ["work"]
        #expect(data.selecting([]).planningRows(for: .allowance, at: now).isEmpty)
        #expect(data.selecting(["home"]).planningRows(for: .allowance, at: now).count == 1)
        #expect(data.selecting(["deleted"]).planningRows(for: .resets, at: now).isEmpty)
        #expect(data.planningRows(for: .allowance, at: now.addingTimeInterval(601)).isEmpty)
        #expect(data.planningRows(for: .allowance, at: now.addingTimeInterval(-1)).isEmpty)
        let serialized = data
        _ = data.planningRows(for: .resets, at: now)
        #expect(data == serialized)
    }

    @Test func perWindowFreshnessDrivesRedrawWithoutAnotherFetch() throws {
        var provider = try #require(snapshot.providers.first)
        provider.windows[0].observedAt = now.addingTimeInterval(-540)
        let saved = WidgetSnapshot(generatedAt: now, state: .providers([provider]))
        let redraw = now.addingTimeInterval(61)
        #expect(WidgetRefreshSchedule.entryDates(after: now, snapshot: saved).contains(redraw))
        #expect(saved.planningRows(for: .allowance, at: now).count == 1)
        #expect(saved.planningRows(for: .allowance, at: redraw).isEmpty)
    }
}
