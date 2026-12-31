import SwiftUI

struct SyncView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
            List {
                Section {
                    HStack(spacing: 14) {
                        BrandMark(size: 48)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(model.isSyncing ? "Syncing…" : headline).font(.headline)
                            Text(subline).font(.subheadline).foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                    .padding(.vertical, 4)
                    Button {
                        model.sync(.manual)
                    } label: {
                        Label("Sync now", systemImage: "arrow.triangle.2.circlepath")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(model.isSyncing || model.destinations.isEmpty)
                    .listRowSeparator(.hidden)
                }

                if !model.destinations.isEmpty {
                    Section {
                        ForEach(model.destinations) { d in
                            DestinationStatusRow(destination: d, status: model.status[d.id])
                        }
                    } header: { Text("Destinations") } footer: {
                        Text("iOS throttles background syncs. Opening the app syncs right away.")
                    }

                    Section {
                        Picker("Sync reminder", selection: Binding(get: { model.settings.reminder },
                                                                   set: { model.setReminder($0) })) {
                            Text("Off").tag(SyncReminder?.none)
                            ForEach(SyncReminder.allCases) { Text($0.title).tag(Optional($0)) }
                        }
                        if model.notificationsOff {
                            Link(destination: URL(string: UIApplication.openNotificationSettingsURLString)!) {
                                Label("Allow notifications in Settings", systemImage: "bell.slash")
                            }
                        }
                    } footer: {
                        Text("Notifies you when a destination hasn't synced for this long. A locked phone can't sync, so short times can pass overnight.")
                    }
                }

                Section {
                    if model.log.isEmpty {
                        Text("Nothing yet. Add a destination and the first sync shows up here.")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    ForEach(model.log) { entry in
                        LogRow(entry: entry)
                    }
                } header: {
                    HStack {
                        Text("Sync log")
                        Spacer()
                        if !model.log.isEmpty {
                            Button("Clear") { model.clearLog() }.font(.caption).textCase(nil)
                        }
                    }
                }
                Section("About background sync") {
                    Label {
                        Text("iOS decides when background syncs run. New workouts usually arrive within minutes; steps and heart rate are batched by iOS, often hourly or less when the phone is locked or in Low Power Mode. **Opening the app syncs right away.**")
                            .font(.footnote)
                    } icon: {
                        Image(systemName: "info.circle").foregroundStyle(.secondary)
                    }
                }

            }
            .task {
                guard Launch.args.contains("-scrollToLog"), let first = model.log.first?.id else { return }
                try? await Task.sleep(nanoseconds: 400_000_000)
                withAnimation { proxy.scrollTo(first, anchor: .center) }
            }
            }
            .navigationTitle("Sync")
            .refreshable { model.sync(.manual) }
        }
    }

    private var headline: String {
        if model.destinations.isEmpty { return "No destinations yet" }
        if let d = model.lastSync { return "Last sync \(d.relative)" }
        return "Ready"
    }

    private var subline: String {
        if model.destinations.isEmpty { return "Add a webhook or folder in Destinations." }
        let n = model.destinations.filter(\.enabled).count
        return "\(n) destination\(n == 1 ? "" : "s") · \(model.settings.types.count) data types"
    }
}

struct DestinationStatusRow: View {
    var destination: Destination
    var status: DestinationStatus?

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: destination.symbol).foregroundStyle(Brand.accent).frame(width: 26)
            VStack(alignment: .leading, spacing: 3) {
                Text(destination.name).font(.body.weight(.medium))
                if let s = status, s.failing, let f = s.lastFailure {
                    Text("Failed \(f.relative): \(s.lastError ?? "")").font(.caption).foregroundStyle(.red).lineLimit(2)
                }
                if let ok = status?.lastSuccess {
                    Text("Last success \(ok.relative)").font(.caption).foregroundStyle(.secondary)
                } else if status?.lastFailure == nil {
                    Text(destination.enabled ? "Not synced yet" : "Paused").font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            StatusDot(ok: status.flatMap { s in s.lastSuccess == nil && s.lastFailure == nil ? nil : !s.failing })
        }
    }
}

struct LogRow: View {
    var entry: SyncLogEntry
    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: entry.success ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(entry.success ? .green : .red)
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(entry.destinationName).font(.subheadline.weight(.semibold))
                    Spacer()
                    Text(entry.date.relative).font(.caption).foregroundStyle(.secondary)
                }
                Text(entry.message).font(.caption).foregroundStyle(entry.success ? Color.primary : Color.red)
                Text(entry.trigger.title).font(.caption2).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }
}
