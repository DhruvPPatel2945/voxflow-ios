import SwiftUI
import UIKit

struct MainTabView: View {
    @EnvironmentObject private var store: AppGroupStore
    @EnvironmentObject private var daemon: BackgroundDictationDaemon
    @EnvironmentObject private var navState: AppNavigationState

    init() {
        let appearance = UITabBarAppearance()
        appearance.configureWithDefaultBackground()
        appearance.backgroundColor = UIColor(Color.surfaceCard)
        UITabBar.appearance().standardAppearance = appearance
        UITabBar.appearance().scrollEdgeAppearance = appearance
    }

    var body: some View {
        TabView(selection: $navState.selectedTab) {
            HomeView()
                .tabItem {
                    Label("Home", systemImage: "waveform")
                }
                .tag(AppTab.home)

            QuickNotesView()
                .tabItem {
                    Label("Notes", systemImage: "note.text")
                }
                .tag(AppTab.notes)

            MeetingsView()
                .tabItem {
                    Label("Meetings", systemImage: "person.2")
                }
                .tag(AppTab.meetings)

            LibraryView()
                .tabItem {
                    Label("Library", systemImage: "books.vertical")
                }
                .tag(AppTab.library)

            SettingsView()
                .tabItem {
                    Label("Settings", systemImage: "gearshape")
                }
                .tag(AppTab.settings)
        }
        .tint(Color.inkPrimary)
        .background(Color.canvasBackground)
    }
}
