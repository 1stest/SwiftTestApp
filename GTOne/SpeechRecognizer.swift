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
    func installTap(on node: AVAudioNode, format: AVAudioFormat) -> Bool {
        var failure: NSString?
        let handler: (AVAudioPCMBuffer) -> Void = { [self] buffer in
            append(buffer)
        }
        return GTInstallMicrophoneTap(node, format, handler, &failure)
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
    private var sessionID = 0

    private enum TapConnection {
        case ready
        case invalidFormat
        case tapFailed
    }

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

        if let message = prepareMicrophone() {
            guard activeSession == sessionID else { return }
            errorMessage = message
            stop()
            return
        }
        guard activeSession == sessionID, let audioRequest else { return }

        audioEngine.prepare()
        do {
            try audioEngine.start()
        } catch {
            errorMessage = "Could not start the microphone."
            stop()
            return
        }
        guard activeSession == sessionID else { return }

        transcript = ""
        nonisolated(unsafe) let recognizerForTask = recognizer
        nonisolated(unsafe) let requestForTask = audioRequest.request
        guard let task = Self.startRecognition(recognizer: recognizerForTask, request: requestForTask, onUpdate: { [weak self] text, finished, failed in
            Task { @MainActor in
                guard let self, self.sessionID == activeSession else { return }
                self.applyRecognition(text: text, finished: finished, failed: failed)
            }
        }) else {
            errorMessage = "On-device speech recognition is not available on this device."
            stop()
            return
        }
        guard activeSession == sessionID else {
            task.cancel()
            stop()
            return
        }
        recognitionTask = task
        isListening = true
    }

    private func prepareMicrophone() -> String? {
        let modes: [AVAudioSession.Mode] = [.measurement, .default]
        var lastError = "Could not start the microphone."
        for mode in modes {
            guard activateSession(mode) else { continue }
            audioEngine.reset()
            switch connectTap() {
            case .ready:
                return nil
            case .invalidFormat:
                lastError = "No microphone is available."
            case .tapFailed:
                lastError = "Could not start the microphone."
            }
            removeTap()
            audioRequest?.endAudio()
            audioRequest = nil
        }
        return lastError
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

    private func connectTap() -> TapConnection {
        nonisolated(unsafe) let engine = audioEngine
        var failure: NSString?
        guard let inputNode = GTAudioInputNode(engine, &failure) else {
            return .invalidFormat
        }

        let formats = candidateFormats(for: inputNode)
        guard !formats.isEmpty else { return .invalidFormat }

        let audioRequest = SpeechAudioRequest()
        for format in formats {
            nonisolated(unsafe) let tapNode: AVAudioNode = inputNode
            nonisolated(unsafe) let tapFormat = format
            if audioRequest.installTap(on: tapNode, format: tapFormat) {
                self.audioRequest = audioRequest
                tapInstalled = true
                return .ready
            }
            GTRemoveMicrophoneTap(engine)
        }
        audioRequest.endAudio()
        return .tapFailed
    }

    private func candidateFormats(for inputNode: AVAudioInputNode) -> [AVAudioFormat] {
        var formats: [AVAudioFormat] = []
        for format in [inputNode.outputFormat(forBus: 0), inputNode.inputFormat(forBus: 0)] {
            let rate = format.sampleRate
            guard rate >= 8_000, rate <= 192_000, format.channelCount > 0 else { continue }
            let alreadyListed = formats.contains { existing in
                existing.sampleRate == rate && existing.channelCount == format.channelCount
            }
            if !alreadyListed {
                formats.append(format)
            }
        }
        return formats
    }

    private func removeTap() {
        guard tapInstalled else { return }
        nonisolated(unsafe) let engine = audioEngine
        GTRemoveMicrophoneTap(engine)
        tapInstalled = false
    }

    private func applyRecognition(text: String?, finished: Bool, failed: Bool) {
        if let text, !text.isEmpty {
            transcript = text
        }
        guard finished, isListening else { return }
        if failed, !userStopped {
            errorMessage = "Speech recognition stopped."
        }
        stop()
    }

    /// The result block is created off the main actor. It only forwards text back onto the main actor.
    nonisolated private static func startRecognition(
        recognizer: SFSpeechRecognizer,
        request: SFSpeechAudioBufferRecognitionRequest,
        session: Int,
        owner: SpeechRecognizer
    ) -> SFSpeechRecognitionTask? {
        var failure: NSString?
        let task = GTStartRecognition(recognizer, request, { text, finished, failed in
            Task { @MainActor in
                guard owner.sessionID == session else { return }
                owner.applyRecognition(text: text, finished: finished, failed: failed)
            }
        }, &failure)
        return task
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
