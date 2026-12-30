import Foundation

/// Where this build keeps the quotes. TestFlight builds without iCloud have them on the phone alone.
enum LibraryStorage {
    static var syncs: Bool {
        #if BYHEART_LOCAL_PREVIEW
        return false
        #else
        #if DEBUG
        if DemoLibrary.isRequested { return false }
        #endif
        return true
        #endif
    }
}

extension Date {
    /// Settings keep dates as plain numbers, with 0 for never.
    init?(stamp: Double) {
        guard stamp > 0 else { return nil }
        self.init(timeIntervalSince1970: stamp)
    }
}
