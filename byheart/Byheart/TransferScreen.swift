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
    /// Goes up each time, so an outcome comes into view even when it is the same one again.
    @State private var outcomes = 0
    /// Between the last imported file and the quotes that were here already.
    @State private var differences: [Difference] = []

    var body: some View {
        ScrollViewReader { scroller in
            ScrollView { sections.padding(16).id("sections") }
                .onChange(of: outcomes) {
                    withAnimation(.easeOut(duration: 0.15)) { scroller.scrollTo("sections", anchor: .top) }
                }
        }
        .primerScreen()
        .navigationTitle("Export and import")
        .fileImporter(isPresented: $isPicking, allowedContentTypes: [.json]) { show(read($0)) }
    }

    private var sections: some View {
        VStack(alignment: .leading, spacing: 24) {
            switch outcome {
            case .success(let message): Notice(.plain, symbol: "checkmark.circle") { Text(message) }
            case .failure(let message): Notice(.danger, symbol: "exclamationmark.octagon") { Text(message) }
            case nil: EmptyView()
            }
            if !differences.isEmpty { comparison }
            section("Back up", place) {
                Button("Export JSON", action: exportJSON).buttonStyle(PrimerButtonStyle(fillsWidth: true)).disabled(quotes.isEmpty)
                small("This file holds every quote with its tags and private notes, and can be imported again. Recently Deleted is not in it.")
                small(status).accessibilityIdentifier("last-export")
            }
            section("Read elsewhere", "Markdown opens in many other apps. It cannot be imported again.") {
                Toggle(isOn: $withNotes) { Text("Include private notes").font(.geist(15)) }
                    .frame(minHeight: 44)
                    // The switch is drawn a little wider than its frame, past the edge of the buttons.
                    .padding(.trailing, 2)
                    .accessibilityIdentifier("include-notes")
                Button("Export Markdown", action: exportMarkdown).buttonStyle(PrimerButtonStyle(fillsWidth: true)).disabled(quotes.isEmpty)
            }
            section("Import", "Pick a Byheart JSON file. It adds the quotes you do not have, including ones you deleted. Nothing is changed or removed.") {
                Button("Import JSON", action: pick).buttonStyle(PrimerButtonStyle(fillsWidth: true))
            }
        }
    }

    private var comparison: some View {
        section("Details that differ", "The file has other details for these quotes. Yours were kept.") {
            if differences.contains(where: \.hasMissing) {
                Button("Add missing details", action: addMissing).buttonStyle(PrimerButtonStyle(fillsWidth: true))
                small("This fills in what is empty here and adds tags. Nothing is replaced.").padding(.bottom, 4)
            }
            VStack(spacing: 0) {
                Text(differences.count == 1 ? "1 quote" : "\(differences.count) quotes")
                    .font(.geist(13, .semibold))
                    .padding(.horizontal, 16)
                    .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
                    .background(palette.header)
                LazyVStack(spacing: 0) {
                    // By place, because a file can hold the same quote twice.
                    ForEach(Array(differences.enumerated()), id: \.offset) { row($0.element) }
                }
            }
            .primerBox()
        }
    }

    private func row(_ difference: Difference) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(TextFold.singleLine(difference.saved.text)).font(.geist(15)).lineSpacing(3).lineLimit(3)
            details("Missing here", difference.missing)
            details("Different in the file", difference.other)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .overlay(alignment: .top) { Hairline() }
    }

    @ViewBuilder
    private func details(_ title: String, _ draft: QuoteDraft) -> some View {
        let lines = [
            ("Quote", draft.text), ("Author", draft.author), ("Source", draft.source), ("Page", draft.page),
            ("Note", draft.note), ("Tags", draft.tags.joined(separator: ", ")),
        ].filter { !$0.1.isEmpty }
        if !lines.isEmpty {
            Text(title).font(.geist(13, .medium)).padding(.top, 2)
            ForEach(lines, id: \.0) { name, value in
                Text(verbatim: "\(name): \(value)").font(.geist(13)).lineSpacing(2).foregroundStyle(palette.textMuted).textSelection(.enabled)
            }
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
            show(.failure("The export could not be written. \(error.localizedDescription)"))
        }
    }

    private func pick() {
        #if DEBUG
        if let file = DemoLibrary.file { return show(read(.success(file))) }
        #endif
        isPicking = true
    }

    private func read(_ picked: Result<URL, Error>) -> Outcome {
        differences = []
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
            differences = result.differences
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
            return .success(added + skipped + differing(""))
        } catch {
            return .failure(error.localizedDescription)
        }
    }

    private func addMissing() {
        do {
            let count = differences.count(where: \.hasMissing)
            differences = try Library(context).addMissing(from: differences)
            show(.success("Added details to \(count == 1 ? "1 quote" : "\(count) quotes")." + differing("still ")))
        } catch {
            show(.failure(SaveFailure.text("No details were added.", error)))
        }
    }

    private func differing(_ still: String) -> String {
        switch differences.count {
        case 0: ""
        case 1: " 1 \(still)has other details in the file."
        default: " \(differences.count) \(still)have other details in the file."
        }
    }

    private func show(_ new: Outcome) {
        outcome = new
        outcomes += 1
        switch new {
        case .success(let message), .failure(let message): AccessibilityNotification.Announcement(message).post()
        }
    }
}
