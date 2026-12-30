import ByheartCore
import SwiftUI

/// Turns speech into text. The app supplies one. The share sheet has none, because iOS gives it no microphone.
@MainActor
public protocol VoiceInput: AnyObject {
    var phase: DotField.Phase { get }
    /// The words so far. They can still change.
    var heard: String { get }
    var sound: Sound { get }

    /// Returns everything that was said, once `finish` is called or listening ends by itself.
    func listen() async throws -> String
    func finish()
    func cancel()
}

public enum VoiceProblem: Error {
    /// `dictationOff`: speech recognition does not work without Dictation or Siri turned on.
    case notAllowed, dictationOff, unavailable, nothingHeard, stopped
}

public extension EnvironmentValues {
    @Entry var voiceInput: (any VoiceInput)? = nil
}
