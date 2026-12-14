import Combine
import SwiftUI
import UIKit

enum KeyboardInputMode: Equatable {
    case voice
    case qwerty
}

enum KeyboardInlinePicker: Equatable {
    case style
}

@MainActor
final class KeyboardSessionViewModel: ObservableObject {
    let store: AppGroupStore
    private let ipcBridge: DictationIPCBridge

    // MARK: - Published UI State

    @Published var mode: KeyboardInputMode = .voice
    @Published var selectedStyle: WritingStylePreset
    @Published var selectedLanguageCode: String
    @Published var hasFullAccess: Bool = false
    @Published var hasMicrophonePermission: Bool = false
    @Published var hasSpeechPermission: Bool = false
    @Published var isNotetakerConflict: Bool = false
    @Published var needsInputModeSwitchKey: Bool = true
    @Published var returnKeyLabel: String = "return"

    // IPC-driven dictation state (zero AVAudioEngine in keyboard extension)
    @Published var isFlowSessionActive: Bool = false
    @Published var isRecording: Bool = false
    @Published var isProcessing: Bool = false
    @Published var liveTranscript: String = ""
    @Published var waveformSamples: [CGFloat] = []
    @Published var elapsedSeconds: Double = 0

    // Undo, toast, picker & app handoff paste
    @Published var lastInsertedText: String?
    @Published var statusToast: String?
    @Published var activePicker: KeyboardInlinePicker?
    @Published var recentAppDictationToPaste: DictationItem?

    // MARK: - Host Callbacks

    var onInsertText: ((String) -> Void)?
    var onDeleteBackward: (() -> Void)?
    var onDeleteBackwardCount: ((Int) -> Void)?
    var onNewLine: (() -> Void)?
    var onNextKeyboard: (() -> Void)?
    var onDocumentContextBeforeInput: (() -> String?)?
    var onOpenURL: ((URL) -> Void)?
    var onSetIdleTimerDisabled: ((Bool) -> Void)?
    var onPreferredHeightChange: ((CGFloat) -> Void)?

    // MARK: - Private State

    private var cancellables: Set<AnyCancellable> = []
    private var toastDismissTask: Task<Void, Never>?
    private nonisolated(unsafe) var daemonPollTask: Task<Void, Never>?
    private var lastHandledSessionID: UUID?
    private var lastKnownHistoryID: UUID?
    private var isMonitoringIPC: Bool = false

    init(
        store: AppGroupStore? = nil,
        ipcBridge: DictationIPCBridge? = nil
    ) {
        let resolvedStore = store ?? .shared
        let resolvedBridge = ipcBridge ?? .shared
        self.store = resolvedStore
        self.ipcBridge = resolvedBridge
        self.selectedStyle = resolvedStore.settings.defaultStyle
        self.selectedLanguageCode = resolvedStore.settings.languageCode
        self.lastKnownHistoryID = resolvedStore.history.first?.id

        let initialState = resolvedBridge.readState()
        self.isFlowSessionActive = resolvedBridge.isDaemonWarm
        if initialState.phase == .resultReady {
            // Avoid re-inserting stale results from a previous keyboard session
            self.lastHandledSessionID = initialState.sessionID
        }

        resolvedStore.objectWillChange
            .sink { [weak self] _ in
                guard let self else { return }
                self.isNotetakerConflict = self.store.isNotetakerRecording
                self.checkForRecentAppDictation()
                self.objectWillChange.send()
                self.notifyPreferredHeight()
            }
            .store(in: &cancellables)
    }

    deinit {
        daemonPollTask?.cancel()
    }

    // MARK: - Computed Helpers

    var currentLanguage: LanguageOption {
        LanguageOption.option(for: selectedLanguageCode)
    }

    var preferredHeight: CGFloat {
        var height: CGFloat = (mode == .voice) ? 248 : 264
        if activePicker != nil {
            height += 40
        }
        return height
    }

    var formattedElapsedTime: String {
        let elapsed = max(0, Int(elapsedSeconds))
        return String(format: "%d:%02d", elapsed / 60, elapsed % 60)
    }

    // MARK: - IPC Lifecycle & Heartbeat Polling

    func startIPCMonitoring() {
        guard !isMonitoringIPC else {
            syncDaemonHeartbeat()
            return
        }
        isMonitoringIPC = true

        // Sync current state immediately
        let snapshot = ipcBridge.readState()
        applyIPCState(snapshot)

        // Observe Darwin IPC state broadcasts from the Main App background daemon
        ipcBridge.startObservingStateUpdates { [weak self] state in
            Task { @MainActor [weak self] in
                self?.applyIPCState(state)
            }
        }

        // Lightweight 1.0s heartbeat check for daemon warmth
        daemonPollTask?.cancel()
        daemonPollTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard !Task.isCancelled else { break }
                await MainActor.run { [weak self] in
                    self?.syncDaemonHeartbeat()
                }
            }
        }
    }

    func stopIPCMonitoring() {
        isMonitoringIPC = false
        daemonPollTask?.cancel()
        daemonPollTask = nil
        ipcBridge.stopObserving()
    }

    private func syncDaemonHeartbeat() {
        let state = ipcBridge.readState()
        let warm = ipcBridge.isDaemonWarm
        if isFlowSessionActive != warm {
            withAnimation(VoxFlowTheme.quickSpring) {
                isFlowSessionActive = warm
            }
        }

        // If the daemon went cold while we thought we were recording/processing, reset gracefully
        if !warm && (isRecording || isProcessing) {
            isRecording = false
            isProcessing = false
            onSetIdleTimerDisabled?(false)
        } else if state.phase == .resultReady && state.sessionID != lastHandledSessionID {
            applyIPCState(state)
        }
    }

    private func applyIPCState(_ state: DictationIPCState) {
        let warm = ipcBridge.isDaemonWarm
        if isFlowSessionActive != warm {
            withAnimation(VoxFlowTheme.quickSpring) {
                isFlowSessionActive = warm
            }
        }

        switch state.phase {
        case .idle:
            isRecording = false
            isProcessing = false
            liveTranscript = ""
            waveformSamples = []
            elapsedSeconds = 0
            onSetIdleTimerDisabled?(false)

        case .recording:
            isRecording = true
            isProcessing = false
            liveTranscript = state.liveTranscript
            waveformSamples = state.waveformSamples
            elapsedSeconds = state.elapsedSeconds
            onSetIdleTimerDisabled?(true)

        case .processing:
            isRecording = false
            isProcessing = true
            liveTranscript = state.liveTranscript
            elapsedSeconds = state.elapsedSeconds

        case .resultReady:
            isRecording = false
            isProcessing = false
            liveTranscript = ""
            waveformSamples = []
            elapsedSeconds = 0
            onSetIdleTimerDisabled?(false)

            let cleaned = state.finalText.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleaned.isEmpty, state.sessionID != lastHandledSessionID else {
                return
            }

            lastHandledSessionID = state.sessionID
            let payload = formattedInsertionPayload(for: cleaned)
            onInsertText?(payload)
            lastInsertedText = payload
            recentAppDictationToPaste = nil

            // Sync history ID so auto-inserted text doesn't also show as a paste pill
            store.reloadAll()
            lastKnownHistoryID = store.history.first?.id

            VoxFlowHaptics.success()
            showToast("Inserted")

        case .error:
            isRecording = false
            isProcessing = false
            waveformSamples = []
            elapsedSeconds = 0
            onSetIdleTimerDisabled?(false)
            if let message = state.errorMessage?.trimmingCharacters(in: .whitespacesAndNewlines),
               !message.isEmpty {
                showToast(message)
            }
        }
    }

    // MARK: - Environment Synchronization

    func refreshEnvironment(
        hasFullAccess: Bool,
        needsInputModeSwitchKey: Bool,
        returnKeyType: UIReturnKeyType?
    ) {
        store.reloadAll()
        self.hasFullAccess = hasFullAccess
        self.hasMicrophonePermission = SpeechTranscriptionService.microphonePermissionGranted()
        self.hasSpeechPermission = SpeechTranscriptionService.speechPermissionGranted()
        self.isNotetakerConflict = store.isNotetakerRecording
        self.needsInputModeSwitchKey = needsInputModeSwitchKey
        self.returnKeyLabel = Self.label(for: returnKeyType)

        if !isRecording && !isProcessing {
            self.selectedStyle = store.settings.defaultStyle
            self.selectedLanguageCode = store.settings.languageCode
        }

        syncDaemonHeartbeat()
        checkForRecentAppDictation()
        notifyPreferredHeight()
    }

    func notifyPreferredHeight() {
        onPreferredHeightChange?(preferredHeight)
    }

    // MARK: - Host-App Handoff Auto-Paste

    private func checkForRecentAppDictation() {
        guard let latest = store.history.first else {
            return
        }

        if let existing = recentAppDictationToPaste,
           Date().timeIntervalSince(existing.createdAt) > 120 {
            recentAppDictationToPaste = nil
        }

        guard latest.id != lastKnownHistoryID else {
            return
        }

        lastKnownHistoryID = latest.id

        let cleaned = latest.cleanedText.trimmingCharacters(in: .whitespacesAndNewlines)
        let ageSeconds = Date().timeIntervalSince(latest.createdAt)
        if latest.status == .completed,
           !cleaned.isEmpty,
           ageSeconds >= -5,
           ageSeconds <= 120 {
            withAnimation(VoxFlowTheme.springAnimation) {
                recentAppDictationToPaste = latest
            }
        }
    }

    func pasteRecentAppDictation() {
        guard let item = recentAppDictationToPaste else { return }
        let cleaned = item.cleanedText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else {
            dismissRecentAppDictation()
            return
        }

        let payload = formattedInsertionPayload(for: cleaned)
        onInsertText?(payload)
        lastInsertedText = payload
        lastKnownHistoryID = item.id

        withAnimation(VoxFlowTheme.springAnimation) {
            recentAppDictationToPaste = nil
        }
        VoxFlowHaptics.success()
        showToast("Inserted")
    }

    func dismissRecentAppDictation() {
        VoxFlowHaptics.light()
        withAnimation(VoxFlowTheme.springAnimation) {
            recentAppDictationToPaste = nil
        }
    }

    // MARK: - Mode, Style & Language Controls

    func toggleMode() {
        VoxFlowHaptics.light()
        withAnimation(VoxFlowTheme.quickSpring) {
            mode = (mode == .voice) ? .qwerty : .voice
            activePicker = nil
        }
        notifyPreferredHeight()
    }

    func toggleStylePicker() {
        VoxFlowHaptics.light()
        withAnimation(VoxFlowTheme.quickSpring) {
            activePicker = (activePicker == .style) ? nil : .style
        }
        notifyPreferredHeight()
    }

    func selectStyle(_ style: WritingStylePreset) {
        VoxFlowHaptics.light()
        selectedStyle = style
        var updated = store.settings
        updated.defaultStyle = style
        store.saveSettings(updated)
        withAnimation(VoxFlowTheme.quickSpring) {
            activePicker = nil
        }
        notifyPreferredHeight()
    }

    func selectLanguage(_ language: LanguageOption) {
        VoxFlowHaptics.light()
        selectedLanguageCode = language.id
        var updated = store.settings
        updated.languageCode = language.id
        store.saveSettings(updated)
    }

    func stopNotetakerConflict() {
        VoxFlowHaptics.light()
        store.setNotetakerRecording(false)
        isNotetakerConflict = false
        showToast("Notetaker stopped")
    }

    // MARK: - Dictation Lifecycle (IPC-Backed, Zero AVAudioEngine)

    func handlePrimaryMicAction() {
        if isProcessing {
            return
        }

        if isRecording {
            stopAndInsertDictation()
            return
        }

        if mode == .qwerty {
            withAnimation(VoxFlowTheme.quickSpring) {
                mode = .voice
                activePicker = nil
            }
            notifyPreferredHeight()
        }

        startDictation()
    }

    func startDictation() {
        store.reloadAll()
        hasMicrophonePermission = SpeechTranscriptionService.microphonePermissionGranted()
        hasSpeechPermission = SpeechTranscriptionService.speechPermissionGranted()
        isNotetakerConflict = store.isNotetakerRecording
        _ = ipcBridge.readState()
        isFlowSessionActive = ipcBridge.isDaemonWarm

        // 1. Full Access check
        guard hasFullAccess else {
            VoxFlowHaptics.warning()
            openMainAppSettings()
            return
        }

        // 2. Microphone & Speech permission check
        guard hasMicrophonePermission && hasSpeechPermission else {
            VoxFlowHaptics.warning()
            openMainAppPermissions()
            return
        }

        // 3. Notetaker conflict check
        guard !isNotetakerConflict else {
            VoxFlowHaptics.warning()
            showToast("Stop Notetaker to dictate")
            return
        }

        // 4. Cold start -> hand off smoothly to Main App to warm up the background audio daemon
        guard isFlowSessionActive else {
            VoxFlowHaptics.light()
            openFlowSession()
            return
        }

        // 5. Warm daemon -> send Darwin IPC start command (zero avfaudio errors!)
        activePicker = nil
        liveTranscript = ""
        waveformSamples = []
        elapsedSeconds = 0
        isRecording = true
        isProcessing = false
        onSetIdleTimerDisabled?(true)
        notifyPreferredHeight()

        ipcBridge.sendCommand(
            .start,
            languageCode: selectedLanguageCode,
            style: selectedStyle
        )
        VoxFlowHaptics.medium()
    }

    func stopAndInsertDictation() {
        guard isRecording else { return }
        VoxFlowHaptics.light()
        isRecording = false
        isProcessing = true
        ipcBridge.sendCommand(.stop, languageCode: nil, style: nil)
    }

    func cancelDictation() {
        guard isRecording || isProcessing else { return }
        VoxFlowHaptics.light()
        isRecording = false
        isProcessing = false
        liveTranscript = ""
        waveformSamples = []
        elapsedSeconds = 0
        onSetIdleTimerDisabled?(false)
        ipcBridge.sendCommand(.cancel, languageCode: nil, style: nil)
    }

    // MARK: - Editing & Undo

    func undoLastDictation() {
        guard let inserted = lastInsertedText, !inserted.isEmpty else { return }
        VoxFlowHaptics.light()
        onDeleteBackwardCount?(inserted.count)
        lastInsertedText = nil
        showToast("Undone")
    }

    func insertText(_ text: String) {
        onInsertText?(text)
    }

    func deleteBackward() {
        onDeleteBackward?()
    }

    func insertNewLine() {
        onNewLine?()
    }

    func advanceToNextKeyboard() {
        onNextKeyboard?()
    }

    // MARK: - Host App Deep Links

    func openFlowSession() {
        lastKnownHistoryID = store.history.first?.id
        if let url = URL(string: "voxflow://session") {
            onOpenURL?(url)
        }
    }

    func openMainAppSettings() {
        VoxFlowHaptics.light()
        if let url = URL(string: "voxflow://settings") {
            onOpenURL?(url)
        }
    }

    func openMainAppPermissions() {
        VoxFlowHaptics.light()
        if let url = URL(string: "voxflow://permissions") {
            onOpenURL?(url)
        }
    }

    // MARK: - Private Helpers

    private func formattedInsertionPayload(for text: String) -> String {
        guard let before = onDocumentContextBeforeInput?(),
              let lastChar = before.last else {
            return text
        }
        let noSpaceCharacters: Set<Character> = [" ", "\n", "\t", "(", "[", "{", "\"", "'", "/"]
        if noSpaceCharacters.contains(lastChar) {
            return text
        }
        return " " + text
    }

    private func showToast(_ message: String) {
        toastDismissTask?.cancel()
        withAnimation(VoxFlowTheme.quickSpring) {
            statusToast = message
        }
        toastDismissTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_800_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                withAnimation(VoxFlowTheme.quickSpring) {
                    if self?.statusToast == message {
                        self?.statusToast = nil
                    }
                }
            }
        }
    }

    private static func label(for returnKeyType: UIReturnKeyType?) -> String {
        switch returnKeyType {
        case .go: return "go"
        case .google, .search, .yahoo: return "search"
        case .join: return "join"
        case .next: return "next"
        case .route: return "route"
        case .send: return "send"
        case .done: return "done"
        case .continue: return "continue"
        default: return "return"
        }
    }
}

// MARK: - UIInputViewController

final class KeyboardViewController: UIInputViewController {
    private var viewModel: KeyboardSessionViewModel!
    private var hostingController: UIHostingController<KeyboardRootView>?
    private var heightConstraint: NSLayoutConstraint?

    override func viewDidLoad() {
        super.viewDidLoad()

        let sessionViewModel = KeyboardSessionViewModel()
        self.viewModel = sessionViewModel
        bindViewModelCallbacks(sessionViewModel)

        let rootView = KeyboardRootView(viewModel: sessionViewModel)
        let host = UIHostingController(rootView: rootView)
        host.view.translatesAutoresizingMaskIntoConstraints = false
        host.view.backgroundColor = .clear

        addChild(host)
        view.addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            host.view.topAnchor.constraint(equalTo: view.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        host.didMove(toParent: self)
        self.hostingController = host

        let constraint = view.heightAnchor.constraint(equalToConstant: sessionViewModel.preferredHeight)
        constraint.priority = UILayoutPriority(999)
        constraint.isActive = true
        self.heightConstraint = constraint
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        refreshKeyboardState()
        viewModel.startIPCMonitoring()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if viewModel.isRecording {
            viewModel.cancelDictation()
        }
        viewModel.stopIPCMonitoring()
        setIdleTimerDisabledIfPermitted(false)
    }

    override func textDidChange(_ textInput: UITextInput?) {
        super.textDidChange(textInput)
        refreshKeyboardState()
    }

    // MARK: - Bindings

    private func bindViewModelCallbacks(_ vm: KeyboardSessionViewModel) {
        vm.onInsertText = { [weak self] text in
            self?.textDocumentProxy.insertText(text)
        }

        vm.onDeleteBackward = { [weak self] in
            self?.textDocumentProxy.deleteBackward()
        }

        vm.onDeleteBackwardCount = { [weak self] count in
            guard let proxy = self?.textDocumentProxy, count > 0 else { return }
            for _ in 0..<count {
                proxy.deleteBackward()
            }
        }

        vm.onNewLine = { [weak self] in
            self?.textDocumentProxy.insertText("\n")
        }

        vm.onNextKeyboard = { [weak self] in
            self?.advanceToNextInputMode()
        }

        vm.onDocumentContextBeforeInput = { [weak self] in
            self?.textDocumentProxy.documentContextBeforeInput
        }

        vm.onOpenURL = { [weak self] url in
            self?.openHostURL(url)
        }

        vm.onSetIdleTimerDisabled = { [weak self] disabled in
            self?.setIdleTimerDisabledIfPermitted(disabled)
        }

        vm.onPreferredHeightChange = { [weak self] newHeight in
            self?.updateKeyboardHeight(newHeight)
        }
    }

    private func refreshKeyboardState() {
        viewModel.refreshEnvironment(
            hasFullAccess: hasFullAccess,
            needsInputModeSwitchKey: needsInputModeSwitchKey,
            returnKeyType: textDocumentProxy.returnKeyType
        )
    }

    private func updateKeyboardHeight(_ height: CGFloat) {
        guard let heightConstraint, abs(heightConstraint.constant - height) > 0.5 else { return }
        heightConstraint.constant = height
        view.setNeedsLayout()
        UIView.animate(withDuration: 0.2, delay: 0, options: [.curveEaseOut]) {
            self.view.layoutIfNeeded()
        }
    }

    // MARK: - App-Extension-Safe Host Interactions

    private func openHostURL(_ url: URL) {
        let openSelector = NSSelectorFromString("openURL:")
        var responder: UIResponder? = self
        while let current = responder {
            if current.responds(to: openSelector) {
                _ = current.perform(openSelector, with: url)
                return
            }
            responder = current.next
        }
        extensionContext?.open(url, completionHandler: nil)
    }

    private func setIdleTimerDisabledIfPermitted(_ disabled: Bool) {
        let selector = NSSelectorFromString("setIdleTimerDisabled:")
        var responder: UIResponder? = self
        while let current = responder {
            if current.responds(to: selector) {
                current.setValue(disabled, forKey: "idleTimerDisabled")
                return
            }
            responder = current.next
        }
    }
}
