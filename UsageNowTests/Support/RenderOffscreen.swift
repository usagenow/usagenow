import AppKit
import SwiftUI
import Testing

@MainActor
func renderOffscreen(_ view: some View, width: CGFloat, height: CGFloat, appearance: NSAppearance.Name, to url: URL) throws {
    let host = NSHostingView(rootView: view.environment(\.colorScheme, appearance == .darkAqua ? .dark : .light)
        .background(Color(nsColor: .windowBackgroundColor)))
    host.appearance = NSAppearance(named: appearance)
    host.frame = NSRect(x: 0, y: 0, width: width, height: height)
    let window = NSWindow(contentRect: host.frame, styleMask: [.titled], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = host
    defer {
        window.contentView = nil
        window.close()
    }
    // Native List content needs a window to complete its layout. The
    // test window is never ordered onscreen and reads only fixtures.
    RunLoop.current.run(until: Date().addingTimeInterval(0.05))
    host.layoutSubtreeIfNeeded()
    let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
    host.cacheDisplay(in: host.bounds, to: bitmap)
    let image = try #require(bitmap.representation(using: .png, properties: [:]))
    #expect(image.count > 1500)
    try image.write(to: url)
}
