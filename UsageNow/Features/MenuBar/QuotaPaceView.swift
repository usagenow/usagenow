import Charts
import SwiftUI

/// Appears next to the corresponding window in both the menu and Overview.
struct QuotaPaceView: View {
    let plan: WindowPlan
    let now: Date
    @Environment(\.locale) private var locale
    @Environment(\.colorScheme) private var scheme
    @Environment(\.showsActivityHistory) private var showsHistory

    // System orange loses contrast at caption size on a light background.
    private var warningColor: Color {
        scheme == .dark ? .orange : Color(red: 0.66, green: 0.28, blue: 0.02)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let allowance = plan.allowance {
                HStack(spacing: 5) {
                    Image(systemName: "calendar").accessibilityHidden(true)
                    Text("Daily allowance")
                    Text(verbatim: allowance.formatted(locale: locale)).fontWeight(.semibold).monospacedDigit().fixedSize()
                }
                .accessibilityElement(children: .combine)
                .help("Share of the total limit you can use per day until reset, at most what’s left.")
                .foregroundStyle(.secondary)
            }
            if let estimate = plan.estimate, let pace = plan.pace {
                if showsHistory {
                    DisclosureGroup {
                        Text("Quota pace").font(.caption.weight(.semibold))
                        Chart(pace.points) { point in
                            LineMark(x: .value("Time", point.date), y: .value("Used", point.used.value))
                                .interpolationMethod(.linear)
                                .foregroundStyle(Color.accentColor)
                        }
                        .chartYScale(domain: 0...100)
                        .chartXAxis(.hidden).chartYAxis(.hidden)
                        .frame(height: 36)
                        .accessibilityLabel(Text("Observed quota usage"))
                        Text("Estimate from recent quota readings, not token activity. Your pace can change.")
                            .font(.caption2).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    } label: { outlook(estimate) }
                    .disclosureGroupStyle(ForecastDisclosureStyle())
                } else {
                    outlook(estimate)
                }
            }
        }
        .font(.caption)
    }

    @ViewBuilder private func outlook(_ estimate: QuotaPace.Estimate) -> some View {
        HStack(spacing: 5) {
            switch estimate {
            case .lastsUntilReset:
                Image(systemName: "checkmark.circle")
                    .foregroundStyle(scheme == .dark ? Color.green : Color(red: 0.11, green: 0.49, blue: 0.26))
                    .accessibilityLabel(Text("Usage forecast"))
                Text("Likely to last until reset").foregroundStyle(.secondary)
            case .exhaustsBeforeReset(let date):
                Image(systemName: "timer")
                    .foregroundStyle(warningColor)
                    .accessibilityLabel(Text("Usage forecast"))
                Text("May run out in \(ResetTimeFormatter(locale: locale).countdown(from: now, to: date))")
                    .foregroundStyle(warningColor)
            }
        }
        .lineLimit(2)
        .minimumScaleFactor(0.92)
        .help("Estimate from recent quota readings, not token activity. Your pace can change.")
    }
}

private struct ForecastDisclosureStyle: DisclosureGroupStyle {
    func makeBody(configuration: Configuration) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Button {
                configuration.isExpanded.toggle()
            } label: {
                HStack(spacing: 6) {
                    configuration.label
                    Spacer(minLength: 0)
                    Image(systemName: configuration.isExpanded ? "chevron.down" : "chevron.forward")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if configuration.isExpanded {
                configuration.content
            }
        }
    }
}
