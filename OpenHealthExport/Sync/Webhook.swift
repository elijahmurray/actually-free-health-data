import Foundation

protocol HTTPTransport: Sendable {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

struct URLSessionTransport: HTTPTransport {
    var session: URLSession = .shared

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else { throw DeliveryError.transport("Not an HTTP response", retryable: false) }
            return (data, http)
        } catch let error as URLError {
            let permanent: Set<URLError.Code> = [.cancelled, .badURL, .unsupportedURL, .userAuthenticationRequired,
                                                 .serverCertificateUntrusted, .serverCertificateHasBadDate,
                                                 .serverCertificateNotYetValid, .serverCertificateHasUnknownRoot,
                                                 .clientCertificateRejected, .appTransportSecurityRequiresSecureConnection]
            throw DeliveryError.transport(error.localizedDescription, retryable: !permanent.contains(error.code))
        }
    }
}

struct WebhookResult: Equatable, Sendable {
    var status: Int
    var body: String
    var batches: Int
}

/// Posts payloads as JSON, one request per batch, retrying each batch with backoff.
struct WebhookClient: Sendable {
    var url: String
    var headers: [HTTPHeader]
    var batchSize: Int = 500
    var transport: HTTPTransport = URLSessionTransport()
    var policy = RetryPolicy()
    var sleep: @Sendable (TimeInterval) async throws -> Void = { try await Task.sleep(nanoseconds: UInt64($0 * 1_000_000_000)) }
    var timeout: TimeInterval = 30

    func validURL() throws -> URL {
        guard let u = URL(string: url.trimmingCharacters(in: .whitespacesAndNewlines)),
              let scheme = u.scheme?.lowercased(), scheme == "https" || scheme == "http", u.host() != nil
        else { throw DeliveryError.badURL }
        return u
    }

    func request(body: Data) throws -> URLRequest {
        var r = URLRequest(url: try validURL(), timeoutInterval: timeout)
        r.httpMethod = "POST"
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.setValue("ActuallyFreeHealthData/\(AppVersion.current)", forHTTPHeaderField: "User-Agent")
        for h in headers {
            let name = h.name.trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty else { continue }
            r.setValue(h.value.trimmingCharacters(in: .whitespaces), forHTTPHeaderField: name)
        }
        r.httpBody = body
        return r
    }

    /// Sends the records, split into batches. Throws on the first batch that still fails after retries.
    @discardableResult
    func deliver(_ records: HealthBatch, now: Date = Date()) async throws -> WebhookResult {
        let parts = records.split(maxRecords: batchSize)
        var last = WebhookResult(status: 0, body: "", batches: 0)
        for (i, part) in parts.enumerated() {
            let info = parts.count > 1 ? ExportPayload.BatchInfo(index: i + 1, count: parts.count) : nil
            let body = try ExportPayload(batch: part, exportedAt: now, batchInfo: info).encoded()
            last = try await post(body)
            last.batches = i + 1
        }
        return last
    }

    /// Sends an empty `"test": true` payload once (no retries) so the user sees the real response.
    func sendTest() async throws -> WebhookResult {
        try await post(ExportPayload.test().encoded(), retry: false)
    }

    private func post(_ body: Data, retry: Bool = true) async throws -> WebhookResult {
        let req = try request(body: body)
        var policy = self.policy
        if !retry { policy.maxAttempts = 1 }
        return try await policy.run(sleep: sleep) { _ in
            let (data, response) = try await transport.send(req)
            let text = String(decoding: data.prefix(2000), as: UTF8.self)
            guard (200...299).contains(response.statusCode) else {
                let ra = response.value(forHTTPHeaderField: "Retry-After").flatMap(TimeInterval.init)
                throw DeliveryError.http(status: response.statusCode, body: text, retryAfter: ra)
            }
            return WebhookResult(status: response.statusCode, body: text, batches: 1)
        }
    }
}
