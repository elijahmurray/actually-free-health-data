import SwiftUI

/// "Export now": everything in a date range, straight to the share sheet. Doesn't touch any destination's place.
struct ExportView: View {
    @EnvironmentObject private var model: AppModel
    @State private var range: Range = .days30
    @State private var format: Destination.FileFormat = .json
    @State private var types: Set<HealthType> = []
    @State private var working = false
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
                Section("Data") {
                    ForEach(HealthType.sorted(model.settings.types)) { t in
                        Toggle(isOn: Binding(get: { types.contains(t) },
                                             set: { if $0 { types.insert(t) } else { types.remove(t) } })) {
                            Label(t.title, systemImage: t.symbol)
                        }
                    }
                }
                Section {
                    Button {
                        Task { await export() }
                    } label: {
                        HStack {
                            Label("Export now", systemImage: "square.and.arrow.up")
                            Spacer()
                            if working { ProgressView() }
                        }
                    }
                    .disabled(working || types.isEmpty)
                    if let error { Text(error).font(.caption).foregroundStyle(.red) }
                } footer: {
                    Text("Opens the share sheet: AirDrop, Save to Files, Mail, anything. Big ranges of heart rate can take a moment.")
                }
            }
            .navigationTitle("Export")
            .onAppear { if types.isEmpty { types = model.settings.types } }
            .sheet(item: $shareItems) { items in ShareSheet(items: items.urls) }
        }
    }

    private func export() async {
        working = true
        error = nil
        defer { working = false }
        do {
            var batch = HealthBatch()
            let start = range.start(), end = Date()
            for t in HealthType.sorted(types) {
                batch.append(try await HealthKitSource.shared.fetchAll(t, from: start, to: end,
                                                                       includeRoutes: model.settings.includeRoutes))
            }
            shareItems = ShareItems(urls: try ManualExport.write(batch, format: format))
        } catch {
            self.error = HealthErrors.describe(error)
        }
    }
}

enum ManualExport {
    static func write(_ batch: HealthBatch, format: Destination.FileFormat, now: Date = Date()) throws -> [URL] {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("export-\(FileTarget.stamp(now))", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        switch format {
        case .json:
            let url = dir.appendingPathComponent("health-export-\(FileTarget.stamp(now)).json")
            try ExportPayload(batch: batch, exportedAt: now).encoded(pretty: true).write(to: url)
            return [url]
        case .csv:
            let tables = CSVExport.tables(for: batch)
            return try tables.map { t in
                let url = dir.appendingPathComponent(t.filename)
                try Data(t.text.utf8).write(to: url)
                return url
            }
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
