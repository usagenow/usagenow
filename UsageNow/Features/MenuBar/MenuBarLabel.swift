import AppKit
import SwiftUI

/// The item shown in the system menu bar.
struct MenuBarLabel: View {

    let clock: MenuBarClock
    let preferences: AppPreferences
    let store: UsageStore
    var accountSets: AccountSets? = nil

    var body: some View {
        let choice = accountSets?.menuBarChoice(fallback: preferences.menuBarChoice, states: store.states, enabled: store.enabledProviders) ?? preferences.menuBarChoice
        let states = accountSets?.displaying(store.states, enabled: store.enabledProviders) ?? store.states.filter { store.enabledProviders.contains($0.provider) }
        if choice.mode != .iconOnly, let reading = choice.statusReading(in: states, at: clock.displayDate),
           let usage = reading.usage {
            HStack(spacing: 3) {
                icon
                // Left or used, matching the popover. Set a size rather than
                // taking the default: the menu bar's own font is larger than
                // the glyphs around it, so an unsized number sticks out.
                MenuBarValue(text: preferences.usageAmountStyle.percent(usage),
                             low: preferences.menuBarStyle.warns(for: reading))
            }
        } else {
            icon
        }
    }

    @ViewBuilder
    private var icon: some View {
        Group {
            if let image = ProviderMenuBarArtwork.brandImage(size: preferences.menuBarStyle.size) {
                Image(nsImage: image)
                    .renderingMode(.template)
            } else {
                Image(systemName: "chart.bar.fill")
            }
        }
        .accessibilityLabel(Text(verbatim: AppInfo.name))
    }
}
