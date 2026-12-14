import SwiftUI
import UIKit

enum AppTab: Int, CaseIterable, Hashable {
    case home
    case notes
    case meetings
    case library
    case settings
}

@MainActor
final class AppNavigationState: ObservableObject {
    @Published var selectedTab: AppTab = .home
    @Published var showFlowActiveSheet: Bool = false
    @Published var showQuickDictationSheet: Bool = false
    @Published var showQuickNoteSheet: Bool = false
    @Published var showMeetingRecorderSheet: Bool = false

    func handleDeepLink(_ url: URL) {
        guard url.scheme?.lowercased() == "voxflow" else { return }
        let host = url.host?.lowercased() ?? ""
        let path = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")).lowercased()
        let route = host.isEmpty ? path : host

        switch route {
        case "session":
            selectedTab = .home
            showFlowActiveSheet = true
            Task {
                _ = await BackgroundDictationDaemon.shared.warmUpSession()
            }
        case "record", "dictate":
            selectedTab = .home
            showQuickDictationSheet = true
            Task {
                _ = await BackgroundDictationDaemon.shared.warmUpSession()
            }
        case "note", "notes":
            selectedTab = .notes
            showQuickNoteSheet = true
        case "meeting", "meetings":
            selectedTab = .meetings
            showMeetingRecorderSheet = true
        case "settings", "permissions":
            selectedTab = .settings
        default:
            selectedTab = .home
        }
    }

    func handlePendingLaunchAction() {
        guard let action = VoxFlowPendingLaunchAction.consume() else { return }
        switch action {
        case .record:
            selectedTab = .home
            showQuickDictationSheet = true
            Task {
                _ = await BackgroundDictationDaemon.shared.warmUpSession()
            }
        case .note:
            selectedTab = .notes
            showQuickNoteSheet = true
        case .meeting:
            selectedTab = .meetings
            showMeetingRecorderSheet = true
        }
    }
}

@main
struct VoxFlowApp: App {
    @StateObject private var store = AppGroupStore.shared
    @StateObject private var daemon = BackgroundDictationDaemon.shared
    @StateObject private var navState = AppNavigationState()
    @Environment(\.scenePhase) private var scenePhase

    init() {
        _ = BackgroundDictationDaemon.shared
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if store.settings.hasCompletedOnboarding {
                    MainTabView()
                } else {
                    OnboardingView()
                }
            }
            .environmentObject(store)
            .environmentObject(daemon)
            .environmentObject(navState)
            .tint(Color.inkPrimary)
            .onOpenURL { url in
                store.reloadAll()
                navState.handleDeepLink(url)
            }
            .onChange(of: scenePhase) { _, newPhase in
                if newPhase == .active {
                    store.reloadAll()
                    navState.handlePendingLaunchAction()
                    autoWarmDaemonIfEligible()
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .voxflowDeepLinkRecord)) { _ in
                navState.selectedTab = .home
                navState.showQuickDictationSheet = true
                Task {
                    _ = await daemon.warmUpSession()
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .voxflowDeepLinkNote)) { _ in
                navState.selectedTab = .notes
                navState.showQuickNoteSheet = true
            }
            .onReceive(NotificationCenter.default.publisher(for: .voxflowDeepLinkMeeting)) { _ in
                navState.selectedTab = .meetings
                navState.showMeetingRecorderSheet = true
            }
            .onAppear {
                store.reloadAll()
                navState.handlePendingLaunchAction()
                autoWarmDaemonIfEligible()
            }
            .sheet(isPresented: $navState.showFlowActiveSheet) {
                FlowActiveSheet()
                    .environmentObject(store)
                    .environmentObject(daemon)
                    .environmentObject(navState)
            }
        }
    }

    private func autoWarmDaemonIfEligible() {
        guard store.settings.autoWarmFlowOnLaunch,
              store.settings.hasCompletedOnboarding,
              SpeechTranscriptionService.microphonePermissionGranted(),
              SpeechTranscriptionService.speechPermissionGranted(),
              !daemon.isSessionWarm else {
            return
        }
        Task {
            _ = await daemon.warmUpSession()
        }
    }
}

// MARK: - Wispr-Style Flow Active Sheet (voxflow://session)

struct FlowActiveSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: AppGroupStore
    @EnvironmentObject private var daemon: BackgroundDictationDaemon
    @EnvironmentObject private var navState: AppNavigationState

    @State private var pulseActive: Bool = false
    @State private var isWarming: Bool = false

    private var isAppGroupMounted: Bool {
        DictationIPCBridge.shared.isAppGroupMounted
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                Spacer(minLength: 8)

                // Subtle status pulse indicator
                ZStack {
                    if daemon.isSessionWarm {
                        Circle()
                            .fill(Color.successSage.opacity(0.18))
                            .frame(width: 60, height: 60)
                            .scaleEffect(pulseActive ? 1.25 : 0.92)
                            .opacity(pulseActive ? 0.0 : 0.85)
                    }

                    Circle()
                        .fill(Color.surfaceElevated)
                        .frame(width: 48, height: 48)
                        .overlay(
                            Circle()
                                .strokeBorder(Color.inkSecondary.opacity(0.12), lineWidth: 1)
                        )

                    if isWarming {
                        ProgressView()
                            .controlSize(.small)
                            .tint(Color.inkPrimary)
                    } else {
                        Circle()
                            .fill(
                                !isAppGroupMounted
                                    ? Color(hex: 0xFF9F0A)
                                    : (daemon.isSessionWarm ? Color.successSage : Color.inkSecondary)
                            )
                            .frame(width: 12, height: 12)
                    }
                }
                .onAppear {
                    withAnimation(.easeOut(duration: 1.8).repeatForever(autoreverses: false)) {
                        pulseActive = true
                    }
                }

                // Minimal monochrome status card
                VStack(alignment: .leading, spacing: 12) {
                    if !isAppGroupMounted {
                        HStack(alignment: .top, spacing: 10) {
                            Circle()
                                .fill(Color(hex: 0xFF9F0A))
                                .frame(width: 8, height: 8)
                                .padding(.top, 5)
                            Text("Shared App Group not linked — enable group.com.voxflow.shared on both targets in Xcode.")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(Color.inkPrimary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(Color(hex: 0xFF9F0A).opacity(0.10))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(Color(hex: 0xFF9F0A).opacity(0.28), lineWidth: 0.75)
                        )
                    }

                    if daemon.isSessionWarm {
                        VStack(spacing: 6) {
                            Text("Flow Active — Swipe back to your app and tap the mic.")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Color.inkPrimary)
                                .multilineTextAlignment(.center)
                                .frame(maxWidth: .infinity)

                            Text("Background audio stays ready while you switch apps.")
                                .font(.caption)
                                .foregroundStyle(Color.inkSecondary)
                                .multilineTextAlignment(.center)
                                .frame(maxWidth: .infinity)
                        }
                    } else if isWarming {
                        Text("Starting Flow background audio…")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(Color.inkSecondary)
                            .frame(maxWidth: .infinity, alignment: .center)
                    } else {
                        VStack(spacing: 10) {
                            Text(daemon.lastStatusMessage ?? "Could not start Flow audio session.")
                                .font(.subheadline)
                                .foregroundStyle(Color.inkPrimary)
                                .multilineTextAlignment(.center)
                                .frame(maxWidth: .infinity)

                            Button {
                                VoxFlowHaptics.light()
                                Task {
                                    await runWarmUp()
                                }
                            } label: {
                                Text("Retry")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(Color.inkPrimary)
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 8)
                                    .background(
                                        Capsule(style: .continuous)
                                            .fill(Color.surfaceElevated)
                                    )
                                    .overlay(
                                        Capsule(style: .continuous)
                                            .strokeBorder(Color.hairlineBorder, lineWidth: 0.75)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity)
                .background(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(Color.surfaceCard)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(Color.hairlineBorder, lineWidth: 0.75)
                )
                .padding(.horizontal, 20)

                // Monochrome mic action for instant in-app dictation
                Button {
                    VoxFlowHaptics.medium()
                    dismiss()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                        navState.showQuickDictationSheet = true
                    }
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "mic.fill")
                            .font(.body.weight(.medium))
                        Text("Speak Right Here")
                            .font(.subheadline.weight(.semibold))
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
                .padding(.horizontal, 20)

                Spacer(minLength: 8)
            }
            .frame(maxWidth: .infinity)
            .background(Color.canvasBackground.ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") {
                        dismiss()
                    }
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Color.inkPrimary)
                }
            }
            .task {
                if !daemon.isSessionWarm {
                    await runWarmUp()
                }
            }
        }
        .presentationDetents([.height(390), .medium])
        .presentationDragIndicator(.visible)
    }

    private func runWarmUp() async {
        isWarming = true
        _ = await daemon.warmUpSession()
        isWarming = false
    }
}
