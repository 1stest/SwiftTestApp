import AVFoundation
import Speech

/// Microphone buffers arrive on the audio thread. This type stays off the main actor,
/// and it ignores buffers that arrive after the request has been ended.
nonisolated final class SpeechAudioRequest: @unchecked Sendable {
    let request: SFSpeechAudioBufferRecognitionRequest
    private let lock = NSLock()
    private var ended = false

    init() {
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.requiresOnDeviceRecognition = true
        self.request = request
    }

    func append(_ buffer: AVAudioPCMBuffer) {
        lock.lock()
        defer { lock.unlock() }
        guard !ended else { return }
        request.append(buffer)
    }

    func endAudio() {
        lock.lock()
        defer { lock.unlock() }
        guard !ended else { return }
        ended = true
        request.endAudio()
    }

    /// The tap block is created here so it is not main-actor code when the audio thread calls it.
    func installTap(on engine: AVAudioEngine) -> Bool {
        let input = engine.inputNode
        for format in [input.outputFormat(forBus: 0), input.inputFormat(forBus: 0)] {
            let rate = format.sampleRate
            guard rate >= 8_000, rate <= 192_000, format.channelCount > 0 else { continue }
            input.installTap(onBus: 0, bufferSize: 1024, format: format) { [self] buffer, _ in
                append(buffer)
            }
            return true
        }
        return false
    }
}

/// Forwards speech results onto the main actor without capturing the recognizer in a sendable callback.
private nonisolated final class RecognitionForwarder: @unchecked Sendable {
    nonisolated(unsafe) weak var owner: SpeechRecognizer?
    let session: Int

    init(owner: SpeechRecognizer, session: Int) {
        self.owner = owner
        self.session = session
    }

    func deliver(text: String?, finished: Bool, failed: Bool) {
        let owner = owner
        let session = session
        Task { @MainActor in
            guard let owner, owner.sessionID == session else { return }
            owner.applyRecognition(text: text, finished: finished, failed: failed)
        }
    }
}

/// Resumes a permission continuation once. The system callbacks can arrive off the main thread.
private nonisolated final class ResumeOnce<T: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<T, Never>?

    init(_ continuation: CheckedContinuation<T, Never>) {
        self.continuation = continuation
    }

    func resume(returning value: T) {
        lock.lock()
        let continuation = self.continuation
        self.continuation = nil
        lock.unlock()
        continuation?.resume(returning: value)
    }
}

@MainActor
final class SpeechRecognizer: ObservableObject {
    @Published private(set) var transcript = ""
    @Published private(set) var isListening = false
    @Published private(set) var errorMessage: String?

    private let speechRecognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
    private let audioEngine = AVAudioEngine()
    private var audioRequest: SpeechAudioRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private var tapInstalled = false
    private var isStarting = false
    private var userStopped = false
    fileprivate var sessionID = 0

    func toggle() {
        if isListening {
            stop()
        } else if !isStarting {
            Task { await start() }
        }
    }

    func stop() {
        sessionID += 1
        userStopped = true
        if audioEngine.isRunning {
            audioEngine.stop()
        }
        removeTap()
        audioRequest?.endAudio()
        audioRequest = nil
        recognitionTask?.cancel()
        recognitionTask = nil
        isListening = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    fileprivate func applyRecognition(text: String?, finished: Bool, failed: Bool) {
        if let text, !text.isEmpty {
            transcript = text
        }
        guard finished, isListening else { return }
        if failed, !userStopped {
            errorMessage = "Speech recognition stopped."
        }
        stop()
    }

    private func start() async {
        errorMessage = nil
        isStarting = true
        defer { isStarting = false }

        stop()
        let activeSession = sessionID
        userStopped = false

        guard await requestSpeechAuthorization() else {
            guard activeSession == sessionID else { return }
            errorMessage = "Speech recognition permission was denied."
            return
        }
        guard activeSession == sessionID else { return }

        guard await requestMicrophonePermission() else {
            guard activeSession == sessionID else { return }
            errorMessage = "Microphone permission was denied."
            return
        }
        guard activeSession == sessionID else { return }

        guard let recognizer = speechRecognizer, recognizer.isAvailable else {
            errorMessage = "Speech recognition is not available right now."
            return
        }

        guard recognizer.supportsOnDeviceRecognition else {
            errorMessage = "On-device speech recognition is not available on this device."
            return
        }

        if prepareMicrophone() == false {
            if activeSession == sessionID {
                errorMessage = "Could not start the microphone."
            }
            stop()
            return
        }
        guard activeSession == sessionID, let audioRequest else {
            stop()
            return
        }

        audioEngine.prepare()
        do {
            try audioEngine.start()
        } catch {
            errorMessage = "Could not start the microphone."
            stop()
            return
        }
        guard activeSession == sessionID else {
            stop()
            return
        }

        transcript = ""
        let forwarder = RecognitionForwarder(owner: self, session: activeSession)
        nonisolated(unsafe) let recognizerForTask = recognizer
        nonisolated(unsafe) let requestForTask = audioRequest.request
        let task = Self.startRecognition(recognizer: recognizerForTask, request: requestForTask) { text, finished, failed in
            forwarder.deliver(text: text, finished: finished, failed: failed)
        }
        guard activeSession == sessionID else {
            task.cancel()
            stop()
            return
        }
        recognitionTask = task
        isListening = true
    }

    private func prepareMicrophone() -> Bool {
        let modes: [AVAudioSession.Mode] = [.measurement, .default]
        for mode in modes {
            guard activateSession(mode) else { continue }
            if connectTap() {
                return true
            }
            removeTap()
            audioRequest?.endAudio()
            audioRequest = nil
        }
        return false
    }

    private func activateSession(_ mode: AVAudioSession.Mode) -> Bool {
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playAndRecord, mode: mode, options: [.duckOthers, .defaultToSpeaker])
            try session.setActive(true, options: .notifyOthersOnDeactivation)
            return true
        } catch {
            return false
        }
    }

    private func connectTap() -> Bool {
        nonisolated(unsafe) let engine = audioEngine
        let audioRequest = SpeechAudioRequest()
        guard audioRequest.installTap(on: engine) else {
            audioRequest.endAudio()
            return false
        }
        self.audioRequest = audioRequest
        tapInstalled = true
        return true
    }

    private func removeTap() {
        guard tapInstalled else { return }
        audioEngine.inputNode.removeTap(onBus: 0)
        tapInstalled = false
    }

    /// The result block is created off the main actor. It only forwards text back onto the main actor.
    nonisolated private static func startRecognition(
        recognizer: SFSpeechRecognizer,
        request: SFSpeechAudioBufferRecognitionRequest,
        onUpdate: @escaping @Sendable (String?, Bool, Bool) -> Void
    ) -> SFSpeechRecognitionTask {
        recognizer.recognitionTask(with: request) { result, error in
            onUpdate(
                result?.bestTranscription.formattedString,
                (result?.isFinal ?? false) || error != nil,
                error != nil
            )
        }
    }

    nonisolated private func requestSpeechAuthorization() async -> Bool {
        await withCheckedContinuation { continuation in
            let once = ResumeOnce(continuation)
            SFSpeechRecognizer.requestAuthorization { @Sendable status in
                once.resume(returning: status == .authorized)
            }
        }
    }

    nonisolated private func requestMicrophonePermission() async -> Bool {
        await withCheckedContinuation { continuation in
            let once = ResumeOnce(continuation)
            AVAudioSession.sharedInstance().requestRecordPermission { @Sendable granted in
                once.resume(returning: granted)
            }
        }
    }
}
