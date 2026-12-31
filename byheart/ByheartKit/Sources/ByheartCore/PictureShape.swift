/// The shapes a quote can be shared in as a picture. Measured in points, three pixels each.
public enum PictureShape: String, CaseIterable, Sendable {
    /// For messages and posts.
    case square
    /// For stories. Apps put their own buttons over the top and the bottom of these, so everything stays clear of both.
    case tall

    public static let width = 360.0
    public static let scale = 3.0
    /// The space on the left and right of the words.
    public static let side = 22.0

    public var height: Double { self == .square ? 360 : 640 }
    /// The quote mark, from its upper to its lower edge.
    public var mark: ClosedRange<Double> { self == .square ? 26...45 : 85...109.4 }
    /// The logo. It has the upper right corner of a square, and the space under the ribbon in a tall picture.
    public var logo: ClosedRange<Double> { self == .square ? 26...45 : 531...553 }
    /// Where the capitals of the quote begin.
    public var top: Double { self == .square ? 67 : 137 }

    /// The ribbon under a short quote. A long one pushes its upper edge down.
    public var ribbon: ClosedRange<Double> { self == .square ? 236...360 : 361...508 }
    /// The least that is left of the ribbon, under large words and under small ones.
    public var leastRibbon: (large: Double, small: Double) { self == .square ? (92, 52) : (100, 56) }
    /// The space between the words and the ribbon.
    public var gap: Double { self == .square ? 14 : 18 }
}
