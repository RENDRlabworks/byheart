/// A field of small squares in one colour, as a picture with a single pixel for each square.
public struct DotPicture: Sendable {
    public let columns: Int
    public let rows: Int
    /// Red, green, blue and opacity of each pixel, row by row from the top. The colours are already multiplied by the opacity.
    public private(set) var bytes: [UInt8]
    private let color: [Double]

    /// The parts of the colour go from 0 to 1.
    public init(columns: Int, rows: Int, red: Double, green: Double, blue: Double) {
        self.columns = columns
        self.rows = rows
        bytes = Array(repeating: 0, count: columns * rows * 4)
        color = [red, green, blue, 1]
    }

    /// `row` counts from the bottom.
    public mutating func light(column: Int, row: Int, opacity: Double) {
        guard 0..<columns ~= column, 0..<rows ~= row else { return }
        let opacity = min(1, max(0, opacity)), start = ((rows - 1 - row) * columns + column) * 4
        for part in 0..<4 {
            bytes[start + part] = UInt8((min(1, max(0, color[part])) * opacity * 255).rounded())
        }
    }
}
