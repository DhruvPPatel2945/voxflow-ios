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

// MARK: - Card Surface Modifier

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
                    .strokeBorder(Color.inkSecondary.opacity(0.14), lineWidth: 1)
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

// MARK: - Wispr Studio Equalizer View

public struct WisprEqualizerView: View {
    public var samples: [CGFloat]
    public var isRecording: Bool
    public var isProcessing: Bool
    public var barCount: Int
    public var maxHeight: CGFloat

    public init(
        samples: [CGFloat],
        isRecording: Bool,
        isProcessing: Bool = false,
        barCount: Int = 28,
        maxHeight: CGFloat = 42
    ) {
        self.samples = samples
        self.isRecording = isRecording
        self.isProcessing = isProcessing
        self.barCount = barCount
        self.maxHeight = maxHeight
    }

    private var symmetricBars: [CGFloat] {
        let count = max(6, barCount)
        let half = count / 2
        let tail = samples.isEmpty ? Array(repeating: CGFloat(0.14), count: half) : Array(samples.suffix(half))
        let padded: [CGFloat]
        if tail.count < half {
            padded = Array(repeating: CGFloat(0.14), count: half - tail.count) + tail
        } else {
            padded = tail
        }
        return padded + padded.reversed()
    }

    public var body: some View {
        HStack(alignment: .center, spacing: 3) {
            ForEach(Array(symmetricBars.enumerated()), id: \.offset) { index, value in
                let centerDist = abs(Double(index) - Double(barCount - 1) / 2.0) / max(1.0, Double(barCount) / 2.0)
                let envelope = CGFloat(1.0 - centerDist * 0.35)
                let rawLevel = isRecording ? max(0.14, min(1.0, value * envelope)) : (isProcessing ? 0.28 : 0.14)
                Capsule(style: .continuous)
                    .fill(barColor(level: rawLevel, centerDistance: centerDist))
                    .frame(width: 3, height: max(4, rawLevel * maxHeight))
                    .animation(VoxFlowTheme.quickSpring, value: rawLevel)
            }
        }
        .frame(height: maxHeight)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(isRecording ? "Wispr live equalizer active" : "Wispr equalizer idle")
    }

    private func barColor(level: CGFloat, centerDistance: Double) -> Color {
        if isProcessing {
            return Color.accentAmber.opacity(0.75)
        }
        guard isRecording else {
            return Color.inkSecondary.opacity(0.28)
        }
        if level > 0.68 || centerDistance < 0.25 {
            return Color.recordingCoral
        }
        return Color.accentAmber
    }
}

// MARK: - Wispr Signature Voice Orb (Tap or Hold to Talk)

public struct WisprVoiceOrbButton: View {
    public var isRecording: Bool
    public var isProcessing: Bool
    public var audioLevel: Float
    public var size: CGFloat
    public var supportsHoldToTalk: Bool
    public var onTapToggle: () -> Void
    public var onHoldStart: (() -> Void)?
    public var onHoldEnd: (() -> Void)?

    @State private var pulseRing: Bool = false
    @State private var pressStartDate: Date?
    @State private var didActivateHold: Bool = false
    @State private var holdTask: Task<Void, Never>?

    public init(
        isRecording: Bool,
        isProcessing: Bool = false,
        audioLevel: Float = 0,
        size: CGFloat = 64,
        supportsHoldToTalk: Bool = true,
        onTapToggle: @escaping () -> Void,
        onHoldStart: (() -> Void)? = nil,
        onHoldEnd: (() -> Void)? = nil
    ) {
        self.isRecording = isRecording
        self.isProcessing = isProcessing
        self.audioLevel = audioLevel
        self.size = size
        self.supportsHoldToTalk = supportsHoldToTalk
        self.onTapToggle = onTapToggle
        self.onHoldStart = onHoldStart
        self.onHoldEnd = onHoldEnd
    }

    private var reactiveScale: CGFloat {
        guard isRecording else { return 1.0 }
        return 1.04 + CGFloat(min(max(audioLevel, 0), 1)) * 0.28
    }

    public var body: some View {
        ZStack {
            // Outer reactive acoustic halo
            Circle()
                .fill(
                    RadialGradient(
                        colors: [
                            (isRecording ? Color.recordingCoral : Color.accentAmber).opacity(isRecording ? 0.34 : 0.22),
                            .clear
                        ],
                        center: .center,
                        startRadius: size * 0.32,
                        endRadius: size * 0.95
                    )
                )
                .frame(width: size * 1.55, height: size * 1.55)
                .scaleEffect(isRecording ? reactiveScale : (pulseRing ? 1.06 : 0.95))
                .animation(.easeOut(duration: 0.12), value: audioLevel)

            // Crisp studio border ring
            Circle()
                .strokeBorder(
                    (isRecording ? Color.recordingCoral : Color.accentAmber).opacity(isRecording ? 0.65 : 0.35),
                    lineWidth: isRecording ? 2 : 1.5
                )
                .frame(width: size * 1.16, height: size * 1.16)
                .scaleEffect(isRecording ? (pulseRing ? 1.14 : 1.0) : 1.0)

            // Main tactile orb
            Circle()
                .fill(
                    LinearGradient(
                        colors: isRecording
                            ? [Color.recordingCoral, Color(hex: 0xDC2626)]
                            : [Color.accentAmber, Color(hex: 0xD97706)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .frame(width: size, height: size)
                .shadow(
                    color: (isRecording ? Color.recordingCoral : Color.accentAmber).opacity(0.38),
                    radius: isRecording ? 14 : 8,
                    y: 4
                )

            if isProcessing {
                ProgressView()
                    .tint(.white)
            } else if isRecording {
                Image(systemName: "checkmark")
                    .font(.system(size: size * 0.34, weight: .bold))
                    .foregroundStyle(.white)
            } else {
                Image(systemName: "waveform")
                    .font(.system(size: size * 0.38, weight: .bold))
                    .foregroundStyle(.white)
            }
        }
        .frame(width: size * 1.35, height: size * 1.35)
        .contentShape(Circle())
        .opacity(isProcessing ? 0.72 : 1.0)
        .allowsHitTesting(!isProcessing)
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in
                    guard pressStartDate == nil else { return }
                    pressStartDate = Date()
                    VoxFlowHaptics.light()

                    guard supportsHoldToTalk, onHoldStart != nil, !isRecording else { return }
                    holdTask?.cancel()
                    holdTask = Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 340_000_000)
                        guard !Task.isCancelled, pressStartDate != nil, !isRecording else { return }
                        didActivateHold = true
                        onHoldStart?()
                    }
                }
                .onEnded { _ in
                    holdTask?.cancel()
                    holdTask = nil
                    let startedHold = didActivateHold
                    pressStartDate = nil
                    didActivateHold = false

                    if startedHold {
                        onHoldEnd?()
                    } else {
                        onTapToggle()
                    }
                }
        )
        .onAppear {
            updateRingAnimation(active: isRecording)
        }
        .onDisappear {
            holdTask?.cancel()
            holdTask = nil
        }
        .onChange(of: isRecording) { _, active in
            updateRingAnimation(active: active)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(isRecording ? "Stop and insert dictation" : "Tap or hold to dictate")
    }

    private func updateRingAnimation(active: Bool) {
        if active {
            withAnimation(.easeInOut(duration: 0.95).repeatForever(autoreverses: true)) {
                pulseRing = true
            }
        } else {
            withAnimation(VoxFlowTheme.quickSpring) {
                pulseRing = false
            }
        }
    }
}
