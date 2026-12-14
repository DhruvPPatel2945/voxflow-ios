import SwiftUI
import UIKit

// MARK: - Wispr Flow Monochrome Apple-Native Color Tokens

public extension Color {
    /// Light `#F5F5F7` / Dark `#111113`
    static let canvasBackground = Color.adaptive(light: 0xF5F5F7, dark: 0x111113)

    /// Light `#FFFFFF` / Dark `#1C1C1E`
    static let surfaceCard = Color.adaptive(light: 0xFFFFFF, dark: 0x1C1C1E)

    /// Light `#ECECEF` / Dark `#2C2C2E`
    static let surfaceElevated = Color.adaptive(light: 0xECECEF, dark: 0x2C2C2E)

    /// Light `#111113` / Dark `#F5F5F7`
    static let inkPrimary = Color.adaptive(light: 0x111113, dark: 0xF5F5F7)

    /// Light `#6E6E73` / Dark `#8E8E93`
    static let inkSecondary = Color.adaptive(light: 0x6E6E73, dark: 0x8E8E93)

    /// Primary monochrome action tint: Light `#111113` / Dark `#F5F5F7`
    static let accentAmber = Color.adaptive(light: 0x111113, dark: 0xF5F5F7)

    /// Foreground label/icon color on primary monochrome action fills: Light `#FFFFFF` / Dark `#111113`
    static let accentForeground = Color(light: 0xFFFFFF, dark: 0x111113)

    /// Subtle hairline border: Light `rgba(0,0,0,0.09)` / Dark `rgba(255,255,255,0.09)`
    static let hairlineBorder = Color(light: 0x000000, dark: 0xFFFFFF).opacity(0.09)

    /// iOS system red `#FF3B30` — used ONLY for active recording indicators
    static let recordingCoral = Color(hex: 0xFF3B30)

    /// iOS system green `#30D158` — used ONLY for active/connected status dots
    static let successSage = Color(hex: 0x30D158)

    init(hex: UInt32, alpha: Double = 1.0) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: alpha)
    }

    init(light: UInt32, dark: UInt32) {
        self = Color.adaptive(light: light, dark: dark)
    }

    static func adaptive(light: UInt32, dark: UInt32) -> Color {
        Color(
            UIColor { traits in
                let hex = traits.userInterfaceStyle == .dark ? dark : light
                return UIColor(
                    red: CGFloat((hex >> 16) & 0xFF) / 255.0,
                    green: CGFloat((hex >> 8) & 0xFF) / 255.0,
                    blue: CGFloat(hex & 0xFF) / 255.0,
                    alpha: 1.0
                )
            }
        )
    }
}

// MARK: - Theme Namespace (Motion & Typography)

public enum VoxFlowTheme {
    // Color token aliases mirroring `Color` extensions for namespace-qualified callers
    public static let canvasBackground: Color = .canvasBackground
    public static let surfaceCard: Color = .surfaceCard
    public static let surfaceElevated: Color = .surfaceElevated
    public static let inkPrimary: Color = .inkPrimary
    public static let inkSecondary: Color = .inkSecondary
    public static let accentAmber: Color = .accentAmber
    public static let accentForeground: Color = .accentForeground
    public static let hairlineBorder: Color = .hairlineBorder
    public static let recordingCoral: Color = .recordingCoral
    public static let successSage: Color = .successSage

    public static let springAnimation = Animation.spring(response: 0.30, dampingFraction: 0.82)
    public static let quickSpring = Animation.spring(response: 0.22, dampingFraction: 0.86)

    public enum Typography {
        public static let displayTitle = Font.system(.largeTitle, design: .default).weight(.bold)
        public static let pageTitle = Font.system(.title2, design: .default).weight(.semibold)
        public static let sectionHeader = Font.system(.headline, design: .default).weight(.semibold)
        public static let cardTitle = Font.system(.subheadline, design: .default).weight(.semibold)
        public static let body = Font.system(.body, design: .default)
        public static let bodySecondary = Font.system(.subheadline, design: .default)
        public static let caption = Font.system(.caption, design: .default).weight(.medium)
        public static let monoMetric = Font.system(.subheadline, design: .monospaced).weight(.semibold)
        public static let monoCaption = Font.system(.caption2, design: .monospaced).weight(.medium)
    }
}

// MARK: - Tactile Haptics

@MainActor
public enum VoxFlowHaptics {
    public static func light() {
        let generator = UIImpactFeedbackGenerator(style: .light)
        generator.prepare()
        generator.impactOccurred()
    }

    public static func medium() {
        let generator = UIImpactFeedbackGenerator(style: .medium)
        generator.prepare()
        generator.impactOccurred()
    }

    public static func success() {
        let generator = UINotificationFeedbackGenerator()
        generator.prepare()
        generator.notificationOccurred(.success)
    }

    public static func warning() {
        let generator = UINotificationFeedbackGenerator()
        generator.prepare()
        generator.notificationOccurred(.warning)
    }

    public static func error() {
        let generator = UINotificationFeedbackGenerator()
        generator.prepare()
        generator.notificationOccurred(.error)
    }
}

// MARK: - Flat Apple-Native Card Surface Modifier

public struct VoxFlowCardModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme

    public var padding: CGFloat
    public var cornerRadius: CGFloat
    public var elevated: Bool

    public init(padding: CGFloat = 16, cornerRadius: CGFloat = 16, elevated: Bool = false) {
        self.padding = padding
        self.cornerRadius = cornerRadius
        self.elevated = elevated
    }

    public func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(elevated ? Color.surfaceElevated : Color.surfaceCard)
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(Color.hairlineBorder, lineWidth: 0.5)
            )
            .shadow(
                color: colorScheme == .light
                    ? Color.black.opacity(elevated ? 0.06 : 0.04)
                    : Color.clear,
                radius: elevated ? 10 : 6,
                x: 0,
                y: elevated ? 4 : 2
            )
    }
}

public extension View {
    func voxFlowCard(
        padding: CGFloat = 16,
        cornerRadius: CGFloat = 16,
        elevated: Bool = false
    ) -> some View {
        modifier(VoxFlowCardModifier(padding: padding, cornerRadius: cornerRadius, elevated: elevated))
    }
}

// MARK: - Live Waveform View (Minimalist Monochrome Capsules)

public struct LiveWaveformView: View {
    public var samples: [CGFloat]
    public var isRecording: Bool
    public var barCount: Int
    public var maxHeight: CGFloat

    @State private var idleBreath: Bool = false

    public init(
        samples: [CGFloat],
        isRecording: Bool,
        barCount: Int = 24,
        maxHeight: CGFloat = 36
    ) {
        self.samples = samples
        self.isRecording = isRecording
        self.barCount = barCount
        self.maxHeight = maxHeight
    }

    private var normalizedBars: [CGFloat] {
        let target = max(1, barCount)
        if samples.isEmpty {
            return Array(repeating: 0.14, count: target)
        }
        if samples.count >= target {
            return Array(samples.suffix(target))
        }
        let padding = Array(repeating: CGFloat(0.12), count: target - samples.count)
        return padding + samples
    }

    public var body: some View {
        HStack(alignment: .center, spacing: 3) {
            ForEach(Array(normalizedBars.enumerated()), id: \.offset) { index, value in
                let clamped = max(0.12, min(1.0, value))
                let idleScale: CGFloat = isRecording ? 1.0 : (idleBreath ? 1.15 : 0.85)
                let barHeight = max(4, clamped * maxHeight * idleScale)

                Capsule(style: .continuous)
                    .fill(barFillColor(level: clamped, index: index))
                    .frame(width: 2.75, height: min(maxHeight, barHeight))
                    .animation(VoxFlowTheme.quickSpring, value: clamped)
            }
        }
        .frame(height: maxHeight)
        .onAppear {
            withAnimation(.easeInOut(duration: 2.0).repeatForever(autoreverses: true)) {
                idleBreath = true
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(isRecording ? "Live voice waveform active" : "Voice waveform idle")
    }

    private func barFillColor(level: CGFloat, index: Int) -> Color {
        guard isRecording else {
            return Color.inkSecondary.opacity(0.28)
        }
        let intensity = 0.55 + Double(level) * 0.45
        return Color.inkPrimary.opacity(min(1.0, intensity))
    }
}

// MARK: - Recording Pulse Button (Monochrome Idle / Soft Red Recording)

public struct RecordingPulseButton: View {
    @Environment(\.colorScheme) private var colorScheme

    public var isRecording: Bool
    public var isProcessing: Bool
    public var size: CGFloat
    public var action: () -> Void

    @State private var pulseExpanded: Bool = false

    public init(
        isRecording: Bool,
        isProcessing: Bool = false,
        size: CGFloat = 68,
        action: @escaping () -> Void
    ) {
        self.isRecording = isRecording
        self.isProcessing = isProcessing
        self.size = size
        self.action = action
    }

    public var body: some View {
        Button {
            if isRecording {
                VoxFlowHaptics.light()
            } else {
                VoxFlowHaptics.medium()
            }
            action()
        } label: {
            ZStack {
                if isRecording {
                    Circle()
                        .stroke(Color.recordingCoral.opacity(0.28), lineWidth: 1.5)
                        .frame(width: size, height: size)
                        .scaleEffect(pulseExpanded ? 1.38 : 1.06)
                        .opacity(pulseExpanded ? 0.0 : 0.85)

                    Circle()
                        .fill(Color.recordingCoral.opacity(0.14))
                        .frame(width: size, height: size)
                        .scaleEffect(pulseExpanded ? 1.20 : 1.04)
                }

                Circle()
                    .fill(isRecording ? Color.recordingCoral : Color.accentAmber)
                    .frame(width: size, height: size)
                    .shadow(
                        color: colorScheme == .light
                            ? Color.black.opacity(0.12)
                            : Color.clear,
                        radius: 8,
                        y: 3
                    )

                if isProcessing {
                    ProgressView()
                        .tint(isRecording ? .white : Color.accentForeground)
                } else if isRecording {
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(Color.white)
                        .frame(width: size * 0.30, height: size * 0.30)
                } else {
                    Image(systemName: "mic.fill")
                        .font(.system(size: size * 0.36, weight: .medium))
                        .foregroundStyle(Color.accentForeground)
                }
            }
        }
        .buttonStyle(.plain)
        .disabled(isProcessing)
        .animation(VoxFlowTheme.springAnimation, value: isRecording)
        .onAppear {
            updatePulseAnimation(active: isRecording)
        }
        .onChange(of: isRecording) { _, active in
            updatePulseAnimation(active: active)
        }
        .accessibilityLabel(isRecording ? "Stop recording" : "Start recording")
    }

    private func updatePulseAnimation(active: Bool) {
        if active {
            pulseExpanded = false
            withAnimation(.easeOut(duration: 1.25).repeatForever(autoreverses: false)) {
                pulseExpanded = true
            }
        } else {
            withAnimation(VoxFlowTheme.quickSpring) {
                pulseExpanded = false
            }
        }
    }
}

// MARK: - Voice Studio Orb Button (Wispr-Style Minimal Circular Button)

public struct VoiceStudioOrbButton: View {
    @Environment(\.colorScheme) private var colorScheme

    public var isRecording: Bool
    public var isProcessing: Bool
    public var audioLevel: Float
    public var size: CGFloat
    public var action: () -> Void

    @State private var breathingRing: Bool = false

    public init(
        isRecording: Bool,
        isProcessing: Bool = false,
        audioLevel: Float = 0.0,
        size: CGFloat = 84,
        action: @escaping () -> Void
    ) {
        self.isRecording = isRecording
        self.isProcessing = isProcessing
        self.audioLevel = audioLevel
        self.size = size
        self.action = action
    }

    private var clampedLevel: CGFloat {
        CGFloat(min(max(audioLevel, 0.0), 1.0))
    }

    private var outerRingScale: CGFloat {
        guard isRecording else { return breathingRing ? 1.05 : 1.0 }
        return 1.14 + (clampedLevel * 0.28)
    }

    private var innerRingScale: CGFloat {
        guard isRecording else { return 1.0 }
        return 1.06 + (clampedLevel * 0.14)
    }

    public var body: some View {
        Button {
            if isRecording {
                VoxFlowHaptics.light()
            } else {
                VoxFlowHaptics.medium()
            }
            action()
        } label: {
            ZStack {
                if isRecording {
                    // Concentric soft red outer ring (audio-reactive)
                    Circle()
                        .fill(Color.recordingCoral.opacity(0.10))
                        .frame(width: size * 1.28, height: size * 1.28)
                        .scaleEffect(outerRingScale)
                        .animation(VoxFlowTheme.quickSpring, value: clampedLevel)

                    // Concentric soft red inner ring
                    Circle()
                        .strokeBorder(Color.recordingCoral.opacity(0.32), lineWidth: 1.5)
                        .frame(width: size * 1.12, height: size * 1.12)
                        .scaleEffect(innerRingScale)
                        .animation(VoxFlowTheme.quickSpring, value: clampedLevel)
                } else {
                    // Calm hairline framing ring in idle state
                    Circle()
                        .strokeBorder(Color.hairlineBorder, lineWidth: 1.0)
                        .frame(width: size * 1.14, height: size * 1.14)
                        .scaleEffect(outerRingScale)
                }

                // Core solid monochrome circle (red only while actively recording)
                Circle()
                    .fill(isRecording ? Color.recordingCoral : Color.accentAmber)
                    .frame(width: size, height: size)
                    .shadow(
                        color: colorScheme == .light
                            ? Color.black.opacity(isRecording ? 0.16 : 0.14)
                            : Color.clear,
                        radius: isRecording ? 12 : 10,
                        x: 0,
                        y: 4
                    )

                // Center glyph
                if isProcessing {
                    ProgressView()
                        .tint(isRecording ? .white : Color.accentForeground)
                        .scaleEffect(1.05)
                } else if isRecording {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(Color.white)
                        .frame(width: size * 0.28, height: size * 0.28)
                } else {
                    Image(systemName: "mic.fill")
                        .font(.system(size: size * 0.34, weight: .medium))
                        .foregroundStyle(Color.accentForeground)
                }
            }
            .frame(width: size * 1.44, height: size * 1.44)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(isProcessing)
        .animation(VoxFlowTheme.springAnimation, value: isRecording)
        .onAppear {
            withAnimation(.easeInOut(duration: 2.4).repeatForever(autoreverses: true)) {
                breathingRing = true
            }
        }
        .accessibilityLabel(isRecording ? "Stop dictation" : "Start dictation")
    }
}

// MARK: - Quick Language Pill Bar (Whisper-Quiet Segmented Control · Text Only)

public struct QuickLanguagePillBar: View {
    @Environment(\.colorScheme) private var colorScheme

    public var selectedLanguageCode: String
    public var compact: Bool
    public var onSelect: (LanguageOption) -> Void

    public init(
        selectedLanguageCode: String,
        compact: Bool = false,
        onSelect: @escaping (LanguageOption) -> Void
    ) {
        self.selectedLanguageCode = selectedLanguageCode
        self.compact = compact
        self.onSelect = onSelect
    }

    private func isSelected(_ option: LanguageOption) -> Bool {
        let current = selectedLanguageCode.replacingOccurrences(of: "_", with: "-").lowercased()
        let target = option.id.replacingOccurrences(of: "_", with: "-").lowercased()
        if current == target {
            return true
        }
        // Highlight "EN" pill for standard English variants (excluding Hinglish/Gujlish)
        if target == "en-us" && current.hasPrefix("en-") && !current.contains("hinglish") && !current.contains("gujlish") {
            return true
        }
        return false
    }

    private func segmentLabel(for option: LanguageOption) -> String {
        let normalized = option.id.replacingOccurrences(of: "_", with: "-").lowercased()
        switch normalized {
        case "en-us":
            return "EN"
        case "en-in-hinglish":
            return "Hinglish"
        case "en-in-gujlish":
            return "Gujlish"
        default:
            return option.shortLabel
        }
    }

    private var activePillFill: Color {
        Color(light: 0xFFFFFF, dark: 0x3A3A3C)
    }

    public var body: some View {
        HStack(spacing: compact ? 2 : 4) {
            ForEach(LanguageOption.quickModes) { option in
                let active = isSelected(option)
                Button {
                    VoxFlowHaptics.light()
                    onSelect(option)
                } label: {
                    Text(segmentLabel(for: option))
                        .font(.system(size: compact ? 12 : 13, weight: active ? .semibold : .medium, design: .default))
                        .lineLimit(1)
                        .padding(.horizontal, compact ? 11 : 14)
                        .padding(.vertical, compact ? 5 : 6.5)
                        .foregroundStyle(active ? Color.inkPrimary : Color.inkSecondary)
                        .background(
                            Capsule(style: .continuous)
                                .fill(active ? activePillFill : Color.clear)
                        )
                        .shadow(
                            color: active && colorScheme == .light
                                ? Color.black.opacity(0.08)
                                : Color.clear,
                            radius: 3,
                            x: 0,
                            y: 1
                        )
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Switch dictation language to \(option.name)")
                .accessibilityAddTraits(active ? .isSelected : [])
            }
        }
        .padding(compact ? 3 : 3.5)
        .background(
            Capsule(style: .continuous)
                .fill(Color.surfaceElevated)
        )
        .overlay(
            Capsule(style: .continuous)
                .strokeBorder(Color.hairlineBorder, lineWidth: 0.5)
        )
        .animation(VoxFlowTheme.quickSpring, value: selectedLanguageCode)
    }
}
