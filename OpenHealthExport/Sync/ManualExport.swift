import Foundation

/// "Export now": writes everything in a date range to files, one page at a time. A whole history can be millions of
/// records, far more than fits in memory.
struct ManualExport: Sendable {
    struct Output: Sendable {
        var files: [URL] = []
        var records = 0
        /// Types that couldn't be read. The files hold everything else.
        var unreadable: [HealthType] = []
    }

    var source: HealthDataSource
    var format: Destination.FileFormat
    var includeRoutes = false
    var pageSize = 5000
    var parent = FileManager.default.temporaryDirectory

    /// `onProgress` gets the number of records written so far. Cancelling, or an error, removes what was written.
    func run(types: Set<HealthType>, from start: Date, to end: Date, now: Date = Date(),
             onProgress: @Sendable (Int) -> Void = { _ in }) async throws -> Output {
        removeOldExports()
        let stamp = FileTarget.stamp(now)
        let dir = parent.appendingPathComponent("export-\(stamp)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        do {
            let json = format == .json ? try JSONExportFile(url: dir.appendingPathComponent("health-export-\(stamp).json"), exportedAt: now) : nil
            let csv = FileTarget(folder: dir, format: .csv)
            var output = Output()
            for type in HealthType.sorted(types) {
                var anchor: Data?
                while true {
                    try Task.checkCancellation()
                    let page: FetchPage
                    do {
                        page = try await source.fetch(type, anchor: anchor, since: start, limit: pageSize, includeRoutes: includeRoutes && type == .workouts)
                    } catch {
                        if Task.isCancelled || HealthErrors.isLocked(error) { throw error }
                        // One unreadable type shouldn't cost the whole export.
                        output.unreadable.append(type)
                        break
                    }
                    var records = page.records
                    records.deleted = []
                    records.keep(until: end)
                    if !records.isEmpty {
                        try autoreleasepool {
                            if let json { try json.add(records) } else { try csv.write(records, type: type) }
                        }
                        output.records += records.recordCount
                        onProgress(output.records)
                    }
                    if !page.hasMore || page.anchor == nil || page.anchor == anchor { break }
                    anchor = page.anchor
                }
            }
            try json?.finish()
            output.files = try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
                .sorted { $0.lastPathComponent < $1.lastPathComponent }
            return output
        } catch {
            try? FileManager.default.removeItem(at: dir)
            throw error
        }
    }

    /// Exports can be gigabytes, so the last one doesn't stay around once a new one starts.
    private func removeOldExports() {
        let items = (try? FileManager.default.contentsOfDirectory(at: parent, includingPropertiesForKeys: nil)) ?? []
        for url in items where url.lastPathComponent.hasPrefix("export-") { try? FileManager.default.removeItem(at: url) }
    }
}

/// Writes one `ExportPayload` piece by piece. Metrics, by far the most, go straight into the file. The other lists
/// wait in files of their own, because each list may appear only once in the JSON.
private final class JSONExportFile {
    private let url: URL
    private let encoder = ExportPayload.encoder()
    private let metrics: List
    private var others: [(key: String, list: List)] = []

    init(url: URL, exportedAt: Date) throws {
        self.url = url
        let empty = ExportPayload(batch: HealthBatch(), exportedAt: exportedAt)
        metrics = try List(url)
        var head = Data(#"{"app":"#.utf8)
        head += try encoder.encode(empty.app)
        head += Data(#","deleted":[],"exportedAt":"#.utf8)
        head += try encoder.encode(empty.exportedAt)
        head += Data(#","schema":"#.utf8)
        head += try encoder.encode(empty.schema)
        head += Data(#","metrics":["#.utf8)
        try metrics.handle.write(contentsOf: head)
        // Always there, even when empty.
        _ = try list("workouts")
        _ = try list("sleep")
    }

    func add(_ batch: HealthBatch) throws {
        let p = ExportPayload(batch: batch)
        for s in p.metrics {
            try metrics.add(items(s.data), series: s.name, head: #""name":\#(string(s.name)),"units":\#(string(s.units))"#)
        }
        for s in p.categories ?? [] {
            try list("categories").add(items(s.data), series: s.name, head: #""name":\#(string(s.name))"#)
        }
        try add("workouts", p.workouts)
        try add("sleep", p.sleep)
        try add("correlations", p.correlations)
        try add("ecg", p.ecg)
        try add("heartbeatSeries", p.heartbeatSeries)
        try add("activitySummaries", p.activitySummaries)
        try add("stateOfMind", p.stateOfMind)
        try add("assessments", p.assessments)
        try add("audiograms", p.audiograms)
        try add("medicationDoses", p.medicationDoses)
        try add("visionPrescriptions", p.visionPrescriptions)
        try add("characteristics", p.characteristics)
    }

    func finish() throws {
        try metrics.end()
        let out = metrics.handle
        for (key, list) in others {
            try list.end()
            try list.handle.close()
            try out.write(contentsOf: Data(#","\#(key)":["#.utf8))
            let part = try FileHandle(forReadingFrom: list.url)
            while try autoreleasepool(invoking: {
                guard let chunk = try part.read(upToCount: 1 << 20), !chunk.isEmpty else { return false }
                try out.write(contentsOf: chunk)
                return true
            }) {}
            try part.close()
            try FileManager.default.removeItem(at: list.url)
        }
        try out.write(contentsOf: Data("}\n".utf8))
        try out.close()
    }

    private func add<T: Encodable>(_ key: String, _ records: [T]?) throws {
        guard let records, !records.isEmpty else { return }
        try list(key).add(items(records))
    }

    private func list(_ key: String) throws -> List {
        if let l = others.first(where: { $0.key == key }) { return l.list }
        let l = try List(url.deletingLastPathComponent().appendingPathComponent("\(key).part"))
        others.append((key, l))
        return l
    }

    /// The records as JSON without the brackets around them.
    private func items<T: Encodable>(_ records: [T]) throws -> Data { try encoder.encode(records).dropFirst().dropLast() }
    private func string(_ s: String) throws -> String { String(decoding: try encoder.encode(s), as: UTF8.self) }

    /// One JSON list, open at the end. Entries are either plain records or series with a name and their own `data`.
    private final class List {
        let url: URL
        let handle: FileHandle
        private var isEmpty = true
        private var series: String?

        init(_ url: URL) throws {
            try Data().write(to: url)
            self.url = url
            handle = try FileHandle(forWritingTo: url)
        }

        func add(_ items: Data) throws {
            if !isEmpty { try write(",") }
            isEmpty = false
            try handle.write(contentsOf: items)
        }

        func add(_ items: Data, series name: String, head: String) throws {
            if series == name {
                try write(",")
            } else {
                if series != nil { try write("]},") }
                try write("{\(head),\"data\":[")
                series = name
            }
            try handle.write(contentsOf: items)
        }

        func end() throws { try write(series == nil ? "]" : "]}]") }
        private func write(_ s: String) throws { try handle.write(contentsOf: Data(s.utf8)) }
    }
}
