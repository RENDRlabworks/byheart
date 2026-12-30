import ByheartCore
import ByheartKit
import SwiftData
import SwiftUI
import UIKit

struct TransferScreen: View {
    @Environment(\.byheartPalette) private var palette
    private struct Files {
        let json: URL
        let markdown: URL
    }

    private enum Outcome {
        case success(String)
        case failure(String)
    }

    private struct Export: Identifiable {
        let file: URL
        let isBackup: Bool
        var id: URL { file }
    }

    @Environment(\.modelContext) private var context
    @Query(Library.newestFirst) private var quotes: [Quote]
    @AppStorage(BackupReminder.lastExportKey, store: ByheartTheme.defaults) private var lastExport = 0.0
    @State private var files: Files?
    @State private var exporting: Export?
    @State private var isPicking = false
    @State private var outcome: Outcome?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                switch outcome {
                case .success(let message): Notice(.plain, symbol: "checkmark.circle") { Text(message) }
                case .failure(let message): Notice(.danger, symbol: "exclamationmark.octagon") { Text(message) }
                case nil: EmptyView()
                }
                section("Export", quotes.isEmpty ? "There are no quotes to export yet." : "JSON holds everything and can be imported again. Markdown is for reading elsewhere.") {
                    export("Export JSON", files?.json, isBackup: true)
                    export("Export Markdown", files?.markdown, isBackup: false)
                    Text(status).font(.geist(13)).foregroundStyle(palette.textMuted).accessibilityIdentifier("last-export")
                }
                section("Import", "Pick a Byheart JSON file. Quotes you already have are skipped, and nothing is changed or removed.") {
                    Button("Import JSON") { isPicking = true }
                        .buttonStyle(PrimerButtonStyle(fillsWidth: true))
                }
            }
            .padding(16)
        }
        .primerScreen()
        .navigationTitle("Export and import")
        .task(id: quotes.count) { writeFiles() }
        .sheet(item: $exporting) { export in
            ShareSheet(file: export.file) { isDone in
                // Only a JSON file can bring the library back, so only that counts as a backup.
                if isDone, export.isBackup { lastExport = Date.now.timeIntervalSince1970 }
                exporting = nil
            }
            .ignoresSafeArea()
            .presentationDetents([.medium, .large])
        }
        .fileImporter(isPresented: $isPicking, allowedContentTypes: [.json]) { result in
            outcome = read(result)
            if let outcome { announce(outcome) }
        }
    }

    private func section(_ title: String, _ explanation: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.geist(16, .semibold)).accessibilityAddTraits(.isHeader)
            Text(explanation).font(.geist(14)).lineSpacing(2).foregroundStyle(palette.textMuted).padding(.bottom, 4)
            content()
        }
    }

    private func export(_ title: String, _ file: URL?, isBackup: Bool) -> some View {
        Button(title) { exporting = file.map { Export(file: $0, isBackup: isBackup) } }
            .buttonStyle(PrimerButtonStyle(fillsWidth: true))
            .disabled(file == nil)
    }

    private var status: String {
        guard let date = Date(stamp: lastExport) else { return "No JSON export yet." }
        return "Last JSON export: \(date.formatted(date: .long, time: .shortened))"
    }

    private func writeFiles() {
        guard !quotes.isEmpty else { return files = nil }
        do {
            let backup = try Library(context).backup()
            let folder = URL.temporaryDirectory.appending(path: "Export", directoryHint: .isDirectory)
            try? FileManager.default.removeItem(at: folder)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let name = "Byheart \(Date.now.formatted(Date.ISO8601FormatStyle(timeZone: .current).year().month().day()))"
            let new = Files(json: folder.appending(path: "\(name).json"), markdown: folder.appending(path: "\(name).md"))
            try backup.json().write(to: new.json)
            try Data(backup.markdown().utf8).write(to: new.markdown)
            files = new
        } catch {
            files = nil
            outcome = .failure("The export could not be written. \(error.localizedDescription)")
        }
    }

    private func read(_ picked: Result<URL, Error>) -> Outcome {
        do {
            let url = try picked.get()
            let isScoped = url.startAccessingSecurityScopedResource()
            defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
            let result = try Library(context).restore(Backup(json: Data(contentsOf: url)))
            let added = switch result.added {
            case 0: "No new quotes."
            case 1: "Imported 1 quote."
            default: "Imported \(result.added) quotes."
            }
            let skipped = switch result.alreadySaved {
            case 0: ""
            case 1: " 1 was already in your library."
            default: " \(result.alreadySaved) were already in your library."
            }
            return .success(added + skipped)
        } catch {
            return .failure(error.localizedDescription)
        }
    }

    private func announce(_ outcome: Outcome) {
        switch outcome {
        case .success(let message), .failure(let message): AccessibilityNotification.Announcement(message).post()
        }
    }
}

/// The system share sheet. `ShareLink` shows the same one but never says whether anything was saved.
private struct ShareSheet: UIViewControllerRepresentable {
    let file: URL
    let onFinish: (Bool) -> Void

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let sheet = UIActivityViewController(activityItems: [file], applicationActivities: nil)
        sheet.completionWithItemsHandler = { _, isDone, _, _ in onFinish(isDone) }
        return sheet
    }

    func updateUIViewController(_ sheet: UIActivityViewController, context: Context) {}
}
