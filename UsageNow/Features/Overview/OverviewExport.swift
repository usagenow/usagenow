import SwiftUI
import UniformTypeIdentifiers

struct OverviewExport: View {
    let states: [ProviderState]
    let history: QuotaHistory
    let privacyMode: Bool
    @State private var file: CSVFile?
    @State private var presenting = false
    @State private var error: LocalizedStringKey?

    var body: some View {
        Menu {
            ForEach([OverviewPeriod.week, .month]) { period in
                Button { prepare(period) } label: { Text(period.title) }
            }
        } label: {
            Label("Export CSV", systemImage: "square.and.arrow.up")
        }
        .help(privacyMode ? Text("Export is unavailable in Privacy Mode.") : Text("Export CSV"))
        .disabled(privacyMode || states.isEmpty)
        .fileExporter(isPresented: $presenting, document: file, contentType: .commaSeparatedText,
                      defaultFilename: file?.filename) { result in
            if case .failure = result { error = "Couldn’t save the CSV file." }
            file = nil
        }
        .onChange(of: presenting) { if !presenting { file = nil } }
        .onChange(of: privacyMode) {
            if privacyMode { presenting = false; file = nil }
        }
        .alert("Export CSV", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK") { error = nil }
        } message: {
            if let error { Text(error) }
        }
    }

    private func prepare(_ period: OverviewPeriod) {
        guard !privacyMode else { return }
        guard let data = OverviewCSV.data(states: states, history: history, period: period, now: .now) else {
            error = "No history to export for this selection."
            return
        }
        file = CSVFile(data: data, filename: "UsageNow-\(period.rawValue)d")
        presenting = true
    }
}

private struct CSVFile: FileDocument {
    static let readableContentTypes = [UTType.commaSeparatedText]
    let data: Data
    let filename: String

    init(data: Data, filename: String) {
        self.data = data
        self.filename = filename
    }

    init(configuration: ReadConfiguration) throws {
        throw CocoaError(.fileReadUnsupportedScheme)
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
