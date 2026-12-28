import Foundation

/// A HealthKit metadata value. Dates become ISO 8601 strings and quantities become strings with their unit.
enum MetadataValue: Codable, Equatable, Sendable {
    case bool(Bool)
    case number(Double)
    case string(String)

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let b = try? c.decode(Bool.self) { self = .bool(b) }
        else if let n = try? c.decode(Double.self) { self = .number(n) }
        else { self = .string(try c.decode(String.self)) }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case let .bool(b): try c.encode(b)
        case let .number(n): try c.encode(n)
        case let .string(s): try c.encode(s)
        }
    }

    var text: String {
        switch self {
        case let .bool(b): b ? "true" : "false"
        case let .number(n): CSVExport.num(n)
        case let .string(s): s
        }
    }
}

typealias Metadata = [String: MetadataValue]

/// One workout. Field names match Agent Office's simple ingest shape, plus a few extras.
struct WorkoutRecord: Codable, Equatable, Sendable {
    var id: String
    var type: String
    var start: Date
    var end: Date
    var durationMin: Double
    var activeKcal: Double?
    var distanceKm: Double?
    var avgHr: Double?
    var maxHr: Double?
    var source: String?
    var route: [RoutePoint]?
    var stats: [WorkoutStat]?
    var zones: [WorkoutZones]?
    var events: [WorkoutEvent]?
    var activities: [WorkoutPart]?
    var metadata: Metadata?
}

/// One quantity over a workout: a sum for things that add up (distance), otherwise average, minimum and maximum.
struct WorkoutStat: Codable, Equatable, Sendable {
    var name: String
    var units: String
    var sum: Double?
    var avg: Double?
    var min: Double?
    var max: Double?
}

/// Time in each zone, as Apple calculated it (iOS 27+).
struct WorkoutZones: Codable, Equatable, Sendable {
    struct Zone: Codable, Equatable, Sendable {
        /// The lowest zone has no `min`, the highest no `max`.
        var min: Double?
        var max: Double?
        var durationMin: Double
    }
    var name: String
    var units: String
    /// system, user, app
    var setBy: String
    var zones: [Zone]
}

/// Pauses, laps, segments and markers.
struct WorkoutEvent: Codable, Equatable, Sendable {
    var type: String
    var start: Date
    var end: Date?
}

/// One part of a multisport or interval workout.
struct WorkoutPart: Codable, Equatable, Sendable {
    var id: String
    var type: String
    var start: Date
    var end: Date?
    var durationMin: Double
    var stats: [WorkoutStat]?
    var zones: [WorkoutZones]?
}

struct RoutePoint: Codable, Equatable, Sendable {
    var t: Date
    var lat: Double
    var lon: Double
    var alt: Double?
    /// m/s
    var speed: Double?
    /// How far off the position may be, in meters.
    var acc: Double?
}

/// One quantity sample (heart rate, steps, ...). `date` is the sample's start; `end` is present when it differs.
struct MetricSample: Codable, Equatable, Sendable {
    var id: String
    var date: Date
    var end: Date?
    var qty: Double
    var source: String?
    var metadata: Metadata?
}

/// One sleep analysis sample.
struct SleepSample: Codable, Equatable, Sendable {
    var id: String
    var start: Date
    var end: Date
    /// inBed, asleep, core, deep, rem, awake
    var stage: String
    var source: String?
    var metadata: Metadata?
}

/// One category sample other than sleep: an alert, a symptom, a stand hour, ...
struct CategorySample: Codable, Equatable, Sendable {
    var id: String
    var start: Date
    var end: Date
    /// A readable name for HealthKit's integer, like "moderate". See `CategoryValues`.
    var value: String
    var rawValue: Int
    var source: String?
    var metadata: Metadata?
}

struct ECGRecord: Codable, Equatable, Sendable {
    var id: String
    var start: Date
    var end: Date
    var classification: String
    /// notSet, none, present
    var symptoms: String
    var avgHr: Double?
    var samplingHz: Double?
    var voltageCount: Int
    /// The waveform, evenly spaced at `samplingHz` from `start`. Only when the user turned it on.
    var microvolts: [Double]?
    var source: String?
    var metadata: Metadata?
}

struct HeartbeatSeriesRecord: Codable, Equatable, Sendable {
    var id: String
    var start: Date
    var end: Date
    /// Seconds since `start`, one per beat.
    var beats: [Double]
    /// Indexes into `beats` where one or more beats before it are missing. Don't use the interval leading up to them.
    var gapsBefore: [Int]
    var source: String?
    var metadata: Metadata?
}

struct ActivitySummaryRecord: Codable, Equatable, Sendable {
    /// Stable per day ("activity_summary-2026-12-14"), because HealthKit has no id for these. A later record
    /// with the same id replaces the earlier one.
    var id: String
    /// Local calendar day, YYYY-MM-DD.
    var date: String
    var activeKcal: Double
    var activeKcalGoal: Double
    var moveMin: Double
    var moveMinGoal: Double
    var exerciseMin: Double
    var exerciseMinGoal: Double?
    var standHours: Double
    var standHoursGoal: Double?
}

struct StateOfMindRecord: Codable, Equatable, Sendable {
    var id: String
    var date: Date
    /// momentary_emotion, daily_mood
    var kind: String
    /// -1 (very unpleasant) to 1 (very pleasant)
    var valence: Double
    var valenceClassification: String
    var labels: [String]
    var associations: [String]
    var source: String?
    var metadata: Metadata?
}

struct AssessmentRecord: Codable, Equatable, Sendable {
    var id: String
    /// gad7, phq9
    var type: String
    var date: Date
    var score: Int
    var risk: String
    var answers: [Int]
    var source: String?
    var metadata: Metadata?
}

struct AudiogramRecord: Codable, Equatable, Sendable {
    struct Point: Codable, Equatable, Sendable {
        var hz: Double
        var leftDb: Double?
        var rightDb: Double?
    }
    var id: String
    var start: Date
    var end: Date
    var points: [Point]
    var source: String?
    var metadata: Metadata?
}

struct MedicationDoseRecord: Codable, Equatable, Sendable {
    var id: String
    var start: Date
    var end: Date
    var medication: String?
    var nickname: String?
    /// taken, skipped, snoozed, notInteracted, notificationNotSent, notLogged
    var status: String
    /// asNeeded, scheduled
    var schedule: String
    var scheduledDate: Date?
    var dose: Double?
    var scheduledDose: Double?
    var units: String
    var source: String?
    var metadata: Metadata?
}

struct VisionPrescriptionRecord: Codable, Equatable, Sendable {
    struct Lens: Codable, Equatable, Sendable {
        var sphere: Double
        var cylinder: Double?
        var axisDeg: Double?
        var add: Double?
        var baseCurveMm: Double?
        var diameterMm: Double?
        var vertexDistanceMm: Double?
        var pupillaryDistanceFarMm: Double?
        var pupillaryDistanceNearMm: Double?
    }
    var id: String
    /// glasses, contacts
    var type: String
    var issued: Date
    var expires: Date?
    var right: Lens?
    var left: Lens?
    var brand: String?
    var source: String?
    var metadata: Metadata?
}

/// Which samples belong together: the two halves of a blood pressure reading, the nutrients of a meal.
struct CorrelationRecord: Codable, Equatable, Sendable {
    struct Member: Codable, Equatable, Sendable {
        /// The member's metric name, like "blood_pressure_systolic".
        var type: String
        var id: String
    }
    var id: String
    /// blood_pressure, food
    var type: String
    var start: Date
    var end: Date
    var samples: [Member]
    var source: String?
    var metadata: Metadata?
}

/// Something from the Health profile, like blood type. Sent again when it changes.
struct CharacteristicRecord: Codable, Equatable, Sendable {
    /// Same as `name`: there is only ever one.
    var id: String
    var name: String
    var value: String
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
    var categories: [HealthType: [CategorySample]] = [:]
    var correlations: [CorrelationRecord] = []
    var ecg: [ECGRecord] = []
    var heartbeatSeries: [HeartbeatSeriesRecord] = []
    var activitySummaries: [ActivitySummaryRecord] = []
    var stateOfMind: [StateOfMindRecord] = []
    var assessments: [AssessmentRecord] = []
    var audiograms: [AudiogramRecord] = []
    var medicationDoses: [MedicationDoseRecord] = []
    var visionPrescriptions: [VisionPrescriptionRecord] = []
    var characteristics: [CharacteristicRecord] = []
    var deleted: [DeletedRecord] = []

    /// The plain arrays that were added after v1.0, so counting, merging and splitting can treat them alike.
    private struct Field: @unchecked Sendable {
        var name: String
        var count: (HealthBatch) -> Int
        var append: (inout HealthBatch, HealthBatch) -> Void
        /// Single-record batches, in order.
        var singles: (HealthBatch) -> [HealthBatch]

        init<T>(_ name: String, _ path: WritableKeyPath<HealthBatch, [T]>) {
            self.name = name
            count = { $0[keyPath: path].count }
            append = { $0[keyPath: path] += $1[keyPath: path] }
            singles = { $0[keyPath: path].map { r in var b = HealthBatch(); b[keyPath: path] = [r]; return b } }
        }
    }

    private static let fields: [Field] = [
        Field("groupings", \.correlations), Field("ECGs", \.ecg), Field("beat-to-beat series", \.heartbeatSeries),
        Field("activity rings", \.activitySummaries), Field("state of mind", \.stateOfMind),
        Field("questionnaires", \.assessments), Field("audiograms", \.audiograms),
        Field("medication doses", \.medicationDoses), Field("vision prescriptions", \.visionPrescriptions),
        Field("profile", \.characteristics),
    ]

    var recordCount: Int {
        workouts.count + metrics.values.reduce(0) { $0 + $1.count } + sleep.count
            + categories.values.reduce(0) { $0 + $1.count }
            + Self.fields.reduce(0) { $0 + $1.count(self) } + deleted.count
    }
    var isEmpty: Bool { recordCount == 0 }

    mutating func append(_ other: HealthBatch) {
        workouts += other.workouts
        for (type, samples) in other.metrics { metrics[type, default: []] += samples }
        sleep += other.sleep
        for (type, samples) in other.categories { categories[type, default: []] += samples }
        for f in Self.fields { f.append(&self, other) }
        deleted += other.deleted
    }

    /// Counts per type, for the sync log ("3 workouts, 120 heart rate").
    var summary: String { counts.summary }

    var counts: RecordCounts {
        var c = RecordCounts()
        c.add(workouts.count, "workouts")
        for type in HealthType.sorted(metrics.keys) { c.add(metrics[type]?.count ?? 0, type.title.lowercasedFirst) }
        c.add(sleep.count, "sleep")
        for type in HealthType.sorted(categories.keys) { c.add(categories[type]?.count ?? 0, type.title.lowercasedFirst) }
        for f in Self.fields { c.add(f.count(self), f.name) }
        c.deleted = deleted.count
        return c
    }

    /// Splits into batches of at most `maxRecords` records each, keeping order. Route points don't count.
    func split(maxRecords: Int) -> [HealthBatch] {
        let limit = max(1, maxRecords)
        guard recordCount > limit else { return isEmpty ? [] : [self] }
        var out: [HealthBatch] = []
        var current = HealthBatch()
        var count = 0
        func push() { if count > 0 { out.append(current); current = HealthBatch(); count = 0 } }
        func room() { if count >= limit { push() }; count += 1 }
        for w in workouts { room(); current.workouts.append(w) }
        for type in HealthType.sorted(metrics.keys) {
            for s in metrics[type] ?? [] { room(); current.metrics[type, default: []].append(s) }
        }
        for s in sleep { room(); current.sleep.append(s) }
        for type in HealthType.sorted(categories.keys) {
            for s in categories[type] ?? [] { room(); current.categories[type, default: []].append(s) }
        }
        for f in Self.fields { for single in f.singles(self) { room(); f.append(&current, single) } }
        for d in deleted { room(); current.deleted.append(d) }
        push()
        return out
    }
}

/// How many records of each kind were sent. A sync keeps this instead of the records: a first sync can send millions,
/// and holding on to them uses so much memory that iOS may end the app.
struct RecordCounts: Equatable, Sendable {
    /// In the order they were first added.
    private var kinds: [(name: String, count: Int)] = []
    var deleted = 0

    var recordCount: Int { kinds.reduce(deleted) { $0 + $1.count } }
    var isEmpty: Bool { recordCount == 0 }

    mutating func add(_ count: Int, _ name: String) {
        guard count > 0 else { return }
        if let i = kinds.firstIndex(where: { $0.name == name }) { kinds[i].count += count } else { kinds.append((name, count)) }
    }

    mutating func add(_ other: RecordCounts) {
        for k in other.kinds { add(k.count, k.name) }
        deleted += other.deleted
    }

    var summary: String {
        var parts = kinds.map { $0.name == "workouts" && $0.count == 1 ? "1 workout" : "\($0.count) \($0.name)" }
        if deleted > 0 { parts.append("\(deleted) deleted") }
        return parts.isEmpty ? "nothing new" : parts.joined(separator: ", ")
    }

    static func == (a: RecordCounts, b: RecordCounts) -> Bool {
        a.deleted == b.deleted && a.kinds.elementsEqual(b.kinds) { $0 == $1 }
    }
}

extension String {
    /// "Heart rate" → "heart rate", but "VO2 max" and "HRV (RMSSD)" keep their capitals.
    var lowercasedFirst: String {
        guard count > 1, dropFirst().first?.isLowercase == true else { return self }
        return prefix(1).lowercased() + dropFirst()
    }
}
