import SwiftUI

struct OnboardingView: View {
    @EnvironmentObject private var model: AppModel
    @State private var page = 0
    @State private var types = HealthType.defaultTypes
    @State private var extras = AppSettings()
    @State private var search = ""
    @State private var working = false

    var body: some View {
        if page == 0 { welcome } else { picker }
    }

    private var welcome: some View {
        VStack(spacing: 22) {
            Spacer()
            BrandMark(size: 104)
            VStack(spacing: 8) {
                Text("Actually Free\nHealth Data")
                    .font(.system(size: 36, weight: .heavy, design: .rounded))
                    .multilineTextAlignment(.center)
                Text("Get your own Apple Health data out.\nNo subscription to see your own heart rate. Imagine.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            VStack(alignment: .leading, spacing: 14) {
                Point(symbol: "gift.fill", text: "Free forever. No ads, no account, no trial.")
                Point(symbol: "eye.slash.fill", text: "No analytics. No server of ours. Nothing comes to us.")
                Point(symbol: "paperplane.fill", text: "Sends to your webhook, a folder you pick, or the share sheet.")
                Point(symbol: "chevron.left.forwardslash.chevron.right", text: "Open source (MIT). Go make it better.")
            }
            .padding(.horizontal, 28)
            .padding(.top, 8)
            Spacer()
            Button { withAnimation { page = 1 } } label: {
                Text("Get started").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .padding(.horizontal, 24)
            .padding(.bottom, 12)
        }
    }

    private var picker: some View {
        NavigationStack {
            Form {
                Section {
                    Text("What should we export?").font(.headline)
                } footer: {
                    Text("Next, iOS asks you to allow reading exactly these. Workouts also ask for heart rate, active energy and distance so each workout's totals can be read. You can change this any time in About.")
                }
                TypePicker(offered: HealthType.available, selection: $types, search: search)
                ExtrasSection(types: types, settings: $extras)
            }
            .disabled(working)
            .navigationTitle("Pick your data")
            .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search data types")
            .safeAreaInset(edge: .bottom) {
                Button {
                    working = true
                    Task {
                        await model.completeOnboarding(types: types, extras: extras)
                        working = false
                    }
                } label: {
                    HStack {
                        if working { ProgressView().tint(.white) }
                        Text("Allow Health access").font(.headline)
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(types.isEmpty || working)
                .padding(.horizontal, 24)
                .padding(.vertical, 10)
                .background(.bar)
            }
        }
    }

    init() {
        _page = State(initialValue: Launch.args.contains("-picker") ? 1 : 0)
    }
}

private struct Point: View {
    var symbol: String
    var text: String
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: symbol).foregroundStyle(Brand.accent).frame(width: 22)
            Text(text).font(.subheadline)
        }
    }
}
