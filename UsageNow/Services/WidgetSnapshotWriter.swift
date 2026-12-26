import Foundation
import CryptoKit
import WidgetKit

/// Publishes the widget's view of the world.
///
/// This is the only path from provider data to the widget: the widget
/// never runs providers, reads `~/.codex` or `~/.claude`, touches the
/// keychain, or calls any endpoint. Everything it shows passes through
/// here, where disabled and not-installed providers are dropped and each
/// field is copied explicitly — no provider internals are serialized.
@MainActor
final class WidgetSnapshotWriter {
    let store: WidgetSnapshotStore?
    private let reloadTimelines: @Sendable () -> Void
    private let now: () -> Date
    private var lastWritten: WidgetSnapshot?
    /// The timeline may still show this reading even after several
    /// timestamp-only writes. Compare freshness against it, not the file.
    private var lastReloadRequested: WidgetSnapshot?

    init(
        store: WidgetSnapshotStore? = WidgetSnapshotStore.shared(),
        reloadTimelines: @escaping @Sendable () -> Void = { WidgetSnapshot.reloadAllKinds() },
        now: @escaping () -> Date = { .now }
    ) {
        self.store = store
        self.reloadTimelines = reloadTimelines
        self.now = now
    }

    /// Publishes timestamps as well as values. A routine successful read
    /// of unchanged limits must not leave the file looking hours old.
    /// A manual repair must recreate even an unchanged or missing file.
    /// Recovery requests the timeline once registration has settled.
    @discardableResult
    func update(
        states: [ProviderState],
        enabledProviders: Set<ProviderID>,
        style: UsageAmountStyle = .default,
        includesRecentDays: Bool = true,
        language: AppLanguage = .system,
        privacyMode: Bool = false,
        followedSelectionIDs: [String]? = nil,
        forRepair: Bool = false
    ) -> Bool {
        guard let store else { return false }
        // On launch individual providers finish at different times. Restore only
        // the exact still-enabled identities that have not returned a result yet.
        let previous = lastWritten ?? store.read()
        var snapshot = Self.makeSnapshot(states: states, enabledProviders: enabledProviders, generatedAt: now(),
                                         includesRecentDays: includesRecentDays, previous: previous, privacyMode: privacyMode)
        snapshot.usageAmountStyle = style
        snapshot.language = language.code
        snapshot.followedSelectionIDs = followedSelectionIDs
        let needsReload = lastReloadRequested.map { snapshot.needsReload(comparedTo: $0, at: snapshot.generatedAt) } ?? true
        guard forRepair || needsReload || snapshot.state != lastWritten?.state
            || snapshot.usageAmountStyle != lastWritten?.usageAmountStyle
            || snapshot.language != lastWritten?.language
            || snapshot.generatedAt.timeIntervalSince(lastWritten?.generatedAt ?? .distantPast) >= WidgetRefreshSchedule.idleInterval else { return false }

        do {
            try store.write(snapshot)
            lastWritten = snapshot
            if needsReload && !forRepair {
                lastReloadRequested = snapshot
                reloadTimelines()
            }
            return true
        } catch {
            Log.app.debug("Couldn’t write the widget snapshot")
            return false
        }
    }

    /// - Parameter includesRecentDays: Follows **Show the last 30 days**, so
    ///   turning the charts off in the app turns them off on the desktop too.
    static func makeSnapshot(
        states: [ProviderState],
        enabledProviders: Set<ProviderID>,
        generatedAt: Date,
        includesRecentDays: Bool = true,
        previous: WidgetSnapshot? = nil,
        privacyMode: Bool = false
    ) -> WidgetSnapshot {
        guard !enabledProviders.isEmpty else {
            return WidgetSnapshot(generatedAt: generatedAt, state: .noProvidersEnabled)
        }
        let providers = states
            .filter { enabledProviders.contains($0.provider) && !$0.provider.isOrganizationCostReport }
            .map { $0.presented(privacyMode: privacyMode, among: states) }
            .compactMap { state -> WidgetProviderSnapshot? in
                if state.snapshot != nil { return makeProviderSnapshot(state, includesRecentDays: includesRecentDays) }
                guard state.canRestoreWidgetReading, let previous,
                      var saved = previous.providers.first(where: { $0.id == selectionID(for: state) && $0.provider == state.provider })
                else { return nil }
                saved.updatedAt = saved.updatedAt ?? previous.generatedAt
                saved.activityDay = saved.activityDay ?? Calendar.current.startOfDay(for: previous.generatedAt)
                saved.accountName = state.account?.name
                if privacyMode {
                    saved.planName = nil
                    saved.creditsToday = nil
                    saved.totals = nil
                    saved.recentDays = nil
                }
                if !includesRecentDays { saved.recentDays = nil }
                return saved
            }
        return WidgetSnapshot(
            generatedAt: generatedAt,
            state: providers.isEmpty ? .noProvidersDetected : .providers(providers)
        )
    }

    /// Copies only display values. Providers that aren't installed, or that
    /// never loaded, are left out entirely.
    private static func makeProviderSnapshot(_ state: ProviderState, includesRecentDays: Bool) -> WidgetProviderSnapshot? {
        guard let snapshot = state.snapshot, snapshot.status != .notInstalled else { return nil }
        // The provider date is the oldest displayed reading. Preserve newer
        // capture times when a local window is older than the other limits.
        let oldest = snapshot.dataDate
        let windows = snapshot.windows.compactMap { window -> UsageWindow? in
            guard window.usage != nil || (window.resetsAt ?? .distantFuture) > snapshot.updatedAt else { return nil }
            var copy = window
            let captured = snapshot.observedAt(window)
            if captured != oldest { copy.observedAt = captured }
            return copy
        }
        return WidgetProviderSnapshot(
            provider: snapshot.provider,
            selectionID: selectionID(for: state),
            accountName: state.account?.name,
            planName: snapshot.planName,
            modelName: snapshot.recentModel,
            windows: windows,
            activityDay: Calendar.current.startOfDay(for: snapshot.updatedAt),
            tokensToday: snapshot.activity.tokensToday,
            requestsToday: snapshot.activity.requestsToday,
            creditsToday: snapshot.activity.creditsToday,
            quotaUnavailableReason: snapshot.quotaUnavailableReason,
            recentDays: includesRecentDays ? snapshot.activity.history.flatMap(recentDays) : nil,
            updatedAt: oldest,
            totals: snapshot.totals.isEmpty ? nil : snapshot.totals
        )
    }

    /// Hash only UsageNow's random local UUID; provider identity, credentials
    /// and paths never become widget configuration data.
    static func selectionID(for state: ProviderState) -> String {
        guard let account = state.account else { return state.provider.rawValue }
        let digest = SHA256.hash(data: Data("\(state.provider.rawValue):\(account.id)".utf8))
        return state.provider.rawValue + ":" + digest.map { String(format: "%02x", $0) }.joined()
    }

    /// The last two weeks as shares of the busiest day, rounded so a small
    /// change in today's total doesn't reload the widget. Amounts stay in
    /// the app.
    static func recentDays(_ history: ActivityHistory) -> [Double]? {
        guard history.hasActivity else { return nil }
        let values = history.days.suffix(WidgetProviderSnapshot.recentDayCount).map { history.value(of: $0) }
        guard let peak = values.max(), peak > 0 else { return nil }
        return values.map { ($0 / peak * 100).rounded() / 100 }
    }
}

extension WidgetSnapshot {
    static func reloadAllKinds() {
        for kind in widgetKinds { WidgetCenter.shared.reloadTimelines(ofKind: kind) }
    }
}
