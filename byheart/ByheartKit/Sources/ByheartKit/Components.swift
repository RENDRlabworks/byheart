import ByheartCore
import SwiftUI

public extension View {
    func primerScreen() -> some View { modifier(ScreenStyle()) }

    func primerBox(fill: Color? = nil, border: Color? = nil, width: CGFloat = 1) -> some View {
        modifier(BoxStyle(fill: fill, border: border, width: width))
    }

    /// Taps in the padding focus the field. Text taps still position the cursor.
    func primerField(isFocused: Bool, focus: @escaping () -> Void) -> some View {
        padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .background { Color.clear.contentShape(Rectangle()).onTapGesture(perform: focus) }
            .modifier(BoxStyle(fill: nil, border: nil, width: isFocused ? 2 : 1, focused: isFocused))
    }
}

private struct ScreenStyle: ViewModifier {
    @Environment(\.byheartPalette) private var palette

    func body(content: Content) -> some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .top) { Hairline() }
            .background(palette.canvas)
            .font(.geist(16))
            .foregroundStyle(palette.text)
            .tint(palette.tint)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(palette.canvas, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
    }
}

private struct BoxStyle: ViewModifier {
    @Environment(\.byheartPalette) private var palette
    let fill: Color?
    let border: Color?
    let width: CGFloat
    var focused = false

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: Primer.radius, style: .circular)
        let stroke = focused ? palette.tint : (border ?? palette.border)
        content
            .background(fill ?? palette.surface)
            .clipShape(shape)
            .overlay { shape.strokeBorder(stroke, lineWidth: width) }
    }
}

public struct Hairline: View {
    @Environment(\.byheartPalette) private var palette
    public init() {}

    public var body: some View {
        palette.border.frame(height: 1).accessibilityHidden(true)
    }
}

public struct PrimerButtonStyle: ButtonStyle {
    public enum Kind { case standard, primary, danger, dangerPrimary }

    let kind: Kind
    let fillsWidth: Bool

    public init(_ kind: Kind = .standard, fillsWidth: Bool = false) {
        self.kind = kind
        self.fillsWidth = fillsWidth
    }

    public func makeBody(configuration: Configuration) -> some View {
        ButtonBody(configuration: configuration, kind: kind, fillsWidth: fillsWidth)
    }

    private struct ButtonBody: View {
        @Environment(\.byheartPalette) private var palette
        @Environment(\.isEnabled) private var isEnabled
        let configuration: ButtonStyleConfiguration
        let kind: Kind
        let fillsWidth: Bool

        var body: some View {
            configuration.label
                .font(.geist(15, .medium))
                .foregroundStyle(ink)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .frame(maxWidth: fillsWidth ? .infinity : nil, minHeight: 44)
                .primerBox(fill: fill, border: isFilled ? .clear : palette.border)
                .opacity(isFilled && configuration.isPressed ? 0.85 : 1)
                .contentShape(Rectangle())
        }

        private var isFilled: Bool { isEnabled && (kind == .primary || kind == .dangerPrimary) }

        private var ink: Color {
            guard isEnabled else { return palette.textDisabled }
            return switch kind {
            case .standard: palette.text
            case .danger: Primer.danger
            case .primary: palette.onPrimary
            case .dangerPrimary: .white
            }
        }

        private var fill: Color {
            guard isEnabled else { return palette.control }
            return switch kind {
            case .primary: palette.primary
            case .dangerPrimary: Primer.dangerFill
            case .standard, .danger: configuration.isPressed ? palette.controlPressed : palette.control
            }
        }
    }
}

/// List rows tint while pressed instead of fading.
public struct RowButtonStyle: ButtonStyle {
    @Environment(\.byheartPalette) private var palette
    public init() {}

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .background(configuration.isPressed ? palette.controlPressed : .clear)
    }
}

public extension ButtonStyle where Self == RowButtonStyle {
    static var row: RowButtonStyle { RowButtonStyle() }
}

/// A title bar item without the glass capsule newer iOS versions add, to keep the bar flat.
public struct FlatToolbarItem<Content: View>: ToolbarContent {
    let placement: ToolbarItemPlacement
    let content: Content

    public init(_ placement: ToolbarItemPlacement, @ViewBuilder content: () -> Content) {
        self.placement = placement
        self.content = content()
    }

    public var body: some ToolbarContent {
        if #available(iOS 26.0, *) {
            ToolbarItem(placement: placement) { content }.sharedBackgroundVisibility(.hidden)
        } else {
            ToolbarItem(placement: placement) { content }
        }
    }
}

public extension View {
    /// Swaps the glass back button of iOS 26 for a plain chevron. Older versions already draw one.
    @ViewBuilder
    func flatBackButton() -> some View {
        if #available(iOS 26.0, *) {
            navigationBarBackButtonHidden().toolbar { FlatToolbarItem(.topBarLeading) { BackButton() } }
        } else {
            self
        }
    }

    /// Goes on the first screen of a stack that uses `flatBackButton`.
    @ViewBuilder
    func keepsSwipeBack() -> some View {
        if #available(iOS 26.0, *) {
            background { SwipeBack().accessibilityHidden(true) }
        } else {
            self
        }
    }

    /// Goes on a scroll view with text boxes that grow. iOS keeps the line where typing starts above the keyboard,
    /// but lets the lines after it disappear behind it.
    func keepsTypingInView() -> some View { modifier(TypingInView()) }
}

/// Follows the cursor and not the end of the box, because people also type in the middle of what they wrote.
private struct TypingInView: ViewModifier {
    func body(content: Content) -> some View {
        let center = NotificationCenter.default
        content
            // By then the keyboard is open.
            .onReceive(center.publisher(for: UITextView.textDidBeginEditingNotification)) { follow($0, after: .milliseconds(400)) }
            // By then the scroll view knows how far the box has grown.
            .onReceive(center.publisher(for: UITextView.textDidChangeNotification)) { follow($0, after: .milliseconds(50)) }
    }

    private func follow(_ typing: Notification, after delay: Duration) {
        guard let box = typing.object as? UITextView else { return }
        Task {
            try? await Task.sleep(for: delay)
            var parent = box.superview
            while let view = parent, !(view is UIScrollView) { parent = view.superview }
            guard let form = parent as? UIScrollView, box.isFirstResponder, let cursor = box.selectedTextRange?.end else { return }
            var line = form.convert(box.caretRect(for: cursor), from: box)
            // Room for one more line, so the next one does not start behind the keyboard.
            line.size.height += line.height + 24
            line = line.intersection(CGRect(origin: .zero, size: form.contentSize))
            if !line.isNull { form.scrollRectToVisible(line, animated: true) }
        }
    }
}

/// UIKit stops swiping back once its own back button is hidden. This decides instead of UIKit,
/// and allows the swipe on every screen but the first.
@available(iOS 26.0, *)
private struct SwipeBack: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> Controller { Controller() }
    func updateUIViewController(_ controller: Controller, context: Context) {}

    final class Controller: UIViewController, UIGestureRecognizerDelegate {
        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            navigationController?.interactivePopGestureRecognizer?.delegate = self
            navigationController?.interactiveContentPopGestureRecognizer?.delegate = self
        }

        func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
            guard let stack = navigationController, stack.viewControllers.count > 1, stack.transitionCoordinator == nil else {
                return false
            }
            guard let drag = gesture as? UIPanGestureRecognizer else { return true }
            let speed = drag.velocity(in: drag.view)
            return speed.x > abs(speed.y)
        }
    }
}

private struct BackButton: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Button { dismiss() } label: { Label("Back", systemImage: "chevron.left") }
    }
}

public extension SearchQuery {
    /// `text` with each match set in the current accent colour.
    func highlighted(_ text: String, palette: ThemePalette) -> AttributedString {
        segments(in: text).reduce(into: AttributedString()) { result, segment in
            var piece = AttributedString(segment.text)
            if segment.isMatch {
                piece.backgroundColor = palette.accent
                piece.foregroundColor = palette.onAccent
            }
            result += piece
        }
    }
}

/// A tag drawn like a GitHub issue label.
public struct TagLabel: View {
    @Environment(\.byheartPalette) private var palette
    @Environment(\.colorScheme) private var scheme
    let name: String
    let hex: String
    let query: SearchQuery
    let isRemovable: Bool

    public init(_ name: String, hex: String, query: SearchQuery = SearchQuery(""), isRemovable: Bool = false) {
        self.name = name
        self.hex = hex
        self.query = query
        self.isRemovable = isRemovable
    }

    public var body: some View {
        let style = LabelColors(RGB(hex: hex) ?? Self.fallback, dark: scheme == .dark)
        let shape = RoundedRectangle(cornerRadius: Primer.radius, style: .circular)
        return HStack(spacing: 4) {
            Text(query.highlighted(name, palette: palette)).lineLimit(1)
            if isRemovable {
                Image(systemName: "xmark").imageScale(.small).accessibilityHidden(true)
            }
        }
        .font(.geist(12, .medium))
        .foregroundStyle(Color(style.foreground))
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(Color(style.background).opacity(style.backgroundOpacity), in: shape)
        .overlay { shape.strokeBorder(Color(style.border).opacity(style.borderOpacity), lineWidth: 1) }
    }

    private static let fallback = RGB(hex: "cfd3d7")!
}

public extension Color {
    init(_ rgb: RGB) {
        self.init(.sRGB, red: rgb.red, green: rgb.green, blue: rgb.blue)
    }
}

/// A coloured notice, Primer's "flash".
public struct Notice<Content: View>: View {
    @Environment(\.byheartPalette) private var palette
    public enum Kind { case attention, danger, plain }

    let kind: Kind
    let symbol: String
    let content: Content

    public init(_ kind: Kind, symbol: String, @ViewBuilder content: () -> Content) {
        self.kind = kind
        self.symbol = symbol
        self.content = content()
    }

    public var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: symbol).foregroundStyle(tint).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 8) { content }
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.geist(14))
        .padding(12)
        .primerBox(fill: fill, border: border)
    }

    private var tint: Color {
        switch kind {
        case .attention: Primer.attention
        case .danger: Primer.danger
        case .plain: palette.textMuted
        }
    }

    private var fill: Color {
        switch kind {
        case .attention: Primer.attentionSoft
        case .danger: Primer.dangerSoft
        case .plain: palette.subtle
        }
    }

    private var border: Color {
        switch kind {
        case .attention: Primer.attentionBorder
        case .danger: Primer.dangerBorder
        case .plain: palette.border
        }
    }
}

/// Lays views out left to right and wraps to a new line when the row is full.
public struct FlowLayout: Layout {
    let spacing: CGFloat

    public init(spacing: CGFloat = 4) {
        self.spacing = spacing
    }

    public func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) -> CGSize {
        arrange(subviews, width: proposal.width ?? .infinity).size
    }

    public func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) {
        for (subview, frame) in zip(subviews, arrange(subviews, width: bounds.width).frames) {
            subview.place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                proposal: ProposedViewSize(frame.size)
            )
        }
    }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> (size: CGSize, frames: [CGRect]) {
        var frames: [CGRect] = []
        var origin = CGPoint.zero
        var rowHeight: CGFloat = 0
        var widest: CGFloat = 0
        for subview in subviews {
            var size = subview.sizeThatFits(.unspecified)
            if size.width > width { size = subview.sizeThatFits(ProposedViewSize(width: width, height: nil)) }
            if origin.x > 0, origin.x + size.width > width {
                origin = CGPoint(x: 0, y: origin.y + rowHeight + spacing)
                rowHeight = 0
            }
            frames.append(CGRect(origin: origin, size: size))
            origin.x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            widest = max(widest, frames[frames.count - 1].maxX)
        }
        return (CGSize(width: widest, height: origin.y + rowHeight), frames)
    }
}
