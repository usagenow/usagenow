import SwiftUI

enum ProviderListFilter: CaseIterable {
    case all, enabled, pinned, attention

    var title: LocalizedStringKey {
        switch self {
        case .all: "All"
        case .enabled: "Enabled"
        case .pinned: "Pinned"
        case .attention: "Needs attention"
        }
    }

    @MainActor
    func results(query: String, preferences: ProviderPreferences, states: [ProviderState], at now: Date) -> [ProviderID] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let flagged: Set<ProviderID> = self == .attention ? Set(states.compactMap { state in
            guard preferences.isEnabled(state.provider) else { return nil }
            switch ConnectionHealth(state, at: now) {
            case .current, .waiting, .checking: return nil
            case .disconnected where state.snapshot?.status == .notInstalled && ProviderCatalog.definition(for: state.provider).apiKey == nil: return nil
            default: return state.provider
            }
        }) : []
        let matches = preferences.order.filter { id in
            guard term.isEmpty || id.displayName.localizedStandardContains(term)
                    || id.rawValue.localizedStandardContains(term) else { return false }
            switch self {
            case .all: return true
            case .enabled: return preferences.isEnabled(id)
            case .pinned: return preferences.pinned.contains(id)
            case .attention: return flagged.contains(id)
            }
        }
        return preferences.pinsFirst(matches, id: \.self)
    }
}

struct ProviderPinButton: View {
    let provider: ProviderID
    let preferences: ProviderPreferences

    var body: some View {
        let pinned = preferences.pinned.contains(provider)
        let title: LocalizedStringKey = pinned ? "Unpin provider" : "Pin provider"
        Button {
            preferences.togglePin(provider)
        } label: {
            Label(title, systemImage: pinned ? "pin.fill" : "pin")
                .foregroundStyle(pinned ? Color.accentColor : Color.secondary)
        }
        .accessibilityLabel(Text(title))
        .accessibilityValue(Text(verbatim: provider.displayName))
        .help(Text(title))
    }
}
