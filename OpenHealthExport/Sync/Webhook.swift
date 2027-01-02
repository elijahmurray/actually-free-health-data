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
    var paired = false
    var transport: HTTPTransport = URLSessionTransport()

    var policy = RetryPolicy()
    var sleep: @Sendable (TimeInterval) async throws -> Void = { try await Task.sleep(nanoseconds: UInt64($0 * 1_000_000_000)) }
    var timeout: TimeInterval = 30

    static func pairedWebhook(_ destination: Destination) -> WebhookClient {
        WebhookClient(url: destination.url, headers: destination.headers, batchSize: destination.batchSize,
                      paired: true, transport: URLSessionTransport(session: .pairing))
    }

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
            let text = paired ? "" : String(decoding: data.prefix(2000), as: UTF8.self)
            guard (200...299).contains(response.statusCode) else {
                let ra = response.value(forHTTPHeaderField: "Retry-After").flatMap(TimeInterval.init)
                throw DeliveryError.http(status: response.statusCode, body: text, retryAfter: ra)
            }
            return WebhookResult(status: response.statusCode, body: text, batches: 1)
        }
    }
}

/// Neither the exchange code nor a health POST should follow a redirect.
final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

struct PairingLink: Sendable {
    let endpoint: URL
    private let code: String

    init?(_ url: URL) {
        // Match the entire wire representation. No escaping, userinfo, ports or extra parameters.
        let parts = url.absoluteString.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 6, parts.prefix(4).elementsEqual(["afhd:", "", "pair", "v1"]),
              parts[4].count <= 253, parts[4].contains("."),
              parts[4].split(separator: ".", omittingEmptySubsequences: false).allSatisfy({
                  $0.wholeMatch(of: #/[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?/#) != nil
              }),
              parts[4].split(separator: ".").last?.wholeMatch(of: #/[a-z]{2,63}/#) != nil,
              parts[5].wholeMatch(of: #/[A-Za-z0-9_-]{22,128}/#) != nil,
              let endpoint = URL(string: "https://\(parts[4])/.well-known/afhd/pair/v1")
        else { return nil }
        self.endpoint = endpoint
        code = String(parts[5])
    }

    func redeem(using transport: HTTPTransport = URLSessionTransport(session: .pairing)) async throws -> PairingOffer {
        var request = URLRequest(url: endpoint, timeoutInterval: 15)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(["code": code])
        let (data, response) = try await transport.send(request)
        guard response.statusCode == 200, response.url == endpoint, data.count <= 8192,
              response.mimeType == "application/json" else { throw PairingOffer.Invalid() }
        return try PairingOffer(data, endpoint: endpoint)
    }
}

extension URLSession {
    static let pairing: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.urlCache = nil
        return URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: nil)
    }()
}

struct PairingOffer {
    struct Invalid: Error {}
    private struct Reply: Decodable {
        let path: String
        let token: String
        let types: [HealthType]
        let expiresAt: Date
    }

    let url: URL
    let types: Set<HealthType>
    private let reply: Reply

    init(_ data: Data, endpoint: URL, now: Date = Date()) throws {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let r = try decoder.decode(Reply.self, from: data)
        guard (1...256).contains(r.path.count),
              r.path.wholeMatch(of: #/(?:/[a-zA-Z0-9_-]+)+/#) != nil,
              r.token.wholeMatch(of: #/[A-Za-z0-9._~-]{16,2048}/#) != nil,
              !r.path.contains(r.token),
              !r.types.isEmpty, Set(r.types).count == r.types.count,
              r.expiresAt > now, r.expiresAt.timeIntervalSince(now) <= 300,
              let url = URL(string: r.path, relativeTo: endpoint)?.absoluteURL,
              url.host == endpoint.host else { throw Invalid() }
        self.url = url
        types = Set(r.types)
        reply = r
    }

    func isExpired(at date: Date = Date()) -> Bool { date >= reply.expiresAt }

    func destination(selected: Set<HealthType>, available: Set<HealthType>, now: Date = Date()) throws -> Destination {
        guard !isExpired(at: now), !selected.isEmpty, selected.isSubset(of: types.intersection(available)),
              let host = url.host else { throw Invalid() }
        // Disk dates have second precision. Never round back into history.
        return Destination(name: host, kind: .webhook, types: selected,
                           since: Date(timeIntervalSince1970: ceil(now.timeIntervalSince1970)),
                           url: url.absoluteString, pairedTypes: selected,
                           headers: [HTTPHeader(name: "Authorization", value: "Bearer " + reply.token)])
    }
}
