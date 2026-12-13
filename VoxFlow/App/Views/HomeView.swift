import SwiftUI
import UIKit

struct HomeView: View {
    @EnvironmentObject private var store: AppGroupStore
    @EnvironmentObject private var navState: AppNavigationState

    @StateObject private var speechService = SpeechTranscriptionService()
    @State private var selectedStyle: WritingStylePreset = .natural
    @State private var selectedLanguageCode: String = "en-US"
    @State private var lastRawOutput: String = ""
    @State private var lastCleanedOutput: String = ""
    @State private var showRawDiff: Bool = true
    @State private var searchText: String = ""
    @State private var dismissSetupBanner: Bool = false
    @State private var toastMessage: String?

    private var filteredHistory: [DictationItem] {
        guard !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return store.history
        }
        let q = searchText.lowercased()
        return store.history.filter { item in
            item.cleanedText.lowercased().contains(q)
                || item.rawText.lowercased().contains(q)
                || item.style.displayName.lowercased().contains(q)
        }
    }

    private var isVoxFlowKeyboardEnabled: Bool {
        UITextInputMode.activeInputModes.contains { mode in
            let desc = mode.description.lowercased()
            return desc.contains("voxflow")
        }
    }

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottom) {
                Color.canvasBackground
                    .ignoresSafeArea()

                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        heroStatsSection

                        if !dismissSetupBanner && (!isVoxFlowKeyboardEnabled || !SpeechTranscriptionService.microphonePermissionGranted()) {
                            setupReminderCard
                        }

                        liveDictationStudioCard

                        recentHistorySection
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                }

                if let toastMessage {
                    Text(toastMessage)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(Capsule().fill(Color.inkPrimary))
                        .padding(.bottom, 16)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .navigationTitle("VoxFlow")
            .searchable(text: $searchText, prompt: "Search dictation history")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        navState.showAddKeywordSheet = true
                    } label: {
                        Label("Add Keyword", systemImage: "plus.circle.fill")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Color.accentAmber)
                    }
                }
            }
            .onAppear {
                selectedStyle = store.settings.defaultStyle
                selectedLanguageCode = store.settings.languageCode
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

    // MARK: - Hero Stats

    private var heroStatsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "lock.shield.fill")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Color.successSage)
                Text("100% Free · On-Device")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.inkPrimary)
                Spacer()
                Text("4x faster")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Color.accentAmber)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(Color.accentAmber.opacity(0.14)))
            }

            HStack(spacing: 12) {
                statTile(
                    value: "\(store.totalWordsDictated.formatted())",
                    label: "Words Dictated",
                    icon: "text.word.spacing",
                    tint: Color.accentAmber
                )
                statTile(
                    value: formatMinutesSaved(store.estimatedMinutesSaved),
                    label: "Time Saved",
                    icon: "clock.badge.checkmark",
                    tint: Color.successSage
                )
                statTile(
                    value: "4x",
                    label: "Speed Gain",
                    icon: "bolt.fill",
                    tint: Color.accentAmber
                )
            }
        }
    }

    private func statTile(value: String, label: String, icon: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: icon)
                .font(.caption.weight(.bold))
                .foregroundStyle(tint)
            Text(value)
                .font(.title3.weight(.bold).monospacedDigit())
                .foregroundStyle(Color.inkPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Text(label)
                .font(.caption2.weight(.medium))
                .foregroundStyle(Color.inkSecondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.surfaceCard)
        )
    }

    // MARK: - Setup Reminder Card

    private var setupReminderCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                Image(systemName: "keyboard.badge.ellipsis")
                    .font(.title3)
                    .foregroundStyle(Color.accentAmber)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Enable VoxFlow Keyboard")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(Color.inkPrimary)
                    Text("Add VoxFlow in iOS Settings → Keyboard and allow Full Access to dictate in any app.")
                        .font(.caption)
                        .foregroundStyle(Color.inkSecondary)
                }
                Spacer()
                Button {
                    withAnimation(VoxFlowTheme.springAnimation) {
                        dismissSetupBanner = true
                    }
                } label: {
                    Image(systemName: "xmark")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Color.inkSecondary)
                        .padding(6)
                }
            }

            HStack(spacing: 10) {
                Button {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                } label: {
                    Label("Open iOS Settings", systemImage: "gear")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(Capsule().fill(Color.accentAmber))
                        .foregroundStyle(.white)
                }

                Button {
                    var updated = store.settings
                    updated.hasCompletedOnboarding = false
                    store.saveSettings(updated)
                } label: {
                    Text("View Guide")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(Capsule().fill(Color.surfaceElevated))
                        .foregroundStyle(Color.inkPrimary)
                }
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.surfaceCard)
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(Color.accentAmber.opacity(0.35), lineWidth: 1)
                )
        )
    }

    // MARK: - Wispr Voice Studio Card

    private var liveDictationStudioCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(speechService.isRecording ? Color.recordingCoral : Color.accentAmber)
                            .frame(width: 8, height: 8)
                        Text("Wispr Voice Studio")
                            .font(.headline)
                            .foregroundStyle(Color.inkPrimary)
                    }
                    Text("Tap or hold the orb · Auto-cleaned in \(LanguageOption.option(for: selectedLanguageCode).shortDisplayName)")
                        .font(.caption)
                        .foregroundStyle(Color.inkSecondary)
                }
                Spacer()
                if speechService.isRecording {
                    Text(formatDuration(speechService.elapsedSeconds))
                        .font(.caption.weight(.bold).monospacedDigit())
                        .foregroundStyle(Color.recordingCoral)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(Color.recordingCoral.opacity(0.14)))
                }
            }

            // Quick 1-Tap Language Pills (Gujlish / Hinglish / EN + Full Picker)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(LanguageOption.quickSelectLanguages.prefix(4)) { lang in
                        let isSelected = lang.id.caseInsensitiveCompare(selectedLanguageCode) == .orderedSame
                        Button {
                            selectStudioLanguage(lang.id)
                        } label: {
                            HStack(spacing: 5) {
                                Text(lang.flag)
                                    .font(.caption)
                                Text(lang.shortDisplayName)
                                    .font(.caption.weight(.bold))
                            }
                            .padding(.horizontal, 11)
                            .padding(.vertical, 7)
                            .background(
                                Capsule()
                                    .fill(isSelected ? Color.inkPrimary : Color.surfaceElevated)
                            )
                            .foregroundStyle(isSelected ? Color.canvasBackground : Color.inkPrimary)
                        }
                        .buttonStyle(.plain)
                    }

                    Menu {
                        ForEach(LanguageOption.supportedLanguages) { lang in
                            Button("\(lang.flag) \(lang.name)") {
                                selectStudioLanguage(lang.id)
                            }
                        }
                    } label: {
                        let currentLang = LanguageOption.option(for: selectedLanguageCode)
                        HStack(spacing: 5) {
                            Image(systemName: "globe")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(Color.accentAmber)
                            Text(
                                LanguageOption.quickSelectLanguages.prefix(4).contains(where: { $0.id.caseInsensitiveCompare(selectedLanguageCode) == .orderedSame })
                                    ? "More"
                                    : currentLang.shortDisplayName
                            )
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color.inkPrimary)
                            Image(systemName: "chevron.up.chevron.down")
                                .font(.caption2)
                                .foregroundStyle(Color.inkSecondary)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(Capsule().fill(Color.surfaceElevated))
                    }
                }
            }

            // Style & Keyword Quick Row
            HStack(spacing: 8) {
                Menu {
                    ForEach(WritingStylePreset.allCases) { preset in
                        Button {
                            selectedStyle = preset
                            var updated = store.settings
                            updated.defaultStyle = preset
                            store.saveSettings(updated)
                        } label: {
                            Label(preset.displayName, systemImage: preset.iconName)
                        }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: selectedStyle.iconName)
                            .foregroundStyle(Color.accentAmber)
                        Text(selectedStyle.displayName)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color.inkPrimary)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.caption2)
                            .foregroundStyle(Color.inkSecondary)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(Capsule().fill(Color.surfaceElevated))
                }

                Button {
                    navState.showAddKeywordSheet = true
                } label: {
                    Label("New Keyword", systemImage: "plus")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Color.accentAmber)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(Capsule().fill(Color.accentAmber.opacity(0.14)))
                }
                .buttonStyle(.plain)

                Spacer()
            }

            // Wispr Centered Acoustic Voice Orb & Equalizer HUD
            VStack(spacing: 12) {
                WisprEqualizerView(
                    samples: speechService.waveformSamples,
                    isRecording: speechService.isRecording,
                    isProcessing: speechService.isProcessing,
                    barCount: 28,
                    maxHeight: 38
                )

                WisprVoiceOrbButton(
                    isRecording: speechService.isRecording,
                    isProcessing: speechService.isProcessing,
                    audioLevel: speechService.audioLevel,
                    size: 68,
                    supportsHoldToTalk: true,
                    onTapToggle: {
                        toggleStudioRecording()
                    },
                    onHoldStart: {
                        if !speechService.isRecording && !speechService.isProcessing {
                            startStudioRecordingIfNeeded()
                        }
                    },
                    onHoldEnd: {
                        if speechService.isRecording {
                            stopAndProcessStudioRecording()
                        }
                    }
                )

                if speechService.isRecording {
                    Text(
                        speechService.liveTranscript.isEmpty
                            ? "Listening in \(LanguageOption.option(for: selectedLanguageCode).shortDisplayName)… Tap ✓ or release"
                            : speechService.liveTranscript
                    )
                    .font(.subheadline)
                    .foregroundStyle(speechService.liveTranscript.isEmpty ? Color.inkSecondary : Color.inkPrimary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 8)
                } else if speechService.isProcessing {
                    Text("Refining fillers, keywords & \(selectedStyle.displayName) tone…")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Color.inkSecondary)
                } else {
                    VStack(spacing: 4) {
                        Text("Tap or Hold the Orb to Speak")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Color.inkPrimary)
                        Text(studioVoiceHint)
                            .font(.caption)
                            .foregroundStyle(Color.inkSecondary)
                            .multilineTextAlignment(.center)
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .padding(.horizontal, 12)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color.canvasBackground)
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .stroke(
                                speechService.isRecording
                                    ? Color.recordingCoral.opacity(0.45)
                                    : Color.accentAmber.opacity(0.22),
                                lineWidth: 1
                            )
                    )
            )

            if let error = speechService.errorMessage, !error.isEmpty {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(Color.recordingCoral)
            }

            // Raw vs AI-Cleaned Output Diff
            if !lastCleanedOutput.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("OUTPUT")
                            .font(.caption2.weight(.bold))
                            .tracking(0.8)
                            .foregroundStyle(Color.successSage)
                        Spacer()
                        Button(showRawDiff ? "Hide Raw" : "Compare Raw") {
                            withAnimation(VoxFlowTheme.springAnimation) {
                                showRawDiff.toggle()
                            }
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.accentAmber)
                    }

                    if showRawDiff && !lastRawOutput.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("RAW SPEECH")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(Color.inkSecondary)
                            Text(lastRawOutput)
                                .font(.caption)
                                .foregroundStyle(Color.inkSecondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(10)
                                .background(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .fill(Color.surfaceElevated)
                                )
                        }
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text("AI-CLEANED (\(selectedStyle.displayName.uppercased()))")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(Color.successSage)
                        Text(lastCleanedOutput)
                            .font(.subheadline)
                            .foregroundStyle(Color.inkPrimary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(12)
                            .background(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(Color.canvasBackground)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                                            .stroke(Color.successSage.opacity(0.35), lineWidth: 1)
                                    )
                            )
                    }

                    HStack(spacing: 10) {
                        Button {
                            UIPasteboard.general.string = lastCleanedOutput
                            showToast("Copied cleaned text")
                        } label: {
                            Label("Copy", systemImage: "doc.on.doc")
                                .font(.caption.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .background(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .fill(Color.accentAmber)
                                )
                                .foregroundStyle(.white)
                        }

                        Button {
                            saveCleanedAsNote()
                        } label: {
                            Label("Save as Note", systemImage: "note.text.badge.plus")
                                .font(.caption.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .background(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .fill(Color.surfaceElevated)
                                )
                                .foregroundStyle(Color.inkPrimary)
                        }
                    }
                }
                .padding(.top, 4)
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color.surfaceCard)
        )
    }

    // MARK: - Recent Dictation History

    private var recentHistorySection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Recent Dictations")
                    .font(.headline)
                    .foregroundStyle(Color.inkPrimary)
                Spacer()
                Text("\(filteredHistory.count)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.inkSecondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(Color.surfaceElevated))
            }

            if filteredHistory.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "waveform")
                        .font(.title2)
                        .foregroundStyle(Color.inkSecondary)
                    Text(store.history.isEmpty ? "No dictations yet" : "No matching dictations")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.inkPrimary)
                    Text("Tap the studio mic above or dictate from the VoxFlow Keyboard in any app.")
                        .font(.caption)
                        .foregroundStyle(Color.inkSecondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 28)
                .padding(.horizontal, 16)
                .background(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(Color.surfaceCard)
                )
            } else {
                LazyVStack(spacing: 10) {
                    ForEach(filteredHistory) { item in
                        dictationCard(item)
                    }
                }
            }
        }
    }

    private func dictationCard(_ item: DictationItem) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Label(item.style.displayName, systemImage: item.style.iconName)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Color.accentAmber)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(Color.accentAmber.opacity(0.14)))

                if item.status == .failed {
                    Label("Failed", systemImage: "exclamationmark.circle.fill")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Color.recordingCoral)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(Color.recordingCoral.opacity(0.14)))
                }

                Spacer()

                Text(item.createdAt, style: .relative)
                    .font(.caption2)
                    .foregroundStyle(Color.inkSecondary)
            }

            Text(item.cleanedText.isEmpty ? (item.errorMessage ?? "No speech detected") : item.cleanedText)
                .font(.subheadline)
                .foregroundStyle(item.status == .failed ? Color.recordingCoral : Color.inkPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 14) {
                Label("\(item.wordCount) words", systemImage: "textformat.abc")
                    .font(.caption2)
                    .foregroundStyle(Color.inkSecondary)

                Label(formatDuration(item.durationSeconds), systemImage: "timer")
                    .font(.caption2)
                    .foregroundStyle(Color.inkSecondary)

                Spacer()

                if item.status == .failed {
                    Button {
                        retryDictation(item)
                    } label: {
                        Label("Retry", systemImage: "arrow.clockwise")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color.accentAmber)
                    }
                } else {
                    Button {
                        UIPasteboard.general.string = item.cleanedText
                        showToast("Copied to clipboard")
                    } label: {
                        Label("Copy", systemImage: "doc.on.doc")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color.inkSecondary)
                    }
                }

                Button(role: .destructive) {
                    withAnimation(VoxFlowTheme.springAnimation) {
                        store.deleteDictation(id: item.id)
                    }
                } label: {
                    Image(systemName: "trash")
                        .font(.caption)
                        .foregroundStyle(Color.inkSecondary)
                }
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.surfaceCard)
        )
        .contextMenu {
            Button {
                UIPasteboard.general.string = item.cleanedText
                showToast("Copied to clipboard")
            } label: {
                Label("Copy Text", systemImage: "doc.on.doc")
            }
            if item.status == .failed {
                Button {
                    retryDictation(item)
                } label: {
                    Label("Retry", systemImage: "arrow.clockwise")
                }
            }
            Button(role: .destructive) {
                store.deleteDictation(id: item.id)
            } label: {
                Label("Delete", systemImage: "trash")
            }
        }
    }

    // MARK: - Actions

    private var studioVoiceHint: String {
        if LanguageOption.isGujlish(selectedLanguageCode) {
            return "Gujlish active: speak Gujarati + English naturally. Try keywords like \"navi line\" or \"bullet\"."
        }
        if LanguageOption.isHinglish(selectedLanguageCode) {
            return "Hinglish active: speak Hindi + English naturally. Try keywords like \"nayi line\" or \"bullet\"."
        }
        return "Supports English, Gujlish & Hinglish, plus keywords like \"new line\", \"bullet\", and \"hashtag\"."
    }

    private func selectStudioLanguage(_ code: String) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        selectedLanguageCode = code
        var updated = store.settings
        updated.languageCode = code
        store.saveSettings(updated)
    }

    private func toggleStudioRecording() {
        let impact = UIImpactFeedbackGenerator(style: .medium)
        impact.impactOccurred()

        if speechService.isRecording {
            stopAndProcessStudioRecording()
        } else {
            startStudioRecordingIfNeeded()
        }
    }

    private func startStudioRecordingIfNeeded() {
        Task {
            let granted = await speechService.requestPermissions()
            guard granted else {
                speechService.errorMessage = "Please enable Microphone & Speech Recognition permissions in Settings."
                return
            }
            do {
                try speechService.startRecording(
                    languageCode: selectedLanguageCode,
                    whisperBoost: store.settings.whisperBoostEnabled,
                    saveAudioFile: !store.settings.zeroDataRetention,
                    maxDurationSeconds: 180,
                    onAutoStop: nil
                )
            } catch {
                speechService.errorMessage = error.localizedDescription
            }
        }
    }

    private func stopAndProcessStudioRecording() {
        Task {
            let result = await speechService.stopRecording()
            await processCompletedDictation(
                rawTranscript: result.transcript,
                duration: result.duration,
                audioFileName: result.audioFileName
            )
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
        UINotificationFeedbackGenerator().notificationOccurred(.success)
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
            tags: [selectedStyle.displayName],
            isPinned: false,
            durationSeconds: speechService.elapsedSeconds,
            createdAt: now,
            updatedAt: now
        )
        store.saveNote(note)
        showToast("Saved to Quick Notes")
    }

    private func formatMinutesSaved(_ minutes: Double) -> String {
        if minutes < 1 {
            return "\(Int((minutes * 60).rounded()))s"
        }
        if minutes < 60 {
            return String(format: "%.1fm", minutes)
        }
        return String(format: "%.1fh", minutes / 60.0)
    }

    private func formatDuration(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.rounded()))
        let mins = total / 60
        let secs = total % 60
        return mins > 0 ? "\(mins)m \(secs)s" : "\(secs)s"
    }

    private func showToast(_ message: String) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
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
    @State private var cleanedResult: String = ""
    @State private var didCopy: Bool = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                HStack {
                    Label(selectedStyle.displayName, systemImage: selectedStyle.iconName)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.accentAmber)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(Color.accentAmber.opacity(0.14)))

                    Spacer()

                    if speechService.isRecording {
                        Text(String(format: "%.0fs", speechService.elapsedSeconds))
                            .font(.caption.weight(.bold).monospacedDigit())
                            .foregroundStyle(Color.recordingCoral)
                    }
                }

                WisprEqualizerView(
                    samples: speechService.waveformSamples,
                    isRecording: speechService.isRecording,
                    isProcessing: speechService.isProcessing,
                    barCount: 28,
                    maxHeight: 46
                )
                .padding(.horizontal, 8)

                ScrollView {
                    Text(
                        cleanedResult.isEmpty
                            ? (speechService.liveTranscript.isEmpty ? "Speak naturally…" : speechService.liveTranscript)
                            : cleanedResult
                    )
                    .font(.body)
                    .foregroundStyle(Color.inkPrimary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
                }
                .frame(maxHeight: 200)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Color.surfaceCard)
                )

                if !cleanedResult.isEmpty {
                    Button {
                        UIPasteboard.general.string = cleanedResult
                        didCopy = true
                        UINotificationFeedbackGenerator().notificationOccurred(.success)
                    } label: {
                        Label(didCopy ? "Copied to Clipboard" : "Copy Cleaned Text", systemImage: didCopy ? "checkmark" : "doc.on.doc")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .fill(didCopy ? Color.successSage : Color.accentAmber)
                            )
                            .foregroundStyle(.white)
                    }
                }

                WisprVoiceOrbButton(
                    isRecording: speechService.isRecording,
                    isProcessing: speechService.isProcessing,
                    audioLevel: speechService.audioLevel,
                    size: 70,
                    supportsHoldToTalk: false,
                    onTapToggle: {
                        toggleRecording()
                    }
                )
            }
            .padding(20)
            .background(Color.canvasBackground.ignoresSafeArea())
            .navigationTitle("Quick Dictation")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") {
                        speechService.cancelRecording()
                        dismiss()
                    }
                }
            }
            .onAppear {
                selectedStyle = initialStyle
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
            guard granted else { return }
            try? speechService.startRecording(
                languageCode: initialLanguageCode,
                whisperBoost: store.settings.whisperBoostEnabled,
                saveAudioFile: !store.settings.zeroDataRetention,
                maxDurationSeconds: 180,
                onAutoStop: nil
            )
        }
    }

    private func toggleRecording() {
        if speechService.isRecording {
            Task {
                let result = await speechService.stopRecording()
                let trimmed = result.transcript.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { return }
                let refined = LocalTextRefiner.refine(
                    rawText: trimmed,
                    style: selectedStyle,
                    dictionary: store.dictionary,
                    snippets: store.snippets,
                    removeFillers: store.settings.removeFillersEnabled,
                    smartFormatting: store.settings.smartFormattingEnabled,
                    languageCode: initialLanguageCode
                )
                let finalCleaned = await OptionalLLMRefiner.refineIfEnabled(
                    text: refined.cleanedText,
                    style: selectedStyle,
                    settings: store.settings
                )
                cleanedResult = finalCleaned
                UIPasteboard.general.string = finalCleaned
                didCopy = true
                store.recordDictation(
                    DictationItem(
                        rawText: trimmed,
                        cleanedText: finalCleaned,
                        style: selectedStyle,
                        languageCode: initialLanguageCode,
                        durationSeconds: result.duration,
                        status: .completed,
                        errorMessage: nil,
                        audioFileName: result.audioFileName
                    )
                )
            }
        } else {
            cleanedResult = ""
            didCopy = false
            startAutomatically()
        }
    }
}
