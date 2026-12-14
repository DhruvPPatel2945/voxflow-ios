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
            }
            .sheet(isPresented: $navState.showFlowActiveSheet) {
                FlowActiveSheet()
                    .environmentObject(store)
                    .environmentObject(daemon)
                    .environmentObject(navState)
            }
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

    var body: some View {
        NavigationStack {
            VStack(spacing: 28) {
                Spacer(minLength: 12)

                // Subtle green pulse indicator
                ZStack {
                    Circle()
                        .fill(Color.successSage.opacity(0.18))
                        .frame(width: 64, height: 64)
                        .scaleEffect(pulseActive ? 1.25 : 0.92)
                        .opacity(pulseActive ? 0.0 : 0.85)

                    Circle()
                        .fill(Color.surfaceElevated)
                        .frame(width: 52, height: 52)
                        .overlay(
                            Circle()
                                .strokeBorder(Color.inkSecondary.opacity(0.12), lineWidth: 1)
                        )

                    Circle()
                        .fill(daemon.isSessionWarm ? Color.successSage : Color.inkSecondary)
                        .frame(width: 14, height: 14)
                }
                .onAppear {
                    withAnimation(.easeOut(duration: 1.8).repeatForever(autoreverses: false)) {
                        pulseActive = true
                    }
                }

                VStack(spacing: 10) {
                    Text("Flow Keyboard Active")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(Color.inkPrimary)

                    Text("Return to your previous app to dictate — or tap below to speak right here.")
                        .font(.subheadline)
                        .foregroundStyle(Color.inkSecondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 24)
                }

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
                .padding(.horizontal, 24)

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
                    _ = await daemon.warmUpSession()
                }
            }
        }
        .presentationDetents([.height(340), .medium])
        .presentationDragIndicator(.visible)
    }
}
