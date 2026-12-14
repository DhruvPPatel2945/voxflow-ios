import SwiftUI
import UIKit

struct HomeView: View {
    @EnvironmentObject private var store: AppGroupStore
    @EnvironmentObject private var navState: AppNavigationState
    @Environment(\.scenePhase) private var scenePhase

    @StateObject private var speechService = SpeechTranscriptionService()
    @State private var selectedStyle: WritingStylePreset = .natural
    @State private var selectedLanguageCode: String = "en-US"
    @State private var micGranted: Bool = false
    @State private var speechGranted: Bool = false
    @State private var isRequestingPermissions: Bool = false
    @State private var lastRawOutput: String = ""
    @State private var lastCleanedOutput: String = ""
    @State private var showRawDiff: Bool = true
    @State private var expandedHistoryRawIDs: Set<UUID> = []
    @State private var searchText: String = ""
    @State private var dismissSetupBanner: Bool = false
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

                        if !dismissSetupBanner && (!isVoxFlowKeyboardEnabled || !micGranted || !speechGranted) {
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

    // MARK: - Hero Stats

    private var heroStatsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "lock.shield.fill")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Color.successSage)
                Text("100% Free · Liquid Studio")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.inkPrimary)
                Spacer()
                Text("EN · Hinglish · Gujlish")
                    .font(.caption2.weight(.bold))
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
                    openIOSSettings()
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

    // MARK: - Live Readiness & Permissions Strip

    private var liveReadinessStrip: some View {
        HStack(spacing: 8) {
            readinessPill(
                title: "Mic",
                icon: micGranted ? "mic.fill" : "mic.slash.fill",
                isReady: micGranted,
                isInteractive: !micGranted
            ) {
                requestPermissionsInline()
            }

            readinessPill(
                title: "Speech",
                icon: speechGranted ? "waveform" : "exclamationmark.triangle.fill",
                isReady: speechGranted,
                isInteractive: !speechGranted
            ) {
                requestPermissionsInline()
            }

            HStack(spacing: 5) {
                Text(currentLanguageOption.flag)
                    .font(.caption2)
                Text("Mode: \(currentLanguageOption.shortLabel)")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(Color.inkPrimary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                Capsule()
                    .fill(Color.surfaceElevated)
                    .overlay(
                        Capsule()
                            .stroke(Color.accentAmber.opacity(0.28), lineWidth: 1)
                    )
            )

            Spacer(minLength: 0)
        }
    }

    private func readinessPill(
        title: String,
        icon: String,
        isReady: Bool,
        isInteractive: Bool,
        action: @escaping () -> Void
    ) -> some View {
        let tint = isReady ? Color.successSage : Color.recordingCoral
        return Button {
            if isInteractive {
                action()
            }
        } label: {
            HStack(spacing: 5) {
                Circle()
                    .fill(tint)
                    .frame(width: 6, height: 6)
                Image(systemName: icon)
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(tint)
                Text(isReady ? title : "\(title) · Tap")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(isReady ? Color.inkPrimary : tint)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                Capsule()
                    .fill(tint.opacity(0.12))
                    .overlay(
                        Capsule()
                            .stroke(tint.opacity(isReady ? 0.25 : 0.45), lineWidth: 1)
                    )
            )
        }
        .buttonStyle(.plain)
        .disabled(!isInteractive || isRequestingPermissions)
    }

    // MARK: - Live Practice & Dictation Studio Card

    private var liveDictationStudioCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Live Readiness & Permissions Strip
            liveReadinessStrip

            // 1-Tap Quick Language Switcher (English · Hinglish · Gujlish)
            QuickLanguagePillBar(
                selectedLanguageCode: selectedLanguageCode,
                compact: false
            ) { option in
                selectLanguage(option)
            }

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Dictation Studio")
                        .font(VoxFlowTheme.Typography.sectionHeader)
                        .foregroundStyle(Color.inkPrimary)
                    Text("Tap the orb to speak · Auto-cleaned with \(selectedStyle.displayName)")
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

            // Style & Full Language Menu Pickers
            HStack(spacing: 10) {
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

                Menu {
                    ForEach(LanguageOption.supportedLanguages) { lang in
                        Button("\(lang.flag) \(lang.name)") {
                            selectLanguage(lang)
                        }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Text(currentLanguageOption.flag)
                        Text(currentLanguageOption.name)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color.inkPrimary)
                            .lineLimit(1)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.caption2)
                            .foregroundStyle(Color.inkSecondary)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(Capsule().fill(Color.surfaceElevated))
                }

                Spacer()
            }

            // Audio-Reactive Studio Orb & Live Waveform
            HStack(spacing: 16) {
                VoiceStudioOrbButton(
                    isRecording: speechService.isRecording,
                    isProcessing: speechService.isProcessing,
                    audioLevel: speechService.audioLevel,
                    size: 76
                ) {
                    toggleStudioRecording()
                }

                VStack(alignment: .leading, spacing: 6) {
                    if speechService.isRecording {
                        LiveWaveformView(samples: speechService.waveformSamples, isRecording: speechService.isRecording)
                            .frame(height: 36)
                        Text(speechService.liveTranscript.isEmpty ? "Listening in \(currentLanguageOption.shortLabel)…" : speechService.liveTranscript)
                            .font(.caption)
                            .foregroundStyle(Color.inkSecondary)
                            .lineLimit(2)
                    } else if speechService.isProcessing {
                        Text("Polishing your \(currentLanguageOption.shortLabel) speech…")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(Color.inkPrimary)
                        Text("Removing fillers & applying \(selectedStyle.displayName) formatting")
                            .font(.caption)
                            .foregroundStyle(Color.inkSecondary)
                    } else {
                        Text("Tap the studio orb to dictate")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Color.inkPrimary)
                        Text("Speak naturally in English, Hinglish, or Gujlish. See Raw vs. Polished output instantly.")
                            .font(.caption)
                            .foregroundStyle(Color.inkSecondary)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 4)

            if let hint = speechService.statusHint, !hint.isEmpty {
                HStack(spacing: 6) {
                    Image(systemName: "sparkles")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Color.accentAmber)
                    Text(hint)
                        .font(.caption)
                        .foregroundStyle(Color.inkSecondary)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.surfaceElevated)
                )
            }

            if let error = speechService.errorMessage, !error.isEmpty {
                HStack(alignment: .center, spacing: 8) {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(Color.recordingCoral)
                    Spacer()
                    if !micGranted || !speechGranted {
                        Button("Fix") {
                            requestPermissionsInline()
                        }
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(Color.recordingCoral))
                    }
                }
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
                        Text("POLISHED (\(selectedStyle.displayName.uppercased()) · \(currentLanguageOption.shortLabel.uppercased()))")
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
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Color.surfaceCard)
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .stroke(
                            speechService.isRecording
                                ? Color.recordingCoral.opacity(0.35)
                                : Color.inkSecondary.opacity(0.10),
                            lineWidth: 1
                        )
                )
        )
    }

    // MARK: - Recent Dictation History

    private var recentHistorySection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Recent Dictations")
                    .font(VoxFlowTheme.Typography.sectionHeader)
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
                    Text("Tap the studio orb above or dictate from the VoxFlow Keyboard in any app.")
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
                LazyVStack(spacing: 12) {
                    ForEach(filteredHistory) { item in
                        dictationCard(item)
                    }
                }
            }
        }
    }

    private func dictationCard(_ item: DictationItem) -> some View {
        let lang = LanguageOption.option(for: item.languageCode)
        let hasDistinctRaw = !item.rawText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && item.rawText.trimmingCharacters(in: .whitespacesAndNewlines) != item.cleanedText.trimmingCharacters(in: .whitespacesAndNewlines)
        let isRawExpanded = expandedHistoryRawIDs.contains(item.id)

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Label(item.style.displayName, systemImage: item.style.iconName)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Color.accentAmber)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(Color.accentAmber.opacity(0.14)))

                Text("\(lang.flag) \(lang.shortLabel)")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Color.inkPrimary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(Color.surfaceElevated))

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
                .font(.body)
                .lineSpacing(2)
                .foregroundStyle(item.status == .failed ? Color.recordingCoral : Color.inkPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)

            if hasDistinctRaw && isRawExpanded {
                VStack(alignment: .leading, spacing: 4) {
                    Text("RAW SPOKEN")
                        .font(.caption2.weight(.bold))
                        .tracking(0.6)
                        .foregroundStyle(Color.inkSecondary)
                    Text(item.rawText)
                        .font(.caption)
                        .foregroundStyle(Color.inkSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(10)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color.surfaceElevated)
                )
                .transition(.opacity.combined(with: .move(edge: .top)))
            }

            HStack(spacing: 12) {
                Label("\(item.wordCount) words", systemImage: "textformat.abc")
                    .font(.caption2)
                    .foregroundStyle(Color.inkSecondary)

                Label(formatDuration(item.durationSeconds), systemImage: "timer")
                    .font(.caption2)
                    .foregroundStyle(Color.inkSecondary)

                if hasDistinctRaw {
                    Button {
                        withAnimation(VoxFlowTheme.springAnimation) {
                            if isRawExpanded {
                                expandedHistoryRawIDs.remove(item.id)
                            } else {
                                expandedHistoryRawIDs.insert(item.id)
                            }
                        }
                    } label: {
                        Text(isRawExpanded ? "Hide Raw" : "Raw")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(Color.accentAmber)
                    }
                    .buttonStyle(.plain)
                }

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
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.surfaceCard)
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(Color.inkSecondary.opacity(0.08), lineWidth: 1)
                )
        )
        .contextMenu {
            Button {
                UIPasteboard.general.string = item.cleanedText
                showToast("Copied to clipboard")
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
                store.deleteDictation(id: item.id)
            } label: {
                Label("Delete", systemImage: "trash")
            }
        }
    }

    // MARK: - Actions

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
                showToast("Mic & Speech ready")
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
                    speechService.errorMessage = "Tap Mic or Speech above to grant permissions in iOS Settings."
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
            VStack(spacing: 16) {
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
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(Color.recordingCoral.opacity(0.14)))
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

                LiveWaveformView(samples: speechService.waveformSamples, isRecording: speechService.isRecording)
                    .frame(height: 48)
                    .padding(.horizontal, 8)

                ScrollView {
                    Text(
                        cleanedResult.isEmpty
                            ? (speechService.liveTranscript.isEmpty ? "Speak naturally in \(currentLanguageOption.shortLabel)…" : speechService.liveTranscript)
                            : cleanedResult
                    )
                    .font(.body)
                    .foregroundStyle(Color.inkPrimary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
                }
                .frame(maxHeight: 180)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Color.surfaceCard)
                )

                if let error = speechService.errorMessage, !error.isEmpty {
                    HStack(spacing: 8) {
                        Label(error, systemImage: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(Color.recordingCoral)
                        Spacer()
                        Button("Settings") {
                            if let url = URL(string: UIApplication.openSettingsURLString) {
                                UIApplication.shared.open(url)
                            }
                        }
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Color.accentAmber)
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
                                didCopy ? "Copied · Ready to Paste in Keyboard" : "Copy Cleaned Text",
                                systemImage: didCopy ? "checkmark.circle.fill" : "doc.on.doc"
                            )
                            .font(.subheadline.weight(.bold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 13)
                            .background(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .fill(didCopy ? Color.successSage : Color.accentAmber)
                            )
                            .foregroundStyle(.white)
                        }

                        Text("Saved to VoxFlow Keyboard for 1-tap Paste Last Dictation.")
                            .font(.caption2)
                            .foregroundStyle(Color.inkSecondary)
                    }
                }

                VoiceStudioOrbButton(
                    isRecording: speechService.isRecording,
                    isProcessing: speechService.isProcessing,
                    audioLevel: speechService.audioLevel,
                    size: 80
                ) {
                    toggleRecording()
                }
                .padding(.top, 4)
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
                    speechService.errorMessage = "No speech detected. Tap the orb to try again."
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
