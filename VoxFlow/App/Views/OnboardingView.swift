import SwiftUI
import UIKit

struct OnboardingView: View {
    @EnvironmentObject private var store: AppGroupStore

    @State private var currentStep: Int = 0
    @State private var micGranted: Bool = false
    @State private var speechGranted: Bool = false
    @State private var isRequestingPermissions: Bool = false
    @State private var practiceText: String = ""
    @FocusState private var isPracticeFocused: Bool

    private let totalSteps = 4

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

    // MARK: - Step 1: Welcome

    private var welcomeStep: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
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

                    Text("Speak naturally anywhere on iPhone. VoxFlow turns messy speech into clean, structured writing—100% free and on-device.")
                        .font(.body)
                        .foregroundStyle(Color.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                VStack(alignment: .leading, spacing: 10) {
                    Text("VOICE LANGUAGE")
                        .font(.caption.weight(.bold))
                        .tracking(1.1)
                        .foregroundStyle(Color.accentAmber)

                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                        ForEach(LanguageOption.quickSelectLanguages.prefix(4)) { lang in
                            let isSelected = store.settings.languageCode.caseInsensitiveCompare(lang.id) == .orderedSame
                            Button {
                                var updated = store.settings
                                updated.languageCode = lang.id
                                store.saveSettings(updated)
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            } label: {
                                HStack(spacing: 6) {
                                    Text(lang.flag)
                                    Text(lang.shortDisplayName)
                                        .font(.subheadline.weight(.semibold))
                                        .lineLimit(1)
                                    Spacer(minLength: 0)
                                    if isSelected {
                                        Image(systemName: "checkmark.circle.fill")
                                            .foregroundStyle(Color.accentAmber)
                                    }
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 10)
                                .background(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .fill(Color.surfaceCard)
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                                .stroke(isSelected ? Color.accentAmber : Color.surfaceElevated, lineWidth: 1.5)
                                        )
                                )
                                .foregroundStyle(Color.inkPrimary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                VStack(spacing: 12) {
                    featureCard(
                        icon: "keyboard.badge.ellipsis",
                        title: "Wispr-Style Voice Keyboard",
                        subtitle: "Tap or hold the orb in Messages, WhatsApp, Slack, Mail, Notes, and every iOS app."
                    )
                    featureCard(
                        icon: "globe.asia.australia.fill",
                        title: "Gujlish, Hinglish & English",
                        subtitle: "Speak Gujarati or Hindi mixed with English and get clean Romanized text automatically."
                    )
                    featureCard(
                        icon: "sparkles",
                        title: "Auto-Cleaned & Formatted",
                        subtitle: "Removes filler words, fixes mid-sentence corrections, and matches your writing style."
                    )
                    featureCard(
                        icon: "person.2.wave.2.fill",
                        title: "In-Person Meeting Notetaker",
                        subtitle: "Record live transcripts, bookmark key moments, extract action items, and search locally."
                    )
                    featureCard(
                        icon: "lock.shield.fill",
                        title: "100% Free & Private",
                        subtitle: "No subscriptions, no paywalls, and no cloud audio uploads required."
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

                    Text("VoxFlow needs Microphone and On-Device Speech Recognition permissions to hear your voice and transcribe privately.")
                        .font(.body)
                        .foregroundStyle(Color.inkSecondary)
                }

                VStack(spacing: 12) {
                    permissionRow(
                        icon: "mic.fill",
                        title: "Microphone Access",
                        subtitle: "Captures your voice for dictation, notes, and meetings.",
                        granted: micGranted
                    )
                    permissionRow(
                        icon: "waveform.and.mic",
                        title: "Speech Recognition",
                        subtitle: "Converts audio into text using Apple's on-device engine.",
                        granted: speechGranted
                    )
                }

                Button {
                    Task {
                        isRequestingPermissions = true
                        let service = SpeechTranscriptionService()
                        _ = await service.requestPermissions()
                        refreshPermissionStatus()
                        isRequestingPermissions = false
                        let generator = UINotificationFeedbackGenerator()
                        generator.notificationOccurred(micGranted && speechGranted ? .success : .warning)
                    }
                } label: {
                    HStack(spacing: 10) {
                        if isRequestingPermissions {
                            ProgressView()
                                .tint(.white)
                        } else {
                            Image(systemName: (micGranted && speechGranted) ? "checkmark.seal.fill" : "mic.badge.plus")
                        }
                        Text((micGranted && speechGranted) ? "Permissions Granted" : "Grant Microphone & Speech Access")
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
                            Text("Try saying in Gujlish, Hinglish, or English: \"Kem cho bhai, aaje 5 vagye na wait 6 vagye meeting che, navi line, bullet send slides\"")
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
                let impact = UIImpactFeedbackGenerator(style: .medium)
                impact.impactOccurred()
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

    private func permissionRow(icon: String, title: String, subtitle: String, granted: Bool) -> some View {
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
        )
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
