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
    @Published var showQuickDictationSheet: Bool = false
    @Published var showQuickNoteSheet: Bool = false
    @Published var showMeetingRecorderSheet: Bool = false
    @Published var showAddKeywordSheet: Bool = false

    func handleDeepLink(_ url: URL) {
        guard url.scheme?.lowercased() == "voxflow" else { return }
        let host = url.host?.lowercased() ?? ""
        let path = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")).lowercased()
        let route = host.isEmpty ? path : host

        switch route {
        case "record", "dictate":
            selectedTab = .home
            showQuickDictationSheet = true
        case "note", "notes":
            selectedTab = .notes
            showQuickNoteSheet = true
        case "meeting", "meetings":
            selectedTab = .meetings
            showMeetingRecorderSheet = true
        case "add-keyword", "keyword", "keywords", "dictionary":
            selectedTab = .library
            showAddKeywordSheet = true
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
    @StateObject private var navState = AppNavigationState()
    @Environment(\.scenePhase) private var scenePhase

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
            .environmentObject(navState)
            .tint(Color.accentAmber)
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
        }
    }
}
