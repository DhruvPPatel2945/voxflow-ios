import Combine
import CoreGraphics
import Foundation

// MARK: - Cross-Process Dictation IPC Contract

public enum DictationIPCPhase: String, Codable, Equatable, Sendable {
    case idle
    case recording
    case processing
    case resultReady
    case error
}

public enum DictationIPCCommand: String, Codable, Equatable, Sendable {
    case start
    case stop
    case cancel
    case ping
}

public struct DictationIPCState: Codable, Equatable, Sendable {
    public var daemonHeartbeat: Date
    public var phase: DictationIPCPhase
    public var sessionID: UUID
    public var languageCode: String
    public var style: WritingStylePreset
    public var liveTranscript: String
    public var finalText: String
    public var audioLevel: Float
    public var waveformSamples: [CGFloat]
    public var elapsedSeconds: Double
    public var errorMessage: String?
    public var updatedAt: Date
    public var lastPongAt: Date
    public var daemonAudioStatus: String

    private enum CodingKeys: String, CodingKey {
        case daemonHeartbeat
        case phase
        case sessionID
        case languageCode
        case style
        case liveTranscript
        case finalText
        case audioLevel
        case waveformSamples
        case elapsedSeconds
        case errorMessage
        case updatedAt
        case lastPongAt
        case daemonAudioStatus
    }

    public init(
        daemonHeartbeat: Date = .distantPast,
        phase: DictationIPCPhase = .idle,
        sessionID: UUID = UUID(),
        languageCode: String = "en-US",
        style: WritingStylePreset = .natural,
        liveTranscript: String = "",
        finalText: String = "",
        audioLevel: Float = 0.0,
        waveformSamples: [CGFloat] = Array(repeating: 0.12, count: 24),
        elapsedSeconds: Double = 0.0,
        errorMessage: String? = nil,
        updatedAt: Date = .distantPast,
        lastPongAt: Date = .distantPast,
        daemonAudioStatus: String = ""
    ) {
        self.daemonHeartbeat = daemonHeartbeat
        self.phase = phase
        self.sessionID = sessionID
        self.languageCode = languageCode
        self.style = style
        self.liveTranscript = liveTranscript
        self.finalText = finalText
        self.audioLevel = audioLevel
        self.waveformSamples = waveformSamples
        self.elapsedSeconds = elapsedSeconds
        self.errorMessage = errorMessage
        self.updatedAt = updatedAt
        self.lastPongAt = lastPongAt
        self.daemonAudioStatus = daemonAudioStatus
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.daemonHeartbeat = try container.decodeIfPresent(Date.self, forKey: .daemonHeartbeat) ?? .distantPast
        self.phase = try container.decodeIfPresent(DictationIPCPhase.self, forKey: .phase) ?? .idle
        self.sessionID = try container.decodeIfPresent(UUID.self, forKey: .sessionID) ?? UUID()
        self.languageCode = try container.decodeIfPresent(String.self, forKey: .languageCode) ?? "en-US"
        self.style = try container.decodeIfPresent(WritingStylePreset.self, forKey: .style) ?? .natural
        self.liveTranscript = try container.decodeIfPresent(String.self, forKey: .liveTranscript) ?? ""
        self.finalText = try container.decodeIfPresent(String.self, forKey: .finalText) ?? ""
        self.audioLevel = try container.decodeIfPresent(Float.self, forKey: .audioLevel) ?? 0.0
        self.waveformSamples = try container.decodeIfPresent([CGFloat].self, forKey: .waveformSamples) ?? Array(repeating: 0.12, count: 24)
        self.elapsedSeconds = try container.decodeIfPresent(Double.self, forKey: .elapsedSeconds) ?? 0.0
        self.errorMessage = try container.decodeIfPresent(String.self, forKey: .errorMessage)
        self.updatedAt = try container.decodeIfPresent(Date.self, forKey: .updatedAt) ?? .distantPast
        self.lastPongAt = try container.decodeIfPresent(Date.self, forKey: .lastPongAt) ?? .distantPast
        self.daemonAudioStatus = try container.decodeIfPresent(String.self, forKey: .daemonAudioStatus) ?? ""
    }

    public static var initial: DictationIPCState {
        DictationIPCState()
    }
}

public struct FlowDiagnosticReport: Equatable, Sendable {
    public let appGroupID: String
    public let isAppGroupMounted: Bool
    public let isDaemonWarm: Bool
    public let heartbeatAgeSeconds: TimeInterval?
    public let currentPhase: DictationIPCPhase
    public let lastErrorMessage: String?
    public let daemonAudioStatus: String
    public let lastPongAgeSeconds: TimeInterval?

    public init(
        appGroupID: String,
        isAppGroupMounted: Bool,
        isDaemonWarm: Bool,
        heartbeatAgeSeconds: TimeInterval?,
        currentPhase: DictationIPCPhase,
        lastErrorMessage: String?,
        daemonAudioStatus: String,
        lastPongAgeSeconds: TimeInterval?
    ) {
        self.appGroupID = appGroupID
        self.isAppGroupMounted = isAppGroupMounted
        self.isDaemonWarm = isDaemonWarm
        self.heartbeatAgeSeconds = heartbeatAgeSeconds
        self.currentPhase = currentPhase
        self.lastErrorMessage = lastErrorMessage
        self.daemonAudioStatus = daemonAudioStatus
        self.lastPongAgeSeconds = lastPongAgeSeconds
    }
}

// MARK: - Darwin Notification Names (Non-Isolated for Swift 6 C Callbacks)

private enum DictationIPCNotification {
    static let cmdStart = "com.voxflow.ipc.cmd.start"
    static let cmdStop = "com.voxflow.ipc.cmd.stop"
    static let cmdCancel = "com.voxflow.ipc.cmd.cancel"
    static let cmdPing = "com.voxflow.ipc.cmd.ping"
    static let stateChanged = "com.voxflow.ipc.event.stateChanged"
}

// MARK: - DictationIPCBridge

@MainActor
public final class DictationIPCBridge: ObservableObject {
    public static let shared = DictationIPCBridge()

    @Published public var state: DictationIPCState

    /// Whether the shared App Group container is actively mounted and accessible.
    public var isAppGroupMounted: Bool {
        fileManager.containerURL(forSecurityApplicationGroupIdentifier: AppGroupStore.appGroupID) != nil
    }

    /// Elapsed seconds since the last recorded background daemon heartbeat.
    public var lastHeartbeatAgeSeconds: TimeInterval {
        Date().timeIntervalSince(readState().daemonHeartbeat)
    }

    /// Daemon is considered warm when its background audio heartbeat updated within the last 8 seconds.
    public var isDaemonWarm: Bool {
        let heartbeat = readState().daemonHeartbeat
        return Date().timeIntervalSince(heartbeat) < 8.0
    }

    private enum Storage {
        static let stateFileName = "ipc_state.json"
        static let defaultsFallbackKey = "voxflow.ipc.state.v3"
    }

    private let fileManager: FileManager
    private let defaults: UserDefaults
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    private var commandHandler: (@MainActor (DictationIPCCommand, DictationIPCState) -> Void)?
    private var stateUpdateHandler: (@MainActor (DictationIPCState) -> Void)?
    private var isObservingCommands = false
    private var isObservingStateUpdates = false

    public init(fileManager: FileManager = .default, defaults: UserDefaults? = nil) {
        self.fileManager = fileManager
        self.defaults = defaults ?? UserDefaults(suiteName: AppGroupStore.appGroupID) ?? .standard

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        self.encoder = encoder

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        self.decoder = decoder

        self.state = .initial
        self.state = readState()
    }

    deinit {
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        CFNotificationCenterRemoveEveryObserver(center, Unmanaged.passUnretained(self).toOpaque())
    }

    // MARK: - Diagnostics

    public func buildDiagnosticReport() -> FlowDiagnosticReport {
        let now = Date()
        let current = readState()
        let mounted = isAppGroupMounted

        let hasHeartbeat = current.daemonHeartbeat > .distantPast
            && abs(current.daemonHeartbeat.timeIntervalSince(.distantPast)) > 1.0
        let heartbeatAge: TimeInterval? = hasHeartbeat
            ? max(0, now.timeIntervalSince(current.daemonHeartbeat))
            : nil

        let hasPong = current.lastPongAt > .distantPast
            && abs(current.lastPongAt.timeIntervalSince(.distantPast)) > 1.0
        let pongAge: TimeInterval? = hasPong
            ? max(0, now.timeIntervalSince(current.lastPongAt))
            : nil

        let warm = heartbeatAge.map { $0 < 8.0 } ?? false

        return FlowDiagnosticReport(
            appGroupID: AppGroupStore.appGroupID,
            isAppGroupMounted: mounted,
            isDaemonWarm: warm,
            heartbeatAgeSeconds: heartbeatAge,
            currentPhase: current.phase,
            lastErrorMessage: current.errorMessage,
            daemonAudioStatus: current.daemonAudioStatus,
            lastPongAgeSeconds: pongAge
        )
    }

    // MARK: - State Persistence

    private func stateFileURL() -> URL? {
        guard let containerURL = fileManager.containerURL(
            forSecurityApplicationGroupIdentifier: AppGroupStore.appGroupID
        ) else {
            return nil
        }
        return containerURL.appendingPathComponent(Storage.stateFileName)
    }

    public func readState() -> DictationIPCState {
        if let url = stateFileURL(),
           let data = try? Data(contentsOf: url),
           let decoded = try? decoder.decode(DictationIPCState.self, from: data) {
            return decoded
        }

        if let data = defaults.data(forKey: Storage.defaultsFallbackKey),
           let decoded = try? decoder.decode(DictationIPCState.self, from: data) {
            return decoded
        }

        return .initial
    }

    public func writeState(_ newState: DictationIPCState, notifyKeyboard: Bool = true) {
        var stateToPersist = newState
        stateToPersist.updatedAt = Date()
        self.state = stateToPersist

        if let data = try? encoder.encode(stateToPersist) {
            var wroteToFile = false
            if let url = stateFileURL() {
                do {
                    try data.write(to: url, options: [.atomic])
                    wroteToFile = true
                } catch {
                    wroteToFile = false
                }
            }

            if !wroteToFile {
                defaults.set(data, forKey: Storage.defaultsFallbackKey)
            }
        }

        if notifyKeyboard {
            postDarwinNotification(named: DictationIPCNotification.stateChanged)
        }
    }

    // MARK: - Command Dispatch (Keyboard -> Main App)

    public func sendCommand(
        _ command: DictationIPCCommand,
        languageCode: String? = nil,
        style: WritingStylePreset? = nil
    ) {
        var current = readState()
        if let languageCode, !languageCode.isEmpty {
            current.languageCode = languageCode
        }
        if let style {
            current.style = style
        }
        current.updatedAt = Date()

        // Persist requested parameters before firing the Darwin notification
        // so the background daemon always reads the latest language & style.
        writeState(current, notifyKeyboard: false)

        let notificationName: String
        switch command {
        case .start:
            notificationName = DictationIPCNotification.cmdStart
        case .stop:
            notificationName = DictationIPCNotification.cmdStop
        case .cancel:
            notificationName = DictationIPCNotification.cmdCancel
        case .ping:
            notificationName = DictationIPCNotification.cmdPing
        }
        postDarwinNotification(named: notificationName)
    }

    // MARK: - Darwin Observation

    public func startObservingCommands(
        handler: @escaping @MainActor (DictationIPCCommand, DictationIPCState) -> Void
    ) {
        commandHandler = handler
        guard !isObservingCommands else { return }
        isObservingCommands = true

        addDarwinObserver(named: DictationIPCNotification.cmdStart)
        addDarwinObserver(named: DictationIPCNotification.cmdStop)
        addDarwinObserver(named: DictationIPCNotification.cmdCancel)
        addDarwinObserver(named: DictationIPCNotification.cmdPing)
    }

    public func startObservingStateUpdates(
        handler: @escaping @MainActor (DictationIPCState) -> Void
    ) {
        stateUpdateHandler = handler
        guard !isObservingStateUpdates else { return }
        isObservingStateUpdates = true

        addDarwinObserver(named: DictationIPCNotification.stateChanged)
    }

    public func stopObserving() {
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        CFNotificationCenterRemoveEveryObserver(center, Unmanaged.passUnretained(self).toOpaque())
        isObservingCommands = false
        isObservingStateUpdates = false
        commandHandler = nil
        stateUpdateHandler = nil
    }

    // MARK: - Private Darwin Helpers

    private func addDarwinObserver(named name: String) {
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        let observer = Unmanaged.passUnretained(self).toOpaque()

        let callback: CFNotificationCallback = { _, observer, name, _, _ in
            guard let observer else { return }
            let bridge = Unmanaged<DictationIPCBridge>.fromOpaque(observer).takeUnretainedValue()
            let notificationName = name?.rawValue as String?
            Task { @MainActor in
                bridge.handleDarwinNotification(named: notificationName)
            }
        }

        CFNotificationCenterAddObserver(
            center,
            observer,
            callback,
            name as CFString,
            nil,
            .deliverImmediately
        )
    }

    private func postDarwinNotification(named name: String) {
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        CFNotificationCenterPostNotification(center, CFNotificationName(name as CFString), nil, nil, true)
    }

    private func handleDarwinNotification(named name: String?) {
        guard let name else { return }
        let latest = readState()
        self.state = latest

        switch name {
        case DictationIPCNotification.cmdStart:
            commandHandler?(.start, latest)
        case DictationIPCNotification.cmdStop:
            commandHandler?(.stop, latest)
        case DictationIPCNotification.cmdCancel:
            commandHandler?(.cancel, latest)
        case DictationIPCNotification.cmdPing:
            commandHandler?(.ping, latest)
        case DictationIPCNotification.stateChanged:
            stateUpdateHandler?(latest)
        default:
            break
        }
    }
}
