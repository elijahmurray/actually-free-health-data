import SwiftUI

struct AboutView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var tips: TipJar
    @State private var editingTypes = false

    static let repoURL = URL(string: "https://github.com/elijahmurray/actually-free-health-data")!
    static let privacyURL = URL(string: "https://github.com/elijahmurray/actually-free-health-data/blob/main/PRIVACY.md")!

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 12) {
                            BrandMark(size: 52)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(Brand.name).font(.headline)
                                Text("Free forever. Open source. No catch.").font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                        Text(Brand.manifesto).font(.subheadline)
                        Text(Brand.signature).font(.subheadline.italic()).foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 6)
                }

                if Flags.tipJarEnabled {
                    Section {
                        ForEach(TipJar.tiers) { tier in
                            Button { Task { await tips.buy(tier) } } label: {
                                HStack {
                                    Image(systemName: tier.symbol)
                                        .font(.title3)
                                        .foregroundStyle(Brand.accent)
                                        .frame(width: 32)
                                    Text(tier.title).foregroundStyle(.primary)
                                    Spacer()
                                    if tips.state == .purchasing(tier.id) {
                                        ProgressView()
                                    } else {
                                        Text(tips.price(tier))
                                            .font(.subheadline.weight(.semibold))
                                            .padding(.horizontal, 12).padding(.vertical, 5)
                                            .background(Capsule().fill(Brand.accent.opacity(0.15)))
                                            .foregroundStyle(Brand.accent)
                                    }
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .disabled(tips.loaded && !tips.available(tier) && !model.demo)
                        }
                        switch tips.state {
                        case .thanks:
                            Label("Thank you! That genuinely made my day.", systemImage: "heart.fill").foregroundStyle(Brand.accent)
                        case let .failed(message):
                            Text(message).font(.caption).foregroundStyle(.red)
                        default: EmptyView()
                        }
                    } header: {
                        Text("Tip jar")
                    } footer: {
                        Text(Brand.promise + " Tips are one-time and unlock nothing. Everything is already yours.")
                    }
                }

                Section("Your data") {
                    Button { editingTypes = true } label: {
                        HStack {
                            Label("Data types", systemImage: "list.bullet")
                            Spacer()
                            Text("\(model.settings.types.count)").foregroundStyle(.secondary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    Link(destination: URL(string: UIApplication.openSettingsURLString)!) {
                        Label("Health permissions", systemImage: "heart.text.square")
                    }
                }

                Section {
                    Label("No accounts, no analytics, no third-party SDKs.", systemImage: "eye.slash")
                    Label("Data goes only to destinations you set up.", systemImage: "paperplane")
                    Label("Webhook secrets stay in this phone's Keychain.", systemImage: "key")
                    Link(destination: Self.privacyURL) { Label("Privacy policy", systemImage: "hand.raised") }
                    Link(destination: Self.repoURL) { Label("Source code (MIT)", systemImage: "chevron.left.forwardslash.chevron.right") }
                } header: { Text("Privacy") } footer: {
                    Text("Version \(AppVersion.current). Works with Apple Health.")
                }
            }
            .navigationTitle("About")
            .task { await tips.load() }
            .sheet(isPresented: $editingTypes) { TypesEditor() }
        }
    }
}

struct TypesEditor: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var types: Set<HealthType> = []
    @State private var includeRoutes = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(HealthType.allCases) { t in
                        TypeToggle(type: t, isOn: Binding(get: { types.contains(t) },
                                                          set: { if $0 { types.insert(t) } else { types.remove(t) } }))
                    }
                } footer: {
                    Text("Turning a type on asks iOS for permission to read it. To revoke access, use Settings › Health › Data Access & Devices.")
                }
                if types.contains(.workouts) {
                    Section {
                        Toggle("Include GPS routes", isOn: $includeRoutes)
                    } footer: { Text("Routes show where you live and run. Off by default.") }
                }
            }
            .navigationTitle("Data types")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        Task {
                            await model.updateTypes(types, includeRoutes: includeRoutes)
                            dismiss()
                        }
                    }
                    .disabled(types.isEmpty)
                }
            }
            .onAppear {
                types = model.settings.types
                includeRoutes = model.settings.includeRoutes
            }
        }
    }
}
