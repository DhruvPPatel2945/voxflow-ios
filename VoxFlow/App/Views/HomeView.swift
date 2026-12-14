import SwiftUI
import UIKit

struct HomeView: View {
    @EnvironmentObject private var store: AppGroupStore
    @EnvironmentObject private var daemon: BackgroundDictationDaemon
    @EnvironmentObject private var navState: AppNavigationState
    @Environment(\.scenePhase) private var scenePhase

    @StateObject private var speechService = SpeechTranscriptionService()
    @State private var selectedStyle: WritingStylePreset = .natural
    @State private var selectedLanguageCode: String = "en-US"
    @State private var micGranted: Bool = false
    @State private var speechGranted: Bool = false
    @State private var isRequestingPermissions: Bool = false
    @State private var isWarmingDaemon: Bool = false
    @State private var lastRawOutput: String = ""
    @State private var lastCleanedOutput: String = ""
    @State private var showRawDiff: Bool = false
    @State private var expandedHistoryRawIDs: Set<UUID> = []
    @State private var searchText: String = ""
    @State private var toastMessage: String?

    private var contextualWords: [String] {
        store.dictionary.map(\.term) + store.dictionary.flatMap(\.spokenAliases)
    }

    private var currentLanguageOption: LanguageOption {
        LanguageOption.option(for: selectedLanguageCode)
    }

    private var filteredHistory: [DictationItem] {
        guard !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return store.history
        }
        let q = searchText.lowercased()
        return store.history.filter { item in
            let lang = LanguageOption.option(for: item.languageCode)
            return item.cleanedText.lowercased().contains(q)
                || item.rawText.lowercased().contains(q)
                || item.style.displayName.lowercased().contains(q)
                || lang.shortLabel.lowercased().contains(q)
                || lang.name.lowercased().contains(q)
        }
    }

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottom) {
                Color.canvasBackground
                    .ignoresSafeArea()

                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        if !micGranted || !speechGranted {
                            inlinePermissionPrompt
                        }

                        if !DictationIPCBridge.shared.isAppGroupMounted {
                            appGroupDiagnosticBanner
                        }

                        dictationStudioCard

                        historySection
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 28)
                }

                if let toastMessage {
                    Text(toastMessage)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Color.canvasBackground)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(Capsule().fill(Color.inkPrimary))
                        .padding(.bottom, 16)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .navigationTitle("VoxFlow")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    flowStatusPill
                }
            }
            .searchable(text: $searchText, prompt: "Search history")
            .onAppear {
                selectedStyle = store.settings.defaultStyle
                selectedLanguageCode = store.settings.languageCode
                refreshPermissionStatus()
            }
            .onChange(of: scenePhase) { _, newPhase in
                if newPhase == .active {
                    refreshPermissionStatus()
                }
            }
            .onChange(of: store.settings.defaultStyle) { _, newValue in
                selectedStyle = newValue
            }
            .onChange(of: store.settings.languageCode) { _, newValue in
                selectedLanguageCode = newValue
            }
            .sheet(isPresented: $navState.showQuickDictationSheet) {
                QuickDictationSheet(
                    initialStyle: store.settings.defaultStyle,
                    initialLanguageCode: store.settings.languageCode
                )
            }
        }
    }

    // MARK: - Header Flow Status Pill

    private var flowStatusPill: some View {
        Button {
            toggleFlowDaemon()
        } label: {
            HStack(spacing: 6) {
                if isWarmingDaemon {
                    ProgressView()
                        .controlSize(.mini)
                        .tint(Color.inkPrimary)
                } else {
                    Circle()
                        .fill(daemon.isSessionWarm ? Color.successSage : Color.inkSecondary.opacity(0.45))
                        .frame(width: 7, height: 7)
                }

                Text(daemon.isSessionWarm ? "Flow Active" : "Start Flow")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(daemon.isSessionWarm ? Color.inkPrimary : Color.canvasBackground)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(
                Capsule(style: .continuous)
                    .fill(daemon.isSessionWarm ? Color.surfaceCard : Color.inkPrimary)
            )
            .overlay(
                Capsule(style: .continuous)
                    .strokeBorder(Color.inkSecondary.opacity(daemon.isSessionWarm ? 0.16 : 0.0), lineWidth: 0.75)
            )
        }
        .buttonStyle(.plain)
        .disabled(isWarmingDaemon)
        .accessibilityLabel(daemon.isSessionWarm ? "Flow Keyboard Active, tap to pause" : "Start Flow Keyboard session")
    }

    // MARK: - Minimal Inline Permission Prompt

    private var inlinePermissionPrompt: some View {
        HStack(spacing: 12) {
            Image(systemName: "mic.slash")
                .font(.body.weight(.medium))
                .foregroundStyle(Color.inkPrimary)

            VStack(alignment: .leading, spacing: 2) {
                Text("Microphone & Speech Required")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.inkPrimary)
                Text("Allow voice access to dictate in VoxFlow and the keyboard.")
                    .font(.caption)
                    .foregroundStyle(Color.inkSecondary)
            }

            Spacer(minLength: 8)

            Button {
                requestPermissionsInline()
            } label: {
                Text(isRequestingPermissions ? "…" : "Allow")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.canvasBackground)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(Capsule().fill(Color.inkPrimary))
            }
            .buttonStyle(.plain)
            .disabled(isRequestingPermissions)
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.surfaceCard)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color.inkSecondary.opacity(0.14), lineWidth: 0.75)
        )
    }

    // MARK: - App Group Signing Diagnostic Banner

    private var appGroupDiagnosticBanner: some View {
        Button {
            VoxFlowHaptics.light()
            navState.selectedTab = .settings
        } label: {
            HStack(spacing: 10) {
                Circle()
                    .fill(Color(hex: 0xFF9F0A))
                    .frame(width: 7, height: 7)

                Text("Shared App Group not linked — check Diagnostics in Settings")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Color.inkPrimary)
                    .lineLimit(1)

                Spacer(minLength: 4)

                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Color.inkSecondary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.surfaceCard)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Color.inkSecondary.opacity(0.14), lineWidth: 0.75)
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Shared App Group not linked. Open Settings diagnostics.")
    }

    // MARK: - Minimalist Inline Dictation Card

    private var dictationStudioCard: some View {
        VStack(spacing: 18) {
            // Top Controls: Quick Language Bar + Style & More Languages Menus
            VStack(spacing: 12) {
                QuickLanguagePillBar(
                    selectedLanguageCode: selectedLanguageCode,
                    compact: false
                ) { option in
                    selectLanguage(option)
                }

                HStack(spacing: 8) {
                    Menu {
                        ForEach(WritingStylePreset.allCases) { preset in
                            Button {
                                selectedStyle = preset
                                VoxFlowHaptics.light()
                            } label: {
                                Label(preset.displayName, systemImage: preset.iconName)
                            }
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: selectedStyle.iconName)
                                .font(.caption.weight(.medium))
                            Text(selectedStyle.displayName)
                                .font(.caption.weight(.medium))
                            Image(systemName: "chevron.up.chevron.down")
                                .font(.system(size: 9, weight: .medium))
                                .foregroundStyle(Color.inkSecondary)
                        }
                        .foregroundStyle(Color.inkPrimary)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(Color.surfaceElevated))
                    }

                    Menu {
                        ForEach(LanguageOption.supportedLanguages) { lang in
                            Button(lang.name) {
                                selectLanguage(lang)
                            }
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "globe")
                                .font(.caption.weight(.medium))
                            Text(currentLanguageOption.name)
                                .font(.caption.weight(.medium))
                                .lineLimit(1)
                            Image(systemName: "chevron.up.chevron.down")
                                .font(.system(size: 9, weight: .medium))
                                .foregroundStyle(Color.inkSecondary)
                        }
                        .foregroundStyle(Color.inkPrimary)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(Color.surfaceElevated))
                    }

                    Spacer(minLength: 0)

                    if speechService.isRecording {
                        HStack(spacing: 5) {
                            Circle()
                                .fill(Color.recordingCoral)
                                .frame(width: 6, height: 6)
                            Text(formatDuration(speechService.elapsedSeconds))
                                .font(.caption.weight(.medium).monospacedDigit())
                                .foregroundStyle(Color.recordingCoral)
                        }
                    }
                }
            }

            // Spacious Live Transcript / Polished Output Area
            VStack(alignment: .leading, spacing: 10) {
                if speechService.isRecording {
                    Text(
                        speechService.liveTranscript.isEmpty
                            ? "Listening in \(currentLanguageOption.shortLabel)…"
                            : speechService.liveTranscript
                    )
                    .font(.body)
                    .lineSpacing(3)
                    .foregroundStyle(speechService.liveTranscript.isEmpty ? Color.inkSecondary : Color.inkPrimary)
                    .frame(maxWidth: .infinity, minHeight: 72, alignment: .topLeading)
                } else if speechService.isProcessing {
                    HStack(spacing: 8) {
                        ProgressView()
                            .controlSize(.small)
                            .tint(Color.inkPrimary)
                        Text("Polishing speech…")
                            .font(.subheadline)
                            .foregroundStyle(Color.inkSecondary)
                    }
                    .frame(maxWidth: .infinity, minHeight: 72, alignment: .center)
                } else if !lastCleanedOutput.isEmpty {
                    Text(lastCleanedOutput)
                        .font(.body)
                        .lineSpacing(3)
                        .foregroundStyle(Color.inkPrimary)
                        .frame(maxWidth: .infinity, minHeight: 56, alignment: .topLeading)

                    if showRawDiff && !lastRawOutput.isEmpty && lastRawOutput != lastCleanedOutput {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Raw")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(Color.inkSecondary)
                            Text(lastRawOutput)
                                .font(.caption)
                                .foregroundStyle(Color.inkSecondary)
                        }
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(Color.surfaceElevated)
                        )
                    }
                } else {
                    Text("Tap the microphone to dictate in \(currentLanguageOption.name).")
                        .font(.subheadline)
                        .foregroundStyle(Color.inkSecondary)
                        .frame(maxWidth: .infinity, minHeight: 72, alignment: .center)
                        .multilineTextAlignment(.center)
                }
            }
            .padding(.horizontal, 4)

            if speechService.isRecording {
                LiveWaveformView(
                    samples: speechService.waveformSamples,
                    isRecording: speechService.isRecording,
                    barCount: 24,
                    maxHeight: 28
                )
                .frame(height: 28)
            }

            if let error = speechService.errorMessage, !error.isEmpty {
                HStack(spacing: 8) {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(Color.recordingCoral)
                    Spacer()
                    if !micGranted || !speechGranted {
                        Button("Settings") {
                            openIOSSettings()
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.inkPrimary)
                    }
                }
            }

            // Centered Monochrome Orb Button
            VoiceStudioOrbButton(
                isRecording: speechService.isRecording,
                isProcessing: speechService.isProcessing,
                audioLevel: speechService.audioLevel,
                size: 72
            ) {
                toggleStudioRecording()
            }

            // Quiet Actions after dictating
            if !lastCleanedOutput.isEmpty && !speechService.isRecording && !speechService.isProcessing {
                Divider()
                    .overlay(Color.inkSecondary.opacity(0.12))

                HStack(spacing: 16) {
                    Button {
                        UIPasteboard.general.string = lastCleanedOutput
                        showToast("Copied")
                    } label: {
                        Label("Copy", systemImage: "doc.on.doc")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(Color.inkPrimary)
                    }
                    .buttonStyle(.plain)

                    Button {
                        saveCleanedAsNote()
                    } label: {
                        Label("Save Note", systemImage: "note.text.badge.plus")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(Color.inkPrimary)
                    }
                    .buttonStyle(.plain)

                    Spacer()

                    if !lastRawOutput.isEmpty && lastRawOutput != lastCleanedOutput {
                        Button {
                            withAnimation(VoxFlowTheme.quickSpring) {
                                showRawDiff.toggle()
                            }
                        } label: {
                            Text(showRawDiff ? "Hide Raw" : "Show Raw")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(Color.inkSecondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(18)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Color.surfaceCard)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(
                    speechService.isRecording
                        ? Color.recordingCoral.opacity(0.35)
                        : Color.inkSecondary.opacity(0.12),
                    lineWidth: 0.75
                )
        )
    }

    // MARK: - Clean Scannable History Section

    private var historySection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("History")
                    .font(.headline)
                    .foregroundStyle(Color.inkPrimary)
                Spacer()
                if !filteredHistory.isEmpty {
                    Text("\(filteredHistory.count)")
                        .font(.caption.weight(.medium).monospacedDigit())
                        .foregroundStyle(Color.inkSecondary)
                }
            }
            .padding(.horizontal, 4)

            if filteredHistory.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "waveform")
                        .font(.title3.weight(.medium))
                        .foregroundStyle(Color.inkSecondary)
                    Text(store.history.isEmpty ? "No dictations yet" : "No matches")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Color.inkPrimary)
                    Text("Your recent dictations from VoxFlow and the keyboard will appear here.")
                        .font(.caption)
                        .foregroundStyle(Color.inkSecondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 32)
                .padding(.horizontal, 20)
                .background(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(Color.surfaceCard)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(Color.inkSecondary.opacity(0.10), lineWidth: 0.75)
                )
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(filteredHistory.enumerated()), id: \.element.id) { index, item in
                        historyRow(item)
                        if index < filteredHistory.count - 1 {
                            Divider()
                                .overlay(Color.inkSecondary.opacity(0.12))
                                .padding(.leading, 16)
                        }
                    }
                }
                .background(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(Color.surfaceCard)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(Color.inkSecondary.opacity(0.10), lineWidth: 0.75)
                )
            }
        }
    }

    private func historyRow(_ item: DictationItem) -> some View {
        let lang = LanguageOption.option(for: item.languageCode)
        let hasDistinctRaw = !item.rawText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && item.rawText.trimmingCharacters(in: .whitespacesAndNewlines) != item.cleanedText.trimmingCharacters(in: .whitespacesAndNewlines)
        let isRawExpanded = expandedHistoryRawIDs.contains(item.id)

        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 12) {
                Text(item.cleanedText.isEmpty ? (item.errorMessage ?? "No speech detected") : item.cleanedText)
                    .font(.body)
                    .lineSpacing(2)
                    .foregroundStyle(item.status == .failed ? Color.recordingCoral : Color.inkPrimary)
                    .frame(maxWidth: .infinity, alignment: .leading)

                if item.status == .failed {
                    Button {
                        retryDictation(item)
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(Color.inkPrimary)
                            .padding(6)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Retry dictation")
                } else {
                    Button {
                        UIPasteboard.general.string = item.cleanedText
                        showToast("Copied")
                    } label: {
                        Image(systemName: "doc.on.doc")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(Color.inkSecondary)
                            .padding(6)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Copy dictation")
                }
            }

            if hasDistinctRaw && isRawExpanded {
                Text(item.rawText)
                    .font(.caption)
                    .foregroundStyle(Color.inkSecondary)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Color.surfaceElevated)
                    )
            }

            HStack(spacing: 6) {
                Text("\(lang.shortLabel) · \(item.wordCount) words · \(relativeTimeString(for: item.createdAt))")
                    .font(.caption)
                    .foregroundStyle(Color.inkSecondary)

                Spacer()

                if hasDistinctRaw {
                    Button {
                        withAnimation(VoxFlowTheme.quickSpring) {
                            if isRawExpanded {
                                expandedHistoryRawIDs.remove(item.id)
                            } else {
                                expandedHistoryRawIDs.insert(item.id)
                            }
                        }
                    } label: {
                        Text(isRawExpanded ? "Hide Raw" : "Raw")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(Color.inkSecondary)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .contentShape(Rectangle())
        .contextMenu {
            Button {
                UIPasteboard.general.string = item.cleanedText
                showToast("Copied")
            } label: {
                Label("Copy Text", systemImage: "doc.on.doc")
            }
            if hasDistinctRaw {
                Button {
                    UIPasteboard.general.string = item.rawText
                    showToast("Copied raw speech")
                } label: {
                    Label("Copy Raw Speech", systemImage: "quote.opening")
                }
            }
            if item.status == .failed {
                Button {
                    retryDictation(item)
                } label: {
                    Label("Retry", systemImage: "arrow.clockwise")
                }
            }
            Button(role: .destructive) {
                withAnimation(VoxFlowTheme.quickSpring) {
                    store.deleteDictation(id: item.id)
                }
            } label: {
                Label("Delete", systemImage: "trash")
            }
        }
    }

    // MARK: - Actions

    private func toggleFlowDaemon() {
        VoxFlowHaptics.light()
        if daemon.isSessionWarm {
            daemon.stopSession()
            showToast("Flow paused")
        } else {
            Task {
                isWarmingDaemon = true
                let ok = await daemon.warmUpSession()
                isWarmingDaemon = false
                refreshPermissionStatus()
                if ok {
                    VoxFlowHaptics.success()
                    showToast("Flow Keyboard Active")
                } else {
                    VoxFlowHaptics.warning()
                    showToast("Enable Mic & Speech to start Flow")
                }
            }
        }
    }

    private func selectLanguage(_ option: LanguageOption) {
        selectedLanguageCode = option.id
        var updated = store.settings
        updated.languageCode = option.id
        store.saveSettings(updated)
        VoxFlowHaptics.light()
    }

    private func refreshPermissionStatus() {
        micGranted = SpeechTranscriptionService.microphonePermissionGranted()
        speechGranted = SpeechTranscriptionService.speechPermissionGranted()
    }

    private func requestPermissionsInline() {
        Task {
            isRequestingPermissions = true
            let granted = await speechService.requestPermissions()
            refreshPermissionStatus()
            isRequestingPermissions = false
            if granted {
                speechService.errorMessage = nil
                VoxFlowHaptics.success()
                showToast("Voice access ready")
            } else {
                VoxFlowHaptics.warning()
                openIOSSettings()
            }
        }
    }

    private func openIOSSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) {
            UIApplication.shared.open(url)
        }
    }

    private func toggleStudioRecording() {
        if speechService.isRecording {
            Task {
                let result = await speechService.stopRecording()
                await processCompletedDictation(
                    rawTranscript: result.transcript,
                    duration: result.duration,
                    audioFileName: result.audioFileName
                )
            }
        } else {
            Task {
                let granted = await speechService.requestPermissions()
                refreshPermissionStatus()
                guard granted else {
                    speechService.errorMessage = "Allow Microphone & Speech access to dictate."
                    return
                }
                do {
                    try speechService.startRecording(
                        languageCode: selectedLanguageCode,
                        whisperBoost: store.settings.whisperBoostEnabled,
                        saveAudioFile: !store.settings.zeroDataRetention,
                        maxDurationSeconds: 180,
                        contextualWords: contextualWords,
                        preferOfflineOnly: store.settings.engineMode == .appleOnDevice,
                        onAutoStop: nil
                    )
                } catch {
                    speechService.errorMessage = error.localizedDescription
                }
            }
        }
    }

    private func processCompletedDictation(rawTranscript: String, duration: Double, audioFileName: String?) async {
        let trimmed = rawTranscript.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            let failedItem = DictationItem(
                rawText: "",
                cleanedText: "",
                style: selectedStyle,
                languageCode: selectedLanguageCode,
                durationSeconds: duration,
                wordCount: 0,
                status: .failed,
                errorMessage: "No speech detected. Tap Retry to try again.",
                audioFileName: audioFileName
            )
            store.recordDictation(failedItem)
            return
        }

        let refined = LocalTextRefiner.refine(
            rawText: trimmed,
            style: selectedStyle,
            dictionary: store.dictionary,
            snippets: store.snippets,
            removeFillers: store.settings.removeFillersEnabled,
            smartFormatting: store.settings.smartFormattingEnabled,
            languageCode: selectedLanguageCode
        )

        let finalCleaned = await OptionalLLMRefiner.refineIfEnabled(
            text: refined.cleanedText,
            style: selectedStyle,
            settings: store.settings
        )

        lastRawOutput = trimmed
        lastCleanedOutput = finalCleaned

        if let snippetID = refined.matchedSnippetID {
            store.incrementSnippetUsage(id: snippetID)
        }

        let item = DictationItem(
            rawText: trimmed,
            cleanedText: finalCleaned,
            style: selectedStyle,
            languageCode: selectedLanguageCode,
            durationSeconds: duration,
            status: .completed,
            errorMessage: nil,
            audioFileName: audioFileName
        )
        store.recordDictation(item)
        VoxFlowHaptics.success()
    }

    private func retryDictation(_ item: DictationItem) {
        let trimmedRaw = item.rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedRaw.isEmpty {
            store.deleteDictation(id: item.id)
            navState.showQuickDictationSheet = true
            return
        }
        Task {
            let refined = LocalTextRefiner.refine(
                rawText: trimmedRaw,
                style: item.style,
                dictionary: store.dictionary,
                snippets: store.snippets,
                removeFillers: store.settings.removeFillersEnabled,
                smartFormatting: store.settings.smartFormattingEnabled,
                languageCode: item.languageCode
            )
            let finalCleaned = await OptionalLLMRefiner.refineIfEnabled(
                text: refined.cleanedText,
                style: item.style,
                settings: store.settings
            )
            store.deleteDictation(id: item.id)
            let recovered = DictationItem(
                rawText: trimmedRaw,
                cleanedText: finalCleaned,
                style: item.style,
                languageCode: item.languageCode,
                durationSeconds: item.durationSeconds,
                status: .completed,
                errorMessage: nil,
                audioFileName: item.audioFileName
            )
            store.recordDictation(recovered)
            showToast("Dictation recovered")
        }
    }

    private func saveCleanedAsNote() {
        let cleaned = lastCleanedOutput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return }
        let firstSentence = cleaned
            .components(separatedBy: CharacterSet(charactersIn: ".!?\n"))
            .first?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? "Voice Note"
        let title = firstSentence.count > 48
            ? String(firstSentence.prefix(45)) + "..."
            : (firstSentence.isEmpty ? "Voice Note" : firstSentence)

        let now = Date()
        let note = VoiceNote(
            id: UUID(),
            title: title,
            body: cleaned,
            tags: [selectedStyle.displayName, currentLanguageOption.shortLabel],
            isPinned: false,
            durationSeconds: speechService.elapsedSeconds,
            createdAt: now,
            updatedAt: now
        )
        store.saveNote(note)
        showToast("Saved to Notes")
    }

    private func formatDuration(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.rounded()))
        let mins = total / 60
        let secs = total % 60
        return mins > 0 ? "\(mins)m \(secs)s" : "\(secs)s"
    }

    private func relativeTimeString(for date: Date) -> String {
        let elapsed = max(0, Int(Date().timeIntervalSince(date)))
        if elapsed < 60 { return "Just now" }
        if elapsed < 3600 { return "\(elapsed / 60)m ago" }
        if elapsed < 86400 { return "\(elapsed / 3600)h ago" }
        return "\(elapsed / 86400)d ago"
    }

    private func showToast(_ message: String) {
        VoxFlowHaptics.light()
        withAnimation(VoxFlowTheme.springAnimation) {
            toastMessage = message
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
            withAnimation {
                if toastMessage == message {
                    toastMessage = nil
                }
            }
        }
    }
}

// MARK: - Quick Dictation Sheet (voxflow://record)

struct QuickDictationSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: AppGroupStore

    let initialStyle: WritingStylePreset
    let initialLanguageCode: String

    @StateObject private var speechService = SpeechTranscriptionService()
    @State private var selectedStyle: WritingStylePreset = .natural
    @State private var selectedLanguageCode: String = "en-US"
    @State private var cleanedResult: String = ""
    @State private var didCopy: Bool = false

    private var contextualWords: [String] {
        store.dictionary.map(\.term) + store.dictionary.flatMap(\.spokenAliases)
    }

    private var currentLanguageOption: LanguageOption {
        LanguageOption.option(for: selectedLanguageCode)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 18) {
                HStack {
                    Label(selectedStyle.displayName, systemImage: selectedStyle.iconName)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Color.inkPrimary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(Color.surfaceElevated))

                    Spacer()

                    if speechService.isRecording {
                        HStack(spacing: 5) {
                            Circle()
                                .fill(Color.recordingCoral)
                                .frame(width: 6, height: 6)
                            Text(String(format: "%.0fs", speechService.elapsedSeconds))
                                .font(.caption.weight(.semibold).monospacedDigit())
                                .foregroundStyle(Color.recordingCoral)
                        }
                    }
                }

                QuickLanguagePillBar(
                    selectedLanguageCode: selectedLanguageCode,
                    compact: true
                ) { option in
                    selectedLanguageCode = option.id
                    var updated = store.settings
                    updated.languageCode = option.id
                    store.saveSettings(updated)
                    VoxFlowHaptics.light()
                    if speechService.isRecording {
                        speechService.cancelRecording()
                        startAutomatically()
                    }
                }

                LiveWaveformView(
                    samples: speechService.waveformSamples,
                    isRecording: speechService.isRecording,
                    barCount: 24,
                    maxHeight: 36
                )
                .frame(height: 36)
                .padding(.horizontal, 8)

                ScrollView {
                    Text(
                        cleanedResult.isEmpty
                            ? (speechService.liveTranscript.isEmpty ? "Speak naturally in \(currentLanguageOption.shortLabel)…" : speechService.liveTranscript)
                            : cleanedResult
                    )
                    .font(.body)
                    .lineSpacing(3)
                    .foregroundStyle(Color.inkPrimary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
                }
                .frame(maxHeight: 180)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Color.surfaceCard)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(Color.inkSecondary.opacity(0.12), lineWidth: 0.75)
                )

                if let error = speechService.errorMessage, !error.isEmpty {
                    HStack(spacing: 8) {
                        Text(error)
                            .font(.caption)
                            .foregroundStyle(Color.recordingCoral)
                        Spacer()
                        Button("Settings") {
                            if let url = URL(string: UIApplication.openSettingsURLString) {
                                UIApplication.shared.open(url)
                            }
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.inkPrimary)
                    }
                }

                if !cleanedResult.isEmpty {
                    VStack(spacing: 6) {
                        Button {
                            UIPasteboard.general.string = cleanedResult
                            didCopy = true
                            VoxFlowHaptics.success()
                        } label: {
                            Label(
                                didCopy ? "Copied to Clipboard" : "Copy Text",
                                systemImage: didCopy ? "checkmark" : "doc.on.doc"
                            )
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 13)
                            .background(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .fill(Color.inkPrimary)
                            )
                            .foregroundStyle(Color.canvasBackground)
                        }
                        .buttonStyle(.plain)

                        Text("Ready to paste in any app.")
                            .font(.caption2)
                            .foregroundStyle(Color.inkSecondary)
                    }
                }

                VoiceStudioOrbButton(
                    isRecording: speechService.isRecording,
                    isProcessing: speechService.isProcessing,
                    audioLevel: speechService.audioLevel,
                    size: 76
                ) {
                    toggleRecording()
                }
                .padding(.top, 4)
            }
            .padding(20)
            .background(Color.canvasBackground.ignoresSafeArea())
            .navigationTitle("Dictate")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") {
                        speechService.cancelRecording()
                        dismiss()
                    }
                    .foregroundStyle(Color.inkPrimary)
                }
            }
            .onAppear {
                selectedStyle = initialStyle
                selectedLanguageCode = initialLanguageCode
                startAutomatically()
            }
            .onDisappear {
                if speechService.isRecording {
                    speechService.cancelRecording()
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func startAutomatically() {
        Task {
            let granted = await speechService.requestPermissions()
            guard granted else {
                speechService.errorMessage = "Enable Microphone & Speech Recognition to dictate."
                return
            }
            do {
                try speechService.startRecording(
                    languageCode: selectedLanguageCode,
                    whisperBoost: store.settings.whisperBoostEnabled,
                    saveAudioFile: !store.settings.zeroDataRetention,
                    maxDurationSeconds: 180,
                    contextualWords: contextualWords,
                    preferOfflineOnly: store.settings.engineMode == .appleOnDevice,
                    onAutoStop: nil
                )
            } catch {
                speechService.errorMessage = error.localizedDescription
            }
        }
    }

    private func toggleRecording() {
        if speechService.isRecording {
            Task {
                let result = await speechService.stopRecording()
                let trimmed = result.transcript.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else {
                    speechService.errorMessage = "No speech detected. Tap the microphone to try again."
                    return
                }
                let refined = LocalTextRefiner.refine(
                    rawText: trimmed,
                    style: selectedStyle,
                    dictionary: store.dictionary,
                    snippets: store.snippets,
                    removeFillers: store.settings.removeFillersEnabled,
                    smartFormatting: store.settings.smartFormattingEnabled,
                    languageCode: selectedLanguageCode
                )
                let finalCleaned = await OptionalLLMRefiner.refineIfEnabled(
                    text: refined.cleanedText,
                    style: selectedStyle,
                    settings: store.settings
                )
                cleanedResult = finalCleaned
                UIPasteboard.general.string = finalCleaned
                didCopy = true

                if let snippetID = refined.matchedSnippetID {
                    AppGroupStore.shared.incrementSnippetUsage(id: snippetID)
                }

                let item = DictationItem(
                    rawText: trimmed,
                    cleanedText: finalCleaned,
                    style: selectedStyle,
                    languageCode: selectedLanguageCode,
                    durationSeconds: result.duration,
                    status: .completed,
                    errorMessage: nil,
                    audioFileName: result.audioFileName
                )
                AppGroupStore.shared.recordDictation(item)
                VoxFlowHaptics.success()
            }
        } else {
            cleanedResult = ""
            didCopy = false
            speechService.errorMessage = nil
            startAutomatically()
        }
    }
}
