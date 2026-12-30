import AppKit
import SwiftUI

enum SettingsTab: Hashable, Sendable, CaseIterable {
    case general
    case providers
    case menuBar
    case notifications
    case privacy
    case about

    /// The tab's title in the toolbar, as the language UsageNow runs in has it.
    var title: String {
        switch self {
        case .general: String(localized: "General")
        case .providers: String(localized: "Providers")
        case .menuBar: String(localized: "Menu Bar")
        case .notifications: String(localized: "Notifications")
        case .privacy: String(localized: "Privacy")
        case .about: String(localized: "About")
        }
    }
}

struct SettingsView: View {
    /// Wide enough for every tab's title in the toolbar. When they don't
    /// fit, macOS moves the last tabs into an overflow menu, where Settings
    /// tabs can't be chosen — Russian, French, and Spanish titles are longer
    /// than 480 points allow.
    static let width: CGFloat = toolbarWidth(for: SettingsTab.allCases.map(\.title))

    /// The narrowest width that fits these toolbar titles, and never less
    /// than 480.
    static func toolbarWidth(for titles: [String]) -> CGFloat {
        let font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        // Each toolbar item pads its title and is never narrower than its
        // icon; the window keeps a margin on each side for the items.
        let items = titles.map { max(($0 as NSString).size(withAttributes: [.font: font]).width + 16, 52) }
        return max(480, (items.reduce(0, +) + 80).rounded(.up))
    }

    @Bindable var preferences: AppPreferences
    let providerPreferences: ProviderPreferences
    let analyticsPreferences: AnalyticsPreferences
    let launchAtLogin: LaunchAtLogin
    let updates: UpdateController
    let store: UsageStore
    let limitNotifier: LimitNotifier
    var widgetSupport: WidgetSupport?
    var accountSets: AccountSets? = nil
    var hotKey: GlobalHotKey = .shared
    /// Asks an experimental limits source to try again, keychain included.
    let retryLimits: (ProviderID) -> Void
    var connections: ProviderConnections?
    var setAPIKey: (String?, ProviderID, String?) async throws -> Void = { _, _, _ in }
    var removeAccount: (ProviderAccount) async throws -> Void = { _ in }
    @Bindable var navigation: SettingsNavigation

    var body: some View {
        TabView(selection: $navigation.tab) {
            Tab("General", systemImage: "gearshape", value: SettingsTab.general) {
                GeneralSettingsView(
                    preferences: preferences,
                    providerPreferences: providerPreferences,
                    launchAtLogin: launchAtLogin,
                    updates: updates,
                    store: store,
                    widgetSupport: widgetSupport,
                    retryLimits: retryLimits
                )
            }
            Tab("Providers", systemImage: "circle.hexagongrid", value: SettingsTab.providers) {
                sensitiveSettings {
                    ProvidersSettingsView(
                        preferences: providerPreferences,
                        accountSets: accountSets,
                        accountStates: store.states,
                        healthStore: store,
                        makeReport: makeReport,
                        connections: connections,
                        setAPIKey: setAPIKey,
                        removeAccount: removeAccount
                    )
                }
            }
            Tab("Menu Bar", systemImage: "menubar.rectangle", value: SettingsTab.menuBar) {
                sensitiveSettings {
                    MenuBarSettingsView(preferences: preferences, providerPreferences: providerPreferences,
                        store: store, accountSets: accountSets, hotKey: hotKey)
                }
            }
            Tab("Notifications", systemImage: "bell", value: SettingsTab.notifications) {
                sensitiveSettings {
                    NotificationsSettingsView(preferences: preferences, notifier: limitNotifier, enabledProviders: providerPreferences.enabledProviders,
                        accountStates: store.states.filter { store.enabledProviders.contains($0.provider) })
                }
            }
            Tab("Privacy", systemImage: "hand.raised", value: SettingsTab.privacy) {
                PrivacySettingsView(analyticsPreferences: analyticsPreferences, privacyMode: $preferences.privacyMode)
            }
            Tab("About", systemImage: "info.circle", value: SettingsTab.about) {
                AboutSettingsView(makeReport: makeReport)
            }
        }
        .frame(width: Self.width)
        .task(id: connectedSources) { await connections?.refresh(connectedSources) }
    }

    @ViewBuilder private func sensitiveSettings<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        if preferences.privacyMode {
            ContentUnavailableView {
                Label("Privacy Mode", systemImage: "eye.slash")
            } actions: {
                Button("Turn off Privacy Mode") { preferences.privacyMode = false }
            }
            .frame(minHeight: 280)
        } else {
            content()
        }
    }

    private var connectedSources: Set<SourceKey> {
        let providers = providerPreferences.enabledProviders.filter { ProviderCatalog.definition(for: $0).apiKey != nil }
        return Set(providers.map { SourceKey(provider: $0) } + providerPreferences.accounts
            .filter { providers.contains($0.provider) }
            .map { SourceKey(provider: $0.provider, account: $0.id) })
    }

    private func makeReport() -> String {
        DiagnosticReport.make(
            states: store.states,
            order: providerPreferences.pinsFirst(providerPreferences.order, id: \.self),
            enabled: providerPreferences.enabledProviders,
            hasAPIKey: { connections?.saved.contains(SourceKey(provider: $0)) == true },
            settings: DiagnosticReport.Settings(
                appearance: preferences.appearance.rawValue,
                usageAmountStyle: preferences.usageAmountStyle.rawValue,
                showsActivityHistory: preferences.showsActivityHistory,
                refreshInterval: "\(preferences.refreshInterval.rawValue)s",
                // Whether an added account is shown, never which.
                menuBarDisplayMode: preferences.menuBarDisplayMode.rawValue
                    + (preferences.menuBarAccount != nil ? " (added account)" : ""),
                fetchClaudeUsageLimits: preferences.fetchClaudeUsageLimits,
                notifiesAboutLimits: preferences.notifiesAboutLimits,
                hasPopoverShortcut: preferences.popoverShortcut != nil,
                language: preferences.language.rawValue
            )
        )
    }
}

struct GeneralSettingsView: View {
    @Environment(\.openWindow) private var openWindow
    @Bindable var preferences: AppPreferences
    let providerPreferences: ProviderPreferences
    let launchAtLogin: LaunchAtLogin
    @Bindable var updates: UpdateController
    let store: UsageStore
    var widgetSupport: WidgetSupport?
    let retryLimits: (ProviderID) -> Void
    @State private var showsWidgetDiagnostics = false

    /// Why a provider's quota is missing right now, if it is.
    private func quotaIssue(_ provider: ProviderID) -> QuotaUnavailableReason? {
        store.states.first { $0.provider == provider && $0.account == nil }?.snapshot?.quotaUnavailableReason
    }

    var body: some View {
        Form {
            Section {
                Toggle("Launch UsageNow at login", isOn: Binding(
                    get: { launchAtLogin.isEnabled },
                    set: { launchAtLogin.setEnabled($0) }
                ))
                if launchAtLogin.requiresApproval {
                    LabeledContent {
                        Button("Open Login Items…") { launchAtLogin.openSystemSettings() }
                    } label: {
                        Text("Allow UsageNow in System Settings to finish setup.")
                            .foregroundStyle(.secondary)
                    }
                }
                if let message = launchAtLogin.errorMessage {
                    Text(message)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }

            Section {
                Toggle("Check for updates automatically", isOn: Binding(
                    get: { updates.checksAutomatically },
                    set: { updates.checksAutomatically = $0 }
                ))
                .disabled(!updates.isSupported)
                LabeledContent {
                    Button("Check Now") { updates.checkForUpdates() }
                        .disabled(!updates.canCheckForUpdates)
                } label: {
                    Text(updates.lastCheckedDescription)
                        .foregroundStyle(.secondary)
                }
            } footer: {
                if !updates.isSupported {
                    Text("This build can't update itself: it wasn't made by the release process, which is what signs an update.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                } else {
                    Text("UsageNow installs an update only when it's signed with the UsageNow update key. Checking sends no information about you.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }

            Section {
                Picker("Appearance", selection: $preferences.appearance) {
                    ForEach(AppAppearance.allCases) { appearance in
                        Text(appearance.title).tag(appearance)
                    }
                }
                .pickerStyle(.segmented)
            }

            Section {
                Picker("Language", selection: $preferences.language) {
                    Text("System").tag(AppLanguage.system)
                    Divider()
                    ForEach(AppLanguage.allCases.filter { $0 != .system }) { language in
                        Text(verbatim: language.nativeName ?? language.rawValue).tag(language)
                    }
                }
                if preferences.language != preferences.languageAtLaunch {
                    HStack {
                        Text("UsageNow switches language when it restarts.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                        Spacer(minLength: 8)
                        Button("Restart Now") { AppRelauncher.relaunch() }
                            .controlSize(.small)
                    }
                }
            }

            Section {
                Picker("Show limits as", selection: $preferences.usageAmountStyle) {
                    ForEach(UsageAmountStyle.allCases, id: \.self) { style in
                        Text(style.title).tag(style)
                    }
                }
                .pickerStyle(.segmented)
            } footer: {
                Text("Applies to the popover, the menu bar, and the widget.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            Section {
                Toggle(isOn: $preferences.showsActivityHistory) {
                    Text("Show the last 30 days")
                    Text("A chart of daily activity under each provider in the menu bar window. Turn it off to keep the window short.")
                }
            }

            Section {
                Picker("Refresh interval", selection: $preferences.refreshInterval) {
                    ForEach(RefreshInterval.allCases) { interval in
                        Text(interval.title).tag(interval)
                    }
                }
            } footer: {
                Text(preferences.refreshInterval == .adaptive
                     ? "Adaptive refresh follows each account, network availability, power mode and screen lock. Server cooldowns always apply."
                     : "UsageNow also checks for new usage when you open it.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            if let widgetSupport {
                Section {
                    LabeledContent("Widget") {
                        Button("Check and Repair…") { showsWidgetDiagnostics = true }
                    }
                }
                .sheet(isPresented: $showsWidgetDiagnostics) {
                    WidgetDiagnosticsSheet(support: widgetSupport)
                }
            }

            Section {
                Toggle(isOn: $preferences.showsServiceStatus) {
                    Text("Show service incidents")
                    Text("Periodically check public OpenAI, Claude, Cursor and GitHub Copilot status pages. No account or usage data is sent. Service status does not diagnose your connection.")
                }
            }

            Section {
                Button("Open Setup…") { openWindow(id: "setup") }
                CLISettingsView()
            }

            // Only meaningful while Claude Code is tracked at all.
            if providerPreferences.isEnabled(.claudeCode) {
                Section {
                    Toggle(isOn: $preferences.fetchClaudeUsageLimits) {
                    Text("Fetch Claude usage limits")
                        Text("Fetch current Claude Code subscription limits directly from Anthropic using your existing Claude Code sign-in. This uses an undocumented Anthropic endpoint and may stop working without notice.")
                    }
                    if preferences.fetchClaudeUsageLimits, let issue = quotaIssue(.claudeCode) {
                        retryRow(issue, provider: .claudeCode)
                    }
                    if preferences.fetchClaudeUsageLimits {
                        ClaudeLimitsAccountsView(preferences: preferences, accounts: providerPreferences.accounts(for: .claudeCode))
                    }
                } header: {
                    Text("Claude usage limits — Experimental")
                }
            }
        }
        .formStyle(.grouped)
        .onAppear { launchAtLogin.refreshStatus() }
        .frame(height: 650)
    }

    private func retryRow(_ issue: QuotaUnavailableReason, provider: ProviderID) -> some View {
        LabeledContent {
            Button("Try Again") { retryLimits(provider) }
        } label: {
            Text(issue.message(for: provider))
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// Which added Claude Code accounts may have their limits fetched: all at
/// once, or one by one. Shows nothing until an account is added.
struct ClaudeLimitsAccountsView: View {
    @Bindable var preferences: AppPreferences
    let accounts: [ProviderAccount]

    var body: some View {
        if !accounts.isEmpty {
            VStack(alignment: .leading, spacing: 2) {
                Text("Added accounts")
                Text("For each account you turn on, UsageNow reads its Claude Code access token from Keychain and sends it to api.anthropic.com to fetch its limits. Until then, only usage saved on this Mac is shown, including limits you’ve already reached.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            // Privacy Mode hides account names, so only the shared switch is left.
            if accounts.count > 1 || preferences.privacyMode {
                Toggle("All added accounts", isOn: binding(for: accounts))
            }
            if !preferences.privacyMode {
                ForEach(accounts) { account in
                    Toggle(isOn: binding(for: [account])) {
                        Text(verbatim: account.name)
                        Text(verbatim: account.folder.map { ($0 as NSString).abbreviatingWithTildeInPath } ?? "")
                    }
                }
            }
        }
    }

    /// On while every one of `accounts` is on.
    private func binding(for accounts: [ProviderAccount]) -> Binding<Bool> {
        let ids = Set(accounts.map(\.id))
        return Binding(
            get: { preferences.claudeLimitsAccounts.isSuperset(of: ids) },
            set: { isOn in
                if isOn { preferences.claudeLimitsAccounts.formUnion(ids) } else { preferences.claudeLimitsAccounts.subtract(ids) }
            }
        )
    }
}

struct MenuBarSettingsView: View {
    @Bindable var preferences: AppPreferences
    let providerPreferences: ProviderPreferences
    var store: UsageStore? = nil
    var accountSets: AccountSets? = nil
    var hotKey: GlobalHotKey = .shared

    var body: some View {
        Form {
            MenuBarProviderSettingsView(preferences: preferences, providers: providerPreferences,
                store: store, accountSets: accountSets)

            if preferences.menuBarItems.layout == .usageNow {
                Section {
                    Picker("Display", selection: $preferences.menuBarChoice) {
                        let accounts = providerPreferences.accounts
                        ForEach(MenuBarChoice.available(for: providerPreferences.enabledProviders, accounts: accounts)) { choice in
                            Text(verbatim: choice.title(accounts: accounts)).tag(choice)
                        }
                    }
                } footer: {
                    Text("Shows the icon alone when no usage limit is available.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }

            Section {
                Toggle("Compact mode", isOn: $preferences.compactMode)
                LabeledContent("Keyboard shortcut") {
                    ShortcutRecorder(shortcut: $preferences.popoverShortcut)
                }
            } footer: {
                // Shown only once a shortcut is set and macOS turned it down.
                if preferences.popoverShortcut != nil, !hotKey.isRegistered {
                    Text("Another app already uses this shortcut. Record a different one.")
                        .font(.callout)
                        .foregroundStyle(.orange)
                } else {
                    Text("Opens and closes UsageNow from any app.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
        .frame(height: min(ProvidersSettingsView.height, preferences.menuBarItems.layout == .providers ? 640 : 490))
    }
}

struct NotificationsSettingsView: View {
    @Bindable var preferences: AppPreferences
    let notifier: LimitNotifier
    var enabledProviders: Set<ProviderID> = ProviderCatalog.availableIDs
    var accountStates: [ProviderState] = []

    var body: some View {
        Form {
            Section {
                Toggle(isOn: $preferences.notifiesAboutLimits) {
                    Text("Notify me about limits")
                    Text("Choose when each provider warns you about remaining limits.")
                }
                if preferences.notifiesAboutLimits, notifier.permission == .denied {
                    LabeledContent {
                        Button("Open Notification Settings…") { notifier.openSystemSettings() }
                    } label: {
                        Text("Notifications are turned off for UsageNow in System Settings.")
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            } footer: {
                Text("Limits are checked when UsageNow refreshes. Notifications come from this Mac; nothing is sent anywhere.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            if preferences.notifiesAboutLimits {
                Section {
                    TimelineView(.periodic(from: .now, by: 15)) { context in
                        SnoozeMenu(preferences: preferences, states: accountStates, now: context.date)
                    }
                }
                Section {
                    Toggle("Smart alerts", isOn: $preferences.notificationPolicy.smartAlertsEnabled)
                } footer: {
                    Text("Warn once if recent usage suggests a limit may run out within an hour, before it resets.")
                        .font(.callout).foregroundStyle(.secondary)
                }
                Section("Quiet hours") {
                    Toggle("Enable quiet hours", isOn: $preferences.notificationPolicy.quietHoursEnabled)
                    if preferences.notificationPolicy.quietHoursEnabled {
                        DatePicker("From", selection: quietTime(\.quietStart), displayedComponents: .hourAndMinute)
                        DatePicker("Until", selection: quietTime(\.quietEnd), displayedComponents: .hourAndMinute)
                        Text("Uses this Mac’s time zone. Alerts during quiet hours are skipped.")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                }
                FinancialSettingsView(preferences: preferences, states: accountStates)
                ForEach(ProviderCatalog.available.filter { enabledProviders.contains($0.id) }) { definition in
                    Section {
                        Toggle("Enable notifications", isOn: rule(definition.id, \.enabled))
                        if preferences.notificationPolicy.rule(for: definition.id).enabled {
                            Stepper(value: rule(definition.id, \.warning), in: 2...99) {
                                Text("Warning at \(preferences.notificationPolicy.rule(for: definition.id).warning)% left")
                            }
                            Stepper(value: rule(definition.id, \.critical), in: 1...max(1, preferences.notificationPolicy.rule(for: definition.id).warning - 1)) {
                                Text("Critical at \(preferences.notificationPolicy.rule(for: definition.id).critical)% left")
                            }
                            Toggle("Notify when a warned limit resets", isOn: rule(definition.id, \.resets))
                        }
                    } header: { Text(verbatim: definition.displayName) }
                }
            }
        }
        .formStyle(.grouped)
        .frame(height: preferences.notifiesAboutLimits ? 520 : 190)
        .task { await notifier.refreshPermission() }
    }

    private func rule<Value>(_ provider: ProviderID, _ key: WritableKeyPath<NotificationPolicy.Rule, Value>) -> Binding<Value> {
        Binding(get: { preferences.notificationPolicy.rule(for: provider)[keyPath: key] }, set: { value in
            var policy = preferences.notificationPolicy
            var rule = policy.rule(for: provider)
            rule[keyPath: key] = value
            rule.warning = min(99, max(2, rule.warning))
            rule.critical = min(rule.warning - 1, max(1, rule.critical))
            policy.providers[provider.rawValue] = rule
            preferences.notificationPolicy = policy
        })
    }

    private func quietTime(_ key: WritableKeyPath<NotificationPolicy, Int>) -> Binding<Date> {
        Binding(get: {
            let minutes = preferences.notificationPolicy[keyPath: key]
            return Calendar.current.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: .now) ?? .now
        }, set: { date in
            preferences.notificationPolicy[keyPath: key] = Calendar.current.component(.hour, from: date) * 60 + Calendar.current.component(.minute, from: date)
        })
    }
}

struct PrivacySettingsView: View {
    @Bindable var analyticsPreferences: AnalyticsPreferences
    @Binding var privacyMode: Bool

    var body: some View {
        Form {
            Section {
                Toggle(isOn: $privacyMode) {
                    Text("Privacy Mode")
                    Text("Hide account and set names, plans and spending. Pause notifications.")
                }
            }
            Section {
                Toggle(isOn: $analyticsPreferences.isSharingEnabled) {
                    Text("Share anonymous usage analytics")
                    Text("Helps improve UsageNow by sharing basic app usage and device information.")
                }
            } header: {
                Text("Usage Analytics")
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Never includes prompts, tokens, project names, files, credentials, or coding activity.")
                    if TelemetryConfiguration.current().endpoint == nil {
                        Text("This build doesn’t send analytics yet.")
                    }
                }
                .font(.callout)
                .foregroundStyle(.secondary)
            }

            Section {
                Label {
                    Text("UsageNow is local-first. Your usage data stays on this Mac.")
                } icon: {
                    Image(systemName: "lock.laptopcomputer")
                        .foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
        .scrollDisabled(true)
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// A report built when the sheet opens, so it describes that moment.
struct ReportDraft: Identifiable {
    let id = UUID()
    let text: String
}

struct AboutSettingsView: View {
    var makeReport: () -> String = { "" }

    @State private var isShowingChangelog = false
    @State private var isShowingThanks = false
    @State private var isShowingLicenses = false
    @State private var report: ReportDraft?

    var body: some View {
        VStack(spacing: 14) {
            Image(nsImage: NSApplication.shared.applicationIconImage)
                .resizable()
                .frame(width: 72, height: 72)
                .accessibilityHidden(true)

            VStack(spacing: 3) {
                Text(verbatim: AppInfo.name)
                    .font(.title2.weight(.semibold))
                Text("Version \(AppInfo.version) (\(AppInfo.build))")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }

            Text(AppInfo.summary)
                .foregroundStyle(.secondary)

            HStack(spacing: 18) {
                Link(destination: AppInfo.website) { Text(verbatim: "usagenow.com") }
                Link(destination: AppInfo.x) { Text(verbatim: "@UsageNow") }
            }
            .font(.callout)

            Link(destination: AppInfo.donationURL) {
                Label {
                    Text("Donate via PayPal")
                } icon: {
                    Image(systemName: "heart.fill")
                        .foregroundStyle(.pink)
                }
            }
            .buttonStyle(.bordered)

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    releaseButtons
                    supportButtons
                }
                .fixedSize()
                VStack(spacing: 8) {
                    HStack(spacing: 10) { releaseButtons }
                    HStack(spacing: 10) { supportButtons }
                }
            }
            .controlSize(.small)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
        .padding(.horizontal, 24)
        .sheet(isPresented: $isShowingChangelog) {
            ChangelogView()
        }
        .sheet(isPresented: $isShowingThanks) {
            ChangelogView(page: .specialThanks)
        }
        .sheet(isPresented: $isShowingLicenses) {
            LicensesView()
        }
        .sheet(item: $report) { draft in
            ReportProblemView(report: draft.text)
        }
    }

    @ViewBuilder private var releaseButtons: some View {
        Button("What’s New…") { isShowingChangelog = true }
        Button("Special Thanks…") { isShowingThanks = true }
    }

    @ViewBuilder private var supportButtons: some View {
        Button("Open Source Licenses…") { isShowingLicenses = true }
        Button("Report a Problem…") { report = ReportDraft(text: makeReport()) }
    }
}

extension QuotaUnavailableReason {
    /// One short sentence saying what to do. Providers keep the detailed
    /// diagnosis in their logs.
    func message(for provider: ProviderID) -> String {
        String(localized: resource(for: provider))
    }

    func resource(for provider: ProviderID) -> LocalizedStringResource {
        switch self {
        case .requiresAntigravityCLI:
            "To read limits for this Antigravity version, install Antigravity CLI if needed and sign in with agy in Terminal."
        case .toolNotRunning where provider == .antigravity:
            "Open Antigravity, or sign in with agy in Terminal, to update usage limits."
        case .toolNotRunning where provider == .jetbrains:
            "Open a JetBrains IDE with AI Assistant enabled to update usage limits."
        case .toolNotRunning:
            "Open \(provider.displayName) to update usage limits."
        case .signInExpired where provider == .claudeCode:
            "Refresh Claude Code from Terminal to view usage limits."
        case .permissionDenied where provider == .claudeCode:
            "Allow UsageNow to access your Claude Code sign-in in Keychain."
        case .temporarilyUnavailable where provider == .antigravity:
            "Antigravity usage limits are temporarily unavailable."
        case .temporarilyUnavailable where provider == .claudeCode:
            "Claude usage limits are temporarily unavailable."
        case .signInExpired:
            "Reconnect \(provider.displayName) in Settings › Providers."
        case .permissionDenied where provider == .elevenlabs:
            "Allow user_read on your ElevenLabs API key, then try again."
        case .permissionDenied:
            "Check this connection’s permissions in Settings › Providers."
        case .temporarilyUnavailable:
            "\(provider.displayName) usage limits are temporarily unavailable."
        }
    }
}

#if DEBUG
#Preview("Settings") {
    let defaults = UserDefaults(suiteName: "preview")!
    SettingsView(
        preferences: AppPreferences(defaults: defaults),
        providerPreferences: ProviderPreferences(defaults: defaults),
        analyticsPreferences: AnalyticsPreferences(defaults: defaults),
        launchAtLogin: LaunchAtLogin(),
        updates: UpdateController(),
        store: PreviewFixtures.store(codex: .normal, claude: .normal),
        limitNotifier: LimitNotifier(defaults: defaults),
        retryLimits: { _ in },
        navigation: SettingsNavigation()
    )
}
#endif
