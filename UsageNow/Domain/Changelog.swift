import Foundation

/// The project's CHANGELOG.md, shipped in the app bundle and read into
/// releases for the What's New window.
struct Changelog: Equatable, Sendable {
    struct Release: Equatable, Sendable, Identifiable {
        let version: String
        var sections: [Section]

        var id: String { version }
    }

    struct Section: Equatable, Sendable, Identifiable {
        /// "Added", "Changed", "Fixed"… or nil for items listed straight
        /// under a version.
        let title: String?
        var items: [String]

        var id: String { title ?? "" }
    }

    var releases: [Release]

    /// Add one Markdown bullet with profile and PR links under this heading
    /// in the English changelog. About and all translations share the credits.
    static let thanksTitle = "Special Thanks"

    struct Credit: Identifiable, Equatable, Sendable {
        let version: String
        let item: String
        var id: String { item }
    }

    var credits: [Credit] {
        var seen = Set<String>()
        return releases.flatMap { release in
            release.sections.filter { $0.title == Self.thanksTitle }
                .flatMap(\.items)
                .filter { seen.insert($0).inserted }
                .map { Credit(version: release.version, item: $0) }
        }
    }

    init(releases: [Release]) {
        self.releases = releases
    }

    /// The changelog bundled with this build, in the language UsageNow
    /// runs in, or nil when it's missing.
    static func bundled(in bundle: Bundle = .main) -> Changelog? {
        bundled(in: bundle, language: bundle.preferredLocalizations.first)
    }

    /// CHANGELOG.md, with each release replaced by its translation from
    /// `CHANGELOG.<language>.md` where that file has one. A release not
    /// translated yet stays in English.
    static func bundled(in bundle: Bundle, language: String?) -> Changelog? {
        guard let english = read("CHANGELOG", in: bundle) else { return nil }
        guard let code = language.flatMap({ Locale(identifier: $0).language.languageCode?.identifier }),
              code != "en",
              let translation = read("CHANGELOG.\(code)", in: bundle) else { return english }
        return english.translated(by: translation)
    }

    /// Each release in `translation`'s words where it has them, and as it
    /// is where it doesn't. Only versions this changelog lists are kept.
    func translated(by translation: Changelog) -> Changelog {
        let translated = Dictionary(translation.releases.map { ($0.version, $0) }) { first, _ in first }
        return Changelog(releases: releases.map { release in
            guard var localized = translated[release.version] else { return release }
            localized.sections.removeAll { $0.title == Self.thanksTitle }
            localized.sections += release.sections.filter { $0.title == Self.thanksTitle }
            return localized
        })
    }

    private static func read(_ name: String, in bundle: Bundle) -> Changelog? {
        guard let url = bundle.url(forResource: name, withExtension: "md"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        let changelog = Changelog(markdown: text)
        return changelog.releases.isEmpty ? nil : changelog
    }

    /// Reads `## version`, `### section`, and `- item` lines. An item may
    /// wrap onto indented lines. Anything before the first version — the
    /// title and introduction — is skipped.
    init(markdown: String) {
        var releases: [Release] = []
        var lastItemIsOpen = false

        for rawLine in markdown.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)

            if line.hasPrefix("## ") {
                releases.append(Release(version: Self.text(after: "## ", in: line), sections: []))
                lastItemIsOpen = false
            } else if line.hasPrefix("### ") {
                guard !releases.isEmpty else { continue }
                releases[releases.count - 1].sections.append(
                    Section(title: Self.text(after: "### ", in: line), items: [])
                )
                lastItemIsOpen = false
            } else if line.hasPrefix("- ") {
                guard !releases.isEmpty else { continue }
                let item = Self.text(after: "- ", in: line)
                if releases[releases.count - 1].sections.isEmpty {
                    releases[releases.count - 1].sections.append(Section(title: nil, items: []))
                }
                let last = releases[releases.count - 1].sections.count - 1
                releases[releases.count - 1].sections[last].items.append(item)
                lastItemIsOpen = true
            } else if line.isEmpty {
                lastItemIsOpen = false
            } else if lastItemIsOpen, rawLine.first?.isWhitespace == true {
                let section = releases[releases.count - 1].sections.count - 1
                let items = releases[releases.count - 1].sections[section].items
                releases[releases.count - 1].sections[section].items[items.count - 1] += " " + line
            }
        }

        self.releases = releases.filter { release in
            // Development notes are kept in the repository, not presented
            // as an already shipped release in What's New.
            release.version.lowercased() != "unreleased" && release.sections.contains { !$0.items.isEmpty }
        }
    }

    private static func text(after prefix: String, in line: String) -> String {
        String(line.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
    }
}
