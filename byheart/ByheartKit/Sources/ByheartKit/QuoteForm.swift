import ByheartCore
import SwiftData
import SwiftUI

/// The form for adding and editing a quote, in the app and in the share sheet.
public struct QuoteForm: View {
    @Environment(\.byheartPalette) private var palette
    public enum Mode {
        case add
        case edit(Quote)
        /// What another app sent. Leaves out the page to stay quick.
        case share(QuoteDraft)
        /// What was left in the share sheet.
        case finish(UnfinishedQuote)
    }

    private enum Field { case text, author, source, page, note }

    /// What was left in this form the last time.
    private enum Leftover {
        case fits
        /// The saved quote has another change in the same place.
        case clashes
    }

    /// What discarding everything in the form is for.
    private enum Discarding: Identifiable {
        case toClose, toStartOver
        var id: Self { self }
    }

    @Environment(\.modelContext) private var context
    @Environment(\.voiceInput) private var voice
    @FocusState private var focus: Field?
    @FocusState private var isTagging: Bool
    @State private var work: UnfinishedQuote
    /// The same as it was when the form opened.
    @State private var opened: UnfinishedQuote
    @State private var leftover: Leftover?
    @State private var choices: [TagChoice] = []
    @State private var duplicate: Quote?
    @State private var problem: String?
    /// Goes up each time, so a problem comes into view even when it is the same one again.
    @State private var failures = 0
    @State private var asking: Discarding?
    @State private var answer: Discarding?
    @State private var isFinished = false

    private let mode: Mode
    private let holdOpen: (Bool) -> Void
    private let onClose: () -> Void

    /// `holdOpen` hears whether a swipe may close the form. Only a sheet that SwiftUI did not open has to ask for it.
    public init(_ mode: Mode, holdOpen: @escaping (Bool) -> Void = { _ in }, onClose: @escaping () -> Void) {
        self.mode = mode
        self.holdOpen = holdOpen
        self.onClose = onClose
        let start = Self.start(of: mode)
        _work = State(initialValue: start)
        _opened = State(initialValue: start)
    }

    private static func start(of mode: Mode) -> UnfinishedQuote {
        switch mode {
        case .add: UnfinishedQuote()
        case .edit(let quote): UnfinishedQuote(id: quote.uuid, from: quote.draft)
        case .share(let sent): UnfinishedQuote(from: sent)
        case .finish(let left): left
        }
    }

    public var body: some View {
        NavigationStack {
            ScrollViewReader { scroller in
                ScrollView {
                    fields.padding(16).id("form")
                }
                .scrollDismissesKeyboard(.interactively)
                .keepsTypingInView()
                .onChange(of: duplicate) { _, found in
                    guard found != nil else { return }
                    closeKeyboard()
                    reveal("form", with: scroller)
                }
                .onChange(of: failures) {
                    closeKeyboard()
                    reveal("form", with: scroller)
                }
                // Suggestions open under the last field, where the keyboard would cover them.
                .onChange(of: isTagging) { _, now in
                    if now { reveal("tags", with: scroller, after: .milliseconds(400)) }
                }
                .onChange(of: work.typedTag) {
                    if isTagging { reveal("tags", with: scroller) }
                }
            }
            .primerScreen()
            .keepsSwipeBack()
            .navigationTitle(isEdit ? "Edit quote" : "Add quote")
            .toolbar {
                FlatToolbarItem(.cancellationAction) {
                    Button(action: cancel) { Text("Cancel").font(.geist(16)) }
                }
                FlatToolbarItem(.confirmationAction) {
                    Button { save() } label: { Text("Save").font(.geist(16, .semibold)) }
                        .disabled(!work.draft.isSavable || isTalking)
                        .accessibilityIdentifier("save")
                }
            }
        }
        .tint(palette.tint)
        .interactiveDismissDisabled(isUnsaved)
        .onChange(of: isUnsaved) { _, now in holdOpen(now) }
        .sheet(item: $asking, onDismiss: discard, content: question)
        .onAppear(perform: begin)
        .onChange(of: work.draft.text) { duplicate = nil }
        .modifier(Keeping(work: work, keep: keep))
    }

    /// Waits a moment first, so the scroll view already knows its new size.
    private func reveal(_ id: String, with scroller: ScrollViewProxy, after delay: Duration = .milliseconds(50)) {
        Task {
            try? await Task.sleep(for: delay)
            withAnimation(.easeOut(duration: 0.15)) { scroller.scrollTo(id, anchor: .top) }
        }
    }

    private var isTalking: Bool { voice.map { $0.phase != .idle } ?? false }

    /// What was left here before is kept anyway, so only what is new can get lost.
    private var isUnsaved: Bool { work.entry != opened.entry || isTalking }

    private var isEdit: Bool {
        if case .edit = mode { true } else { false }
    }

    private var isShare: Bool {
        if case .share = mode { true } else { false }
    }

    private var fields: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let problem {
                Notice(.danger, symbol: "exclamationmark.octagon") { Text(problem) }
            }
            if let duplicate {
                duplicateNotice(duplicate)
            }
            if let leftover {
                leftoverNotice(leftover)
            }
            labeled("Quote") {
                if let voice, !isShare {
                    VoiceBar(voice: voice, text: $work.draft.text, isFocused: focus == .text, focus: { focus = .text }, willListen: closeKeyboard) {
                        box("Quote", $work.draft.text, .text, prompt: "What did they say?", lines: 3...12)
                    }
                } else {
                    input("Quote", $work.draft.text, .text, prompt: "What did they say?", lines: isShare ? 4...10 : 5...12)
                }
            }
            labeled("Author") {
                input("Author", $work.draft.author, .author, prompt: "Optional").textInputAutocapitalization(.words)
            }
            labeled("Source") {
                input("Source", $work.draft.source, .source, prompt: "Book, talk or article").textInputAutocapitalization(.sentences)
            }
            if !isShare {
                labeled("Page") { input("Page", $work.draft.page, .page, prompt: "Optional") }
                note
            }
            labeled("Tags") {
                TagField(tags: $work.draft.tags, typed: $work.typedTag, choices: choices, focus: $isTagging)
            }
            .id("tags")
            // Out of the way, for everyone who only wants to save.
            if isShare { note }
        }
    }

    private var note: some View {
        labeled("Note") { input("Note", $work.draft.note, .note, prompt: "Why it matters to you", lines: 2...8) }
    }

    private func labeled(_ label: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.geist(14, .semibold)).accessibilityHidden(true)
            content()
        }
    }

    private func closeKeyboard() {
        focus = nil
        isTagging = false
    }

    private func input(_ label: String, _ value: Binding<String>, _ field: Field, prompt: String, lines: ClosedRange<Int>? = nil) -> some View {
        box(label, value, field, prompt: prompt, lines: lines)
            .primerField(isFocused: focus == field) { focus = field }
    }

    /// The text box alone, without its frame.
    private func box(_ label: String, _ value: Binding<String>, _ field: Field, prompt: String, lines: ClosedRange<Int>? = nil) -> some View {
        Group {
            let prompt = Text(prompt).foregroundStyle(palette.textMuted)
            if let lines {
                TextField(label, text: value, prompt: prompt, axis: .vertical).lineLimit(lines).lineSpacing(3)
            } else {
                TextField(label, text: value, prompt: prompt).submitLabel(.next).onSubmit { advance(from: field) }
            }
        }
        .focused($focus, equals: field)
        .accessibilityIdentifier("\(label.lowercased())-input")
    }

    private func advance(from field: Field) {
        focus = switch field {
        case .text: .author
        case .author: .source
        case .source: isShare ? nil : .page
        case .page: .note
        case .note: nil
        }
    }

    private func duplicateNotice(_ quote: Quote) -> some View {
        Notice(.attention, symbol: "exclamationmark.triangle") {
            Text("You already saved this quote").font(.geist(14, .semibold))
            Text(TextFold.singleLine(quote.text)).lineLimit(2).foregroundStyle(palette.textMuted)
            link(toSaved: quote)
            Button("Save anyway") { save(evenIfSaved: true) }.buttonStyle(PrimerButtonStyle())
        }
    }

    @ViewBuilder
    private func leftoverNotice(_ leftover: Leftover) -> some View {
        if leftover == .clashes, case .edit(let quote) = mode {
            Notice(.attention, symbol: "exclamationmark.triangle") {
                Text("The saved quote has changed too").font(.geist(14, .semibold))
                Text("These are your changes from last time. Save them to replace the quote in your library, or discard them to keep it as it is.")
                link(toSaved: quote)
                Button("Discard changes") { ask(.toStartOver) }.buttonStyle(PrimerButtonStyle())
            }
        } else {
            Notice(.plain, symbol: "clock.arrow.circlepath") {
                Text(isEdit ? "You had not saved these changes yet, so they are still here." : "You had not saved this quote yet, so it is still here.")
                Button(isEdit ? "Discard changes" : "Start fresh") { ask(.toStartOver) }.buttonStyle(PrimerButtonStyle())
            }
        }
    }

    private func link(toSaved quote: Quote) -> some View {
        NavigationLink {
            QuoteReader(quote).navigationTitle("Saved quote").flatBackButton()
        } label: {
            Text("View saved quote").font(.geist(14, .medium)).foregroundStyle(palette.tint).frame(minHeight: 32).contentShape(Rectangle())
        }
        .accessibilityIdentifier("view-saved")
    }

    // MARK: Keeping what is not saved

    private var place: DraftStore.Place {
        switch mode {
        case .add: .new
        case .edit(let quote): .edit(quote.uuid)
        case .share, .finish: .share(work.id)
        }
    }

    private func begin() {
        let library = Library(context)
        choices = library.tagChoices()
        bringBack(library)
        if work.draft.text.isEmpty { focus = .text }
    }

    /// Goes on with what was left here the last time.
    private func bringBack(_ library: Library) {
        guard !work.isChanged, var left = DraftStore.shared.quote(in: place) else { return }
        // The app can be closed right after it saved. Then this is in the library already.
        let isSaved: Bool
        var fits = true
        if case .edit(let quote) = mode {
            fits = left.follow(quote.draft)
            isSaved = !left.isChanged
        } else {
            isSaved = (try? library.quote(left.id)) != nil
        }
        if isSaved { return DraftStore.shared.forget(place) }
        work = left
        opened = left
        leftover = fits ? .fits : .clashes
    }

    private func keep() {
        if isFinished { return }
        // The form still has everything, so a full disk is no reason to get in the way here. Saving says so.
        if work.isChanged { try? DraftStore.shared.keep(work, in: place) } else { DraftStore.shared.forget(place) }
    }

    /// The quote is saved or not wanted, so there is nothing to keep.
    private func finish() {
        isFinished = true
        DraftStore.shared.forget(place)
        onClose()
    }

    private func cancel() {
        if isUnsaved { return ask(.toClose) }
        // Here already, because iOS can end the share extension before the form disappears.
        keep()
        onClose()
    }

    private func ask(_ reason: Discarding) {
        closeKeyboard()
        asking = reason
    }

    private func question(_ reason: Discarding) -> some View {
        ConfirmSheet(
            title: isEdit ? "Discard your changes?" : "Discard this quote?",
            message: isEdit ? "The saved quote stays as it is." : "You have not saved it, and this cannot be undone.",
            action: isEdit ? "Discard changes" : "Discard quote", refusal: "Keep editing"
        ) {
            answer = reason
        }
    }

    /// Once the question has slid away, because iOS cannot close two sheets at the same time.
    private func discard() {
        switch answer {
        case .toClose: finish()
        case .toStartOver:
            DraftStore.shared.forget(place)
            work = Self.start(of: mode)
            opened = work
            leftover = nil
            duplicate = nil
            problem = nil
            if work.draft.text.isEmpty { focus = .text }
        case nil: break
        }
        answer = nil
    }

    // MARK: Saving

    private func save(evenIfSaved: Bool = false) {
        // A second tap can still arrive while the form slides away.
        if isFinished { return }
        let entry = work.entry, library = Library(context)
        problem = nil
        do {
            switch mode {
            case .edit(let quote):
                let isReworded = TextFold.duplicateKey(entry.text) != TextFold.duplicateKey(quote.text)
                if isReworded, !evenIfSaved, let match = try library.duplicate(of: entry.text, besides: quote) { return warn(match) }
                try library.update(quote, with: entry)
            case .add, .share, .finish:
                // The same quote can be open in the share sheet and in the app. Whichever saves first is the one that counts.
                if !evenIfSaved, let match = try library.duplicate(of: entry.text, id: work.id) { return warn(match) }
                let isTaken = try library.quote(work.id) != nil
                try library.add(entry, id: isTaken ? UUID() : work.id)
            }
            finish()
        } catch {
            let message = SaveFailure.text("This quote could not be saved.", error)
            problem = message
            failures += 1
            AccessibilityNotification.Announcement(message).post()
        }
    }

    private func warn(_ match: Quote) {
        duplicate = match
        AccessibilityNotification.Announcement("You already saved this quote").post()
    }
}

/// Saves what is typed for the next time: shortly after typing stops, and whenever the form leaves the screen.
private struct Keeping: ViewModifier {
    @Environment(\.scenePhase) private var scenePhase
    let work: UnfinishedQuote
    let keep: () -> Void

    func body(content: Content) -> some View {
        content
            .task(id: work) {
                try? await Task.sleep(for: .milliseconds(500))
                if !Task.isCancelled { keep() }
            }
            .onChange(of: scenePhase) { _, phase in
                if phase != .active { keep() }
            }
            // In the share sheet the phase never changes. The app that opened it says when it goes away.
            .onReceive(NotificationCenter.default.publisher(for: .NSExtensionHostWillResignActive).receive(on: DispatchQueue.main)) { _ in keep() }
            .onDisappear(perform: keep)
    }
}
