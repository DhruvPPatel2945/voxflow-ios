import SwiftUI
import UIKit

struct MainTabView: View {
    @EnvironmentObject private var store: AppGroupStore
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
                    Label("Home", systemImage: "waveform.circle.fill")
                }
                .tag(AppTab.home)

            QuickNotesView()
                .tabItem {
                    Label("Notes", systemImage: "note.text")
                }
                .tag(AppTab.notes)

            MeetingsView()
                .tabItem {
                    Label("Meetings", systemImage: "person.2.wave.2.fill")
                }
                .tag(AppTab.meetings)

            LibraryView()
                .tabItem {
                    Label("Library", systemImage: "books.vertical.fill")
                }
                .tag(AppTab.library)

            SettingsView()
                .tabItem {
                    Label("Settings", systemImage: "gearshape.fill")
                }
                .tag(AppTab.settings)
        }
        .tint(Color.accentAmber)
        .background(Color.canvasBackground)
        .sheet(isPresented: $navState.showAddKeywordSheet) {
            AddKeywordSheet()
        }
    }
}
