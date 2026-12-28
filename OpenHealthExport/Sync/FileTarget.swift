import Foundation

/// Writes to a folder the user picked (iCloud Drive, On My iPhone, or any Files provider).
/// JSON: one file per delivery, named by type and time. CSV: appends rows to one file per type.
struct FileTarget: DeliveryTarget {
    var folder: URL
    var format: Destination.FileFormat
    var pageSize: Int { 5000 }
    var now: @Sendable () -> Date = { Date() }

    func deliver(_ records: HealthBatch, type: HealthType) async throws {
        try write(records, type: type)
    }

    func write(_ records: HealthBatch, type: HealthType) throws {
        let fm = FileManager.default
        var coordError: NSError?
        var writeError: Error?
        NSFileCoordinator().coordinate(writingItemAt: folder, options: [], error: &coordError) { dir in
            do {
                switch format {
                case .json:
                    let name = "\(type.metricName)-\(Self.stamp(now()))"
                    // Two pages can land in the same second; the second one must not replace the first.
                    var url = dir.appendingPathComponent(name + ".json")
                    var n = 2
                    while fm.fileExists(atPath: url.path) {
                        url = dir.appendingPathComponent("\(name)-\(n).json")
                        n += 1
                    }
                    try ExportPayload(batch: records, exportedAt: now()).encoded(pretty: true).write(to: url, options: .atomic)
                case .csv:
                    for table in CSVExport.tables(for: records) {
                        let url = dir.appendingPathComponent(table.filename)
                        if fm.fileExists(atPath: url.path) {
                            let handle = try FileHandle(forWritingTo: url)
                            defer { try? handle.close() }
                            try handle.seekToEnd()
                            try handle.write(contentsOf: Data(table.bodyText.utf8))
                        } else {
                            try Data(table.text.utf8).write(to: url, options: .atomic)
                        }
                    }
                }
            } catch { writeError = error }
        }
        if let e = coordError ?? writeError { throw DeliveryError.file(e.localizedDescription) }
    }

    static func stamp(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
        return f.string(from: d)
    }
}

enum FolderAccess {
    static func bookmark(for url: URL) throws -> Data {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        return try url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
    }

    /// Resolves the bookmark and runs `body` with access to the folder.
    static func withFolder<T>(_ bookmark: Data?, _ body: (URL) async throws -> T) async throws -> T {
        guard let bookmark else { throw DeliveryError.folderMissing }
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: bookmark, options: [], relativeTo: nil, bookmarkDataIsStale: &stale)
        else { throw DeliveryError.folderMissing }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        return try await body(url)
    }
}
