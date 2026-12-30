import SwiftUI

struct MenuBarStyle: Codable, Equatable, Sendable {
    enum Size: Int, CaseIterable, Codable, Sendable {
        case small = 13, regular = 15, large = 17
    }
    var size: Size = .regular
    var highlightsLowUsage = false

    func warns(for reading: ProviderMenuBarReading) -> Bool {
        guard highlightsLowUsage, !reading.isStale, reading.mode != .icon else { return false }
        return [reading.usage, reading.secondary?.usage].contains { ($0?.level ?? .normal) >= .high }
    }
}

extension MenuBarChoice {
    /// Retain the selected account's freshness alongside its percentage.
    func statusReading(in states: [ProviderState], at now: Date) -> ProviderMenuBarReading? {
        guard mode != .iconOnly else { return nil }
        var best: ProviderMenuBarReading?
        for state in states {
            if let provider = mode.requiredProvider,
               state.provider != provider || state.account?.id != account { continue }
            guard state.snapshot?.status == .available else { continue }
            let reading = ProviderMenuBarReading(state: state, at: now)
            guard let usage = reading.usage, usage.value > (best?.usage?.value ?? -1) else { continue }
            best = reading
        }
        return best
    }
}

struct MenuBarValue: View {
    let text: String
    let low: Bool
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.isEnabled) private var enabled
    @Environment(\.backgroundProminence) private var prominence

    var displayText: String { (low ? "↓" : "") + text }

    func tint(in scheme: ColorScheme, contrast: ColorSchemeContrast, prominence: BackgroundProminence) -> Color {
        // Respect the system selection and increased-contrast foreground.
        guard low, contrast == .standard, prominence != .increased else { return .primary }
        return scheme == .dark ? Color(red: 1, green: 0.81, blue: 0.41) : Color(red: 0.61, green: 0.18, blue: 0)
    }

    var body: some View {
        // The glyph remains visible if macOS overrides the status item's tint.
        Text(verbatim: displayText)
            .font(.system(size: 11.5, weight: low ? .bold : .medium))
            .monospacedDigit()
            .foregroundStyle(enabled ? tint(in: scheme, contrast: contrast, prominence: prominence) : Color.primary)
            .accessibilityLabel(Text(verbatim: low ? String(localized: "Low remaining usage") + ", " + text : text))
    }
}
