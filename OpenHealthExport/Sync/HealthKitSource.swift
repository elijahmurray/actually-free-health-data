import Foundation
import HealthKit
import CoreLocation

/// Reads Apple Health with anchored queries.
final class HealthKitSource: HealthDataSource, @unchecked Sendable {
    static let shared = HealthKitSource()
    let store = HKHealthStore()

    static var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    // MARK: Types

    static func sampleType(_ type: HealthType) -> HKSampleType {
        switch type {
        case .workouts: HKObjectType.workoutType()
        case .heartRate: HKQuantityType(.heartRate)
        case .restingHeartRate: HKQuantityType(.restingHeartRate)
        case .heartRateVariability: HKQuantityType(.heartRateVariabilitySDNN)
        case .steps: HKQuantityType(.stepCount)
        case .activeEnergy: HKQuantityType(.activeEnergyBurned)
        case .exerciseMinutes: HKQuantityType(.appleExerciseTime)
        case .sleep: HKCategoryType(.sleepAnalysis)
        case .bodyMass: HKQuantityType(.bodyMass)
        case .dietaryEnergyConsumed: HKQuantityType(.dietaryEnergyConsumed)
        case .dietaryProtein: HKQuantityType(.dietaryProtein)
        case .dietaryCarbohydrates: HKQuantityType(.dietaryCarbohydrates)
        case .dietaryFiber: HKQuantityType(.dietaryFiber)
        case .dietarySugar: HKQuantityType(.dietarySugar)
        case .dietaryFatTotal: HKQuantityType(.dietaryFatTotal)
        case .dietaryFatSaturated: HKQuantityType(.dietaryFatSaturated)
        case .dietaryFatMonounsaturated: HKQuantityType(.dietaryFatMonounsaturated)
        case .dietaryFatPolyunsaturated: HKQuantityType(.dietaryFatPolyunsaturated)
        case .dietaryCholesterol: HKQuantityType(.dietaryCholesterol)
        case .dietaryWater: HKQuantityType(.dietaryWater)
        case .dietaryCaffeine: HKQuantityType(.dietaryCaffeine)
        case .dietarySodium: HKQuantityType(.dietarySodium)
        case .dietaryPotassium: HKQuantityType(.dietaryPotassium)
        case .dietaryCalcium: HKQuantityType(.dietaryCalcium)
        case .dietaryIron: HKQuantityType(.dietaryIron)
        case .dietaryMagnesium: HKQuantityType(.dietaryMagnesium)
        case .dietaryPhosphorus: HKQuantityType(.dietaryPhosphorus)
        case .dietaryZinc: HKQuantityType(.dietaryZinc)
        case .dietaryChloride: HKQuantityType(.dietaryChloride)
        case .dietaryCopper: HKQuantityType(.dietaryCopper)
        case .dietaryManganese: HKQuantityType(.dietaryManganese)
        case .dietaryChromium: HKQuantityType(.dietaryChromium)
        case .dietaryIodine: HKQuantityType(.dietaryIodine)
        case .dietaryMolybdenum: HKQuantityType(.dietaryMolybdenum)
        case .dietarySelenium: HKQuantityType(.dietarySelenium)
        case .dietaryVitaminA: HKQuantityType(.dietaryVitaminA)
        case .dietaryThiamin: HKQuantityType(.dietaryThiamin)
        case .dietaryRiboflavin: HKQuantityType(.dietaryRiboflavin)
        case .dietaryNiacin: HKQuantityType(.dietaryNiacin)
        case .dietaryPantothenicAcid: HKQuantityType(.dietaryPantothenicAcid)
        case .dietaryVitaminB6: HKQuantityType(.dietaryVitaminB6)
        case .dietaryBiotin: HKQuantityType(.dietaryBiotin)
        case .dietaryFolate: HKQuantityType(.dietaryFolate)
        case .dietaryVitaminB12: HKQuantityType(.dietaryVitaminB12)
        case .dietaryVitaminC: HKQuantityType(.dietaryVitaminC)
        case .dietaryVitaminD: HKQuantityType(.dietaryVitaminD)
        case .dietaryVitaminE: HKQuantityType(.dietaryVitaminE)
        case .dietaryVitaminK: HKQuantityType(.dietaryVitaminK)
        }
    }

    static func unit(_ type: HealthType) -> HKUnit? {
        switch type {
        case .heartRate, .restingHeartRate: HKUnit.count().unitDivided(by: .minute())
        case .heartRateVariability: HKUnit.secondUnit(with: .milli)
        case .steps: .count()
        case .activeEnergy: .kilocalorie()
        case .exerciseMinutes: .minute()
        case .bodyMass: .gramUnit(with: .kilo)
        case .workouts, .sleep: nil
        default: type.units.map { HKUnit(from: $0) }
        }
    }

    static let workoutDistanceTypes: [HKQuantityType] = [
        HKQuantityType(.distanceWalkingRunning), HKQuantityType(.distanceCycling),
        HKQuantityType(.distanceSwimming), HKQuantityType(.distanceDownhillSnowSports),
        HKQuantityType(.distanceWheelchair),
    ]

    /// Exactly what we ask to read. Workouts also need heart rate, active energy and distance so their totals can
    /// be read; routes only when the user turned them on.
    static func readTypes(for types: Set<HealthType>, includeRoutes: Bool) -> Set<HKObjectType> {
        var out = Set<HKObjectType>(types.map { sampleType($0) as HKObjectType })
        if types.contains(.workouts) {
            out.insert(HKQuantityType(.heartRate))
            out.insert(HKQuantityType(.activeEnergyBurned))
            workoutDistanceTypes.forEach { out.insert($0) }
            if includeRoutes { out.insert(HKSeriesType.workoutRoute()) }
        }
        return out
    }

    func requestAuthorization(types: Set<HealthType>, includeRoutes: Bool) async throws {
        guard Self.isAvailable else { return }
        try await store.requestAuthorization(toShare: [], read: Self.readTypes(for: types, includeRoutes: includeRoutes))
    }

    // MARK: Anchored fetch

    func fetch(_ type: HealthType, anchor: Data?, since: Date?, limit: Int, includeRoutes: Bool) async throws -> FetchPage {
        let hkAnchor = anchor.flatMap { try? NSKeyedUnarchiver.unarchivedObject(ofClass: HKQueryAnchor.self, from: $0) }
        let predicate = since.map { HKQuery.predicateForSamples(withStart: $0, end: nil, options: .strictStartDate) }
        let (samples, deleted, newAnchor) = try await anchoredQuery(Self.sampleType(type), predicate: predicate, anchor: hkAnchor, limit: limit)

        var batch = HealthBatch()
        batch.deleted = deleted.map { DeletedRecord(type: type.metricName, id: $0.uuid.uuidString) }
        switch type {
        case .workouts:
            for case let w as HKWorkout in samples {
                batch.workouts.append(await workoutRecord(w, includeRoute: includeRoutes))
            }
        case .sleep:
            batch.sleep = samples.compactMap { $0 as? HKCategorySample }.map {
                SleepSample(id: $0.uuid.uuidString, start: $0.startDate, end: $0.endDate,
                            stage: Self.sleepStage($0.value), source: $0.sourceRevision.source.name)
            }
        default:
            let unit = Self.unit(type)!
            batch.metrics[type] = samples.compactMap { $0 as? HKQuantitySample }.map {
                MetricSample(id: $0.uuid.uuidString, date: $0.startDate,
                             end: $0.endDate == $0.startDate ? nil : $0.endDate,
                             qty: rounded($0.quantity.doubleValue(for: unit), 3) ?? 0,
                             source: $0.sourceRevision.source.name)
            }
        }
        let anchorData = newAnchor.flatMap { try? NSKeyedArchiver.archivedData(withRootObject: $0, requiringSecureCoding: true) }
        return FetchPage(records: batch, anchor: anchorData, hasMore: samples.count >= limit)
    }

    private func anchoredQuery(_ type: HKSampleType, predicate: NSPredicate?, anchor: HKQueryAnchor?, limit: Int)
        async throws -> ([HKSample], [HKDeletedObject], HKQueryAnchor?) {
        try await withCheckedThrowingContinuation { cont in
            let q = HKAnchoredObjectQuery(type: type, predicate: predicate, anchor: anchor, limit: limit) { _, samples, deleted, newAnchor, error in
                if let error { cont.resume(throwing: error); return }
                cont.resume(returning: (samples ?? [], deleted ?? [], newAnchor))
            }
            store.execute(q)
        }
    }

    /// Everything in a date range, ignoring anchors (for "Export now").
    func fetchAll(_ type: HealthType, from start: Date, to end: Date, includeRoutes: Bool) async throws -> HealthBatch {
        var anchor: Data?
        var out = HealthBatch()
        for _ in 0..<1000 {
            let page = try await fetch(type, anchor: anchor, since: start, limit: 5000, includeRoutes: includeRoutes)
            var records = page.records
            records.deleted = []
            records.workouts = records.workouts.filter { $0.start <= end }
            records.sleep = records.sleep.filter { $0.start <= end }
            for (k, v) in records.metrics { records.metrics[k] = v.filter { $0.date <= end } }
            out.append(records)
            anchor = page.anchor
            if !page.hasMore { break }
        }
        return out
    }

    // MARK: Workouts

    private func workoutRecord(_ w: HKWorkout, includeRoute: Bool) async -> WorkoutRecord {
        let kcal = w.statistics(for: HKQuantityType(.activeEnergyBurned))?.sumQuantity()?.doubleValue(for: .kilocalorie())
        var meters: Double?
        for t in Self.workoutDistanceTypes {
            if let m = w.statistics(for: t)?.sumQuantity()?.doubleValue(for: .meter()), m > 0 { meters = m; break }
        }
        let bpm = HKUnit.count().unitDivided(by: .minute())
        let hrStats = w.statistics(for: HKQuantityType(.heartRate))
        var avgHr = hrStats?.averageQuantity()?.doubleValue(for: bpm)
        var maxHr = hrStats?.maximumQuantity()?.doubleValue(for: bpm)
        if avgHr == nil, let s = await heartRateStats(from: w.startDate, to: w.endDate) {
            avgHr = s.avg; maxHr = s.max
        }
        var route: [RoutePoint]?
        if includeRoute { route = await routePoints(for: w) }
        return WorkoutRecord(
            id: w.uuid.uuidString,
            type: WorkoutNames.name(w.workoutActivityType),
            start: w.startDate, end: w.endDate,
            durationMin: rounded(w.duration / 60) ?? 0,
            activeKcal: rounded(kcal, 1),
            distanceKm: rounded(meters.map { $0 / 1000 }, 3),
            avgHr: rounded(avgHr, 1), maxHr: rounded(maxHr, 1),
            source: w.sourceRevision.source.name,
            route: route)
    }

    /// Fallback for workouts whose stats don't include heart rate (some third-party apps).
    private func heartRateStats(from start: Date, to end: Date) async -> (avg: Double?, max: Double?)? {
        await withCheckedContinuation { cont in
            let p = HKQuery.predicateForSamples(withStart: start, end: end, options: [])
            let q = HKStatisticsQuery(quantityType: HKQuantityType(.heartRate), quantitySamplePredicate: p,
                                      options: [.discreteAverage, .discreteMax]) { _, stats, _ in
                let bpm = HKUnit.count().unitDivided(by: .minute())
                guard let stats, let avg = stats.averageQuantity() else { cont.resume(returning: nil); return }
                cont.resume(returning: (avg.doubleValue(for: bpm), stats.maximumQuantity()?.doubleValue(for: bpm)))
            }
            store.execute(q)
        }
    }

    private func routePoints(for workout: HKWorkout) async -> [RoutePoint]? {
        let routes: [HKWorkoutRoute] = await withCheckedContinuation { cont in
            let q = HKSampleQuery(sampleType: HKSeriesType.workoutRoute(), predicate: HKQuery.predicateForObjects(from: workout),
                                  limit: HKObjectQueryNoLimit, sortDescriptors: nil) { _, samples, _ in
                cont.resume(returning: (samples as? [HKWorkoutRoute]) ?? [])
            }
            store.execute(q)
        }
        guard !routes.isEmpty else { return nil }
        var points: [RoutePoint] = []
        for route in routes {
            let locations: [CLLocation] = await withCheckedContinuation { cont in
                var all: [CLLocation] = []
                let q = HKWorkoutRouteQuery(route: route) { _, locations, done, error in
                    all += locations ?? []
                    if done || error != nil { cont.resume(returning: all) }
                }
                store.execute(q)
            }
            points += locations.map {
                RoutePoint(t: $0.timestamp, lat: rounded($0.coordinate.latitude, 6) ?? 0,
                           lon: rounded($0.coordinate.longitude, 6) ?? 0, alt: rounded($0.altitude, 1))
            }
        }
        return points.isEmpty ? nil : points
    }

    static func sleepStage(_ value: Int) -> String {
        switch HKCategoryValueSleepAnalysis(rawValue: value) {
        case .inBed: "inBed"
        case .asleepUnspecified: "asleep"
        case .asleepCore: "core"
        case .asleepDeep: "deep"
        case .asleepREM: "rem"
        case .awake: "awake"
        default: "unknown"
        }
    }

    // MARK: Background delivery

    private var observers: [HKObserverQuery] = []
    private let observerLock = NSLock()

    /// Registers an observer per type, and asks HealthKit to wake us when new data lands.
    func startObserving(types: Set<HealthType>, onChange: @escaping @Sendable (HealthType, @escaping () -> Void) -> Void) {
        guard Self.isAvailable else { return }
        stopObserving()
        var started: [HKObserverQuery] = []
        for type in HealthType.sorted(types) {
            let sampleType = Self.sampleType(type)
            let q = HKObserverQuery(sampleType: sampleType, predicate: nil) { _, completion, error in
                if error != nil { completion(); return }
                onChange(type, completion)
            }
            store.execute(q)
            started.append(q)
            store.enableBackgroundDelivery(for: sampleType, frequency: .immediate) { _, _ in }
        }
        observerLock.withLock { observers = started }
    }

    func stopObserving() {
        let old = observerLock.withLock { () -> [HKObserverQuery] in let o = observers; observers = []; return o }
        old.forEach { store.stop($0) }
        store.disableAllBackgroundDelivery { _, _ in }
    }
}
