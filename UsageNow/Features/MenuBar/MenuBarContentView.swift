import AppKit
import SwiftUI

/// The popover shown from the menu bar item.
struct MenuBarContentView: View {
    static let width: CGFloat = 360
    /// Keeps countdowns and "Updated … ago" current while the popover is open.
    private static let clockInterval: TimeInterval = 15

    let store: UsageStore
    var preferences: AppPreferences? = nil
    var providerPreferences: ProviderPreferences? = nil
    private var privacyMode: Bool { preferences?.privacyMode == true }
    var serviceHealth: ServiceHealthStore? = nil
    var navigation = SettingsNavigation()
    var accountSets: AccountSets? = nil
    var focusedSource: SourceKey? = nil
    var openOverviewOverride: (@MainActor () -> Void)? = nil
    /// Opens Settings where the environment's action can't: outside a
    /// SwiftUI scene, in the panel the global shortcut shows.
    var openSettingsOverride: (@MainActor () -> Void)?

    /// The providers' natural height, measured outside the scroll view so
    /// the popover can match it exactly while it fits on screen.
    @State private var providersHeight: CGFloat?

    @Environment(\.openSettings) private var openSettings
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        TimelineView(.periodic(from: .now, by: Self.clockInterval)) { context in
            VStack(spacing: 0) {
                PopoverHeaderView(
                    isRefreshing: store.isRefreshing,
                    onRefresh: refresh,
                    onOpenSettings: { showSettings(.general) }
                )
                HStack {
                    if let accountSets { AccountSetsPicker(sets: accountSets, privacyMode: privacyMode).controlSize(.small) }
                    Spacer()
                    if let preferences {
                        if preferences.notifiesAboutLimits && !privacyMode {
                            SnoozeMenu(preferences: preferences,
                                       states: store.states.filter { store.enabledProviders.contains($0.provider) },
                                       now: context.date, iconOnly: true)
                        }
                        Button { preferences.privacyMode.toggle() } label: {
                            Image(systemName: privacyMode ? "eye.slash.fill" : "eye")
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("Privacy Mode")
                        .accessibilityAddTraits(privacyMode ? .isSelected : [])
                        .help("Privacy Mode")
                    }
                    Button("Overview") {
                        NSApplication.shared.activate()
                        if let openOverviewOverride { openOverviewOverride() } else { openWindow(id: "overview") }
                    }.buttonStyle(.borderless)
                }.padding(.horizontal, 14).padding(.bottom, 8)
                Divider()
                content(now: context.date)
                Divider()
                PopoverFooterView(
                    lastRefreshAt: store.lastRefreshAt,
                    hasFailures: store.hasFailures,
                    now: context.date
                )
            }
        }
        .frame(width: Self.width)
        .background(Palette.popoverBackdrop)
    }

    /// The most the provider list may take before it scrolls: the screen's
    /// usable height, less the header, footer, and a margin below. With many
    /// providers and their charts, the popover would otherwise run off a
    /// small screen.
    private var maxProvidersHeight: CGFloat {
        let screen = NSScreen.main?.visibleFrame.height ?? 800
        return max(240, screen - 120)
    }

    @ViewBuilder
    private func content(now: Date) -> some View {
        switch store.content {
        case .loading:
            LoadingStateView()
        case .empty:
            EmptyStateView()
        case .noProvidersEnabled:
            NoProvidersEnabledView { showSettings(.providers) }
        case .providers(let states):
            let visible = accountSets?.displaying(states, enabled: store.enabledProviders) ?? states
            let sorted = providerPreferences?.pinsFirst(visible, id: \.provider) ?? visible
            let states = ProviderMenuBarReading.focusing(focusedSource, in: sorted)
            ScrollView(.vertical) {
                VStack(spacing: 0) {
                    if states.isEmpty {
                        VStack(spacing: 8) {
                            Text("No accounts in this set").font(.headline)
                            Button("Manage account sets") { showSettings(.providers) }
                        }.padding(24)
                    }
                    ForEach(states) { state in
                        ProviderUsageView(state: state.presented(privacyMode: privacyMode, among: store.states),
                                          now: now, serviceHealth: serviceHealth?.readings[state.provider],
                                          compact: preferences?.compactMode == true,
                                          providerPreferences: providerPreferences) {
                            Task { await store.refresh(sources: [state.id], trigger: .manual) }
                        }
                        if state.id != states.last?.id {
                            Divider().padding(.horizontal, 14)
                        }
                    }
                }
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { providersHeight = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
            // The content's own height, never the window's, decides this, so
            // a resize can't feed back into another one.
            .frame(height: providersHeight.map { min($0, maxProvidersHeight) })
        }
    }

    private func refresh() {
        Task { await store.refresh(trigger: .manual) }
    }

    private func showSettings(_ tab: SettingsTab) {
        navigation.tab = tab
        // A menu bar app isn't active by default; without this the
        // Settings window would open behind other apps.
        NSApplication.shared.activate()
        if let openSettingsOverride { openSettingsOverride() } else { openSettings() }
    }
}

#if DEBUG
#Preview("Normal") {
    MenuBarContentView(store: PreviewFixtures.store(codex: .normal, claude: .normal))
}

#Preview("High usage") {
    MenuBarContentView(store: PreviewFixtures.store(codex: .high, claude: .high))
}

#Preview("Critical usage") {
    MenuBarContentView(store: PreviewFixtures.store(codex: .critical, claude: .high))
}

#Preview("One provider") {
    MenuBarContentView(store: PreviewFixtures.store(codex: .normal, claude: .notInstalled))
}

#Preview("Loading") {
    MenuBarContentView(store: PreviewFixtures.loadingStore())
}

#Preview("Error, stale data") {
    MenuBarContentView(store: PreviewFixtures.errorStore())
}

#Preview("Weekly only") {
    MenuBarContentView(store: PreviewFixtures.weeklyOnlyStore())
}

#Preview("Limits unavailable") {
    MenuBarContentView(store: PreviewFixtures.store(codex: .unavailable, claude: .normal))
}

#Preview("Signed out") {
    MenuBarContentView(store: PreviewFixtures.store(codex: .normal, claude: .notAuthenticated))
}

#Preview("No providers installed") {
    MenuBarContentView(store: PreviewFixtures.store(codex: .notInstalled, claude: .notInstalled))
}

#Preview("No providers enabled") {
    MenuBarContentView(store: PreviewFixtures.noProvidersEnabledStore())
}

#Preview("Dark") {
    MenuBarContentView(store: PreviewFixtures.store(codex: .normal, claude: .normal))
        .preferredColorScheme(.dark)
}

#Preview("Light") {
    MenuBarContentView(store: PreviewFixtures.store(codex: .normal, claude: .normal))
        .preferredColorScheme(.light)
}
#endif
