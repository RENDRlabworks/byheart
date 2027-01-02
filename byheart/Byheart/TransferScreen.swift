import ByheartCore
import ByheartKit
import SwiftData
import SwiftUI
import UIKit

struct TransferScreen: View {
    private enum Outcome {
        case success(String)
        case failure(String)
    }

    @Environment(\.byheartPalette) private var palette
    @Environment(\.modelContext) private var context
    @Query(Library.newestFirst) private var quotes: [Quote]
    @AppStorage(BackupReminder.lastExportKey, store: ByheartTheme.defaults) private var lastExport = 0.0
    @AppStorage(BackupReminder.lastChangeKey, store: ByheartTheme.defaults) private var lastChange = 0.0
    @State private var withNotes = false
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
                section("Back up", place) {
                    Button("Export JSON", action: exportJSON).buttonStyle(PrimerButtonStyle(fillsWidth: true)).disabled(quotes.isEmpty)
                    small("This file holds every quote with its tags and private notes, and can be imported again. Recently Deleted is not in it.")
                    small(status).accessibilityIdentifier("last-export")
                }
                section("Read elsewhere", "Markdown opens in many other apps. It cannot be imported again.") {
                    Toggle(isOn: $withNotes) { Text("Include private notes").font(.geist(15)) }
                        .frame(minHeight: 44)
                        .accessibilityIdentifier("include-notes")
                    Button("Export Markdown", action: exportMarkdown).buttonStyle(PrimerButtonStyle(fillsWidth: true)).disabled(quotes.isEmpty)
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

    private func small(_ text: String) -> some View {
        Text(text).font(.geist(13)).lineSpacing(2).foregroundStyle(palette.textMuted)
    }

    private var place: String {
        if quotes.isEmpty { return "There are no quotes to export yet." }
        return LibraryStorage.syncs
            ? "Your quotes are in your iCloud. A file is one more copy."
            : "Your quotes are only on this iPhone. Deleting the app deletes them."
    }

    private var status: String {
        guard let date = Date(stamp: lastExport) else { return "No JSON export yet." }
        let last = "Last JSON export: \(date.formatted(date: .long, time: .shortened))."
        let isChanged = BackupReminder.isChanged(since: date, newest: quotes.first?.dateAdded, lastChange: Date(stamp: lastChange))
        return isChanged ? last + " It does not have your latest changes." : last
    }

    private func exportJSON() {
        export(as: "json", { try $0.json() }) { written, action in
            // What is copied is gone with the next copy, and a print cannot be imported.
            if ![.copyToPasteboard, .print].contains(action) { lastExport = written.timeIntervalSince1970 }
        }
    }

    private func exportMarkdown() {
        export(as: "md", { Data($0.markdown(withNotes: withNotes).utf8) })
    }

    /// Written when it is asked for, so every change up to then is in it.
    private func export(
        as type: String, _ contents: (Backup) throws -> Data,
        onDone: @escaping (_ written: Date, _ action: UIActivity.ActivityType) -> Void = { _, _ in }
    ) {
        outcome = nil
        do {
            let backup = try Library(context).backup()
            let folder = URL.temporaryDirectory.appending(path: "Export", directoryHint: .isDirectory)
            try? FileManager.default.removeItem(at: folder)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let day = Date.now.formatted(Date.ISO8601FormatStyle(timeZone: .current).year().month().day())
            let file = folder.appending(path: "Byheart \(day).\(type)")
            try contents(backup).write(to: file)
            ShareSheet.open(file) { onDone(backup.exportedAt, $0) }
        } catch {
            outcome = .failure("The export could not be written. \(error.localizedDescription)")
        }
    }

    private func read(_ picked: Result<URL, Error>) -> Outcome {
        do {
            let url = try picked.get()
            let isScoped = url.startAccessingSecurityScopedResource()
            defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
            let backup = try Backup(json: Data(contentsOf: url))
            let result: Library.ImportResult
            do {
                result = try Library(context).restore(backup)
            } catch {
                return .failure(SaveFailure.text("Nothing was imported.", error))
            }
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
