import Foundation

enum MenuBarLayout: String, Codable, CaseIterable, Sendable {
    case usageNow
    case providers
}

enum ProviderIconMode: String, Codable, CaseIterable, Sendable {
    case automatic, fiveHour, weekly, both, reset, icon

    var title: LocalizedStringResource {
        switch self {
        case .automatic: "Automatic"
        case .fiveHour: "5-hour"
        case .weekly: "Weekly"
        case .both: "5h + weekly"
        case .reset: "Time until reset"
        case .icon: "Icon only"
        }
    }
}

/// Display choices only. Every item reads the existing store; adding an icon
/// never starts another provider, refresh timer, or credential lookup.
struct MenuBarItemsConfiguration: Codable, Equatable, Sendable {
    static let maximumItems = 4
    var layout: MenuBarLayout = .usageNow
    private(set) var sources: [SourceKey] = []

    // Optional for compatibility with existing 1.1 and 1.2 selections.
    private var modes: [String: ProviderIconMode]?

    func mode(for source: SourceKey) -> ProviderIconMode {
        if source.provider.isOrganizationCostReport { return .icon }
        return modes?[source.description] ?? .automatic
    }

    mutating func setMode(_ mode: ProviderIconMode, for source: SourceKey) {
        guard sources.contains(source), !source.provider.isOrganizationCostReport else { return }
        var updated = modes ?? [:]
        updated[source.description] = mode == .automatic ? nil : mode
        modes = updated.isEmpty ? nil : updated
    }

    init(layout: MenuBarLayout = .usageNow, sources: [SourceKey] = []) {
        self.layout = layout
        var seen = Set<SourceKey>()
        self.sources = Array(sources.filter { seen.insert($0).inserted }.prefix(Self.maximumItems))
    }

    func validated(against accounts: [ProviderAccount]) -> Self {
        let valid = Set(ProviderCatalog.available.map { SourceKey(provider: $0.id) }
            + accounts.map { SourceKey(provider: $0.provider, account: $0.id) })
        var clean = Self(layout: layout, sources: sources.filter { valid.contains($0) })
        for source in clean.sources { clean.setMode(mode(for: source), for: source) }
        return clean
    }

    mutating func select(_ source: SourceKey, included: Bool) {
        if included {
            guard sources.count < Self.maximumItems, !sources.contains(source) else { return }
            sources.append(source)
        } else {
            setMode(.automatic, for: source)
            sources.removeAll { $0 == source }
        }
    }

    mutating func move(_ source: SourceKey, by offset: Int) {
        guard let from = sources.firstIndex(of: source) else { return }
        let to = min(max(0, from + offset), sources.count - 1)
        guard to != from else { return }
        sources.remove(at: from)
        sources.insert(source, at: to)
    }

    /// Use stable account identities, including when names or readings change.
    /// Disabled, deleted, and other-set sources cannot occupy a menu bar slot.
    /// A selected tool that isn't installed yields to the UsageNow fallback.
    func visibleSources(in states: [ProviderState], enabled: Set<ProviderID>, set: AccountSet?) -> [SourceKey] {
        guard layout == .providers else { return [] }
        let allowed = set.map { Set($0.sources) }
        return Array(sources.filter { source in
            enabled.contains(source.provider)
                && (allowed?.contains(source) ?? true)
                && states.contains { $0.id == source && $0.snapshot?.status != .notInstalled }
        }.prefix(Self.maximumItems))
    }
}

/// A safe presentation of one source's most critical current window. Unknown
/// usage stays unknown, and cached readings keep their original freshness.
struct ProviderMenuBarReading: Equatable, Sendable {
    let source: SourceKey
    let displayName: String
    let window: UsageWindow?
    let isStale: Bool
    let updatedAt: Date?

    let mode: ProviderIconMode
    let secondary: UsageWindow?

    init(state: ProviderState, at now: Date, mode: ProviderIconMode = .automatic) {
        self.mode = mode
        source = state.id
        displayName = state.displayName
        let snapshot = state.snapshot
        let valid = snapshot?.status == .available && (snapshot?.dataDate ?? .distantFuture) <= now
        let windows = valid ? (snapshot?.windows.asOf(now) ?? []) : []
        func preferred(_ kind: UsageWindowKind) -> UsageWindow? {
            let options = windows.filter { $0.kind == kind }
            // A scoped value must never replace a known, reset overall limit.
            if let overall = options.first(where: { $0.scope == nil }) {
                return overall.usage == nil ? nil : overall
            }
            return options.mostRelevant
        }
        switch mode {
        case .fiveHour, .both: window = preferred(.fiveHour)
        case .weekly: window = preferred(.weekly)
        case .reset:
            let timed = windows.filter { ($0.resetsAt ?? .distantPast) > now }
            window = timed.mostRelevant ?? timed.min { ($0.resetsAt ?? .distantFuture) < ($1.resetsAt ?? .distantFuture) }
        case .automatic, .icon: window = windows.mostRelevant
        }
        secondary = mode == .both ? preferred(.weekly) : nil
        let visible = [window, secondary].compactMap { $0 }
        updatedAt = visible.compactMap { snapshot?.observedAt($0) }.min() ?? snapshot?.dataDate
        isStale = state.failure != nil || (visible.isEmpty ? (snapshot?.isStale(at: now) ?? false)
            : visible.contains { snapshot?.isCurrent($0, at: now) != true })
    }

    func text(style: UsageAmountStyle, at now: Date) -> String? {
        let first = usage.map(style.percent) ?? UsageFormatter.placeholder
        switch mode {
        case .icon: return nil
        case .reset:
            guard let reset = window?.resetsAt, reset > now else { return UsageFormatter.placeholder }
            return ResetTimeFormatter().countdown(from: now, to: reset)
        case .both: return first + " · " + (secondary?.usage.map(style.percent) ?? UsageFormatter.placeholder)
        default: return first
        }
    }

    var usage: UsagePercentage? { window?.usage }

    /// An icon opens the existing popover with this account first. The rest
    /// of the current set stays accessible, including its settings controls.
    static func focusing(_ source: SourceKey?, in states: [ProviderState]) -> [ProviderState] {
        guard let source, let index = states.firstIndex(where: { $0.id == source }), index != 0 else { return states }
        var result = states
        result.insert(result.remove(at: index), at: 0)
        return result
    }
}
