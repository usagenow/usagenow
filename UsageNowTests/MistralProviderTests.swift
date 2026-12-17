import Foundation
import Testing
@testable import UsageNow

struct MistralProviderTests {
    private let noon = TestDates.noon
    private let calendar = TestDates.utc
    private let root = ".vibe/logs/session"
    private let sessionID = "fixture-session"
    private let modelID = "devstral-medium-latest"

    @Test func legacyMetadataUsesTheModelAndCountsCachedInputOnce() async throws {
        let directory = try TemporaryDirectory()
        try directory.write("\(root)/session_old/meta.json", text: legacyMetadata(at: noon.addingTimeInterval(-60)))

        let snapshot = try await provider(in: directory).fetchSnapshot(trigger: .automatic)
        let model = try #require(snapshot.modelActivity.first)

        #expect(snapshot.status == .available)
        #expect(snapshot.windows.isEmpty)
        #expect(snapshot.activity.tokensToday == 180)
        #expect(snapshot.activity.requestsToday == 1)
        #expect(snapshot.recentModel == modelID)
        #expect(model.inputTokens == 150)
        #expect(model.outputTokens == 30)
        let price = try #require(ModelPriceTable.bundled.cost(
            of: TokenBreakdown(input: 130, output: 30, cacheRead: 20), model: modelID, at: noon
        ))
        #expect(snapshot.activity.estimatedCostToday == price)
    }

    @Test func currentGenerationAndJournalYieldOneCumulativeReading() async throws {
        let directory = try TemporaryDirectory()
        let started = noon.addingTimeInterval(-180)
        let session = "\(root)/unified/\(sessionID)"
        try directory.write("\(root)/session_before_migration/meta.json", text: legacyMetadata(at: started))
        try writeProjection(in: directory, session: session, sequence: 5, input: 150, start: started)
        let journal = try directory.writeJSONL("\(session)/journal/0000000000000006.jsonl", lines: [
            delta(sequence: 6, start: started, input: 240),
        ], modified: noon)
        let provider = provider(in: directory)
        let snapshot = try await provider.fetchSnapshot(trigger: .automatic)
        #expect(snapshot.activity.tokensToday == 270)
        #expect(snapshot.activity.requestsToday == nil)
        #expect(snapshot.modelActivity.first?.isRequestCountKnown == false)
        let overview = OverviewReading(snapshot: snapshot, period: .today, now: noon, calendar: calendar)
        #expect(overview.requests == nil)
        #expect(overview.tokens == 270)

        try directory.append([delta(sequence: 8, start: started, input: 400)], to: journal, modified: noon.addingTimeInterval(1))
        #expect(try await provider.fetchSnapshot(trigger: .automatic).activity.tokensToday == 430)

        try writeProjection(in: directory, session: session, sequence: 8, input: 400, start: started)
        #expect(try await provider.fetchSnapshot(trigger: .automatic).activity.tokensToday == 430)
    }

    @Test func aResumedSessionKeepsItsOriginalDay() async throws {
        let directory = try TemporaryDirectory()
        let yesterday = noon.addingTimeInterval(-86_400)
        try directory.write("\(root)/session_yesterday/meta.json", text: legacyMetadata(at: yesterday))

        let snapshot = try await provider(in: directory).fetchSnapshot(trigger: .manual)

        #expect(snapshot.activity.tokensToday == 0)
        #expect(snapshot.activity.history?.tokens == 180)
        #expect(snapshot.activity.history?.days.first { $0.tokens > 0 }?.start == calendar.startOfDay(for: yesterday))
    }

    @Test func acceptsAnExplicitSessionDirectoryAndSkipsInvalidMetadata() async throws {
        let directory = try TemporaryDirectory()
        try directory.write("sessions/session_bad/meta.json", text: "{incomplete")
        try directory.write("sessions/session_valid/meta.json", text: legacyMetadata(at: noon))
        let time = noon
        let provider = MistralProvider(
            homeDirectory: directory.url,
            environment: ["VIBE_SESSION_LOGGING__SAVE_DIR": directory.url.appending(path: "sessions").path],
            now: { time }, calendar: calendar
        )

        let snapshot = try await provider.fetchSnapshot(trigger: .automatic)
        #expect(snapshot.activity.tokensToday == 180)
        #expect(!snapshot.activity.isCostComplete)
        #expect(snapshot.activity.history?.isCostComplete == false)
        #expect(snapshot.status == .available)
    }

    @Test func providerIsLocalAndItsLogoIsRegistered() {
        let definition = ProviderCatalog.definition(for: .mistral)
        #expect(definition.availability == .available)
        #expect(definition.logoAssetName == "MistralLogo")
        #expect(definition.apiKey == nil)
        #expect(TelemetryEvent.detected(.mistral) == nil)
    }

    private func provider(in directory: TemporaryDirectory) -> MistralProvider {
        let time = noon
        return MistralProvider(homeDirectory: directory.url, environment: [:], now: { time }, calendar: calendar)
    }

    private func legacyMetadata(at start: Date) -> String {
        #"""
        {
          "session_id": "\#(sessionID)",
          "start_time": "\#(TestDates.iso(start))",
          "end_time": "\#(TestDates.iso(noon))",
          "config": {"active_model": "devstral", "models": [{"alias": "devstral", "name": "\#(modelID)"}]},
          "stats": {"session_prompt_tokens": 150, "session_completion_tokens": 30, "session_cached_tokens": 20, "steps": 1}
        }
        """#
    }

    private func writeProjection(in directory: TemporaryDirectory, session: String, sequence: Int, input: Int, start: Date) throws {
        let generation = String(format: "%016d", sequence)
        try directory.write("\(session)/meta.json", text: #"{"config":{"active_model":"\#(modelID)"}}"#)
        try directory.write("\(session)/generations/\(generation)/projection-state.json", text: #"""
        {"projection_state_version":1,"session_id":"\#(sessionID)","snapshot_sequence":\#(sequence),"snapshot":\#(envelope(start: start, input: input))}
        """#)
        try directory.write("\(session)/CURRENT", text: #"""
        {"store_format":"mistral.vibe.unified-session-store/v1","session_id":"\#(sessionID)","generation":"\#(generation)","snapshot_sequence":\#(sequence)}
        """#)
    }

    private func delta(sequence: Int, start: Date, input: Int) -> String {
        #"{"type":"projection_delta","sequence":\#(sequence),"payload":{"delta":[{"op":"set_envelope","state":\#(envelope(start: start, input: input))}]}}"#
    }

    private func envelope(start: Date, input: Int) -> String {
        let created = Int64(start.timeIntervalSince1970 * 1_000)
        let updated = Int64(noon.timeIntervalSince1970 * 1_000)
        return #"{"session":{"id":"\#(sessionID)","createdAt":\#(created),"updatedAt":\#(updated),"tokenUsage":{"inputTokens":\#(input),"outputTokens":30,"cachedInputTokens":20}}}"#
    }
}
