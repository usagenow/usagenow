import Foundation

/// UI-facing state for one provider: its latest good snapshot plus refresh status.
struct ProviderState: Sendable, Equatable, Identifiable {
    let provider: ProviderID
    /// The added account this row shows; `nil` for the provider's own.
    var account: AccountTag? = nil
    /// The most recent successful snapshot. Kept when a later refresh fails.
    var snapshot: ProviderSnapshot?
    /// Set when the latest refresh attempt failed.
    var failure: RefreshFailure?
    var isRefreshing = false
    var isMasked = false
    /// A credential change or disable must never revive data from the prior launch.
    var canRestoreWidgetReading = true
    var quotaPaces: [QuotaPace] = []
    /// Completion time of this source's attempt, separate from the capture
    /// time of cached data and from another source finishing its request.
    var lastAttemptAt: Date? = nil

    var id: SourceKey { SourceKey(provider: provider, account: account?.id) }

    /// "Codex", or "Codex · Work" for an added account.
    var displayName: String { provider.displayName(account: account) }

    /// Whether the popover should show this provider at all.
    var isVisible: Bool {
        if let snapshot { return snapshot.status != .notInstalled }
        return failure != nil
    }

    /// Connection guidance shared by the popover and Overview.
    var connectionIssueMessage: String? {
        guard let snapshot else { return nil }
        switch snapshot.status {
        case .available:
            return nil
        case .notAuthenticated where ProviderCatalog.definition(for: provider).apiKey != nil:
            return String(localized: "\(displayName) rejected the connection. Sign in again or replace the credential in Settings › Providers.")
        case .notAuthenticated where account != nil:
            return String(localized: "No sign-in or sessions in this account’s folder. Check it in Settings › Providers.")
        case .notAuthenticated:
            return String(localized: "Sign in to \(displayName) to view usage")
        case .unavailable:
            return snapshot.quotaUnavailableReason?.message(for: provider) ?? String(localized: "Usage limits unavailable")
        case .notInstalled:
            return String(localized: "\(displayName) isn’t installed")
        }
    }
}

struct RefreshFailure: Sendable, Equatable {
    /// Technical detail, shown as a tooltip.
    var message: String
    var date: Date
    /// A provider-requested pause, not the quota's reset time.
    var retryAt: Date? = nil
}
