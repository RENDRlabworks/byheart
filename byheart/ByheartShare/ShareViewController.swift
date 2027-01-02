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
        probe()
        let items = extensionContext?.inputItems.compactMap { $0 as? NSExtensionItem } ?? []
        Task {
            let draft = await SharedItems.draft(from: items)
            show(draft, palette: palette)
        }
    }

    private func probe() {
        let variant = ByheartTheme.defaults.integer(forKey: "probe-modal")
        NSLog("PROBE loaded, variant \(variant)")
        if variant == 1 { isModalInPresentation = true }
        for name in [Notification.Name.NSExtensionHostWillResignActive, .NSExtensionHostDidBecomeActive, .NSExtensionHostDidEnterBackground, .NSExtensionHostWillEnterForeground] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { note in
                NSLog("PROBE host \(note.name.rawValue) main thread \(Thread.isMainThread)")
            }
        }
        Task {
            for second in 0..<60 {
                if variant == 2, second == 5 { isModalInPresentation = true }
                if second % 3 == 0 { NSLog("PROBE \(second) s, modal self \(isModalInPresentation) child \(children.first?.isModalInPresentation ?? false)") }
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        NSLog("PROBE will disappear")
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        NSLog("PROBE did disappear")
    }

    private func show(_ draft: QuoteDraft, palette: ThemePalette) {
        let close: () -> Void = { [weak self] in
            self?.extensionContext?.completeRequest(returningItems: nil)
        }
        let root = ShareScreen(
            store: Result { try ByheartStore.open(.shareExtension) }, draft: draft, close: close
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
    let close: () -> Void

    var body: some View {
        switch store {
        case .success(let container):
            QuoteForm(.share(draft), onClose: close).modelContainer(container)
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
