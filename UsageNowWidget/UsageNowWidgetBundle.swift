import SwiftUI
import WidgetKit

/// The desktop widget.
///
/// It renders the snapshot the main app publishes to the App Group and
/// nothing else: no provider discovery, no `~/.codex` or `~/.claude`
/// access, no keychain, no `codex app-server`, and no network calls. That
/// boundary is enforced by target membership — the provider clients aren't
/// compiled into this target.
@main
struct UsageNowWidgetBundle: WidgetBundle {
    var body: some Widget {
        UsageNowWidget()
        DailyAllowanceWidget()
        UpcomingResetsWidget()
    }
}

struct UsageNowWidget: Widget {
    static let kind = WidgetSnapshot.widgetKind

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: Self.kind, intent: WidgetSelectionIntent.self, provider: UsageNowTimelineProvider()) { entry in
            let language = AppLanguage(rawValue: entry.snapshot?.language ?? "")
            UsageNowWidgetEntryView(entry: entry)
                .appLanguage(language)
        }
        .configurationDisplayName(Text(verbatim: Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? AppInfo.name))
        .description(Text("What’s left of your AI coding limits, at a glance."))
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

struct DailyAllowanceWidget: Widget {
    var body: some WidgetConfiguration { planningConfiguration(.allowance) }
}

struct UpcomingResetsWidget: Widget {
    var body: some WidgetConfiguration { planningConfiguration(.resets) }
}

@MainActor
private func planningConfiguration(_ kind: PlanningWidgetKind) -> some WidgetConfiguration {
    AppIntentConfiguration(kind: kind.rawValue, intent: WidgetSelectionIntent.self, provider: UsageNowTimelineProvider()) { entry in
        UsageNowWidgetEntryView(entry: entry, planning: kind)
            .appLanguage(AppLanguage(rawValue: entry.snapshot?.language ?? ""))
    }
    .configurationDisplayName(kind.title)
    .description(kind == .allowance
        ? Text("Plan daily usage until each limit resets.")
        : Text("See which limits reset next across your accounts."))
    .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
}
