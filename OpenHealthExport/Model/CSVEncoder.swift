import Foundation

/// CSV output: one table per type. Dates are ISO 8601 (UTC).
enum CSVExport {
    struct Table: Equatable {
        var filename: String   // e.g. "workouts.csv"
        var header: [String]
        var rows: [[String]]

        var text: String { ([header] + rows).map(CSVExport.line).joined() }
        var bodyText: String { rows.map(CSVExport.line).joined() }
    }

    static func tables(for batch: HealthBatch) -> [Table] {
        var out: [Table] = []
        if !batch.workouts.isEmpty {
            out.append(Table(
                filename: "workouts.csv",
                header: ["id", "type", "start", "end", "durationMin", "activeKcal", "distanceKm", "avgHr", "maxHr", "source", "routePoints"],
                rows: batch.workouts.map(workoutRow)))
            out += workoutDetailTables(batch.workouts)
        }
        for type in HealthType.sorted(batch.metrics.keys) {
            guard let samples = batch.metrics[type], !samples.isEmpty, let units = type.units else { continue }
            out.append(Table(
                filename: "\(type.metricName).csv",
                header: ["id", "date", "end", "qty", "units", "source"],
                rows: samples.map { [$0.id, date($0.date), $0.end.map(date) ?? "", num($0.qty), units, $0.source ?? ""] }))
        }
        if !batch.sleep.isEmpty {
            out.append(Table(
                filename: "sleep_analysis.csv",
                header: ["id", "start", "end", "stage", "source"],
                rows: batch.sleep.map { [$0.id, date($0.start), date($0.end), $0.stage, $0.source ?? ""] }))
        }
        for type in HealthType.sorted(batch.categories.keys) {
            guard let samples = batch.categories[type], !samples.isEmpty else { continue }
            out.append(Table(
                filename: "\(type.metricName).csv",
                header: ["id", "start", "end", "value", "rawValue", "source"],
                rows: samples.map { [$0.id, date($0.start), date($0.end), $0.value, String($0.rawValue), $0.source ?? ""] }))
        }
        out += specialTables(for: batch)
        // Metadata gets its own table instead of a new column, so files from older versions keep their layout.
        let metadata = metadataRows(batch)
        if !metadata.isEmpty {
            out.append(Table(filename: "sample_metadata.csv", header: ["type", "id", "key", "value"], rows: metadata))
        }
        if !batch.deleted.isEmpty {
            out.append(Table(filename: "deleted.csv", header: ["type", "id"], rows: batch.deleted.map { [$0.type, $0.id] }))
        }
        return out
    }

    /// `activityId` is empty for the workout as a whole.
    private static func workoutDetailTables(_ workouts: [WorkoutRecord]) -> [Table] {
        var stats: [[String]] = [], zones: [[String]] = [], events: [[String]] = [], parts: [[String]] = []
        func add(_ w: String, _ part: String, _ s: [WorkoutStat]?, _ z: [WorkoutZones]?) {
            stats += (s ?? []).map { [w, part, $0.name, $0.units, num($0.sum), num($0.avg), num($0.min), num($0.max)] }
            for group in z ?? [] {
                zones += group.zones.enumerated().map { i, zone in
                    [w, part, group.name, group.units, group.setBy, String(i + 1), num(zone.min), num(zone.max), num(zone.durationMin)]
                }
            }
        }
        for w in workouts {
            add(w.id, "", w.stats, w.zones)
            events += (w.events ?? []).map { [w.id, $0.type, date($0.start), $0.end.map(date) ?? ""] }
            for p in w.activities ?? [] {
                parts.append([w.id, p.id, p.type, date(p.start), p.end.map(date) ?? "", num(p.durationMin)])
                add(w.id, p.id, p.stats, p.zones)
            }
        }
        return [
            Table(filename: "workout_stats.csv", header: ["workoutId", "activityId", "name", "units", "sum", "avg", "min", "max"], rows: stats),
            Table(filename: "workout_zones.csv", header: ["workoutId", "activityId", "name", "units", "setBy", "zone", "min", "max", "durationMin"], rows: zones),
            Table(filename: "workout_events.csv", header: ["workoutId", "type", "start", "end"], rows: events),
            Table(filename: "workout_activities.csv", header: ["workoutId", "id", "type", "start", "end", "durationMin"], rows: parts),
        ].filter { !$0.rows.isEmpty }
    }

    private static func specialTables(for batch: HealthBatch) -> [Table] {
        var out: [Table] = []
        func add(_ name: String, _ header: [String], _ rows: [[String]]) {
            if !rows.isEmpty { out.append(Table(filename: name + ".csv", header: header, rows: rows)) }
        }
        add("correlations", ["id", "type", "start", "end", "sampleType", "sampleId", "source"], batch.correlations.flatMap { c in
            c.samples.map { [c.id, c.type, date(c.start), date(c.end), $0.type, $0.id, c.source ?? ""] }
        })
        add("ecg", ["id", "start", "end", "classification", "symptoms", "avgHr", "samplingHz", "voltageCount", "source"], batch.ecg.map {
            [$0.id, date($0.start), date($0.end), $0.classification, $0.symptoms, num($0.avgHr), num($0.samplingHz),
             String($0.voltageCount), $0.source ?? ""]
        })
        add("ecg_voltages", ["id", "index", "microvolts"], batch.ecg.flatMap { e in
            (e.microvolts ?? []).enumerated().map { [e.id, String($0.offset), num($0.element)] }
        })
        add("heartbeat_series", ["id", "start", "beat", "seconds", "gapBefore", "source"], batch.heartbeatSeries.flatMap { h in
            let gaps = Set(h.gapsBefore)
            return h.beats.enumerated().map {
                [h.id, date(h.start), String($0.offset), num($0.element), gaps.contains($0.offset) ? "true" : "false", h.source ?? ""]
            }
        })
        add("activity_summary", ["id", "date", "activeKcal", "activeKcalGoal", "moveMin", "moveMinGoal", "exerciseMin",
                                 "exerciseMinGoal", "standHours", "standHoursGoal"], batch.activitySummaries.map {
            [$0.id, $0.date, num($0.activeKcal), num($0.activeKcalGoal), num($0.moveMin), num($0.moveMinGoal), num($0.exerciseMin),
             num($0.exerciseMinGoal), num($0.standHours), num($0.standHoursGoal)]
        })
        add("state_of_mind", ["id", "date", "kind", "valence", "valenceClassification", "labels", "associations", "source"],
            batch.stateOfMind.map {
                [$0.id, date($0.date), $0.kind, num($0.valence), $0.valenceClassification, $0.labels.joined(separator: ";"),
                 $0.associations.joined(separator: ";"), $0.source ?? ""]
            })
        add("assessments", ["id", "type", "date", "score", "risk", "answers", "source"], batch.assessments.map {
            [$0.id, $0.type, date($0.date), String($0.score), $0.risk, $0.answers.map(String.init).joined(separator: ";"), $0.source ?? ""]
        })
        add("audiogram", ["id", "start", "end", "hz", "leftDb", "rightDb", "source"], batch.audiograms.flatMap { a in
            a.points.map { [a.id, date(a.start), date(a.end), num($0.hz), num($0.leftDb), num($0.rightDb), a.source ?? ""] }
        })
        add("medication_dose", ["id", "start", "end", "medication", "nickname", "status", "schedule", "scheduledDate", "dose",
                                "scheduledDose", "units", "source"], batch.medicationDoses.map { m -> [String] in
            var row = [m.id, date(m.start), date(m.end), m.medication ?? "", m.nickname ?? "", m.status, m.schedule]
            row += [m.scheduledDate.map(date) ?? "", num(m.dose), num(m.scheduledDose), m.units, m.source ?? ""]
            return row
        })
        add("vision_prescription", ["id", "type", "issued", "expires", "eye", "sphere", "cylinder", "axisDeg", "add", "baseCurveMm",
                                    "diameterMm", "vertexDistanceMm", "pupillaryDistanceFarMm", "pupillaryDistanceNearMm", "brand", "source"],
            batch.visionPrescriptions.flatMap { v in
                [("right", v.right), ("left", v.left)].compactMap { eye, lens -> [String]? in
                    guard let l = lens else { return nil }
                    var row = [v.id, v.type, date(v.issued), v.expires.map(date) ?? "", eye]
                    row += [num(l.sphere), num(l.cylinder), num(l.axisDeg), num(l.add), num(l.baseCurveMm), num(l.diameterMm)]
                    row += [num(l.vertexDistanceMm), num(l.pupillaryDistanceFarMm), num(l.pupillaryDistanceNearMm), v.brand ?? "", v.source ?? ""]
                    return row
                }
            })
        add("characteristics", ["id", "name", "value"], batch.characteristics.map { [$0.id, $0.name, $0.value] })
        return out
    }

    private static func metadataRows(_ batch: HealthBatch) -> [[String]] {
        var rows: [[String]] = []
        func add(_ type: String, _ id: String, _ metadata: Metadata?) {
            for (key, value) in (metadata ?? [:]).sorted(by: { $0.key < $1.key }) { rows.append([type, id, key, value.text]) }
        }
        batch.workouts.forEach { add("workouts", $0.id, $0.metadata) }
        for type in HealthType.sorted(batch.metrics.keys) { batch.metrics[type]?.forEach { add(type.metricName, $0.id, $0.metadata) } }
        batch.sleep.forEach { add("sleep_analysis", $0.id, $0.metadata) }
        for type in HealthType.sorted(batch.categories.keys) { batch.categories[type]?.forEach { add(type.metricName, $0.id, $0.metadata) } }
        batch.correlations.forEach { add($0.type, $0.id, $0.metadata) }
        batch.ecg.forEach { add("ecg", $0.id, $0.metadata) }
        batch.heartbeatSeries.forEach { add("heartbeat_series", $0.id, $0.metadata) }
        batch.stateOfMind.forEach { add("state_of_mind", $0.id, $0.metadata) }
        batch.assessments.forEach { add($0.type, $0.id, $0.metadata) }
        batch.audiograms.forEach { add("audiogram", $0.id, $0.metadata) }
        batch.medicationDoses.forEach { add("medication_dose", $0.id, $0.metadata) }
        batch.visionPrescriptions.forEach { add("vision_prescription", $0.id, $0.metadata) }
        return rows
    }

    private static func workoutRow(_ w: WorkoutRecord) -> [String] {
        var row: [String] = [w.id, w.type, date(w.start), date(w.end)]
        row += [num(w.durationMin), num(w.activeKcal), num(w.distanceKm), num(w.avgHr), num(w.maxHr)]
        row.append(w.source ?? "")
        row.append(w.route.map { String($0.count) } ?? "")
        return row
    }

    static func line(_ fields: [String]) -> String { fields.map(escape).joined(separator: ",") + "\r\n" }

    static func escape(_ field: String) -> String {
        guard field.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" || $0 == "\r" }) else { return field }
        return "\"" + field.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    private static let iso: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    static func date(_ d: Date) -> String { iso.string(from: d) }

    static func num(_ v: Double?) -> String {
        guard let v, v.isFinite else { return "" }
        if v == v.rounded() && abs(v) < 1e15 { return String(Int64(v)) }
        return String(v)
    }
}
