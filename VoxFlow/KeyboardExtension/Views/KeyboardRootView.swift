import SwiftUI

struct KeyboardRootView: View {
    @ObservedObject var viewModel: KeyboardSessionViewModel
    @Environment(\.colorScheme) private var colorScheme
    @State private var pulseRecordingDot = false

    // MARK: - Native iOS Monochrome Surface Palette

    private var keyboardSurface: Color {
        if viewModel.mode == .qwerty {
            return Color.adaptive(light: 0xD1D3D9, dark: 0x1C1C1E)
        }
        return Color.adaptive(light: 0xF2F2F7, dark: 0x1C1C1E)
    }

    private var primaryActionFill: Color {
        colorScheme == .dark ? Color.white : Color(hex: 0x111113)
    }

    private var primaryActionInk: Color {
        colorScheme == .dark ? Color(hex: 0x111113) : Color.white
    }

    private var subtleControlFill: Color {
        colorScheme == .dark ? Color(hex: 0x2C2C2E) : Color(hex: 0xE5E5EA)
    }

    private var hairlineStroke: Color {
        colorScheme == .dark ? Color.white.opacity(0.09) : Color.black.opacity(0.08)
    }

    private var activeGreenDot: Color {
        Color(hex: 0x30D158)
    }

    private var recordingRedDot: Color {
        Color(hex: 0xFF3B30)
    }

    // MARK: - Body

    var body: some View {
        VStack(spacing: 0) {
            topMinimalBar

            if viewModel.activePicker == .style {
                inlineStylePicker
                    .transition(.move(edge: .top).combined(with: .opacity))
            }

            Group {
                switch viewModel.mode {
                case .voice:
                    voiceCanvasBody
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
        .background(keyboardSurface)
        .onChange(of: viewModel.isRecording) { _, recording in
            if recording {
                withAnimation(.easeInOut(duration: 0.85).repeatForever(autoreverses: true)) {
                    pulseRecordingDot = true
                }
            } else {
                withAnimation(.easeOut(duration: 0.18)) {
                    pulseRecordingDot = false
                }
            }
        }
    }

    // MARK: - Top Minimal Bar (38pt)

    private var topMinimalBar: some View {
        HStack(spacing: 8) {
            // Left: Voice <-> QWERTY toggle + compact text-only EN · Hinglish · Gujlish bar
            Button {
                viewModel.toggleMode()
            } label: {
                Image(systemName: viewModel.mode == .voice ? "keyboard" : "waveform")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(VoxFlowTheme.inkSecondary)
                    .frame(width: 30, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(viewModel.mode == .voice ? "Switch to QWERTY" : "Switch to Voice")

            QuickLanguagePillBar(
                selectedLanguageCode: viewModel.selectedLanguageCode,
                compact: true
            ) { language in
                viewModel.selectLanguage(language)
            }

            Spacer(minLength: 4)

            // Right: Optional Undo + Style Pill (+ Compact Mic in QWERTY mode)
            if viewModel.lastInsertedText != nil && !viewModel.isRecording && !viewModel.isProcessing && viewModel.mode == .voice {
                Button {
                    viewModel.undoLastDictation()
                } label: {
                    Image(systemName: "arrow.uturn.backward")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(VoxFlowTheme.inkSecondary)
                        .frame(width: 28, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Undo last insertion")
            }

            if viewModel.mode == .voice {
                Button {
                    viewModel.toggleStylePicker()
                } label: {
                    HStack(spacing: 3) {
                        Text(viewModel.selectedStyle.displayName)
                            .font(.system(size: 12, weight: .medium))
                            .lineLimit(1)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 9, weight: .semibold))
                            .rotationEffect(.degrees(viewModel.activePicker == .style ? 180 : 0))
                    }
                    .foregroundStyle(
                        viewModel.activePicker == .style ? primaryActionInk : VoxFlowTheme.inkSecondary
                    )
                    .padding(.horizontal, 9)
                    .frame(height: 26)
                    .background(
                        Capsule(style: .continuous)
                            .fill(viewModel.activePicker == .style ? primaryActionFill : subtleControlFill)
                    )
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Writing style: \(viewModel.selectedStyle.displayName)")
            } else {
                // QWERTY mode: compact monochrome Mic button on right
                Button {
                    viewModel.handlePrimaryMicAction()
                } label: {
                    ZStack(alignment: .topTrailing) {
                        Circle()
                            .fill(primaryActionFill)
                            .frame(width: 28, height: 28)
                            .overlay(
                                Image(systemName: "mic.fill")
                                    .font(.system(size: 12.5, weight: .medium))
                                    .foregroundStyle(primaryActionInk)
                            )

                        if viewModel.isFlowSessionActive {
                            Circle()
                                .fill(activeGreenDot)
                                .frame(width: 7, height: 7)
                                .overlay(
                                    Circle()
                                        .strokeBorder(keyboardSurface, lineWidth: 1.2)
                                )
                                .offset(x: 1, y: -1)
                        }
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Start voice dictation")
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 38)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(hairlineStroke)
                .frame(height: 0.5)
        }
    }

    // MARK: - Inline Style Picker (Monochrome)

    private var inlineStylePicker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(WritingStylePreset.allCases) { preset in
                    let isSelected = preset == viewModel.selectedStyle
                    Button {
                        viewModel.selectStyle(preset)
                    } label: {
                        Text(preset.displayName)
                            .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                            .foregroundStyle(isSelected ? primaryActionInk : VoxFlowTheme.inkPrimary)
                            .padding(.horizontal, 11)
                            .frame(height: 28)
                            .background(
                                Capsule(style: .continuous)
                                    .fill(isSelected ? primaryActionFill : subtleControlFill)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
        }
        .frame(height: 40)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(hairlineStroke)
                .frame(height: 0.5)
        }
    }

    // MARK: - Voice Open Canvas

    private var voiceCanvasBody: some View {
        VStack(spacing: 0) {
            if viewModel.isRecording {
                recordingCanvas
            } else if viewModel.isProcessing {
                processingCanvas
            } else {
                idleCanvas
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Idle State (Wispr Flow Minimalist Canvas)

    private var idleCanvas: some View {
        VStack(spacing: 0) {
            // Optional single sleek paste pill when returning from in-app dictation
            if let recentItem = viewModel.recentAppDictationToPaste {
                recentPastePill(item: recentItem)
                    .padding(.horizontal, 16)
                    .padding(.top, 10)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }

            Spacer(minLength: 10)

            // Centered Monochrome Mic Button (64x64)
            Button {
                viewModel.handlePrimaryMicAction()
            } label: {
                ZStack(alignment: .topTrailing) {
                    Circle()
                        .fill(primaryActionFill)
                        .frame(width: 64, height: 64)
                        .shadow(
                            color: Color.black.opacity(colorScheme == .dark ? 0.35 : 0.14),
                            radius: 10,
                            x: 0,
                            y: 4
                        )
                        .overlay(
                            Image(systemName: "mic.fill")
                                .font(.system(size: 24, weight: .medium))
                                .foregroundStyle(primaryActionInk)
                        )

                    if viewModel.isFlowSessionActive && viewModel.hasFullAccess && viewModel.hasMicrophonePermission && viewModel.hasSpeechPermission && !viewModel.isNotetakerConflict {
                        Circle()
                            .fill(activeGreenDot)
                            .frame(width: 11, height: 11)
                            .overlay(
                                Circle()
                                    .strokeBorder(keyboardSurface, lineWidth: 2)
                            )
                            .offset(x: -2, y: 2)
                    }
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(viewModel.isFlowSessionActive ? "Tap to speak" : "Tap to start Flow")

            // Quiet caption or single crisp action capsule for missing setup
            idleStatusFooter
                .padding(.top, 12)

            Spacer(minLength: 8)

            // Bottom subtle utility row
            bottomUtilityRow
        }
    }

    @ViewBuilder
    private var idleStatusFooter: some View {
        if !viewModel.hasFullAccess {
            Button {
                viewModel.openMainAppSettings()
            } label: {
                Text("Enable Full Access")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(VoxFlowTheme.inkPrimary)
                    .padding(.horizontal, 14)
                    .frame(height: 28)
                    .background(
                        Capsule(style: .continuous)
                            .fill(subtleControlFill)
                            .overlay(
                                Capsule(style: .continuous)
                                    .strokeBorder(hairlineStroke, lineWidth: 0.75)
                            )
                    )
            }
            .buttonStyle(.plain)
        } else if !viewModel.hasMicrophonePermission || !viewModel.hasSpeechPermission {
            Button {
                viewModel.openMainAppPermissions()
            } label: {
                Text("Allow Microphone")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(VoxFlowTheme.inkPrimary)
                    .padding(.horizontal, 14)
                    .frame(height: 28)
                    .background(
                        Capsule(style: .continuous)
                            .fill(subtleControlFill)
                            .overlay(
                                Capsule(style: .continuous)
                                    .strokeBorder(hairlineStroke, lineWidth: 0.75)
                            )
                    )
            }
            .buttonStyle(.plain)
        } else if viewModel.isNotetakerConflict {
            Button {
                viewModel.stopNotetakerConflict()
            } label: {
                Text("Stop Notetaker")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(VoxFlowTheme.inkPrimary)
                    .padding(.horizontal, 14)
                    .frame(height: 28)
                    .background(
                        Capsule(style: .continuous)
                            .fill(subtleControlFill)
                            .overlay(
                                Capsule(style: .continuous)
                                    .strokeBorder(hairlineStroke, lineWidth: 0.75)
                            )
                    )
            }
            .buttonStyle(.plain)
        } else if let toast = viewModel.statusToast {
            Text(toast)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(VoxFlowTheme.inkSecondary)
                .lineLimit(1)
                .transition(.opacity)
        } else {
            Text(viewModel.isFlowSessionActive ? "Tap to speak" : "Tap to start Flow")
                .font(.system(size: 12, weight: .regular))
                .foregroundStyle(VoxFlowTheme.inkSecondary)
        }
    }

    private func recentPastePill(item: DictationItem) -> some View {
        HStack(spacing: 6) {
            Button {
                viewModel.pasteRecentAppDictation()
            } label: {
                HStack(spacing: 6) {
                    Text("Paste \"\(item.cleanedText)\"")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(VoxFlowTheme.inkPrimary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button {
                viewModel.dismissRecentAppDictation()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(VoxFlowTheme.inkSecondary)
                    .frame(width: 20, height: 20)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Dismiss paste suggestion")
        }
        .padding(.leading, 12)
        .padding(.trailing, 6)
        .frame(height: 30)
        .background(
            Capsule(style: .continuous)
                .fill(subtleControlFill)
                .overlay(
                    Capsule(style: .continuous)
                        .strokeBorder(hairlineStroke, lineWidth: 0.75)
                )
        )
    }

    // MARK: - Recording State

    private var recordingCanvas: some View {
        VStack(spacing: 0) {
            // Upper area: live streaming spoken words (15pt SF Pro, auto-scrolling)
            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: false) {
                    let trimmed = viewModel.liveTranscript.trimmingCharacters(in: .whitespacesAndNewlines)
                    VStack(alignment: .leading, spacing: 0) {
                        if trimmed.isEmpty {
                            Text("Listening...")
                                .font(.system(size: 15, weight: .regular))
                                .foregroundStyle(VoxFlowTheme.inkSecondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        } else {
                            Text(trimmed)
                                .font(.system(size: 15, weight: .regular))
                                .foregroundStyle(VoxFlowTheme.inkPrimary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        Color.clear
                            .frame(height: 1)
                            .id("transcript-bottom")
                    }
                }
                .onChange(of: viewModel.liveTranscript) { _, _ in
                    withAnimation(.easeOut(duration: 0.15)) {
                        proxy.scrollTo("transcript-bottom", anchor: .bottom)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: 74)
            .padding(.horizontal, 16)
            .padding(.top, 12)

            Spacer(minLength: 6)

            // Center: minimalist monochrome waveform + subtle elapsed timer
            HStack(spacing: 10) {
                Circle()
                    .fill(recordingRedDot)
                    .frame(width: 6, height: 6)
                    .opacity(pulseRecordingDot ? 0.35 : 1.0)

                LiveWaveformView(
                    samples: viewModel.waveformSamples,
                    isRecording: true,
                    barCount: 22,
                    maxHeight: 24
                )
                .frame(height: 24)

                Text(viewModel.formattedElapsedTime)
                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                    .foregroundStyle(VoxFlowTheme.inkSecondary)
                    .monospacedDigit()
            }
            .padding(.horizontal, 16)

            Spacer(minLength: 10)

            // Bottom row: circular Cancel (xmark) on left + solid monochrome Done (checkmark) pill on right
            HStack {
                Button {
                    viewModel.cancelDictation()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(VoxFlowTheme.inkPrimary)
                        .frame(width: 40, height: 40)
                        .background(
                            Circle()
                                .fill(subtleControlFill)
                        )
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Cancel dictation")

                Spacer()

                Button {
                    viewModel.stopAndInsertDictation()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "checkmark")
                            .font(.system(size: 14, weight: .semibold))
                        Text("Done")
                            .font(.system(size: 14, weight: .semibold))
                    }
                    .foregroundStyle(primaryActionInk)
                    .padding(.horizontal, 18)
                    .frame(height: 40)
                    .background(
                        Capsule(style: .continuous)
                            .fill(primaryActionFill)
                    )
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Done and insert text")
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 12)
        }
    }

    // MARK: - Processing State

    private var processingCanvas: some View {
        VStack(spacing: 10) {
            Spacer()

            ProgressView()
                .tint(VoxFlowTheme.inkSecondary)
                .scaleEffect(1.0)

            Text("Polishing...")
                .font(.system(size: 13, weight: .regular))
                .foregroundStyle(VoxFlowTheme.inkSecondary)

            Spacer()

            bottomUtilityRow
        }
    }

    // MARK: - Bottom Subtle Utility Row (Voice Mode)

    private var bottomUtilityRow: some View {
        HStack(spacing: 10) {
            if viewModel.needsInputModeSwitchKey {
                Button {
                    VoxFlowHaptics.light()
                    viewModel.advanceToNextKeyboard()
                } label: {
                    Image(systemName: "globe")
                        .font(.system(size: 17, weight: .regular))
                        .foregroundStyle(VoxFlowTheme.inkSecondary)
                        .frame(width: 40, height: 36)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Next keyboard")
            }

            Spacer()

            Button {
                VoxFlowHaptics.light()
                viewModel.deleteBackward()
            } label: {
                Image(systemName: "delete.left")
                    .font(.system(size: 16, weight: .regular))
                    .foregroundStyle(VoxFlowTheme.inkSecondary)
                    .frame(width: 44, height: 36)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(subtleControlFill.opacity(0.65))
                    )
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Delete")

            Button {
                VoxFlowHaptics.light()
                viewModel.insertNewLine()
            } label: {
                Image(systemName: "return")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(VoxFlowTheme.inkSecondary)
                    .frame(width: 44, height: 36)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(subtleControlFill.opacity(0.65))
                    )
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Return")
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 10)
    }
}
