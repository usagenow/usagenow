import Foundation

struct QuotaSeries: Codable, Equatable, Identifiable, Sendable {
    struct Point: Codable, Equatable, Identifiable, Sendable {
        let day: Date
        var used: UsagePercentage
        var id: Date { day }
    }
    let kind: UsageWindowKind
    let scope: String?
    var points: [Point] = []
    var id: String { UsageWindow(kind: kind, scope: scope, usage: nil, resetsAt: nil).id }
}
