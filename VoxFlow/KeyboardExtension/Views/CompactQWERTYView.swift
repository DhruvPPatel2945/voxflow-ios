import SwiftUI

struct CompactQWERTYView: View {
    enum KeyboardLayer: Equatable {
        case letters
        case numbers
        case symbols
    }

    enum ShiftState: Equatable {
        case off
        case shifted
        case capsLocked
    }

    let needsInputModeSwitchKey: Bool
    var returnKeyLabel: String = "return"
    let onInsertText: (String) -> Void
    let onDeleteBackward: () -> Void
    let onNewLine: () -> Void
    let onNextKeyboard: () -> Void

    @State private var layer: KeyboardLayer = .letters
    @State private var shiftState: ShiftState = .shifted
    @State private var lastShiftTapDate: Date?
    @State private var lastSpaceTapDate: Date?

    private let letterRow1 = ["q", "w", "e", "r", "t", "y", "u", "i", "o", "p"]
    private let letterRow2 = ["a", "s", "d", "f", "g", "h", "j", "k", "l"]
    private let letterRow3 = ["z", "x", "c", "v", "b", "n", "m"]

    private let numberRow1 = ["1", "2", "3", "4", "5", "6", "7", "8", "9", "0"]
    private let numberRow2 = ["-", "/", ":", ";", "(", ")", "$", "&", "@", "\""]
    private let numberRow3 = [".", ",", "?", "!", "'"]

    private let symbolRow1 = ["[", "]", "{", "}", "#", "%", "^", "*", "+", "="]
    private let symbolRow2 = ["_", "\\", "|", "~", "<", ">", "€", "£", "¥", "•"]
    private let symbolRow3 = [".", ",", "?", "!", "'"]

    private let keyHeight: CGFloat = 41
    private let rowSpacing: CGFloat = 8
    private let keySpacing: CGFloat = 5

    var body: some View {
        VStack(spacing: rowSpacing) {
            rowOne
            rowTwo
            rowThree
            rowFour
        }
        .padding(.horizontal, 5)
        .padding(.top, 7)
        .padding(.bottom, 7)
        .background(Color.clear)
    }

    // MARK: - Rows

    private var rowOne: some View {
        let keys: [String] = {
            switch layer {
            case .letters: return letterRow1
            case .numbers: return numberRow1
            case .symbols: return symbolRow1
            }
        }()

        return HStack(spacing: keySpacing) {
            ForEach(keys, id: \.self) { rawKey in
                let display = displayCharacter(for: rawKey)
                CharacterKeyButton(label: display, height: keyHeight) {
                    handleCharacterTap(display)
                }
            }
        }
    }

    private var rowTwo: some View {
        let keys: [String] = {
            switch layer {
            case .letters: return letterRow2
            case .numbers: return numberRow2
            case .symbols: return symbolRow2
            }
        }()

        return HStack(spacing: keySpacing) {
            ForEach(keys, id: \.self) { rawKey in
                let display = displayCharacter(for: rawKey)
                CharacterKeyButton(label: display, height: keyHeight) {
                    handleCharacterTap(display)
                }
            }
        }
        .padding(.horizontal, layer == .letters ? 16 : 0)
    }

    private var rowThree: some View {
        HStack(spacing: keySpacing) {
            leftModifierKey

            HStack(spacing: keySpacing) {
                let keys: [String] = {
                    switch layer {
                    case .letters: return letterRow3
                    case .numbers: return numberRow3
                    case .symbols: return symbolRow3
                    }
                }()

                ForEach(keys, id: \.self) { rawKey in
                    let display = displayCharacter(for: rawKey)
                    CharacterKeyButton(label: display, height: keyHeight) {
                        handleCharacterTap(display)
                    }
                }
            }

            RepeatingBackspaceKey(height: keyHeight) {
                onDeleteBackward()
            }
        }
    }

    private var rowFour: some View {
        HStack(spacing: keySpacing) {
            ActionKeyButton(
                title: layer == .letters ? "123" : "ABC",
                systemImage: nil,
                width: needsInputModeSwitchKey ? 44 : 52,
                height: keyHeight,
                isHighlighted: false
            ) {
                VoxFlowHaptics.light()
                withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                    layer = (layer == .letters) ? .numbers : .letters
                }
            }

            if needsInputModeSwitchKey {
                ActionKeyButton(
                    title: nil,
                    systemImage: "globe",
                    width: 40,
                    height: keyHeight,
                    isHighlighted: false
                ) {
                    VoxFlowHaptics.light()
                    onNextKeyboard()
                }
            }

            SpaceBarKey(height: keyHeight) {
                handleSpaceTap()
            }

            ActionKeyButton(
                title: returnKeyLabel,
                systemImage: nil,
                width: 78,
                height: keyHeight,
                isHighlighted: false,
                isPrimaryReturn: isAccentReturnLabel
            ) {
                VoxFlowHaptics.light()
                onNewLine()
                if layer == .letters && shiftState == .off {
                    shiftState = .shifted
                }
            }
        }
    }

    private var isAccentReturnLabel: Bool {
        let lower = returnKeyLabel.lowercased()
        return lower == "send" || lower == "search" || lower == "go" || lower == "done"
    }

    @ViewBuilder
    private var leftModifierKey: some View {
        switch layer {
        case .letters:
            ActionKeyButton(
                title: nil,
                systemImage: shiftIconName,
                width: 42,
                height: keyHeight,
                isHighlighted: shiftState != .off,
                isCapsLocked: shiftState == .capsLocked
            ) {
                handleShiftTap()
            }
        case .numbers:
            ActionKeyButton(
                title: "#+=",
                systemImage: nil,
                width: 42,
                height: keyHeight,
                isHighlighted: false
            ) {
                VoxFlowHaptics.light()
                layer = .symbols
            }
        case .symbols:
            ActionKeyButton(
                title: "123",
                systemImage: nil,
                width: 42,
                height: keyHeight,
                isHighlighted: false
            ) {
                VoxFlowHaptics.light()
                layer = .numbers
            }
        }
    }

    // MARK: - Input Logic

    private var shiftIconName: String {
        switch shiftState {
        case .off: return "shift"
        case .shifted: return "shift.fill"
        case .capsLocked: return "capslock.fill"
        }
    }

    private func displayCharacter(for rawKey: String) -> String {
        guard layer == .letters else { return rawKey }
        return shiftState == .off ? rawKey.lowercased() : rawKey.uppercased()
    }

    private func handleCharacterTap(_ text: String) {
        VoxFlowHaptics.light()
        onInsertText(text)
        lastSpaceTapDate = nil

        if layer == .letters && shiftState == .shifted {
            shiftState = .off
        } else if layer != .letters && (text == "." || text == "?" || text == "!") {
            shiftState = .shifted
        }
    }

    private func handleShiftTap() {
        VoxFlowHaptics.light()
        let now = Date()

        switch shiftState {
        case .off:
            shiftState = .shifted
            lastShiftTapDate = now
        case .shifted:
            if let previous = lastShiftTapDate, now.timeIntervalSince(previous) < 0.35 {
                shiftState = .capsLocked
                lastShiftTapDate = nil
            } else {
                shiftState = .off
                lastShiftTapDate = nil
            }
        case .capsLocked:
            shiftState = .off
            lastShiftTapDate = nil
        }
    }

    private func handleSpaceTap() {
        VoxFlowHaptics.light()
        let now = Date()
        if let previous = lastSpaceTapDate, now.timeIntervalSince(previous) < 0.32 {
            onDeleteBackward()
            onInsertText(". ")
            lastSpaceTapDate = nil
            if layer == .letters && shiftState == .off {
                shiftState = .shifted
            }
        } else {
            onInsertText(" ")
            lastSpaceTapDate = now
        }

        if layer != .letters {
            layer = .letters
        }
    }
}

// MARK: - Liquid Studio Key Components

private struct CharacterKeyButton: View {
    let label: String
    let height: CGFloat
    let action: () -> Void

    @State private var isPressed = false

    var body: some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: 20, weight: .regular, design: .rounded))
                .foregroundStyle(VoxFlowTheme.inkPrimary)
                .frame(maxWidth: .infinity)
                .frame(height: height)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(isPressed ? VoxFlowTheme.surfaceElevated : VoxFlowTheme.surfaceCard)
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(
                                    isPressed
                                        ? VoxFlowTheme.accentAmber.opacity(0.32)
                                        : VoxFlowTheme.inkSecondary.opacity(0.14),
                                    lineWidth: 0.75
                                )
                        )
                        .shadow(
                            color: Color.black.opacity(isPressed ? 0.05 : 0.13),
                            radius: isPressed ? 0.5 : 1.2,
                            x: 0,
                            y: isPressed ? 0.4 : 1.2
                        )
                )
        }
        .buttonStyle(TactileKeyButtonStyle(isPressed: $isPressed))
        .accessibilityLabel(label)
    }
}

private struct ActionKeyButton: View {
    let title: String?
    let systemImage: String?
    let width: CGFloat
    let height: CGFloat
    let isHighlighted: Bool
    var isCapsLocked: Bool = false
    var isPrimaryReturn: Bool = false
    let action: () -> Void

    @State private var isPressed = false

    var body: some View {
        Button(action: action) {
            Group {
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(.system(size: 16, weight: .medium))
                } else if let title {
                    Text(title)
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                }
            }
            .foregroundStyle(foregroundColor)
            .frame(width: width, height: height)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(backgroundColor)
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(borderColor, lineWidth: 0.75)
                    )
                    .shadow(
                        color: shadowColor,
                        radius: isPressed ? 0.5 : 1.2,
                        x: 0,
                        y: isPressed ? 0.4 : 1.2
                    )
            )
        }
        .buttonStyle(TactileKeyButtonStyle(isPressed: $isPressed))
    }

    private var foregroundColor: Color {
        if isCapsLocked || isPrimaryReturn {
            return .white
        }
        return VoxFlowTheme.inkPrimary
    }

    private var backgroundColor: Color {
        if isCapsLocked || isPrimaryReturn {
            return isPressed ? VoxFlowTheme.accentAmber.opacity(0.84) : VoxFlowTheme.accentAmber
        }
        if isHighlighted {
            return VoxFlowTheme.surfaceCard
        }
        return isPressed ? VoxFlowTheme.surfaceCard : VoxFlowTheme.surfaceElevated
    }

    private var borderColor: Color {
        if isCapsLocked || isPrimaryReturn {
            return Color.white.opacity(0.24)
        }
        return VoxFlowTheme.inkSecondary.opacity(isPressed ? 0.24 : 0.14)
    }

    private var shadowColor: Color {
        if isCapsLocked || isPrimaryReturn {
            return VoxFlowTheme.accentAmber.opacity(isPressed ? 0.14 : 0.26)
        }
        return Color.black.opacity(isPressed ? 0.05 : 0.12)
    }
}

private struct SpaceBarKey: View {
    let height: CGFloat
    let action: () -> Void

    @State private var isPressed = false

    var body: some View {
        Button(action: action) {
            Text("VoxFlow")
                .font(.system(size: 13, weight: .medium, design: .rounded))
                .tracking(0.35)
                .foregroundStyle(VoxFlowTheme.inkSecondary)
                .frame(maxWidth: .infinity)
                .frame(height: height)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(isPressed ? VoxFlowTheme.surfaceElevated : VoxFlowTheme.surfaceCard)
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(
                                    isPressed
                                        ? VoxFlowTheme.accentAmber.opacity(0.28)
                                        : VoxFlowTheme.inkSecondary.opacity(0.14),
                                    lineWidth: 0.75
                                )
                        )
                        .shadow(
                            color: Color.black.opacity(isPressed ? 0.05 : 0.13),
                            radius: isPressed ? 0.5 : 1.2,
                            x: 0,
                            y: isPressed ? 0.4 : 1.2
                        )
                )
        }
        .buttonStyle(TactileKeyButtonStyle(isPressed: $isPressed))
        .accessibilityLabel("Space")
    }
}

private struct RepeatingBackspaceKey: View {
    let height: CGFloat
    let onDelete: () -> Void

    @State private var isPressed = false
    @State private var repeatTimer: Timer?
    @State private var initialDelayWorkItem: DispatchWorkItem?

    var body: some View {
        Image(systemName: isPressed ? "delete.left.fill" : "delete.left")
            .font(.system(size: 17, weight: .medium))
            .foregroundStyle(VoxFlowTheme.inkPrimary)
            .frame(width: 42, height: height)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isPressed ? VoxFlowTheme.surfaceCard : VoxFlowTheme.surfaceElevated)
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(
                                isPressed
                                    ? VoxFlowTheme.accentAmber.opacity(0.3)
                                    : VoxFlowTheme.inkSecondary.opacity(0.14),
                                lineWidth: 0.75
                            )
                    )
                    .shadow(
                        color: Color.black.opacity(isPressed ? 0.05 : 0.12),
                        radius: isPressed ? 0.5 : 1.2,
                        x: 0,
                        y: isPressed ? 0.4 : 1.2
                    )
            )
            .scaleEffect(isPressed ? 0.95 : 1.0)
            .animation(.spring(response: 0.16, dampingFraction: 0.8), value: isPressed)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in
                        guard !isPressed else { return }
                        isPressed = true
                        VoxFlowHaptics.light()
                        onDelete()
                        startContinuousDelete()
                    }
                    .onEnded { _ in
                        stopContinuousDelete()
                    }
            )
            .onDisappear {
                stopContinuousDelete()
            }
            .accessibilityLabel("Delete")
            .accessibilityAddTraits(.isButton)
    }

    private func startContinuousDelete() {
        cancelTimers()
        let workItem = DispatchWorkItem {
            Task { @MainActor in
                repeatTimer = Timer.scheduledTimer(withTimeInterval: 0.085, repeats: true) { _ in
                    Task { @MainActor in
                        VoxFlowHaptics.light()
                        onDelete()
                    }
                }
            }
        }
        initialDelayWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.38, execute: workItem)
    }

    private func stopContinuousDelete() {
        isPressed = false
        cancelTimers()
    }

    private func cancelTimers() {
        initialDelayWorkItem?.cancel()
        initialDelayWorkItem = nil
        repeatTimer?.invalidate()
        repeatTimer = nil
    }
}

private struct TactileKeyButtonStyle: ButtonStyle {
    @Binding var isPressed: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.95 : 1.0)
            .animation(.spring(response: 0.16, dampingFraction: 0.8), value: configuration.isPressed)
            .onChange(of: configuration.isPressed) { _, pressed in
                isPressed = pressed
            }
    }
}
