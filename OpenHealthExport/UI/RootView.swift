import SwiftUI

struct RootView: View {
    var pairing = false
    @EnvironmentObject private var model: AppModel

    var body: some View {
        if model.settings.onboarded {
            TabView(selection: $model.selectedTab) {
                SyncView().tabItem { Label("Sync", systemImage: "arrow.triangle.2.circlepath") }.tag(0)
                DestinationsView().tabItem { Label("Destinations", systemImage: "paperplane") }.tag(1)
                ExportView().tabItem { Label("Export", systemImage: "square.and.arrow.up") }.tag(2)
                AboutView().tabItem { Label("About", systemImage: "heart") }.tag(3)
            }
        } else {
            OnboardingView(pairing: pairing)
        }
    }
}
