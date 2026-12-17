import Foundation

/// Vibe Code records local activity, including cache hits, in its session store.
/// UsageNow only reads that store and uses its bundled list prices.
struct MistralProvider: UsageProvider {
    let id: ProviderID = .mistral

    private let homeDirectory: URL
    private let vibeHome: URL
    private let sessionRoot: URL
    private let reader = MistralSessionReader()
    private let now: @Sendable () -> Date
    private let calendar: Calendar

    init(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        now: @escaping @Sendable () -> Date = { .now },
        calendar: Calendar = .autoupdatingCurrent
    ) {
        self.homeDirectory = homeDirectory
        let root = Self.directory(environment["VIBE_HOME"], in: homeDirectory) ?? homeDirectory.appending(path: ".vibe")
        vibeHome = root
        sessionRoot = Self.directory(environment["VIBE_SESSION_LOGGING__SAVE_DIR"], in: homeDirectory)
            ?? root.appending(path: "logs/session", directoryHint: .isDirectory)
        self.now = now
        self.calendar = calendar
    }

    func fetchSnapshot(trigger: RefreshTrigger) async throws -> ProviderSnapshot {
        let date = now()
        let files = FileManager.default
        var isDirectory: ObjCBool = false
        let hasSessions = files.fileExists(atPath: sessionRoot.path, isDirectory: &isDirectory)
        guard hasSessions || files.fileExists(atPath: vibeHome.path)
                || ExecutableLocator.commonCandidates(named: "vibe", homeDirectory: homeDirectory).contains(where: { files.isExecutableFile(atPath: $0.path) })
        else { return .notInstalled(id, at: date) }
        if hasSessions {
            guard isDirectory.boolValue, files.isReadableFile(atPath: sessionRoot.path) else {
                return .unavailable(id, at: date)
            }
        }

        let period = ActivityPeriod(now: date, calendar: calendar)
        let scan = await reader.readings(in: sessionRoot, since: period.start, through: date)
        guard scan.skipped == 0 || scan.readable > 0 else { return .unavailable(id, at: date) }
        let readings = scan.readings
        let records = readings.map(\.record)
        let today = ActivitySummary(records: records, since: period.today)
        var history = hasSessions ? ActivityHistory(records: records, period: period) : nil
        if scan.skipped > 0, var partial = history {
            partial.isCostComplete = false
            // We cannot assign unreadable metadata to a particular day.
            for i in partial.days.indices { partial.days[i].isCostComplete = false }
            history = partial
        }
        return ProviderSnapshot(
            provider: id,
            status: .available,
            recentModel: readings.filter { $0.record.model != nil }.max { $0.updatedAt < $1.updatedAt }?.record.model,
            activity: LocalActivity(
                tokensToday: hasSessions ? today.tokens : nil,
                requestsToday: hasSessions && today.isRequestCountKnown && today.requests > 0 ? today.requests : nil,
                estimatedCostToday: today.estimatedCost,
                isCostComplete: today.isCostComplete && scan.skipped == 0,
                history: history
            ),
            modelActivity: today.models,
            updatedAt: date
        )
    }

    private static func directory(_ path: String?, in homeDirectory: URL) -> URL? {
        guard let path else { return nil }
        if path.hasPrefix("~/") {
            return homeDirectory.appending(path: String(path.dropFirst(2)), directoryHint: .isDirectory)
        }
        return path.hasPrefix("/") ? URL(filePath: path, directoryHint: .isDirectory) : nil
    }
}
