import Foundation
import Testing
@testable import UsageNow

struct V0ProviderTests {
    private struct TestKey: APIKeyStoring {
        var value: String? = "synthetic-v0"
        func key(for provider: ProviderID, account: String?) throws -> String? { value }
        func setKey(_ key: String, for provider: ProviderID, account: String?) throws { Issue.record("Unexpected write") }
        func removeKey(for provider: ProviderID, account: String?) throws { Issue.record("Unexpected deletion") }
    }

    @Test func tokenPlanUsesOnlyIncludedAllowanceAndRecognizesMilliseconds() throws {
        let reading = try V0Billing.parse(Data("""
        {"billingType":"token","data":{"plan":"Team","billingCycle":{"start":1800000000000,"end":1802592000000},
         "balance":{"total":20,"remaining":4.5},"onDemand":{"balance":200}}}
        """.utf8))
        let window = try #require(reading.windows.first)
        #expect(reading.planName == "Team")
        #expect(window.kind == .monthly)
        #expect(window.resetsAt == Date(timeIntervalSince1970: 1_802_592_000))
        #expect(window.usage?.value == 77.5)
        #expect(reading.balance == nil)
    }

    @Test func legacyCanOmitTheDiscriminator() throws {
        let data = Data(#"{"data":{"remaining":1,"limit":4}}"#.utf8)
        let reading = try V0Billing.parse(data)
        #expect(reading.windows.first?.usage?.remainingDisplayValue == 25)
        #expect(reading.windows.first?.resetsAt == nil)
    }

    @Test func legacyKeepsUnknownCadenceAndRealReset() throws {
        let json = #"{"billingType":"legacy","data":{"remaining":0,"limit":40,"reset":1800000000}}"#
        let reading = try V0Billing.parse(Data(json.utf8))
        #expect(reading.windows.first?.usage?.remainingDisplayValue == 0)
        #expect(reading.windows.first?.kind == .allowance)
        #expect(reading.windows.first?.resetsAt == Date(timeIntervalSince1970: 1_800_000_000))
    }

    @Test(arguments: [
        #"{"billingType":"legacy","data":{"limit":100}}"#,
        #"{"billingType":"token","data":{"balance":{"total":0,"remaining":0}}}"#,
        #"{"billingType":"token","data":{"balance":{"total":2,"remaining":3}}}"#,
        #"{"billingType":"token","data":{"balance":{"total":20,"remaining":-3}}}"#,
        #"{"billingType":"token","data":{"balance":{"total":20,"remaining":2},"billingCycle":{"start":1800000000,"end":1750000000}}}"#,
        #"{"billingType":"unknown","data":{"remaining":80,"limit":100}}"#
    ])
    func ambiguousBalancesDoNotCreateZeroReadings(_ body: String) {
        #expect(throws: APIKeyClient.Failure.unreadableResponse) { try V0Billing.parse(Data(body.utf8)) }
    }

    @Test func missingAndRejectedKeyNeverProduceQuota() async throws {
        let transport = StubTransport(status: 401, body: "discard")
        let missing = APIKeyProvider.v0(keys: TestKey(value: nil), transport: transport)
        #expect(try await missing.fetchSnapshot(trigger: .automatic).status == .notInstalled)
        #expect(await transport.requests.isEmpty)
        let provider = APIKeyProvider.v0(keys: TestKey(), transport: transport)
        let denied = try await provider.fetchSnapshot(trigger: .manual)
        #expect(denied.status == .notAuthenticated)
        #expect(denied.windows.isEmpty)
        let request = try #require(await transport.requests.first)
        #expect(request.url?.absoluteString == "https://api.v0.dev/v1/user/billing")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer synthetic-v0")
    }
}
