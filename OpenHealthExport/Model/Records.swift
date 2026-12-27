import Foundation

/// One workout. Field names match Agent Office's simple ingest shape, plus a few extras.
struct WorkoutRecord: Codable, Equatable, Sendable {
    var id: String
    var type: String
    var start: Date
    var end: Date
    var durationMin: Double
    var activeKcal: Double?
    var distanceKm: Double?
    var distanceType: String?
    var distanceStatsMeters: [String: Double]?
    var avgHr: Double?
    var maxHr: Double?
    var source: String?
    var route: [RoutePoint]?
}

struct RoutePoint: Codable, Equatable, Sendable {
    var t: Date
    var lat: Double
    var lon: Double
    var alt: Double?
}

/// One quantity sample (heart rate, steps, ...). `date` is the sample's start; `end` is present when it differs.
struct MetricSample: Codable, Equatable, Sendable {
    var id: String
    var date: Date
    var end: Date?
    var qty: Double
    var source: String?
}

/// One sleep analysis sample.
struct SleepSample: Codable, Equatable, Sendable {
    var id: String
    var start: Date
    var end: Date
    /// inBed, asleep, core, deep, rem, awake
    var stage: String
    var source: String?
}

/// A sample that was deleted from Apple Health after it was exported. `type` is the metric name.
struct DeletedRecord: Codable, Equatable, Hashable, Sendable {
    var type: String
    var id: String
}

/// The records of one or more types, before they're wrapped in a payload.
struct HealthBatch: Equatable, Sendable {
    var workouts: [WorkoutRecord] = []
    var metrics: [HealthType: [MetricSample]] = [:]
    var sleep: [SleepSample] = []
    var deleted: [DeletedRecord] = []

    var recordCount: Int {
        workouts.count + metrics.values.reduce(0) { $0 + $1.count } + sleep.count + deleted.count
    }
    var isEmpty: Bool { recordCount == 0 }

    mutating func append(_ other: HealthBatch) {
        workouts += other.workouts
        for (type, samples) in other.metrics { metrics[type, default: []] += samples }
        sleep += other.sleep
        deleted += other.deleted
    }

    /// Counts per type, for the sync log ("3 workouts, 120 heart rate").
    var summary: String {
        var parts: [String] = []
        if !workouts.isEmpty { parts.append("\(workouts.count) workout\(workouts.count == 1 ? "" : "s")") }
        for type in HealthType.sorted(metrics.keys) {
            let n = metrics[type]?.count ?? 0
            if n > 0 { parts.append("\(n) \(type.title.lowercased())") }
        }
        if !sleep.isEmpty { parts.append("\(sleep.count) sleep") }
        if !deleted.isEmpty { parts.append("\(deleted.count) deleted") }
        return parts.isEmpty ? "nothing new" : parts.joined(separator: ", ")
    }

    /// Splits into batches of at most `maxRecords` records each, keeping order. Route points don't count.
    func split(maxRecords: Int) -> [HealthBatch] {
        let limit = max(1, maxRecords)
        guard recordCount > limit else { return isEmpty ? [] : [self] }
        var out: [HealthBatch] = []
        var current = HealthBatch()
        func push() { if !current.isEmpty { out.append(current); current = HealthBatch() } }
        func room() { if current.recordCount >= limit { push() } }
        for w in workouts { room(); current.workouts.append(w) }
        for type in HealthType.sorted(metrics.keys) {
            for s in metrics[type] ?? [] { room(); current.metrics[type, default: []].append(s) }
        }
        for s in sleep { room(); current.sleep.append(s) }
        for d in deleted { room(); current.deleted.append(d) }
        push()
        return out
    }
}
