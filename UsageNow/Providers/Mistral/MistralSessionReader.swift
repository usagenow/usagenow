import Foundation

/// Reads Vibe's cumulative session counters. The current store points to a
/// saved projection plus a journal of updates; older Vibe keeps totals in
/// meta.json. Only identifiers, dates, model configuration and counts are
/// decoded from those documents.
struct MistralSessionReader: Sendable {
    struct Reading: Sendable {
        var record: ActivityRecord
        var updatedAt: Date
    }

    struct Scan: Sendable {
        var readings: [Reading]
        var skipped: Int
        var readable: Int
    }

    private let metadata = WholeFileCache<Metadata>()
    private let projections = WholeFileCache<Projection>()
    private let journals = IncrementalFileCache<JournalUpdate?>()

    func readings(in directory: URL, since: Date, through now: Date) async -> Scan {
        let root = directory.resolvingSymlinksInPath().standardizedFileURL
        let legacy = SessionFileFinder.files(named: "meta.json", oneLevelBelow: [root], modifiedSince: since)
        let unifiedRoot = root.appending(path: "unified", directoryHint: .isDirectory)
        let pointers = SessionFileFinder.files(named: "CURRENT", oneLevelBelow: [unifiedRoot], modifiedSince: since)

        var metadataURLs = Set<URL>()
        var projectionURLs = Set<URL>()
        var journalURLs = Set<URL>()
        var bySession: [String: Reading] = [:]
        var readable = 0

        for file in legacy where Self.canRead(file, upTo: Self.metadataLimit) {
            metadataURLs.insert(file.url)
            guard let value = try? await readMetadata(file),
                  let id = value.sessionID, !id.isEmpty,
                  let startedAt = SessionTimestamp.parse(value.startTime),
                  let tokens = value.stats?.tokens else { continue }
            readable += 1
            guard let reading = Self.reading(
                    id: id, startedAt: startedAt, updatedAt: SessionTimestamp.parse(value.endTime) ?? startedAt,
                    model: value.config?.modelID, tokens: tokens, requests: value.stats?.steps
                  )
            else { continue }
            if bySession[id].map({ $0.updatedAt < reading.updatedAt }) ?? true {
                bySession[id] = reading
            }
        }

        for file in pointers where Self.canRead(file, upTo: 4 * 1024) {
            let session = file.url.deletingLastPathComponent()
            guard let pointer = try? Self.decode(Pointer.self, at: file.url), pointer.isValid(for: session) else { continue }
            let generation = session.appending(path: "generations/\(pointer.generation)")
            let projectionURL = generation.appending(path: "projection-state.json")
            guard let projectionFile = Self.file(at: projectionURL), Self.canRead(projectionFile, upTo: Self.projectionLimit) else { continue }
            projectionURLs.insert(projectionURL)
            guard let projection = try? await projections.value(for: projectionFile, parse: { try JSONDecoder().decode(Projection.self, from: $0) }),
                  projection.version == 1, projection.sessionID == pointer.sessionID, projection.sequence == pointer.sequence,
                  projection.snapshot.session.id == pointer.sessionID else { continue }

            let journalName = String(format: "%016lld.jsonl", pointer.sequence + 1)
            let journalURL = session.appending(path: "journal/\(journalName)")
            var usage = projection.snapshot.session
            if let journalFile = Self.file(at: journalURL), Self.canRead(journalFile, upTo: .max) {
                journalURLs.insert(journalURL)
                if let update = try? await journals.state(
                    for: journalFile, initial: { nil }, prune: { _ in },
                    fold: { line, state in JournalUpdate.fold(line, into: &state, for: pointer) }
                ) {
                    usage = update.session
                }
            }

            let metadataURL = session.appending(path: "meta.json")
            var model: String?
            if let meta = Self.file(at: metadataURL), Self.canRead(meta, upTo: Self.metadataLimit) {
                metadataURLs.insert(metadataURL)
                model = (try? await readMetadata(meta))?.config?.modelID
            }
            // A checkpoint can be retired while Vibe publishes the next
            // generation. Accept only a coherent read of the same pointer.
            guard (try? Self.decode(Pointer.self, at: file.url)) == pointer,
                  let tokens = usage.tokenUsage?.breakdown else { continue }
            readable += 1
            guard let reading = Self.reading(
                    id: usage.id,
                    startedAt: Date(timeIntervalSince1970: Double(usage.createdAt) / 1_000),
                    updatedAt: Date(timeIntervalSince1970: Double(usage.updatedAt) / 1_000),
                    model: model, tokens: tokens, requests: nil
                  ) else { continue }
            // Vibe can keep the older metadata when it migrates a session.
            bySession[usage.id] = reading
        }

        await metadata.retain(only: metadataURLs)
        await projections.retain(only: projectionURLs)
        await journals.retain(only: journalURLs)
        let readings = bySession.values.filter { $0.record.timestamp >= since && $0.record.timestamp <= now }
        return Scan(readings: readings, skipped: legacy.count + pointers.count - readable, readable: readable)
    }

    private static let metadataLimit: UInt64 = 4 * 1024 * 1024
    private static let projectionLimit: UInt64 = 64 * 1024 * 1024

    private func readMetadata(_ file: SessionFile) async throws -> Metadata {
        try await metadata.value(for: file, parse: { try JSONDecoder().decode(Metadata.self, from: $0) })
    }

    private static func decode<T: Decodable>(_ type: T.Type, at url: URL) throws -> T {
        try JSONDecoder().decode(type, from: Data(contentsOf: url))
    }

    private static func file(at url: URL) -> SessionFile? {
        guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey]),
              values.isRegularFile == true, let size = values.fileSize, size >= 0,
              let date = values.contentModificationDate else { return nil }
        return SessionFile(url: url, size: UInt64(size), modificationDate: date)
    }

    private static func canRead(_ file: SessionFile, upTo limit: UInt64) -> Bool {
        file.size <= limit && file.url.resolvingSymlinksInPath().path == file.url.standardizedFileURL.path
    }

    private static func reading(
        id: String, startedAt: Date, updatedAt: Date, model: String?, tokens: TokenBreakdown?, requests: Int64?
    ) -> Reading? {
        // A session's counters persist on resume. Assign them by the start
        // date so old tokens do not reappear as new activity today.
        guard let tokens, tokens.total > 0 else { return nil }
        return Reading(
            record: ActivityRecord(
                key: id, timestamp: startedAt, tokens: tokens.total, model: model, breakdown: tokens,
                requests: requests.flatMap { $0 > 0 ? $0 : nil }
            ),
            updatedAt: max(startedAt, updatedAt)
        )
    }

    private static func breakdown(input: Int64, output: Int64, cached: Int64?) -> TokenBreakdown? {
        guard input >= 0, output >= 0, !input.addingReportingOverflow(output).overflow else { return nil }
        let cache = min(input, max(0, cached ?? 0))
        return TokenBreakdown(input: input - cache, output: output, cacheRead: cache)
    }

    private struct Metadata: Decodable {
        struct Config: Decodable {
            struct Model: Decodable {
                let name: String
                let alias: String?
            }
            let active_model: String?
            let models: [Model]?

            var modelID: String? {
                guard let alias = active_model, !alias.isEmpty else { return nil }
                return models?.first { ($0.alias ?? $0.name) == alias }?.name ?? alias
            }
        }

        struct Stats: Decodable {
            let session_prompt_tokens: Int64
            let session_completion_tokens: Int64
            let session_cached_tokens: Int64?
            let steps: Int64?

            var tokens: TokenBreakdown? {
                MistralSessionReader.breakdown(
                    input: session_prompt_tokens, output: session_completion_tokens, cached: session_cached_tokens
                )
            }
        }

        let sessionID: String?
        let startTime: String?
        let endTime: String?
        let config: Config?
        let stats: Stats?

        enum CodingKeys: String, CodingKey {
            case sessionID = "session_id", startTime = "start_time", endTime = "end_time", config, stats
        }
    }

    private struct Pointer: Decodable, Equatable {
        let format: String
        let generation: String
        let sessionID: String
        let sequence: Int64

        enum CodingKeys: String, CodingKey {
            case format = "store_format", generation, sessionID = "session_id", sequence = "snapshot_sequence"
        }

        func isValid(for session: URL) -> Bool {
            format == "mistral.vibe.unified-session-store/v1"
                && sessionID == session.lastPathComponent
                && generation.utf8.count == 16 && generation.utf8.allSatisfy { (48...57).contains($0) }
                && (0..<9_999_999_999_999_999).contains(sequence)
        }
    }

    private struct Projection: Decodable {
        let version: Int
        let sessionID: String
        let sequence: Int64
        let snapshot: Envelope

        enum CodingKeys: String, CodingKey {
            case version = "projection_state_version", sessionID = "session_id", sequence = "snapshot_sequence", snapshot
        }
    }

    private struct Envelope: Decodable {
        let session: Session
    }

    private struct Session: Decodable, Sendable {
        struct Usage: Decodable, Sendable {
            let inputTokens: Int64
            let outputTokens: Int64
            let cachedInputTokens: Int64?

            var breakdown: TokenBreakdown? {
                MistralSessionReader.breakdown(input: inputTokens, output: outputTokens, cached: cachedInputTokens)
            }
        }

        let id: String
        let createdAt: Int64
        let updatedAt: Int64
        let tokenUsage: Usage?
    }

    private struct JournalUpdate: Sendable {
        let sequence: Int64
        let session: Session

        private static let deltaMarker = Data("\"set_envelope\"".utf8)
        private static let snapshotMarker = Data("\"projection_advanced\"".utf8)

        private struct Record: Decodable {
            struct Payload: Decodable {
                struct Operation: Decodable {
                    let op: String
                    let state: Envelope?
                }
                let snapshot: Envelope?
                let delta: [Operation]?
            }
            let type: String
            let sequence: Int64
            let payload: Payload
        }

        static func fold(_ line: Data, into latest: inout JournalUpdate?, for pointer: Pointer) {
            guard line.contains(deltaMarker) || line.contains(snapshotMarker),
                  let record = try? JSONDecoder().decode(Record.self, from: line),
                  record.sequence > (latest?.sequence ?? pointer.sequence) else { return }
            let envelope: Envelope?
            switch record.type {
            case "projection_advanced": envelope = record.payload.snapshot
            case "projection_delta", "session_relocated":
                envelope = record.payload.delta?.last { $0.op == "set_envelope" }?.state
            default: return
            }
            guard let session = envelope?.session, session.id == pointer.sessionID else { return }
            latest = JournalUpdate(sequence: record.sequence, session: session)
        }
    }
}
