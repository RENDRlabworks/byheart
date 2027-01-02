import ByheartCore
import ByheartKit
import SwiftData
import SwiftUI
import UIKit

enum Route: Hashable {
    case quote(UUID)
    case tags
    case tag(UUID)
    case settings
    case transfer
    case themes
    case trash
    case help
    case topics
    case widgets
}

struct RootView: View {
    @Binding var theme: ByheartTheme
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @State private var path: [Route] = []
    @State private var browsing = Browsing()
    @State private var daily = DailyQuote(catalog: CatalogFile.atLaunch)
    @State private var voice = Self.makeVoice()
    @State private var toast: Toast?
    /// From a tag that was being edited, shown on the list it leaves for.
    @State private var tagProblem: Problem?
    @State private var isAdding = false
    @State private var editing: Quote?
    @State private var sharing: SharedQuote?
    /// Left in the share sheet of another app before it was saved.
    @State private var unfinished: UnfinishedQuote?
    @State private var finishing: UnfinishedQuote?
    @State private var discarding: UnfinishedQuote?
    @State private var reloads = 0
    private let router = NotificationRouter.shared

    var body: some View {
        NavigationStack(path: $path) {
            QuoteListScreen(
                browsing: browsing, today: daily.today, new: daily.today.flatMap(daily.catalog.quote),
                unfinished: unfinished.map { quote in
                    UnfinishedNotice(quote: quote, resume: { finishing = quote }, discard: { discarding = quote })
                },
                act: act, actOnNew: actOnNew,
                add: { isAdding = true }, export: { path.append(.transfer) }, changed: refreshDaily, reload: { reloads += 1 }
            )
                .id(reloads)
                .primerScreen()
                .overlay(alignment: .bottom) { ToastBar(toast: $toast) }
                .keepsSwipeBack()
                .navigationTitle("Byheart")
                .toolbar {
                    FlatToolbarItem(.topBarLeading) {
                        NavigationLink(value: Route.settings) { Label("Settings", systemImage: "gearshape") }
                    }
                    FlatToolbarItem(.topBarTrailing) {
                        NavigationLink(value: Route.tags) { Label("Tags", systemImage: "tag") }
                    }
                    FlatToolbarItem(.topBarTrailing) {
                        Button { isAdding = true } label: { Label("Add quote", systemImage: "plus") }
                    }
                }
                .navigationDestination(for: Route.self) { screen(for: $0).flatBackButton() }
        }
        .sheet(isPresented: $isAdding) {
            QuoteForm(.add) { isAdding = false }
        }
        .sheet(item: $editing) { quote in
            QuoteForm(.edit(quote)) { editing = nil }
        }
        .sheet(item: $finishing, onDismiss: lookInShareSheet) { quote in
            QuoteForm(.finish(quote)) { finishing = nil }
        }
        .sheet(item: $discarding) { quote in
            ConfirmSheet(title: "Discard this quote?", message: "You have not saved it, and this cannot be undone.", action: "Discard quote") {
                DraftStore.shared.forget(.share(quote.id))
                lookInShareSheet()
            }
        }
        .sheet(item: $sharing) { ShareScreen(quote: $0) }
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .active {
                try? Library(context).emptyTrash(onlyExpired: true)
                lookInShareSheet()
            }
            // Also on the way out, so tomorrow's notification has the latest wording.
            refreshDaily()
            if phase == .active { Task { await updateCatalog() } }
        }
        .onChange(of: path) {
            // What it offers may no longer be possible by the time the library is back.
            if !path.isEmpty { toast = nil }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
            refreshDaily()
        }
        .onChange(of: router.opened, initial: true) { _, id in
            guard let id else { return }
            path = [.quote(id)]
            router.opened = nil
        }
        // A tap on the widget.
        .onOpenURL { router.opened = DailyPage.id(in: $0) }
        // After the sheets, which take it from here.
        .environment(\.voiceInput, voice)
    }

    private static func makeVoice() -> any VoiceInput {
        #if DEBUG
        if DemoLibrary.isRequested, !DemoVoice.isReal { return DemoVoice() }
        #endif
        return VoiceListener()
    }

    @ViewBuilder
    private func screen(for route: Route) -> some View {
        switch route {
        case .quote(let id):
            let new = daily.catalog.quote(id)
            QuoteScreen(id: id, new: new, topics: new.map(daily.catalog.topicNames) ?? [], add: add, share: { sharing = $0 }) { act(.delete, $0) }
        case .tags: TagListScreen(problem: $tagProblem)
        case .tag(let id): TagScreen(id: id) { tagProblem = $0 }
        case .settings: SettingsScreen(theme: theme, daily: daily, refreshDaily: refreshDaily)
        case .transfer: TransferScreen()
        case .themes: ThemeScreen(selection: $theme)
        case .trash: TrashScreen()
        case .help: HelpScreen()
        case .topics: TopicScreen(catalog: daily.catalog, changed: refreshDaily)
        case .widgets: WidgetScreen()
        }
    }

    private func lookInShareSheet() {
        unfinished = Library(context).leftInShareSheet()
    }

    private func refreshDaily() {
        daily.refresh(context)
        daily.schedule(context)
    }

    private func updateCatalog() async {
        #if DEBUG
        if DemoLibrary.isRequested { return }
        #endif
        guard daily.source != .library, let newer = await CatalogFile.newer(than: daily.catalog) else { return }
        daily.catalog = newer
        refreshDaily()
    }

    /// Makes a change from the library. When that fails, a message says so and offers the same change again.
    private func attempt(_ message: String, change: @escaping () throws -> Void) {
        Problem.attempt(message, report: { problem in
            if let problem {
                toast = Toast(problem)
            } else if toast?.isFailure == true {
                toast = nil
            }
        }, change: change)
    }

    private func add(_ new: CatalogQuote) throws {
        // Lowercase like the tags people type.
        let tags = daily.catalog.topicNames(of: new).map { $0.lowercased() }
        try Library(context).add(new, tags: tags)
    }

    private func actOnNew(_ action: NewQuoteAction, _ new: CatalogQuote) {
        switch action {
        case .add:
            attempt("This quote could not be added.") {
                try add(new)
                toast = Toast("Added to your library")
            }
        case .another:
            daily.showAnother(context)
            daily.schedule(context)
        case .copy:
            Clipboard.system.copy(new.draft.shareText) { toast = Toast("Copied") }
        case .share: sharing = SharedQuote(new)
        case .topics: path.append(.topics)
        }
    }

    private func act(_ action: QuoteAction, _ quote: Quote) {
        let library = Library(context)
        switch action {
        case .edit: editing = quote
        case .copy:
            Clipboard.system.copy(quote.draft.shareText) { toast = Toast("Copied") }
        case .share: sharing = SharedQuote(quote)
        case .favorite:
            let isFavorite = !quote.isFavorite
            attempt("This favorite could not be changed.") { try library.setFavorite(isFavorite, for: quote) }
        case .delete:
            attempt("This quote could not be deleted.") {
                try library.delete(quote)
                toast = Toast("Moved to Recently Deleted") {
                    attempt("This quote could not be put back.") { try library.putBack(quote) }
                }
            }
        }
    }
}
