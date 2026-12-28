import Foundation
import HealthKit
import CoreLocation

/// Reads Apple Health with anchored queries.
final class HealthKitSource: @unchecked Sendable {
    static let shared = HealthKitSource()
    let store = HKHealthStore()

    static var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    // MARK: Types

    /// The HealthKit type behind a catalog entry. Nil when this iOS version doesn't have it. Looked up by string,
    /// so a type that's newer than the SDK the app was built with still works on a phone that knows it.
    static func objectType(_ type: HealthType) -> HKObjectType? {
        guard type.isAvailable else { return nil }
        switch type.info.kind {
        case .workout: return HKObjectType.workoutType()
        case .sleep: return HKCategoryType(.sleepAnalysis)
        case let .quantity(name, _, _): return HKObjectType.quantityType(forIdentifier: .init(rawValue: "HKQuantityTypeIdentifier" + name))
        case let .category(name, _): return HKObjectType.categoryType(forIdentifier: .init(rawValue: "HKCategoryTypeIdentifier" + name))
        case let .correlation(name): return HKObjectType.correlationType(forIdentifier: .init(rawValue: "HKCorrelationTypeIdentifier" + name))
        case let .characteristic(name): return HKObjectType.characteristicType(forIdentifier: .init(rawValue: "HKCharacteristicTypeIdentifier" + name))
        case .ecg: return HKObjectType.electrocardiogramType()
        case .heartbeatSeries: return HKSeriesType.heartbeat()
        case .activitySummary: return HKObjectType.activitySummaryType()
        case .audiogram: return HKObjectType.audiogramSampleType()
        case .visionPrescription: return HKObjectType.visionPrescriptionType()
        case .stateOfMind:
            if #available(iOS 18.0, *) { return HKObjectType.stateOfMindType() }
        case let .scoredAssessment(name):
            if #available(iOS 18.0, *) { return HKScoredAssessmentType(name == "GAD7" ? .GAD7 : .PHQ9) }
        case .medicationDose:
            if #available(iOS 26.0, *) { return HKObjectType.medicationDoseEventType() }
        }
        return nil
    }

    static func sampleType(_ type: HealthType) -> HKSampleType? { objectType(type) as? HKSampleType }

    static func unit(_ type: HealthType) -> HKUnit? {
        guard case let .quantity(_, unit, _) = type.info.kind else { return nil }
        return HKUnit(from: unit)
    }

    /// iOS doesn't let apps ask for a correlation; they ask for what's in it.
    static func correlationMembers(_ name: String) -> [HKQuantityType] {
        name == "BloodPressure"
            ? [HKQuantityType(.bloodPressureSystolic), HKQuantityType(.bloodPressureDiastolic)]
            : [HKQuantityType(.dietaryEnergyConsumed), HKQuantityType(.dietaryProtein),
               HKQuantityType(.dietaryCarbohydrates), HKQuantityType(.dietaryFatTotal)]
    }

    static let typeByIdentifier: [String: HealthType] = {
        var out: [String: HealthType] = [:]
        for type in HealthType.allCases {
            if case let .quantity(name, _, _) = type.info.kind { out["HKQuantityTypeIdentifier" + name] = type }
            if case let .category(name, _) = type.info.kind { out["HKCategoryTypeIdentifier" + name] = type }
        }
        return out
    }()

    /// The metric name for a HealthKit type, or its raw identifier if we don't export it.
    static func metricName(_ type: HKObjectType) -> String { typeByIdentifier[type.identifier]?.metricName ?? type.identifier }

    static let workoutDistanceTypes: [HKQuantityType] = [
        HKQuantityType(.distanceWalkingRunning), HKQuantityType(.distanceCycling),
        HKQuantityType(.distanceSwimming), HKQuantityType(.distanceDownhillSnowSports),
        HKQuantityType(.distanceWheelchair),
    ]

    /// A workout can hold several distances. The one that fits the activity comes first, so a day of skiing isn't
    /// reported as the few steps to the lift.
    static func orderedDistanceTypes(for activity: HKWorkoutActivityType) -> [HKQuantityType] {
        let preferred: HKQuantityType
        switch activity {
        case .downhillSkiing, .snowboarding, .snowSports: preferred = HKQuantityType(.distanceDownhillSnowSports)
        case .cycling, .handCycling: preferred = HKQuantityType(.distanceCycling)
        case .swimming: preferred = HKQuantityType(.distanceSwimming)
        case .wheelchairWalkPace, .wheelchairRunPace: preferred = HKQuantityType(.distanceWheelchair)
        default: return workoutDistanceTypes
        }
        return [preferred] + workoutDistanceTypes.filter { $0 != preferred }
    }

    /// Exactly what we ask to read. Workouts also need heart rate, active energy and distance so their totals can
    /// be read; routes only when the user turned them on.
    static func readTypes(for types: Set<HealthType>, includeRoutes: Bool) -> Set<HKObjectType> {
        var out = Set<HKObjectType>()
        for type in types {
            switch type.info.kind {
            case let .correlation(name): correlationMembers(name).forEach { out.insert($0) }
            case .medicationDose, .visionPrescription: break   // asked for one by one; see requestPerObjectAuthorization
            default: if let t = objectType(type) { out.insert(t) }
            }
        }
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
        let read = Self.readTypes(for: types, includeRoutes: includeRoutes)
        if !read.isEmpty { try await store.requestAuthorization(toShare: [], read: read) }
    }

    /// Medications and prescriptions are picked one by one in sheets of their own. iOS shows those every time they're
    /// requested, so only ask for types that were just turned on.
    ///
    /// Don't make the user wait for this: if a sheet can't come up (another one is still closing), iOS may never answer.
    func requestPerObjectAuthorization(for new: Set<HealthType>) async {
        guard Self.isAvailable else { return }
        for type in HealthType.sorted(new) where type.isAvailable {
            let object: HKObjectType
            switch type.info.kind {
            case .visionPrescription: object = HKObjectType.visionPrescriptionType()
            case .medicationDose:
                guard #available(iOS 26.0, *) else { continue }
                object = HKObjectType.userAnnotatedMedicationType()
            default: continue
            }
            // Let the sheet or screen before this one close first.
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            DebugLog.shared.write("\(type.metricName): asking iOS which ones may be read")
            do {
                try await store.requestPerObjectReadAuthorization(for: object, predicate: nil)
                DebugLog.shared.write("\(type.metricName): iOS answered")
            } catch {
                DebugLog.shared.write("\(type.metricName): iOS refused, \(DebugLog.describe(error))")
            }
        }
    }

    // MARK: Fetch

    func fetch(_ type: HealthType, anchor: Data?, since: Date?, limit: Int, options: FetchOptions) async throws -> FetchPage {
        switch type.info.kind {
        case .activitySummary: return try await fetchActivitySummaries(anchor: anchor, since: since)
        case let .characteristic(name): return try fetchCharacteristic(name, type: type, anchor: anchor)
        default: break
        }
        // Chosen on a newer iOS and restored to an older one: nothing to read.
        guard let sampleType = Self.sampleType(type) else { return FetchPage(records: HealthBatch(), anchor: nil, hasMore: false) }

        let limit = min(limit, Self.pageLimit(type, options: options))
        let hkAnchor = anchor.flatMap { try? NSKeyedUnarchiver.unarchivedObject(ofClass: HKQueryAnchor.self, from: $0) }
        let predicate = since.map { HKQuery.predicateForSamples(withStart: $0, end: nil, options: .strictStartDate) }
        let (samples, deleted, newAnchor) = try await anchoredQuery(sampleType, predicate: predicate, anchor: hkAnchor, limit: limit)

        var batch = try await records(samples, type: type, options: options)
        batch.deleted = deleted.map { DeletedRecord(type: type.metricName, id: $0.uuid.uuidString) }
        let anchorData = newAnchor.flatMap { try? NSKeyedArchiver.archivedData(withRootObject: $0, requiringSecureCoding: true) }
        return FetchPage(records: batch, anchor: anchorData, hasMore: samples.count >= limit)
    }

    /// Records with long series inside come in smaller pages, so one page never gets huge.
    static func pageLimit(_ type: HealthType, options: FetchOptions) -> Int {
        switch type.info.kind {
        case .ecg: options.includeECGVoltages ? 5 : 500
        case .heartbeatSeries: 200
        default: .max
        }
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

    // MARK: Workouts

    func workoutRecord(_ w: HKWorkout, options: FetchOptions) async throws -> WorkoutRecord {
        let kcal = w.statistics(for: HKQuantityType(.activeEnergyBurned))?.sumQuantity()?.doubleValue(for: .kilocalorie())
        var meters: Double?
        for t in Self.orderedDistanceTypes(for: w.workoutActivityType) {
            if let m = w.statistics(for: t)?.sumQuantity()?.doubleValue(for: .meter()), m > 0 { meters = m; break }
        }
        let bpm = HKUnit.count().unitDivided(by: .minute())
        let hrStats = w.statistics(for: HKQuantityType(.heartRate))
        var avgHr = hrStats?.averageQuantity()?.doubleValue(for: bpm)
        var maxHr = hrStats?.maximumQuantity()?.doubleValue(for: bpm)
        if avgHr == nil, let s = try await heartRateStats(from: w.startDate, to: w.endDate) {
            avgHr = s.avg; maxHr = s.max
        }
        var route: [RoutePoint]?
        if options.includeRoutes { route = try await routePoints(for: w) }
        return WorkoutRecord(
            id: w.uuid.uuidString,
            type: WorkoutNames.name(w.workoutActivityType),
            start: w.startDate, end: w.endDate,
            durationMin: rounded(w.duration / 60) ?? 0,
            activeKcal: rounded(kcal, 1),
            distanceKm: rounded(meters.map { $0 / 1000 }, 3),
            avgHr: rounded(avgHr, 1), maxHr: rounded(maxHr, 1),
            source: w.sourceRevision.source.name,
            route: route,
            stats: Self.workoutStats(w.allStatistics), zones: Self.zones(w),
            events: Self.workoutEvents(w), activities: Self.workoutActivities(w),
            metadata: Self.metadata(w, options))
    }

    /// Fallback for workouts whose stats don't include heart rate (some third-party apps).
    private func heartRateStats(from start: Date, to end: Date) async throws -> (avg: Double?, max: Double?)? {
        try await withCheckedThrowingContinuation { cont in
            let p = HKQuery.predicateForSamples(withStart: start, end: end, options: [])
            let q = HKStatisticsQuery(quantityType: HKQuantityType(.heartRate), quantitySamplePredicate: p,
                                      options: [.discreteAverage, .discreteMax]) { _, stats, error in
                // Locked halfway through: fail the page so it's read again, rather than send it without heart rate.
                if let error, HealthErrors.isLocked(error) { cont.resume(throwing: error); return }
                let bpm = HKUnit.count().unitDivided(by: .minute())
                guard let stats, let avg = stats.averageQuantity() else { cont.resume(returning: nil); return }
                cont.resume(returning: (avg.doubleValue(for: bpm), stats.maximumQuantity()?.doubleValue(for: bpm)))
            }
            store.execute(q)
        }
    }

    private func routePoints(for workout: HKWorkout) async throws -> [RoutePoint]? {
        let routes: [HKWorkoutRoute] = try await withCheckedThrowingContinuation { cont in
            let q = HKSampleQuery(sampleType: HKSeriesType.workoutRoute(), predicate: HKQuery.predicateForObjects(from: workout),
                                  limit: HKObjectQueryNoLimit, sortDescriptors: nil) { _, samples, error in
                if let error, HealthErrors.isLocked(error) { cont.resume(throwing: error); return }
                cont.resume(returning: (samples as? [HKWorkoutRoute]) ?? [])
            }
            store.execute(q)
        }
        guard !routes.isEmpty else { return nil }
        var points: [RoutePoint] = []
        for route in routes {
            let locations: [CLLocation] = try await withCheckedThrowingContinuation { cont in
                var all: [CLLocation] = []
                let q = HKWorkoutRouteQuery(route: route) { _, locations, done, error in
                    all += locations ?? []
                    if let error, HealthErrors.isLocked(error) { cont.resume(throwing: error); return }
                    if done || error != nil { cont.resume(returning: all) }
                }
                store.execute(q)
            }
            points += locations.map {
                RoutePoint(t: $0.timestamp, lat: rounded($0.coordinate.latitude, 6) ?? 0,
                           lon: rounded($0.coordinate.longitude, 6) ?? 0, alt: rounded($0.altitude, 1),
                           speed: $0.speed >= 0 ? rounded($0.speed, 2) : nil, acc: $0.horizontalAccuracy >= 0 ? rounded($0.horizontalAccuracy, 1) : nil)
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

    /// Nil for what can't wake the app; it goes along with whatever sync runs next. Rings and the profile aren't
    /// samples. For correlations and prescriptions HealthKit throws an exception, which would end the app.
    static func observableType(_ type: HealthType) -> HKSampleType? {
        switch type.info.kind {
        case .correlation, .visionPrescription: nil
        default: sampleType(type)
        }
    }

    /// Registers an observer per type, and asks HealthKit to wake us when new data lands.
    func startObserving(types: Set<HealthType>, onChange: @escaping @Sendable (HealthType, @escaping () -> Void) -> Void) {
        guard Self.isAvailable else { return }
        stopObserving()
        var started: [HKObserverQuery] = []
        let failures = BackgroundDeliveryFailures()
        let group = DispatchGroup()
        for type in HealthType.sorted(types) {
            guard let sampleType = Self.observableType(type) else { continue }
            let q = HKObserverQuery(sampleType: sampleType, predicate: nil) { _, completion, error in
                if let error {
                    DebugLog.shared.write("\(type.metricName): iOS stopped reporting changes, \(DebugLog.describe(error))")
                    completion()
                    return
                }
                onChange(type, completion)
            }
            store.execute(q)
            started.append(q)
            group.enter()
            store.enableBackgroundDelivery(for: sampleType, frequency: .immediate) { _, error in
                if let error { failures.add(type, error) }
                group.leave()
            }
        }
        let count = started.count
        group.notify(queue: .global(qos: .utility)) { DebugLog.shared.write("watching \(count) types for changes, \(failures.summary)") }
        observerLock.withLock { observers = started }
    }

    func stopObserving() {
        let old = observerLock.withLock { () -> [HKObserverQuery] in let o = observers; observers = []; return o }
        old.forEach { store.stop($0) }
        store.disableAllBackgroundDelivery { _, _ in }
    }
}

/// Which types iOS won't wake the app for. Only for the debug log.
private final class BackgroundDeliveryFailures: @unchecked Sendable {
    private let lock = NSLock()
    private var names: [String] = []
    private var first: Error?

    func add(_ type: HealthType, _ error: Error) {
        lock.withLock { names.append(type.metricName); first = first ?? error }
    }

    var summary: String {
        lock.withLock {
            guard let first else { return "background delivery on for all" }
            return "background delivery refused for \(names.count) (\(names.prefix(5).joined(separator: ", "))): \(DebugLog.describe(first))"
        }
    }
}
