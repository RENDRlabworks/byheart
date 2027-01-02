import ByheartCore
import ByheartKit
import SwiftData
import SwiftUI
import UIKit

@objc(ShareViewController)
final class ShareViewController: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        Geist.register()
        PrimerChrome.apply()
        let palette = ByheartTheme.saved.palette
        view.backgroundColor = UIColor(palette.canvas)
        if let scheme = palette.scheme {
            overrideUserInterfaceStyle = scheme == .dark ? .dark : .light
        }
        let items = extensionContext?.inputItems.compactMap { $0 as? NSExtensionItem } ?? []
        Task {
            let draft = await SharedItems.draft(from: items)
            show(draft, palette: palette)
        }
    }

    private func show(_ draft: QuoteDraft, palette: ThemePalette) {
        let close: () -> Void = { [weak self] in
            self?.extensionContext?.completeRequest(returningItems: nil)
        }
        // iOS only asks this controller, not the one the form is in.
        let holdOpen: (Bool) -> Void = { [weak self] in self?.isModalInPresentation = $0 }
        let root = ShareScreen(
            store: Result { try ByheartStore.open(.shareExtension) }, draft: draft, holdOpen: holdOpen, close: close
        )
        .environment(\.byheartPalette, palette)
        .preferredColorScheme(palette.scheme)
        .tint(palette.tint)
        let screen = UIHostingController(rootView: root)
        addChild(screen)
        screen.view.frame = view.bounds
        screen.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(screen.view)
        screen.didMove(toParent: self)
    }
}

private struct ShareScreen: View {
    let store: Result<ModelContainer, Error>
    let draft: QuoteDraft
    let holdOpen: (Bool) -> Void
    let close: () -> Void

    var body: some View {
        switch store {
        case .success(let container):
            QuoteForm(.share(draft), holdOpen: holdOpen, onClose: close).modelContainer(container)
        case .failure(let error):
            VStack(alignment: .leading, spacing: 16) {
                Notice(.danger, symbol: "exclamationmark.octagon") {
                    Text(SaveFailure.text("Byheart could not open your library, so this quote is not saved.", error)).font(.geist(14, .semibold))
                    if !SaveFailure.isOutOfSpace(error) { Text(error.localizedDescription) }
                }
                Button("Close", action: close).buttonStyle(PrimerButtonStyle(fillsWidth: true))
                Spacer()
            }
            .padding(16)
            .primerScreen()
        }
    }
}
