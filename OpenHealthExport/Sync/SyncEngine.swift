import Foundation

/// One page of new data for one type, since an anchor.
struct FetchPage: Sendable {
    var records: HealthBatch
    /// Pass this back next time to get only what's newer. Commit it only after the page was delivered.
    var anchor: Data?
    /// More pages may be waiting (the page hit the limit).
    var hasMore: Bool
}

protocol HealthDataSource: Sendable {
    func fetch(_ type: HealthType, anchor: Data?, since: Date?, limit: Int, includeRoutes: Bool) async throws -> FetchPage
}

/// Something that accepts a batch of records (a webhook, a folder).
protocol DeliveryTarget: Sendable {
    /// Records per page. Webhooks use their batch size, so one page is one POST and anchors move after each.
    var pageSize: Int { get }
    func deliver(_ records: HealthBatch, type: HealthType) async throws
}

struct DestinationSyncResult: Equatable, Sendable {
    var sent = RecordCounts()
    var error: String?
    /// Health data couldn't be read because the phone is locked.
    var locked = false
    /// Stopped before everything was sent (out of time, or cancelled). The rest goes with the next sync.
    var incomplete = false
    var success: Bool { error == nil }
}

/// How far a sync is, for the Sync tab.
struct SyncProgress: Equatable, Sendable {
    var type: HealthType
    var finishedTypes: Int
    var totalTypes: Int
    /// Sent to this destination so far.
    var records: Int
    var destination = ""
}

/// The core loop: for each type, fetch since the destination's anchor, deliver, and only then move the anchor.
/// A failed delivery leaves the anchor where it was, so the same records go again next time and nothing is skipped.
/// A delivered page moves the anchor, so it is never sent again.
struct SyncEngine: Sendable {
    var source: HealthDataSource
    var anchors: AnchorStore
    /// Safety stop so one sync can't run forever.
    var maxPagesPerType = 200

    /// `deadline` is checked before each page; `onProgress` is called before each type and after each page.
    func sync(destination: Destination, types: Set<HealthType>, target: DeliveryTarget, includeRoutes: Bool,
              deadline: Date? = nil, onProgress: @Sendable (SyncProgress) -> Void = { _ in }) async -> DestinationSyncResult {
        var result = DestinationSyncResult()
        var readErrors: [String] = []

        /// True when there's no time left. The anchors are only ever moved after a delivery, so stopping is safe.
        func shouldStop() -> Bool {
            guard Task.isCancelled || deadline.map({ Date() >= $0 }) == true else { return false }
            result.incomplete = true
            return true
        }
        func finish() -> DestinationSyncResult {
            if result.error == nil, let first = readErrors.first {
                result.error = readErrors.count == 1 ? first : "\(first) (and \(readErrors.count - 1) more data types)"
            }
            return result
        }

        let sorted = HealthType.sorted(types.intersection(destination.types))
        for (i, type) in sorted.enumerated() {
            func report() { onProgress(SyncProgress(type: type, finishedTypes: i, totalTypes: sorted.count, records: result.sent.recordCount)) }
            report()
            var pages = 0
            while true {
                if shouldStop() { return finish() }
                if pages == maxPagesPerType { result.incomplete = true; break }
                pages += 1
                let anchor = anchors.anchor(destination: destination.id, type: type)
                let page: FetchPage
                do {
                    page = try await source.fetch(type, anchor: anchor, since: destination.since,
                                                  limit: target.pageSize, includeRoutes: includeRoutes && type == .workouts)
                } catch {
                    if Task.isCancelled { result.incomplete = true; return finish() }
                    let message = "Reading \(type.title.lowercasedFirst): \(HealthErrors.describe(error))"
                    if HealthErrors.isLocked(error) {
                        // Every other type would fail the same way.
                        result.locked = true
                        result.error = message
                        return result
                    }
                    // One unreadable type shouldn't hold up the others.
                    readErrors.append(message)
                    break
                }
                if !page.records.isEmpty {
                    let began = Date()
                    do {
                        try await target.deliver(page.records, type: type)
                        DebugLog.shared.write("  \(type.metricName): delivered in \(Int(Date().timeIntervalSince(began) * 1000)) ms")
                    } catch {
                        DebugLog.shared.write("  \(type.metricName): delivery failed after \(Int(Date().timeIntervalSince(began) * 1000)) ms, \(DebugLog.describe(error))")
                        if Task.isCancelled { result.incomplete = true; return finish() }
                        result.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                        return result
                    }
                    result.sent.add(page.records.counts)
                }
                // Unless "Send everything again" reset it in the meantime: then start over.
                if let newAnchor = page.anchor, newAnchor != anchor, anchors.anchor(destination: destination.id, type: type) == anchor {
                    anchors.setAnchor(newAnchor, destination: destination.id, type: type)
                }
                report()
                if !page.hasMore || page.records.isEmpty { break }
            }
        }
        return finish()
    }
}

enum HealthErrors {
    /// HKError.errorDatabaseInaccessible: the phone is locked and Health data is encrypted.
    static func isLocked(_ error: Error) -> Bool {
        let ns = error as NSError
        return ns.domain == "com.apple.healthkit" && ns.code == 6
    }

    /// Some sideloading tools drop the HealthKit entitlement when they sign the app. Then iOS never even asks.
    static func isMissingEntitlement(_ error: Error) -> Bool {
        let ns = error as NSError
        return ns.domain == "com.apple.healthkit" && ns.localizedDescription.contains("com.apple.developer.healthkit")
    }

    static func describe(_ error: Error) -> String {
        let ns = error as NSError
        if isLocked(error) { return "Health data is locked while the phone is locked. It will sync after you unlock." }
        // HKError.errorAuthorizationNotDetermined: the permission sheet for this type never came up.
        if ns.domain == "com.apple.healthkit", ns.code == 5 {
            return "iOS hasn't asked for permission yet. Open About › Data types and tap Save."
        }
        if isMissingEntitlement(error) {
            return "This copy of the app was signed without Apple Health access. Install it with a tool that keeps the HealthKit entitlement, such as Xcode."
        }
        return error.localizedDescription
    }
}

struct WebhookTarget: DeliveryTarget {
    var client: WebhookClient
    var pageSize: Int { max(1, client.batchSize) }
    func deliver(_ records: HealthBatch, type: HealthType) async throws { try await client.deliver(records) }
}
