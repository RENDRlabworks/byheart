import Foundation

/// What to say when a change was not saved.
public enum SaveFailure {
    /// The message, and the reason when a reader can do something about it. What the database says
    /// about itself, like "The file default.store couldn't be opened", helps nobody.
    public static func text(_ message: String, _ error: any Error) -> String {
        isOutOfSpace(error as NSError) ? "\(message) Your iPhone is out of storage." : message
    }

    /// The same full disk has a different name for each part of the system that runs into it.
    private static func isOutOfSpace(_ error: NSError) -> Bool {
        let codes = [NSCocoaErrorDomain: 640, NSPOSIXErrorDomain: 28, database: databaseIsFull]
        return codes[error.domain] == error.code
            || error.userInfo[database] as? Int == databaseIsFull
            || (error.userInfo[NSUnderlyingErrorKey] as? NSError).map(isOutOfSpace) ?? false
    }

    /// Also a key, under which a more general error carries the code.
    private static let database = "NSSQLiteErrorDomain"
    private static let databaseIsFull = 13
}
