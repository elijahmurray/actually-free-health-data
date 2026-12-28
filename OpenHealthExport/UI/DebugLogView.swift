import SwiftUI

struct DebugLogView: View {
    @AppStorage(DebugLog.defaultsKey) private var on = false
    @State private var lines: [String] = []
    @State private var file: URL?
    private let shown = 300

    var body: some View {
        List {
            Section {
                Toggle("Write a debug log", isOn: $on)
                if let file, !lines.isEmpty {
                    ShareLink(item: file) { Label("Share log", systemImage: "square.and.arrow.up") }
                    Button("Clear log", role: .destructive) { DebugLog.shared.clear(); reload() }
                }
            } footer: {
                Text("Records when iOS wakes the app, what started each sync, which data types were read, how long it took, and what failed. It has no health values, source names, server addresses or passwords. The log stays on this phone until you share it, and old entries make room for new ones.")
            }
            if !lines.isEmpty {
                Section("Newest first") {
                    ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                        Text(line).font(.caption2.monospaced()).textSelection(.enabled)
                    }
                }
            }
        }
        .navigationTitle("Debug log")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: reload)
        .refreshable { reload() }
        .onChange(of: on) { _, now in
            if now { DebugLog.shared.writeLaunch() }
            reload()
        }
    }

    private func reload() {
        lines = DebugLog.shared.text.split(separator: "\n").suffix(shown).reversed().map(String.init)
        file = lines.isEmpty ? nil : DebugLog.shared.exportFile()
    }
}
