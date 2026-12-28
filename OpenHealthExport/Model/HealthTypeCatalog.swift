import Foundation

/// How a type is stored in HealthKit, which decides how it's read and where it goes in the payload.
/// Identifiers are strings without their `HK…TypeIdentifier` prefix, so types that are newer than the SDK the app
/// is built with still work. `scripts/check_healthkit_types.py` compares this list with the SDK's headers.
enum HealthTypeKind: Equatable, Sendable {
    case workout
    case sleep
    /// `unit` is a HealthKit unit string. `scale` turns HealthKit's 0–1 fractions into the percentages we export.
    case quantity(String, unit: String, scale: Double)
    case category(String, CategoryValues)
    /// Exported as links between samples (which reading belongs to which), not as values.
    case correlation(String)
    case ecg
    case heartbeatSeries
    case activitySummary
    case stateOfMind
    case scoredAssessment(String)
    case audiogram
    case medicationDose
    case visionPrescription
    case characteristic(String)
}

/// The names exported for a category sample's integer value.
enum CategoryValues: String, CaseIterable, Sendable {
    /// The sample's existence is the information (an event, a session).
    case event
    case severity, presence, appetite, standHour, walkingSteadiness, audioExposure, headphoneExposure, lowCardioFitness
    case bleeding, cervicalMucus, contraceptive, ovulationTest, testResult, menopausalState

    var names: [Int: String] {
        switch self {
        case .event: [0: "event"]
        case .severity: [0: "unspecified", 1: "notPresent", 2: "mild", 3: "moderate", 4: "severe"]
        case .presence: [0: "present", 1: "notPresent"]
        case .appetite: [0: "unspecified", 1: "noChange", 2: "decreased", 3: "increased"]
        case .standHour: [0: "stood", 1: "idle"]
        case .walkingSteadiness: [1: "initialLow", 2: "initialVeryLow", 3: "repeatLow", 4: "repeatVeryLow"]
        case .audioExposure: [1: "momentaryLimit"]
        case .headphoneExposure: [1: "sevenDayLimit"]
        case .lowCardioFitness: [1: "lowFitness"]
        case .bleeding: [1: "unspecified", 2: "light", 3: "medium", 4: "heavy", 5: "none"]
        case .cervicalMucus: [1: "dry", 2: "sticky", 3: "creamy", 4: "watery", 5: "eggWhite"]
        case .contraceptive: [1: "unspecified", 2: "implant", 3: "injection", 4: "intrauterineDevice",
                              5: "intravaginalRing", 6: "oral", 7: "patch"]
        case .ovulationTest: [1: "negative", 2: "luteinizingHormoneSurge", 3: "indeterminate", 4: "estrogenSurge"]
        case .testResult: [1: "negative", 2: "positive", 3: "indeterminate"]
        case .menopausalState: [1: "menopause", 2: "perimenopause", 3: "none"]
        }
    }

    func name(_ value: Int) -> String { names[value] ?? "unknown" }
}

struct HealthTypeInfo: Sendable {
    var id: String
    var title: String
    var subtitle: String
    var symbol: String?
    var metricName: String
    var units: String?
    var group: HealthTypeGroup
    var kind: HealthTypeKind
    var minimumOS: MinimumOS
}

enum HealthTypeCatalog {
    static let all: [HealthTypeInfo] = activity + sport + heart + sleep + body + vitals + nutrition + mobility + hearing
        + other + symptoms + reproductive + mental + medical + profile

    static let byID: [String: HealthTypeInfo] = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })

    /// HealthKit unit strings for the unit names we export, where the two differ.
    private static let healthKitUnits = ["ml/(kg*min)": "ml/kg*min", "kcal/(kg*hr)": "kcal/kg*hr"]

    /// A quantity type. The id defaults to HealthKit's identifier with a lowercase first letter.
    private static func q(_ hk: String, _ title: String, _ metric: String, _ units: String, _ group: HealthTypeGroup,
                          id: String? = nil, _ subtitle: String? = nil, symbol: String? = nil, ios: MinimumOS = 8.0) -> HealthTypeInfo {
        HealthTypeInfo(id: id ?? lowerFirst(hk), title: title, subtitle: subtitle ?? "In \(units)", symbol: symbol, metricName: metric,
                       units: units, group: group,
                       kind: .quantity(hk, unit: healthKitUnits[units] ?? units, scale: units == "%" ? 100 : 1), minimumOS: ios)
    }

    private static func c(_ hk: String, id: String? = nil, _ title: String, _ metric: String, _ values: CategoryValues, _ group: HealthTypeGroup,
                          _ subtitle: String? = nil, symbol: String? = nil, ios: MinimumOS) -> HealthTypeInfo {
        let fallback = values == .event ? "Start and end of each entry"
            : values.names.sorted { $0.key < $1.key }.map { words($0.value) }.joined(separator: ", ").capitalizedFirst
        return HealthTypeInfo(id: id ?? lowerFirst(hk), title: title, subtitle: subtitle ?? fallback, symbol: symbol, metricName: metric,
                              units: nil, group: group, kind: .category(hk, values), minimumOS: ios)
    }

    private static func special(_ id: String, _ title: String, _ metric: String, _ kind: HealthTypeKind, _ group: HealthTypeGroup,
                                _ subtitle: String, symbol: String? = nil, ios: MinimumOS) -> HealthTypeInfo {
        HealthTypeInfo(id: id, title: title, subtitle: subtitle, symbol: symbol, metricName: metric, units: nil,
                       group: group, kind: kind, minimumOS: ios)
    }

    private static func lowerFirst(_ s: String) -> String { s.prefix(1).lowercased() + s.dropFirst() }

    /// "initialVeryLow" → "initial very low"
    private static func words(_ s: String) -> String {
        s.reduce(into: "") { $0 += $1.isUppercase ? " " + $1.lowercased() : String($1) }
    }

    // MARK: Activity

    private static let activity: [HealthTypeInfo] = [
        special("workouts", "Workouts", "workouts", .workout, .activity,
                "Type, start, end, duration, active kcal, distance, avg and max heart rate", symbol: "figure.run", ios: 8.0),
        q("StepCount", "Steps", "step_count", "count", .activity, id: "steps", "Step count samples", symbol: "shoeprints.fill"),
        q("ActiveEnergyBurned", "Active energy", "active_energy", "kcal", .activity, id: "activeEnergy",
          "Active energy samples, in kcal", symbol: "flame.fill"),
        q("AppleExerciseTime", "Exercise minutes", "apple_exercise_time", "min", .activity, id: "exerciseMinutes",
          "Exercise ring minutes", symbol: "timer", ios: 9.3),
        q("BasalEnergyBurned", "Resting energy", "basal_energy_burned", "kcal", .activity),
        q("DistanceWalkingRunning", "Walking + running distance", "walking_running_distance", "m", .activity),
        q("FlightsClimbed", "Flights climbed", "flights_climbed", "count", .activity),
        q("AppleMoveTime", "Move minutes", "apple_move_time", "min", .activity, ios: 14.5),
        q("AppleStandTime", "Stand minutes", "apple_stand_time", "min", .activity, ios: 13.0),
        c("AppleStandHour", "Stand hours", "apple_stand_hour", .standHour, .activity, ios: 9.0),
        special("activitySummary", "Activity rings", "activity_summary", .activitySummary, .activity,
                "One row per day: move, exercise and stand, with goals", symbol: "circle.circle", ios: 9.3),
        q("PhysicalEffort", "Physical effort", "physical_effort", "kcal/(kg*hr)", .activity, ios: 17.0),
        q("PushCount", "Wheelchair pushes", "push_count", "count", .activity, ios: 10.0),
        q("DistanceWheelchair", "Wheelchair distance", "wheelchair_distance", "m", .activity, ios: 10.0),
        q("NikeFuel", "NikeFuel", "nike_fuel", "count", .activity),
    ]

    // MARK: Workout details

    private static let sport: [HealthTypeInfo] = [
        q("WorkoutEffortScore", "Workout effort", "workout_effort_score", "appleEffortScore", .sport, "Your rating, 1 to 10", ios: 18.0),
        q("EstimatedWorkoutEffortScore", "Estimated workout effort", "estimated_workout_effort_score", "appleEffortScore", .sport,
          "Apple's estimate, 1 to 10", ios: 18.0),
        q("RunningSpeed", "Running speed", "running_speed", "m/s", .sport, ios: 16.0),
        q("RunningPower", "Running power", "running_power", "W", .sport, ios: 16.0),
        q("RunningStrideLength", "Running stride length", "running_stride_length", "m", .sport, ios: 16.0),
        q("RunningVerticalOscillation", "Running vertical oscillation", "running_vertical_oscillation", "cm", .sport, ios: 16.0),
        q("RunningGroundContactTime", "Running ground contact time", "running_ground_contact_time", "ms", .sport, ios: 16.0),
        q("DistanceCycling", "Cycling distance", "cycling_distance", "m", .sport),
        q("CyclingSpeed", "Cycling speed", "cycling_speed", "m/s", .sport, ios: 17.0),
        q("CyclingPower", "Cycling power", "cycling_power", "W", .sport, ios: 17.0),
        q("CyclingCadence", "Cycling cadence", "cycling_cadence", "count/min", .sport, ios: 17.0),
        q("CyclingFunctionalThresholdPower", "Cycling FTP", "cycling_functional_threshold_power", "W", .sport, ios: 17.0),
        q("DistanceSwimming", "Swimming distance", "swimming_distance", "m", .sport, ios: 10.0),
        q("SwimmingStrokeCount", "Swimming strokes", "swimming_stroke_count", "count", .sport, ios: 10.0),
        q("DistanceRowing", "Rowing distance", "rowing_distance", "m", .sport, ios: 18.0),
        q("RowingSpeed", "Rowing speed", "rowing_speed", "m/s", .sport, ios: 18.0),
        q("DistancePaddleSports", "Paddle sports distance", "paddle_sports_distance", "m", .sport, ios: 18.0),
        q("PaddleSportsSpeed", "Paddle sports speed", "paddle_sports_speed", "m/s", .sport, ios: 18.0),
        q("DistanceCrossCountrySkiing", "Cross-country skiing distance", "cross_country_skiing_distance", "m", .sport, ios: 18.0),
        q("CrossCountrySkiingSpeed", "Cross-country skiing speed", "cross_country_skiing_speed", "m/s", .sport, ios: 18.0),
        q("DistanceDownhillSnowSports", "Downhill snow sports distance", "distance_downhill_snow_sports", "m", .sport, ios: 11.2),
        q("DistanceSkatingSports", "Skating sports distance", "skating_sports_distance", "m", .sport, ios: 18.0),
        q("UnderwaterDepth", "Underwater depth", "underwater_depth", "m", .sport, ios: 16.0),
        q("WaterTemperature", "Water temperature", "underwater_temperature", "degC", .sport, ios: 16.0),
    ]

    // MARK: Heart

    private static let heart: [HealthTypeInfo] = [
        q("HeartRate", "Heart rate", "heart_rate", "count/min", .heart, "Every heart rate sample, in bpm", symbol: "heart.fill"),
        q("RestingHeartRate", "Resting heart rate", "resting_heart_rate", "count/min", .heart, "Daily resting heart rate, in bpm",
          symbol: "heart.circle", ios: 11.0),
        q("HeartRateVariabilitySDNN", "Heart rate variability", "heart_rate_variability", "ms", .heart, id: "heartRateVariability",
          "HRV (SDNN), in ms", symbol: "waveform.path.ecg", ios: 11.0),
        q("HeartRateVariabilityRMSSD", "HRV (RMSSD)", "heart_rate_variability_rmssd", "ms", .heart,
          "A different statistic from SDNN, in ms. Kept separate.", symbol: "waveform.path.ecg", ios: 27.0),
        special("heartbeatSeries", "Beat-to-beat series", "heartbeat_series", .heartbeatSeries, .heart,
                "The single beats behind HRV readings", symbol: "waveform", ios: 13.0),
        q("WalkingHeartRateAverage", "Walking heart rate", "walking_heart_rate_average", "count/min", .heart,
          "Daily walking average, in bpm", ios: 11.0),
        q("HeartRateRecoveryOneMinute", "Heart rate recovery", "cardio_recovery", "count/min", .heart,
          "Drop in the first minute after a workout", ios: 16.0),
        q("VO2Max", "VO2 max", "vo2_max", "ml/(kg*min)", .heart, id: "vo2Max", ios: 11.0),
        special("ecg", "ECG", "ecg", .ecg, .heart, "Classification, average heart rate and symptoms status", symbol: "waveform.path.ecg.rectangle", ios: 14.0),
        c("LowHeartRateEvent", "Low heart rate alerts", "low_heart_rate_event", .event, .heart, ios: 12.2),
        c("HighHeartRateEvent", "High heart rate alerts", "high_heart_rate_event", .event, .heart, ios: 12.2),
        c("IrregularHeartRhythmEvent", "Irregular rhythm alerts", "irregular_heart_rhythm_event", .event, .heart, ios: 12.2),
        q("AtrialFibrillationBurden", "AFib burden", "atrial_fibrillation_burden", "%", .heart, ios: 16.0),
        c("LowCardioFitnessEvent", "Low cardio fitness alerts", "low_cardio_fitness_event", .lowCardioFitness, .heart, ios: 14.3),
        c("HypertensionEvent", "Hypertension alerts", "hypertension_event", .event, .heart, ios: 26.2),
        q("BloodPressureSystolic", "Blood pressure, systolic", "blood_pressure_systolic", "mmHg", .heart),
        q("BloodPressureDiastolic", "Blood pressure, diastolic", "blood_pressure_diastolic", "mmHg", .heart),
        special("bloodPressure", "Blood pressure pairs", "blood_pressure", .correlation("BloodPressure"), .heart,
                "Which systolic and diastolic value belong together. Also asks for both.", ios: 8.0),
        q("PeripheralPerfusionIndex", "Peripheral perfusion index", "peripheral_perfusion_index", "%", .heart),
    ]

    // MARK: Sleep

    private static let sleep: [HealthTypeInfo] = [
        special("sleep", "Sleep", "sleep_analysis", .sleep, .sleep, "Sleep stages: in bed, core, deep, REM, awake",
                symbol: "bed.double.fill", ios: 8.0),
        q("AppleSleepingWristTemperature", "Wrist temperature", "apple_sleeping_wrist_temperature", "degC", .sleep, "While asleep, in °C", ios: 16.0),
        q("AppleSleepingBreathingDisturbances", "Breathing disturbances", "breathing_disturbances", "count", .sleep, "While asleep", ios: 18.0),
        c("SleepApneaEvent", "Sleep apnea alerts", "sleep_apnea_event", .event, .sleep, ios: 18.0),
    ]

    // MARK: Body

    private static let body: [HealthTypeInfo] = [
        q("BodyMass", "Body weight", "weight_body_mass", "kg", .body, "Weight, in kg", symbol: "scalemass.fill"),
        q("BodyFatPercentage", "Body fat", "body_fat_percentage", "%", .body),
        q("LeanBodyMass", "Lean body mass", "lean_body_mass", "kg", .body),
        q("BodyMassIndex", "Body mass index", "body_mass_index", "count", .body, "BMI"),
        q("Height", "Height", "height", "cm", .body),
        q("WaistCircumference", "Waist circumference", "waist_circumference", "cm", .body, ios: 11.0),
        q("HipCircumference", "Hip circumference", "hip_circumference", "cm", .body, ios: 27.3),
        q("ElectrodermalActivity", "Electrodermal activity", "electrodermal_activity", "mcS", .body),
    ]

    // MARK: Vitals

    private static let vitals: [HealthTypeInfo] = [
        q("RespiratoryRate", "Respiratory rate", "respiratory_rate", "count/min", .vitals, "Breaths per minute"),
        q("OxygenSaturation", "Blood oxygen", "blood_oxygen_saturation", "%", .vitals, "SpO2, in %"),
        q("BodyTemperature", "Body temperature", "body_temperature", "degC", .vitals),
        q("BloodGlucose", "Blood glucose", "blood_glucose", "mg/dL", .vitals),
        q("InsulinDelivery", "Insulin delivery", "insulin_delivery", "IU", .vitals, ios: 11.0),
        q("ForcedVitalCapacity", "Forced vital capacity", "forced_vital_capacity", "L", .vitals),
        q("ForcedExpiratoryVolume1", "Forced expiratory volume, 1 s", "forced_expiratory_volume_1", "L", .vitals),
        q("PeakExpiratoryFlowRate", "Peak expiratory flow", "peak_expiratory_flow_rate", "L/min", .vitals),
        q("InhalerUsage", "Inhaler usage", "inhaler_usage", "count", .vitals),
    ]

    // MARK: Nutrition

    private static let nutrition: [HealthTypeInfo] = [
        q("DietaryEnergyConsumed", "Dietary energy", "dietary_energy", "kcal", .nutrition),
        q("DietaryProtein", "Protein", "protein", "g", .nutrition),
        q("DietaryCarbohydrates", "Carbohydrates", "carbohydrates", "g", .nutrition),
        q("DietaryFatTotal", "Total fat", "total_fat", "g", .nutrition),
        q("DietaryFiber", "Fiber", "fiber", "g", .nutrition),
        q("DietarySugar", "Sugar", "dietary_sugar", "g", .nutrition),
        q("DietaryCaffeine", "Caffeine", "caffeine", "mg", .nutrition),
        q("DietaryWater", "Water", "dietary_water", "mL", .nutrition, ios: 9.0),
        q("NumberOfAlcoholicBeverages", "Alcoholic drinks", "alcohol_consumption", "count", .nutrition, "Standard drinks", ios: 15.0),
        q("BloodAlcoholContent", "Blood alcohol content", "blood_alcohol_content", "%", .nutrition),
        special("food", "Meals", "food", .correlation("Food"), .nutrition,
                "Which nutrients belong to one meal. Also asks for energy, protein, carbs and fat.", ios: 8.0),
        q("DietaryFatSaturated", "Saturated fat", "saturated_fat", "g", .nutrition),
        q("DietaryFatMonounsaturated", "Monounsaturated fat", "monounsaturated_fat", "g", .nutrition),
        q("DietaryFatPolyunsaturated", "Polyunsaturated fat", "polyunsaturated_fat", "g", .nutrition),
        q("DietaryCholesterol", "Cholesterol", "cholesterol", "mg", .nutrition),
        q("DietarySodium", "Sodium", "sodium", "mg", .nutrition),
        q("DietaryPotassium", "Potassium", "potassium", "mg", .nutrition),
        q("DietaryCalcium", "Calcium", "calcium", "mg", .nutrition),
        q("DietaryMagnesium", "Magnesium", "magnesium", "mg", .nutrition),
        q("DietaryPhosphorus", "Phosphorus", "phosphorus", "mg", .nutrition),
        q("DietaryChloride", "Chloride", "chloride", "mg", .nutrition),
        q("DietaryIron", "Iron", "iron", "mg", .nutrition),
        q("DietaryZinc", "Zinc", "zinc", "mg", .nutrition),
        q("DietaryCopper", "Copper", "copper", "mg", .nutrition),
        q("DietaryManganese", "Manganese", "manganese", "mg", .nutrition),
        q("DietaryIodine", "Iodine", "iodine", "mcg", .nutrition),
        q("DietarySelenium", "Selenium", "selenium", "mcg", .nutrition),
        q("DietaryChromium", "Chromium", "chromium", "mcg", .nutrition),
        q("DietaryMolybdenum", "Molybdenum", "molybdenum", "mcg", .nutrition),
        q("DietaryVitaminA", "Vitamin A", "vitamin_a", "mcg", .nutrition),
        q("DietaryVitaminC", "Vitamin C", "vitamin_c", "mg", .nutrition),
        q("DietaryVitaminD", "Vitamin D", "vitamin_d", "mcg", .nutrition),
        q("DietaryVitaminE", "Vitamin E", "vitamin_e", "mg", .nutrition),
        q("DietaryVitaminK", "Vitamin K", "vitamin_k", "mcg", .nutrition),
        q("DietaryVitaminB6", "Vitamin B6", "vitamin_b6", "mg", .nutrition),
        q("DietaryVitaminB12", "Vitamin B12", "vitamin_b12", "mcg", .nutrition),
        q("DietaryThiamin", "Thiamin (B1)", "thiamin", "mg", .nutrition),
        q("DietaryRiboflavin", "Riboflavin (B2)", "riboflavin", "mg", .nutrition),
        q("DietaryNiacin", "Niacin (B3)", "niacin", "mg", .nutrition),
        q("DietaryPantothenicAcid", "Pantothenic acid (B5)", "pantothenic_acid", "mg", .nutrition),
        q("DietaryBiotin", "Biotin (B7)", "biotin", "mcg", .nutrition),
        q("DietaryFolate", "Folate (B9)", "folate", "mcg", .nutrition),
    ]

    // MARK: Mobility

    private static let mobility: [HealthTypeInfo] = [
        q("WalkingSpeed", "Walking speed", "walking_speed", "m/s", .mobility, ios: 14.0),
        q("WalkingStepLength", "Walking step length", "walking_step_length", "cm", .mobility, ios: 14.0),
        q("WalkingAsymmetryPercentage", "Walking asymmetry", "walking_asymmetry_percentage", "%", .mobility, ios: 14.0),
        q("WalkingDoubleSupportPercentage", "Double support time", "walking_double_support_percentage", "%", .mobility, ios: 14.0),
        q("AppleWalkingSteadiness", "Walking steadiness", "apple_walking_steadiness", "%", .mobility, ios: 15.0),
        c("AppleWalkingSteadinessEvent", "Walking steadiness alerts", "apple_walking_steadiness_event", .walkingSteadiness, .mobility, ios: 15.0),
        q("SixMinuteWalkTestDistance", "Six-minute walk", "six_minute_walking_test_distance", "m", .mobility, ios: 14.0),
        q("StairAscentSpeed", "Stair speed, up", "stair_speed_up", "m/s", .mobility, ios: 14.0),
        q("StairDescentSpeed", "Stair speed, down", "stair_speed_down", "m/s", .mobility, ios: 14.0),
        q("NumberOfTimesFallen", "Falls", "number_of_times_fallen", "count", .mobility),
    ]

    // MARK: Hearing

    private static let hearing: [HealthTypeInfo] = [
        q("EnvironmentalAudioExposure", "Environmental sound levels", "environmental_audio_exposure", "dBASPL", .hearing, ios: 13.0),
        q("HeadphoneAudioExposure", "Headphone audio levels", "headphone_audio_exposure", "dBASPL", .hearing, ios: 13.0),
        q("EnvironmentalSoundReduction", "Environmental sound reduction", "environmental_sound_reduction", "dBASPL", .hearing, ios: 16.0),
        // Apple's constant is called …EnvironmentalAudioExposureEvent, but its text is still the old name.
        c("AudioExposureEvent", id: "environmentalAudioExposureEvent", "Loud environment alerts", "environmental_audio_exposure_event", .audioExposure, .hearing, ios: 14.0),
        c("HeadphoneAudioExposureEvent", "Headphone alerts", "headphone_audio_exposure_event", .headphoneExposure, .hearing, ios: 14.2),
        special("audiogram", "Audiograms", "audiogram", .audiogram, .hearing, "Hearing test results per frequency and ear", ios: 13.0),
    ]

    // MARK: Other

    private static let other: [HealthTypeInfo] = [
        q("TimeInDaylight", "Time in daylight", "time_in_daylight", "min", .other, symbol: "sun.max.fill", ios: 17.0),
        q("UVExposure", "UV exposure", "uv_exposure", "count", .other, id: "uvExposure", "UV index", symbol: "sun.max", ios: 9.0),
        c("MindfulSession", "Mindful minutes", "mindful_minutes", .event, .other, symbol: "apple.meditate", ios: 10.0),
        c("HandwashingEvent", "Handwashing", "handwashing", .event, .other, symbol: "hands.and.sparkles", ios: 14.0),
        c("ToothbrushingEvent", "Toothbrushing", "toothbrushing", .event, .other, symbol: "mouth", ios: 13.0),
    ]

    // MARK: Symptoms

    private static let symptoms: [HealthTypeInfo] = [
        c("AbdominalCramps", "Abdominal cramps", "abdominal_cramps", .severity, .symptoms, ios: 13.6),
        c("Acne", "Acne", "acne", .severity, .symptoms, ios: 13.6),
        c("AppetiteChanges", "Appetite changes", "appetite_changes", .appetite, .symptoms, ios: 13.6),
        c("BladderIncontinence", "Bladder incontinence", "bladder_incontinence", .severity, .symptoms, ios: 14.0),
        c("Bloating", "Bloating", "bloating", .severity, .symptoms, ios: 13.6),
        c("BreastPain", "Breast pain", "breast_pain", .severity, .symptoms, ios: 13.6),
        c("ChestTightnessOrPain", "Chest tightness or pain", "chest_tightness_or_pain", .severity, .symptoms, ios: 13.6),
        c("Chills", "Chills", "chills", .severity, .symptoms, ios: 13.6),
        c("Constipation", "Constipation", "constipation", .severity, .symptoms, ios: 13.6),
        c("Coughing", "Coughing", "coughing", .severity, .symptoms, ios: 13.6),
        c("Diarrhea", "Diarrhea", "diarrhea", .severity, .symptoms, ios: 13.6),
        c("Dizziness", "Dizziness", "dizziness", .severity, .symptoms, ios: 13.6),
        c("DrySkin", "Dry skin", "dry_skin", .severity, .symptoms, ios: 14.0),
        c("Fainting", "Fainting", "fainting", .severity, .symptoms, ios: 13.6),
        c("Fatigue", "Fatigue", "fatigue", .severity, .symptoms, ios: 13.6),
        c("Fever", "Fever", "fever", .severity, .symptoms, ios: 13.6),
        c("GeneralizedBodyAche", "Body and muscle ache", "generalized_body_ache", .severity, .symptoms, ios: 13.6),
        c("HairLoss", "Hair loss", "hair_loss", .severity, .symptoms, ios: 14.0),
        c("Headache", "Headache", "headache", .severity, .symptoms, ios: 13.6),
        c("Heartburn", "Heartburn", "heartburn", .severity, .symptoms, ios: 13.6),
        c("HotFlashes", "Hot flashes", "hot_flashes", .severity, .symptoms, ios: 13.6),
        c("LossOfSmell", "Loss of smell", "loss_of_smell", .severity, .symptoms, ios: 13.6),
        c("LossOfTaste", "Loss of taste", "loss_of_taste", .severity, .symptoms, ios: 13.6),
        c("LowerBackPain", "Lower back pain", "lower_back_pain", .severity, .symptoms, ios: 13.6),
        c("MemoryLapse", "Memory lapse", "memory_lapse", .severity, .symptoms, ios: 14.0),
        c("MoodChanges", "Mood changes", "mood_changes", .presence, .symptoms, ios: 13.6),
        c("Nausea", "Nausea", "nausea", .severity, .symptoms, ios: 13.6),
        c("NightSweats", "Night sweats", "night_sweats", .severity, .symptoms, ios: 14.0),
        c("PelvicPain", "Pelvic pain", "pelvic_pain", .severity, .symptoms, ios: 13.6),
        c("RapidPoundingOrFlutteringHeartbeat", "Rapid or fluttering heartbeat", "rapid_pounding_or_fluttering_heartbeat", .severity, .symptoms, ios: 13.6),
        c("RunnyNose", "Runny nose", "runny_nose", .severity, .symptoms, ios: 13.6),
        c("ShortnessOfBreath", "Shortness of breath", "shortness_of_breath", .severity, .symptoms, ios: 13.6),
        c("SinusCongestion", "Sinus congestion", "sinus_congestion", .severity, .symptoms, ios: 13.6),
        c("SkippedHeartbeat", "Skipped heartbeat", "skipped_heartbeat", .severity, .symptoms, ios: 13.6),
        c("SleepChanges", "Sleep changes", "sleep_changes", .presence, .symptoms, ios: 13.6),
        c("SoreThroat", "Sore throat", "sore_throat", .severity, .symptoms, ios: 13.6),
        c("VaginalDryness", "Vaginal dryness", "vaginal_dryness", .severity, .symptoms, ios: 14.0),
        c("Vomiting", "Vomiting", "vomiting", .severity, .symptoms, ios: 13.6),
        c("Wheezing", "Wheezing", "wheezing", .severity, .symptoms, ios: 13.6),
    ]

    // MARK: Reproductive

    private static let reproductive: [HealthTypeInfo] = [
        c("MenstrualFlow", "Menstruation", "menstrual_flow", .bleeding, .reproductive, ios: 9.0),
        c("IntermenstrualBleeding", "Spotting", "intermenstrual_bleeding", .event, .reproductive, ios: 9.0),
        c("PersistentIntermenstrualBleeding", "Persistent spotting", "persistent_intermenstrual_bleeding", .event, .reproductive, ios: 16.0),
        c("IrregularMenstrualCycles", "Irregular cycles", "irregular_menstrual_cycles", .event, .reproductive, ios: 16.0),
        c("InfrequentMenstrualCycles", "Infrequent periods", "infrequent_menstrual_cycles", .event, .reproductive, ios: 16.0),
        c("ProlongedMenstrualPeriods", "Prolonged periods", "prolonged_menstrual_periods", .event, .reproductive, ios: 16.0),
        q("BasalBodyTemperature", "Basal body temperature", "basal_body_temperature", "degC", .reproductive, ios: 9.0),
        c("CervicalMucusQuality", "Cervical mucus quality", "cervical_mucus_quality", .cervicalMucus, .reproductive, ios: 9.0),
        c("OvulationTestResult", "Ovulation test", "ovulation_test_result", .ovulationTest, .reproductive, ios: 9.0),
        c("ProgesteroneTestResult", "Progesterone test", "progesterone_test_result", .testResult, .reproductive, ios: 15.0),
        c("PregnancyTestResult", "Pregnancy test", "pregnancy_test_result", .testResult, .reproductive, ios: 15.0),
        c("Pregnancy", "Pregnancy", "pregnancy", .event, .reproductive, ios: 14.3),
        c("BleedingDuringPregnancy", "Bleeding during pregnancy", "bleeding_during_pregnancy", .bleeding, .reproductive, ios: 18.0),
        c("BleedingAfterPregnancy", "Bleeding after pregnancy", "bleeding_after_pregnancy", .bleeding, .reproductive, ios: 18.0),
        c("Lactation", "Lactation", "lactation", .event, .reproductive, ios: 14.3),
        c("Contraceptive", "Contraceptives", "contraceptive", .contraceptive, .reproductive, ios: 14.3),
        c("SexualActivity", "Sexual activity", "sexual_activity", .event, .reproductive, ios: 9.0),
        c("MenopausalState", "Menopausal state", "menopausal_state", .menopausalState, .reproductive, ios: 27.0),
        c("BleedingAfterMenopause", "Bleeding after menopause", "bleeding_after_menopause", .bleeding, .reproductive, ios: 27.0),
    ]

    // MARK: Mental wellbeing

    private static let mental: [HealthTypeInfo] = [
        special("stateOfMind", "State of mind", "state_of_mind", .stateOfMind, .mental, "Moods and emotions you logged", ios: 18.0),
        special("gad7", "Anxiety questionnaire (GAD-7)", "gad7", .scoredAssessment("GAD7"), .mental, "Score, risk and answers", ios: 18.0),
        special("phq9", "Depression questionnaire (PHQ-9)", "phq9", .scoredAssessment("PHQ9"), .mental, "Score, risk and answers", ios: 18.0),
    ]

    // MARK: Medications & prescriptions (iOS asks for each medication or prescription separately)

    private static let medical: [HealthTypeInfo] = [
        special("medicationDose", "Medication doses", "medication_dose", .medicationDose, .medical,
                "iOS asks which medications to share", ios: 26.0),
        special("visionPrescription", "Vision prescriptions", "vision_prescription", .visionPrescription, .medical,
                "iOS asks which prescriptions to share", symbol: "eyeglasses", ios: 16.0),
    ]

    // MARK: Profile

    private static let profile: [HealthTypeInfo] = [
        special("dateOfBirth", "Date of birth", "date_of_birth", .characteristic("DateOfBirth"), .profile, "From your Health profile", ios: 8.0),
        special("biologicalSex", "Sex", "biological_sex", .characteristic("BiologicalSex"), .profile, "From your Health profile", ios: 8.0),
        special("referenceSex", "Reference sex", "reference_sex", .characteristic("ReferenceSex"), .profile,
                "Which reference ranges apply", ios: 27.3),
        special("bloodType", "Blood type", "blood_type", .characteristic("BloodType"), .profile, "From your Health profile", ios: 8.0),
        special("fitzpatrickSkinType", "Skin type", "fitzpatrick_skin_type", .characteristic("FitzpatrickSkinType"), .profile,
                "Fitzpatrick scale", ios: 9.0),
        special("wheelchairUse", "Wheelchair use", "wheelchair_use", .characteristic("WheelchairUse"), .profile, "From your Health profile", ios: 10.0),
        special("activityMoveMode", "Move mode", "activity_move_mode", .characteristic("ActivityMoveMode"), .profile,
                "Whether the Move ring counts energy or minutes", ios: 14.0),
    ]
}

private extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}
