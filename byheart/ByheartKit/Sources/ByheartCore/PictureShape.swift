/// The shapes a quote can be shared in as a picture. Measured in points, three pixels each.
public enum PictureShape: String, CaseIterable, Sendable {
    /// For messages and posts.
    case square
    /// For stories. Apps put their own buttons over the top and the bottom of these, so the words stay clear of both.
    case tall

    public static let width = 360.0
    public static let scale = 3.0
    /// The space on the left and right of the words.
    public static let side = 28.0

    public var height: Double { self == .square ? 360 : 640 }
    /// The space above the quote, and below the author and source.
    public var top: Double { self == .square ? 28 : 88 }
    public var bottom: Double { self == .square ? 26 : 116 }
    /// The most that the bright corner takes up, measured from the bottom.
    public var corner: Double { self == .square ? Halftone.corner : 200 }
}
