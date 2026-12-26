import SwiftUI

extension UsageLevel {
    /// Subtle semantic tint. Normal and elevated usage keep the system accent color.
    var tint: Color {
        switch self {
        case .normal, .elevated: .accentColor
        case .high: .orange
        case .critical: .red
        }
    }

    /// Shape cue for levels that need attention, so state never relies on color alone.
    var symbolName: String? {
        switch self {
        case .normal, .elevated: nil
        case .high: "exclamationmark.circle.fill"
        case .critical: "exclamationmark.triangle.fill"
        }
    }

    var accessibilityDescription: String? {
        switch self {
        case .normal, .elevated: nil
        case .high: String(localized: "High usage")
        case .critical: String(localized: "Nearly exhausted")
        }
    }
}

extension UsageWindow {
    /// Resolve the label at render time, including in a running widget when
    /// the app changes language. Model family names stay provider supplied.
    var scopedTitle: Text {
        if let scope { return Text("\(Text(kind.titleKey)) · \(Text(verbatim: scope))") }
        return Text(kind.titleKey)
    }
}

extension UsageWindowKind {
    /// SwiftUI resolves this against the view's locale, including a widget
    /// whose language was changed while its process was still running.
    var titleKey: LocalizedStringKey {
        switch self {
        case .fiveHour: "5-hour"
        case .weekly: "Weekly"
        case .monthly: "Monthly"
        case .allowance: "Allowance"
        case .custom(let minutes) where minutes == 24 * 60: "Daily"
        case .custom(let minutes) where minutes % (24 * 60) == 0: "\(minutes / (24 * 60))-day"
        case .custom(let minutes) where minutes % 60 == 0: "\(minutes / 60)-hour"
        case .custom(let minutes): "\(minutes)-minute"
        }
    }

    /// "5-hour", "Weekly", or a label derived from the window length.
    var title: String {
        switch self {
        case .fiveHour:
            String(localized: "5-hour")
        case .weekly:
            String(localized: "Weekly")
        case .monthly:
            String(localized: "Monthly")
        case .allowance:
            String(localized: "Allowance")
        case .custom(let minutes) where minutes == 24 * 60:
            String(localized: "Daily")
        case .custom(let minutes) where minutes % (24 * 60) == 0:
            String(localized: "\(minutes / (24 * 60))-day", comment: "Usage window length, e.g. 30-day")
        case .custom(let minutes) where minutes % 60 == 0:
            String(localized: "\(minutes / 60)-hour", comment: "Usage window length, e.g. 12-hour")
        case .custom(let minutes):
            String(localized: "\(minutes)-minute", comment: "Usage window length, e.g. 90-minute")
        }
    }
}

extension UsageWindow {
    var accessibilityTitle: String {
        if let scope {
            return String(localized: "\(kind.title) \(scope) usage", comment: "e.g. Weekly Opus usage")
        }
        return String(localized: "\(kind.title) usage", comment: "e.g. Weekly usage")
    }
}
