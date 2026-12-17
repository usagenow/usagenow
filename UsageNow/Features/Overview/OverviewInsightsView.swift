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
            if period == .month {
                Text("Last 30 days").font(.caption).foregroundStyle(.secondary)
                calendarGrid
            } else {
                DisclosureGroup("Last 30 days") {
                    calendarGrid.padding(.top, 6)
                }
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

    private var calendarGrid: some View {
        let peak = insights.cells.compactMap(\.value).max() ?? 0
        return LazyVGrid(columns: Array(repeating: GridItem(.fixed(27), spacing: 5), count: 7),
                         alignment: .leading, spacing: 5) {
            // Use actual dates to keep weekday headings aligned with the
            // history calendar even if the app uses another language.
            ForEach(0..<7, id: \.self) { index in
                let offset = (index + 7 - insights.leadingDays) % 7
                if insights.cells.indices.contains(offset) {
                    Text(insights.cells[offset].id, format: .dateTime.weekday(.narrow))
                        .font(.caption).foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
            }
            ForEach(0..<insights.leadingDays, id: \.self) { _ in Color.clear.frame(height: 23) }
            ForEach(insights.cells) { cell in
                let date = cell.id.formatted(.dateTime.year().month(.abbreviated).day().locale(locale))
                let detail = cell.value.map(amount) ?? Text(verbatim: UsageFormatter.placeholder)
                let strength = peak > 0 ? (cell.value ?? 0) / peak : 0
                Text(cell.id, format: .dateTime.day())
                    .font(.caption.monospacedDigit())
                    .frame(width: 27, height: 23)
                    .foregroundStyle(strength > 0.55 ? Color.white : Color.primary)
                    .background {
                        RoundedRectangle(cornerRadius: 5)
                            .fill(strength > 0 ? Color.accentColor.opacity(0.14 + strength * 0.86)
                                  : Color.secondary.opacity(cell.value == nil ? 0 : 0.1))
                    }
                    .help(Text("\(date) · \(detail)", comment: "Date and amount in the activity calendar"))
                    .accessibilityLabel(Text(verbatim: date)).accessibilityValue(detail)
            }
        }
    }
}
