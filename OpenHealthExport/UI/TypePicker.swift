import SwiftUI

/// Form sections for choosing data types, one by one or a group at a time. Short lists are shown flat; long ones
/// as groups that open. Typing in the search field shows only the matches.
struct TypePicker: View {
    /// The types to choose from.
    var offered: [HealthType]
    @Binding var selection: Set<HealthType>
    var search = ""
    @State private var open: Set<HealthTypeGroup> = []

    private static let flatLimit = 12

    var body: some View {
        let query = search.trimmingCharacters(in: .whitespaces)
        if !query.isEmpty {
            let matches = offered.filter {
                $0.title.localizedCaseInsensitiveContains(query) || $0.subtitle.localizedCaseInsensitiveContains(query)
                    || $0.metricName.localizedCaseInsensitiveContains(query) || $0.group.title.localizedCaseInsensitiveContains(query)
            }
            Section {
                if matches.isEmpty { Text("No matching data type").foregroundStyle(.secondary) }
                ForEach(matches) { toggle($0) }
            }
        } else if offered.count <= Self.flatLimit {
            Section { ForEach(offered) { toggle($0) } }
        } else {
            Section {
                ForEach(HealthTypeGroup.allCases.filter { !types($0).isEmpty && !$0.isSensitive }) { group($0) }
            }
            let sensitive = HealthTypeGroup.allCases.filter { !types($0).isEmpty && $0.isSensitive }
            if !sensitive.isEmpty {
                Section {
                    ForEach(sensitive) { group($0) }
                } header: { Text("Sensitive") } footer: {
                    Text("Off unless you turn them on. iOS only asks about types you pick.")
                }
            }
        }
    }

    private func types(_ group: HealthTypeGroup) -> [HealthType] { group.types.filter(offered.contains) }

    private func group(_ g: HealthTypeGroup) -> some View {
        let all = types(g)
        let chosen = all.filter(selection.contains)
        return DisclosureGroup(isExpanded: Binding(get: { open.contains(g) }, set: { if $0 { open.insert(g) } else { open.remove(g) } })) {
            Button(chosen.count == all.count ? "Turn all off" : "Turn all \(all.count) on") {
                if chosen.count == all.count { selection.subtract(all) } else { selection.formUnion(all) }
            }
            .accessibilityIdentifier("all-\(g.rawValue)")
            ForEach(all) { toggle($0) }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: g.symbol).foregroundStyle(Brand.accent).frame(width: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text(g.title)
                    Text(chosen.isEmpty ? "None" : chosen.map(\.title).joined(separator: ", "))
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                Text("\(chosen.count)/\(all.count)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
        }
        .accessibilityIdentifier("group-\(g.rawValue)")
    }

    private func toggle(_ t: HealthType) -> some View {
        TypeToggle(type: t, isOn: Binding(get: { selection.contains(t) },
                                          set: { if $0 { selection.insert(t) } else { selection.remove(t) } }))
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

/// What goes along with the samples.
struct ExtrasSection: View {
    var types: Set<HealthType>
    @Binding var settings: AppSettings

    var body: some View {
        Section {
            Toggle(isOn: $settings.includeMetadata) {
                caption("Include metadata", "Extra details apps save with a sample, like the food's name or an alert's threshold")
            }
            if types.contains(.workouts) {
                Toggle(isOn: $settings.includeRoutes) {
                    caption("Include GPS routes", "Routes show where you live and run")
                }
            }
            if types.contains(.ecg) {
                Toggle(isOn: $settings.includeECGVoltages) {
                    caption("Include ECG waveforms", "About 15,000 values per recording")
                }
            }
        } header: { Text("Details") } footer: {
            Text("Applies to data sent from now on. To add details to data that was already sent, use Send everything again.")
        }
    }

    private func caption(_ title: LocalizedStringKey, _ detail: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
            Text(detail).font(.caption).foregroundStyle(.secondary)
        }
    }
}
