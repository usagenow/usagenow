import SwiftUI

struct MenuBarStyleSettings: View {
    @Bindable var preferences: AppPreferences
    let store: UsageStore?
    let sets: AccountSets?

    var body: some View {
        Section {
            HStack {
                Text("Example").foregroundStyle(.secondary)
                Spacer(minLength: 6)
                ViewThatFits(in: .horizontal) {
                    example
                    ScrollView(.horizontal) { example }.scrollIndicators(.hidden)
                }
                Spacer(minLength: 6)
                Button {
                    preferences.menuBarStyle = MenuBarStyle()
                } label: {
                    Label("Reset style", systemImage: "arrow.counterclockwise").labelStyle(.iconOnly)
                }
                .help("Reset style").disabled(preferences.menuBarStyle == MenuBarStyle())
            }
            Picker("Icon size", selection: $preferences.menuBarStyle.size) {
                ForEach(MenuBarStyle.Size.allCases, id: \.self) { size in
                    Text(verbatim: "\(size.rawValue) pt").tag(size)
                }
            }.pickerStyle(.segmented)
            Toggle("Highlight 15% or less remaining", isOn: $preferences.menuBarStyle.highlightsLowUsage)
        }
    }

    private var example: some View {
        let items = preferences.menuBarItems
        let now = Date.now
        let sources = store.map { items.visibleSources(in: $0.states, enabled: $0.enabledProviders, set: sets?.active) }
            ?? (items.layout == .providers ? items.sources : [])
        return HStack(spacing: 12) {
            if sources.isEmpty {
                if let brand = ProviderMenuBarArtwork.brandImage(size: preferences.menuBarStyle.size) {
                    Image(nsImage: brand).renderingMode(.template)
                }
                let choice = store.flatMap { store in
                    sets?.menuBarChoice(fallback: preferences.menuBarChoice, states: store.states, enabled: store.enabledProviders)
                } ?? preferences.menuBarChoice
                if choice.mode != .iconOnly, let usage = UsagePercentage(percent: 88) {
                    MenuBarValue(text: preferences.usageAmountStyle.percent(usage),
                                 low: preferences.menuBarStyle.highlightsLowUsage)
                }
            } else {
                ForEach(sources, id: \.self) { key in
                    let used = key == sources.first ? 88.0 : 35.0
                    let sample = ProviderSnapshot(provider: key.provider, status: .available, windows: [
                        UsageWindow(kind: .fiveHour, usage: UsagePercentage(percent: used), resetsAt: now.addingTimeInterval(5400)),
                        UsageWindow(kind: .weekly, usage: UsagePercentage(percent: used - 2), resetsAt: now.addingTimeInterval(144000))
                    ], updatedAt: now)
                    let state = ProviderState(provider: key.provider, snapshot: sample)
                    ProviderMenuBarReadingLabel(
                        reading: ProviderMenuBarReading(state: state, at: now, mode: items.mode(for: key)),
                        style: preferences.usageAmountStyle, now: now, appearance: preferences.menuBarStyle)
                }
            }
        }.fixedSize(horizontal: true, vertical: false).frame(height: 22)
    }
}
