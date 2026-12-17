import AppIntents
import Foundation

/// Use the same live store and selections as the menu bar. Don't create a
/// provider runtime, ask for credentials or expose a folder to Shortcuts.
@MainActor
enum UsageShortcutRuntime {
    static weak var state: AppState?

    static func ready() throws -> AppState {
        guard let state, !state.firstRun.needsSetup else { throw UsageShortcutError.setup }
        return state
    }

    static func accounts(in app: AppState) -> [UsageAccountEntity] {
        let states = app.store.states
        return states.compactMap { state in
            guard app.store.enabledProviders.contains(state.provider), !state.provider.isOrganizationCostReport,
                  state.snapshot?.status != .notInstalled,
                  state.snapshot?.windows.isEmpty != true else { return nil }
            let displayed = state.presented(privacyMode: app.preferences.privacyMode, among: states)
            return UsageAccountEntity(id: WidgetSnapshotWriter.selectionID(for: state), name: displayed.displayName)
        }
    }

    static func sets(in app: AppState) -> [UsageSetEntity] {
        [UsageSetEntity(id: AccountSets.allID, name: String(localized: "All accounts"))]
            + app.accountSets.sets.map { set in
                UsageSetEntity(id: set.id, name: app.accountSets.displayTitle(for: set, privacyMode: app.preferences.privacyMode))
            }
    }

    static func resolve(_ id: String, in store: UsageStore) throws -> ProviderState {
        guard let source = store.states.first(where: { WidgetSnapshotWriter.selectionID(for: $0) == id }),
              store.enabledProviders.contains(source.provider) else { throw UsageShortcutError.account }
        return source
    }

    static func window(_ id: String, limit: ShortcutLimit) async throws -> UsageWindow {
        let store = try ready().store
        let source = try resolve(id, in: store)
        if source.snapshot == nil && !store.hasCompletedInitialLoad {
            // Join the normal startup read. Recheck the exact identity after waiting.
            await store.refresh(sources: [source.id])
        }
        try Task.checkCancellation()
        return try currentWindow(in: resolve(id, in: store), limit: limit, now: .now)
    }

    static func currentWindow(in state: ProviderState, limit: ShortcutLimit, now: Date) throws -> UsageWindow {
        let reading = ProviderMenuBarReading(state: state, at: now, mode: limit.mode)
        guard !reading.isStale, let window = reading.window, window.usage != nil else {
            throw UsageShortcutError.limit
        }
        return window
    }

    static func select(_ id: String, in sets: AccountSets) throws {
        guard id == AccountSets.allID || sets.sets.contains(where: { $0.id == id }) else {
            throw UsageShortcutError.set
        }
        sets.selectedID = id
    }

    static func openOverview() async throws {
        let app = try ready()
        // A cold launch registers the menu scene's openWindow action on appearance.
        for _ in 0..<40 where app.openOverview == nil {
            try await Task.sleep(for: .milliseconds(50))
        }
        guard let open = app.openOverview else { throw UsageShortcutError.setup }
        open()
    }
}

enum UsageShortcutError: LocalizedError {
    case setup, account, set, limit, reset

    var errorDescription: String? {
        switch self {
        case .setup: String(localized: "Open UsageNow and finish setup first.")
        case .account: String(localized: "Selected account unavailable")
        case .set: String(localized: "Selected account set unavailable")
        case .limit: String(localized: "No current limit. Refresh usage and try again.")
        case .reset: String(localized: "Reset time unavailable")
        }
    }
}

struct UsageAccountEntity: AppEntity {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Provider and account")
    static let defaultQuery = UsageAccountQuery()
    let id: String
    let name: String
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

struct UsageAccountQuery: EntityQuery {
    func suggestedEntities() async throws -> [UsageAccountEntity] {
        try await MainActor.run { UsageShortcutRuntime.accounts(in: try UsageShortcutRuntime.ready()) }
    }

    func entities(for identifiers: [String]) async throws -> [UsageAccountEntity] {
        try await MainActor.run {
            let app = try UsageShortcutRuntime.ready()
            return try identifiers.map { id in
                let source = try UsageShortcutRuntime.resolve(id, in: app.store)
                let name = source.presented(privacyMode: app.preferences.privacyMode, among: app.store.states).displayName
                return UsageAccountEntity(id: id, name: name)
            }
        }
    }
}

struct UsageSetEntity: AppEntity {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Account set")
    static let defaultQuery = UsageSetQuery()
    let id: String
    let name: String
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

struct UsageSetQuery: EntityQuery {
    func suggestedEntities() async throws -> [UsageSetEntity] {
        try await MainActor.run { UsageShortcutRuntime.sets(in: try UsageShortcutRuntime.ready()) }
    }

    func entities(for identifiers: [String]) async throws -> [UsageSetEntity] {
        let sets = try await suggestedEntities()
        return identifiers.compactMap { id in sets.first { $0.id == id } }
    }
}

enum ShortcutLimit: String, AppEnum {
    case automatic, fiveHour, weekly
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Usage limit")
    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .automatic: "Automatic", .fiveHour: "5-hour", .weekly: "Weekly"
    ]

    var mode: ProviderIconMode {
        switch self { case .automatic: .automatic; case .fiveHour: .fiveHour; case .weekly: .weekly }
    }
}

struct RemainingUsageIntent: AppIntent {
    static let title: LocalizedStringResource = "Get remaining usage"
    static let description = IntentDescription("Returns the remaining percentage from 0 to 100.")
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication
    @Parameter(title: "Provider and account") var account: UsageAccountEntity
    @Parameter(title: "Usage limit", default: .automatic) var limit: ShortcutLimit

    func perform() async throws -> some IntentResult & ReturnsValue<Double> {
        let window = try await UsageShortcutRuntime.window(account.id, limit: limit)
        guard let usage = window.usage else { throw UsageShortcutError.limit }
        return .result(value: 100 - usage.value)
    }
}

struct UsageResetTimeIntent: AppIntent {
    static let title: LocalizedStringResource = "Get reset time"
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication
    @Parameter(title: "Provider and account") var account: UsageAccountEntity
    @Parameter(title: "Usage limit", default: .automatic) var limit: ShortcutLimit

    func perform() async throws -> some IntentResult & ReturnsValue<Date> {
        let window = try await UsageShortcutRuntime.window(account.id, limit: limit)
        guard let reset = window.resetsAt, reset > .now else { throw UsageShortcutError.reset }
        return .result(value: reset)
    }
}

struct SwitchUsageSetIntent: AppIntent {
    static let title: LocalizedStringResource = "Switch account set"
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication
    @Parameter(title: "Account set") var accountSet: UsageSetEntity

    @MainActor func perform() async throws -> some IntentResult {
        try UsageShortcutRuntime.select(accountSet.id, in: UsageShortcutRuntime.ready().accountSets)
        return .result()
    }
}

struct OpenUsageOverviewIntent: AppIntent {
    static let title: LocalizedStringResource = "Open Overview"
    static let openAppWhenRun = true

    func perform() async throws -> some IntentResult {
        try await UsageShortcutRuntime.openOverview()
        return .result()
    }
}

struct RefreshUsageIntent: AppIntent {
    static let title: LocalizedStringResource = "Refresh usage"
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @MainActor func perform() async throws -> some IntentResult {
        let store = try UsageShortcutRuntime.ready().store
        await store.refresh(trigger: .manual)
        return .result()
    }
}

struct UsageNowShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: RemainingUsageIntent(), phrases: ["Get remaining usage in \(.applicationName)"],
                    shortTitle: "Get remaining usage", systemImageName: "gauge.with.dots.needle.67percent")
        AppShortcut(intent: UsageResetTimeIntent(), phrases: ["Get reset time in \(.applicationName)"],
                    shortTitle: "Get reset time", systemImageName: "clock")
        AppShortcut(intent: SwitchUsageSetIntent(), phrases: ["Switch account set in \(.applicationName)"],
                    shortTitle: "Switch account set", systemImageName: "person.2")
        AppShortcut(intent: OpenUsageOverviewIntent(), phrases: ["Open overview in \(.applicationName)"],
                    shortTitle: "Open Overview", systemImageName: "square.grid.2x2")
        AppShortcut(intent: RefreshUsageIntent(), phrases: ["Refresh usage in \(.applicationName)"],
                    shortTitle: "Refresh usage", systemImageName: "arrow.clockwise")
    }
}
