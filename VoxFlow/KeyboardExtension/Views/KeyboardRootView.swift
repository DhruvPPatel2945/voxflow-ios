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
        .background(VoxFlowTheme.canvasBackground)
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
            // Left controls: Globe + Mode Toggle + Style Preset Pill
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
                            .background(Circle().fill(VoxFlowTheme.surfaceElevated))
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
                        .background(Circle().fill(VoxFlowTheme.surfaceElevated))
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
                    )
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Writing Style: \(viewModel.selectedStyle.displayName)")
            }

            Spacer(minLength: 4)

            // Center: Live Recording Timer + Waveform OR Language Pill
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
                            .background(Circle().fill(VoxFlowTheme.surfaceElevated))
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
                            Label("Record in VoxFlow App", systemImage: "arrow.up.forward.app")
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
                                    .fill(VoxFlowTheme.recordingCoral.opacity(0.14))
                            )
                    }
                    .accessibilityLabel("Dictation Error Options")
                }

                primaryFlowActionButton
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 44)
        .background(VoxFlowTheme.surfaceCard)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(VoxFlowTheme.inkSecondary.opacity(0.14))
                .frame(height: 0.5)
        }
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
                    maxHeight: 18
                )
                .frame(width: 44, height: 18)
            }
            .padding(.horizontal, 8)
            .frame(height: 28)
            .background(
                Capsule()
                    .fill(VoxFlowTheme.recordingCoral.opacity(0.12))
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
            .background(Capsule().fill(VoxFlowTheme.surfaceElevated))
        } else {
            Button {
                viewModel.togglePicker(.language)
            } label: {
                HStack(spacing: 4) {
                    Text(viewModel.currentLanguage.flag)
                        .font(.system(size: 13))
                    Text(viewModel.currentLanguage.shortBadge)
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(
                            viewModel.activePicker == .language ? .white : VoxFlowTheme.inkPrimary
                        )
                        .lineLimit(1)
                }
                .padding(.horizontal, 9)
                .frame(height: 28)
                .background(
                    Capsule()
                        .fill(
                            viewModel.activePicker == .language
                                ? VoxFlowTheme.accentAmber
                                : VoxFlowTheme.surfaceElevated
                        )
                )
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Language: \(viewModel.currentLanguage.name)")
        }
    }

    private var primaryFlowActionButton: some View {
        Button {
            viewModel.handlePrimaryMicAction()
        } label: {
            ZStack {
                if viewModel.isRecording {
                    Circle()
                        .fill(VoxFlowTheme.recordingCoral.opacity(0.28))
                        .frame(width: 36, height: 36)
                        .scaleEffect(pulseRecording ? 1.18 : 0.94)
                }

                Circle()
                    .fill(primaryButtonFill)
                    .frame(width: 32, height: 32)

                if viewModel.isProcessing {
                    ProgressView()
                        .scaleEffect(0.75)
                        .tint(.white)
                } else {
                    Image(systemName: viewModel.isRecording ? "checkmark" : "mic.fill")
                        .font(.system(size: 14, weight: .bold))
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
        } else if !viewModel.hasMicrophonePermission {
            bannerRow(
                icon: "mic.slash.fill",
                tint: VoxFlowTheme.recordingCoral,
                message: "Enable Microphone access to dictate",
                actionTitle: "Enable Mic"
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
                message: "Audio restricted here — record in VoxFlow",
                actionTitle: "Open App"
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
                .minimumScaleFactor(0.85)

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
        .background(tint.opacity(0.11))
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
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
        }
        .background(VoxFlowTheme.surfaceElevated)
    }

    // MARK: - Voice Studio Body

    private var voiceStudioBody: some View {
        VStack(spacing: 8) {
            // Live Transcript / Wispr Studio Surface Card
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 6) {
                    HStack(spacing: 4) {
                        Circle()
                            .fill(viewModel.isRecording ? VoxFlowTheme.recordingCoral : VoxFlowTheme.accentAmber)
                            .frame(width: 6, height: 6)
                        Text("Wispr · \(viewModel.currentLanguage.shortDisplayName)")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(VoxFlowTheme.inkPrimary)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(VoxFlowTheme.surfaceElevated))

                    // Whisper Mode Indicator Pill
                    Button {
                        viewModel.toggleWhisperBoost()
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "ear.and.waveform")
                                .font(.system(size: 10, weight: .semibold))
                            Text(viewModel.whisperBoostEnabled ? "Whisper On" : "Whisper")
                                .font(.system(size: 10, weight: .semibold))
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
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(VoxFlowTheme.successSage)
                            .lineLimit(1)
                            .transition(.opacity)
                    }

                    Spacer(minLength: 2)

                    Button {
                        viewModel.openAddKeyword()
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "plus")
                                .font(.system(size: 9, weight: .bold))
                            Text("Keyword")
                                .font(.system(size: 10, weight: .bold))
                        }
                        .foregroundStyle(VoxFlowTheme.accentAmber)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(
                            Capsule()
                                .fill(VoxFlowTheme.accentAmber.opacity(0.14))
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Add New Keyword")
                }

                transcriptPreviewContent
                    .frame(maxWidth: .infinity, minHeight: 42, alignment: .topLeading)
            }
            .padding(10)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(VoxFlowTheme.surfaceCard)
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(
                                viewModel.isRecording
                                    ? VoxFlowTheme.recordingCoral.opacity(0.5)
                                    : VoxFlowTheme.inkSecondary.opacity(0.12),
                                lineWidth: 1
                            )
                    )
            )
            .padding(.horizontal, 10)
            .padding(.top, 6)

            // Quick Language Pills (Gujlish / Hinglish / EN) + Snippet Chips
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(LanguageOption.quickSelectLanguages.prefix(4)) { lang in
                        let isSelected = lang.id.caseInsensitiveCompare(viewModel.selectedLanguageCode) == .orderedSame
                        Button {
                            viewModel.selectLanguage(lang)
                        } label: {
                            HStack(spacing: 4) {
                                Text(lang.flag)
                                    .font(.system(size: 11))
                                Text(lang.shortDisplayName)
                                    .font(.system(size: 11, weight: .bold))
                            }
                            .foregroundStyle(isSelected ? .white : VoxFlowTheme.inkPrimary)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(
                                Capsule()
                                    .fill(isSelected ? VoxFlowTheme.inkPrimary : VoxFlowTheme.surfaceElevated)
                            )
                        }
                        .buttonStyle(.plain)
                    }

                    ForEach(viewModel.store.snippets.prefix(8)) { snippet in
                        Button {
                            viewModel.insertSnippet(snippet)
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "bolt.fill")
                                    .font(.system(size: 9, weight: .bold))
                                    .foregroundStyle(VoxFlowTheme.accentAmber)
                                Text(snippet.triggerPhrase)
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(VoxFlowTheme.inkPrimary)
                                    .lineLimit(1)
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(
                                Capsule()
                                    .fill(VoxFlowTheme.surfaceCard)
                                    .overlay(
                                        Capsule()
                                            .strokeBorder(VoxFlowTheme.inkSecondary.opacity(0.16), lineWidth: 0.75)
                                    )
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 10)
            }
            .frame(height: 28)

            // Bottom Wispr Voice Orb Studio Bar
            HStack(spacing: 10) {
                if viewModel.isRecording {
                    Button {
                        viewModel.cancelDictation()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(VoxFlowTheme.inkPrimary)
                            .frame(width: 46, height: 46)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(VoxFlowTheme.surfaceElevated)
                            )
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
                            .frame(width: 46, height: 46)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(VoxFlowTheme.surfaceElevated)
                            )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Backspace")
                }

                // Wispr Center Equalizer + Glowing Voice Orb (Tap OR Hold to Talk)
                HStack(spacing: 10) {
                    WisprEqualizerView(
                        samples: viewModel.transcriptionService.waveformSamples,
                        isRecording: viewModel.isRecording,
                        isProcessing: viewModel.isProcessing,
                        barCount: 16,
                        maxHeight: 28
                    )
                    .frame(maxWidth: .infinity)

                    WisprVoiceOrbButton(
                        isRecording: viewModel.isRecording,
                        isProcessing: viewModel.isProcessing,
                        audioLevel: viewModel.transcriptionService.audioLevel,
                        size: 46,
                        supportsHoldToTalk: true,
                        onTapToggle: {
                            viewModel.handlePrimaryMicAction()
                        },
                        onHoldStart: {
                            if !viewModel.isRecording && !viewModel.isProcessing {
                                viewModel.startDictation()
                            }
                        },
                        onHoldEnd: {
                            if viewModel.isRecording {
                                Task {
                                    await viewModel.stopAndInsertDictation()
                                }
                            }
                        }
                    )

                    Text(orbStatusCaption)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(viewModel.isRecording ? VoxFlowTheme.recordingCoral : VoxFlowTheme.inkSecondary)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .lineLimit(1)
                }
                .padding(.horizontal, 12)
                .frame(height: 58)
                .background(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(VoxFlowTheme.surfaceCard)
                        .overlay(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .strokeBorder(
                                    viewModel.isRecording
                                        ? VoxFlowTheme.recordingCoral.opacity(0.45)
                                        : VoxFlowTheme.accentAmber.opacity(0.28),
                                    lineWidth: 1
                                )
                        )
                )

                Button {
                    VoxFlowHaptics.light()
                    viewModel.insertNewLine()
                } label: {
                    Image(systemName: "return")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(VoxFlowTheme.inkPrimary)
                        .frame(width: 46, height: 46)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(VoxFlowTheme.surfaceElevated)
                        )
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Return")
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 8)
        }
    }

    private var orbStatusCaption: String {
        if viewModel.isProcessing { return "Refining…" }
        if viewModel.isRecording { return "Tap ✓ / Release" }
        return "Tap or Hold"
    }

    @ViewBuilder
    private var transcriptPreviewContent: some View {
        if viewModel.isRecording {
            let live = viewModel.transcriptionService.liveTranscript.trimmingCharacters(in: .whitespacesAndNewlines)
            if live.isEmpty {
                HStack(spacing: 8) {
                    Text("Listening in \(viewModel.currentLanguage.shortDisplayName)…")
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
                .frame(maxHeight: 48)
            }
        } else if viewModel.isProcessing {
            Text("Cleaning fillers & formatting \(viewModel.selectedStyle.displayName)…")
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
        } else if LanguageOption.isGujlish(viewModel.selectedLanguageCode) {
            Text("Speak in Gujlish or English — e.g. \"kem cho bhai, aaje meeting che\" · say \"navi line\" or \"bullet\".")
                .font(.system(size: 12.5, weight: .regular))
                .foregroundStyle(VoxFlowTheme.inkSecondary)
                .lineLimit(2)
        } else if LanguageOption.isHinglish(viewModel.selectedLanguageCode) {
            Text("Speak in Hinglish or English — e.g. \"aaj office mein meeting hai\" · say \"nayi line\" or \"bullet\".")
                .font(.system(size: 12.5, weight: .regular))
                .foregroundStyle(VoxFlowTheme.inkSecondary)
                .lineLimit(2)
        } else {
            Text("Speak naturally — VoxFlow cleans fillers, fixes corrections, and writes in your style.")
                .font(.system(size: 12.5, weight: .regular))
                .foregroundStyle(VoxFlowTheme.inkSecondary)
                .lineLimit(2)
        }
    }
}
