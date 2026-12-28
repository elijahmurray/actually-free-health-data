import SwiftUI

struct SyncView: View {
    @EnvironmentObject private var model: AppModel
    @State private var notificationsOff = false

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
                    if let p = model.progress {
                        VStack(alignment: .leading, spacing: 6) {
                            ProgressView(value: Double(p.finishedTypes), total: Double(max(1, p.totalTypes)))
                            HStack {
                                Text(p.type.title)
                                Spacer()
                                Text("\(p.records.formatted()) sent").monospacedDigit()
                            }
                            Text("Data type \(p.finishedTypes + 1) of \(p.totalTypes) · \(p.destination)").foregroundStyle(.secondary)
                        }
                        .font(.caption)
                        .listRowSeparator(.hidden)
                    }
                    Button {
                        model.sync(.manual)
                    } label: {
                        HStack(spacing: 8) {
                            if model.isSyncing { ProgressView() } else { Image(systemName: "arrow.triangle.2.circlepath") }
                            Text(model.isSyncing ? "Syncing…" : "Sync now")
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(model.isSyncing || model.destinations.isEmpty)
                    .listRowSeparator(.hidden)
                }

                Section {
                    Picker("What starts a sync", selection: Binding(get: { model.settings.syncMode }, set: { model.setSyncMode($0) })) {
                        ForEach(SyncMode.allCases) { Text($0.title).tag($0) }
                    }
                    Link(destination: URL(string: "shortcuts://")!) {
                        HStack {
                            Label {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Open Shortcuts").foregroundStyle(Color.primary)
                                    Text("The action is called Sync health data").font(.caption).foregroundStyle(.secondary)
                                }
                            } icon: {
                                Image(systemName: "square.2.layers.3d.top.filled")
                            }
                            Spacer()
                            Image(systemName: "arrow.up.forward").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                        }
                    }
                } footer: {
                    Text(model.settings.syncMode.explanation)
                }

                Section {
                    Picker(selection: Binding(get: { model.settings.reminderHours }, set: { hours in
                        Task { notificationsOff = !(await model.setReminder(hours: hours)) }
                    })) {
                        Text("Off").tag(Int?.none)
                        ForEach(SyncReminder.choices, id: \.self) { Text(SyncReminder.title(hours: $0)).tag(Int?.some($0)) }
                    } label: {
                        Label("Remind me after", systemImage: "bell")
                    }
                } footer: {
                    Text("A notification when a destination hasn't had a successful sync for this long. Health data can't be read while the phone is locked, so short times can go off at night.")
                }

                if !model.destinations.isEmpty {
                    Section {
                        ForEach(model.destinations) { d in
                            DestinationStatusRow(destination: d, status: model.status[d.id])
                        }
                    } header: { Text("Destinations") } footer: {
                        if automatic { Text("iOS throttles background syncs. Opening the app syncs right away.") }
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
                } footer: {
                    if !model.log.isEmpty { Text("Keeps the newest \(SyncLog.limit) entries. Older ones are deleted by themselves.") }
                }
                Section(automatic ? "About background sync" : "About the Shortcut") {
                    Label {
                        Text(automatic ? "iOS decides when background syncs run. New workouts usually arrive within minutes; steps and heart rate are batched by iOS, often hourly or less when the phone is locked or in Low Power Mode. **Opening the app syncs right away.**" : "In the Shortcuts app, make a personal automation with the action **Sync health data**. Health data can't be read while the phone is locked, so pick a moment when you're using it, like opening an app. If the phone is locked, the action says so and the data goes next time.")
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
            .alert("Notifications are off", isPresented: $notificationsOff) {
                Button("Open Settings") { UIApplication.shared.open(URL(string: UIApplication.openNotificationSettingsURLString)!) }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Allow notifications for this app in Settings, then turn the reminder on again.")
            }
        }
    }

    private var automatic: Bool { model.settings.syncMode.runsAutomatically }

    private var headline: String {
        if model.destinations.isEmpty { return "No destinations yet" }
        if let d = model.lastSync { return "Last sync \(d.relative)" }
        return "Ready"
    }

    private var subline: String {
        if model.isSyncing { return "Keep the app open. The screen stays on." }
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
