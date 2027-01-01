#if DEBUG
import Darwin
import Foundation
import SwiftData

public extension ModelContext {
    /// Tries to save while nothing can be written to a file, and fails with what SQLite says about a full disk.
    /// Tests need a store that really fails, because SwiftData recovers better from an error that is made up.
    func saveOnFullDisk() throws {
        signal(SIGXFSZ, SIG_IGN)
        var usual = rlimit()
        getrlimit(RLIMIT_FSIZE, &usual)
        var none = rlimit(rlim_cur: 0, rlim_max: usual.rlim_max)
        setrlimit(RLIMIT_FSIZE, &none)
        defer { setrlimit(RLIMIT_FSIZE, &usual) }
        do { try save() } catch { throw NSError(domain: "NSSQLiteErrorDomain", code: 13) }
    }
}
#endif
