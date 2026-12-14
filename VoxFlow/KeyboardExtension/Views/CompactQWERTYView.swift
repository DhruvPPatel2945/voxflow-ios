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

    // Native iOS 18 keyboard proportions
    private let keyHeight: CGFloat = 42
    private let rowSpacing: CGFloat = 10
    private let keySpacing: CGFloat = 6

    var body: some View {
        VStack(spacing: rowSpacing) {
            rowOne
            rowTwo
            rowThree
            rowFour
        }
        .padding(.horizontal, 4)
        .padding(.top, 8)
        .padding(.bottom, 6)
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
                withAnimation(.easeOut(duration: 0.14)) {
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
                width: 82,
                height: keyHeight,
                isHighlighted: false,
                isPrimaryReturn: isPrimaryReturnLabel
            ) {
                VoxFlowHaptics.light()
                onNewLine()
                if layer == .letters && shiftState == .off {
                    shiftState = .shifted
                }
            }
        }
    }

    private var isPrimaryReturnLabel: Bool {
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

// MARK: - Native iOS 18 Monochrome Keycap Palette

private enum NativeKeyPalette {
    static func letterFill(scheme: ColorScheme, pressed: Bool) -> Color {
        if scheme == .dark {
            return pressed ? Color(hex: 0x545456) : Color(hex: 0x3A3A3C)
        }
        return pressed ? Color(hex: 0xE5E5EA) : Color.white
    }

    static func modifierFill(scheme: ColorScheme, pressed: Bool) -> Color {
        if scheme == .dark {
            return pressed ? Color(hex: 0x48484A) : Color(hex: 0x2C2C2E)
        }
        return pressed ? Color.white : Color(hex: 0xAEB3BE)
    }

    static func primaryFill(scheme: ColorScheme, pressed: Bool) -> Color {
        if scheme == .dark {
            return pressed ? Color.white.opacity(0.82) : Color.white
        }
        return pressed ? Color(hex: 0x2C2C2E) : Color(hex: 0x111113)
    }

    static func primaryInk(scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0x111113) : Color.white
    }

    static func keyInk(scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.white : Color.black
    }

    static func keyShadow(scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.black.opacity(0.55) : Color.black.opacity(0.32)
    }
}

// MARK: - Native Keycap Components

private struct CharacterKeyButton: View {
    let label: String
    let height: CGFloat
    let action: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var isPressed = false

    var body: some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: 22, weight: .regular))
                .foregroundStyle(NativeKeyPalette.keyInk(scheme: colorScheme))
                .frame(maxWidth: .infinity)
                .frame(height: height)
                .background(
                    RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                        .fill(NativeKeyPalette.letterFill(scheme: colorScheme, pressed: isPressed))
                        .shadow(
                            color: NativeKeyPalette.keyShadow(scheme: colorScheme),
                            radius: 0,
                            x: 0,
                            y: 1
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

    @Environment(\.colorScheme) private var colorScheme
    @State private var isPressed = false

    var body: some View {
        Button(action: action) {
            Group {
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(.system(size: 16, weight: .regular))
                } else if let title {
                    Text(title)
                        .font(.system(size: 15, weight: isPrimaryReturn ? .medium : .regular))
                }
            }
            .foregroundStyle(foregroundColor)
            .frame(width: width, height: height)
            .background(
                RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                    .fill(backgroundColor)
                    .shadow(
                        color: NativeKeyPalette.keyShadow(scheme: colorScheme),
                        radius: 0,
                        x: 0,
                        y: 1
                    )
            )
        }
        .buttonStyle(TactileKeyButtonStyle(isPressed: $isPressed))
    }

    private var foregroundColor: Color {
        if isPrimaryReturn {
            return NativeKeyPalette.primaryInk(scheme: colorScheme)
        }
        if isHighlighted || isCapsLocked {
            return Color(hex: 0x111113)
        }
        return NativeKeyPalette.keyInk(scheme: colorScheme)
    }

    private var backgroundColor: Color {
        if isPrimaryReturn {
            return NativeKeyPalette.primaryFill(scheme: colorScheme, pressed: isPressed)
        }
        if isHighlighted || isCapsLocked {
            return isPressed ? Color(hex: 0xE5E5EA) : Color.white
        }
        return NativeKeyPalette.modifierFill(scheme: colorScheme, pressed: isPressed)
    }
}

private struct SpaceBarKey: View {
    let height: CGFloat
    let action: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var isPressed = false

    var body: some View {
        Button(action: action) {
            Text("space")
                .font(.system(size: 15, weight: .regular))
                .foregroundStyle(NativeKeyPalette.keyInk(scheme: colorScheme).opacity(0.85))
                .frame(maxWidth: .infinity)
                .frame(height: height)
                .background(
                    RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                        .fill(NativeKeyPalette.letterFill(scheme: colorScheme, pressed: isPressed))
                        .shadow(
                            color: NativeKeyPalette.keyShadow(scheme: colorScheme),
                            radius: 0,
                            x: 0,
                            y: 1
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

    @Environment(\.colorScheme) private var colorScheme
    @State private var isPressed = false
    @State private var repeatTimer: Timer?
    @State private var initialDelayWorkItem: DispatchWorkItem?

    var body: some View {
        Image(systemName: isPressed ? "delete.left.fill" : "delete.left")
            .font(.system(size: 17, weight: .regular))
            .foregroundStyle(NativeKeyPalette.keyInk(scheme: colorScheme))
            .frame(width: 42, height: height)
            .background(
                RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                    .fill(NativeKeyPalette.modifierFill(scheme: colorScheme, pressed: isPressed))
                    .shadow(
                        color: NativeKeyPalette.keyShadow(scheme: colorScheme),
                        radius: 0,
                        x: 0,
                        y: 1
                    )
            )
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
            .onChange(of: configuration.isPressed) { _, pressed in
                isPressed = pressed
            }
    }
}
