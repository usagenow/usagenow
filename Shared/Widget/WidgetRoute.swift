import Foundation

/// Widget URLs are read-only navigation. Only IDs already approved for
/// widget selection can be included, even when rendering an older snapshot.
struct WidgetRoute: Equatable, Sendable {
    #if DEBUG
    static let base = URL(string: "usagenow.debug://overview")!
    #else
    static let base = URL(string: "usagenow://overview")!
    #endif

    let selectionID: String?

    static func destination(for provider: WidgetProviderSnapshot) -> URL {
        guard let id = provider.selectionID ?? (provider.accountName == nil ? provider.provider.rawValue : nil),
              validatedProvider(id) == provider.provider else { return base }
        return base.appendingPathComponent(id)
    }

    init?(url: URL) {
        if url.absoluteString == Self.base.absoluteString {
            selectionID = nil
            return
        }
        let id = url.lastPathComponent
        guard Self.validatedProvider(id) != nil,
              url.absoluteString == Self.base.appendingPathComponent(id).absoluteString else { return nil }
        selectionID = id
    }

    private static func validatedProvider(_ id: String) -> ProviderID? {
        let parts = id.split(separator: ":", omittingEmptySubsequences: false)
        guard let first = parts.first, let provider = ProviderID(rawValue: String(first)) else { return nil }
        if parts.count == 1 { return provider }
        guard parts.count == 2, parts[1].utf8.count == 64,
              parts[1].utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }) else { return nil }
        return provider
    }
}
