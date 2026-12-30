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
}

struct RootView: View {
    @Binding var theme: ByheartTheme
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @State private var path: [Route] = []
    @State private var browsing = Browsing()
    @State private var daily = DailyQuote()
    @State private var voice = Self.makeVoice()
    @State private var toast: Toast?
    @State private var isAdding = false
    @State private var editing: Quote?
    @State private var reloads = 0
    private let router = NotificationRouter.shared

    var body: some View {
        NavigationStack(path: $path) {
            QuoteListScreen(
                browsing: browsing, today: daily.today, act: act,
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
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .active { try? Library(context).emptyTrash(onlyExpired: true) }
            // Also on the way out, so tomorrow's notification has the latest wording.
            refreshDaily()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
            refreshDaily()
        }
        .onChange(of: router.opened, initial: true) { _, id in
            guard let id else { return }
            path = [.quote(id)]
            router.opened = nil
        }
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
        case .quote(let id): QuoteScreen(id: id) { act(.delete, $0) }
        case .tags: TagListScreen()
        case .tag(let id): TagScreen(id: id)
        case .settings: SettingsScreen(theme: theme, refreshDaily: refreshDaily)
        case .transfer: TransferScreen()
        case .themes: ThemeScreen(selection: $theme)
        case .trash: TrashScreen()
        case .help: HelpScreen()
        }
    }

    private func refreshDaily() {
        daily.refresh(context)
        daily.schedule(context)
    }

    private func act(_ action: QuoteAction, _ quote: Quote) {
        let library = Library(context)
        switch action {
        case .edit: editing = quote
        case .copy:
            UIPasteboard.general.string = quote.draft.shareText
            toast = Toast("Copied")
        case .favorite:
            try? library.setFavorite(!quote.isFavorite, for: quote)
        case .delete:
            guard (try? library.delete(quote)) != nil else { return }
            toast = Toast("Moved to Recently Deleted") { try? library.putBack(quote) }
        }
    }
}
