import SwiftUI

struct RootView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        content.alert("No access to Apple Health", isPresented: Binding(get: { model.healthError != nil }, set: { if !$0 { model.healthError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.healthError ?? "")
        }
    }

    @ViewBuilder private var content: some View {
        if model.settings.onboarded {
            TabView(selection: $model.selectedTab) {
                SyncView().tabItem { Label("Sync", systemImage: "arrow.triangle.2.circlepath") }.tag(0)
                DestinationsView().tabItem { Label("Destinations", systemImage: "paperplane") }.tag(1)
                ExportView().tabItem { Label("Export", systemImage: "square.and.arrow.up") }.tag(2)
                AboutView().tabItem { Label("About", systemImage: "heart") }.tag(3)
            }
        } else {
            OnboardingView()
        }
    }
}
