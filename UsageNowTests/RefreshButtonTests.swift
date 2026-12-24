import AppKit
import SwiftUI
import Testing
@testable import UsageNow

@MainActor
struct RefreshButtonTests {
    /// A popover stays mounted while its window is closed, so an animation
    /// that outlives the refresh keeps laying it out until the app quits.
    @Test func stopsLayingOutOnceARefreshEnds() async throws {
        let host = LayoutCountingHost(rootView: RefreshButton(isRefreshing: false) {})
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 60, height: 60),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        defer { window.close() }
        try await Task.sleep(for: .milliseconds(100))

        for _ in 1...2 {
            host.rootView = RefreshButton(isRefreshing: true) {}
            // Outlast the 0.25 s fade, so only the sweeping arc is left moving.
            try await Task.sleep(for: .milliseconds(600))
            let refreshing = host.layoutCount
            #expect(try await eventually { host.layoutCount >= refreshing + 5 },
                    "The arc should sweep while a refresh runs")

            host.rootView = RefreshButton(isRefreshing: false) {}
            #expect(try await eventually {
                let count = host.layoutCount
                try await Task.sleep(for: .milliseconds(500))
                return host.layoutCount == count
            }, "The button should come to rest after a refresh")
        }
    }

    private func eventually(_ condition: () async throws -> Bool) async throws -> Bool {
        let deadline = ContinuousClock.now + .seconds(5)
        while ContinuousClock.now < deadline {
            if try await condition() { return true }
            try await Task.sleep(for: .milliseconds(50))
        }
        return false
    }
}

private final class LayoutCountingHost: NSHostingView<RefreshButton> {
    private(set) var layoutCount = 0

    override func layout() {
        layoutCount += 1
        super.layout()
    }
}
