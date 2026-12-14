import SwiftUI
import UIKit

struct OnboardingView: View {
    @EnvironmentObject private var store: AppGroupStore
    @Environment(\.scenePhase) private var scenePhase

    @State private var currentStep: Int = 0
    @State private var micGranted: Bool = false
    @State private var speechGranted: Bool = false
    @State private var isRequestingPermissions: Bool = false
    @State private var practiceText: String = ""
    @FocusState private var isPracticeFocused: Bool

    private let totalSteps = 4

    private var localizedPracticePlaceholder: String {
        switch store.settings.languageCode {
        case "en-IN-hinglish":
            return "Try saying: \"Yaar kal office mein milte hain actually 4 baje, meeting ke liye slides ready kar lena.\""
        case "en-IN-gujlish":
            return "Try saying: \"Um bhai kem cho, aaje meeting 5 vage nahi 6 vage rakhiye.\""
        default:
            return "Try saying: \"Um, hey Sarah, actually let's move the design review to Thursday at 3 PM, first send the slides, second confirm the room.\""
        }
    }

    var body: some View {
        ZStack {
            Color.canvasBackground
                .ignoresSafeArea()

            VStack(spacing: 0) {
                headerBar

                TabView(selection: $currentStep) {
                    welcomeStep.tag(0)
                    permissionsStep.tag(1)
                    keyboardSetupStep.tag(2)
                    tryLiveStep.tag(3)
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                .animation(VoxFlowTheme.springAnimation, value: currentStep)

                footerControls
            }
        }
        .onAppear {
            refreshPermissionStatus()
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active {
                refreshPermissionStatus()
            }
        }
    }

    // MARK: - Header

    private var headerBar: some View {
        HStack {
            HStack(spacing: 6) {
                ForEach(0..<totalSteps, id: \.self) { index in
                    Capsule()
                        .fill(index == currentStep ? Color.inkPrimary : Color.inkSecondary.opacity(0.22))
                        .frame(width: index == currentStep ? 24 : 7, height: 5)
                        .animation(VoxFlowTheme.springAnimation, value: currentStep)
                }
            }

            Spacer()

            Button("Skip") {
                completeOnboarding()
            }
            .font(.subheadline.weight(.medium))
            .foregroundStyle(Color.inkSecondary)
        }
        .padding(.horizontal, 24)
        .padding(.top, 16)
        .padding(.bottom, 8)
    }

    // MARK: - Step 1: Welcome + Starting Language Mode

    private var welcomeStep: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 12) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .fill(Color.inkPrimary)
                            .frame(width: 58, height: 58)
                        Image(systemName: "waveform")
                            .font(.system(size: 26, weight: .semibold))
                            .foregroundStyle(Color.canvasBackground)
                    }

                    Text("Welcome to VoxFlow")
                        .font(.system(size: 30, weight: .bold))
                        .foregroundStyle(Color.inkPrimary)

                    Text("Speak naturally in English, Hinglish, or Gujlish anywhere on iPhone. VoxFlow turns raw speech into clean, ready-to-send writing.")
                        .font(.body)
                        .foregroundStyle(Color.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                VStack(alignment: .leading, spacing: 10) {
                    Text("Starting Language")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.inkSecondary)

                    QuickLanguagePillBar(
                        selectedLanguageCode: store.settings.languageCode,
                        compact: false
                    ) { option in
                        var updated = store.settings
                        updated.languageCode = option.id
                        store.saveSettings(updated)
                        VoxFlowHaptics.light()
                    }

                    Text("Switch between English, Hinglish, Gujlish, and 40+ languages anytime.")
                        .font(.caption)
                        .foregroundStyle(Color.inkSecondary)
                }
                .padding(16)
                .background(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(Color.surfaceCard)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(Color.inkSecondary.opacity(0.10), lineWidth: 0.75)
                )

                VStack(spacing: 10) {
                    featureCard(
                        icon: "keyboard",
                        title: "System-Wide Voice Keyboard",
                        subtitle: "Dictate directly into Messages, WhatsApp, Mail, and every iOS app."
                    )
                    featureCard(
                        icon: "text.alignleft",
                        title: "Auto-Cleaned & Multilingual",
                        subtitle: "Removes fillers, resolves mid-sentence corrections, and polishes English, Hinglish, and Gujlish."
                    )
                    featureCard(
                        icon: "person.2",
                        title: "Meeting Notetaker",
                        subtitle: "Record live transcripts, bookmark key moments, and extract action items locally."
                    )
                    featureCard(
                        icon: "lock.shield",
                        title: "Private & On-Device",
                        subtitle: "Your dictionary, snippets, and history stay on your device."
                    )
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 16)
        }
    }

    // MARK: - Step 2: Permissions

    private var permissionsStep: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Step 2 of 4")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.inkSecondary)

                    Text("Enable Voice Access")
                        .font(.system(size: 28, weight: .bold))
                        .foregroundStyle(Color.inkPrimary)

                    Text("VoxFlow needs Microphone and Speech Recognition permissions so dictation works reliably.")
                        .font(.body)
                        .foregroundStyle(Color.inkSecondary)
                }

                VStack(spacing: 12) {
                    permissionRow(
                        icon: "mic",
                        title: "Microphone Access",
                        subtitle: micGranted ? "Ready for dictation." : "Captures your voice for dictation, notes, and meetings.",
                        granted: micGranted
                    ) {
                        if !micGranted { requestAllPermissions() }
                    }
                    permissionRow(
                        icon: "waveform",
                        title: "Speech Recognition",
                        subtitle: speechGranted ? "Ready for English, Hinglish, and Gujlish." : "Converts spoken words into clean text.",
                        granted: speechGranted
                    ) {
                        if !speechGranted { requestAllPermissions() }
                    }
                }

                Button {
                    requestAllPermissions()
                } label: {
                    HStack(spacing: 10) {
                        if isRequestingPermissions {
                            ProgressView()
                                .tint(Color.canvasBackground)
                        } else {
                            Image(systemName: (micGranted && speechGranted) ? "checkmark.circle.fill" : "mic.fill")
                        }
                        Text((micGranted && speechGranted) ? "Permissions Verified" : "Allow Microphone & Speech")
                            .fontWeight(.semibold)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 15)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(Color.inkPrimary)
                    )
                    .foregroundStyle(Color.canvasBackground)
                }
                .buttonStyle(.plain)
                .disabled(isRequestingPermissions)

                if !(micGranted && speechGranted) {
                    Button {
                        openIOSSettings()
                    } label: {
                        Label("Open iOS Settings", systemImage: "arrow.up.right.square")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(Color.inkSecondary)
                            .frame(maxWidth: .infinity)
                    }
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 16)
        }
    }

    // MARK: - Step 3: Keyboard Setup

    private var keyboardSetupStep: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Step 3 of 4")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.inkSecondary)

                    Text("Add VoxFlow Keyboard")
                        .font(.system(size: 28, weight: .bold))
                        .foregroundStyle(Color.inkPrimary)

                    Text("Enable the VoxFlow keyboard once in iOS Settings to dictate in any app.")
                        .font(.body)
                        .foregroundStyle(Color.inkSecondary)
                }

                VStack(alignment: .leading, spacing: 14) {
                    setupNumberedRow(number: 1, text: "Tap **Open iOS Settings** below.")
                    setupNumberedRow(number: 2, text: "Go to **General → Keyboard → Keyboards** (or **Keyboards** in VoxFlow Settings).")
                    setupNumberedRow(number: 3, text: "Tap **Add New Keyboard…** and select **VoxFlow**.")
                    setupNumberedRow(number: 4, text: "Tap **VoxFlow** and enable **Allow Full Access**.")
                }
                .padding(18)
                .background(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(Color.surfaceCard)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(Color.inkSecondary.opacity(0.10), lineWidth: 0.75)
                )

                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: "hand.raised")
                        .foregroundStyle(Color.inkPrimary)
                        .font(.body.weight(.medium))
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Why Full Access?")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Color.inkPrimary)
                        Text("iOS requires Full Access for any keyboard to connect with VoxFlow's background audio session and read your local Personal Dictionary and Snippets.")
                            .font(.caption)
                            .foregroundStyle(Color.inkSecondary)
                    }
                }
                .padding(14)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Color.surfaceElevated)
                )

                Button {
                    openIOSSettings()
                } label: {
                    Label("Open iOS Settings", systemImage: "gearshape")
                        .font(.body.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 15)
                        .background(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(Color.inkPrimary)
                        )
                        .foregroundStyle(Color.canvasBackground)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 16)
        }
    }

    // MARK: - Step 4: Try It Live

    private var tryLiveStep: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Step 4 of 4")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.inkSecondary)

                    Text("Try It Live")
                        .font(.system(size: 28, weight: .bold))
                        .foregroundStyle(Color.inkPrimary)

                    Text("Tap inside the box below, switch to the VoxFlow Keyboard using the globe key, and speak a sentence.")
                        .font(.body)
                        .foregroundStyle(Color.inkSecondary)
                }

                QuickLanguagePillBar(
                    selectedLanguageCode: store.settings.languageCode,
                    compact: true
                ) { option in
                    var updated = store.settings
                    updated.languageCode = option.id
                    store.saveSettings(updated)
                    VoxFlowHaptics.light()
                }

                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Practice")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(Color.inkSecondary)
                        Spacer()
                        if !practiceText.isEmpty {
                            Button("Clear") {
                                practiceText = ""
                            }
                            .font(.caption.weight(.medium))
                            .foregroundStyle(Color.inkSecondary)
                        }
                        if isPracticeFocused {
                            Button("Done") {
                                isPracticeFocused = false
                            }
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color.inkPrimary)
                        }
                    }

                    ZStack(alignment: .topLeading) {
                        TextEditor(text: $practiceText)
                            .focused($isPracticeFocused)
                            .frame(minHeight: 150)
                            .scrollContentBackground(.hidden)
                            .foregroundStyle(Color.inkPrimary)

                        if practiceText.isEmpty {
                            Text(localizedPracticePlaceholder)
                                .font(.body)
                                .foregroundStyle(Color.inkSecondary.opacity(0.65))
                                .padding(.top, 8)
                                .padding(.horizontal, 4)
                                .allowsHitTesting(false)
                        }
                    }
                }
                .padding(16)
                .background(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(Color.surfaceCard)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(
                            isPracticeFocused ? Color.inkPrimary : Color.inkSecondary.opacity(0.12),
                            lineWidth: isPracticeFocused ? 1.25 : 0.75
                        )
                )

                Text("You can also dictate directly inside the VoxFlow Home tab anytime.")
                    .font(.caption)
                    .foregroundStyle(Color.inkSecondary)
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 16)
        }
    }

    // MARK: - Footer

    private var footerControls: some View {
        HStack(spacing: 12) {
            if currentStep > 0 {
                Button {
                    withAnimation(VoxFlowTheme.springAnimation) {
                        currentStep -= 1
                    }
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.headline)
                        .frame(width: 52, height: 52)
                        .background(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(Color.surfaceCard)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .strokeBorder(Color.inkSecondary.opacity(0.12), lineWidth: 0.75)
                        )
                        .foregroundStyle(Color.inkPrimary)
                }
                .buttonStyle(.plain)
            }

            Button {
                VoxFlowHaptics.medium()
                if currentStep < totalSteps - 1 {
                    withAnimation(VoxFlowTheme.springAnimation) {
                        currentStep += 1
                    }
                } else {
                    completeOnboarding()
                }
            } label: {
                Text(currentStep < totalSteps - 1 ? "Continue" : "Finish Setup")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(Color.inkPrimary)
                    )
                    .foregroundStyle(Color.canvasBackground)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 16)
        .background(Color.canvasBackground)
    }

    // MARK: - Helpers

    private func featureCard(icon: String, title: String, subtitle: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: icon)
                .font(.body.weight(.medium))
                .foregroundStyle(Color.inkPrimary)
                .frame(width: 36, height: 36)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color.surfaceElevated)
                )

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.inkPrimary)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(Color.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.surfaceCard)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.inkSecondary.opacity(0.10), lineWidth: 0.75)
        )
    }

    private func permissionRow(
        icon: String,
        title: String,
        subtitle: String,
        granted: Bool,
        onTap: @escaping () -> Void
    ) -> some View {
        Button(action: onTap) {
            HStack(spacing: 14) {
                Image(systemName: icon)
                    .font(.body.weight(.medium))
                    .foregroundStyle(granted ? Color.successSage : Color.inkPrimary)
                    .frame(width: 38, height: 38)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Color.surfaceElevated)
                    )

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.inkPrimary)
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(Color.inkSecondary)
                        .multilineTextAlignment(.leading)
                }

                Spacer()

                Image(systemName: granted ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(granted ? Color.successSage : Color.inkSecondary)
            }
            .padding(14)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.surfaceCard)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(
                        granted ? Color.successSage.opacity(0.35) : Color.inkSecondary.opacity(0.10),
                        lineWidth: 0.75
                    )
            )
        }
        .buttonStyle(.plain)
    }

    private func setupNumberedRow(number: Int, text: LocalizedStringKey) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text("\(number)")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color.canvasBackground)
                .frame(width: 24, height: 24)
                .background(Circle().fill(Color.inkPrimary))

            Text(text)
                .font(.subheadline)
                .foregroundStyle(Color.inkPrimary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func requestAllPermissions() {
        Task {
            isRequestingPermissions = true
            let service = SpeechTranscriptionService()
            _ = await service.requestPermissions()
            refreshPermissionStatus()
            isRequestingPermissions = false
            if micGranted && speechGranted {
                VoxFlowHaptics.success()
            } else {
                VoxFlowHaptics.warning()
            }
        }
    }

    private func refreshPermissionStatus() {
        micGranted = SpeechTranscriptionService.microphonePermissionGranted()
        speechGranted = SpeechTranscriptionService.speechPermissionGranted()
    }

    private func openIOSSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) {
            UIApplication.shared.open(url)
        }
    }

    private func completeOnboarding() {
        var updated = store.settings
        updated.hasCompletedOnboarding = true
        store.saveSettings(updated)
    }
}
