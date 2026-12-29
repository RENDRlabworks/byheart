import ByheartKit
import SwiftUI

enum Route: Hashable {
    case quote(UUID)
    case tags
    case tag(UUID)
    case transfer
    case themes
}

struct RootView: View {
    @Binding var theme: ByheartTheme
    @State private var path: [Route] = []
    @State private var browsing = Browsing()
    @State private var isAdding = false
    @State private var reloads = 0

    var body: some View {
        NavigationStack(path: $path) {
            QuoteListScreen(browsing: browsing, isAdding: $isAdding) { reloads += 1 }
                .id(reloads)
                .primerScreen()
                .keepsSwipeBack()
                .navigationTitle("Byheart")
                .toolbar {
                    FlatToolbarItem(.topBarLeading) {
                        NavigationLink(value: Route.transfer) { Label("Export and import", systemImage: "square.and.arrow.up") }
                    }
                    FlatToolbarItem(.topBarLeading) {
                        NavigationLink(value: Route.themes) { Label("Themes", systemImage: "paintpalette") }
                    }
                    FlatToolbarItem(.topBarTrailing) {
                        NavigationLink(value: Route.tags) { Label("Tags", systemImage: "tag") }
                    }
                    FlatToolbarItem(.topBarTrailing) {
                        Button { isAdding = true } label: { Label("Add quote", systemImage: "plus") }
                    }
                }
                .navigationDestination(for: Route.self) { route in
                    Group {
                        switch route {
                        case .quote(let id): QuoteScreen(id: id)
                        case .tags: TagListScreen()
                        case .tag(let id): TagScreen(id: id)
                        case .transfer: TransferScreen()
                        case .themes: ThemeScreen(selection: $theme)
                        }
                    }
                    .flatBackButton()
                }
        }
        .sheet(isPresented: $isAdding) {
            QuoteForm(.add) { isAdding = false }
        }
    }
}
