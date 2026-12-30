import AppKit
import SwiftUI

/// The same source store backs every icon. The local clock only expires
/// displayed windows; it never polls a provider or reports activity.
struct ProviderMenuBarLabel: View {
    let source: SourceKey
    let store: UsageStore
    let preferences: AppPreferences
    let clock: MenuBarClock

    var body: some View {
        if let state = store.states.first(where: { $0.id == source }) {
            let now = clock.displayDate
            let visible = state.presented(privacyMode: preferences.privacyMode, among: store.states)
            ProviderMenuBarReadingLabel(reading: ProviderMenuBarReading(state: visible, at: now, mode: preferences.menuBarItems.mode(for: source)),
                style: preferences.usageAmountStyle, now: now, appearance: preferences.menuBarStyle)
        }
    }
}

struct ProviderMenuBarReadingLabel: View {
    let reading: ProviderMenuBarReading
    let style: UsageAmountStyle
    let now: Date
    var appearance = MenuBarStyle()

    var body: some View {
        HStack(spacing: 3) {
            ProviderMenuBarIcon(provider: reading.source.provider, size: appearance.size)
            if let text = reading.text(style: style, at: now) {
                MenuBarValue(text: text, low: appearance.warns(for: reading))
            }
            if reading.mode != .icon && reading.isStale {
                Image(systemName: "clock").font(.system(size: 8))
            }
        }
        .help(detail)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: detail))
    }

    private var detail: String {
        var parts = [reading.displayName]
        let windows = [reading.window, reading.secondary].compactMap { $0 }
        for window in windows {
            parts.append(window.accessibilityTitle)
            if let usage = window.usage { parts.append(style.accessibilityDescription(usage)) }
            if let reset = window.resetsAt {
                parts.append(ResetTimeFormatter().accessibleResetDescription(for: reset, now: now))
            }
        }
        if windows.isEmpty && !reading.source.provider.isOrganizationCostReport {
            parts.append(String(localized: "Usage limits unavailable"))
        }
        if appearance.warns(for: reading) { parts.append(String(localized: "Low remaining usage")) }
        if reading.isStale {
            parts.append(String(localized: "Stale data"))
            if let date = reading.updatedAt { parts.append(date.formatted(date: .abbreviated, time: .shortened)) }
        }
        return parts.joined(separator: " · ")
    }
}

/// MenuBarExtra extracts an NSImage from its label and can ignore SwiftUI
/// frame/resizable modifiers. Resize the actual image, not the surrounding view.
struct ProviderMenuBarIcon: View {
    let provider: ProviderID
    var size: MenuBarStyle.Size = .regular

    var body: some View {
        Image(nsImage: ProviderMenuBarArtwork.image(for: provider, size: size))
            .renderingMode(.template)
            .accessibilityHidden(true)
    }
}

@MainActor
enum ProviderMenuBarArtwork {
    static let size = NSSize(width: 15, height: 15)
    private static var images: [MenuBarStyle.Size: [ProviderID: NSImage]] = [:]
    private static var brand: [MenuBarStyle.Size: NSImage] = [:]

    static func brandImage(size: MenuBarStyle.Size) -> NSImage? {
        if let existing = brand[size] { return existing }
        guard let source = NSImage(named: "MenuBarIcon"), let result = source.copy() as? NSImage else { return nil }
        let scale = CGFloat(size.rawValue) / 15
        result.size = NSSize(width: source.size.width * scale, height: source.size.height * scale)
        result.isTemplate = true
        brand[size] = result
        return result
    }

    static func image(for provider: ProviderID, size preset: MenuBarStyle.Size = .regular) -> NSImage {
        if let image = images[preset]?[provider] { return image }
        let size = NSSize(width: CGFloat(preset.rawValue), height: CGFloat(preset.rawValue))
        let definition = ProviderCatalog.definition(for: provider)
        let source: NSImage?
        if provider == .antigravity {
            // The older color PNG has an opaque white background. Use the
            // official transparent single-color mark for this template image.
            source = NSImage(named: "AntigravityMenuBarIcon")
        } else if let name = definition.logoAssetName, provider != .minimax {
            source = NSImage(named: name)
        } else {
            source = NSImage(systemSymbolName: definition.symbolName, accessibilityDescription: nil)
        }
        let original = source ?? NSImage(systemSymbolName: "circle.dashed", accessibilityDescription: nil)!
        let originalSize = original.size
        let scale = min(size.width / max(1, originalSize.width), size.height / max(1, originalSize.height))
        let drawingSize = NSSize(width: originalSize.width * scale, height: originalSize.height * scale)
        let image = NSImage(size: size, flipped: false) { bounds in
            let rect = NSRect(x: bounds.midX - drawingSize.width / 2, y: bounds.midY - drawingSize.height / 2,
                width: drawingSize.width, height: drawingSize.height)
            original.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1)
            return true
        }
        image.isTemplate = true
        images[preset, default: [:]][provider] = image
        return image
    }
}
