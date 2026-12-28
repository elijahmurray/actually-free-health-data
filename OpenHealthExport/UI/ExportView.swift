import SwiftUI

/// "Export now": everything in a date range, straight to the share sheet. Doesn't touch any destination's place.
struct ExportView: View {
    @EnvironmentObject private var model: AppModel
    @State private var range: Range = .days30
    @State private var format: Destination.FileFormat = .json
    @State private var types: Set<HealthType> = []
    @State private var task: Task<Void, Never>?
    @State private var written = 0
    @State private var shareItems: ShareItems?
    @State private var error: String?

    enum Range: String, CaseIterable, Identifiable {
        case days7 = "7 days", days30 = "30 days", days90 = "90 days", year = "1 year", all = "Everything"
        var id: String { rawValue }
        func start(_ now: Date = Date()) -> Date {
            let cal = Calendar.current
            switch self {
            case .days7: return cal.date(byAdding: .day, value: -7, to: now)!
            case .days30: return cal.date(byAdding: .day, value: -30, to: now)!
            case .days90: return cal.date(byAdding: .day, value: -90, to: now)!
            case .year: return cal.date(byAdding: .year, value: -1, to: now)!
            case .all: return Date(timeIntervalSince1970: 0)
            }
        }
    }

    private var working: Bool { model.isExporting }

    struct ShareItems: Identifiable { let id = UUID(); var urls: [URL] }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Range", selection: $range) {
                        ForEach(Range.allCases) { Text($0.rawValue).tag($0) }
                    }
                    Picker("Format", selection: $format) {
                        ForEach(Destination.FileFormat.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                } footer: {
                    Text(format == .json ? "One JSON file in the same schema the webhooks get." : "One CSV file per data type.")
                }
                .disabled(working)
                TypePicker(offered: HealthType.sorted(model.settings.types), selection: $types)
                    .disabled(working)
                Section {
                    Button {
                        task = Task { await export() }
                    } label: {
                        HStack {
                            Label("Export now", systemImage: "square.and.arrow.up")
                            Spacer()
                            if working { ProgressView() }
                        }
                    }
                    .disabled(working || types.isEmpty)
                    if working {
                        Text("\(written.formatted()) records written. Keep the app open. The screen stays on.").font(.caption).foregroundStyle(.secondary)
                        Button("Cancel", role: .cancel) { task?.cancel() }
                    }
                    if let error { Text(error).font(.caption).foregroundStyle(.red) }
                } footer: {
                    Text("Opens the share sheet: AirDrop, Save to Files, Mail, anything. A long history can take a while.")
                }
            }
            .navigationTitle("Export")
            .onAppear { if types.isEmpty { types = model.settings.types } }
            .onChange(of: model.settings.types) { _, new in types = new }
            .sheet(item: $shareItems) { items in ShareSheet(items: items.urls) }
        }
    }

    private func export() async {
        model.isExporting = true
        written = 0
        error = nil
        defer { model.isExporting = false }
        let options = model.settings.fetchOptions
        let export = ManualExport(source: HealthKitSession(options: options), format: format, includeRoutes: options.includeRoutes)
        do {
            let out = try await export.run(types: types, from: range.start(), to: Date()) { n in
                Task { @MainActor in written = n }
            }
            if !out.unreadable.isEmpty {
                error = "Couldn't be read and left out: " + out.unreadable.map(\.title).joined(separator: ", ")
            }
            if out.records == 0 { error = error ?? "Nothing to export in this range." } else { shareItems = ShareItems(urls: out.files) }
        } catch {
            if Task.isCancelled { return }
            self.error = HealthErrors.isLocked(error)
                ? "The phone was locked, so Health data couldn't be read. Export again and keep the app open."
                : HealthErrors.describe(error)
        }
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    var items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}
