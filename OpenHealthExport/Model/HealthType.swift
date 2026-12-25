import Foundation

/// The Health data types the app can export. The raw value is stored on disk, so don't rename cases.
enum HealthType: String, CaseIterable, Codable, Identifiable, Hashable, Sendable {
    case workouts
    case heartRate
    case restingHeartRate
    case heartRateVariability
    case steps
    case walkingRunningDistance
    case activeEnergy
    case exerciseMinutes
    case sleep
    case mindfulMinutes
    case bodyMass
    case bodyFat

    var id: String { rawValue }

    var title: String {
        switch self {
        case .workouts: "Workouts"
        case .heartRate: "Heart rate"
        case .restingHeartRate: "Resting heart rate"
        case .heartRateVariability: "Heart rate variability"
        case .steps: "Steps"
        case .walkingRunningDistance: "Walking + running distance"
        case .activeEnergy: "Active energy"
        case .exerciseMinutes: "Exercise minutes"
        case .sleep: "Sleep"
        case .mindfulMinutes: "Mindful minutes"
        case .bodyMass: "Body weight"
        case .bodyFat: "Body fat"
        }
    }

    var subtitle: String {
        switch self {
        case .workouts: "Type, start, end, duration, active kcal, distance, avg and max heart rate"
        case .heartRate: "Every heart rate sample, in bpm"
        case .restingHeartRate: "Daily resting heart rate, in bpm"
        case .heartRateVariability: "HRV (SDNN), in ms"
        case .steps: "Step count samples"
        case .walkingRunningDistance: "Distance samples, in km"
        case .activeEnergy: "Active energy samples, in kcal"
        case .exerciseMinutes: "Exercise ring minutes"
        case .sleep: "Sleep stages: in bed, core, deep, REM, awake"
        case .mindfulMinutes: "Mindful sessions, in minutes"
        case .bodyMass: "Weight, in kg"
        case .bodyFat: "Body fat percentage"
        }
    }

    var symbol: String {
        switch self {
        case .workouts: "figure.run"
        case .heartRate: "heart.fill"
        case .restingHeartRate: "heart.circle"
        case .heartRateVariability: "waveform.path.ecg"
        case .steps: "shoeprints.fill"
        case .walkingRunningDistance: "figure.walk"
        case .activeEnergy: "flame.fill"
        case .exerciseMinutes: "timer"
        case .sleep: "bed.double.fill"
        case .mindfulMinutes: "brain.head.profile"
        case .bodyMass: "scalemass.fill"
        case .bodyFat: "percent"
        }
    }

    /// The name used in the payload. Workouts and sleep have their own top-level arrays; everything else is
    /// a metric series with this name. Names follow Health Auto Export's, so existing receivers understand them.
    var metricName: String {
        switch self {
        case .workouts: "workouts"
        case .heartRate: "heart_rate"
        case .restingHeartRate: "resting_heart_rate"
        case .heartRateVariability: "heart_rate_variability"
        case .steps: "step_count"
        case .walkingRunningDistance: "walking_running_distance"
        case .activeEnergy: "active_energy"
        case .exerciseMinutes: "apple_exercise_time"
        case .sleep: "sleep_analysis"
        case .mindfulMinutes: "mindful_minutes"
        case .bodyMass: "weight_body_mass"
        case .bodyFat: "body_fat_percentage"
        }
    }

    /// Units for metric series (nil for workouts and sleep).
    var units: String? {
        switch self {
        case .heartRate, .restingHeartRate: "count/min"
        case .heartRateVariability: "ms"
        case .steps: "count"
        case .walkingRunningDistance: "km"
        case .activeEnergy: "kcal"
        case .exerciseMinutes, .mindfulMinutes: "min"
        case .bodyMass: "kg"
        case .bodyFat: "%"
        case .workouts, .sleep: nil
        }
    }

    var isMetric: Bool { units != nil }

    /// What the Agent Office preset sends: the things its ingest keeps.
    static let agentOfficeTypes: Set<HealthType> = [.workouts, .restingHeartRate, .steps, .activeEnergy, .exerciseMinutes]

    /// Stable display order.
    static func sorted(_ types: some Sequence<HealthType>) -> [HealthType] {
        let set = Set(types)
        return allCases.filter { set.contains($0) }
    }
}
