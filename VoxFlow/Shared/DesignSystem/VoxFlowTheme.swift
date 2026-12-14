import SwiftUI
import UIKit

// MARK: - Tactile Studio Editorial Color Tokens

public extension Color {
    /// Light `#F8F7F4` / Dark `#0F1115`
    static let canvasBackground = Color.adaptive(light: 0xF8F7F4, dark: 0x0F1115)

    /// Light `#FFFFFF` / Dark `#181B22`
    static let surfaceCard = Color.adaptive(light: 0xFFFFFF, dark: 0x181B22)

    /// Light `#F1EFEA` / Dark `#222630`
    static let surfaceElevated = Color.adaptive(light: 0xF1EFEA, dark: 0x222630)

    /// Light `#111318` / Dark `#F5F6F8`
    static let inkPrimary = Color.adaptive(light: 0x111318, dark: 0xF5F6F8)

    /// Light `#5A6070` / Dark `#9CA3AF`
    static let inkSecondary = Color.adaptive(light: 0x5A6070, dark: 0x9CA3AF)

    /// Signal Amber `#F59E0B`
    static let accentAmber = Color(hex: 0xF59E0B)

    /// Studio Coral `#EF4444`
    static let recordingCoral = Color(hex: 0xEF4444)

    /// Success Sage `#10B981`
    static let successSage = Color(hex: 0x10B981)

    init(hex: UInt32, alpha: Double = 1.0) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: alpha)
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
    public static let recordingCoral: Color = .recordingCoral
    public static let successSage: Color = .successSage

    public static let springAnimation = Animation.spring(response: 0.32, dampingFraction: 0.78)
    public static let quickSpring = Animation.spring(response: 0.22, dampingFraction: 0.82)

    public enum Typography {
        public static let displayTitle = Font.system(.largeTitle, design: .rounded).weight(.bold)
        public static let pageTitle = Font.system(.title2, design: .rounded).weight(.bold)
        public static let sectionHeader = Font.system(.headline, design: .rounded).weight(.semibold)
        public static let cardTitle = Font.system(.subheadline, design: .rounded).weight(.semibold)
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

// MARK: - Liquid Studio Card Surface Modifier

public struct VoxFlowCardModifier: ViewModifier {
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
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(elevated ? 0.16 : 0.22),
                                Color.inkSecondary.opacity(0.14)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.75
                    )
            )
            .shadow(
                color: Color.black.opacity(elevated ? 0.08 : 0.05),
                radius: elevated ? 12 : 8,
                x: 0,
                y: elevated ? 5 : 3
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

// MARK: - Live Waveform View (24-Bar Signal Amber / Studio Coral)

public struct LiveWaveformView: View {
    public var samples: [CGFloat]
    public var isRecording: Bool
    public var barCount: Int
    public var maxHeight: CGFloat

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
            return Array(repeating: 0.12, count: target)
        }
        if samples.count >= target {
            return Array(samples.suffix(target))
        }
        let padding = Array(repeating: CGFloat(0.1), count: target - samples.count)
        return padding + samples
    }

    public var body: some View {
        HStack(alignment: .center, spacing: 3) {
            ForEach(Array(normalizedBars.enumerated()), id: \.offset) { index, value in
                let clamped = max(0.12, min(1.0, value))
                let barColor = barFillColor(at: index, level: clamped)
                Capsule(style: .continuous)
                    .fill(barColor)
                    .frame(width: 3, height: max(4, clamped * maxHeight))
                    .animation(VoxFlowTheme.quickSpring, value: clamped)
            }
        }
        .frame(height: maxHeight)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(isRecording ? "Live voice waveform active" : "Voice waveform idle")
    }

    private func barFillColor(at index: Int, level: CGFloat) -> Color {
        guard isRecording else {
            return Color.inkSecondary.opacity(0.32)
        }
        if level > 0.72 {
            return Color.recordingCoral
        }
        let progress = Double(index) / Double(max(1, barCount - 1))
        return progress > 0.65 ? Color.recordingCoral.opacity(0.9) : Color.accentAmber
    }
}

// MARK: - Recording Pulse Button

public struct RecordingPulseButton: View {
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
                        .stroke(Color.recordingCoral.opacity(0.35), lineWidth: 2)
                        .frame(width: size, height: size)
                        .scaleEffect(pulseExpanded ? 1.42 : 1.04)
                        .opacity(pulseExpanded ? 0.0 : 0.9)

                    Circle()
                        .fill(Color.recordingCoral.opacity(0.18))
                        .frame(width: size, height: size)
                        .scaleEffect(pulseExpanded ? 1.24 : 1.0)
                }

                Circle()
                    .fill(isRecording ? Color.recordingCoral : Color.accentAmber)
                    .frame(width: size, height: size)
                    .shadow(
                        color: (isRecording ? Color.recordingCoral : Color.accentAmber).opacity(0.32),
                        radius: 10,
                        y: 4
                    )

                if isProcessing {
                    ProgressView()
                        .tint(.white)
                } else if isRecording {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(Color.white)
                        .frame(width: size * 0.32, height: size * 0.32)
                } else {
                    Image(systemName: "mic.fill")
                        .font(.system(size: size * 0.38, weight: .semibold))
                        .foregroundStyle(Color.inkPrimary)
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
            withAnimation(.easeOut(duration: 1.15).repeatForever(autoreverses: false)) {
                pulseExpanded = true
            }
        } else {
            withAnimation(VoxFlowTheme.quickSpring) {
                pulseExpanded = false
            }
        }
    }
}

// MARK: - Voice Studio Orb Button (Audio-Reactive Multi-Ring Luminous Orb)

public struct VoiceStudioOrbButton: View {
    public var isRecording: Bool
    public var isProcessing: Bool
    public var audioLevel: Float
    public var size: CGFloat
    public var action: () -> Void

    @State private var ambientPulse: Bool = false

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
        guard isRecording else { return ambientPulse ? 1.08 : 1.0 }
        return 1.18 + (clampedLevel * 0.42)
    }

    private var middleRingScale: CGFloat {
        guard isRecording else { return 1.04 }
        return 1.08 + (clampedLevel * 0.24)
    }

    private var coreScale: CGFloat {
        guard isRecording else { return 1.0 }
        return 1.0 + (clampedLevel * 0.07)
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
                // Outer luminous halo ring
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [
                                (isRecording ? Color.recordingCoral : Color.accentAmber).opacity(isRecording ? 0.28 : 0.16),
                                (isRecording ? Color.recordingCoral : Color.accentAmber).opacity(0.0)
                            ],
                            center: .center,
                            startRadius: size * 0.35,
                            endRadius: size * 0.78
                        )
                    )
                    .frame(width: size * 1.48, height: size * 1.48)
                    .scaleEffect(outerRingScale)
                    .animation(VoxFlowTheme.quickSpring, value: clampedLevel)

                // Middle audio-reactive stroke ring
                Circle()
                    .strokeBorder(
                        LinearGradient(
                            colors: isRecording
                                ? [Color.recordingCoral.opacity(0.75), Color.accentAmber.opacity(0.35)]
                                : [Color.accentAmber.opacity(0.45), Color.accentAmber.opacity(0.12)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: isRecording ? 2.2 : 1.25
                    )
                    .frame(width: size * 1.14, height: size * 1.14)
                    .scaleEffect(middleRingScale)
                    .animation(VoxFlowTheme.quickSpring, value: clampedLevel)

                // Core studio orb
                Circle()
                    .fill(
                        LinearGradient(
                            colors: isRecording
                                ? [Color.recordingCoral, Color(hex: 0xDC2626)]
                                : [Color(hex: 0xFBBF24), Color.accentAmber],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: size, height: size)
                    .overlay(
                        Circle()
                            .strokeBorder(Color.white.opacity(0.32), lineWidth: 1)
                    )
                    .shadow(
                        color: (isRecording ? Color.recordingCoral : Color.accentAmber).opacity(0.42),
                        radius: isRecording ? 18 : 12,
                        x: 0,
                        y: 6
                    )
                    .scaleEffect(coreScale)
                    .animation(VoxFlowTheme.quickSpring, value: clampedLevel)

                // Center glyph
                if isProcessing {
                    ProgressView()
                        .tint(.white)
                        .scaleEffect(1.1)
                } else if isRecording {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(Color.white)
                        .frame(width: size * 0.3, height: size * 0.3)
                        .shadow(color: Color.black.opacity(0.15), radius: 2, y: 1)
                } else {
                    Image(systemName: "mic.fill")
                        .font(.system(size: size * 0.36, weight: .semibold))
                        .foregroundStyle(Color(hex: 0x111318))
                }
            }
            .frame(width: size * 1.5, height: size * 1.5)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(isProcessing)
        .animation(VoxFlowTheme.springAnimation, value: isRecording)
        .onAppear {
            withAnimation(.easeInOut(duration: 2.2).repeatForever(autoreverses: true)) {
                ambientPulse = true
            }
        }
        .accessibilityLabel(isRecording ? "Stop dictation" : "Start dictation")
    }
}

// MARK: - Quick Language Pill Bar (English · Hinglish · Gujlish)

public struct QuickLanguagePillBar: View {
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
        // Highlight "English" pill for standard English variants (excluding Hinglish/Gujlish)
        if target == "en-us" && current.hasPrefix("en-") && !current.contains("hinglish") && !current.contains("gujlish") {
            return true
        }
        return false
    }

    public var body: some View {
        HStack(spacing: compact ? 4 : 6) {
            ForEach(LanguageOption.quickModes) { option in
                let active = isSelected(option)
                Button {
                    VoxFlowHaptics.light()
                    onSelect(option)
                } label: {
                    HStack(spacing: compact ? 3 : 5) {
                        Text(option.flag)
                            .font(.system(size: compact ? 11 : 13))
                        Text(compact ? option.shortLabel : option.name)
                            .font(.system(size: compact ? 11.5 : 13, weight: active ? .semibold : .medium, design: .rounded))
                            .lineLimit(1)
                    }
                    .padding(.horizontal, compact ? 9 : 13)
                    .padding(.vertical, compact ? 5 : 7)
                    .foregroundStyle(active ? Color(hex: 0x111318) : Color.inkSecondary)
                    .background(
                        Capsule(style: .continuous)
                            .fill(active ? Color.accentAmber : Color.clear)
                    )
                    .shadow(
                        color: active ? Color.accentAmber.opacity(0.28) : Color.clear,
                        radius: 6,
                        x: 0,
                        y: 2
                    )
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Switch dictation language to \(option.name)")
                .accessibilityAddTraits(active ? .isSelected : [])
            }
        }
        .padding(compact ? 3 : 4)
        .background(
            Capsule(style: .continuous)
                .fill(Color.surfaceElevated)
        )
        .overlay(
            Capsule(style: .continuous)
                .strokeBorder(Color.inkSecondary.opacity(0.14), lineWidth: 0.75)
        )
        .animation(VoxFlowTheme.quickSpring, value: selectedLanguageCode)
    }
}
