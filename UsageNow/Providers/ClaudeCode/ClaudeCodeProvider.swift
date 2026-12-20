import Foundation
import Synchronization

/// Real Claude Code usage.
///
/// - Local activity and model: session transcripts from the last 30 days.
/// - Plan: the account profile Claude Code caches in its global config.
/// - Quota: only through the experimental `ClaudeUsageLimitsClient`, when
///   the user turned it on. Otherwise no windows are reported.
///
/// UsageNow never refreshes, modifies, or stores Claude Code credentials.
struct ClaudeCodeProvider: UsageProvider {
    let id: ProviderID = .claudeCode
    let account: ProviderAccount?

    private let discover: @Sendable () -> ClaudeCodeEnvironment
    private let sessions = ClaudeSessionReader()
    private let limitsClient: ClaudeUsageLimitsClient?
    private let limitsEnabled: FeatureSwitch
    private let now: @Sendable () -> Date
    private let calendar: Calendar

    init(
        account: ProviderAccount? = nil,
        discover: @escaping @Sendable () -> ClaudeCodeEnvironment = { .discover() },
        limitsClient: ClaudeUsageLimitsClient? = nil,
        limitsEnabled: FeatureSwitch = FeatureSwitch(false),
        now: @escaping @Sendable () -> Date = { .now },
        calendar: Calendar = .autoupdatingCurrent
    ) {
        self.account = account
        self.discover = discover
        self.limitsClient = limitsClient
        self.limitsEnabled = limitsEnabled
        self.now = now
        self.calendar = calendar
    }

    /// An added account: Claude Code as it runs with `CLAUDE_CONFIG_DIR`
    /// set to the account's folder, with that folder's own sign-in for the
    /// experimental limits source.
    static func reading(
        _ account: ProviderAccount,
        limitsClient: ClaudeUsageLimitsClient? = nil,
        limitsEnabled: FeatureSwitch = FeatureSwitch(false)
    ) -> ClaudeCodeProvider {
        let folder = account.folder ?? ""
        return ClaudeCodeProvider(
            account: account,
            discover: { .discover(environment: ["CLAUDE_CONFIG_DIR": folder]) },
            limitsClient: limitsClient,
            limitsEnabled: limitsEnabled
        )
    }

    /// Forgets the sign-in and the last known limits, stored ones included.
    func resetLimits() async {
        await limitsClient?.reset()
    }

    func fetchSnapshot(trigger: RefreshTrigger) async throws -> ProviderSnapshot {
        let environment = discover()
        let date = now()
        guard environment.isInstalled else { return .notInstalled(.claudeCode, at: date) }
        guard !environment.configDirectoryExists || environment.configDirectoryIsReadable else {
            return .unavailable(.claudeCode, at: date)
        }

        let profile = ClaudeAccountProfile.read(from: environment.globalConfigFile)
        let activity = await sessions.activity(roots: environment.sessionRoots, period: ActivityPeriod(now: date, calendar: calendar))
        guard profile.isSignedIn || activity.hasSessionFiles else {
            return .notAuthenticated(.claudeCode, at: date)
        }

        var limits: QuotaCache<[UsageWindow]>.Entry?
        var availability = QuotaSourceAvailability.disabled
        if let limitsClient, limitsEnabled.isOn, profile.isSignedIn {
            limits = await limitsClient.windows(trigger: trigger, now: now)
            availability = await limitsClient.availability
            if !limitsEnabled.isOn { limits = nil; availability = .disabled }
        }
        var windows = limits?.value.asOf(date) ?? []
        var limitsDate = limits?.fetchedAt
        // A limit Claude Code hit more recently than the last reading is newer
        // news about that window, and needs no sign-in at all.
        for hit in activity.limitHits where (hit.window.resetsAt ?? .distantPast) > date && hit.observedAt >= (limits?.fetchedAt ?? .distantPast) {
            windows.removeAll { $0.id == hit.window.id }
            var window = hit.window
            window.observedAt = hit.observedAt
            windows.append(window)
            limitsDate = windows.compactMap { $0.observedAt ?? limits?.fetchedAt }.min()
        }
        windows = windows.sortedForDisplay()

        return ProviderSnapshot(
            provider: .claudeCode,
            status: .available,
            planName: profile.planName,
            recentModel: activity.activity.latestModel,
            windows: windows,
            quotaUnavailableReason: Self.reasonToShow(availability.unavailableReason, windows: windows, limitsDate: limitsDate, now: date),
            activity: LocalActivity(
                tokensToday: activity.activity.tokens,
                requestsToday: activity.activity.requests,
                estimatedCostToday: activity.activity.estimatedCost,
                isCostComplete: activity.activity.isCostComplete,
                history: activity.history
            ),
            modelActivity: activity.activity.models,
            updatedAt: date,
            limitsUpdatedAt: windows.isEmpty ? nil : limitsDate
        )
    }
}

extension ClaudeCodeProvider {
    /// When to say how to refresh the limits.
    ///
    /// Whenever something is missing — including a window that reset since
    /// the last reading, even if another is still current. And when the
    /// person has to act — an expired sign-in or a Keychain refusal — even
    /// beside last known values: otherwise hour-old percentages pass for
    /// current ones. A passing outage is mentioned only once the values it
    /// left behind are stale, so one failed request doesn't flash a notice.
    static func reasonToShow(_ reason: QuotaUnavailableReason?, windows: [UsageWindow], limitsDate: Date?, now: Date) -> QuotaUnavailableReason? {
        guard let reason else { return nil }
        let isComplete = !windows.isEmpty && windows.allSatisfy { $0.usage != nil }
        guard isComplete else { return reason }
        switch reason {
        case .signInExpired, .permissionDenied, .requiresAntigravityCLI:
            return reason
        case .temporarilyUnavailable, .toolNotRunning:
            let age = now.timeIntervalSince(limitsDate ?? .distantPast)
            return age > ProviderSnapshot.staleThreshold ? reason : nil
        }
    }
}

/// A thread-safe on/off switch shared between the main actor (which owns
/// preferences) and providers running off it.
final class FeatureSwitch: Sendable {
    private let state: Mutex<Bool>

    init(_ isOn: Bool) {
        state = Mutex(isOn)
    }

    var isOn: Bool {
        get { state.withLock { $0 } }
        set { state.withLock { $0 = newValue } }
    }
}
