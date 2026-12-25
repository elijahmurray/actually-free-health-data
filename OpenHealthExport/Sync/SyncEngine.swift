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
    var sent = HealthBatch()
    var error: String?
    var success: Bool { error == nil }
}

/// The core loop: for each type, fetch since the destination's anchor, deliver, and only then move the anchor.
/// A failed delivery leaves the anchor where it was, so the same records go again next time and nothing is skipped.
/// A delivered page moves the anchor, so it is never sent again.
struct SyncEngine: Sendable {
    var source: HealthDataSource
    var anchors: AnchorStore
    /// Safety stop so one sync can't run forever.
    var maxPagesPerType = 200

    func sync(destination: Destination, types: Set<HealthType>, target: DeliveryTarget, includeRoutes: Bool) async -> DestinationSyncResult {
        var result = DestinationSyncResult()
        let approved = destination.pairedTypes ?? destination.types
        let allowRoutes = includeRoutes && destination.pairedTypes == nil
        for type in HealthType.sorted(types.intersection(destination.types).intersection(approved)) {
            var pages = 0
            while pages < maxPagesPerType {
                pages += 1
                let anchor = anchors.anchor(destination: destination.id, type: type)
                let page: FetchPage
                do {
                    page = try await source.fetch(type, anchor: anchor, since: destination.since,
                                                  limit: target.pageSize, includeRoutes: allowRoutes && type == .workouts)
                } catch {
                    result.error = "Reading \(type.title.lowercased()): \(HealthErrors.describe(error))"
                    return result
                }
                if !page.records.isEmpty {
                    do {
                        try await target.deliver(page.records, type: type)
                    } catch {
                        result.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                        return result
                    }
                    result.sent.append(page.records)
                }
                if let newAnchor = page.anchor { anchors.setAnchor(newAnchor, destination: destination.id, type: type) }
                if !page.hasMore || page.records.isEmpty { break }
            }
        }
        return result
    }
}

enum HealthErrors {
    static func describe(_ error: Error) -> String {
        let ns = error as NSError
        // HKError.errorDatabaseInaccessible = 6: the phone is locked and Health data is encrypted.
        if ns.domain == "com.apple.healthkit", ns.code == 6 {
            return "Health data is locked while the phone is locked. It will sync after you unlock."
        }
        return error.localizedDescription
    }
}

struct WebhookTarget: DeliveryTarget {
    var client: WebhookClient
    var pageSize: Int { max(1, client.batchSize) }
    func deliver(_ records: HealthBatch, type: HealthType) async throws { try await client.deliver(records) }
}
