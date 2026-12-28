import Foundation
import UIKit
import os

/// An optional log for finding out why a sync ran, or didn't. Off by default, stays on the phone until you share it.
///
/// Never write health values, source names, URLs, headers or server replies here: people share this file.
final class DebugLog: @unchecked Sendable {
    static let shared = DebugLog(directory: AppFiles.directory, enabled: { UserDefaults.standard.bool(forKey: defaultsKey) })
    static let defaultsKey = "debugLog"

    private let lock = NSLock()
    private let file: URL
    private let older: URL
    private let enabled: @Sendable () -> Bool
    /// When the file reaches this size it becomes the older one, so there are never more than two.
    private let limit: Int
    private var woken: [String] = []

    init(directory: URL, limit: Int = 1_000_000, enabled: @escaping @Sendable () -> Bool) {
        file = directory.appendingPathComponent("debug.log")
        older = directory.appendingPathComponent("debug-older.log")
        self.limit = limit
        self.enabled = enabled
    }

    var isOn: Bool { enabled() }

    func write(_ message: @autoclosure () -> String) {
        guard enabled() else { return }
        let text = message()
        lock.withLock {
            flushWoken()
            append(text)
        }
    }

    /// iOS reports new data once per type, often dozens at a time. They're collected into one line.
    func woke(_ type: HealthType) {
        guard enabled() else { return }
        lock.withLock { if !woken.contains(type.metricName) { woken.append(type.metricName) } }
    }

    private func flushWoken() {
        guard !woken.isEmpty else { return }
        let names = woken.prefix(8).joined(separator: ", ") + (woken.count > 8 ? " and \(woken.count - 8) more" : "")
        woken = []
        append("HealthKit reported changes: \(names)")
    }

    private func append(_ text: String) {
        let line = Data("\(Self.time.string(from: Date())) [\(ProcessInfo.processInfo.processIdentifier)] \(text)\n".utf8)
        if let size = try? FileManager.default.attributesOfItem(atPath: file.path)[.size] as? Int, size + line.count > limit {
            try? FileManager.default.removeItem(at: older)
            try? FileManager.default.moveItem(at: file, to: older)
        }
        if let handle = try? FileHandle(forWritingTo: file) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: line)
        } else {
            // Writable while the phone is locked, which is when the interesting things happen.
            try? line.write(to: file, options: [.completeFileProtectionUntilFirstUserAuthentication])
        }
    }

    var text: String {
        lock.withLock {
            flushWoken()
            return [older, file].compactMap { try? String(contentsOf: $0, encoding: .utf8) }.joined()
        }
    }

    func clear() {
        lock.withLock {
            woken = []
            [older, file].forEach { try? FileManager.default.removeItem(at: $0) }
        }
    }

    /// One file with everything, for the share sheet.
    func exportFile() -> URL? {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("health-data-debug-log.txt")
        return (try? Data(text.utf8).write(to: url, options: .atomic)) == nil ? nil : url
    }

    private static let time: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH:mm:ss.SSSZ"
        return f
    }()

    // MARK: What to write

    /// An error without anything a server or Health may have put in its text.
    static func describe(_ error: Error) -> String {
        switch error {
        case let DeliveryError.http(status, _, _): return "HTTP \(status)"
        case DeliveryError.transport(_, let retryable): return "no connection (\(retryable ? "retried" : "not retried"))"
        case DeliveryError.badURL: return "invalid URL"
        case DeliveryError.folderMissing: return "folder missing"
        case DeliveryError.file: return "file error"
        default:
            let ns = error as NSError
            return "\(ns.domain) \(ns.code)"
        }
    }

    @MainActor static func deviceState(launching: Bool = false) -> String {
        let app = UIApplication.shared
        let state = switch app.applicationState { case .active: "open"; case .inactive: "inactive"; default: "in background" }
        let refresh = switch app.backgroundRefreshStatus { case .available: "on"; case .denied: "off"; default: "restricted" }
        return "phone \(app.isProtectedDataAvailable ? "unlocked" : "locked"), \(launching ? "" : "app \(state), ")background refresh \(refresh), "
            + "low power \(ProcessInfo.processInfo.isLowPowerModeEnabled ? "on" : "off")"
    }

    @MainActor func writeLaunch() {
        guard enabled() else { return }
        let s = AppSettings.load(), d = DestinationStore.load()
        write("--- launch, version \(AppVersion.current), iOS \(UIDevice.current.systemVersion), \(Self.deviceState(launching: true))")   // iOS always says "background" this early
        write("mode \(s.syncMode.rawValue), set up \(s.onboarded), \(s.types.count) types, \(d.filter(\.enabled).count) of \(d.count) destinations on")
    }

    /// Shows what happened right before iOS ended the app, since that often leaves no crash report.
    @MainActor func watchAppState() {
        let events: [(Notification.Name, String)] = [
            (UIApplication.didEnterBackgroundNotification, "app went to the background"),
            (UIApplication.willEnterForegroundNotification, "app is coming back"),
            (UIApplication.didReceiveMemoryWarningNotification, "iOS warned about low memory"),
            (UIApplication.willTerminateNotification, "app is being closed"),
        ]
        for (name, text) in events {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { _ in
                self.write("\(text), \(os_proc_available_memory() / 1_000_000) MB of memory left")
            }
        }
    }
}

extension HealthBatch {
    /// How long ago the newest record ended, to see how late data arrives.
    var newestDate: Date? {
        let all: [Date?] = [workouts.map(\.end).max(), sleep.map(\.end).max(),
                            metrics.values.joined().map { $0.end ?? $0.date }.max(),
                            categories.values.joined().map(\.end).max(), ecg.map(\.end).max(), heartbeatSeries.map(\.end).max()]
        return all.compactMap { $0 }.max()
    }
}
