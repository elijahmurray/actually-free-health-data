import HealthKit
import XCTest
@testable import OpenHealthExport

final class HealthTypeTests: XCTestCase {
    let t0 = Date(timeIntervalSince1970: 1_797_062_400)

    // MARK: Catalog

    func testIdsAndNamesAreUnique() {
        let ids = HealthTypeCatalog.all.map(\.id), names = HealthTypeCatalog.all.map(\.metricName)
        XCTAssertEqual(Set(ids).count, ids.count)
        XCTAssertEqual(Set(names).count, names.count, "two types would share a file name and a payload name")
        XCTAssertEqual(HealthType.allCases.count, ids.count)
        for name in names { XCTAssertNotNil(name.range(of: "^[a-z0-9_]+$", options: .regularExpression), name) }
    }

    /// Raw values are on disk in settings, destinations and anchors.
    func testOriginalTypesKeepTheirIdsNamesAndUnits() {
        let expected: [(HealthType, String, String, String?)] = [
            (.workouts, "workouts", "workouts", nil), (.heartRate, "heartRate", "heart_rate", "count/min"),
            (.restingHeartRate, "restingHeartRate", "resting_heart_rate", "count/min"),
            (.heartRateVariability, "heartRateVariability", "heart_rate_variability", "ms"),
            (.steps, "steps", "step_count", "count"), (.activeEnergy, "activeEnergy", "active_energy", "kcal"),
            (.exerciseMinutes, "exerciseMinutes", "apple_exercise_time", "min"),
            (.sleep, "sleep", "sleep_analysis", nil), (.bodyMass, "bodyMass", "weight_body_mass", "kg"),
        ]
        XCTAssertEqual(Array(HealthType.allCases.prefix(9)), expected.map(\.0))
        for (type, id, metric, units) in expected {
            XCTAssertEqual(type.rawValue, id)
            XCTAssertEqual(type.metricName, metric)
            XCTAssertEqual(type.units, units)
        }
    }

    func testEveryAvailableTypeExistsInHealthKitWithACompatibleUnit() {
        XCTAssertGreaterThan(HealthType.available.count, 150)
        for type in HealthType.available {
            let object = HealthKitSource.objectType(type)
            XCTAssertNotNil(object, type.rawValue)
            if case let .quantity(name, _, scale) = type.info.kind {
                XCTAssertEqual(object?.identifier, "HKQuantityTypeIdentifier" + name)
                XCTAssertEqual((object as? HKQuantityType)?.is(compatibleWith: HealthKitSource.unit(type)!), true, type.rawValue)
                XCTAssertEqual(scale, type.units == "%" ? 100 : 1, type.rawValue)
            } else {
                XCTAssertNil(type.units, type.rawValue)
            }
        }
    }

    func testPriorityTypes() {
        let expected = [
            "HeartRateVariabilityRMSSD": "ms", "DietaryEnergyConsumed": "kcal", "DietaryProtein": "g", "DietaryCarbohydrates": "g",
            "DietaryFatTotal": "g", "DietaryFiber": "g", "DietaryCaffeine": "mg", "BodyFatPercentage": "%", "LeanBodyMass": "kg",
            "BloodPressureSystolic": "mmHg", "BloodPressureDiastolic": "mmHg", "AppleSleepingBreathingDisturbances": "count",
            "NumberOfAlcoholicBeverages": "count", "VO2Max": "ml/(kg*min)", "RespiratoryRate": "count/min", "OxygenSaturation": "%",
            "AppleSleepingWristTemperature": "degC", "WalkingHeartRateAverage": "count/min", "HeartRateRecoveryOneMinute": "count/min",
            "TimeInDaylight": "min",
        ]
        var found: [String: String] = [:]
        for info in HealthTypeCatalog.all {
            if case let .quantity(name, _, _) = info.kind, expected[name] != nil { found[name] = info.units }
        }
        XCTAssertEqual(found, expected)
        let kinds = HealthTypeCatalog.all.map(\.kind)
        XCTAssertTrue(kinds.contains(.category("LowHeartRateEvent", .event)))
        XCTAssertTrue(kinds.contains(.ecg))
    }

    func testSensitiveTypesAreOptIn() {
        XCTAssertEqual(AppSettings().types, HealthType.defaultTypes)
        XCTAssertFalse(HealthType.defaultTypes.contains { $0.group.isSensitive })
        for name in ["menstrual_flow", "sexual_activity", "state_of_mind", "medication_dose", "date_of_birth", "phq9"] {
            XCTAssertEqual(HealthType.allCases.first { $0.metricName == name }?.group.isSensitive, true, name)
        }
    }

    func testGroupsCoverEveryAvailableTypeOnce() {
        let grouped = HealthTypeGroup.allCases.flatMap(\.types)
        XCTAssertEqual(grouped.count, HealthType.available.count)
        XCTAssertEqual(Set(grouped), Set(HealthType.available))
    }

    // MARK: Permission

    func testOnlyChosenTypesAreRequested() {
        XCTAssertEqual(HealthKitSource.readTypes(for: [.steps], includeRoutes: true), [HKQuantityType(.stepCount)])
        let pressure = HealthType.allCases.first { $0.info.kind == .correlation("BloodPressure") }!
        XCTAssertEqual(HealthKitSource.readTypes(for: [pressure], includeRoutes: false),
                       [HKQuantityType(.bloodPressureSystolic), HKQuantityType(.bloodPressureDiastolic)])
        XCTAssertFalse(HealthKitSource.readTypes(for: [.workouts], includeRoutes: false).contains(HKSeriesType.workoutRoute()))
    }

    /// HealthKit raises an exception (and the app dies) if one type in the request isn't allowed.
    func testHealthKitAcceptsARequestForEverything() async throws {
        let all = HealthKitSource.readTypes(for: Set(HealthType.available), includeRoutes: true)
        _ = try await HKHealthStore().statusForAuthorizationRequest(toShare: [], read: all)
    }

    // MARK: Samples to records

    private func quantity(_ id: HKQuantityTypeIdentifier, _ value: Double, _ unit: String, metadata: [String: Any]? = nil) -> HKQuantitySample {
        HKQuantitySample(type: HKQuantityType(id), quantity: HKQuantity(unit: HKUnit(from: unit), doubleValue: value),
                         start: t0, end: t0, metadata: metadata)
    }

    private func type(_ metric: String) -> HealthType { HealthType.allCases.first { $0.metricName == metric }! }

    func testUnitsAreConverted() {
        func qty(_ id: HKQuantityTypeIdentifier, _ metric: String, _ value: Double, _ unit: String) -> Double {
            HealthKitSource.metricSample(quantity(id, value, unit), type: type(metric), options: FetchOptions()).qty
        }
        XCTAssertEqual(qty(.oxygenSaturation, "blood_oxygen_saturation", 0.97, "%"), 97)
        XCTAssertEqual(qty(.bodyFatPercentage, "body_fat_percentage", 0.151, "%"), 15.1)
        XCTAssertEqual(qty(.dietaryCaffeine, "caffeine", 0.2, "g"), 200)
        XCTAssertEqual(qty(.dietaryEnergyConsumed, "dietary_energy", 1000, "J"), 0.239)
        XCTAssertEqual(qty(.bodyMass, "weight_body_mass", 1000, "g"), 1)
        XCTAssertEqual(qty(.vo2Max, "vo2_max", 50, "ml/kg*min"), 50)
        XCTAssertEqual(qty(.appleSleepingWristTemperature, "apple_sleeping_wrist_temperature", 309.15, "K"), 36)
    }

    func testRMSSDAndSDNNStaySeparate() async throws {
        let sdnn = try await HealthKitSource.shared.records([quantity(.heartRateVariabilitySDNN, 60, "ms")],
                                                            type: .heartRateVariability, options: FetchOptions())
        XCTAssertEqual(sdnn.metrics.keys.map(\.metricName), ["heart_rate_variability"])
        guard #available(iOS 27.0, *) else { throw XCTSkip("RMSSD needs iOS 27") }
        let id = HKQuantityTypeIdentifier(rawValue: "HKQuantityTypeIdentifierHeartRateVariabilityRMSSD")
        var both = try await HealthKitSource.shared.records([quantity(id, 80, "ms")], type: .heartRateVariabilityRMSSD, options: FetchOptions())
        both.append(sdnn)
        XCTAssertEqual(both.metrics[.heartRateVariabilityRMSSD]?.map(\.qty), [80])
        XCTAssertEqual(both.metrics[.heartRateVariability]?.map(\.qty), [60])
        let names = ExportPayload(batch: both, exportedAt: t0, appVersion: "1").metrics.map(\.name)
        XCTAssertEqual(Set(names), ["heart_rate_variability", "heart_rate_variability_rmssd"])
        XCTAssertEqual(Set(CSVExport.tables(for: both).map(\.filename)), ["heart_rate_variability.csv", "heart_rate_variability_rmssd.csv"])
    }

    func testMetadataIsOptionalTypedAndWithoutSerialNumbers() {
        let sample = quantity(.dietaryProtein, 20, "g", metadata: [
            "ExampleFoodLogId": "meal-1", HKMetadataKeyFoodType: "Oats", HKMetadataKeyWasUserEntered: true, "ExampleCount": 2,
            HKMetadataKeyDeviceSerialNumber: "SECRET",
        ])
        XCTAssertNil(HealthKitSource.metricSample(sample, type: type("protein"), options: FetchOptions()).metadata)
        let metadata = HealthKitSource.metricSample(sample, type: type("protein"), options: FetchOptions(includeMetadata: true)).metadata
        XCTAssertEqual(metadata, ["ExampleFoodLogId": .string("meal-1"), "HKFoodType": .string("Oats"),
                                  "HKWasUserEntered": .bool(true), "ExampleCount": .number(2)])
    }

    func testCategoryValues() async throws {
        let headache = HKCategorySample(type: HKCategoryType(.headache), value: HKCategoryValueSeverity.moderate.rawValue, start: t0, end: t0)
        let batch = try await HealthKitSource.shared.records([headache], type: type("headache"), options: FetchOptions())
        XCTAssertEqual(batch.categories[type("headache")]?.first?.value, "moderate")
        XCTAssertEqual(CategoryValues.severity.name(99), "unknown")
        XCTAssertEqual(CategoryValues.bleeding.name(HKCategoryValueMenstrualFlow.heavy.rawValue), "heavy")
        XCTAssertEqual(CategoryValues.appetite.name(HKCategoryValueAppetiteChanges.increased.rawValue), "increased")
        XCTAssertEqual(CategoryValues.standHour.name(HKCategoryValueAppleStandHour.idle.rawValue), "idle")
        XCTAssertEqual(CategoryValues.presence.name(HKCategoryValuePresence.notPresent.rawValue), "notPresent")
        XCTAssertEqual(CategoryValues.testResult.name(HKCategoryValuePregnancyTestResult.positive.rawValue), "positive")
        XCTAssertEqual(CategoryValues.cervicalMucus.name(HKCategoryValueCervicalMucusQuality.eggWhite.rawValue), "eggWhite")
        XCTAssertEqual(CategoryValues.ovulationTest.name(HKCategoryValueOvulationTestResult.estrogenSurge.rawValue), "estrogenSurge")
        XCTAssertEqual(CategoryValues.contraceptive.name(HKCategoryValueContraceptive.patch.rawValue), "patch")
        XCTAssertEqual(CategoryValues.walkingSteadiness.name(HKCategoryValueAppleWalkingSteadinessEvent.repeatVeryLow.rawValue), "repeatVeryLow")
    }

    func testBloodPressureLinksItsReadings() async throws {
        let sys = quantity(.bloodPressureSystolic, 120, "mmHg"), dia = quantity(.bloodPressureDiastolic, 80, "mmHg")
        let c = HKCorrelation(type: HKCorrelationType(.bloodPressure), start: t0, end: t0, objects: [sys, dia])
        let pressure = HealthType.allCases.first { $0.info.kind == .correlation("BloodPressure") }!
        let record = try await HealthKitSource.shared.records([c], type: pressure, options: FetchOptions()).correlations.first
        XCTAssertEqual(Set(record?.samples.map(\.id) ?? []), [sys.uuid.uuidString, dia.uuid.uuidString])
        XCTAssertEqual(record?.samples.map(\.type), ["blood_pressure_diastolic", "blood_pressure_systolic"])
    }

    @available(iOS 18.0, *)
    func testStateOfMindNames() {
        let s = HKStateOfMind(date: t0, kind: .dailyMood, valence: 0.5, labels: [.amazed, .satisfied, .annoyed], associations: [.community, .weather, .work])
        let r = HealthKitSource.stateOfMindRecord(s, FetchOptions())
        XCTAssertEqual(Set(r.labels), ["amazed", "satisfied", "annoyed"])
        XCTAssertEqual(Set(r.associations), ["community", "weather", "work"])
        XCTAssertEqual(r.kind, "daily_mood")
    }

    func testAudiogramKeepsEars() throws {
        let db = HKUnit.decibelHearingLevel()
        let p = try HKAudiogramSensitivityPoint(frequency: HKQuantity(unit: .hertz(), doubleValue: 1000),
                                                leftEarSensitivity: HKQuantity(unit: db, doubleValue: 10),
                                                rightEarSensitivity: HKQuantity(unit: db, doubleValue: 20))
        let r = HealthKitSource.audiogramRecord(HKAudiogramSample(sensitivityPoints: [p], start: t0, end: t0, metadata: nil), FetchOptions())
        XCTAssertEqual(r.points, [.init(hz: 1000, leftDb: 10, rightDb: 20)])
    }

    func testSnapshotAnchorSendsOnlyChanges() {
        func ring(_ day: String, _ kcal: Double) -> CharacteristicRecord { .init(id: day, name: "x", value: "\(kcal)") }
        let (first, a1) = SnapshotAnchor(nil).changes(in: [ring("1", 10), ring("2", 20)], id: \.id)
        XCTAssertEqual(first.count, 2)
        let (second, a2) = SnapshotAnchor(a1.data).changes(in: [ring("1", 10), ring("2", 25)], id: \.id)
        XCTAssertEqual(second.map(\.id), ["2"])
        let (third, a3) = SnapshotAnchor(a2.data).changes(in: [ring("1", 10), ring("2", 25)], id: \.id)
        XCTAssertTrue(third.isEmpty)
        XCTAssertEqual(a3.data, a2.data)
    }

    /// HealthKit throws an Objective-C exception for a type a query doesn't support, which ends the app (and this test run).
    func testHealthKitAcceptsAQueryForEveryType() {
        for type in HealthType.available {
            if let sample = HealthKitSource.observableType(type) { _ = HKObserverQuery(sampleType: sample, predicate: nil) { _, done, _ in done() } }
            if let sample = HealthKitSource.sampleType(type) {
                let since = HKQuery.predicateForSamples(withStart: Date(), end: nil, options: .strictStartDate)
                _ = HKAnchoredObjectQuery(type: sample, predicate: since, anchor: nil, limit: 1) { _, _, _, _, _ in }
            }
        }
        XCTAssertNotNil(HealthType(rawValue: "visionPrescription").flatMap(HealthKitSource.sampleType))
    }
}
