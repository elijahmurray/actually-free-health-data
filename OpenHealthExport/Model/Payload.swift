import Foundation

/// The JSON body sent to webhooks and written to JSON files. Documented in README.md ("Receiver schema").
struct ExportPayload: Encodable, Sendable {
    static let schemaID = "open-health-export/v1"

    struct AppInfo: Encodable, Sendable {
        var name = "Actually Free Health Data"
        var version: String
    }

    struct BatchInfo: Encodable, Equatable, Sendable {
        var index: Int   // 1-based
        var count: Int
    }

    struct MetricSeries: Encodable, Equatable, Sendable {
        var name: String
        var units: String
        var data: [MetricSample]
    }

    struct CategorySeries: Encodable, Equatable, Sendable {
        var name: String
        var data: [CategorySample]
    }

    var schema = ExportPayload.schemaID
    var exportedAt: Date
    var app: AppInfo
    var test: Bool?
    var batch: BatchInfo?
    var workouts: [WorkoutRecord]
    var metrics: [MetricSeries]
    var sleep: [SleepSample]
    var deleted: [DeletedRecord]

    // Added after v1.0. Left out when empty, so receivers that don't know them see the same body as before.
    var categories: [CategorySeries]?
    var correlations: [CorrelationRecord]?
    var ecg: [ECGRecord]?
    var heartbeatSeries: [HeartbeatSeriesRecord]?
    var activitySummaries: [ActivitySummaryRecord]?
    var stateOfMind: [StateOfMindRecord]?
    var assessments: [AssessmentRecord]?
    var audiograms: [AudiogramRecord]?
    var medicationDoses: [MedicationDoseRecord]?
    var visionPrescriptions: [VisionPrescriptionRecord]?
    var characteristics: [CharacteristicRecord]?

    init(batch records: HealthBatch, exportedAt: Date = Date(), appVersion: String = AppVersion.current,
         batchInfo: BatchInfo? = nil, test: Bool? = nil) {
        self.exportedAt = exportedAt
        self.app = AppInfo(version: appVersion)
        self.test = test
        self.batch = batchInfo
        self.workouts = records.workouts
        self.metrics = HealthType.sorted(records.metrics.keys).compactMap { type in
            guard let units = type.units, let data = records.metrics[type], !data.isEmpty else { return nil }
            return MetricSeries(name: type.metricName, units: units, data: data)
        }
        self.sleep = records.sleep
        self.deleted = records.deleted
        self.categories = HealthType.sorted(records.categories.keys).compactMap { type in
            guard let data = records.categories[type], !data.isEmpty else { return nil }
            return CategorySeries(name: type.metricName, data: data)
        }.nonEmpty
        self.correlations = records.correlations.nonEmpty
        self.ecg = records.ecg.nonEmpty
        self.heartbeatSeries = records.heartbeatSeries.nonEmpty
        self.activitySummaries = records.activitySummaries.nonEmpty
        self.stateOfMind = records.stateOfMind.nonEmpty
        self.assessments = records.assessments.nonEmpty
        self.audiograms = records.audiograms.nonEmpty
        self.medicationDoses = records.medicationDoses.nonEmpty
        self.visionPrescriptions = records.visionPrescriptions.nonEmpty
        self.characteristics = records.characteristics.nonEmpty
    }

    /// An empty payload marked `"test": true`. Safe for any receiver: there's nothing in it to store.
    static func test(appVersion: String = AppVersion.current, now: Date = Date()) -> ExportPayload {
        ExportPayload(batch: HealthBatch(), exportedAt: now, appVersion: appVersion, test: true)
    }

    func encoded(pretty: Bool = false) throws -> Data {
        try ExportPayload.encoder(pretty: pretty).encode(self)
    }

    static func encoder(pretty: Bool = false) -> JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = pretty ? [.sortedKeys, .prettyPrinted, .withoutEscapingSlashes] : [.sortedKeys, .withoutEscapingSlashes]
        return e
    }
}

private extension Array {
    var nonEmpty: Self? { isEmpty ? nil : self }
}

enum AppVersion {
    static var current: String {
        let info = Bundle.main.infoDictionary
        let v = info?["CFBundleShortVersionString"] as? String ?? "0"
        let b = info?["CFBundleVersion"] as? String ?? "0"
        return "\(v) (\(b))"
    }
}

/// Rounds to a fixed number of decimals so payloads don't carry 15-digit floats.
func rounded(_ value: Double?, _ places: Int = 2) -> Double? {
    guard let value, value.isFinite else { return nil }
    let m = pow(10.0, Double(places))
    return (value * m).rounded() / m
}
