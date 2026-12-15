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
        if !batch.deleted.isEmpty {
            out.append(Table(filename: "deleted.csv", header: ["type", "id"], rows: batch.deleted.map { [$0.type, $0.id] }))
        }
        return out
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
