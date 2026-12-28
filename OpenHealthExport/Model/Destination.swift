import Foundation

struct HTTPHeader: Codable, Equatable, Hashable, Identifiable, Sendable {
    var id = UUID()
    var name: String
    var value: String
}

/// Where exported data goes. Header values (which often hold secrets) are kept in the Keychain, not in this file.
struct Destination: Codable, Equatable, Identifiable, Sendable {
    enum Kind: String, Codable, Sendable { case webhook, files }
    enum Preset: String, Codable, Sendable { case agentOffice }
    enum FileFormat: String, Codable, CaseIterable, Identifiable, Sendable {
        case json, csv
        var id: String { rawValue }
        var title: String { rawValue.uppercased() }
    }

    var id = UUID()
    var name: String
    var kind: Kind
    var enabled = true
    var types: Set<HealthType>
    /// Only data that starts on or after this date is sent. Applies to the first sync; anchors take over after that.
    var since: Date

    // Webhook
    var url: String = ""
    var batchSize: Int = 500
    var preset: Preset?
    var headers: [HTTPHeader] = []   // not persisted in the JSON file; see DestinationStore

    // Files
    var format: FileFormat = .json
    var folderBookmark: Data?
    var folderName: String?

    enum CodingKeys: String, CodingKey {
        case id, name, kind, enabled, types, since, url, batchSize, preset, format, folderBookmark, folderName
    }

    init(id: UUID = UUID(), name: String, kind: Kind, enabled: Bool = true, types: Set<HealthType>, since: Date, url: String = "",
         batchSize: Int = 500, preset: Preset? = nil, headers: [HTTPHeader] = [], format: FileFormat = .json,
         folderBookmark: Data? = nil, folderName: String? = nil) {
        self.id = id
        self.name = name
        self.kind = kind
        self.enabled = enabled
        self.types = types
        self.since = since
        self.url = url
        self.batchSize = batchSize
        self.preset = preset
        self.headers = headers
        self.format = format
        self.folderBookmark = folderBookmark
        self.folderName = folderName
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        kind = try c.decode(Kind.self, forKey: .kind)
        enabled = try c.decode(Bool.self, forKey: .enabled)
        // Skip types this version doesn't know instead of losing every destination.
        types = HealthType.lossySet(try c.decode([String].self, forKey: .types))
        since = try c.decode(Date.self, forKey: .since)
        url = try c.decode(String.self, forKey: .url)
        batchSize = try c.decode(Int.self, forKey: .batchSize)
        preset = try c.decodeIfPresent(Preset.self, forKey: .preset)
        format = try c.decode(FileFormat.self, forKey: .format)
        folderBookmark = try c.decodeIfPresent(Data.self, forKey: .folderBookmark)
        folderName = try c.decodeIfPresent(String.self, forKey: .folderName)
    }

    var symbol: String {
        switch kind {
        case .webhook: preset == .agentOffice ? "building.2.fill" : "paperplane.fill"
        case .files: "folder.fill"
        }
    }

    var detail: String {
        switch kind {
        case .webhook: URL(string: url)?.host() ?? (url.isEmpty ? "No URL yet" : url)
        case .files: (folderName ?? "No folder yet") + " · " + format.title
        }
    }

    static func defaultSince(_ now: Date = Date()) -> Date {
        Calendar.current.date(byAdding: .day, value: -30, to: Calendar.current.startOfDay(for: now)) ?? now
    }

    static func webhook(types: Set<HealthType>) -> Destination {
        Destination(name: "Webhook", kind: .webhook, types: types, since: defaultSince(),
                    headers: [HTTPHeader(name: "Authorization", value: "Bearer ")])
    }

    /// Agent Office: POST /api/health/ingest with `Authorization: Bearer <HEALTH_INGEST_TOKEN>`.
    static func agentOffice(available: Set<HealthType>) -> Destination {
        let types = HealthType.agentOfficeTypes.intersection(available)
        return Destination(name: "Agent Office", kind: .webhook, types: types.isEmpty ? [.workouts] : types,
                           since: defaultSince(), url: "", batchSize: 500, preset: .agentOffice,
                           headers: [HTTPHeader(name: "Authorization", value: "Bearer ")])
    }

    static func files(types: Set<HealthType>) -> Destination {
        Destination(name: "Files", kind: .files, types: types, since: defaultSince())
    }
}
