import AVFoundation
import Combine
import Foundation
import Speech

// MARK: - Local Whisper Integration Hook

public protocol WhisperLocalTranscriber: Sendable {
    var isAvailable: Bool { get }
    func transcribe(audioFileURL: URL, languageCode: String) async throws -> String
}

public enum WhisperAdapterError: LocalizedError {
    case modelNotInstalled

    public var errorDescription: String? {
        switch self {
        case .modelNotInstalled:
            return "Local Whisper model is not bundled yet; using Apple On-Device Speech."
        }
    }
}

/// Drop-in adapter point for WhisperKit / whisper.cpp integration.
public struct LocalWhisperStubAdapter: WhisperLocalTranscriber {
    public init() {}

    public var isAvailable: Bool { false }

    public func transcribe(audioFileURL: URL, languageCode: String) async throws -> String {
        throw WhisperAdapterError.modelNotInstalled
    }
}

// MARK: - Speech Transcription Errors

public enum SpeechTranscriptionError: LocalizedError {
    case permissionsDenied
    case recognizerUnavailable(String)
    case audioEngineFailed(String)

    public var errorDescription: String? {
        switch self {
        case .permissionsDenied:
            return "Microphone and Speech Recognition permissions are required to dictate."
        case .recognizerUnavailable(let locale):
            return "Speech recognizer is unavailable for \(locale) right now."
        case .audioEngineFailed(let detail):
            return "Could not start audio capture: \(detail)"
        }
    }
}

// MARK: - Thread-Safe Audio Tap State

private final class AudioTapBridge: @unchecked Sendable {
    private let lock = NSLock()
    private var audioFile: AVAudioFile?
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private let whisperBoost: Bool

    init(
        audioFile: AVAudioFile?,
        recognitionRequest: SFSpeechAudioBufferRecognitionRequest?,
        whisperBoost: Bool
    ) {
        self.audioFile = audioFile
        self.recognitionRequest = recognitionRequest
        self.whisperBoost = whisperBoost
    }

    func process(buffer: AVAudioPCMBuffer) -> Float {
        let level = Self.applyWhisperBoostIfNeededAndComputeLevel(
            buffer: buffer,
            whisperBoost: whisperBoost
        )

        lock.lock()
        let request = recognitionRequest
        let file = audioFile
        lock.unlock()

        request?.append(buffer)
        if let file {
            try? file.write(from: buffer)
        }
        return level
    }

    func detach() {
        lock.lock()
        recognitionRequest?.endAudio()
        recognitionRequest = nil
        audioFile = nil
        lock.unlock()
    }

    /// Applies optional Whisper / Quiet Speech software gain (+10 dB with soft-clipping limiter)
    /// and returns a normalized RMS dB level in `0.0...1.0`.
    private static func applyWhisperBoostIfNeededAndComputeLevel(
        buffer: AVAudioPCMBuffer,
        whisperBoost: Bool
    ) -> Float {
        guard let channelData = buffer.floatChannelData else { return 0.0 }
        let channelCount = Int(buffer.format.channelCount)
        let frameLength = Int(buffer.frameLength)
        guard channelCount > 0, frameLength > 0 else { return 0.0 }

        var sumSquares: Float = 0.0
        let gain: Float = whisperBoost ? 3.2 : 1.0

        for channel in 0..<channelCount {
            let samples = channelData[channel]
            if whisperBoost {
                for i in 0..<frameLength {
                    // Smooth tanh soft-clipping limiter prevents harsh digital clipping on loud transients
                    let boosted = tanhf(samples[i] * gain)
                    samples[i] = boosted
                    if channel == 0 {
                        sumSquares += boosted * boosted
                    }
                }
            } else if channel == 0 {
                for i in 0..<frameLength {
                    let s = samples[i]
                    sumSquares += s * s
                }
            }
        }

        let rms = sqrtf(sumSquares / Float(frameLength))
        let db = 20.0 * log10f(max(rms, 1e-6))
        // Normalize -55 dB (silence) ... -5 dB (loud speech) to 0.0 ... 1.0
        let normalized = (db + 55.0) / 50.0
        return min(max(normalized, 0.0), 1.0)
    }
}

// MARK: - SpeechTranscriptionService

@MainActor
public final class SpeechTranscriptionService: ObservableObject {
    @Published public var isRecording: Bool = false
    @Published public var isProcessing: Bool = false
    @Published public var liveTranscript: String = ""
    @Published public var audioLevel: Float = 0.0
    @Published public var waveformSamples: [CGFloat] = Array(repeating: 0.08, count: 28)
    @Published public var elapsedSeconds: Double = 0.0
    @Published public var errorMessage: String? = nil

    private let whisperAdapter: WhisperLocalTranscriber
    private var audioEngine: AVAudioEngine?
    private var speechRecognizer: SFSpeechRecognizer?
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private var audioTapBridge: AudioTapBridge?

    private var recordingStartDate: Date?
    private var activeAudioFileName: String?
    private var activeLanguageCode: String = "en-US"
    private var durationTimer: Timer?
    private var maxDurationLimit: Double?
    private var autoStopHandler: (() -> Void)?
    private var didTriggerAutoStop: Bool = false
    private var finalResultContinuation: CheckedContinuation<String, Never>?
    private var hasFinishedRecognition: Bool = false

    public init(whisperAdapter: WhisperLocalTranscriber = LocalWhisperStubAdapter()) {
        self.whisperAdapter = whisperAdapter
    }

    // MARK: - Permissions

    public static func microphonePermissionGranted() -> Bool {
        AVAudioApplication.shared.recordPermission == .granted
    }

    public static func speechPermissionGranted() -> Bool {
        SFSpeechRecognizer.authorizationStatus() == .authorized
    }

    public func requestPermissions() async -> Bool {
        let micGranted: Bool
        if Self.microphonePermissionGranted() {
            micGranted = true
        } else {
            micGranted = await AVAudioApplication.requestRecordPermission()
        }

        let speechGranted: Bool
        if Self.speechPermissionGranted() {
            speechGranted = true
        } else {
            speechGranted = await withCheckedContinuation { continuation in
                SFSpeechRecognizer.requestAuthorization { status in
                    continuation.resume(returning: status == .authorized)
                }
            }
        }

        if !micGranted || !speechGranted {
            errorMessage = SpeechTranscriptionError.permissionsDenied.localizedDescription
        } else {
            errorMessage = nil
        }
        return micGranted && speechGranted
    }

    // MARK: - Start Recording

    public func startRecording(
        languageCode: String,
        whisperBoost: Bool,
        saveAudioFile: Bool,
        maxDurationSeconds: Double? = 300,
        onAutoStop: (() -> Void)? = nil
    ) throws {
        if isRecording {
            cancelRecording()
        }

        guard Self.microphonePermissionGranted(), Self.speechPermissionGranted() else {
            let err = SpeechTranscriptionError.permissionsDenied
            errorMessage = err.localizedDescription
            throw err
        }

        let recognizer = Self.resolveSpeechRecognizer(for: languageCode)
        guard let recognizer, recognizer.isAvailable else {
            let err = SpeechTranscriptionError.recognizerUnavailable(languageCode)
            errorMessage = err.localizedDescription
            throw err
        }

        errorMessage = nil
        liveTranscript = ""
        audioLevel = 0.0
        waveformSamples = Array(repeating: 0.08, count: 28)
        elapsedSeconds = 0.0
        activeLanguageCode = languageCode
        maxDurationLimit = maxDurationSeconds
        autoStopHandler = onAutoStop
        didTriggerAutoStop = false
        hasFinishedRecognition = false

        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(
                .playAndRecord,
                mode: .measurement,
                options: [.duckOthers, .defaultToSpeaker, .allowBluetooth]
            )
            try session.setActive(true, options: .notifyOthersOnDeactivation)
        } catch {
            let err = SpeechTranscriptionError.audioEngineFailed(error.localizedDescription)
            errorMessage = err.localizedDescription
            throw err
        }

        let engine = AVAudioEngine()
        let inputNode = engine.inputNode
        let inputFormat = inputNode.outputFormat(forBus: 0)
        guard inputFormat.sampleRate > 0, inputFormat.channelCount > 0 else {
            let err = SpeechTranscriptionError.audioEngineFailed("No active microphone input format.")
            errorMessage = err.localizedDescription
            throw err
        }

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.taskHint = .dictation
        if recognizer.supportsOnDeviceRecognition {
            request.requiresOnDeviceRecognition = true
        }
        if #available(iOS 16.0, *) {
            request.addsPunctuation = true
        }

        var outputAudioFile: AVAudioFile?
        if saveAudioFile {
            let fileName = "voxflow_\(UUID().uuidString).caf"
            let audioURL = AppGroupStore.shared.sharedAudioDirectoryURL().appendingPathComponent(fileName)
            outputAudioFile = try? AVAudioFile(
                forWriting: audioURL,
                settings: inputFormat.settings
            )
            activeAudioFileName = outputAudioFile != nil ? fileName : nil
        } else {
            activeAudioFileName = nil
        }

        let bridge = AudioTapBridge(
            audioFile: outputAudioFile,
            recognitionRequest: request,
            whisperBoost: whisperBoost
        )

        self.audioEngine = engine
        self.speechRecognizer = recognizer
        self.recognitionRequest = request
        self.audioTapBridge = bridge

        inputNode.removeTap(onBus: 0)
        inputNode.installTap(onBus: 0, bufferSize: 1024, format: inputFormat) { [weak self] buffer, _ in
            let level = bridge.process(buffer: buffer)
            Task { @MainActor [weak self] in
                guard let self, self.isRecording else { return }
                self.updateAudioMeter(level: level)
            }
        }

        engine.prepare()
        do {
            try engine.start()
        } catch {
            inputNode.removeTap(onBus: 0)
            bridge.detach()
            let err = SpeechTranscriptionError.audioEngineFailed(error.localizedDescription)
            errorMessage = err.localizedDescription
            throw err
        }

        recognitionTask = recognizer.recognitionTask(with: request) { [weak self] result, error in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if let result {
                    let rawFormatted = result.bestTranscription.formattedString
                    self.liveTranscript = self.transformTranscriptForActiveLanguage(rawFormatted)
                    if result.isFinal {
                        self.finishRecognitionWaiter(with: self.liveTranscript)
                    }
                }
                if let error {
                    // Ignore expected cancellation errors when user stops or cancels recording
                    let nsError = error as NSError
                    let isBenignCancel = nsError.domain == "kAFAssistantErrorDomain" && (nsError.code == 216 || nsError.code == 1110)
                    if !isBenignCancel && self.isRecording {
                        self.errorMessage = error.localizedDescription
                    }
                    self.finishRecognitionWaiter(with: self.liveTranscript)
                }
            }
        }

        recordingStartDate = Date()
        isRecording = true
        isProcessing = false
        startElapsedTimer()
    }

    // MARK: - Stop Recording

    public func stopRecording() async -> (transcript: String, duration: Double, audioFileName: String?) {
        guard isRecording || isProcessing else {
            return (liveTranscript, elapsedSeconds, activeAudioFileName)
        }

        stopElapsedTimer()
        isRecording = false
        isProcessing = true

        let duration = recordingStartDate.map { Date().timeIntervalSince($0) } ?? elapsedSeconds
        elapsedSeconds = duration
        let savedFileName = activeAudioFileName

        teardownAudioEngine(endAudio: true)

        // Wait briefly (up to 1.4s) for SFSpeechRecognizer to flush final tokens
        let appleTranscript: String
        if hasFinishedRecognition {
            appleTranscript = liveTranscript
        } else {
            appleTranscript = await waitForFinalTranscript(timeoutSeconds: 1.4)
        }

        recognitionTask?.cancel()
        recognitionTask = nil
        recognitionRequest = nil

        var finalTranscript = transformTranscriptForActiveLanguage(
            appleTranscript.trimmingCharacters(in: .whitespacesAndNewlines)
        )

        // Optional local Whisper pass if an adapter is installed and audio was saved
        if whisperAdapter.isAvailable, let savedFileName {
            let audioURL = AppGroupStore.shared.sharedAudioDirectoryURL().appendingPathComponent(savedFileName)
            if let whisperText = try? await whisperAdapter.transcribe(audioFileURL: audioURL, languageCode: activeLanguageCode),
               !whisperText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                finalTranscript = transformTranscriptForActiveLanguage(
                    whisperText.trimmingCharacters(in: .whitespacesAndNewlines)
                )
            }
        }

        liveTranscript = finalTranscript
        audioLevel = 0.0
        waveformSamples = Array(repeating: 0.08, count: 28)
        isProcessing = false
        deactivateAudioSession()

        return (finalTranscript, duration, savedFileName)
    }

    // MARK: - Cancel Recording

    public func cancelRecording() {
        stopElapsedTimer()
        isRecording = false
        isProcessing = false

        teardownAudioEngine(endAudio: false)
        recognitionTask?.cancel()
        recognitionTask = nil
        recognitionRequest = nil
        finishRecognitionWaiter(with: "")

        if let fileName = activeAudioFileName {
            let url = AppGroupStore.shared.sharedAudioDirectoryURL().appendingPathComponent(fileName)
            try? FileManager.default.removeItem(at: url)
            activeAudioFileName = nil
        }

        liveTranscript = ""
        audioLevel = 0.0
        waveformSamples = Array(repeating: 0.08, count: 28)
        elapsedSeconds = 0.0
        deactivateAudioSession()
    }

    // MARK: - Private Helpers

    private static func resolveSpeechRecognizer(for languageCode: String) -> SFSpeechRecognizer? {
        let candidates = LanguageOption.speechRecognizerLocaleCandidates(for: languageCode)
        var firstValid: SFSpeechRecognizer?
        for candidate in candidates {
            if let recognizer = SFSpeechRecognizer(locale: Locale(identifier: candidate)) {
                if recognizer.isAvailable {
                    return recognizer
                }
                if firstValid == nil {
                    firstValid = recognizer
                }
            }
        }
        return firstValid ?? SFSpeechRecognizer()
    }

    private func transformTranscriptForActiveLanguage(_ text: String) -> String {
        guard LanguageOption.isRomanizedIndic(activeLanguageCode) else {
            return text
        }
        return IndicRomanizer.romanize(text, languageCode: activeLanguageCode)
    }

    private func updateAudioMeter(level: Float) {
        // Smooth attack/decay for pleasing Studio Editorial waveform motion
        let smoothed = audioLevel * 0.35 + level * 0.65
        audioLevel = smoothed

        let clampedBar = max(0.08, min(1.0, CGFloat(smoothed)))
        var nextSamples = waveformSamples
        if nextSamples.count >= 28 {
            nextSamples.removeFirst(nextSamples.count - 27)
        }
        nextSamples.append(clampedBar)
        waveformSamples = nextSamples
    }

    private func startElapsedTimer() {
        stopElapsedTimer()
        durationTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.isRecording, let start = self.recordingStartDate else { return }
                let elapsed = Date().timeIntervalSince(start)
                self.elapsedSeconds = elapsed

                if let limit = self.maxDurationLimit,
                   elapsed >= limit,
                   !self.didTriggerAutoStop {
                    self.didTriggerAutoStop = true
                    if let handler = self.autoStopHandler {
                        handler()
                    } else {
                        _ = await self.stopRecording()
                    }
                }
            }
        }
    }

    private func stopElapsedTimer() {
        durationTimer?.invalidate()
        durationTimer = nil
    }

    private func teardownAudioEngine(endAudio: Bool) {
        if let engine = audioEngine {
            engine.inputNode.removeTap(onBus: 0)
            if engine.isRunning {
                engine.stop()
            }
        }
        audioEngine = nil

        if endAudio {
            audioTapBridge?.detach()
        } else {
            audioTapBridge?.detach()
        }
        audioTapBridge = nil
    }

    private func deactivateAudioSession() {
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func waitForFinalTranscript(timeoutSeconds: Double) async -> String {
        await withCheckedContinuation { continuation in
            self.finalResultContinuation = continuation
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(timeoutSeconds * 1_000_000_000))
                guard let self else { return }
                self.finishRecognitionWaiter(with: self.liveTranscript)
            }
        }
    }

    private func finishRecognitionWaiter(with text: String) {
        hasFinishedRecognition = true
        if let continuation = finalResultContinuation {
            finalResultContinuation = nil
            continuation.resume(returning: text)
        }
    }
}
