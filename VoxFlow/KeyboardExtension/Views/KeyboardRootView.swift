import SwiftUI

struct KeyboardRootView: View {
    @ObservedObject var viewModel: KeyboardSessionViewModel
    @State private var pulseRecording = false

    var body: some View {
        VStack(spacing: 0) {
            flowBar

            if viewModel.hasActiveBanner {
                contextualBanner
                    .transition(.move(edge: .top).combined(with: .opacity))
            }

            if let picker = viewModel.activePicker {
                inlinePickerStrip(for: picker)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }

            Group {
                switch viewModel.mode {
                case .voice:
                    voiceStudioBody
                case .qwerty:
                    CompactQWERTYView(
                        needsInputModeSwitchKey: viewModel.needsInputModeSwitchKey,
                        returnKeyLabel: viewModel.returnKeyLabel,
                        onInsertText: { viewModel.insertText($0) },
                        onDeleteBackward: { viewModel.deleteBackward() },
                        onNewLine: { viewModel.insertNewLine() },
                        onNextKeyboard: { viewModel.advanceToNextKeyboard() }
                    )
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(
            LinearGradient(
                colors: [
                    VoxFlowTheme.canvasBackground,
                    VoxFlowTheme.surfaceElevated.opacity(0.65)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        )
        .onChange(of: viewModel.isRecording) { _, recording in
            if recording {
                withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) {
                    pulseRecording = true
                }
            } else {
                withAnimation(.easeOut(duration: 0.2)) {
                    pulseRecording = false
                }
            }
        }
    }

    // MARK: - Top Flow Bar

    private var flowBar: some View {
        HStack(spacing: 6) {
            // Left controls: Globe + Voice/QWERTY Toggle + Style Preset Pill
            HStack(spacing: 5) {
                if viewModel.needsInputModeSwitchKey {
                    Button {
                        VoxFlowHaptics.light()
                        viewModel.advanceToNextKeyboard()
                    } label: {
                        Image(systemName: "globe")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(VoxFlowTheme.inkPrimary)
                            .frame(width: 30, height: 30)
                            .background(studioCircleBackground)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Next Keyboard")
                }

                Button {
                    viewModel.toggleMode()
                } label: {
                    Image(systemName: viewModel.mode == .voice ? "keyboard" : "waveform")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(VoxFlowTheme.inkPrimary)
                        .frame(width: 30, height: 30)
                        .background(studioCircleBackground)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(viewModel.mode == .voice ? "Switch to QWERTY" : "Switch to Voice Studio")

                Button {
                    viewModel.togglePicker(.style)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: viewModel.selectedStyle.iconName)
                            .font(.system(size: 11, weight: .semibold))
                        Text(viewModel.selectedStyle.displayName)
                            .font(.system(size: 12, weight: .semibold))
                            .lineLimit(1)
                    }
                    .foregroundStyle(
                        viewModel.activePicker == .style ? .white : VoxFlowTheme.inkPrimary
                    )
                    .padding(.horizontal, 9)
                    .frame(height: 30)
                    .background(
                        Capsule()
                            .fill(
                                viewModel.activePicker == .style
                                    ? VoxFlowTheme.accentAmber
                                    : VoxFlowTheme.surfaceElevated
                            )
                            .overlay(
                                Capsule()
                                    .strokeBorder(
                                        viewModel.activePicker == .style
                                            ? Color.white.opacity(0.25)
                                            : VoxFlowTheme.inkSecondary.opacity(0.14),
                                        lineWidth: 0.75
                                    )
                            )
                    )
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Writing Style: \(viewModel.selectedStyle.displayName)")
            }

            Spacer(minLength: 4)

            // Center: Live Recording Timer + Waveform OR All-Languages Picker Pill
            centerFlowControl

            Spacer(minLength: 4)

            // Right: Undo + Error Retry Menu + Primary Mic/Checkmark Button
            HStack(spacing: 5) {
                if viewModel.lastInsertedText != nil && !viewModel.isRecording {
                    Button {
                        viewModel.undoLastDictation()
                    } label: {
                        Image(systemName: "arrow.uturn.backward")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(VoxFlowTheme.inkPrimary)
                            .frame(width: 30, height: 30)
                            .background(studioCircleBackground)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Undo Last Dictation")
                }

                if let errorMessage = viewModel.lastErrorMessage {
                    Menu {
                        Text(errorMessage)
                        Button {
                            viewModel.retryLastDictation()
                        } label: {
                            Label("Retry Dictation", systemImage: "arrow.clockwise")
                        }
                        Button {
                            viewModel.openFallbackRecorder()
                        } label: {
                            Label("Dictate via VoxFlow App", systemImage: "arrow.up.forward.app")
                        }
                        Button(role: .destructive) {
                            viewModel.dismissError()
                        } label: {
                            Label("Dismiss", systemImage: "xmark")
                        }
                    } label: {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(VoxFlowTheme.recordingCoral)
                            .frame(width: 30, height: 30)
                            .background(
                                Circle()
                                    .fill(VoxFlowTheme.recordingCoral.opacity(0.15))
                                    .overlay(
                                        Circle()
                                            .strokeBorder(VoxFlowTheme.recordingCoral.opacity(0.3), lineWidth: 0.75)
                                    )
                            )
                    }
                    .accessibilityLabel("Dictation Error Options")
                }

                primaryFlowActionButton
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 44)
        .background(VoxFlowTheme.surfaceCard.opacity(0.94))
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(VoxFlowTheme.inkSecondary.opacity(0.14))
                .frame(height: 0.5)
        }
    }

    private var studioCircleBackground: some View {
        Circle()
            .fill(VoxFlowTheme.surfaceElevated)
            .overlay(
                Circle()
                    .strokeBorder(VoxFlowTheme.inkSecondary.opacity(0.14), lineWidth: 0.75)
            )
    }

    @ViewBuilder
    private var centerFlowControl: some View {
        if viewModel.isRecording {
            HStack(spacing: 6) {
                Circle()
                    .fill(VoxFlowTheme.recordingCoral)
                    .frame(width: 6, height: 6)
                    .opacity(pulseRecording ? 0.35 : 1.0)

                Text(viewModel.formattedElapsedTime)
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(VoxFlowTheme.recordingCoral)
                    .lineLimit(1)
                    .fixedSize()

                LiveWaveformView(
                    samples: viewModel.transcriptionService.waveformSamples,
                    isRecording: viewModel.isRecording,
                    barCount: 8,
                    maxHeight: 16
                )
                .frame(width: 40, height: 16)
            }
            .padding(.horizontal, 8)
            .frame(height: 28)
            .background(
                Capsule()
                    .fill(VoxFlowTheme.recordingCoral.opacity(0.12))
                    .overlay(
                        Capsule()
                            .strokeBorder(VoxFlowTheme.recordingCoral.opacity(0.28), lineWidth: 0.75)
                    )
            )
        } else if viewModel.isProcessing {
            HStack(spacing: 6) {
                ProgressView()
                    .scaleEffect(0.7)
                    .tint(VoxFlowTheme.accentAmber)
                Text("Refining…")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(VoxFlowTheme.inkSecondary)
            }
            .padding(.horizontal, 10)
            .frame(height: 28)
            .background(
                Capsule()
                    .fill(VoxFlowTheme.surfaceElevated)
                    .overlay(
                        Capsule()
                            .strokeBorder(VoxFlowTheme.inkSecondary.opacity(0.14), lineWidth: 0.75)
                    )
            )
        } else {
            Button {
                viewModel.togglePicker(.language)
            } label: {
                HStack(spacing: 4) {
                    Text(viewModel.currentLanguage.flag)
                        .font(.system(size: 13))
                    Text(viewModel.currentLanguage.shortLabel)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(
                            viewModel.activePicker == .language ? .white : VoxFlowTheme.inkSecondary
                        )
                        .lineLimit(1)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(
                            viewModel.activePicker == .language ? .white.opacity(0.85) : VoxFlowTheme.inkSecondary.opacity(0.75)
                        )
                }
                .padding(.horizontal, 8)
                .frame(height: 28)
                .background(
                    Capsule()
                        .fill(
                            viewModel.activePicker == .language
                                ? VoxFlowTheme.accentAmber
                                : VoxFlowTheme.surfaceElevated
                        )
                        .overlay(
                            Capsule()
                                .strokeBorder(
                                    viewModel.activePicker == .language
                                        ? Color.white.opacity(0.25)
                                        : VoxFlowTheme.inkSecondary.opacity(0.14),
                                    lineWidth: 0.75
                                )
                        )
                )
            }
            .buttonStyle(.plain)
            .accessibilityLabel("All Languages: \(viewModel.currentLanguage.name)")
        }
    }

    private var primaryFlowActionButton: some View {
        Button {
            viewModel.handlePrimaryMicAction()
        } label: {
            ZStack {
                if viewModel.isRecording {
                    Circle()
                        .fill(VoxFlowTheme.recordingCoral.opacity(0.26))
                        .frame(width: 36, height: 36)
                        .scaleEffect(pulseRecording ? 1.2 : 0.94)
                }

                Circle()
                    .fill(primaryButtonGradient)
                    .frame(width: 32, height: 32)
                    .overlay(
                        Circle()
                            .strokeBorder(Color.white.opacity(0.24), lineWidth: 0.75)
                    )
                    .shadow(
                        color: primaryButtonFill.opacity(viewModel.isRecording ? 0.35 : 0.22),
                        radius: 4,
                        y: 1
                    )

                if viewModel.isProcessing {
                    ProgressView()
                        .scaleEffect(0.72)
                        .tint(.white)
                } else {
                    Image(systemName: viewModel.isRecording ? "checkmark" : "mic.fill")
                        .font(.system(size: 13.5, weight: .bold))
                        .foregroundStyle(.white)
                }
            }
            .frame(width: 36, height: 36)
        }
        .buttonStyle(.plain)
        .disabled(viewModel.isProcessing)
        .accessibilityLabel(viewModel.isRecording ? "Stop and Insert" : "Start Dictation")
    }

    private var primaryButtonFill: Color {
        if viewModel.isRecording {
            return VoxFlowTheme.recordingCoral
        }
        if viewModel.isProcessing {
            return VoxFlowTheme.inkSecondary
        }
        return VoxFlowTheme.accentAmber
    }

    private var primaryButtonGradient: LinearGradient {
        if viewModel.isRecording {
            return LinearGradient(
                colors: [VoxFlowTheme.recordingCoral, VoxFlowTheme.recordingCoral.opacity(0.84)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
        if viewModel.isProcessing {
            return LinearGradient(
                colors: [VoxFlowTheme.inkSecondary, VoxFlowTheme.inkSecondary.opacity(0.86)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
        return LinearGradient(
            colors: [VoxFlowTheme.accentAmber, Color(hex: 0xEA580C)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    // MARK: - Contextual Alert Banners

    @ViewBuilder
    private var contextualBanner: some View {
        if !viewModel.hasFullAccess {
            bannerRow(
                icon: "lock.open.fill",
                tint: VoxFlowTheme.accentAmber,
                message: "Enable Full Access in Settings to dictate",
                actionTitle: "Open App"
            ) {
                viewModel.openMainAppSettings()
            }
        } else if !viewModel.hasMicrophonePermission && !viewModel.hasSpeechPermission {
            bannerRow(
                icon: "mic.slash.fill",
                tint: VoxFlowTheme.recordingCoral,
                message: "Enable Mic & Speech Recognition to dictate",
                actionTitle: "Enable"
            ) {
                viewModel.openMainAppPermissions()
            }
        } else if !viewModel.hasMicrophonePermission {
            bannerRow(
                icon: "mic.slash.fill",
                tint: VoxFlowTheme.recordingCoral,
                message: "Enable Microphone access to dictate",
                actionTitle: "Enable Mic"
            ) {
                viewModel.openMainAppPermissions()
            }
        } else if !viewModel.hasSpeechPermission {
            bannerRow(
                icon: "waveform.slash",
                tint: VoxFlowTheme.recordingCoral,
                message: "Enable Speech Recognition to dictate",
                actionTitle: "Enable Speech"
            ) {
                viewModel.openMainAppPermissions()
            }
        } else if viewModel.isNotetakerConflict {
            bannerRow(
                icon: "waveform.badge.exclamationmark",
                tint: VoxFlowTheme.recordingCoral,
                message: "Notetaker is recording — Stop to dictate",
                actionTitle: "Stop"
            ) {
                viewModel.stopNotetakerConflict()
            }
        } else if viewModel.showAudioSessionFallback {
            bannerRow(
                icon: "arrow.up.forward.app.fill",
                tint: VoxFlowTheme.accentAmber,
                message: "Audio restricted here — Dictate via VoxFlow App",
                actionTitle: "Dictate in App"
            ) {
                viewModel.openFallbackRecorder()
            }
        }
    }

    private func bannerRow(
        icon: String,
        tint: Color,
        message: String,
        actionTitle: String,
        action: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(tint)

            Text(message)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(VoxFlowTheme.inkPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.82)

            Spacer(minLength: 4)

            Button(action: action) {
                Text(actionTitle)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(tint))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(tint.opacity(0.12))
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(tint.opacity(0.2))
                .frame(height: 0.5)
        }
    }

    // MARK: - Inline Pickers

    private func inlinePickerStrip(for picker: KeyboardInlinePicker) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 7) {
                switch picker {
                case .style:
                    ForEach(WritingStylePreset.allCases) { preset in
                        let isSelected = preset == viewModel.selectedStyle
                        Button {
                            viewModel.selectStyle(preset)
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: preset.iconName)
                                    .font(.system(size: 11, weight: .semibold))
                                Text(preset.displayName)
                                    .font(.system(size: 12, weight: .semibold))
                            }
                            .foregroundStyle(isSelected ? .white : VoxFlowTheme.inkPrimary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(
                                Capsule()
                                    .fill(isSelected ? VoxFlowTheme.accentAmber : VoxFlowTheme.surfaceCard)
                                    .overlay(
                                        Capsule()
                                            .strokeBorder(
                                                isSelected
                                                    ? Color.white.opacity(0.24)
                                                    : VoxFlowTheme.inkSecondary.opacity(0.14),
                                                lineWidth: 0.75
                                            )
                                    )
                            )
                        }
                        .buttonStyle(.plain)
                    }

                case .language:
                    ForEach(LanguageOption.supportedLanguages) { lang in
                        let isSelected = lang.id == viewModel.selectedLanguageCode
                        Button {
                            viewModel.selectLanguage(lang)
                        } label: {
                            HStack(spacing: 4) {
                                Text(lang.flag)
                                    .font(.system(size: 13))
                                Text(lang.name)
                                    .font(.system(size: 12, weight: .semibold))
                            }
                            .foregroundStyle(isSelected ? .white : VoxFlowTheme.inkPrimary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(
                                Capsule()
                                    .fill(isSelected ? VoxFlowTheme.accentAmber : VoxFlowTheme.surfaceCard)
                                    .overlay(
                                        Capsule()
                                            .strokeBorder(
                                                isSelected
                                                    ? Color.white.opacity(0.24)
                                                    : VoxFlowTheme.inkSecondary.opacity(0.14),
                                                lineWidth: 0.75
                                            )
                                    )
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
        }
        .background(VoxFlowTheme.surfaceElevated.opacity(0.9))
    }

    // MARK: - Voice Studio Body

    private var voiceStudioBody: some View {
        VStack(spacing: 8) {
            // 1-Tap English / Hinglish / Gujlish Quick Switcher Bar directly below Flow Bar
            QuickLanguagePillBar(
                selectedLanguageCode: viewModel.selectedLanguageCode,
                compact: true
            ) { language in
                viewModel.selectLanguage(language)
            }
            .padding(.horizontal, 10)
            .padding(.top, 7)

            // Live Streaming Transcript Studio Surface Card
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 6) {
                    // Whisper Boost Badge
                    Button {
                        viewModel.toggleWhisperBoost()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "ear.and.waveform")
                                .font(.system(size: 10, weight: .semibold))
                            Text(viewModel.whisperBoostEnabled ? "Whisper On" : "Whisper")
                                .font(.system(size: 11, weight: .semibold))
                        }
                        .foregroundStyle(
                            viewModel.whisperBoostEnabled ? .white : VoxFlowTheme.inkSecondary
                        )
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(
                            Capsule()
                                .fill(
                                    viewModel.whisperBoostEnabled
                                        ? VoxFlowTheme.accentAmber
                                        : VoxFlowTheme.surfaceElevated
                                )
                        )
                    }
                    .buttonStyle(.plain)

                    if let toast = viewModel.statusToast {
                        Text(toast)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(VoxFlowTheme.successSage)
                            .lineLimit(1)
                            .transition(.opacity)
                    }

                    Spacer(minLength: 4)

                    if viewModel.isRecording {
                        LiveWaveformView(
                            samples: viewModel.transcriptionService.waveformSamples,
                            isRecording: true,
                            barCount: 14,
                            maxHeight: 16
                        )
                        .frame(width: 68, height: 16)
                    } else {
                        Text(viewModel.engineModeBadgeLabel)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(VoxFlowTheme.inkSecondary)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(VoxFlowTheme.surfaceElevated))
                    }
                }

                transcriptPreviewContent
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .topLeading)
            }
            .padding(11)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(VoxFlowTheme.surfaceCard.opacity(0.96))
                    .shadow(
                        color: (viewModel.isRecording ? VoxFlowTheme.recordingCoral : Color.black).opacity(viewModel.isRecording ? 0.12 : 0.05),
                        radius: viewModel.isRecording ? 8 : 4,
                        y: 2
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(
                                viewModel.isRecording
                                    ? VoxFlowTheme.recordingCoral.opacity(0.5)
                                    : VoxFlowTheme.inkSecondary.opacity(0.14),
                                lineWidth: viewModel.isRecording ? 1.25 : 0.85
                            )
                    )
            )
            .padding(.horizontal, 10)

            // Quick Snippet Chips
            if !viewModel.store.snippets.isEmpty && viewModel.recentAppDictationToPaste == nil {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(viewModel.store.snippets.prefix(10)) { snippet in
                            Button {
                                viewModel.insertSnippet(snippet)
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: "bolt.fill")
                                        .font(.system(size: 9, weight: .bold))
                                        .foregroundStyle(VoxFlowTheme.accentAmber)
                                    Text(snippet.triggerPhrase)
                                        .font(.system(size: 12, weight: .medium))
                                        .foregroundStyle(VoxFlowTheme.inkPrimary)
                                        .lineLimit(1)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(
                                    Capsule()
                                        .fill(VoxFlowTheme.surfaceCard)
                                        .overlay(
                                            Capsule()
                                                .strokeBorder(VoxFlowTheme.inkSecondary.opacity(0.15), lineWidth: 0.75)
                                        )
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 10)
                }
                .frame(height: 28)
            }

            // 1-Tap Host-App Handoff Auto-Paste Chip right above the mic button
            if let recentItem = viewModel.recentAppDictationToPaste {
                recentAppDictationPasteChip(item: recentItem)
                    .padding(.horizontal, 10)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            // Bottom Ergonomic Studio Controls
            HStack(spacing: 10) {
                // Left secondary control: Cancel while recording, Backspace while idle
                if viewModel.isRecording {
                    Button {
                        viewModel.cancelDictation()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(VoxFlowTheme.inkPrimary)
                            .frame(width: 48, height: 46)
                            .background(studioSecondaryKeyBackground)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Cancel Dictation")
                } else {
                    Button {
                        VoxFlowHaptics.light()
                        viewModel.deleteBackward()
                    } label: {
                        Image(systemName: "delete.left")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(VoxFlowTheme.inkPrimary)
                            .frame(width: 48, height: 46)
                            .background(studioSecondaryKeyBackground)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Backspace")
                }

                // Large Primary Ergonomic Tap-to-Dictate / Tap-to-Insert Studio Button
                Button {
                    viewModel.handlePrimaryMicAction()
                } label: {
                    HStack(spacing: 8) {
                        if viewModel.isProcessing {
                            ProgressView()
                                .tint(.white)
                                .scaleEffect(0.85)
                            Text("Refining…")
                                .font(.system(size: 15, weight: .semibold))
                        } else if viewModel.isRecording {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 18, weight: .semibold))
                            Text("Tap to Insert")
                                .font(.system(size: 15, weight: .semibold))
                        } else {
                            Image(systemName: "mic.fill")
                                .font(.system(size: 16, weight: .semibold))
                            Text("Tap to Dictate")
                                .font(.system(size: 15, weight: .semibold))
                        }
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 46)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(primaryButtonGradient)
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .strokeBorder(Color.white.opacity(0.22), lineWidth: 0.85)
                            )
                            .shadow(
                                color: primaryButtonFill.opacity(viewModel.isRecording ? 0.36 : 0.24),
                                radius: viewModel.isRecording ? 10 : 5,
                                x: 0,
                                y: 2
                            )
                    )
                    .scaleEffect(viewModel.isRecording && pulseRecording ? 1.016 : 1.0)
                }
                .buttonStyle(.plain)
                .disabled(viewModel.isProcessing)
                .accessibilityLabel(viewModel.isRecording ? "Stop recording and insert text" : "Tap to dictate")

                // Right secondary control: Return key
                Button {
                    VoxFlowHaptics.light()
                    viewModel.insertNewLine()
                } label: {
                    Image(systemName: "return")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(VoxFlowTheme.inkPrimary)
                        .frame(width: 48, height: 46)
                        .background(studioSecondaryKeyBackground)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Return")
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 10)
        }
    }

    private var studioSecondaryKeyBackground: some View {
        RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill(VoxFlowTheme.surfaceCard)
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(VoxFlowTheme.inkSecondary.opacity(0.15), lineWidth: 0.75)
            )
            .shadow(color: Color.black.opacity(0.08), radius: 1, x: 0, y: 1)
    }

    private func recentAppDictationPasteChip(item: DictationItem) -> some View {
        HStack(spacing: 6) {
            Button {
                viewModel.pasteRecentAppDictation()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "doc.on.clipboard.fill")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(VoxFlowTheme.successSage)

                    Text("Paste: \(item.cleanedText)")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(VoxFlowTheme.inkPrimary)
                        .lineLimit(1)
                        .truncationMode(.tail)

                    Spacer(minLength: 4)

                    Text("Insert")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(
                            Capsule()
                                .fill(
                                    LinearGradient(
                                        colors: [VoxFlowTheme.successSage, VoxFlowTheme.accentAmber],
                                        startPoint: .leading,
                                        endPoint: .trailing
                                    )
                                )
                        )
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button {
                viewModel.dismissRecentAppDictation()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(VoxFlowTheme.inkSecondary)
                    .frame(width: 22, height: 22)
                    .background(Circle().fill(VoxFlowTheme.surfaceElevated))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Dismiss recent dictation")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(
            Capsule()
                .fill(VoxFlowTheme.successSage.opacity(0.13))
                .overlay(
                    Capsule()
                        .strokeBorder(VoxFlowTheme.successSage.opacity(0.36), lineWidth: 0.9)
                )
        )
    }

    @ViewBuilder
    private var transcriptPreviewContent: some View {
        if viewModel.isRecording {
            let live = viewModel.transcriptionService.liveTranscript.trimmingCharacters(in: .whitespacesAndNewlines)
            if live.isEmpty {
                HStack(spacing: 8) {
                    Text("Listening in \(viewModel.currentLanguage.name)…")
                        .font(.system(size: 14, weight: .regular))
                        .foregroundStyle(VoxFlowTheme.inkSecondary)
                    Spacer()
                }
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    Text(live)
                        .font(.system(size: 14, weight: .regular))
                        .foregroundStyle(VoxFlowTheme.inkPrimary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 54)
            }
        } else if viewModel.isProcessing {
            Text("Polishing in \(viewModel.currentLanguage.shortLabel) (\(viewModel.selectedStyle.displayName) style)…")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(VoxFlowTheme.inkSecondary)
        } else if let error = viewModel.lastErrorMessage {
            HStack(spacing: 8) {
                Text(error)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(VoxFlowTheme.recordingCoral)
                    .lineLimit(2)
                Spacer(minLength: 4)
                Button("Retry") {
                    viewModel.retryLastDictation()
                }
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(.white)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Capsule().fill(VoxFlowTheme.recordingCoral))
                .buttonStyle(.plain)
            }
        } else {
            Text("Speak naturally in \(viewModel.currentLanguage.name) — VoxFlow removes fillers, fixes self-corrections, and formats cleanly.")
                .font(.system(size: 13, weight: .regular))
                .foregroundStyle(VoxFlowTheme.inkSecondary)
                .lineLimit(2)
        }
    }
}
