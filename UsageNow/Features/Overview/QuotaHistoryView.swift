import Charts
import SwiftUI

struct QuotaHistoryView: View {
    let series: [QuotaSeries]
    let period: OverviewPeriod
    let now: Date
    @State var isExpanded = false
    @State private var selection: String?
    @State private var hovered: Date?

    private var current: QuotaSeries? { series.first { $0.id == selection } ?? series.first }

    var body: some View {
        if let current {
            let calendar = Calendar.current
            let end = calendar.startOfDay(for: now)
            let start = calendar.date(byAdding: .day, value: 1 - period.rawValue, to: end) ?? end
            DisclosureGroup(isExpanded: $isExpanded) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Picker("Limit", selection: Binding(get: { current.id }, set: { selection = $0 })) {
                            ForEach(series) { entry in
                                Group {
                                    if let scope = entry.scope {
                                        Text(verbatim: "\(entry.kind.title) · \(scope)")
                                    } else {
                                        Text(entry.kind.titleKey)
                                    }
                                }.tag(entry.id)
                            }
                        }.labelsHidden().frame(maxWidth: 240, alignment: .leading).disabled(series.count == 1)
                        Spacer()
                        let target = hovered.map(calendar.startOfDay(for:)) ?? current.points.last?.day
                        if let point = current.points.first(where: { $0.day == target }) {
                            Text(point.day, format: .dateTime.month().day())
                            Text(verbatim: UsageFormatter.percent(point.used)).monospacedDigit()
                        }
                    }
                    Chart(current.points) { point in
                        if point.used.value == 0 {
                            PointMark(x: .value("Day", point.day, unit: .day), y: .value("Used", 0.0))
                                .symbolSize(18)
                        }
                        BarMark(x: .value("Day", point.day, unit: .day),
                                y: .value("Used", point.used.value))
                            .cornerRadius(3)
                            .opacity(hovered.map { calendar.isDate($0, inSameDayAs: point.day) ? 1 : 0.6 } ?? 1)
                    }
                    .chartXScale(domain: start...(calendar.date(byAdding: .day, value: 1, to: end) ?? now))
                    .chartYScale(domain: 0...100)
                    .chartYAxis { AxisMarks(values: [0, 50, 100]) }
                    .chartXSelection(value: $hovered)
                    .frame(height: 110)
                    Text("Highest observed usage per day. Gaps mean no readings.")
                        .font(.caption).foregroundStyle(.secondary)
                }.padding(.top, 8)
            } label: {
                Text("Quota history").font(.subheadline.weight(.semibold))
            }
        }
    }
}
