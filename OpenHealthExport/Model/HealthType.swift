import Foundation

/// A Health data type the app can export. The raw value is stored on disk (settings, destinations, anchors), so
/// never rename one. Everything else about a type lives in `HealthTypeCatalog`.
struct HealthType: RawRepresentable, Hashable, Codable, Identifiable, CaseIterable, Sendable {
    let rawValue: String

    init?(rawValue: String) {
        guard HealthTypeCatalog.byID[rawValue] != nil else { return nil }
        self.rawValue = rawValue
    }

    /// For ids that are known to be in the catalog (the constants below are checked by a test).
    private init(known rawValue: String) { self.rawValue = rawValue }

    var id: String { rawValue }

    static let workouts = HealthType(known: "workouts")
    static let heartRate = HealthType(known: "heartRate")
    static let restingHeartRate = HealthType(known: "restingHeartRate")
    /// SDNN. RMSSD is a different statistic with its own type and its own metric name; never merge the two.
    static let heartRateVariability = HealthType(known: "heartRateVariability")
    static let heartRateVariabilityRMSSD = HealthType(known: "heartRateVariabilityRMSSD")
    static let steps = HealthType(known: "steps")
    static let activeEnergy = HealthType(known: "activeEnergy")
    static let exerciseMinutes = HealthType(known: "exerciseMinutes")
    static let sleep = HealthType(known: "sleep")
    static let bodyMass = HealthType(known: "bodyMass")
    static let ecg = HealthType(known: "ecg")

    /// The nine types from version 1.0, in their original order. A fresh install starts with these; everything
    /// else is opt-in.
    private static let original: [HealthType] = [.workouts, .heartRate, .restingHeartRate, .heartRateVariability, .steps,
                                                 .activeEnergy, .exerciseMinutes, .sleep, .bodyMass]
    static let defaultTypes = Set(original)

    /// Every type in the catalog, original nine first (so payloads keep their order). Some may not exist on this
    /// iOS version; see `available`.
    static let allCases: [HealthType] = original + HealthTypeCatalog.all.map { HealthType(known: $0.id) }.filter { !defaultTypes.contains($0) }

    /// The types this version of iOS has.
    static let available: [HealthType] = allCases.filter(\.isAvailable)

    /// What the Agent Office preset sends: the things its ingest keeps.
    static let agentOfficeTypes: Set<HealthType> = [.workouts, .restingHeartRate, .steps, .activeEnergy, .exerciseMinutes]

    var info: HealthTypeInfo { HealthTypeCatalog.byID[rawValue]! }
    var title: String { info.title }
    var subtitle: String { info.subtitle }
    var symbol: String { info.symbol ?? info.group.symbol }
    var group: HealthTypeGroup { info.group }
    /// The name used in the payload (`metrics[].name`, `categories[].name`, `deleted[].type`, file names).
    /// Names follow Health Auto Export's where it has one, so existing receivers understand them.
    var metricName: String { info.metricName }
    /// Units for metric series (nil for everything that isn't a plain number).
    var units: String? { info.units }
    var isMetric: Bool { units != nil }
    var isAvailable: Bool { info.minimumOS.isAvailable }

    private static let order: [HealthType: Int] =
        Dictionary(uniqueKeysWithValues: allCases.enumerated().map { ($0.element, $0.offset) })

    /// Stable display order.
    static func sorted(_ types: some Sequence<HealthType>) -> [HealthType] {
        Set(types).sorted { order[$0, default: .max] < order[$1, default: .max] }
    }

    /// Reads a stored list, skipping ids this version doesn't know (say, after going back to an older build)
    /// instead of failing the whole file.
    static func lossySet(_ rawValues: [String]) -> Set<HealthType> { Set(rawValues.compactMap(HealthType.init(rawValue:))) }
}

/// The iOS version a type first appeared in, written like 17.0 or 27.3.
struct MinimumOS: Equatable, Sendable, ExpressibleByFloatLiteral {
    var major: Int
    var minor: Int

    init(floatLiteral value: Double) {
        major = Int(value)
        minor = Int(((value - Double(Int(value))) * 10).rounded())
    }

    var isAvailable: Bool {
        ProcessInfo.processInfo.isOperatingSystemAtLeast(OperatingSystemVersion(majorVersion: major, minorVersion: minor, patchVersion: 0))
    }
}

enum HealthTypeGroup: String, CaseIterable, Identifiable, Sendable {
    case activity, sport, heart, sleep, body, vitals, nutrition, mobility, hearing, other
    case symptoms, reproductive, mental, medical, profile

    var id: String { rawValue }

    var title: String {
        switch self {
        case .activity: "Activity"
        case .sport: "Workout details"
        case .heart: "Heart"
        case .sleep: "Sleep"
        case .body: "Body measurements"
        case .vitals: "Vitals & breathing"
        case .nutrition: "Nutrition"
        case .mobility: "Mobility"
        case .hearing: "Hearing"
        case .other: "Other"
        case .symptoms: "Symptoms"
        case .reproductive: "Cycle & reproductive health"
        case .mental: "Mental wellbeing"
        case .medical: "Medications & prescriptions"
        case .profile: "Profile"
        }
    }

    var symbol: String {
        switch self {
        case .activity: "flame.fill"
        case .sport: "figure.outdoor.cycle"
        case .heart: "heart.fill"
        case .sleep: "bed.double.fill"
        case .body: "figure"
        case .vitals: "lungs.fill"
        case .nutrition: "fork.knife"
        case .mobility: "figure.walk"
        case .hearing: "ear"
        case .other: "square.grid.2x2"
        case .symptoms: "bandage"
        case .reproductive: "circle.dotted"
        case .mental: "brain.head.profile"
        case .medical: "pills.fill"
        case .profile: "person.text.rectangle"
        }
    }

    /// Marked in the picker, and never on unless the user turns it on.
    var isSensitive: Bool {
        switch self {
        case .symptoms, .reproductive, .mental, .medical, .profile: true
        default: false
        }
    }

    /// The types of this group that exist on this iOS version, in catalog order.
    var types: [HealthType] {
        HealthTypeCatalog.all.filter { $0.group == self && $0.minimumOS.isAvailable }.compactMap { HealthType(rawValue: $0.id) }
    }
}
