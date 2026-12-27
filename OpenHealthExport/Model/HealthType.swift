import Foundation

/// The Health data types the app can export. The raw value is stored on disk, so don't rename cases.
enum HealthType: String, CaseIterable, Codable, Identifiable, Hashable, Sendable {
    case workouts
    case heartRate
    case restingHeartRate
    case heartRateVariability
    case steps
    case activeEnergy
    case exerciseMinutes
    case sleep
    case bodyMass
    case dietaryEnergyConsumed, dietaryProtein, dietaryCarbohydrates, dietaryFiber, dietarySugar
    case dietaryFatTotal, dietaryFatSaturated, dietaryFatMonounsaturated, dietaryFatPolyunsaturated
    case dietaryCholesterol, dietaryWater, dietaryCaffeine, dietarySodium, dietaryPotassium
    case dietaryCalcium, dietaryIron, dietaryMagnesium, dietaryPhosphorus, dietaryZinc
    case dietaryChloride, dietaryCopper, dietaryManganese, dietaryChromium, dietaryIodine
    case dietaryMolybdenum, dietarySelenium, dietaryVitaminA, dietaryThiamin, dietaryRiboflavin
    case dietaryNiacin, dietaryPantothenicAcid, dietaryVitaminB6, dietaryBiotin, dietaryFolate
    case dietaryVitaminB12, dietaryVitaminC, dietaryVitaminD, dietaryVitaminE, dietaryVitaminK

    var id: String { rawValue }

    var title: String { details.title }
    var metricName: String { details.name }
    var units: String? { details.units }

    /// Metric names follow Health Auto Export. Workouts and sleep have their own payload arrays.
    private var details: (title: String, name: String, units: String?) {
        switch self {
        case .workouts: ("Workouts", "workouts", nil)
        case .heartRate: ("Heart rate", "heart_rate", "count/min")
        case .restingHeartRate: ("Resting heart rate", "resting_heart_rate", "count/min")
        case .heartRateVariability: ("Heart rate variability", "heart_rate_variability", "ms")
        case .steps: ("Steps", "step_count", "count")
        case .activeEnergy: ("Active energy", "active_energy", "kcal")
        case .exerciseMinutes: ("Exercise minutes", "apple_exercise_time", "min")
        case .sleep: ("Sleep", "sleep_analysis", nil)
        case .bodyMass: ("Body weight", "weight_body_mass", "kg")
        case .dietaryEnergyConsumed: ("Dietary energy", "dietary_energy", "kcal")
        case .dietaryProtein: ("Protein", "protein", "g")
        case .dietaryCarbohydrates: ("Carbohydrates", "carbohydrates", "g")
        case .dietaryFiber: ("Fiber", "fiber", "g")
        case .dietarySugar: ("Sugar", "dietary_sugar", "g")
        case .dietaryFatTotal: ("Total fat", "total_fat", "g")
        case .dietaryFatSaturated: ("Saturated fat", "saturated_fat", "g")
        case .dietaryFatMonounsaturated: ("Monounsaturated fat", "monosaturated_fat", "g") // Health Auto Export spelling
        case .dietaryFatPolyunsaturated: ("Polyunsaturated fat", "polyunsaturated_fat", "g")
        case .dietaryCholesterol: ("Cholesterol", "cholesterol", "mg")
        case .dietaryWater: ("Water", "dietary_water", "mL")
        case .dietaryCaffeine: ("Caffeine", "caffeine", "mg")
        case .dietarySodium: ("Sodium", "sodium", "mg")
        case .dietaryPotassium: ("Potassium", "potassium", "mg")
        case .dietaryCalcium: ("Calcium", "calcium", "mg")
        case .dietaryIron: ("Iron", "iron", "mg")
        case .dietaryMagnesium: ("Magnesium", "magnesium", "mg")
        case .dietaryPhosphorus: ("Phosphorus", "phosphorus", "mg")
        case .dietaryZinc: ("Zinc", "zinc", "mg")
        case .dietaryChloride: ("Chloride", "chloride", "mg")
        case .dietaryCopper: ("Copper", "copper", "mg")
        case .dietaryManganese: ("Manganese", "manganese", "mg")
        case .dietaryChromium: ("Chromium", "chromium", "mcg")
        case .dietaryIodine: ("Iodine", "iodine", "mcg")
        case .dietaryMolybdenum: ("Molybdenum", "molybdenum", "mcg")
        case .dietarySelenium: ("Selenium", "selenium", "mcg")
        case .dietaryVitaminA: ("Vitamin A", "vitamin_a", "mcg")
        case .dietaryThiamin: ("Thiamin", "thiamin", "mg")
        case .dietaryRiboflavin: ("Riboflavin", "riboflavin", "mg")
        case .dietaryNiacin: ("Niacin", "niacin", "mg")
        case .dietaryPantothenicAcid: ("Pantothenic acid", "pantothenic_acid", "mg")
        case .dietaryVitaminB6: ("Vitamin B6", "vitamin_b6", "mg")
        case .dietaryBiotin: ("Biotin", "biotin", "mcg")
        case .dietaryFolate: ("Folate", "folate", "mcg")
        case .dietaryVitaminB12: ("Vitamin B12", "vitamin_b12", "mcg")
        case .dietaryVitaminC: ("Vitamin C", "vitamin_c", "mg")
        case .dietaryVitaminD: ("Vitamin D", "vitamin_d", "mcg")
        case .dietaryVitaminE: ("Vitamin E", "vitamin_e", "mg")
        case .dietaryVitaminK: ("Vitamin K", "vitamin_k", "mcg")
        }
    }

    var subtitle: String {
        switch self {
        case .workouts: "Type, start, end, duration, active kcal, distance, avg and max heart rate"
        case .heartRate: "Every heart rate sample, in bpm"
        case .restingHeartRate: "Daily resting heart rate, in bpm"
        case .heartRateVariability: "HRV (SDNN), in ms"
        case .steps: "Step count samples"
        case .activeEnergy: "Active energy samples, in kcal"
        case .exerciseMinutes: "Exercise ring minutes"
        case .sleep: "Sleep stages: in bed, core, deep, REM, awake"
        case .bodyMass: "Weight, in kg"
        default: units.map { "Intake in \($0)" } ?? ""
        }
    }

    var symbol: String {
        switch self {
        case .workouts: "figure.run"
        case .heartRate: "heart.fill"
        case .restingHeartRate: "heart.circle"
        case .heartRateVariability: "waveform.path.ecg"
        case .steps: "shoeprints.fill"
        case .activeEnergy: "flame.fill"
        case .exerciseMinutes: "timer"
        case .sleep: "bed.double.fill"
        case .bodyMass: "scalemass.fill"
        case .dietaryWater: "drop.fill"
        default: "fork.knife"
        }
    }

    var isMetric: Bool { units != nil }

    /// What the Agent Office preset sends: the things its ingest keeps.
    static let agentOfficeTypes: Set<HealthType> = [.workouts, .restingHeartRate, .steps, .activeEnergy, .exerciseMinutes]

    /// One switch per choice. Nutrition still syncs each quantity independently.
    struct Choice: Identifiable, Hashable {
        let types: Set<HealthType>
        let title, subtitle, symbol: String
        var id: Set<HealthType> { types }
    }

    static func choices(in available: Set<HealthType> = Set(allCases)) -> [Choice] {
        let nutrients = available.filter { $0.rawValue.hasPrefix("dietary") }
        var choices = sorted(available.subtracting(nutrients)).map {
            Choice(types: [$0], title: $0.title, subtitle: $0.subtitle, symbol: $0.symbol)
        }
        if !nutrients.isEmpty {
            choices.append(Choice(types: nutrients, title: "Nutrition",
                                  subtitle: "Calories, nutrients, water and caffeine", symbol: "fork.knife"))
        }
        return choices
    }

    /// Stable display order.
    static func sorted(_ types: some Sequence<HealthType>) -> [HealthType] {
        let set = Set(types)
        return allCases.filter { set.contains($0) }
    }
}

extension Set where Element == HealthType {
    subscript(choice: HealthType.Choice) -> Bool {
        get { !isDisjoint(with: choice.types) }
        set { if newValue { formUnion(choice.types) } else { subtract(choice.types) } }
    }
}
