import SwiftUI
import UniformTypeIdentifiers

struct DestinationsView: View {
    @EnvironmentObject private var model: AppModel
    @State private var editing: Destination?
    @State private var isNew = false

    var body: some View {
        NavigationStack {
            List {
                if model.destinations.isEmpty {
                    Section {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Where should your data go?").font(.headline)
                            Text("Add as many as you like. Each one keeps its own place, so nothing is sent to it twice.")
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 4)
                    }
                }
                Section {
                    ForEach(model.destinations) { d in
                        Button { edit(d, new: false) } label: {
                            HStack(spacing: 12) {
                                Image(systemName: d.symbol)
                                    .font(.title3)
                                    .foregroundStyle(.white)
                                    .frame(width: 38, height: 38)
                                    .background(RoundedRectangle(cornerRadius: 9).fill(d.enabled ? AnyShapeStyle(Brand.gradient) : AnyShapeStyle(Color.gray)))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(d.name).font(.body.weight(.medium)).foregroundStyle(.primary)
                                    Text(d.detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                    Text(HealthType.sorted(d.types).map(\.title).joined(separator: ", "))
                                        .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                                }
                                Spacer()
                                StatusDot(ok: model.status[d.id].flatMap { s in s.lastSuccess == nil && s.lastFailure == nil ? nil : !s.failing })
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    .onDelete { idx in idx.map { model.destinations[$0] }.forEach(model.delete) }
                }
                Section("Add") {
                    Button { edit(.webhook(types: model.settings.types), new: true) } label: {
                        AddRow(symbol: "paperplane.fill", title: "Webhook", detail: "JSON POST to any URL, with your own headers")
                    }
                    .buttonStyle(.plain)
                    Button { edit(.agentOffice(available: model.settings.types), new: true) } label: {
                        AddRow(symbol: "building.2.fill", title: "Agent Office", detail: "Preset for Agent Office's /api/health/ingest")
                    }
                    .buttonStyle(.plain)
                    Button { edit(.files(types: model.settings.types), new: true) } label: {
                        AddRow(symbol: "folder.fill", title: "Files / iCloud Drive", detail: "JSON or CSV in a folder you pick")
                    }
                    .buttonStyle(.plain)
                }
            }
            .navigationTitle("Destinations")
            .sheet(item: $editing) { d in
                DestinationEditor(draft: d, isNew: isNew)
            }
        }
    }

    private func edit(_ d: Destination, new: Bool) {
        isNew = new
        editing = d
    }
}

private struct AddRow: View {
    var symbol: String
    var title: String
    var detail: String
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).foregroundStyle(Brand.accent).frame(width: 26)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).foregroundStyle(.primary)
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Image(systemName: "plus.circle.fill").foregroundStyle(Brand.accent)
        }
        .contentShape(Rectangle())
    }
}

struct DestinationEditor: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State var draft: Destination
    var isNew: Bool

    @State private var testing = false
    @State private var testResult: (ok: Bool, text: String)?
    @State private var pickingFolder = false
    @State private var folderError: String?
    @State private var confirmResend = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $draft.name)
                    Toggle("Enabled", isOn: $draft.enabled)
                }
                switch draft.kind {
                case .webhook:
                    if draft.pairedTypes != nil {
                        Section("Paired webhook") {
                            Text(verbatim: draft.url)
                            Text("GPS routes excluded. To change the receiver or credentials, pair again.")
                        }
                    } else {
                        webhookSection
                    }
                case .files: filesSection
                }
                Section {
                    ForEach(HealthType.sorted(model.settings.types.intersection(draft.pairedTypes ?? model.settings.types))) { t in
                        Toggle(isOn: Binding(get: { draft.types.contains(t) },
                                             set: { if $0 { draft.types.insert(t) } else { draft.types.remove(t) } })) {
                            Label(t.title, systemImage: t.symbol)
                        }
                    }
                } header: { Text("Send") } footer: {
                    if draft.preset == .agentOffice {
                        Text("Agent Office turns workouts into XP and keeps resting heart rate, steps, active energy and exercise minutes for its trainer. Other types are ignored there, so they're off.")
                    }
                }
                Section {
                    DatePicker("Send history from", selection: $draft.since, in: ...Date(), displayedComponents: .date)
                } footer: {
                    Text("The first sync sends everything since this date. After that only new data is sent.")
                }
                if !isNew {
                    Section {
                        Button("Send everything again") { confirmResend = true }
                        Button("Delete destination", role: .destructive) {
                            model.delete(draft)
                            dismiss()
                        }
                    }
                }
            }
            .navigationTitle(isNew ? "New \(draft.kind == .files ? "folder" : "webhook")" : draft.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        model.save(draft)
                        model.sync(.manual)
                        dismiss()
                    }
                    .disabled(draft.name.trimmingCharacters(in: .whitespaces).isEmpty || draft.types.isEmpty)
                }
            }
            .confirmationDialog("Send everything since \(draft.since.formatted(date: .abbreviated, time: .omitted)) again?",
                                isPresented: $confirmResend, titleVisibility: .visible) {
                Button("Send again") {
                    model.save(draft)
                    model.resendEverything(draft)
                    dismiss()
                }
            } message: {
                Text("Receivers that dedupe by id won't double count.")
            }
            .fileImporter(isPresented: $pickingFolder, allowedContentTypes: [.folder]) { result in
                switch result {
                case let .success(url):
                    do {
                        draft.folderBookmark = try FolderAccess.bookmark(for: url)
                        draft.folderName = url.lastPathComponent
                        folderError = nil
                    } catch { folderError = error.localizedDescription }
                case let .failure(error):
                    folderError = error.localizedDescription
                }
            }
        }
    }

    @ViewBuilder private var webhookSection: some View {
        Section {
            TextField(draft.preset == .agentOffice ? "https://your-office-host/api/health/ingest" : "https://example.com/health",
                      text: $draft.url)
                .keyboardType(.URL)
                .textContentType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Stepper("Batch size: \(draft.batchSize)", value: $draft.batchSize, in: 50...5000, step: 50)
        } header: { Text("URL") } footer: {
            Text(draft.preset == .agentOffice
                 ? "Your Agent Office server's ingest URL. Put HEALTH_INGEST_TOKEN after \"Bearer\" below."
                 : "Each POST is a JSON body with up to this many records. Failed posts retry with backoff.")
        }
        Section {
            ForEach($draft.headers) { $h in
                VStack(alignment: .leading, spacing: 6) {
                    TextField("Header", text: $h.name)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                        .font(.subheadline.weight(.medium))
                    TextField("Value", text: $h.value)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                        .font(.subheadline.monospaced())
                }
            }
            .onDelete { draft.headers.remove(atOffsets: $0) }
            Button { draft.headers.append(HTTPHeader(name: "", value: "")) } label: { Label("Add header", systemImage: "plus") }
        } header: { Text("Headers") } footer: {
            Text("Header values are stored in the iOS Keychain on this phone only.")
        }
        Section {
            Button {
                testing = true
                testResult = nil
                Task {
                    let client = WebhookClient(url: draft.url, headers: draft.headers, batchSize: draft.batchSize)
                    do {
                        let r = try await client.sendTest()
                        testResult = (true, "HTTP \(r.status) \(r.body.prefix(300))")
                    } catch {
                        testResult = (false, (error as? LocalizedError)?.errorDescription ?? error.localizedDescription)
                    }
                    testing = false
                }
            } label: {
                HStack {
                    Label("Send test", systemImage: "paperplane")
                    Spacer()
                    if testing { ProgressView() }
                }
            }
            .disabled(testing || draft.url.isEmpty)
            if let r = testResult {
                Label(r.text, systemImage: r.ok ? "checkmark.circle.fill" : "xmark.octagon.fill")
                    .font(.caption)
                    .foregroundStyle(r.ok ? .green : .red)
            }
        } footer: {
            Text("Sends an empty payload marked \"test\": true. Nothing gets stored.")
        }
    }

    @ViewBuilder private var filesSection: some View {
        Section {
            Button { pickingFolder = true } label: {
                HStack {
                    Label(draft.folderName ?? "Choose folder…", systemImage: "folder")
                    Spacer()
                    if draft.folderName != nil { Text("Change").foregroundStyle(.secondary) }
                }
            }
            if let folderError { Text(folderError).font(.caption).foregroundStyle(.red) }
            Picker("Format", selection: $draft.format) {
                ForEach(Destination.FileFormat.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
        } header: { Text("Folder") } footer: {
            Text(draft.format == .json
                 ? "Each sync writes a JSON file per data type, like heart_rate-20261214T150000Z.json."
                 : "Each data type gets one CSV file (workouts.csv, heart_rate.csv, …) and new rows are appended.")
        }
    }
}

struct PairingView: View {
    let link: PairingLink?
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var loading = false
    @State private var offer: PairingOffer?
    @State private var saved = false
    @State private var selected: Set<HealthType> = []
    @State private var failure: String?

    private func recipient(_ url: URL) -> some View {
        Section("Share with") {
            Text(verbatim: url.host ?? url.absoluteString)
                .font(.headline).accessibilityAddTraits(.isHeader)
            Text(verbatim: url.absoluteString).font(.footnote)
            Text("Only continue if you made this link in your own account and recognize this website.")
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                if saved {
                    Section("What happens next") {
                        Text("Automatic sync is on. Delivery hasn’t been confirmed.")
                        if selected.contains(.steps) {
                            Text("Take a short walk with your iPhone. Wait for new steps to appear in Health.")
                        }
                        Text("Tap Done, open Sync and tap Sync now. This updates all enabled destinations. Then check your account for new data.")
                        if selected.contains(.steps) {
                            DisclosureGroup("No new steps?") {
                                Text("In Health, tap your profile picture, then Apps → Actually Free Health Data. Check that Steps is allowed. It can take time for new steps to appear.")
                            }
                        }
                    }
                } else if let failure {
                    Text(failure)
                } else if let offer {
                    recipient(offer.url)
                    let available = offer.types.intersection(model.settings.types)
                    if model.destinations.contains(where: { $0.url == offer.url.absoluteString }) {
                        Text("This address is already in Destinations. Close this screen and check the existing connection. Nothing was changed.")
                    } else {
                        let missing = offer.types.subtracting(available)
                        if !missing.isEmpty {
                            let names = HealthType.sorted(missing).map(\.title).joined(separator: ", ")
                            Text("Turned off in this app: \(names). To include these, close this screen, open About → Data types, then save your choices and get a new link from your account.")
                        }
                        if !available.isEmpty {
                            choices(available, offer: offer)
                        }
                    }
                } else if let link {
                    recipient(link.endpoint)
                    Section {
                        Text("Continue checks your link without sending health data. If you cancel after this, get a new link from your account.")
                        Button("Continue") { loading = true }.disabled(loading)
                        if loading { ProgressView("Checking link…") }
                    }
                } else {
                    Text("This link isn’t valid. Return to your account on this iPhone and get a new link.")
                }
            }
            .navigationTitle(saved ? "Connection saved" : "Connect an account")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(saved ? "Done" : "Cancel") { dismiss() }
                }
            }
            .task(id: loading) {
                guard loading, let link else { return }
                do {
                    let result = try await link.redeem()
                    if !Task.isCancelled { offer = result }
                } catch {
                    failure = "We couldn’t check this link. It may have expired or been used. Check your internet connection, then return to your account and get a new link."
                }
            }
        }
    }

    @ViewBuilder
    private func choices(_ available: Set<HealthType>, offer: PairingOffer) -> some View {
        Section {
            ForEach(HealthType.sorted(available)) { type in
                Toggle(isOn: Binding(get: { selected.contains(type) }, set: { on in
                    if on { selected.insert(type) } else { selected.remove(type) }
                })) {
                    VStack(alignment: .leading) {
                        Text(type.title)
                        Text(type.subtitle).font(.caption)
                    }
                }
            }
        } header: {
            Text("Choose what to share")
        } footer: {
            Text("Turn on only what you want to share. Automatic sync can send new records and deletion IDs in the background. No past samples or GPS routes. Stop sharing in Destinations.")
        }
        Button("Connect and enable sync") {
            if offer.isExpired() {
                failure = "This link expired. Return to your account and get a new link."
            } else if model.connect(offer, selected: selected) {
                saved = true
            } else {
                failure = "Couldn’t save this connection. Check Destinations before getting a new link."
            }
        }
        .disabled(selected.isEmpty)
    }
}
