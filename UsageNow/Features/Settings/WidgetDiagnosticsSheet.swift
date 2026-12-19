import SwiftUI

struct WidgetDiagnosticsSheet: View {
    let support: WidgetSupport
    @Environment(\.dismiss) private var dismiss
    @State var diagnostics: WidgetDiagnostics?
    @State private var busy = false
    @State var outcome: Outcome?
    @State private var confirmRestart = false

    enum Outcome {
        case requested, repairFailed, restarted, restartUnconfirmed
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Label("Widget", systemImage: "rectangle.3.group")
                    .font(.title2.bold())
                Spacer()
                if busy || support.recovery.isRunning {
                    ProgressView().controlSize(.small)
                }
            }
            GroupBox {
                VStack(spacing: 10) {
                    HStack {
                        Text("Widget in macOS").foregroundStyle(.secondary)
                        Spacer(minLength: 12)
                        placement
                    }
                    .accessibilityElement(children: .combine)
                    Divider()
                    HStack {
                        Text("Latest reading").foregroundStyle(.secondary)
                        Spacer(minLength: 12)
                        reading.multilineTextAlignment(.trailing)
                    }
                    .accessibilityElement(children: .combine)
                }
                .padding(8)
            }
            if support.recovery.installation == nil {
                Text("Repair requires the release app in Applications.").foregroundStyle(.secondary)
            } else {
                outcomeMessage
            }
            if canOfferRestart {
                Divider()
                Text("If gray bars remain, restart Notification Center, then reopen it from the menu bar.")
                    .foregroundStyle(.secondary)
                Button("Restart Notification Center…") { confirmRestart = true }
                    .disabled(busy || !support.canRepair)
            }
            Divider()
            HStack {
                Button("Check Again") { Task { await perform() } }
                    .disabled(busy)
                Button("Repair Widget") { Task { await perform(.repair) } }
                    .disabled(busy || !support.canRepair)
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(busy && diagnostics != nil)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(24)
        .frame(width: 460)
        .interactiveDismissDisabled(busy && diagnostics != nil)
        .task { if diagnostics == nil { await perform() } }
        .alert("Restart Notification Center?", isPresented: $confirmRestart) {
            Button("Cancel", role: .cancel) {}
            Button("Restart Now", role: .destructive) {
                Task { await perform(.confirmedRestart) }
            }
        } message: {
            Text("All widgets and notification banners on this Mac may briefly disappear. Your widget layout and settings will stay in place.")
        }
    }

    @ViewBuilder private var placement: some View {
        switch diagnostics?.placement {
        case .added:
            Label { Text("Widget found") } icon: { Image(systemName: "checkmark.circle.fill").foregroundStyle(.green) }
        case .notFound:
            Label { Text("No widget found") } icon: { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange) }
        case .unknown: Text("Unavailable")
        case nil: Text(verbatim: "—")
        }
    }

    @ViewBuilder private var reading: some View {
        switch diagnostics?.data {
        case .reading(let date): WidgetUpdatedLabel(updatedAt: date, now: .now, compact: true)
        case .disabled: Text("No providers enabled")
        case .empty: Text("No providers detected")
        case .storageUnavailable: Text("Shared storage unavailable")
        case .missing: Text("Waiting for update")
        case .unreadable: Text("Can’t read widget data")
        case nil: Text(verbatim: "—")
        }
    }

    @ViewBuilder private var outcomeMessage: some View {
        switch outcome {
        case nil where diagnostics?.placement == .notFound,
             .requested where diagnostics?.placement == .notFound:
            Text("Use Edit Widgets in Notification Center to add UsageNow.")
        case .requested:
            Text("Update requested. Open Notification Center to check the widget.")
        case .repairFailed:
            Text("Couldn’t repair the widget. Try again.").foregroundStyle(.red)
        case .restarted:
            Text("Notification Center restarted. Click the date to check the widget.")
        case .restartUnconfirmed:
            Text("Couldn’t confirm the restart.").foregroundStyle(.red)
        case nil:
            Text("UsageNow will reload its widgets using the data on this Mac. Your accounts and layout won’t change.")
        }
    }

    private var canOfferRestart: Bool {
        (outcome == .requested || outcome == .restartUnconfirmed) && diagnostics?.canTroubleshootDisplay == true
    }

    private enum Action { case check, repair, confirmedRestart }

    private func perform(_ action: Action = .check) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        switch action {
        case .check: break
        case .repair:
            outcome = await support.repair() ? .requested : .repairFailed
        case .confirmedRestart:
            guard support.canRepair, canOfferRestart else { return }
            let restarted = await NotificationCenterRestart.run(confirmed: true, installation: support.recovery.installation)
            outcome = restarted ? .restarted : .restartUnconfirmed
        }
        diagnostics = await support.check()
    }
}
