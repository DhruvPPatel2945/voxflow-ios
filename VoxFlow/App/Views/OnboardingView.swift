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
                        .fill(index == currentStep ? Color.accentAmber : Color.surfaceElevated)
                        .frame(width: index == currentStep ? 28 : 8, height: 6)
                        .animation(VoxFlowTheme.springAnimation, value: currentStep)
                }
            }

            Spacer()

            Button("Skip") {
                completeOnboarding()
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Color.inkSecondary)
        }
        .padding(.horizontal, 24)
        .padding(.top, 16)
        .padding(.bottom, 8)
    }

    // MARK: - Step 1: Welcome + Starting Language Mode

    private var welcomeStep: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 12) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .fill(Color.accentAmber.opacity(0.15))
                            .frame(width: 68, height: 68)
                        Image(systemName: "waveform.circle.fill")
                            .font(.system(size: 36, weight: .semibold))
                            .foregroundStyle(Color.accentAmber)
                    }

                    Text("Welcome to VoxFlow")
                        .font(.system(size: 32, weight: .bold, design: .rounded))
                        .foregroundStyle(Color.inkPrimary)

                    Text("Speak naturally in English, Hinglish, or Gujlish anywhere on iPhone. VoxFlow turns messy speech into clean, polished writing—100% free.")
                        .font(.body)
                        .foregroundStyle(Color.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                // Preferred Starting Mode Picker
                VStack(alignment: .leading, spacing: 10) {
                    Text("CHOOSE YOUR STARTING MODE")
                        .font(.caption2.weight(.bold))
                        .tracking(1.0)
                        .foregroundStyle(Color.accentAmber)

                    QuickLanguagePillBar(
                        selectedLanguageCode: store.settings.languageCode,
                        compact: false
                    ) { option in
                        var updated = store.settings
                        updated.languageCode = option.id
                        store.saveSettings(updated)
                        VoxFlowHaptics.light()
                    }

                    Text("You can switch between English, Hinglish, Gujlish, and 40+ languages in 1 tap anytime.")
                        .font(.caption)
                        .foregroundStyle(Color.inkSecondary)
                }
                .padding(14)
                .background(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(Color.surfaceCard)
                )

                VStack(spacing: 12) {
                    featureCard(
                        icon: "keyboard.badge.ellipsis",
                        title: "System-Wide Voice Keyboard",
                        subtitle: "Dictate directly into Messages, WhatsApp, Slack, Mail, and every iOS app."
                    )
                    featureCard(
                        icon: "sparkles",
                        title: "Auto-Cleaned & Multilingual",
                        subtitle: "Removes fillers, resolves mid-sentence corrections, and polishes English, Hinglish, and Gujlish."
                    )
                    featureCard(
                        icon: "person.2.wave.2.fill",
                        title: "In-Person Meeting Notetaker",
                        subtitle: "Record live transcripts, bookmark key moments, extract action items, and search locally."
                    )
                    featureCard(
                        icon: "lock.shield.fill",
                        title: "100% Free & Private",
                        subtitle: "No subscriptions, no paywalls, and no account required."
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
                    Text("STEP 2 OF 4")
                        .font(.caption.weight(.bold))
                        .tracking(1.2)
                        .foregroundStyle(Color.accentAmber)

                    Text("Enable Voice Access")
                        .font(.system(size: 28, weight: .bold, design: .rounded))
                        .foregroundStyle(Color.inkPrimary)

                    Text("VoxFlow needs both Microphone and Speech Recognition permissions so speech detection works with zero errors.")
                        .font(.body)
                        .foregroundStyle(Color.inkSecondary)
                }

                VStack(spacing: 12) {
                    permissionRow(
                        icon: "mic.fill",
                        title: "Microphone Access",
                        subtitle: micGranted ? "Verified and ready for dictation." : "Captures your voice for dictation, notes, and meetings.",
                        granted: micGranted
                    ) {
                        if !micGranted { requestAllPermissions() }
                    }
                    permissionRow(
                        icon: "waveform.and.mic",
                        title: "Speech Recognition",
                        subtitle: speechGranted ? "Verified and ready for English, Hinglish & Gujlish." : "Converts spoken words into clean text accurately.",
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
                                .tint(.white)
                        } else {
                            Image(systemName: (micGranted && speechGranted) ? "checkmark.seal.fill" : "mic.badge.plus")
                        }
                        Text((micGranted && speechGranted) ? "Both Permissions Verified" : "Grant Microphone & Speech Access")
                            .fontWeight(.semibold)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 15)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill((micGranted && speechGranted) ? Color.successSage : Color.accentAmber)
                    )
                    .foregroundStyle(.white)
                }
                .disabled(isRequestingPermissions)

                if !(micGranted && speechGranted) {
                    Button {
                        openIOSSettings()
                    } label: {
                        Label("Open iOS Settings if Previously Denied", systemImage: "arrow.up.right.square")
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
                    Text("STEP 3 OF 4")
                        .font(.caption.weight(.bold))
                        .tracking(1.2)
                        .foregroundStyle(Color.accentAmber)

                    Text("Add VoxFlow Keyboard")
                        .font(.system(size: 28, weight: .bold, design: .rounded))
                        .foregroundStyle(Color.inkPrimary)

                    Text("Enable the VoxFlow keyboard once in iOS Settings to dictate in any app with a single tap.")
                        .font(.body)
                        .foregroundStyle(Color.inkSecondary)
                }

                VStack(alignment: .leading, spacing: 14) {
                    setupNumberedRow(number: 1, text: "Tap **Open iOS Settings** below.")
                    setupNumberedRow(number: 2, text: "Go to **General → Keyboard → Keyboards** (or tap **Keyboards** directly in VoxFlow Settings).")
                    setupNumberedRow(number: 3, text: "Tap **Add New Keyboard…** and select **VoxFlow**.")
                    setupNumberedRow(number: 4, text: "Tap **VoxFlow** and turn on **Allow Full Access**.")
                }
                .padding(18)
                .background(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(Color.surfaceCard)
                )

                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: "hand.raised.fill")
                        .foregroundStyle(Color.successSage)
                        .font(.title3)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Why Full Access?")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Color.inkPrimary)
                        Text("iOS requires Full Access for any keyboard to use the microphone and read your local Personal Dictionary and Snippets. VoxFlow never logs keystrokes or sells data.")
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
                    Label("Open iOS Settings", systemImage: "gear")
                        .font(.body.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 15)
                        .background(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(Color.inkPrimary)
                        )
                        .foregroundStyle(Color.canvasBackground)
                }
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
                    Text("STEP 4 OF 4")
                        .font(.caption.weight(.bold))
                        .tracking(1.2)
                        .foregroundStyle(Color.accentAmber)

                    Text("Try It Live")
                        .font(.system(size: 28, weight: .bold, design: .rounded))
                        .foregroundStyle(Color.inkPrimary)

                    Text("Tap inside the studio notepad below, press the globe icon (🌐) to switch to VoxFlow Keyboard, and speak a sentence.")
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
                        Label("Practice Sandbox", systemImage: "pencil.and.outline")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color.inkSecondary)
                        Spacer()
                        if !practiceText.isEmpty {
                            Button("Clear") {
                                practiceText = ""
                            }
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color.accentAmber)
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
                        .overlay(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .stroke(isPracticeFocused ? Color.accentAmber : Color.surfaceElevated, lineWidth: 1.5)
                        )
                )

                Text("You can also dictate directly inside the VoxFlow Home tab anytime—even without switching keyboards.")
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
                        .foregroundStyle(Color.inkPrimary)
                }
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
                            .fill(Color.accentAmber)
                    )
                    .foregroundStyle(.white)
            }
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 16)
        .background(Color.canvasBackground)
    }

    // MARK: - Helpers

    private func featureCard(icon: String, title: String, subtitle: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(Color.accentAmber)
                .frame(width: 36, height: 36)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color.accentAmber.opacity(0.14))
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
                    .font(.title3)
                    .foregroundStyle(granted ? Color.successSage : Color.accentAmber)
                    .frame(width: 40, height: 40)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill((granted ? Color.successSage : Color.accentAmber).opacity(0.14))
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

                Image(systemName: granted ? "checkmark.circle.fill" : "circle.dashed")
                    .font(.title3)
                    .foregroundStyle(granted ? Color.successSage : Color.inkSecondary)
            }
            .padding(14)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.surfaceCard)
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .stroke(granted ? Color.successSage.opacity(0.35) : Color.clear, lineWidth: 1.2)
                    )
            )
        }
        .buttonStyle(.plain)
    }

    private func setupNumberedRow(number: Int, text: LocalizedStringKey) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text("\(number)")
                .font(.caption.weight(.bold))
                .foregroundStyle(.white)
                .frame(width: 24, height: 24)
                .background(Circle().fill(Color.accentAmber))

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
