import SwiftUI

/// Every release's changes, read from the CHANGELOG.md bundled with the
/// app and its translations, so it works offline and matches the
/// installed version.
struct ChangelogView: View {
    static let onlineURL = URL(string: "https://github.com/usagenow/usagenow/blob/main/CHANGELOG.md")!

    enum Page { case whatsNew, specialThanks }

    var changelog: Changelog? = .bundled()
    var page: Page = .whatsNew

    private var title: LocalizedStringKey {
        page == .specialThanks ? "Special Thanks" : "What’s New"
    }

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title)
                .font(.title3.weight(.semibold))
                .padding([.horizontal, .top], 20)
                .padding(.bottom, 12)

            Divider()

            if let changelog {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 22) {
                        switch page {
                        case .whatsNew:
                            ForEach(changelog.releases) { release in
                                ReleaseView(release: release)
                            }
                        case .specialThanks:
                            Text("Thank you to everyone who has contributed to UsageNow.")
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                            ForEach(changelog.credits) { credit in
                                HStack(alignment: .firstTextBaseline, spacing: 10) {
                                    Image(systemName: "heart.fill")
                                        .foregroundStyle(.pink)
                                        .accessibilityHidden(true)
                                    Text(Self.rendered(credit.item))
                                        .font(.headline)
                                        .textSelection(.enabled)
                                    Spacer()
                                    Text("Version \(credit.version)")
                                        .font(.callout)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                    .padding(20)
                }
            } else {
                VStack(spacing: 8) {
                    Text("The list of changes isn’t included in this build.")
                        .foregroundStyle(.secondary)
                    Link(destination: Self.onlineURL) { Text("View on GitHub") }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            Divider()
            HStack {
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
            .padding(12)
        }
        .frame(width: 520, height: page == .specialThanks ? 320 : 480)
    }
}

private struct ReleaseView: View {
    let release: Changelog.Release

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("Version \(release.version)")
                    .font(.headline)
                if release.version == AppInfo.version {
                    Text("Installed")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .background(Palette.badgeFill, in: .capsule)
                }
            }

            ForEach(release.sections) { section in
                VStack(alignment: .leading, spacing: 6) {
                    if let title = section.title {
                        Text(Self.localizedTitle(title))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .textCase(.uppercase)
                    }
                    ForEach(Array(section.items.enumerated()), id: \.offset) { _, item in
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(verbatim: "•")
                                .foregroundStyle(.secondary)
                            Text(ChangelogView.rendered(item))
                                .font(.callout)
                                .textSelection(.enabled)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
        }
    }

    /// Every translation keeps the English headings; they follow the
    /// app's language here.
    private static func localizedTitle(_ title: String) -> String {
        switch title {
        case "Added": String(localized: "Added")
        case "Development": String(localized: "Development")
        case "Changed": String(localized: "Changed")
        case "Fixed": String(localized: "Fixed")
        case Changelog.thanksTitle: String(localized: "Special Thanks")
        case "Removed": String(localized: "Removed")
        default: title
        }
    }
}

extension ChangelogView {
    static func rendered(_ item: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: item, options: options)) ?? AttributedString(item)
    }
}

#if DEBUG
#Preview {
    ChangelogView(changelog: Changelog(markdown: """
        ## 0.6.1

        ### Added

        - **Notifications about limits.** Turn them on in **Settings › Notifications**.

        ### Fixed

        - A very long line in a session file is skipped without being loaded.
        """))
}
#endif
