import Foundation
import WidgetKit

/// These checks describe the host's configuration and the app's file. Neither
/// tells us whether Notification Center actually displayed a live view.
struct WidgetDiagnostics: Equatable, Sendable {
    enum Placement: Sendable { case added, notFound, unknown }
    enum DataState: Equatable, Sendable {
        case storageUnavailable, missing, unreadable, disabled, empty
        case reading(Date)
    }

    let placement: Placement
    let data: DataState

    /// Restarting a display host can't add a missing widget or create data.
    /// An unanswered query may itself be a symptom of a stuck host.
    var canTroubleshootDisplay: Bool {
        guard case .reading = data else { return false }
        return placement != .notFound
    }

    static func dataState(in store: WidgetSnapshotStore?) -> DataState {
        guard let store else { return .storageUnavailable }
        guard let snapshot = store.read() else {
            return FileManager.default.fileExists(atPath: store.fileURL.path) ? .unreadable : .missing
        }
        switch snapshot.state {
        case .noProvidersEnabled: return .disabled
        case .noProvidersDetected: return .empty
        case .providers(let providers):
            guard !providers.isEmpty else { return .empty }
            // Republishing the same values must not turn old readings into new ones.
            return .reading(providers.compactMap(\.updatedAt).max() ?? snapshot.generatedAt)
        }
    }

    /// WidgetKit may be the component that's stuck. A late reply can't change
    /// a newer check, and a timeout doesn't mean the widget was removed.
    static func placement(
        timeout: Duration = .seconds(5),
        query: @Sendable (@escaping @Sendable (Placement) -> Void) -> Void = { finish in
            WidgetCenter.shared.getCurrentConfigurations { result in
                guard case .success(let widgets) = result else { return finish(.unknown) }
                finish(widgets.contains { WidgetSnapshot.widgetKinds.contains($0.kind) } ? .added : .notFound)
            }
        }
    ) async -> Placement {
        let (stream, response) = AsyncStream.makeStream(of: Placement.self)
        let timer = Task {
            try await Task.sleep(for: timeout)
            response.finish()
        }
        defer { timer.cancel(); response.finish() }
        query { response.yield($0) }
        for await value in stream { return value }
        return .unknown
    }
}

@MainActor
struct WidgetSupport {
    let recovery: WidgetUpgradeRecovery
    let store: WidgetSnapshotStore?
    let republish: () -> Bool

    var canRepair: Bool { recovery.installation != nil && store != nil && !recovery.isRunning }

    func check() async -> WidgetDiagnostics {
        let placement = await WidgetDiagnostics.placement()
        return WidgetDiagnostics(placement: placement, data: WidgetDiagnostics.dataState(in: store))
    }

    func repair() async -> Bool {
        guard canRepair, let installation = recovery.installation else { return false }
        return await recovery.recover(installation: installation, republish: republish)
    }
}
