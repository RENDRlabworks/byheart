import AVFAudio
import ByheartCore
import ByheartKit
import Observation
import Speech

/// The microphone and Apple's speech recogniser. Speech stays on the phone when iOS supports that for the
/// language, and nothing that was said is recorded.
@MainActor
@Observable
final class VoiceListener: VoiceInput {
    enum Event: Sendable {
        case sound(Sound)
        case words(String, endsPhrase: Bool, isLast: Bool)
        case failed(code: Int)
        case interrupted, waitedLongEnough, cancelled
    }

    typealias Events = AsyncStream<Event>.Continuation

    private(set) var phase = DotField.Phase.idle
    private(set) var heard = ""
    private(set) var sound = Sound.silence

    @ObservationIgnored private var events: Events?
    @ObservationIgnored private var engine: AVAudioEngine?
    @ObservationIgnored private var request: SFSpeechAudioBufferRecognitionRequest?
    /// Kept while it works, or it would stop halfway.
    @ObservationIgnored private var recognizer: SFSpeechRecognizer?
    @ObservationIgnored private var recognition: SFSpeechRecognitionTask?
    @ObservationIgnored private var interruptions: (any NSObjectProtocol)?

    func listen() async throws -> String {
        guard events == nil else { throw CancellationError() }
        let (stream, events) = AsyncStream.makeStream(of: Event.self)
        self.events = events
        defer { stop() }

        try await Self.askForPermission()
        guard let recognizer = SFSpeechRecognizer(), recognizer.isAvailable else { throw VoiceProblem.unavailable }
        self.recognizer = recognizer
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.addsPunctuation = true
        request.requiresOnDeviceRecognition = recognizer.supportsOnDeviceRecognition
        self.request = request
        try openMicrophone(for: request, events)
        recognition = recognizer.recognitionTask(with: request, resultHandler: Self.results(to: events))
        interruptions = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification, object: nil, queue: nil
        ) { _ in events.yield(.interrupted) }
        phase = .listening

        var transcript = Transcript()
        for await event in stream {
            switch event {
            case .sound(let sound):
                if phase == .listening { self.sound = sound }
            case .words(let text, let endsPhrase, let isLast):
                transcript.hear(text, endsPhrase: endsPhrase)
                heard = transcript.text
                if isLast { return try words(or: .nothingHeard) }
            case .failed(let code):
                // 201 is "Siri and Dictation are disabled", and 1110 is "no speech detected".
                return try words(or: code == 201 ? .dictationOff : phase == .writing || code == 1110 ? .nothingHeard : .stopped)
            case .interrupted:
                return try words(or: .stopped)
            case .waitedLongEnough:
                return try words(or: .nothingHeard)
            case .cancelled:
                throw CancellationError()
            }
        }
        throw CancellationError()
    }

    func finish() {
        guard phase == .listening else { return }
        phase = .writing
        closeMicrophone()
        request?.endAudio()
        // The last words usually come within a second.
        let events = events
        Task {
            try? await Task.sleep(for: .seconds(3))
            events?.yield(.waitedLongEnough)
        }
    }

    func cancel() { events?.yield(.cancelled) }

    private func words(or problem: VoiceProblem) throws -> String {
        guard !heard.isEmpty else { throw problem }
        return heard
    }

    private func stop() {
        closeMicrophone()
        recognition?.cancel()
        recognition = nil
        recognizer = nil
        request = nil
        if let interruptions { NotificationCenter.default.removeObserver(interruptions) }
        interruptions = nil
        events?.finish()
        events = nil
        phase = .idle
        heard = ""
    }

    private func openMicrophone(for request: SFSpeechAudioBufferRecognitionRequest, _ events: Events) throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.record, mode: .measurement, options: .duckOthers)
        try session.setActive(true, options: .notifyOthersOnDeactivation)
        let engine = AVAudioEngine()
        self.engine = engine
        let format = engine.inputNode.outputFormat(forBus: 0)
        // Installing a tap crashes when there is no microphone.
        guard format.sampleRate > 0, format.channelCount > 0 else { throw VoiceProblem.unavailable }
        engine.inputNode.installTap(onBus: 0, bufferSize: 1_024, format: format, block: Self.tap(feeding: request, events))
        engine.prepare()
        try engine.start()
    }

    private func closeMicrophone() {
        sound = .silence
        guard let engine else { return }
        self.engine = nil
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    // The system calls these blocks on its own threads. Written inside a main actor method they would
    // belong to the main actor and crash there, so they are made out here.

    private nonisolated static func askForPermission() async throws {
        let speech = await withCheckedContinuation { answer in
            SFSpeechRecognizer.requestAuthorization { answer.resume(returning: $0) }
        }
        guard speech == .authorized, await AVAudioApplication.requestRecordPermission() else { throw VoiceProblem.notAllowed }
    }

    nonisolated static func tap(feeding request: SFSpeechAudioBufferRecognitionRequest, _ events: Events) -> AVAudioNodeTapBlock {
        nonisolated(unsafe) let request = request
        return { buffer, _ in
            request.append(buffer)
            guard let channel = buffer.floatChannelData?[0] else { return }
            let samples = Array(UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength)))
            events.yield(.sound(Sound(samples: samples)))
        }
    }

    nonisolated static func results(to events: Events) -> @Sendable (SFSpeechRecognitionResult?, (any Error)?) -> Void {
        { result, error in
            if let result {
                events.yield(.words(
                    result.bestTranscription.formattedString, endsPhrase: result.speechRecognitionMetadata != nil, isLast: result.isFinal
                ))
            }
            if let error { events.yield(.failed(code: (error as NSError).code)) }
        }
    }
}
