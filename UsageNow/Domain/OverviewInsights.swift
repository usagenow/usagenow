import Foundation

/// Local dates, including today. A missing day is different from a zero
/// recorded by a reader. Only compare weeks with full coverage.
struct OverviewInsights {
    struct Cell: Identifiable {
        let id: Date
        let value: Double?
    }

    let cells: [Cell]
    let metric: ActivityHistory.Metric
    let average: Double?
    let peak: Cell?
    let topModel: String?
    let previousWeek: Double?
    let weeklyChange: Double?
    let leadingDays: Int

    init(history: ActivityHistory, reading: OverviewReading, period: OverviewPeriod,
         now: Date, calendar: Calendar = .autoupdatingCurrent) {
        let dates = ActivityPeriod(now: now, calendar: calendar).dayStarts
        let days = Dictionary(history.days.map { ($0.start, $0) }, uniquingKeysWith: { _, latest in latest })
        let calendarCells = dates.map { date -> Cell in
            let value = days[date].flatMap { day -> Double? in
                if history.metric == .requests && !day.isRequestCountKnown { return nil }
                if history.metric == .credits && day.credits == nil { return nil }
                return history.value(of: day)
            }
            return Cell(id: date, value: value)
        }
        metric = history.metric
        cells = calendarCells
        leadingDays = (calendar.component(.weekday, from: dates.first ?? now) - calendar.firstWeekday + 7) % 7
        let selected = calendarCells.suffix(period.rawValue)
        let known = selected.compactMap(\.value)
        let sum = known.reduce(0, +)
        average = known.isEmpty ? nil : sum / Double(known.count)
        peak = selected.filter { ($0.value ?? 0) > 0 }.max { ($0.value ?? 0) < ($1.value ?? 0) }
        topModel = reading.models.first { $0.totalTokens > 0 || $0.requests > 0 }?.displayName
        let previous = calendarCells.dropLast(7).suffix(7).compactMap(\.value)
        if period == .week, known.count == 7, previous.count == 7 {
            let baseline = previous.reduce(0, +)
            previousWeek = baseline
            weeklyChange = baseline > 0 ? (sum - baseline) / baseline : nil
        } else {
            previousWeek = nil
            weeklyChange = nil
        }
    }
}
