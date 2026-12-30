import SwiftUI

/// Which providers UsageNow tracks, plus the roadmap.
///
/// Roadmap rows are labels only: no toggles, no "Connect", and nothing
/// behind them — those providers have no integration yet.
struct ProvidersSettingsView: View {
    @Bindable var preferences: ProviderPreferences
    var accountSets: AccountSets? = nil
    var accountStates: [ProviderState] = []
    var healthStore: UsageStore?
    var makeReport: (() -> String)? = nil
    var connections: ProviderConnections?
    var setAPIKey: (String?, ProviderID, String?) async throws -> Void = { _, _, _ in }
    var removeAccount: (ProviderAccount) async throws -> Void = { _ in }
    @State private var removalFailed = false

    /// Whose key the key sheet edits.
    private struct KeyTarget: Identifiable {
        let definition: ProviderDefinition
        var account: ProviderAccount?

        var id: String { account?.id ?? definition.id.rawValue }
    }

    @State private var editingKey: KeyTarget?
    @State private var addingAccountFor: ProviderDefinition?
    @State private var renamingAccount: ProviderAccount?

    /// Tall enough for most of the list, short enough for a 13-inch screen
    /// with room for the window's title and tabs.
    static var height: CGFloat {
        let screen = NSScreen.main?.visibleFrame.height ?? 800
        return min(640, max(380, screen - 200))
    }
    @State private var query = ""
    @State private var filter: ProviderListFilter = .all
    @State private var showsHealth = false
    @State private var showsAccountSets = false

    var body: some View {
        Form {
            Section {
                Text("Choose which services UsageNow displays and monitors, and drag them into the order you want.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if healthStore != nil {
                    Button { showsHealth = true } label: {
                        Label("Connection health", systemImage: "waveform.path.ecg")
                    }
                }
                if let accountSets {
                    HStack {
                        Text("Account sets")
                        Spacer()
                        AccountSetsPicker(sets: accountSets)
                        Button("Manage…") { showsAccountSets = true }
                    }
                }
            }

            Section {
                HStack {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
                    TextField("Search providers", text: $query).textFieldStyle(.plain)
                    if !query.isEmpty {
                        Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }
                            .buttonStyle(.borderless).accessibilityLabel("Clear search")
                    }
                    Picker("Filter", selection: $filter) {
                        ForEach(ProviderListFilter.allCases, id: \.self) { value in
                            Text(value.title).tag(value)
                        }
                    }.labelsHidden().fixedSize()
                }
                let visible = filter.results(query: query, preferences: preferences,
                                             states: healthStore?.states ?? accountStates, at: .now)
                if visible.isEmpty {
                    HStack {
                        Text("No matching providers").foregroundStyle(.secondary)
                        Spacer()
                        Button("Reset filters") { query = ""; filter = .all }
                    }
                } else {
                    ForEach(visible, id: \.self) { id in
                        availableRow(ProviderCatalog.definition(for: id), visible: visible)
                    }
                }
            } header: {
                Text("Available")
            }

            if query.isEmpty && filter == .all && !ProviderCatalog.comingSoon.isEmpty {
                Section {
                    // One row: they're labels only, and a row each made the
                    // list taller than a laptop screen.
                    HStack(spacing: 8) {
                        HStack(spacing: -4) {
                            ForEach(ProviderCatalog.comingSoon) { definition in
                                ProviderLogoTile(provider: definition.id)
                            }
                        }
                        Text(verbatim: ProviderCatalog.comingSoon.map(\.displayName).formatted(.list(type: .and)))
                            .foregroundStyle(.secondary)
                        Spacer(minLength: 0)
                    }
                    .accessibilityElement(children: .combine)
                } header: {
                    Text("Coming soon")
                }
            }
        }
        .formStyle(.grouped)
        // The list outgrew a laptop screen, so this tab scrolls within a
        // height that fits, unlike the others, which size to their content.
        .frame(height: Self.height)
        .alert("Couldn’t remove the connection. Check Keychain access and try again.", isPresented: $removalFailed) {
            Button("Done", role: .cancel) {}
        }
        .sheet(isPresented: $showsHealth) {
            if let healthStore { ConnectionHealthSheet(store: healthStore, makeReport: makeReport) }
        }
        .sheet(isPresented: $showsAccountSets) {
            if let accountSets { AccountSetsSettingsView(sets: accountSets, states: accountStates) }
        }
        .sheet(item: $editingKey) { target in
            APIKeySheet(definition: target.definition, account: target.account) { key in
                try await setAPIKey(key, target.definition.id, target.account?.id)
            }
        }
        .sheet(item: $renamingAccount) { account in
            RenameAccountSheet(
                account: account,
                otherNames: preferences.accounts(for: account.provider).filter { $0.id != account.id }.map(\.name)
            ) { name in
                preferences.renameAccount(id: account.id, to: name)
            }
        }
        .sheet(item: $addingAccountFor) { definition in
            if let kind = ProviderAccount.kind(for: definition.id) {
                AddAccountSheet(
                    definition: definition,
                    kind: kind,
                    existingNames: preferences.accounts(for: definition.id).map(\.name)
                ) { account, key in
                    // The key first, so the account's first reading finds it.
                    if let key { try await setAPIKey(key, definition.id, account.id) }
                    preferences.addAccount(account)
                }
            }
        }
    }

    /// A toggle row that can be dragged onto another to take its place.
    /// The context menu offers the same moves without a pointer.
    private func availableRow(_ definition: ProviderDefinition, visible: [ProviderID]) -> some View {
        let id = definition.id
        let group = visible.filter { preferences.pinned.contains($0) == preferences.pinned.contains(id) }
        func shift(_ offset: Int) {
            guard let i = group.firstIndex(of: id), group.indices.contains(i + offset) else { return }
            withAnimation(.snappy) { _ = preferences.move(id, to: group[i + offset], visible: visible) }
        }
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: "line.3.horizontal")
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
                ProviderPinButton(provider: id, preferences: preferences)
                    .labelStyle(.iconOnly).buttonStyle(.borderless)
                Toggle(isOn: preferences.binding(for: definition.id)) {
                    ProviderRowLabel(definition: definition)
                }
                .disabled(connections?.pending.contains(definition.id) == true)
            }
            if let connections, connections.pending.contains(definition.id) {
                if connections.removing.contains(definition.id) {
                    ProgressView().controlSize(.small)
                } else {
                    HStack {
                        Text("Couldn’t remove the connection. Check Keychain access and try again.")
                            .font(.callout).foregroundStyle(.secondary)
                        Spacer()
                        Button("Retry") {
                            Task { await connections.removeDisabled(definition.id, preferences: preferences) }
                        }
                    }
                }
            }
            if definition.apiKey != nil, preferences.isEnabled(definition.id) {
                apiKeyStatus(definition)
            }
            if let kind = ProviderAccount.kind(for: definition.id), preferences.isEnabled(definition.id) {
                ProviderAccountsView(
                    definition: definition,
                    kind: kind,
                    accounts: preferences.accounts(for: definition.id),
                    hasKey: { connections?.saved.contains(SourceKey(provider: $0.provider, account: $0.id)) == true },
                    onAdd: { addingAccountFor = definition },
                    onReplaceKey: { editingKey = KeyTarget(definition: definition, account: $0) },
                    onRename: { renamingAccount = $0 },
                    onRemove: { account in
                        Task {
                            do { try await removeAccount(account) } catch { removalFailed = true }
                        }
                    }
                )
            }
        }
        .contentShape(.rect)
        .draggable(definition.id.rawValue)
        .dropDestination(for: String.self) { items, _ in
            guard let moved = items.first.flatMap(ProviderID.init(rawValue:)) else { return false }
            return withAnimation(.snappy) { preferences.move(moved, to: id, visible: visible) }
        }
        .contextMenu {
            ProviderPinButton(provider: id, preferences: preferences)
            Button("Move Up") { shift(-1) }.disabled(group.first == id)
            Button("Move Down") { shift(1) }.disabled(group.last == id)
        }
        .accessibilityAction(named: Text("Move Up")) { shift(-1) }
        .accessibilityAction(named: Text("Move Down")) { shift(1) }
    }
}

extension ProvidersSettingsView {
    /// "API key saved" with Replace and Remove, or a button to add one.
    @ViewBuilder
    private func apiKeyStatus(_ definition: ProviderDefinition) -> some View {
        let source = SourceKey(provider: definition.id)
        let saved = connections?.saved.contains(source) == true
        HStack(spacing: 8) {
            if let connections, connections.unreadable.contains(source) {
                Text("Keychain unavailable").foregroundStyle(.secondary)
                Button("Retry") { Task { await connections.refresh([source]) } }
            } else {
                Label { Text(definition.apiKey?.statusTitle(saved: saved) ?? "Not connected") } icon: {
                    Image(systemName: saved ? "key.fill" : "key")
                }
                .font(.callout)
                .foregroundStyle(.secondary)
                Spacer(minLength: 8)
                if saved {
                    Button("Replace…") { editingKey = KeyTarget(definition: definition) }
                    Button("Remove") {
                        Task {
                            do { try await setAPIKey(nil, definition.id, nil) } catch { removalFailed = true }
                        }
                    }
                } else {
                    Button("Connect…") { editingKey = KeyTarget(definition: definition) }
                }
            }
        }
        .controlSize(.small)
        .padding(.leading, 60)
    }
}

/// Asks for a provider's API key and says plainly what happens to it.
struct APIKeySheet: View {
    let definition: ProviderDefinition
    var account: ProviderAccount?
    let save: (String) async throws -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var key = ""
    @State private var verification = ConnectionVerification()
    @State private var checkTask: Task<Void, Never>?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                ProviderLogoTile(provider: definition.id)
                Text("Connect \(definition.id.displayName(account: account?.tag))")
                    .font(.headline)
            }

            ConnectionCredentialField(definition: definition, credential: $key)
                .disabled(checkTask != nil)

            APIKeyNotes(definition: definition)

            ConnectionCheckFeedback(verification: verification)

            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { cancel(); dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Check and Save", action: submit)
                    .keyboardShortcut(.defaultAction)
                    .disabled(checkTask != nil || key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 400)
        .onDisappear(perform: cancel)
    }

    private func submit() {
        guard checkTask == nil else { return }
        let credential = key
        checkTask = Task { @MainActor in
            defer { checkTask = nil }
            if await verification.checkAndSave(credential, for: definition.id, save: save) {
                key = ""
                dismiss()
            }
        }
    }

    private func cancel() { checkTask?.cancel(); verification.cancel(); key = "" }
}

private struct ProviderRowLabel: View {
    let definition: ProviderDefinition

    var body: some View {
        HStack(spacing: 8) {
            ProviderLogoTile(provider: definition.id)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(verbatim: definition.displayName)
                    if definition.isExperimental {
                        Text("Experimental")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background(Palette.badgeFill, in: .capsule)
                    }
                }
                if let summary = definition.summary {
                    Text(summary)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}

#if DEBUG
#Preview("Providers") {
    ProvidersSettingsView(preferences: ProviderPreferences(defaults: UserDefaults(suiteName: "preview")!))
        .frame(width: SettingsView.width)
}
#endif
