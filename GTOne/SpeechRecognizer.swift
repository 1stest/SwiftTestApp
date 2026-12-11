import AVFoundation
import Speech

/// Holds the recognition request off the main actor so the microphone tap can append audio.
nonisolated final class SpeechAudioRequest: @unchecked Sendable {
    let request: SFSpeechAudioBufferRecognitionRequest

    init() {
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.requiresOnDeviceRecognition = true
        self.request = request
    }

    func append(_ buffer: AVAudioPCMBuffer) {
        request.append(buffer)
    }

    func endAudio() {
        request.endAudio()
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
    }

    private func start() async {
        errorMessage = nil
        isStarting = true
        defer { isStarting = false }

        stop()
        let sessionID = sessionID
        userStopped = false

        guard await requestSpeechAuthorization() else {
            guard sessionID == self.sessionID else { return }
            errorMessage = "Speech recognition permission was denied."
            return
        }
        guard sessionID == self.sessionID else { return }

        guard await requestMicrophonePermission() else {
            guard sessionID == self.sessionID else { return }
            errorMessage = "Microphone permission was denied."
            return
        }
        guard sessionID == self.sessionID else { return }

        guard let speechRecognizer, speechRecognizer.isAvailable else {
            errorMessage = "Speech recognition is not available right now."
            return
        }

        guard speechRecognizer.supportsOnDeviceRecognition else {
            errorMessage = "On-device speech recognition is not available on this device."
            return
        }

        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playAndRecord, mode: .measurement, options: [.duckOthers, .defaultToSpeaker])
            try session.setActive(true, options: .notifyOthersOnDeactivation)
        } catch {
            errorMessage = "Could not start the microphone."
            return
        }

        let inputNode = audioEngine.inputNode
        let format = inputNode.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            errorMessage = "No microphone is available."
            return
        }

        guard sessionID == self.sessionID else { return }

        let audioRequest = SpeechAudioRequest()
        self.audioRequest = audioRequest
        inputNode.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            audioRequest.append(buffer)
        }
        tapInstalled = true
        audioEngine.prepare()

        do {
            try audioEngine.start()
        } catch {
            errorMessage = "Could not start the microphone."
            removeTap()
            audioRequest.endAudio()
            self.audioRequest = nil
            return
        }

        transcript = ""
        isListening = true

        recognitionTask = speechRecognizer.recognitionTask(with: audioRequest.request) { [weak self] result, error in
            let text = result?.bestTranscription.formattedString
            let finished = (result?.isFinal ?? false) || error != nil
            Task { @MainActor in
                guard let self else { return }
                if let text, !text.isEmpty {
                    self.transcript = text
                }
                if finished, self.isListening {
                    if error != nil, !self.userStopped {
                        self.errorMessage = "Speech recognition stopped."
                    }
                    self.stop()
                }
            }
        }
    }

    private func removeTap() {
        guard tapInstalled else { return }
        audioEngine.inputNode.removeTap(onBus: 0)
        tapInstalled = false
    }

    private func requestSpeechAuthorization() async -> Bool {
        await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status == .authorized)
            }
        }
    }

    private func requestMicrophonePermission() async -> Bool {
        await withCheckedContinuation { continuation in
            AVAudioSession.sharedInstance().requestRecordPermission { granted in
                continuation.resume(returning: granted)
            }
        }
    }
}
