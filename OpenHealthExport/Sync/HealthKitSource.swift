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
        }
    }

    // Order also defines the fallback for workouts without a matching distance.
    static let workoutDistances: [(HKQuantityTypeIdentifier, [HKWorkoutActivityType])] = {
        var types: [(HKQuantityTypeIdentifier, [HKWorkoutActivityType])] = [
            (.distanceWalkingRunning, [.walking, .running, .hiking]),
            (.distanceCycling, [.cycling, .handCycling]),
            (.distanceSwimming, [.swimming]),
            (.distanceDownhillSnowSports, [.downhillSkiing, .snowboarding, .snowSports]),
            (.distanceWheelchair, [.wheelchairWalkPace, .wheelchairRunPace]),
        ]
        if #available(iOS 18, macOS 15, *) {
            types += [
                (.distanceCrossCountrySkiing, [.crossCountrySkiing]),
                (.distanceSkatingSports, [.skatingSports]),
                (.distanceRowing, [.rowing]),
                (.distancePaddleSports, [.paddleSports]),
            ]
        }
        return types
    }()

    static func setDistance(on record: inout WorkoutRecord, activity: HKWorkoutActivityType,
                            meters: (HKQuantityTypeIdentifier) -> Double?) {
        var selected: String?
        var stats: [String: Double] = [:]
        for (id, activities) in workoutDistances {
            guard let value = meters(id), value.isFinite, value > 0 else { continue }
            stats[id.rawValue] = value
            if selected == nil || activities.contains(activity) { selected = id.rawValue }
        }
        record.distanceType = selected
        record.distanceKm = rounded(selected.flatMap { stats[$0] }.map { $0 / 1000 }, 3)
        record.distanceStatsMeters = stats.count > 1 ? stats : nil
    }

    /// Exactly what we ask to read. Workouts also need heart rate, active energy and distance so their totals can
    /// be read; routes only when the user turned them on.
    static func readTypes(for types: Set<HealthType>, includeRoutes: Bool) -> Set<HKObjectType> {
        var out = Set<HKObjectType>(types.map { sampleType($0) as HKObjectType })
        if types.contains(.workouts) {
            out.insert(HKQuantityType(.heartRate))
            out.insert(HKQuantityType(.activeEnergyBurned))
            for (id, _) in workoutDistances { out.insert(HKQuantityType(id)) }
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
        let bpm = HKUnit.count().unitDivided(by: .minute())
        let hrStats = w.statistics(for: HKQuantityType(.heartRate))
        var avgHr = hrStats?.averageQuantity()?.doubleValue(for: bpm)
        var maxHr = hrStats?.maximumQuantity()?.doubleValue(for: bpm)
        if avgHr == nil, let s = await heartRateStats(from: w.startDate, to: w.endDate) {
            avgHr = s.avg; maxHr = s.max
        }
        var route: [RoutePoint]?
        if includeRoute { route = await routePoints(for: w) }
        var record = WorkoutRecord(
            id: w.uuid.uuidString,
            type: WorkoutNames.name(w.workoutActivityType),
            start: w.startDate, end: w.endDate,
            durationMin: rounded(w.duration / 60) ?? 0,
            activeKcal: rounded(kcal, 1),
            avgHr: rounded(avgHr, 1), maxHr: rounded(maxHr, 1),
            source: w.sourceRevision.source.name,
            route: route)
        Self.setDistance(on: &record, activity: w.workoutActivityType) { id in
            w.statistics(for: HKQuantityType(id))?.sumQuantity()?.doubleValue(for: .meter())
        }
        return record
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
