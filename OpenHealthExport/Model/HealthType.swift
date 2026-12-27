import Foundation

/// The Health data types the app can export. The raw value is stored on disk, so don't rename cases.
enum HealthType: String, CaseIterable, Codable, Identifiable, Hashable, Sendable {
    case workouts
    case heartRate
    case restingHeartRate
    case heartRateVariability
    case vo2Max
    case steps
    case activeEnergy
    case exerciseMinutes
    case sleep
    case bodyMass

    var id: String { rawValue }

    var title: String {
        switch self {
        case .workouts: "Workouts"
        case .heartRate: "Heart rate"
        case .restingHeartRate: "Resting heart rate"
        case .heartRateVariability: "Heart rate variability"
        case .vo2Max: "VO₂ max"
        case .steps: "Steps"
        case .activeEnergy: "Active energy"
        case .exerciseMinutes: "Exercise minutes"
        case .sleep: "Sleep"
        case .bodyMass: "Body weight"
        }
    }

    var subtitle: String {
        switch self {
        case .workouts: "Type, start, end, duration, active kcal, distance, avg and max heart rate"
        case .heartRate: "Every heart rate sample, in bpm"
        case .restingHeartRate: "Daily resting heart rate, in bpm"
        case .heartRateVariability: "HRV (SDNN), in ms"
        case .vo2Max: "Cardio fitness in mL/kg/min"
        case .steps: "Step count samples"
        case .activeEnergy: "Active energy samples, in kcal"
        case .exerciseMinutes: "Exercise ring minutes"
        case .sleep: "Sleep stages: in bed, core, deep, REM, awake"
        case .bodyMass: "Weight, in kg"
        }
    }

    var symbol: String {
        switch self {
        case .workouts: "figure.run"
        case .heartRate: "heart.fill"
        case .restingHeartRate: "heart.circle"
        case .heartRateVariability: "waveform.path.ecg"
        case .vo2Max: "lungs.fill"
        case .steps: "shoeprints.fill"
        case .activeEnergy: "flame.fill"
        case .exerciseMinutes: "timer"
        case .sleep: "bed.double.fill"
        case .bodyMass: "scalemass.fill"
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
        case .vo2Max: "vo2_max"
        case .steps: "step_count"
        case .activeEnergy: "active_energy"
        case .exerciseMinutes: "apple_exercise_time"
        case .sleep: "sleep_analysis"
        case .bodyMass: "weight_body_mass"
        }
    }

    /// Units for metric series (nil for workouts and sleep).
    var units: String? {
        switch self {
        case .heartRate, .restingHeartRate: "count/min"
        case .heartRateVariability: "ms"
        case .vo2Max: "mL/kg/min"
        case .steps: "count"
        case .activeEnergy: "kcal"
        case .exerciseMinutes: "min"
        case .bodyMass: "kg"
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
