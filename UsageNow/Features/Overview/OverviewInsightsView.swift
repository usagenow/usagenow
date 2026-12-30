import SwiftUI

struct OverviewInsightsView: View {
    let insights: OverviewInsights
    let period: OverviewPeriod
    @Environment(\.locale) private var locale

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if period != .today {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: 24) { highlights }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), alignment: .leading)],
                              alignment: .leading, spacing: 10) { highlights }
                }
            }
            if let previous = insights.previousWeek {
                HStack {
                    Text("Previous 7 days")
                    amount(previous)
                    if let change = insights.weeklyChange {
                        Text(verbatim: change.formatted(.percent.precision(.fractionLength(0...1)).sign(strategy: .always()).locale(locale)))
                            .fontWeight(.medium)
                            .foregroundStyle(.primary)
                    }
                }
                .monospacedDigit().foregroundStyle(.secondary)
            }
        }.font(.callout)
    }

    @ViewBuilder private var highlights: some View {
        if let average = insights.average {
            highlight("Daily average", amount(average))
        }
        if let peak = insights.peak {
            highlight("Busiest day", Text(peak.id, format: .dateTime.month(.abbreviated).day()))
        }
        if let model = insights.topModel {
            highlight("Top model", Text(verbatim: model))
        }
    }

    private func highlight(_ title: LocalizedStringKey, _ value: Text) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            value.fontWeight(.medium).lineLimit(2).help(value)
        }
    }

    private func amount(_ value: Double) -> Text {
        let number = value.formatted(.number.notation(.compactName).precision(.fractionLength(0...2)).locale(locale))
        switch insights.metric {
        case .tokens: return Text("\(number) tokens", comment: "e.g. 2.18B tokens")
        case .credits: return Text("\(number) credits", comment: "e.g. 2.23 credits")
        case .requests:
            let unit = UsageFormatter.requestsUnit(Int64(exactly: value) ?? 2)
            return Text(verbatim: number + " " + unit)
        }
    }
}
