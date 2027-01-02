import ByheartCore
import ByheartKit
import SwiftUI
import UIKit

/// A quote on its way to another app.
struct SharedQuote: Identifiable {
    let id: UUID
    let draft: QuoteDraft

    init(_ saved: Quote) {
        id = saved.uuid
        draft = saved.draft
    }

    init(_ new: CatalogQuote) {
        id = new.id
        draft = new.draft
    }
}

/// Shows the quote as a picture, and shares either that or the words alone.
struct ShareScreen: View {
    @Environment(\.byheartPalette) private var palette
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dismiss) private var dismiss
    let quote: SharedQuote
    @State private var shape = PictureShape.square
    @State private var pictures: [PictureShape: QuotePicture] = [:]

    var body: some View {
        NavigationStack {
            VStack(spacing: 8) {
                if let picture = pictures[shape] {
                    preview(picture)
                    if picture.isCut { tooLong }
                }
                HStack(spacing: 8) {
                    ForEach(PictureShape.allCases, id: \.self) { choice($0) }
                }
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            }
            .padding(.horizontal, 16)
            .padding(.top, 16)
            .padding(.bottom, 8)
            .primerScreen()
            .safeAreaInset(edge: .bottom, spacing: 0) { actions }
            .navigationTitle("Share")
            .toolbar {
                FlatToolbarItem(.cancellationAction) {
                    Button { dismiss() } label: { Text("Close").font(.geist(16)) }
                }
            }
        }
        .tint(palette.tint)
        .onChange(of: scheme, initial: true) { _, scheme in
            var drawn: [PictureShape: QuotePicture] = [:]
            for shape in PictureShape.allCases {
                drawn[shape] = QuotePicture(quote.draft, shape: shape, palette: palette, scheme: scheme)
            }
            // Starts with the one that shows all of the quote.
            if pictures.isEmpty, drawn[.square]?.isCut == true, drawn[.tall]?.isCut == false { shape = .tall }
            pictures = drawn
        }
        .sensoryFeedback(.selection, trigger: shape)
    }

    private func preview(_ picture: QuotePicture) -> some View {
        let frame = RoundedRectangle(cornerRadius: Primer.radius, style: .circular)
        return Image(uiImage: picture.image)
            .resizable()
            .interpolation(.high)
            .aspectRatio(contentMode: .fit)
            .clipShape(frame)
            .overlay { frame.strokeBorder(palette.border, lineWidth: 1) }
            .accessibilityElement()
            .accessibilityLabel("Picture. \(quote.draft.shareText)")
            .accessibilityAddTraits(.isImage)
            .accessibilityIdentifier("share-picture")
            // Never larger than the picture itself, so its dots stay sharp.
            .frame(maxWidth: picture.image.size.width, maxHeight: picture.image.size.height)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var tooLong: some View {
        Notice(.attention, symbol: "exclamationmark.triangle") {
            if pictures[.tall]?.isCut == true {
                Text("This quote is too long for a picture, so the end is missing. Share it as text to send all of it.")
            } else {
                Text("This quote is too long for a square, so the end is missing. Tall has room for all of it.")
            }
        }
        .padding(.top, 8)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("share-too-long")
    }

    private func choice(_ option: PictureShape) -> some View {
        let isPicked = shape == option
        return Button { shape = option } label: {
            HStack(spacing: 6) {
                Image(systemName: option == .square ? "square" : "rectangle.portrait").imageScale(.small)
                Text(option == .square ? "Square" : "Tall")
            }
            .font(.geist(13, .medium))
            .foregroundStyle(palette.text)
            .padding(.horizontal, 14)
            .frame(minHeight: 36)
            .primerBox(border: isPicked ? palette.tint : nil, width: isPicked ? 2 : 1)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isPicked ? .isSelected : [])
        .accessibilityIdentifier("share-\(option.rawValue)")
    }

    private var actions: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { buttons }
            VStack(spacing: 8) { buttons }
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(palette.canvas)
        .overlay(alignment: .top) { Hairline() }
    }

    @ViewBuilder
    private var buttons: some View {
        ShareLink(item: quote.draft.shareText) { Text("Share text") }
            .buttonStyle(PrimerButtonStyle(fillsWidth: true))
        Button("Share image", action: shareImage)
            .buttonStyle(PrimerButtonStyle(.primary, fillsWidth: true))
            .disabled(pictures[shape] == nil)
    }

    /// As a file, so that every app gets the exact picture and a name for it.
    private func shareImage() {
        guard let image = pictures[shape]?.image else { return }
        let folder = URL.temporaryDirectory.appending(path: "Share", directoryHint: .isDirectory)
        let file = folder.appending(path: "Quote \(shape.rawValue).png")
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            guard let png = image.pngData() else { throw CocoaError(.fileWriteUnknown) }
            try png.write(to: file, options: .atomic)
            ShareSheet.open(file)
        } catch {
            ShareSheet.open(image)
        }
    }
}

/// The system share sheet. `ShareLink` shows the same one but never says what was done.
@MainActor
enum ShareSheet {
    /// Opened over the whole app, because inside a SwiftUI sheet it stays invisible.
    static func open(_ item: Any, onDone: @escaping (UIActivity.ActivityType) -> Void = { _ in }) {
        let windows = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }
        guard var top = windows.first?.rootViewController else { return }
        while let next = top.presentedViewController { top = next }
        let sheet = UIActivityViewController(activityItems: [item], applicationActivities: nil)
        sheet.completionWithItemsHandler = { action, isDone, _, _ in
            if let action, isDone { onDone(action) }
        }
        top.present(sheet, animated: true)
    }
}
