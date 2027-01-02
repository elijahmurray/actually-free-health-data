import SwiftUI

struct OnboardingView: View {
    var pairing = false
    @EnvironmentObject private var model: AppModel
    @State private var page = 0
    @State private var types: Set<HealthType> = Set(HealthType.allCases)
    @State private var includeRoutes = false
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
            Button {
                if pairing { types.removeAll() }
                withAnimation { page = 1 }
            } label: {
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
                if pairing {
                    Text("Choose only what you want this app to read. For step counting, turn on Steps only. You’ll choose what to share separately.")
                }
                Section {
                    ForEach(HealthType.allCases) { type in
                        TypeToggle(type: type, isOn: binding(type))
                        if type == .workouts && types.contains(.workouts) {
                            Toggle(isOn: $includeRoutes) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Include GPS routes")
                                    Text("Off by default. Routes show where you live and run.")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            .padding(.leading, 40)
                        }
                    }
                } header: {
                    Text("What should we export?")
                } footer: {
                    Text("Next, iOS asks you to allow reading exactly these. Workouts also ask for heart rate, active energy and distance so each workout's totals can be read. You can change this any time in About.")
                }
            }
            .navigationTitle("Pick your data")
            .safeAreaInset(edge: .bottom) {
                Button {
                    working = true
                    Task {
                        await model.completeOnboarding(types: types, includeRoutes: includeRoutes)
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

    private func binding(_ t: HealthType) -> Binding<Bool> {
        Binding(get: { types.contains(t) }, set: { on in if on { types.insert(t) } else { types.remove(t) } })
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

struct TypeToggle: View {
    var type: HealthType
    @Binding var isOn: Bool
    var body: some View {
        Toggle(isOn: $isOn) {
            HStack(spacing: 12) {
                Image(systemName: type.symbol)
                    .foregroundStyle(Brand.accent)
                    .frame(width: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text(type.title)
                    Text(type.subtitle).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }
}
