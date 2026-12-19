import SwiftUI

/// Derived solely from live app state. Looking at this view does not perform
/// a sign-in, a Keychain lookup or a network check.
enum ConnectionHealth: Equatable {
    case checking, waiting, current, stale, disconnected, authentication, limited, failed

    init(_ state: ProviderState, at date: Date) {
        if state.isRefreshing { self = .checking; return }
        if let failure = state.failure {
            self = (failure.retryAt ?? .distantPast) > date ? .limited : .failed
            return
        }
        guard let snapshot = state.snapshot else { self = .waiting; return }
        switch snapshot.status {
        case .notInstalled: self = .disconnected
        case .notAuthenticated: self = .authentication
        case .available, .unavailable:
            switch snapshot.quotaUnavailableReason {
            case .signInExpired, .permissionDenied: self = .authentication
            case .some: self = .failed
            case nil:
                if snapshot.status == .unavailable { self = .failed }
                else { self = snapshot.isStale(at: date) ? .stale : .current }
            }
        }
    }

    var symbol: String {
        switch self {
        case .checking: "arrow.triangle.2.circlepath"
        case .waiting, .stale, .limited: "clock"
        case .current: "checkmark.circle.fill"
        case .authentication: "lock.trianglebadge.exclamationmark"
        case .disconnected: "minus.circle"
        case .failed: "exclamationmark.triangle"
        }
    }

    func message(for state: ProviderState) -> LocalizedStringResource {
        switch self {
        case .checking: return "Checking usage…"
        case .waiting: return "Waiting for update"
        case .current: return "Up to date"
        case .stale: return "Stale data"
        case .limited:
            if let retry = state.failure?.retryAt { return "Refresh temporarily limited. Try again after \(retry.formatted(date: .abbreviated, time: .shortened))." }
        case .disconnected:
            if ProviderCatalog.definition(for: state.provider).apiKey != nil {
                return "Not connected"
            }
        case .failed, .authentication: break
        }
        if state.failure == nil {
            if let message = state.connectionIssue { return message }
            if let reason = state.snapshot?.quotaUnavailableReason { return reason.resource(for: state.provider) }
        }
        return "Couldn’t refresh \(state.displayName)"
    }
}

struct ConnectionHealthSheet: View {
    let store: UsageStore
    @Environment(\.locale) private var locale
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("Connection health", systemImage: "waveform.path.ecg").font(.title2.bold())
            TimelineView(.periodic(from: .now, by: 15)) { context in
                let enabled = store.states.filter { store.enabledProviders.contains($0.provider) }
                if enabled.isEmpty {
                    ContentUnavailableView("No providers enabled", systemImage: "power")
                } else {
                    List(enabled) { state in
                        row(state, at: context.date).padding(.vertical, 6)
                    }.listStyle(.inset)
                }
            }
            HStack {
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20).frame(width: 540, height: 480)
    }

    private func row(_ state: ProviderState, at date: Date) -> some View {
        let health = ConnectionHealth(state, at: date)
        return HStack(spacing: 12) {
            ProviderLogoTile(provider: state.provider)
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: state.displayName).font(.headline).lineLimit(2)
                Label { Text(health.message(for: state)) } icon: { Image(systemName: health.symbol) }
                    .foregroundStyle(health == .current ? Color.green : .secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if let success = state.lastSuccessfulAt ?? (state.snapshot?.status == .available &&
                    state.snapshot?.quotaUnavailableReason == nil ? state.snapshot?.dataDate : nil) {
                    Text("Last sync: \(success.formatted(.dateTime.year().month().day().hour().minute().second().locale(locale)))")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 6)
            Button {
                Task { await store.refresh(sources: [state.id], trigger: .manual) }
            } label: {
                Image(systemName: "arrow.clockwise")
            }
            .disabled(health == .checking || health == .limited || store.isRefreshing)
            .accessibilityLabel(Text("Retry refreshing \(state.displayName)"))
            .help("Refresh")
        }
    }
}
