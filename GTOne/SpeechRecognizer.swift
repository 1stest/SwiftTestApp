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
}

/// The tap always writes here, so a pause can swap in a new recognition request
/// without pulling the microphone down.
nonisolated final class SpeechBufferRouter: @unchecked Sendable {
    private let lock = NSLock()
    private var request: SpeechAudioRequest?

    func setRequest(_ request: SpeechAudioRequest?) {
        lock.lock()
        self.request = request
        lock.unlock()
    }

    func append(_ buffer: AVAudioPCMBuffer) {
        lock.lock()
        let request = self.request
        lock.unlock()
        request?.append(buffer)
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
    let requestID: Int

    init(owner: SpeechRecognizer, session: Int, requestID: Int) {
        self.owner = owner
        self.session = session
        self.requestID = requestID
    }

    func deliver(text: String?, finished: Bool) {
        let owner = owner
        let session = session
        let requestID = requestID
        Task { @MainActor in
            guard let owner, owner.sessionID == session, owner.requestID == requestID else { return }
            owner.applyRecognition(text: text, finished: finished)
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
    private let bufferRouter = SpeechBufferRouter()
    private var audioRequest: SpeechAudioRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private var tapInstalled = false
    private var isStarting = false
    private var userStopped = false
    private var committed = ""
    private var livePartial = ""
    fileprivate var sessionID = 0
    fileprivate var requestID = 0

    func toggle() {
        if isListening {
            stop()
        } else {
            start(base: transcript)
        }
    }

    /// Begins listening. Words already in `base` stay, and new speech is added after a space.
    func start(base: String) {
        guard !isListening, !isStarting else { return }
        Task { await run(base: base) }
    }

    func stop() {
        sessionID += 1
        requestID += 1
        userStopped = true
        if audioEngine.isRunning {
            audioEngine.stop()
        }
        removeTap()
        audioRequest?.endAudio()
        audioRequest = nil
        bufferRouter.setRequest(nil)
        recognitionTask?.cancel()
        recognitionTask = nil
        isListening = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    fileprivate func applyRecognition(text: String?, finished: Bool) {
        if let text {
            accept(text)
        }
        guard finished, isListening, !userStopped else { return }
        // A pause ends the current request. Retire it before restarting so the
        // error that often follows the final result cannot commit the phrase twice.
        retireRequest()
        let hadPhrase = !livePartial.isEmpty
        commitLive()
        if hadPhrase {
            continueListening()
        } else {
            let session = sessionID
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 350_000_000)
                guard session == self.sessionID, self.isListening, !self.userStopped else { return }
                self.continueListening()
            }
        }
    }

    private func accept(_ text: String) {
        let phrase = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !phrase.isEmpty else { return }
        if livePartial.isEmpty || phraseContinues(livePartial, phrase) {
            livePartial = phrase
        } else {
            committed = joiningSpeech(committed, with: livePartial)
            livePartial = phrase
        }
        publish()
    }

    private func commitLive() {
        guard !livePartial.isEmpty else { return }
        committed = joiningSpeech(committed, with: livePartial)
        livePartial = ""
        publish()
    }

    private func publish() {
        transcript = joiningSpeech(committed, with: livePartial)
    }

    /// A later result continues the current phrase when it grows, shrinks, or revises that same phrase.
    /// A result that starts a different phrase does not continue it, so the earlier words are kept.
    private func phraseContinues(_ previous: String, _ next: String) -> Bool {
        if next.hasPrefix(previous) || previous.hasPrefix(next) { return true }
        let previousWord = firstWord(previous)
        let nextWord = firstWord(next)
        if !previousWord.isEmpty, previousWord == nextWord { return true }
        return sharedPrefixLength(previous, next) >= 3
    }

    private func sharedPrefixLength(_ previous: String, _ next: String) -> Int {
        var count = 0
        for (left, right) in zip(previous.lowercased(), next.lowercased()) {
            guard left == right else { break }
            count += 1
        }
        return count
    }

    private func firstWord(_ text: String) -> String {
        let word = text.split(whereSeparator: \.isWhitespace).first.map(String.init) ?? ""
        return word.trimmingCharacters(in: .punctuationCharacters).lowercased()
    }

    private func joiningSpeech(_ existing: String, with addition: String) -> String {
        let extra = addition.trimmingCharacters(in: .whitespacesAndNewlines)
        if extra.isEmpty { return existing }
        if existing.isEmpty { return extra }
        if existing.last?.isWhitespace == true { return existing + extra }
        return existing + " " + extra
    }

    private func retireRequest() {
        requestID += 1
        recognitionTask?.cancel()
        recognitionTask = nil
        audioRequest?.endAudio()
        audioRequest = nil
        bufferRouter.setRequest(nil)
    }

    private func continueListening() {
        guard isListening, !userStopped, audioEngine.isRunning, tapInstalled else {
            errorMessage = "Speech recognition stopped."
            stop()
            return
        }
        beginRecognition(session: sessionID)
    }

    private func run(base: String) async {
        errorMessage = nil
        isStarting = true
        defer { isStarting = false }

        stop()
        committed = base
        livePartial = ""
        transcript = base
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
        guard activeSession == sessionID else {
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

        beginRecognition(session: activeSession)
        guard recognitionTask != nil, activeSession == sessionID else {
            if errorMessage == nil, activeSession == sessionID {
                errorMessage = "Speech recognition stopped."
            }
            stop()
            return
        }
        isListening = true
    }

    private func beginRecognition(session: Int) {
        guard session == sessionID, !userStopped else { return }
        guard let recognizer = speechRecognizer, recognizer.isAvailable else {
            errorMessage = "Speech recognition stopped."
            stop()
            return
        }

        let audioRequest = SpeechAudioRequest()
        self.audioRequest = audioRequest
        bufferRouter.setRequest(audioRequest)
        requestID += 1
        let forwarder = RecognitionForwarder(owner: self, session: session, requestID: requestID)
        nonisolated(unsafe) let recognizerForTask = recognizer
        nonisolated(unsafe) let requestForTask = audioRequest.request
        let task = Self.startRecognition(recognizer: recognizerForTask, request: requestForTask) { text, finished in
            forwarder.deliver(text: text, finished: finished)
        }
        guard session == sessionID, !userStopped else {
            task.cancel()
            audioRequest.endAudio()
            bufferRouter.setRequest(nil)
            self.audioRequest = nil
            return
        }
        recognitionTask = task
    }

    private func prepareMicrophone() -> Bool {
        let modes: [AVAudioSession.Mode] = [.measurement, .default]
        for mode in modes {
            guard activateSession(mode) else { continue }
            if connectTap() {
                return true
            }
            removeTap()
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
        guard !tapInstalled else { return true }
        nonisolated(unsafe) let engine = audioEngine
        guard bufferRouter.installTap(on: engine) else { return false }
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
        onUpdate: @escaping @Sendable (String?, Bool) -> Void
    ) -> SFSpeechRecognitionTask {
        recognizer.recognitionTask(with: request) { result, error in
            onUpdate(
                result?.bestTranscription.formattedString,
                (result?.isFinal ?? false) || error != nil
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
