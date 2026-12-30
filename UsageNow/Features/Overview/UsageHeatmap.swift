import SwiftUI

/// Columns are weeks. Empty leading/trailing cells are outside the range.
struct HeatmapLayout {
    let count: Int
    let leading: Int
    var weeks: Int { (leading + count + 6) / 7 }

    init(first: Date, count: Int, calendar: Calendar) {
        self.count = count
        leading = (calendar.component(.weekday, from: first) - calendar.firstWeekday + 7) % 7
    }

    func position(_ index: Int) -> (column: Int, row: Int) {
        ((leading + index) / 7, (leading + index) % 7)
    }

    func index(column: Int, row: Int) -> Int? {
        let result = column * 7 + row - leading
        return (0..<7).contains(row) && (0..<count).contains(result) ? result : nil
    }
}

struct UsageHeatmap: View {
    typealias Metric = ActivityArchive.Metric
    let cells: [ActivityArchive.Cell]
    var preferred: Metric = .tokens

    @Environment(\.calendar) private var calendar
    @Environment(\.locale) private var locale
    @Environment(\.layoutDirection) private var direction
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var range = 30
    @State private var selectedMetric: Metric?
    @State private var cursor: Date?
    @State private var hovering: Date?
    @FocusState private var focused: Bool

    init(cells: [ActivityArchive.Cell], preferred: Metric = .tokens, initialRange: Int = 30) {
        self.cells = cells
        self.preferred = preferred
        _range = State(initialValue: initialRange == 90 ? 90 : 30)
    }

    private func name(_ metric: Metric) -> LocalizedStringKey {
        switch metric {
        case .tokens: "Tokens"
        case .requests: "Requests"
        case .credits: "Credits"
        }
    }

    var body: some View {
        let metrics = Metric.allCases.filter { metric in cells.contains { $0.total.value(metric) != nil } }
        if cells.count >= 7, let first = metrics.first {
            let requested = selectedMetric ?? preferred
            let metric = metrics.contains(requested) ? requested : first
            let days = Array(cells.suffix(range))
            VStack(alignment: .leading, spacing: 10) {
                ViewThatFits(in: .horizontal) {
                    HStack {
                        Text("Usage heatmap").font(.headline).fixedSize()
                        Spacer()
                        controls(metrics, active: metric)
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Usage heatmap").font(.headline)
                        HStack { controls(metrics, active: metric) }
                    }
                }
                grid(days, metric: metric)
            }
            .onChange(of: range) { cursor = nil; hovering = nil }
        } else {
            Label("No daily activity data for this account.", systemImage: "calendar")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private func controls(_ metrics: [Metric], active: Metric) -> some View {
        if metrics.count > 1 {
            Picker("Activity", selection: Binding(get: { active }, set: { selectedMetric = $0 })) {
                ForEach(metrics, id: \.self) { Text(name($0)).tag($0) }
            }.labelsHidden().fixedSize()
        } else {
            Text(name(active)).foregroundStyle(.secondary)
        }
        Picker("Period", selection: $range) {
            Text("30 days").tag(30)
            Text("90 days").tag(90)
        }.labelsHidden().pickerStyle(.segmented).fixedSize()
    }

    private func grid(_ days: [ActivityArchive.Cell], metric: Metric) -> some View {
        let layout = HeatmapLayout(first: days[0].id, count: days.count, calendar: calendar)
        let values = days.map { $0.total.value(metric) }
        let maximum = values.compactMap { $0 }.max() ?? 0
        let peak = maximum > 0 ? maximum : 1
        let active = days.firstIndex { $0.id == (hovering ?? cursor) } ?? days.count - 1
        let detail = values[active].map { $0.formatted(.number.precision(.fractionLength(0...20)).locale(locale)) }
        let date = days[active].id.formatted(.dateTime.year().month(.abbreviated).day().locale(locale))
        let step: CGFloat = 19
        let firstDay = days[0].id.formatted(.dateTime.month(.abbreviated).day().locale(locale))
        let lastDay = days[days.count - 1].id.formatted(.dateTime.month(.abbreviated).day().locale(locale))
        let mirrored = direction == .rightToLeft
        return VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 5) {
                Text(verbatim: firstDay + " – " + lastDay)
                Spacer()
                RoundedRectangle(cornerRadius: 2).stroke(.secondary.opacity(0.5)).frame(width: 10, height: 10)
                Text("No data")
                RoundedRectangle(cornerRadius: 2).fill(.secondary.opacity(0.19))
                    .frame(width: 10, height: 10).padding(.leading, 5)
                Text(0, format: .number)
            }.font(.caption2).foregroundStyle(.secondary).accessibilityHidden(true)
            HStack(spacing: 8) {
                VStack(alignment: .trailing, spacing: 0) {
                    ForEach(0..<7, id: \.self) { row in
                        let index = (row - layout.leading + 7) % 7
                        Text(verbatim: UzbekOrthography.dateText(
                            days[index].id.formatted(.dateTime.weekday(.abbreviated).locale(locale)), locale: locale))
                            .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                            .frame(height: step)
                    }
                }.fixedSize().accessibilityHidden(true)
                GeometryReader { proxy in
                    let width = proxy.size.width / CGFloat(layout.weeks)
                    let dayAt: (CGPoint) -> Date? = { point in
                        guard width > 0, point.x >= 0, point.y >= 0 else { return nil }
                        let column = Int(point.x / width)
                        guard let i = layout.index(column: mirrored ? layout.weeks - column - 1 : column,
                                                   row: Int(point.y / step)) else { return nil }
                        return days[i].id
                    }
                    Canvas { context, _ in
                        for i in days.indices {
                            let pos = layout.position(i)
                            let x = mirrored ? layout.weeks - pos.column - 1 : pos.column
                            let rect = CGRect(x: CGFloat(x) * width, y: CGFloat(pos.row) * step,
                                              width: width, height: step).insetBy(dx: 1.5, dy: 1.5)
                            let cell = Path(roundedRect: rect, cornerRadius: 3)
                            if let amount = values[i] {
                                let ratio = sqrt(max(0, NSDecimalNumber(decimal: amount / peak).doubleValue))
                                let color: Color = amount == 0 ? .secondary.opacity(0.19) : .accentColor.opacity(0.24 + 0.76 * ratio)
                                context.fill(cell, with: .color(color))
                            } else {
                                context.stroke(cell, with: .color(.secondary.opacity(0.32)), lineWidth: 0.75)
                            }
                            if i == active || contrast == .increased {
                                context.stroke(cell, with: .color(.primary.opacity(i == active ? 1 : 0.45)),
                                               lineWidth: i == active ? 1.7 : 0.8)
                            }
                        }
                    }
                    .contentShape(Rectangle())
                    .onContinuousHover { phase in
                        switch phase {
                        case .active(let point): hovering = dayAt(point)
                        case .ended: hovering = nil
                        }
                    }
                    .onTapGesture { point in cursor = dayAt(point); focused = true }
                }
                .frame(height: step * 7)
            }
            .focusable()
            .focused($focused)
            .onMoveCommand { move in
                let forward = mirrored ? -7 : 7
                switch move {
                case .up: select(active - 1, days)
                case .down: select(active + 1, days)
                case .left: select(active - forward, days)
                case .right: select(active + forward, days)
                default: break
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(name(metric)))
            .accessibilityValue(Text(verbatim: date + " · " + (detail ?? String(localized: "No data", locale: locale))))
            .accessibilityAdjustableAction { action in
                select(active + (action == .increment ? 1 : -1), days)
            }
            HStack {
                Text(verbatim: date)
                Spacer()
                if let detail {
                    Text(name(metric)).foregroundStyle(.secondary)
                    Text(verbatim: detail).fontWeight(.semibold).monospacedDigit()
                } else {
                    Text("No data").foregroundStyle(.secondary)
                }
            }.font(.caption)
        }
    }

    private func select(_ index: Int, _ days: [ActivityArchive.Cell]) {
        hovering = nil
        cursor = days[min(max(index, 0), days.count - 1)].id
    }
}
