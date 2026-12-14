import AVFoundation
import Combine
import Foundation

@MainActor
final class BackgroundDictationDaemon: ObservableObject {
    static let shared = BackgroundDictationDaemon()

    @Published var isSessionWarm: Bool = false
    @Published var isRecordingForKeyboard: Bool = false
    @Published var lastStatusMessage: String? = nil

    private let speechService = SpeechTranscriptionService()
    private let ipcBridge = DictationIPCBridge.shared

    private var keepAliveEngine: AVAudioEngine?
    private var keepAlivePlayer: AVAudioPlayerNode?
    private var heartbeatTimer: Timer?
    private var streamTimer: Timer?

    private var lastActivityDate: Date = Date()
    private var activeSessionID: UUID = UUID()
    private var activeLanguageCode: String = "en-US"
    private var activeStyle: WritingStylePreset = .natural
    private var isObservingCommands: Bool = false

    private nonisolated(unsafe) var interruptionObserver: NSObjectProtocol?
    private nonisolated(unsafe) var routeChangeObserver: NSObjectProtocol?
    private nonisolated(unsafe) var mediaServicesResetObserver: NSObjectProtocol?

    private let idleTimeoutSeconds: TimeInterval = 15 * 60
    private let heartbeatIntervalSeconds: TimeInterval = 1.5
    private let streamIntervalSeconds: TimeInterval = 0.12

    private init() {
        startObservingIPCCommandsIfNeeded()
        registerAudioSessionNotifications()
    }

    deinit {
        if let observer = interruptionObserver {
            NotificationCenter.default.removeObserver(observer)
        }
        if let observer = routeChangeObserver {
            NotificationCenter.default.removeObserver(observer)
        }
        if let observer = mediaServicesResetObserver {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    // MARK: - Public Lifecycle

    @discardableResult
    func warmUpSession() async -> Bool {
        lastActivityDate = Date()
        startObservingIPCCommandsIfNeeded()

        if !SpeechTranscriptionService.microphonePermissionGranted()
            || !SpeechTranscriptionService.speechPermissionGranted() {
            let granted = await speechService.requestPermissions()
            guard granted else {
                isSessionWarm = false
                lastStatusMessage = "Microphone and Speech permissions are required."
                return false
            }
        }

        guard activateBackgroundAudioSession() else {
            isSessionWarm = false
            lastStatusMessage = "Could not activate background audio session."
            return false
        }

        if !isRecordingForKeyboard {
            startSilentKeepAliveEngine()
        }

        startHeartbeatTimer()
        isSessionWarm = true
        lastStatusMessage = "Flow Keyboard Active"

        var current = ipcBridge.readState()
        current.daemonHeartbeat = Date()
        current.daemonAudioStatus = isRecordingForKeyboard
            ? "Recording"
            : (keepAliveEngine?.isRunning == true ? "Keep-alive running" : "Idle")
        current.updatedAt = Date()
        if !isRecordingForKeyboard && current.phase == .error {
            current.phase = .idle
            current.errorMessage = nil
        }
        ipcBridge.writeState(current, notifyKeyboard: true)
        return true
    }

    func stopSession() {
        stopStreamTimer()
        stopHeartbeatTimer()

        if isRecordingForKeyboard {
            speechService.cancelRecording()
            isRecordingForKeyboard = false
        }

        stopSilentKeepAliveEngine()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)

        isSessionWarm = false
        lastStatusMessage = nil

        var state = ipcBridge.readState()
        state.daemonHeartbeat = .distantPast
        state.daemonAudioStatus = "Idle"
        state.phase = .idle
        state.liveTranscript = ""
        state.audioLevel = 0.0
        state.waveformSamples = Array(repeating: 0.08, count: 24)
        state.elapsedSeconds = 0.0
        state.errorMessage = nil
        state.updatedAt = Date()
        ipcBridge.writeState(state, notifyKeyboard: true)
    }

    // MARK: - IPC Command Observation

    private func startObservingIPCCommandsIfNeeded() {
        guard !isObservingCommands else { return }
        isObservingCommands = true
        ipcBridge.startObservingCommands { [weak self] command, state in
            Task { @MainActor [weak self] in
                guard let self else { return }
                await self.handleIPCCommand(command, state: state)
            }
        }
    }

    private func handleIPCCommand(_ command: DictationIPCCommand, state: DictationIPCState) async {
        lastActivityDate = Date()

        switch command {
        case .start:
            await startKeyboardDictation(from: state)
        case .stop:
            await stopKeyboardDictation()
        case .cancel:
            cancelKeyboardDictation()
        case .ping:
            var reply = state
            let now = Date()
            reply.lastPongAt = now
            if isSessionWarm {
                reply.daemonHeartbeat = now
            }
            reply.daemonAudioStatus = isRecordingForKeyboard
                ? "Recording"
                : (keepAliveEngine?.isRunning == true ? "Keep-alive running" : "Idle")
            reply.updatedAt = now
            ipcBridge.writeState(reply, notifyKeyboard: true)
        }
    }

    // MARK: - Keyboard Dictation Flow

    private func startKeyboardDictation(from incomingState: DictationIPCState) async {
        if isRecordingForKeyboard {
            speechService.cancelRecording()
            stopStreamTimer()
            isRecordingForKeyboard = false
        }

        if !SpeechTranscriptionService.microphonePermissionGranted()
            || !SpeechTranscriptionService.speechPermissionGranted() {
            let granted = await speechService.requestPermissions()
            guard granted else {
                publishError("Microphone and Speech permissions are required in VoxFlow.")
                return
            }
        }

        AppGroupStore.shared.reloadAll()
        let settings = AppGroupStore.shared.settings

        let resolvedLanguage = incomingState.languageCode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? settings.languageCode
            : incomingState.languageCode

        activeSessionID = UUID()
        activeLanguageCode = resolvedLanguage
        activeStyle = incomingState.style

        // Pause the silent keep-alive engine while SpeechTranscriptionService owns the microphone engine
        stopSilentKeepAliveEngine()
        _ = activateBackgroundAudioSession()

        let contextualWords = AppGroupStore.shared.dictionary.map(\.term)
            + AppGroupStore.shared.dictionary.flatMap(\.spokenAliases)

        do {
            try speechService.startRecording(
                languageCode: activeLanguageCode,
                whisperBoost: settings.whisperBoostEnabled,
                saveAudioFile: false,
                maxDurationSeconds: 180,
                contextualWords: contextualWords,
                preferOfflineOnly: settings.engineMode == .appleOnDevice,
                allowMixWithOthers: true
            ) { [weak self] in
                Task { @MainActor [weak self] in
                    await self?.stopKeyboardDictation()
                }
            }

            isRecordingForKeyboard = true
            isSessionWarm = true
            lastStatusMessage = "Listening for keyboard…"
            startHeartbeatTimer()

            var nextState = incomingState
            nextState.daemonHeartbeat = Date()
            nextState.daemonAudioStatus = "Recording"
            nextState.phase = .recording
            nextState.sessionID = activeSessionID
            nextState.languageCode = activeLanguageCode
            nextState.style = activeStyle
            nextState.liveTranscript = ""
            nextState.finalText = ""
            nextState.audioLevel = 0.0
            nextState.waveformSamples = speechService.waveformSamples
            nextState.elapsedSeconds = 0.0
            nextState.errorMessage = nil
            nextState.updatedAt = Date()
            ipcBridge.writeState(nextState, notifyKeyboard: true)

            startStreamTimer()
        } catch {
            isRecordingForKeyboard = false
            publishError(error.localizedDescription)
            resumeKeepAliveIfWarm()
        }
    }

    private func stopKeyboardDictation() async {
        stopStreamTimer()

        guard isRecordingForKeyboard || speechService.isRecording else {
            resumeKeepAliveIfWarm()
            return
        }

        var processingState = ipcBridge.readState()
        processingState.daemonHeartbeat = Date()
        processingState.phase = .processing
        processingState.sessionID = activeSessionID
        processingState.liveTranscript = speechService.liveTranscript
        processingState.audioLevel = 0.0
        processingState.updatedAt = Date()
        ipcBridge.writeState(processingState, notifyKeyboard: true)

        let result = await speechService.stopRecording()
        isRecordingForKeyboard = false

        let rawTrimmed = result.transcript.trimmingCharacters(in: .whitespacesAndNewlines)

        // Immediately reactivate background session & keep-alive for instant next dictation
        resumeKeepAliveIfWarm()

        guard !rawTrimmed.isEmpty else {
            var emptyState = ipcBridge.readState()
            emptyState.daemonHeartbeat = Date()
            emptyState.daemonAudioStatus = keepAliveEngine?.isRunning == true ? "Keep-alive running" : "Recovering audio"
            emptyState.phase = .idle
            emptyState.sessionID = activeSessionID
            emptyState.liveTranscript = ""
            emptyState.finalText = ""
            emptyState.audioLevel = 0.0
            emptyState.waveformSamples = Array(repeating: 0.08, count: 24)
            emptyState.elapsedSeconds = 0.0
            emptyState.errorMessage = nil
            emptyState.updatedAt = Date()
            ipcBridge.writeState(emptyState, notifyKeyboard: true)
            lastStatusMessage = "Flow Keyboard Active"
            return
        }

        let store = AppGroupStore.shared
        store.reloadAll()

        let refined = LocalTextRefiner.refine(
            rawText: rawTrimmed,
            style: activeStyle,
            dictionary: store.dictionary,
            snippets: store.snippets,
            removeFillers: store.settings.removeFillersEnabled,
            smartFormatting: store.settings.smartFormattingEnabled,
            languageCode: activeLanguageCode
        )

        let finalCleaned = await OptionalLLMRefiner.refineIfEnabled(
            text: refined.cleanedText,
            style: activeStyle,
            settings: store.settings
        )

        if let snippetID = refined.matchedSnippetID {
            store.incrementSnippetUsage(id: snippetID)
        }

        if !store.settings.zeroDataRetention {
            let item = DictationItem(
                rawText: rawTrimmed,
                cleanedText: finalCleaned,
                style: activeStyle,
                languageCode: activeLanguageCode,
                durationSeconds: result.duration,
                status: .completed,
                errorMessage: nil,
                audioFileName: nil
            )
            store.recordDictation(item)
        }

        var readyState = ipcBridge.readState()
        readyState.daemonHeartbeat = Date()
        readyState.daemonAudioStatus = keepAliveEngine?.isRunning == true ? "Keep-alive running" : "Recovering audio"
        readyState.phase = .resultReady
        readyState.sessionID = activeSessionID
        readyState.languageCode = activeLanguageCode
        readyState.style = activeStyle
        readyState.liveTranscript = finalCleaned
        readyState.finalText = finalCleaned
        readyState.audioLevel = 0.0
        readyState.waveformSamples = Array(repeating: 0.08, count: 24)
        readyState.elapsedSeconds = result.duration
        readyState.errorMessage = nil
        readyState.updatedAt = Date()
        ipcBridge.writeState(readyState, notifyKeyboard: true)

        lastActivityDate = Date()
        lastStatusMessage = "Flow Keyboard Active"
    }

    private func cancelKeyboardDictation() {
        stopStreamTimer()
        speechService.cancelRecording()
        isRecordingForKeyboard = false

        resumeKeepAliveIfWarm()

        var idleState = ipcBridge.readState()
        idleState.daemonHeartbeat = Date()
        idleState.daemonAudioStatus = keepAliveEngine?.isRunning == true ? "Keep-alive running" : "Idle"
        idleState.phase = .idle
        idleState.sessionID = activeSessionID
        idleState.liveTranscript = ""
        idleState.finalText = ""
        idleState.audioLevel = 0.0
        idleState.waveformSamples = Array(repeating: 0.08, count: 24)
        idleState.elapsedSeconds = 0.0
        idleState.errorMessage = nil
        idleState.updatedAt = Date()
        ipcBridge.writeState(idleState, notifyKeyboard: true)

        lastActivityDate = Date()
        lastStatusMessage = isSessionWarm ? "Flow Keyboard Active" : nil
    }

    private func publishError(_ message: String) {
        var errorState = ipcBridge.readState()
        errorState.daemonHeartbeat = isSessionWarm ? Date() : .distantPast
        errorState.daemonAudioStatus = isRecordingForKeyboard
            ? "Recording"
            : (keepAliveEngine?.isRunning == true ? "Keep-alive running" : "Idle")
        errorState.phase = .error
        errorState.sessionID = activeSessionID
        errorState.errorMessage = message
        errorState.audioLevel = 0.0
        errorState.updatedAt = Date()
        ipcBridge.writeState(errorState, notifyKeyboard: true)
        lastStatusMessage = message
    }

    // MARK: - Timers (Heartbeat & Live Streaming)

    private func startHeartbeatTimer() {
        stopHeartbeatTimer()
        heartbeatTimer = Timer.scheduledTimer(withTimeInterval: heartbeatIntervalSeconds, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleHeartbeatTick()
            }
        }
        if let heartbeatTimer {
            RunLoop.main.add(heartbeatTimer, forMode: .common)
        }
    }

    private func stopHeartbeatTimer() {
        heartbeatTimer?.invalidate()
        heartbeatTimer = nil
    }

    private func handleHeartbeatTick() {
        guard isSessionWarm else { return }

        if !isRecordingForKeyboard && Date().timeIntervalSince(lastActivityDate) >= idleTimeoutSeconds {
            stopSession()
            return
        }

        if !isRecordingForKeyboard && keepAliveEngine?.isRunning != true {
            resumeKeepAliveIfWarm()
        }

        var state = ipcBridge.readState()
        state.daemonHeartbeat = Date()
        state.daemonAudioStatus = isRecordingForKeyboard
            ? "Recording"
            : (keepAliveEngine?.isRunning == true ? "Keep-alive running" : "Recovering audio")
        state.updatedAt = Date()
        ipcBridge.writeState(state, notifyKeyboard: false)
    }

    private func startStreamTimer() {
        stopStreamTimer()
        streamTimer = Timer.scheduledTimer(withTimeInterval: streamIntervalSeconds, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.streamLiveTelemetryToKeyboard()
            }
        }
        if let streamTimer {
            RunLoop.main.add(streamTimer, forMode: .common)
        }
    }

    private func stopStreamTimer() {
        streamTimer?.invalidate()
        streamTimer = nil
    }

    private func streamLiveTelemetryToKeyboard() {
        guard isRecordingForKeyboard else { return }
        lastActivityDate = Date()

        var state = ipcBridge.readState()
        state.daemonHeartbeat = Date()
        state.daemonAudioStatus = "Recording"
        state.phase = .recording
        state.sessionID = activeSessionID
        state.languageCode = activeLanguageCode
        state.style = activeStyle
        state.liveTranscript = speechService.liveTranscript
        state.audioLevel = speechService.audioLevel
        state.waveformSamples = speechService.waveformSamples
        state.elapsedSeconds = speechService.elapsedSeconds
        state.errorMessage = speechService.errorMessage
        state.updatedAt = Date()
        ipcBridge.writeState(state, notifyKeyboard: true)
    }

    // MARK: - Background AVAudioSession & Silent Keep-Alive Engine

    @discardableResult
    private func activateBackgroundAudioSession() -> Bool {
        let session = AVAudioSession.sharedInstance()
        #if compiler(>=6.2)
        let bluetoothOption: AVAudioSession.CategoryOptions = .allowBluetoothHFP
        #else
        let bluetoothOption: AVAudioSession.CategoryOptions = .allowBluetooth
        #endif
        do {
            try session.setCategory(
                .playAndRecord,
                mode: .default,
                options: [.mixWithOthers, .defaultToSpeaker, bluetoothOption]
            )
            try session.setActive(true)
            return true
        } catch {
            do {
                try session.setCategory(
                    .playAndRecord,
                    mode: .default,
                    options: [.mixWithOthers, .defaultToSpeaker]
                )
                try session.setActive(true)
                return true
            } catch {
                return false
            }
        }
    }

    private func startSilentKeepAliveEngine() {
        if let engine = keepAliveEngine, engine.isRunning {
            return
        }
        stopSilentKeepAliveEngine()

        let engine = AVAudioEngine()
        let player = AVAudioPlayerNode()
        engine.attach(player)

        guard let format = AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 16_000) else {
            return
        }
        buffer.frameLength = 16_000
        if let channelData = buffer.floatChannelData {
            memset(channelData[0], 0, Int(buffer.frameLength) * MemoryLayout<Float>.size)
        }

        engine.connect(player, to: engine.mainMixerNode, format: format)
        engine.mainMixerNode.outputVolume = 0.0
        player.volume = 0.0

        do {
            engine.prepare()
            try engine.start()
            player.scheduleBuffer(buffer, at: nil, options: .loops, completionHandler: nil)
            player.play()
            self.keepAliveEngine = engine
            self.keepAlivePlayer = player
        } catch {
            engine.stop()
        }
    }

    private func stopSilentKeepAliveEngine() {
        keepAlivePlayer?.stop()
        keepAliveEngine?.stop()
        keepAlivePlayer = nil
        keepAliveEngine = nil
    }

    private func resumeKeepAliveIfWarm() {
        guard isSessionWarm else { return }
        if activateBackgroundAudioSession() {
            startSilentKeepAliveEngine()
        }
    }

    private func registerAudioSessionNotifications() {
        let session = AVAudioSession.sharedInstance()

        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: session,
            queue: .main
        ) { [weak self] notification in
            guard let userInfo = notification.userInfo,
                  let typeValue = userInfo[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: typeValue) else {
                return
            }
            Task { @MainActor [weak self] in
                guard let self else { return }
                switch type {
                case .began:
                    if self.isRecordingForKeyboard {
                        await self.stopKeyboardDictation()
                    }
                    self.stopSilentKeepAliveEngine()
                case .ended:
                    // Always attempt recovery when warm, even if YouTube/WhatsApp omits shouldResume
                    if self.isSessionWarm && !self.isRecordingForKeyboard {
                        self.resumeKeepAliveIfWarm()
                    }
                @unknown default:
                    break
                }
            }
        }

        routeChangeObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: session,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if self.isSessionWarm && !self.isRecordingForKeyboard,
                   self.keepAliveEngine?.isRunning != true {
                    self.resumeKeepAliveIfWarm()
                }
            }
        }

        mediaServicesResetObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.mediaServicesWereResetNotification,
            object: session,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if self.isRecordingForKeyboard {
                    await self.stopKeyboardDictation()
                }
                self.stopSilentKeepAliveEngine()
                if self.isSessionWarm {
                    self.resumeKeepAliveIfWarm()
                }
            }
        }
    }
}
