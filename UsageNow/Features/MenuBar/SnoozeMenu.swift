import SwiftUI

struct SnoozeMenu: View {
    let preferences: AppPreferences
    let states: [ProviderState]
    let now: Date
    var iconOnly = false

    private var paused: Bool { (preferences.notificationPolicy.snoozedUntil ?? .distantPast) > now }
    @Environment(\.locale) private var locale
    private var title: LocalizedStringResource {
        if paused, let end = preferences.notificationPolicy.snoozedUntil {
            return "Paused until \(end.formatted(.dateTime.month().day().hour().minute().locale(locale)))"
        }
        return "Snooze notifications"
    }

    var body: some View {
        Menu {
            if paused {
                Text(title)
                Button("Resume notifications") { preferences.notificationPolicy.snoozedUntil = nil }
                Divider()
            }
            Button("For one hour") { pause(.hour) }
            Button("Until tomorrow") { pause(.today) }
            Button("Until the next reset") { pause(.nextReset) }
                .disabled(preferences.notificationPolicy.deadline(for: .nextReset, states: states, at: now) == nil)
        } label: {
            if iconOnly {
                Image(systemName: paused ? "bell.slash.fill" : "bell")
            } else {
                Label { Text(title) } icon: { Image(systemName: paused ? "bell.slash.fill" : "bell") }
            }
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(iconOnly ? .hidden : .visible)
        .fixedSize(horizontal: iconOnly, vertical: true)
        .accessibilityLabel(Text(title))
        .help(Text(title))
    }

    private func pause(_ option: NotificationPolicy.Pause) {
        if let deadline = preferences.notificationPolicy.deadline(for: option, states: states, at: .now) {
            preferences.notificationPolicy.snoozedUntil = deadline
        }
    }
}
