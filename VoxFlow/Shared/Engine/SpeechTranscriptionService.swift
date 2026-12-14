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
            return "Local Whisper model is not bundled yet; using Apple Speech."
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
    private var pendingAudioFileURL: URL?
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private let whisperBoost: Bool

    init(
        audioFile: AVAudioFile?,
        pendingAudioFileURL: URL? = nil,
        recognitionRequest: SFSpeechAudioBufferRecognitionRequest?,
        whisperBoost: Bool
    ) {
        self.audioFile = audioFile
        self.pendingAudioFileURL = pendingAudioFileURL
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
        if audioFile == nil, let url = pendingAudioFileURL {
            pendingAudioFileURL = nil
            if buffer.format.sampleRate > 0, buffer.format.channelCount > 0 {
                audioFile = try? AVAudioFile(forWriting: url, settings: buffer.format.settings)
            }
        }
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
        pendingAudioFileURL = nil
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
    @Published public var activeResolvedLocale: String = "en-US"
    @Published public var statusHint: String? = nil

    private let whisperAdapter: WhisperLocalTranscriber
    private var audioEngine: AVAudioEngine?
    private var speechRecognizer: SFSpeechRecognizer?
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private var audioTapBridge: AudioTapBridge?

    private var recordingStartDate: Date?
    private var activeAudioFileName: String?
    private var activeLanguageCode: String = "en-US"
    private var bestNonEmptyTranscript: String = ""
    private var durationTimer: Timer?
    private var maxDurationLimit: Double?
    private var autoStopHandler: (() -> Void)?
    private var didTriggerAutoStop: Bool = false
    private var finalResultContinuation: CheckedContinuation<String, Never>?
    private var hasFinishedRecognition: Bool = false
    private var keepAudioSessionActiveOnStop: Bool = false

    /// High-frequency Hinglish & Gujlish vocabulary for `SFSpeechRecognizer` contextual biasing.
    private static let indicContextualVocabulary: [String] = [
        // Gujlish core greetings, daily phrases & connectors
        "kem cho", "majama", "su kare che", "shu kare che", "saru che", "barabar",
        "aaje", "kaale", "parso", "hamna", "pachi", "atyare", "savare", "sanje",
        "mukli de", "mukli deje", "aavi jaje", "aavi ja", "jaine aavu", "chalo jaiye",
        "khabar nathi", "koi vandho nahi", "vandho nahi", "bahu saru", "ekdum saras",
        "tamne", "tame", "aapne", "hu", "maru", "taru", "amare", "tamare",
        "kyare", "kevi rite", "ketla", "ketlu", "kya", "kon", "che ne", "chhe ne",
        "ane pachi", "pan", "etle", "etle nahi", "pachhi", "joiye", "malse",
        "phone karje", "call karje", "message karje", "reply aapje", "bhega thaiye",
        "ghare", "office ma", "bahar", "jamvanu", "nashto", "chai", "paani",
        // Hinglish core greetings, daily phrases & connectors
        "kya haal hai", "theek hai", "sab theek hai", "bahut accha", "badiya",
        "chalo", "bhai", "yaar", "dost", "matlab", "samajh gaya", "samajh gayi",
        "kar dena", "bhej dena", "dekh lena", "bata dena", "mil lena", "aa jana",
        "kal milte hain", "aaj milte hain", "abhi aata hoon", "thodi der mein",
        "koi baat nahi", "bilkul", "zaroor", "pakka", "haan", "nahi", "accha",
        "kya kar rahe ho", "kab milna hai", "kahan ho", "kaise ho", "kyun", "kitna",
        "hai na", "aur phir", "lekin", "kyunki", "isliye", "phir bhi", "ho gaya",
        "kaam ho gaya", "abhi busy hoon", "baad mein baat karte hain", "call karna",
        "message karna", "send kar dena", "check kar lena", "update dena",
        // Common Indian tech / work / everyday English terms
        "VoxFlow", "WhatsApp", "UPI", "GPay", "Paytm", "Swiggy", "Zomato",
        "meeting", "deadline", "deploy", "standup", "client", "invoice", "budget"
    ]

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

    // MARK: - Audio Session Configuration

    /// Configures `AVAudioSession` for speech dictation.
    /// Pass `allowMixWithOthers: true` when called from `BackgroundDictationDaemon` so the
    /// background audio session coexists cleanly with music/podcasts and remains alive after stop.
    public func configureAudioSession(allowMixWithOthers: Bool = false) throws {
        let session = AVAudioSession.sharedInstance()

        #if compiler(>=6.2)
        let bluetoothOption: AVAudioSession.CategoryOptions = .allowBluetoothHFP
        #else
        let bluetoothOption: AVAudioSession.CategoryOptions = .allowBluetooth
        #endif

        if allowMixWithOthers {
            do {
                try session.setCategory(
                    .playAndRecord,
                    mode: .spokenAudio,
                    options: [.mixWithOthers, .defaultToSpeaker, bluetoothOption]
                )
                try session.setActive(true)
            } catch {
                do {
                    try session.setCategory(
                        .playAndRecord,
                        mode: .default,
                        options: [.mixWithOthers, .defaultToSpeaker]
                    )
                    try session.setActive(true)
                } catch let fallbackError {
                    let err = SpeechTranscriptionError.audioEngineFailed(fallbackError.localizedDescription)
                    errorMessage = err.localizedDescription
                    throw err
                }
            }
        } else {
            do {
                try session.setCategory(
                    .record,
                    mode: .spokenAudio,
                    options: [.duckOthers]
                )
                try session.setActive(true, options: .notifyOthersOnDeactivation)
            } catch {
                do {
                    try session.setCategory(
                        .playAndRecord,
                        mode: .default,
                        options: [.duckOthers, .defaultToSpeaker]
                    )
                    try session.setActive(true, options: .notifyOthersOnDeactivation)
                } catch let fallbackError {
                    let err = SpeechTranscriptionError.audioEngineFailed(fallbackError.localizedDescription)
                    errorMessage = err.localizedDescription
                    throw err
                }
            }
        }
    }

    // MARK: - Start Recording

    public func startRecording(
        languageCode: String,
        whisperBoost: Bool,
        saveAudioFile: Bool,
        maxDurationSeconds: Double? = 300,
        contextualWords: [String] = [],
        preferOfflineOnly: Bool = false,
        allowMixWithOthers: Bool = false,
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

        // Resolve locale safely along fallback chain (e.g., gujlish/hinglish -> en-IN -> en-US -> current)
        guard let resolved = resolveSpeechRecognizer(for: languageCode) else {
            let err = SpeechTranscriptionError.recognizerUnavailable(languageCode)
            errorMessage = err.localizedDescription
            throw err
        }
        let recognizer = resolved.recognizer
        let resolvedLocaleID = resolved.localeIdentifier

        errorMessage = nil
        liveTranscript = ""
        bestNonEmptyTranscript = ""
        audioLevel = 0.0
        waveformSamples = Array(repeating: 0.08, count: 28)
        elapsedSeconds = 0.0
        activeLanguageCode = languageCode
        activeResolvedLocale = resolvedLocaleID
        maxDurationLimit = maxDurationSeconds
        autoStopHandler = onAutoStop
        didTriggerAutoStop = false
        hasFinishedRecognition = false
        keepAudioSessionActiveOnStop = allowMixWithOthers

        // Configure AVAudioSession with voice AGC enabled (.spokenAudio, never .measurement)
        try configureAudioSession(allowMixWithOthers: allowMixWithOthers)

        let engine = AVAudioEngine()
        let inputNode = engine.inputNode

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.taskHint = .dictation
        // Only force on-device recognition when explicitly requested AND supported by the device
        request.requiresOnDeviceRecognition = preferOfflineOnly && recognizer.supportsOnDeviceRecognition
        if #available(iOS 16.0, *) {
            request.addsPunctuation = true
        }

        // Attach contextual vocabulary (user Personal Dictionary + curated Hinglish/Gujlish biasing)
        let contextualList = buildContextualStrings(
            languageCode: languageCode,
            extraWords: contextualWords
        )
        if !contextualList.isEmpty {
            request.contextualStrings = contextualList
        }

        // Prepare optional audio file (using valid outputFormat or lazy creation on first native buffer)
        var outputAudioFile: AVAudioFile?
        var pendingAudioURL: URL?
        if saveAudioFile {
            let fileName = "voxflow_\(UUID().uuidString).caf"
            let audioURL = AppGroupStore.shared.sharedAudioDirectoryURL().appendingPathComponent(fileName)
            let currentFormat = inputNode.outputFormat(forBus: 0)
            if currentFormat.sampleRate > 0, currentFormat.channelCount > 0 {
                outputAudioFile = try? AVAudioFile(
                    forWriting: audioURL,
                    settings: currentFormat.settings
                )
            }
            if outputAudioFile == nil {
                pendingAudioURL = audioURL
            }
            activeAudioFileName = fileName
        } else {
            activeAudioFileName = nil
        }

        let bridge = AudioTapBridge(
            audioFile: outputAudioFile,
            pendingAudioFileURL: pendingAudioURL,
            recognitionRequest: request,
            whisperBoost: whisperBoost
        )

        self.audioEngine = engine
        self.speechRecognizer = recognizer
        self.recognitionRequest = request
        self.audioTapBridge = bridge

        // Install tap with `format: nil` so AVAudioEngine always uses the live hardware format
        // (essential for background audio mode & Bluetooth HFP route changes).
        inputNode.removeTap(onBus: 0)
        inputNode.installTap(onBus: 0, bufferSize: 1024, format: nil) { [weak self] buffer, _ in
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
            self.audioEngine = nil
            self.audioTapBridge = nil
            self.recognitionRequest = nil
            let err = SpeechTranscriptionError.audioEngineFailed(error.localizedDescription)
            errorMessage = err.localizedDescription
            statusHint = nil
            throw err
        }

        recognitionTask = recognizer.recognitionTask(with: request) { [weak self] result, error in
            let hasResult = (result != nil)
            let candidate = result?.bestTranscription.formattedString
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let isFinal = result?.isFinal ?? false
            let errorInfo: (domain: String, code: Int, description: String)? = error.map { err in
                let nsErr = err as NSError
                return (nsErr.domain, nsErr.code, err.localizedDescription)
            }

            Task { @MainActor [weak self] in
                guard let self else { return }
                if hasResult {
                    if !candidate.isEmpty {
                        self.bestNonEmptyTranscript = candidate
                        self.liveTranscript = candidate
                    }
                    if isFinal {
                        let finalText = candidate.isEmpty ? self.bestNonEmptyTranscript : candidate
                        self.finishRecognitionWaiter(with: finalText)
                    }
                }
                if let errorInfo {
                    let benignAssistantCodes: Set<Int> = [203, 216, 301, 1110]
                    let isBenignAssistantError = errorInfo.domain == "kAFAssistantErrorDomain"
                        && benignAssistantCodes.contains(errorInfo.code)

                    if self.isRecording && !isBenignAssistantError {
                        self.errorMessage = errorInfo.description
                    }

                    let fallbackText = !self.bestNonEmptyTranscript.isEmpty
                        ? self.bestNonEmptyTranscript
                        : self.liveTranscript
                    self.finishRecognitionWaiter(with: fallbackText)
                }
            }
        }

        let option = LanguageOption.option(for: languageCode)
        if whisperBoost {
            statusHint = "Listening in \(option.name) · Boosted for quiet speech"
        } else {
            statusHint = "Listening in \(option.name)..."
        }

        recordingStartDate = Date()
        isRecording = true
        isProcessing = false
        startElapsedTimer()
    }

    // MARK: - Stop Recording

    public func stopRecording() async -> (transcript: String, duration: Double, audioFileName: String?) {
        guard isRecording || isProcessing else {
            let fallback = !bestNonEmptyTranscript.isEmpty ? bestNonEmptyTranscript : liveTranscript
            return (fallback, elapsedSeconds, activeAudioFileName)
        }

        stopElapsedTimer()
        isRecording = false
        isProcessing = true
        statusHint = "Finalizing speech..."

        let duration = recordingStartDate.map { Date().timeIntervalSince($0) } ?? elapsedSeconds
        elapsedSeconds = duration
        var savedFileName = activeAudioFileName

        teardownAudioEngine(endAudio: true)

        // Wait up to 1.8s for SFSpeechRecognizer to flush final tokens
        let appleTranscript: String
        if hasFinishedRecognition {
            appleTranscript = !liveTranscript.isEmpty ? liveTranscript : bestNonEmptyTranscript
        } else {
            appleTranscript = await waitForFinalTranscript(timeoutSeconds: 1.8)
        }

        recognitionTask?.cancel()
        recognitionTask = nil
        recognitionRequest = nil

        var finalTranscript = appleTranscript.trimmingCharacters(in: .whitespacesAndNewlines)
        if finalTranscript.isEmpty && !bestNonEmptyTranscript.isEmpty {
            finalTranscript = bestNonEmptyTranscript.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        // Verify saved audio file actually exists on disk
        if let fileName = savedFileName {
            let audioURL = AppGroupStore.shared.sharedAudioDirectoryURL().appendingPathComponent(fileName)
            if !FileManager.default.fileExists(atPath: audioURL.path) {
                savedFileName = nil
                activeAudioFileName = nil
            }
        }

        // Optional local Whisper pass if an adapter is installed and audio was saved
        if whisperAdapter.isAvailable, let savedFileName {
            let audioURL = AppGroupStore.shared.sharedAudioDirectoryURL().appendingPathComponent(savedFileName)
            if let whisperText = try? await whisperAdapter.transcribe(audioFileURL: audioURL, languageCode: activeLanguageCode),
               !whisperText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                finalTranscript = whisperText.trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }

        liveTranscript = finalTranscript
        audioLevel = 0.0
        waveformSamples = Array(repeating: 0.08, count: 28)
        isProcessing = false
        statusHint = nil
        deactivateAudioSessionIfNeeded()

        return (finalTranscript, duration, savedFileName)
    }

    // MARK: - Cancel Recording

    public func cancelRecording() {
        stopElapsedTimer()
        isRecording = false
        isProcessing = false
        statusHint = nil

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
        bestNonEmptyTranscript = ""
        audioLevel = 0.0
        waveformSamples = Array(repeating: 0.08, count: 28)
        elapsedSeconds = 0.0
        deactivateAudioSessionIfNeeded()
    }

    // MARK: - Private Helpers

    private func resolveSpeechRecognizer(
        for languageCode: String
    ) -> (recognizer: SFSpeechRecognizer, localeIdentifier: String)? {
        let option = LanguageOption.option(for: languageCode)
        let primary = option.speechLocaleIdentifier
        let lowerPrimary = primary.lowercased()

        var candidates: [String] = [primary]
        if lowerPrimary.hasPrefix("gu") {
            candidates.append(contentsOf: ["hi-IN", "en-IN", "en-US"])
        } else if lowerPrimary.hasPrefix("hi") {
            candidates.append(contentsOf: ["en-IN", "en-US"])
        } else if lowerPrimary == "en-in" {
            candidates.append(contentsOf: ["en-US", "en-GB"])
        } else if lowerPrimary != "en-us" {
            candidates.append("en-US")
        }
        candidates.append(Locale.current.identifier.replacingOccurrences(of: "_", with: "-"))

        var seen = Set<String>()
        for candidate in candidates {
            let normalized = candidate.replacingOccurrences(of: "_", with: "-")
            guard seen.insert(normalized.lowercased()).inserted else { continue }
            if let recognizer = SFSpeechRecognizer(locale: Locale(identifier: normalized)),
               recognizer.isAvailable {
                return (recognizer, normalized)
            }
        }

        // Last-resort: accept an initialized recognizer even if availability flag lags momentarily
        for candidate in candidates {
            let normalized = candidate.replacingOccurrences(of: "_", with: "-")
            if let recognizer = SFSpeechRecognizer(locale: Locale(identifier: normalized)) {
                return (recognizer, normalized)
            }
        }

        return nil
    }

    private func buildContextualStrings(languageCode: String, extraWords: [String]) -> [String] {
        var result: [String] = []
        var seen = Set<String>()

        func appendUnique(_ words: [String]) {
            for word in words {
                let trimmed = word.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { continue }
                if seen.insert(trimmed.lowercased()).inserted {
                    result.append(trimmed)
                }
            }
        }

        appendUnique(extraWords)

        let lower = languageCode.replacingOccurrences(of: "_", with: "-").lowercased()
        let isIndicMode = lower == "en-in-hinglish"
            || lower == "en-in-gujlish"
            || lower == "en-in"
            || lower == "hi-in"
            || lower == "gu-in"
            || lower.contains("hinglish")
            || lower.contains("gujlish")

        if isIndicMode {
            appendUnique(Self.indicContextualVocabulary)
        }

        return result
    }

    private func updateAudioMeter(level: Float) {
        // Smooth attack/decay for calm waveform motion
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
        let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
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
        RunLoop.main.add(timer, forMode: .common)
        durationTimer = timer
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

    private func deactivateAudioSessionIfNeeded() {
        guard !keepAudioSessionActiveOnStop else { return }
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func waitForFinalTranscript(timeoutSeconds: Double) async -> String {
        await withCheckedContinuation { continuation in
            self.finalResultContinuation = continuation
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(timeoutSeconds * 1_000_000_000))
                guard let self else { return }
                let fallback = !self.bestNonEmptyTranscript.isEmpty
                    ? self.bestNonEmptyTranscript
                    : self.liveTranscript
                self.finishRecognitionWaiter(with: fallback)
            }
        }
    }

    private func finishRecognitionWaiter(with text: String) {
        hasFinishedRecognition = true
        let resolved = text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? bestNonEmptyTranscript
            : text
        if let continuation = finalResultContinuation {
            finalResultContinuation = nil
            continuation.resume(returning: resolved)
        }
    }
}
