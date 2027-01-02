import Foundation
import Security

/// Small JSON files in Application Support. Readable after first unlock, so background syncs can use them.
enum AppFiles {
    static var directory: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("OpenHealthExport", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    static func url(_ name: String) -> URL { directory.appendingPathComponent(name) }

    static func load<T: Decodable>(_ type: T.Type, from name: String) -> T? {
        guard let data = try? Data(contentsOf: url(name)) else { return nil }
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return try? d.decode(T.self, from: data)
    }

    @discardableResult
    static func save<T: Encodable>(_ value: T, to name: String) -> Bool {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.sortedKeys]
        do {
            try e.encode(value).write(to: url(name), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            return true
        } catch { return false }
    }
}

/// Webhook header values live here (they're usually secrets).
enum Keychain {
    private static let service = "com.elijahmurray.openhealthexport.headers"

    static func set(_ data: Data?, for account: String) {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                    kSecAttrService as String: service,
                                    kSecAttrAccount as String: account]
        SecItemDelete(query as CFDictionary)
        guard let data else { return }
        var add = query
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(add as CFDictionary, nil)
    }

    static func get(_ account: String) -> Data? {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                    kSecAttrService as String: service,
                                    kSecAttrAccount as String: account,
                                    kSecReturnData as String: true,
                                    kSecMatchLimit as String: kSecMatchLimitOne]
        var out: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &out) == errSecSuccess else { return nil }
        return out as? Data
    }
}

/// Where each destination is up to, per type. An anchor is HealthKit's opaque "everything before this was sent" marker.
protocol AnchorStore: AnyObject, Sendable {
    func anchor(destination: UUID, type: HealthType) -> Data?
    func setAnchor(_ anchor: Data?, destination: UUID, type: HealthType)
    func reset(destination: UUID)
}

final class MemoryAnchorStore: AnchorStore, @unchecked Sendable {
    private var values: [String: Data] = [:]
    private let lock = NSLock()

    static func key(_ d: UUID, _ t: HealthType) -> String { "\(d.uuidString).\(t.rawValue)" }

    func anchor(destination: UUID, type: HealthType) -> Data? {
        lock.withLock { values[Self.key(destination, type)] }
    }
    func setAnchor(_ anchor: Data?, destination: UUID, type: HealthType) {
        lock.withLock { values[Self.key(destination, type)] = anchor }
    }
    func reset(destination: UUID) {
        lock.withLock { values = values.filter { !$0.key.hasPrefix(destination.uuidString) } }
    }
    var all: [String: Data] { lock.withLock { values } }
}

/// Anchors persisted in anchors.json.
final class FileAnchorStore: AnchorStore, @unchecked Sendable {
    static let shared = FileAnchorStore()
    private let lock = NSLock()
    private var values: [String: Data]
    private let filename: String

    init(filename: String = "anchors.json") {
        self.filename = filename
        values = AppFiles.load([String: Data].self, from: filename) ?? [:]
    }

    func anchor(destination: UUID, type: HealthType) -> Data? {
        lock.withLock { values[MemoryAnchorStore.key(destination, type)] }
    }
    func setAnchor(_ anchor: Data?, destination: UUID, type: HealthType) {
        lock.withLock {
            values[MemoryAnchorStore.key(destination, type)] = anchor
            AppFiles.save(values, to: filename)
        }
    }
    func reset(destination: UUID) {
        lock.withLock {
            values = values.filter { !$0.key.hasPrefix(destination.uuidString) }
            AppFiles.save(values, to: filename)
        }
    }
}
