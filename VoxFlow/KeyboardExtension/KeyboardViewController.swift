import Combine
import SwiftUI
import UIKit

enum KeyboardInputMode: Equatable {
    case voice
    case qwerty
}

enum KeyboardInlinePicker: Equatable {
    case style
    case language
}

@MainActor
final class KeyboardSessionViewModel: ObservableObject {
    let store: AppGroupStore
    let transcriptionService: SpeechTranscriptionService

    @Published var mode: KeyboardInputMode = .voice
    @Published var selectedStyle: WritingStylePreset
    @Published var selectedLanguageCode: String
    @Published var hasFullAccess: Bool = false
    @Published var hasMicrophonePermission: Bool = false
    @Published var hasSpeechPermission: Bool = false
    @Published var isNotetakerConflict: Bool = false
    @Published var needsInputModeSwitchKey: Bool = true
    @Published var returnKeyLabel: String = "return"
    @Published var lastInsertedText: String?
    @Published var lastErrorMessage: String?
    @Published var showAudioSessionFallback: Bool = false
    @Published var statusToast: String?
    @Published var activePicker: KeyboardInlinePicker?
    @Published var recentAppDictationToPaste: DictationItem?

    let maxDurationSeconds: Double = 300

    var onInsertText: ((String) -> Void)?
    var onDeleteBackward: (() -> Void)?
    var onDeleteBackwardCount: ((Int) -> Void)?
    var onNewLine: (() -> Void)?
    var onNextKeyboard: (() -> Void)?
    var onDocumentContextBeforeInput: (() -> String?)?
    var onOpenURL: ((URL) -> Void)?
    var onSetIdleTimerDisabled: ((Bool) -> Void)?
    var onPreferredHeightChange: ((CGFloat) -> Void)?

    private var cancellables: Set<AnyCancellable> = []
    private var toastDismissTask: Task<Void, Never>?
    private var lastKnownHistoryID: UUID?

    init(
        store: AppGroupStore? = nil,
        transcriptionService: SpeechTranscriptionService? = nil
    ) {
        let resolvedStore = store ?? .shared
        let resolvedTranscriptionService = transcriptionService ?? SpeechTranscriptionService()
        self.store = resolvedStore
        self.transcriptionService = resolvedTranscriptionService
        self.selectedStyle = resolvedStore.settings.defaultStyle
        self.selectedLanguageCode = resolvedStore.settings.languageCode
        self.lastKnownHistoryID = resolvedStore.history.first?.id

        resolvedTranscriptionService.objectWillChange
            .sink { [weak self] _ in
                self?.objectWillChange.send()
            }
            .store(in: &cancellables)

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

    // MARK: - Computed Helpers

    var isRecording: Bool {
        transcriptionService.isRecording
    }

    var isProcessing: Bool {
        transcriptionService.isProcessing
    }

    var currentLanguage: LanguageOption {
        LanguageOption.option(for: selectedLanguageCode)
    }

    var whisperBoostEnabled: Bool {
        store.settings.whisperBoostEnabled
    }

    var engineModeBadgeLabel: String {
        switch store.settings.engineMode {
        case .appleOnDevice:
            return "On-Device"
        case .localWhisper:
            return "Whisper"
        case .hybridAuto:
            return "Hybrid Auto"
        }
    }

    var hasActiveBanner: Bool {
        !hasFullAccess
            || !hasMicrophonePermission
            || !hasSpeechPermission
            || isNotetakerConflict
            || showAudioSessionFallback
    }

    var preferredHeight: CGFloat {
        var height: CGFloat = (mode == .voice) ? 296 : 268
        if hasActiveBanner {
            height += 42
        }
        if activePicker != nil {
            height += 40
        }
        if mode == .voice && recentAppDictationToPaste != nil {
            height += 38
        }
        return min(height, 384)
    }

    var formattedElapsedTime: String {
        let elapsed = max(0, Int(transcriptionService.elapsedSeconds))
        let total = Int(maxDurationSeconds)
        return String(format: "%02d:%02d / %02d:%02d", elapsed / 60, elapsed % 60, total / 60, total % 60)
    }

    // MARK: - State Synchronization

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
                showAudioSessionFallback = false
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
        lastErrorMessage = nil
        showAudioSessionFallback = false
        lastKnownHistoryID = item.id

        withAnimation(VoxFlowTheme.springAnimation) {
            recentAppDictationToPaste = nil
        }
        notifyPreferredHeight()
        triggerNotificationHaptic(.success)
        showToast("Pasted from VoxFlow")
    }

    func dismissRecentAppDictation() {
        VoxFlowHaptics.light()
        withAnimation(VoxFlowTheme.springAnimation) {
            recentAppDictationToPaste = nil
        }
        notifyPreferredHeight()
    }

    // MARK: - User Actions

    func toggleMode() {
        VoxFlowHaptics.light()
        withAnimation(VoxFlowTheme.springAnimation) {
            mode = (mode == .voice) ? .qwerty : .voice
            activePicker = nil
        }
        notifyPreferredHeight()
    }

    func togglePicker(_ picker: KeyboardInlinePicker) {
        VoxFlowHaptics.light()
        withAnimation(VoxFlowTheme.springAnimation) {
            activePicker = (activePicker == picker) ? nil : picker
        }
        notifyPreferredHeight()
    }

    func selectStyle(_ style: WritingStylePreset) {
        VoxFlowHaptics.light()
        selectedStyle = style
        var updated = store.settings
        updated.defaultStyle = style
        store.saveSettings(updated)
        withAnimation(VoxFlowTheme.springAnimation) {
            activePicker = nil
        }
        notifyPreferredHeight()
        showToast("Style: \(style.displayName)")
    }

    func cycleStyle() {
        let all = WritingStylePreset.allCases
        guard let index = all.firstIndex(of: selectedStyle) else { return }
        let next = all[(index + 1) % all.count]
        selectStyle(next)
    }

    func selectLanguage(_ language: LanguageOption) {
        VoxFlowHaptics.light()
        selectedLanguageCode = language.id
        var updated = store.settings
        updated.languageCode = language.id
        store.saveSettings(updated)
        withAnimation(VoxFlowTheme.springAnimation) {
            activePicker = nil
        }
        notifyPreferredHeight()
        showToast("Language: \(language.name)")
    }

    func toggleWhisperBoost() {
        VoxFlowHaptics.light()
        var updated = store.settings
        updated.whisperBoostEnabled.toggle()
        store.saveSettings(updated)
        showToast(updated.whisperBoostEnabled ? "Whisper Boost on" : "Whisper Boost off")
    }

    func stopNotetakerConflict() {
        VoxFlowHaptics.light()
        store.setNotetakerRecording(false)
        isNotetakerConflict = false
        notifyPreferredHeight()
        showToast("Notetaker stopped — ready to dictate")
    }

    // MARK: - Dictation Lifecycle

    func handlePrimaryMicAction() {
        if isProcessing {
            return
        }
        if isRecording {
            Task {
                await stopAndInsertDictation()
            }
        } else {
            startDictation()
        }
    }

    func startDictation() {
        store.reloadAll()
        hasMicrophonePermission = SpeechTranscriptionService.microphonePermissionGranted()
        hasSpeechPermission = SpeechTranscriptionService.speechPermissionGranted()
        isNotetakerConflict = store.isNotetakerRecording

        guard hasFullAccess else {
            lastErrorMessage = "Full Access is required to use the microphone in VoxFlow Keyboard."
            triggerNotificationHaptic(.warning)
            notifyPreferredHeight()
            return
        }

        guard hasMicrophonePermission && hasSpeechPermission else {
            if !hasMicrophonePermission && !hasSpeechPermission {
                lastErrorMessage = "Microphone and Speech Recognition permissions are required. Enable both in the VoxFlow app."
            } else if !hasMicrophonePermission {
                lastErrorMessage = "Microphone permission is required. Enable it in the VoxFlow app."
            } else {
                lastErrorMessage = "Speech Recognition permission is required. Enable it in the VoxFlow app."
            }
            triggerNotificationHaptic(.warning)
            notifyPreferredHeight()
            return
        }

        guard !isNotetakerConflict else {
            lastErrorMessage = "Notetaker is currently recording. Stop it before dictating."
            triggerNotificationHaptic(.warning)
            notifyPreferredHeight()
            return
        }

        lastErrorMessage = nil
        showAudioSessionFallback = false
        activePicker = nil
        notifyPreferredHeight()

        let contextualWords = store.dictionary.map(\.term) + store.dictionary.flatMap(\.spokenAliases)
        let preferOfflineOnly = store.settings.engineMode == .appleOnDevice

        do {
            onSetIdleTimerDisabled?(true)
            try transcriptionService.startRecording(
                languageCode: selectedLanguageCode,
                whisperBoost: store.settings.whisperBoostEnabled,
                saveAudioFile: !store.settings.zeroDataRetention,
                maxDurationSeconds: maxDurationSeconds,
                contextualWords: contextualWords,
                preferOfflineOnly: preferOfflineOnly
            ) { [weak self] in
                Task { @MainActor [weak self] in
                    await self?.stopAndInsertDictation()
                }
            }
            triggerImpactHaptic(.medium)
        } catch {
            onSetIdleTimerDisabled?(false)
            showAudioSessionFallback = true
            handleDictationFailure(
                message: error.localizedDescription,
                rawText: "",
                duration: 0,
                audioFileName: nil
            )
            notifyPreferredHeight()
        }
    }

    func stopAndInsertDictation() async {
        guard isRecording else { return }

        triggerImpactHaptic(.light)
        let result = await transcriptionService.stopRecording()
        onSetIdleTimerDisabled?(false)

        let raw = result.transcript.trimmingCharacters(in: .whitespacesAndNewlines)

        if raw.isEmpty {
            if let serviceError = transcriptionService.errorMessage, !serviceError.isEmpty {
                handleDictationFailure(
                    message: serviceError,
                    rawText: "",
                    duration: result.duration,
                    audioFileName: result.audioFileName
                )
            } else {
                showToast("No speech detected")
            }
            return
        }

        let localRefined = LocalTextRefiner.refine(
            rawText: raw,
            style: selectedStyle,
            dictionary: store.dictionary,
            snippets: store.snippets,
            removeFillers: store.settings.removeFillersEnabled,
            smartFormatting: store.settings.smartFormattingEnabled,
            languageCode: selectedLanguageCode
        )

        if let matchedID = localRefined.matchedSnippetID {
            store.incrementSnippetUsage(id: matchedID)
        }

        let finalText = await OptionalLLMRefiner.refineIfEnabled(
            text: localRefined.cleanedText,
            style: selectedStyle,
            settings: store.settings
        ).trimmingCharacters(in: .whitespacesAndNewlines)

        guard !finalText.isEmpty else {
            showToast("No speech detected")
            return
        }

        let payload = formattedInsertionPayload(for: finalText)
        onInsertText?(payload)
        lastInsertedText = payload
        lastErrorMessage = nil
        showAudioSessionFallback = false

        if !store.settings.zeroDataRetention {
            let wordCount = finalText.split { $0.isWhitespace || $0.isNewline }.count
            let item = DictationItem(
                id: UUID(),
                rawText: raw,
                cleanedText: finalText,
                style: selectedStyle,
                languageCode: selectedLanguageCode,
                durationSeconds: result.duration,
                wordCount: wordCount,
                createdAt: Date(),
                status: .completed,
                errorMessage: nil,
                audioFileName: result.audioFileName
            )
            lastKnownHistoryID = item.id
            store.recordDictation(item)
        }

        triggerNotificationHaptic(.success)
        showToast("Inserted")
    }

    func cancelDictation() {
        guard isRecording else { return }
        VoxFlowHaptics.light()
        transcriptionService.cancelRecording()
        onSetIdleTimerDisabled?(false)
        showToast("Dictation cancelled")
    }

    func retryLastDictation() {
        lastErrorMessage = nil
        showAudioSessionFallback = false
        startDictation()
    }

    func dismissError() {
        VoxFlowHaptics.light()
        lastErrorMessage = nil
        showAudioSessionFallback = false
        notifyPreferredHeight()
    }

    // MARK: - Editing, Undo & Snippets

    func undoLastDictation() {
        guard let inserted = lastInsertedText, !inserted.isEmpty else { return }
        VoxFlowHaptics.light()
        onDeleteBackwardCount?(inserted.count)
        lastInsertedText = nil
        showToast("Undid last dictation")
    }

    func insertSnippet(_ snippet: VoiceSnippet) {
        VoxFlowHaptics.light()
        let payload = formattedInsertionPayload(for: snippet.expansionText)
        onInsertText?(payload)
        lastInsertedText = payload
        store.incrementSnippetUsage(id: snippet.id)
        showToast("Inserted \"\(snippet.triggerPhrase)\"")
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

    func openFallbackRecorder() {
        VoxFlowHaptics.light()
        lastKnownHistoryID = store.history.first?.id
        if let url = URL(string: "voxflow://record") {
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

    private func handleDictationFailure(
        message: String,
        rawText: String,
        duration: Double,
        audioFileName: String?
    ) {
        lastErrorMessage = message

        if !store.settings.zeroDataRetention {
            let failedItem = DictationItem(
                id: UUID(),
                rawText: rawText,
                cleanedText: "",
                style: selectedStyle,
                languageCode: selectedLanguageCode,
                durationSeconds: duration,
                wordCount: 0,
                createdAt: Date(),
                status: .failed,
                errorMessage: message,
                audioFileName: audioFileName
            )
            lastKnownHistoryID = failedItem.id
            store.recordDictation(failedItem)
        }

        triggerNotificationHaptic(.error)
    }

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
        withAnimation(VoxFlowTheme.springAnimation) {
            statusToast = message
        }
        toastDismissTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                withAnimation(VoxFlowTheme.springAnimation) {
                    if self?.statusToast == message {
                        self?.statusToast = nil
                    }
                }
            }
        }
    }

    private func triggerImpactHaptic(_ style: UIImpactFeedbackGenerator.FeedbackStyle) {
        let generator = UIImpactFeedbackGenerator(style: style)
        generator.prepare()
        generator.impactOccurred()
    }

    private func triggerNotificationHaptic(_ type: UINotificationFeedbackGenerator.FeedbackType) {
        let generator = UINotificationFeedbackGenerator()
        generator.prepare()
        generator.notificationOccurred(type)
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
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if viewModel.isRecording {
            viewModel.cancelDictation()
        }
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
        UIView.animate(withDuration: 0.22, delay: 0, options: [.curveEaseOut]) {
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
