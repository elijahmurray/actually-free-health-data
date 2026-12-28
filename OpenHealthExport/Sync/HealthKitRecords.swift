import Foundation
import HealthKit

/// What to read beyond the samples themselves.
struct FetchOptions: Equatable, Sendable {
    var includeRoutes = false
    var includeMetadata = false
    var includeECGVoltages = false
}

/// HealthKit with the user's options applied, which is what the sync engine reads from.
struct HealthKitSession: HealthDataSource {
    var source: HealthKitSource = .shared
    var options: FetchOptions

    func fetch(_ type: HealthType, anchor: Data?, since: Date?, limit: Int, includeRoutes: Bool) async throws -> FetchPage {
        var options = options
        options.includeRoutes = includeRoutes
        let log = DebugLog.shared, began = Date()
        func took() -> String { "\(Int(Date().timeIntervalSince(began) * 1000)) ms" }
        do {
            let page = try await source.fetch(type, anchor: anchor, since: since, limit: limit, options: options)
            if !page.records.isEmpty {
                let age = page.records.newestDate.map { ", newest \(Int(Date().timeIntervalSince($0) / 60)) min old" } ?? ""
                log.write("  \(type.metricName): read \(page.records.recordCount) (\(page.records.deleted.count) deletions) in \(took())\(age)\(page.hasMore ? ", more to come" : "")")
            }
            return page
        } catch {
            log.write("  \(type.metricName): reading failed after \(took()), \(DebugLog.describe(error))")
            throw error
        }
    }
}

/// Turns HealthKit samples into our records.
extension HealthKitSource {
    func records(_ samples: [HKSample], type: HealthType, options: FetchOptions) async throws -> HealthBatch {
        var batch = HealthBatch()
        switch type.info.kind {
        case .workout:
            for case let w as HKWorkout in samples { batch.workouts.append(try await workoutRecord(w, options: options)) }
        case .sleep:
            batch.sleep = samples.compactMap { $0 as? HKCategorySample }.map {
                SleepSample(id: $0.uuid.uuidString, start: $0.startDate, end: $0.endDate, stage: Self.sleepStage($0.value),
                            source: $0.sourceName, metadata: Self.metadata($0, options))
            }
        case .quantity:
            batch.metrics[type] = samples.compactMap { $0 as? HKQuantitySample }.map { Self.metricSample($0, type: type, options: options) }
        case let .category(_, values):
            batch.categories[type] = samples.compactMap { $0 as? HKCategorySample }.map {
                CategorySample(id: $0.uuid.uuidString, start: $0.startDate, end: $0.endDate, value: values.name($0.value),
                               rawValue: $0.value, source: $0.sourceName, metadata: Self.metadata($0, options))
            }
        case .correlation:
            batch.correlations = samples.compactMap { $0 as? HKCorrelation }.map { c in
                let members = c.objects.map { CorrelationRecord.Member(type: Self.metricName($0.sampleType), id: $0.uuid.uuidString) }
                return CorrelationRecord(id: c.uuid.uuidString, type: type.metricName, start: c.startDate, end: c.endDate,
                                         samples: members.sorted { ($0.type, $0.id) < ($1.type, $1.id) },
                                         source: c.sourceName, metadata: Self.metadata(c, options))
            }
        case .ecg:
            for case let e as HKElectrocardiogram in samples { batch.ecg.append(try await ecgRecord(e, options: options)) }
        case .heartbeatSeries:
            for case let h as HKHeartbeatSeriesSample in samples { batch.heartbeatSeries.append(try await heartbeatRecord(h, options: options)) }
        case .audiogram:
            batch.audiograms = samples.compactMap { $0 as? HKAudiogramSample }.map { Self.audiogramRecord($0, options) }
        case .visionPrescription:
            batch.visionPrescriptions = samples.compactMap { $0 as? HKVisionPrescription }.map { Self.visionRecord($0, options) }
        case .stateOfMind:
            if #available(iOS 18.0, *) {
                batch.stateOfMind = samples.compactMap { $0 as? HKStateOfMind }.map { Self.stateOfMindRecord($0, options) }
            }
        case .scoredAssessment:
            if #available(iOS 18.0, *) { batch.assessments = samples.compactMap { Self.assessmentRecord($0, options) } }
        case .medicationDose:
            if #available(iOS 26.0, *), !samples.isEmpty {
                let medications = try await HKUserAnnotatedMedicationQueryDescriptor().result(for: store)
                let byID = Dictionary(medications.map { ($0.medication.identifier, $0) }, uniquingKeysWith: { a, _ in a })
                batch.medicationDoses = samples.compactMap { $0 as? HKMedicationDoseEvent }.map {
                    Self.doseRecord($0, medication: byID[$0.medicationConceptIdentifier], options)
                }
            }
        case .activitySummary, .characteristic:
            break   // not samples
        }
        return batch
    }

    static func metricSample(_ s: HKQuantitySample, type: HealthType, options: FetchOptions) -> MetricSample {
        guard case let .quantity(_, unit, scale) = type.info.kind else { preconditionFailure("\(type.rawValue) isn't a quantity") }
        return MetricSample(id: s.uuid.uuidString, date: s.startDate, end: s.endDate == s.startDate ? nil : s.endDate,
                            qty: rounded(s.quantity.doubleValue(for: HKUnit(from: unit)) * scale, 3) ?? 0,
                            source: s.sourceName, metadata: metadata(s, options))
    }

    // MARK: Workout details

    /// Totals and averages for every quantity that belongs to the workout and that we may read.
    static func workoutStats(_ all: [HKQuantityType: HKStatistics]) -> [WorkoutStat]? {
        let stats = all.compactMap { type, s -> WorkoutStat? in
            guard let known = typeByIdentifier[type.identifier], case let .quantity(_, name, scale) = known.info.kind else { return nil }
            let unit = HKUnit(from: name)
            func value(_ q: HKQuantity?) -> Double? { rounded(q.map { $0.doubleValue(for: unit) * scale }, 3) }
            let cumulative = type.aggregationStyle == .cumulative
            return WorkoutStat(name: known.metricName, units: known.units ?? name,
                               sum: cumulative ? value(s.sumQuantity()) : nil, avg: cumulative ? nil : value(s.averageQuantity()),
                               min: cumulative ? nil : value(s.minimumQuantity()), max: cumulative ? nil : value(s.maximumQuantity()))
        }
        return stats.isEmpty ? nil : stats.sorted { $0.name < $1.name }
    }

    static func workoutEvents(_ w: HKWorkout) -> [WorkoutEvent]? {
        let events = (w.workoutEvents ?? []).map { e in
            let i = e.dateInterval
            return WorkoutEvent(type: eventName(e.type), start: i.start, end: i.duration > 0 ? i.end : nil)
        }
        return events.isEmpty ? nil : events
    }

    static func eventName(_ type: HKWorkoutEventType) -> String {
        switch type {
        case .pause: "pause"
        case .resume: "resume"
        case .lap: "lap"
        case .marker: "marker"
        case .motionPaused: "motionPaused"
        case .motionResumed: "motionResumed"
        case .segment: "segment"
        case .pauseOrResumeRequest: "pauseOrResumeRequest"
        @unknown default: "unknown"
        }
    }

    /// The parts of a multisport or interval workout. A single part that is the whole workout says nothing new.
    static func workoutActivities(_ w: HKWorkout) -> [WorkoutPart]? {
        let parts = w.workoutActivities
        if parts.count == 1, let only = parts.first, abs(only.startDate.timeIntervalSince(w.startDate)) < 1,
           abs((only.endDate ?? w.endDate).timeIntervalSince(w.endDate)) < 1 { return nil }
        let out = parts.map { p in
            WorkoutPart(id: p.uuid.uuidString, type: WorkoutNames.name(p.workoutConfiguration.activityType), start: p.startDate, end: p.endDate,
                        durationMin: rounded(p.duration / 60) ?? 0, stats: workoutStats(p.allStatistics), zones: zones(p))
        }
        return out.isEmpty ? nil : out
    }

    static func zones(_ w: HKWorkout) -> [WorkoutZones]? {
        #if compiler(>=6.4)
        if #available(iOS 27.0, *) { return zones(w.zoneGroupsByType) }
        #endif
        return nil
    }

    static func zones(_ p: HKWorkoutActivity) -> [WorkoutZones]? {
        #if compiler(>=6.4)
        if #available(iOS 27.0, *) { return zones(p.zoneGroupsByType) }
        #endif
        return nil
    }

    #if compiler(>=6.4)
    @available(iOS 27.0, *)
    static func zones(_ groups: [HKQuantityType: HKWorkoutZoneGroup]?) -> [WorkoutZones]? {
        let out = (groups ?? [:]).compactMap { type, group -> WorkoutZones? in
            guard let known = typeByIdentifier[type.identifier], let units = known.units else { return nil }
            let unit = HKUnit(from: units)
            let source = switch group.configuration.source { case .system: "system"; case .user: "user"; case .app: "app"; @unknown default: "unknown" }
            return WorkoutZones(name: known.metricName, units: units, setBy: source, zones: group.zoneDurations.map {
                .init(min: rounded($0.zone.minimum?.doubleValue(for: unit), 1), max: rounded($0.zone.maximum?.doubleValue(for: unit), 1),
                      durationMin: rounded($0.duration / 60) ?? 0)
            })
        }
        return out.isEmpty ? nil : out.sorted { $0.name < $1.name }
    }
    #endif

    // MARK: Metadata

    /// Hardware serial numbers and signatures say nothing about your health, so they stay on the phone.
    static let droppedMetadataKeys: Set<String> = [HKMetadataKeyDeviceSerialNumber, HKMetadataKeyUDIDeviceIdentifier,
                                                   HKMetadataKeyUDIProductionIdentifier, HKMetadataKeyDigitalSignature]

    static func metadata(_ object: HKObject, _ options: FetchOptions) -> Metadata? {
        guard options.includeMetadata, let raw = object.metadata else { return nil }
        return metadata(raw)
    }

    static func metadata(_ raw: [String: Any]) -> Metadata? {
        var out = Metadata()
        for (key, value) in raw where !droppedMetadataKeys.contains(key) {
            switch value {
            case let s as String: out[key] = .string(s)
            case let n as NSNumber:
                if CFGetTypeID(n) == CFBooleanGetTypeID() { out[key] = .bool(n.boolValue) }
                else if n.doubleValue.isFinite { out[key] = .number(n.doubleValue) }
            case let d as Date: out[key] = .string(CSVExport.date(d))
            default: out[key] = .string(String(describing: value))   // HKQuantity prints as "120 count/min"
            }
        }
        return out.isEmpty ? nil : out
    }

    // MARK: Heart

    private func ecgRecord(_ e: HKElectrocardiogram, options: FetchOptions) async throws -> ECGRecord {
        var microvolts: [Double]?
        if options.includeECGVoltages {
            var all: [Double] = []
            all.reserveCapacity(e.numberOfVoltageMeasurements)
            let unit = HKUnit.voltUnit(with: .micro)
            for try await m in HKElectrocardiogramQueryDescriptor(e).results(for: store) {
                if let q = m.quantity(for: .appleWatchSimilarToLeadI) { all.append(rounded(q.doubleValue(for: unit), 1) ?? 0) }
            }
            microvolts = all
        }
        return ECGRecord(id: e.uuid.uuidString, start: e.startDate, end: e.endDate,
                         classification: Self.ecgClassification(e.classification), symptoms: Self.ecgSymptoms(e.symptomsStatus),
                         avgHr: rounded(e.averageHeartRate?.doubleValue(for: HKUnit(from: "count/min")), 1),
                         samplingHz: rounded(e.samplingFrequency?.doubleValue(for: .hertz()), 3),
                         voltageCount: e.numberOfVoltageMeasurements, microvolts: microvolts,
                         source: e.sourceName, metadata: Self.metadata(e, options))
    }

    static func ecgClassification(_ c: HKElectrocardiogram.Classification) -> String {
        switch c {
        case .notSet: "notSet"
        case .sinusRhythm: "sinusRhythm"
        case .atrialFibrillation: "atrialFibrillation"
        case .inconclusiveLowHeartRate: "inconclusiveLowHeartRate"
        case .inconclusiveHighHeartRate: "inconclusiveHighHeartRate"
        case .inconclusivePoorReading: "inconclusivePoorReading"
        case .inconclusiveOther: "inconclusiveOther"
        default: "unrecognized"
        }
    }

    static func ecgSymptoms(_ s: HKElectrocardiogram.SymptomsStatus) -> String {
        switch s {
        case .none: "none"
        case .present: "present"
        default: "notSet"
        }
    }

    private func heartbeatRecord(_ h: HKHeartbeatSeriesSample, options: FetchOptions) async throws -> HeartbeatSeriesRecord {
        var beats: [Double] = [], gaps: [Int] = []
        for try await beat in HKHeartbeatSeriesQueryDescriptor(h).results(for: store) {
            if beat.precededByGap { gaps.append(beats.count) }
            beats.append(rounded(beat.timeIntervalSinceStart, 4) ?? 0)
        }
        return HeartbeatSeriesRecord(id: h.uuid.uuidString, start: h.startDate, end: h.endDate, beats: beats, gapsBefore: gaps,
                                     source: h.sourceName, metadata: Self.metadata(h, options))
    }

    // MARK: Hearing, vision

    static func audiogramRecord(_ a: HKAudiogramSample, _ options: FetchOptions) -> AudiogramRecord {
        let db = HKUnit.decibelHearingLevel()
        let points = a.sensitivityPoints.map { p in
            var left: HKQuantity?, right: HKQuantity?
            if #available(iOS 18.1, *) {
                left = p.tests.first { $0.side == .left }?.sensitivity
                right = p.tests.first { $0.side == .right }?.sensitivity
            } else {
                left = p.leftEarSensitivity
                right = p.rightEarSensitivity
            }
            return AudiogramRecord.Point(hz: p.frequency.doubleValue(for: .hertz()), leftDb: rounded(left?.doubleValue(for: db), 1),
                                         rightDb: rounded(right?.doubleValue(for: db), 1))
        }
        return AudiogramRecord(id: a.uuid.uuidString, start: a.startDate, end: a.endDate, points: points,
                               source: a.sourceName, metadata: metadata(a, options))
    }

    static func visionRecord(_ v: HKVisionPrescription, _ options: FetchOptions) -> VisionPrescriptionRecord {
        let mm = HKUnit.meterUnit(with: .milli)
        func lens(_ l: HKLensSpecification?) -> VisionPrescriptionRecord.Lens? {
            guard let l else { return nil }
            var out = VisionPrescriptionRecord.Lens(sphere: rounded(l.sphere.doubleValue(for: .diopter())) ?? 0)
            out.cylinder = rounded(l.cylinder?.doubleValue(for: .diopter()))
            out.axisDeg = rounded(l.axis?.doubleValue(for: .degreeAngle()), 1)
            out.add = rounded(l.addPower?.doubleValue(for: .diopter()))
            if let c = l as? HKContactsLensSpecification {
                out.baseCurveMm = rounded(c.baseCurve?.doubleValue(for: mm))
                out.diameterMm = rounded(c.diameter?.doubleValue(for: mm))
            }
            if let g = l as? HKGlassesLensSpecification {
                out.vertexDistanceMm = rounded(g.vertexDistance?.doubleValue(for: mm))
                out.pupillaryDistanceFarMm = rounded(g.farPupillaryDistance?.doubleValue(for: mm))
                out.pupillaryDistanceNearMm = rounded(g.nearPupillaryDistance?.doubleValue(for: mm))
            }
            return out
        }
        let glasses = v as? HKGlassesPrescription, contacts = v as? HKContactsPrescription
        return VisionPrescriptionRecord(id: v.uuid.uuidString, type: v.prescriptionType == .contacts ? "contacts" : "glasses",
                                        issued: v.dateIssued, expires: v.expirationDate,
                                        right: lens(glasses?.rightEye ?? contacts?.rightEye), left: lens(glasses?.leftEye ?? contacts?.leftEye),
                                        brand: contacts?.brand, source: v.sourceName, metadata: metadata(v, options))
    }

    // MARK: Mental wellbeing, medications

    @available(iOS 18.0, *)
    static func stateOfMindRecord(_ s: HKStateOfMind, _ options: FetchOptions) -> StateOfMindRecord {
        StateOfMindRecord(id: s.uuid.uuidString, date: s.startDate, kind: s.kind == .dailyMood ? "daily_mood" : "momentary_emotion",
                          valence: rounded(s.valence, 3) ?? 0,
                          valenceClassification: name(valenceNames, s.valenceClassification.rawValue),
                          labels: s.labels.map { name(moodLabels, $0.rawValue) },
                          associations: s.associations.map { name(moodAssociations, $0.rawValue) },
                          source: s.sourceName, metadata: metadata(s, options))
    }

    /// These enums count up from 1, in the order of HKStateOfMind.h.
    private static func name(_ names: [String], _ rawValue: Int) -> String {
        names.indices.contains(rawValue - 1) ? names[rawValue - 1] : "unknown_\(rawValue)"
    }
    static let valenceNames = ["very_unpleasant", "unpleasant", "slightly_unpleasant", "neutral", "slightly_pleasant", "pleasant", "very_pleasant"]
    static let moodLabels = ["amazed", "amused", "angry", "anxious", "ashamed", "brave", "calm", "content", "disappointed", "discouraged",
                             "disgusted", "embarrassed", "excited", "frustrated", "grateful", "guilty", "happy", "hopeless", "irritated",
                             "jealous", "joyful", "lonely", "passionate", "peaceful", "proud", "relieved", "sad", "scared", "stressed",
                             "surprised", "worried", "annoyed", "confident", "drained", "hopeful", "indifferent", "overwhelmed", "satisfied"]
    static let moodAssociations = ["community", "current_events", "dating", "education", "family", "fitness", "friends", "health", "hobbies",
                                   "identity", "money", "partner", "self_care", "spirituality", "tasks", "travel", "work", "weather"]

    @available(iOS 18.0, *)
    static func assessmentRecord(_ s: HKSample, _ options: FetchOptions) -> AssessmentRecord? {
        if let g = s as? HKGAD7Assessment {
            let risk = ["noneToMinimal", "mild", "moderate", "severe"]
            return AssessmentRecord(id: g.uuid.uuidString, type: "gad7", date: g.startDate, score: g.score, risk: name(risk, g.risk.rawValue),
                                    answers: g.answers.map(\.rawValue), source: g.sourceName, metadata: metadata(g, options))
        }
        if let p = s as? HKPHQ9Assessment {
            let risk = ["noneToMinimal", "mild", "moderate", "moderatelySevere", "severe"]
            return AssessmentRecord(id: p.uuid.uuidString, type: "phq9", date: p.startDate, score: p.score, risk: name(risk, p.risk.rawValue),
                                    answers: p.answers.map(\.rawValue), source: p.sourceName, metadata: metadata(p, options))
        }
        return nil
    }

    @available(iOS 26.0, *)
    static func doseRecord(_ d: HKMedicationDoseEvent, medication: HKUserAnnotatedMedication?, _ options: FetchOptions) -> MedicationDoseRecord {
        let status = switch d.logStatus {
        case .notInteracted: "notInteracted"
        case .notificationNotSent: "notificationNotSent"
        case .snoozed: "snoozed"
        case .taken: "taken"
        case .skipped: "skipped"
        case .notLogged: "notLogged"
        @unknown default: "unknown"
        }
        return MedicationDoseRecord(id: d.uuid.uuidString, start: d.startDate, end: d.endDate, medication: medication?.medication.displayText,
                                    nickname: medication?.nickname, status: status,
                                    schedule: d.scheduleType == .asNeeded ? "asNeeded" : "scheduled", scheduledDate: d.scheduledDate,
                                    dose: d.doseQuantity, scheduledDose: d.scheduledDoseQuantity, units: d.unit.unitString,
                                    source: d.sourceName, metadata: metadata(d, options))
    }

    // MARK: Things without samples (rings, profile)

    /// How many days back the rings are read again. They keep changing during the day, and a watch can sync late.
    static let summaryLookbackDays = 14

    func fetchActivitySummaries(anchor: Data?, since: Date?) async throws -> FetchPage {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let seen = SnapshotAnchor(anchor)
        var start = since ?? Date(timeIntervalSince1970: 0)
        if let newest = seen.digests.keys.max(), let day = Self.day(newest, calendar),
           let lookback = calendar.date(byAdding: .day, value: -Self.summaryLookbackDays, to: day) {
            start = max(start, lookback)
        }
        func components(_ d: Date) -> DateComponents {
            var c = calendar.dateComponents([.era, .year, .month, .day], from: d)
            c.calendar = calendar
            return c
        }
        let predicate = HKQuery.predicate(forActivitySummariesBetweenStart: components(start), end: components(Date()))
        let summaries: [HKActivitySummary] = try await withCheckedThrowingContinuation { cont in
            store.execute(HKActivitySummaryQuery(predicate: predicate) { _, summaries, error in
                if let error { cont.resume(throwing: error) } else { cont.resume(returning: summaries ?? []) }
            })
        }
        let (changed, next) = seen.changes(in: summaries.map { Self.summaryRecord($0, calendar) }.sorted { $0.date < $1.date }, id: \.id)
        var batch = HealthBatch()
        batch.activitySummaries = changed
        return FetchPage(records: batch, anchor: next.data, hasMore: false)
    }

    private static func day(_ id: String, _ calendar: Calendar) -> Date? {
        let parts = id.suffix(10).split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }

    static func summaryRecord(_ s: HKActivitySummary, _ calendar: Calendar) -> ActivitySummaryRecord {
        let c = s.dateComponents(for: calendar)
        let day = String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
        func value(_ q: HKQuantity?, _ unit: HKUnit) -> Double? { rounded(q?.doubleValue(for: unit), 1) }
        return ActivitySummaryRecord(id: "activity_summary-\(day)", date: day,
                                     activeKcal: value(s.activeEnergyBurned, .kilocalorie()) ?? 0,
                                     activeKcalGoal: value(s.activeEnergyBurnedGoal, .kilocalorie()) ?? 0,
                                     moveMin: value(s.appleMoveTime, .minute()) ?? 0, moveMinGoal: value(s.appleMoveTimeGoal, .minute()) ?? 0,
                                     exerciseMin: value(s.appleExerciseTime, .minute()) ?? 0, exerciseMinGoal: value(s.exerciseTimeGoal, .minute()),
                                     standHours: value(s.appleStandHours, .count()) ?? 0, standHoursGoal: value(s.standHoursGoal, .count()))
    }

    func fetchCharacteristic(_ name: String, type: HealthType, anchor: Data?) throws -> FetchPage {
        let value: String?
        do {
            value = try characteristic(name)
        } catch {
            // Not set, or no permission: HealthKit doesn't say which, and there's nothing to send either way.
            if HealthErrors.isLocked(error) { throw error }
            value = nil
        }
        let record = value.map { CharacteristicRecord(id: type.metricName, name: type.metricName, value: $0) }
        let (changed, next) = SnapshotAnchor(anchor).changes(in: record.map { [$0] } ?? [], id: \.id)
        var batch = HealthBatch()
        batch.characteristics = changed
        return FetchPage(records: batch, anchor: next.data, hasMore: false)
    }

    private func characteristic(_ name: String) throws -> String? {
        switch name {
        case "DateOfBirth":
            let c = try store.dateOfBirthComponents()
            guard let y = c.year, let m = c.month, let d = c.day else { return nil }
            return String(format: "%04d-%02d-%02d", y, m, d)
        case "BiologicalSex": return Self.pick([1: "female", 2: "male", 3: "other"], try store.biologicalSex().biologicalSex.rawValue)
        case "BloodType":
            return Self.pick([1: "A+", 2: "A-", 3: "B+", 4: "B-", 5: "AB+", 6: "AB-", 7: "O+", 8: "O-"], try store.bloodType().bloodType.rawValue)
        case "FitzpatrickSkinType":
            return Self.pick([1: "I", 2: "II", 3: "III", 4: "IV", 5: "V", 6: "VI"], try store.fitzpatrickSkinType().skinType.rawValue)
        case "WheelchairUse": return Self.pick([1: "no", 2: "yes"], try store.wheelchairUse().wheelchairUse.rawValue)
        case "ActivityMoveMode":
            return Self.pick([1: "activeEnergy", 2: "appleMoveTime"], try store.activityMoveMode().activityMoveMode.rawValue)
        case "ReferenceSex":
            // The getter only exists in the iOS 27.3 SDK (Xcode 27.3).
            #if compiler(>=6.4.4)
            if #available(iOS 27.3, *) {
                return Self.pick([1: "female", 2: "male"], try store.referenceSex.rawValue)
            }
            #endif
            return nil
        default: return nil
        }
    }

    private static func pick(_ names: [Int: String], _ rawValue: Int) -> String? { names[rawValue] }
}

/// A stand-in for HealthKit's anchor, for data that has none: remembers what each record looked like when it was
/// last sent, so only new and changed ones go again.
struct SnapshotAnchor: Equatable, Sendable {
    var digests: [String: String] = [:]

    init(_ data: Data?) {
        digests = data.flatMap { try? JSONDecoder().decode([String: String].self, from: $0) } ?? [:]
    }

    var data: Data? { try? ExportPayload.encoder().encode(digests) }

    func changes<T: Encodable>(in records: [T], id: (T) -> String) -> (changed: [T], next: SnapshotAnchor) {
        guard !records.isEmpty else { return ([], self) }
        var next = SnapshotAnchor(nil)
        var changed: [T] = []
        for r in records {
            let digest = (try? ExportPayload.encoder().encode(r)).map { String(decoding: $0, as: UTF8.self) } ?? ""
            if digests[id(r)] != digest { changed.append(r) }
            next.digests[id(r)] = digest
        }
        return (changed, next)
    }
}

extension HKSample {
    var sourceName: String { sourceRevision.source.name }
}

extension HealthBatch {
    /// Drops records that start after `end` (for "Export now").
    mutating func keep(until end: Date) {
        workouts.removeAll { $0.start > end }
        sleep.removeAll { $0.start > end }
        metrics = metrics.mapValues { $0.filter { $0.date <= end } }
        categories = categories.mapValues { $0.filter { $0.start <= end } }
        correlations.removeAll { $0.start > end }
        ecg.removeAll { $0.start > end }
        heartbeatSeries.removeAll { $0.start > end }
        stateOfMind.removeAll { $0.date > end }
        assessments.removeAll { $0.date > end }
        audiograms.removeAll { $0.start > end }
        medicationDoses.removeAll { $0.start > end }
        visionPrescriptions.removeAll { $0.issued > end }
    }
}
