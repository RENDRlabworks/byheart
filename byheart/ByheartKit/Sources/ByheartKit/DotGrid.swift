import ByheartCore
import SwiftUI
import UIKit

/// The small squares of the voice bar and the quote of the day.
///
/// A tiny picture with one pixel for each square, enlarged and seen through a grid that never changes. Drawn as shapes,
/// thousands of squares come out with stray pixels when they share a path, and take too long when they do not.
public struct DotGrid: View {
    @Environment(\.self) private var environment
    private let color: Color
    private let size: CGSize
    private let margin: Double
    private let dots: ((Int, Int, Double) -> Void) -> Void

    /// `margin` is the space under the bottom row. `dots` passes on the column, the row counted from the bottom,
    /// and the opacity of every square that shows.
    public init(color: Color, size: CGSize, margin: Double = 0, dots: @escaping ((Int, Int, Double) -> Void) -> Void) {
        self.color = color
        self.size = size
        self.margin = margin
        self.dots = dots
    }

    public var body: some View {
        let columns = DotField.count(in: size.width), rows = DotField.count(in: size.height)
        if columns > 0, rows > 0, let picture = image(columns: columns, rows: rows) {
            let scale = environment.displayScale
            // On whole pixels, so every square is as sharp as the next.
            let left = (CGFloat(DotField.left(in: size.width) - Self.gap) * scale).rounded() / scale
            Image(decorative: picture, scale: 1)
                .resizable()
                .interpolation(.none)
                .frame(width: Double(columns) * DotField.pitch, height: Double(rows) * DotField.pitch)
                .mask { Image(uiImage: Self.hole(scale)).resizable(resizingMode: .tile) }
                .offset(x: left, y: Self.gap - margin)
                .frame(width: size.width, height: size.height, alignment: .bottomLeading)
                .clipped()
        }
    }

    private func image(columns: Int, rows: Int) -> CGImage? {
        let color = color.resolve(in: environment)
        var picture = DotPicture(
            columns: columns, rows: rows, red: Double(color.red), green: Double(color.green), blue: Double(color.blue)
        )
        dots { picture.light(column: $0, row: $1, opacity: $2 * Double(color.opacity)) }
        guard let space = CGColorSpace(name: CGColorSpace.sRGB), let provider = CGDataProvider(data: Data(picture.bytes) as CFData)
        else { return nil }
        return CGImage(
            width: columns, height: rows, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: columns * 4, space: space,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue), provider: provider,
            decode: nil, shouldInterpolate: false, intent: .defaultIntent
        )
    }

    /// Around each square, half of the space to the next.
    private static let gap = (DotField.pitch - DotField.dot) / 2
    private static var holes: [CGFloat: UIImage] = [:]

    /// One square with the space around it.
    private static func hole(_ scale: CGFloat) -> UIImage {
        if let hole = holes[scale] { return hole }
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.preferredRange = .standard
        let size = CGSize(width: DotField.pitch, height: DotField.pitch)
        let hole = UIGraphicsImageRenderer(size: size, format: format).image { renderer in
            let square = CGRect(x: gap, y: gap, width: DotField.dot, height: DotField.dot)
            renderer.cgContext.addPath(
                CGPath(roundedRect: square, cornerWidth: DotField.corner, cornerHeight: DotField.corner, transform: nil)
            )
            renderer.cgContext.fillPath()
        }
        holes[scale] = hole
        return hole
    }
}
