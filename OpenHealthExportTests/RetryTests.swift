import XCTest
@testable import OpenHealthExport

final class ScriptedTransport: HTTPTransport, @unchecked Sendable {
    enum Step { case status(Int, [String: String] = [:]), fail(retryable: Bool) }
    var steps: [Step]
    var requests: [URLRequest] = []
    init(_ steps: [Step]) { self.steps = steps }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        requests.append(request)
        let step = steps.isEmpty ? .status(200) : steps.removeFirst()
        switch step {
        case let .status(code, headers):
            return (Data("{\"ok\":true}".utf8), HTTPURLResponse(url: request.url!, statusCode: code, httpVersion: nil, headerFields: headers)!)
        case let .fail(retryable):
            throw DeliveryError.transport("offline", retryable: retryable)
        }
    }
}

final class SleepRecorder: @unchecked Sendable {
    var delays: [TimeInterval] = []
}

final class RetryTests: XCTestCase {
    func testBackoffIsExponentialAndCapped() {
        let p = RetryPolicy(maxAttempts: 10, baseDelay: 1, maxDelay: 30, jitter: 0)
        XCTAssertEqual((1...7).map { p.delay(afterAttempt: $0) }, [1, 2, 4, 8, 16, 30, 30])
    }

    func testJitterStaysInBounds() {
        let p = RetryPolicy(baseDelay: 4, maxDelay: 30, jitter: 0.25)
        XCTAssertEqual(p.delay(afterAttempt: 1, random: { 0 }), 3)
        XCTAssertEqual(p.delay(afterAttempt: 1, random: { 0.5 }), 4)
        XCTAssertEqual(p.delay(afterAttempt: 1, random: { 0.999999 }), 5, accuracy: 0.001)
    }

    func testRetryAfterWins() {
        let p = RetryPolicy(maxDelay: 30)
        XCTAssertEqual(p.delay(afterAttempt: 1, retryAfter: 7), 7)
        XCTAssertEqual(p.delay(afterAttempt: 1, retryAfter: 600), 30)
    }

    func testRetryableStatuses() {
        XCTAssertTrue(RetryPolicy.isRetryable(status: 429))
        XCTAssertTrue(RetryPolicy.isRetryable(status: 503))
        XCTAssertTrue(RetryPolicy.isRetryable(status: 408))
        XCTAssertFalse(RetryPolicy.isRetryable(status: 400))
        XCTAssertFalse(RetryPolicy.isRetryable(status: 401))
        XCTAssertFalse(RetryPolicy.isRetryable(status: 404))
    }

    func client(_ t: ScriptedTransport, _ rec: SleepRecorder, batchSize: Int = 500) -> WebhookClient {
        var c = WebhookClient(url: "https://example.com/ingest",
                              headers: [HTTPHeader(name: "Authorization", value: "Bearer s3cret"), HTTPHeader(name: " ", value: "x")],
                              batchSize: batchSize, transport: t)
        c.policy = RetryPolicy(maxAttempts: 4, baseDelay: 1, maxDelay: 30, jitter: 0)
        c.sleep = { rec.delays.append($0) }
        return c
    }

    func batch(_ n: Int) -> HealthBatch {
        var b = HealthBatch()
        b.metrics[.steps] = (0..<n).map { MetricSample(id: "s\($0)", date: Date(timeIntervalSince1970: 0), end: nil, qty: 1, source: nil) }
        return b
    }

    func testRetriesThenSucceeds() async throws {
        let t = ScriptedTransport([.status(503), .fail(retryable: true), .status(200)])
        let rec = SleepRecorder()
        let r = try await client(t, rec).deliver(batch(2))
        XCTAssertEqual(r.status, 200)
        XCTAssertEqual(t.requests.count, 3)
        XCTAssertEqual(rec.delays, [1, 2])
    }

    func testGivesUpAfterMaxAttempts() async {
        let t = ScriptedTransport([.status(500), .status(500), .status(500), .status(500), .status(200)])
        let rec = SleepRecorder()
        do {
            try await client(t, rec).deliver(batch(1))
            XCTFail("should throw")
        } catch {
            XCTAssertEqual(error as? DeliveryError, .http(status: 500, body: "{\"ok\":true}", retryAfter: nil))
        }
        XCTAssertEqual(t.requests.count, 4)
        XCTAssertEqual(rec.delays, [1, 2, 4])
    }

    func testDoesNotRetryClientErrors() async {
        let t = ScriptedTransport([.status(401)])
        let rec = SleepRecorder()
        do { try await client(t, rec).deliver(batch(1)); XCTFail() } catch {}
        XCTAssertEqual(t.requests.count, 1)
        XCTAssertTrue(rec.delays.isEmpty)
    }

    func testHonorsRetryAfterHeader() async throws {
        let t = ScriptedTransport([.status(429, ["Retry-After": "5"]), .status(200)])
        let rec = SleepRecorder()
        try await client(t, rec).deliver(batch(1))
        XCTAssertEqual(rec.delays, [5])
    }

    func testBatchesAndHeaders() async throws {
        let t = ScriptedTransport([])
        let rec = SleepRecorder()
        let r = try await client(t, rec, batchSize: 2).deliver(batch(5))
        XCTAssertEqual(r.batches, 3)
        XCTAssertEqual(t.requests.count, 3)
        let req = t.requests[0]
        XCTAssertEqual(req.httpMethod, "POST")
        XCTAssertEqual(req.value(forHTTPHeaderField: "Authorization"), "Bearer s3cret")
        XCTAssertEqual(req.value(forHTTPHeaderField: "Content-Type"), "application/json")
        let body = try JSONSerialization.jsonObject(with: req.httpBody!) as! [String: Any]
        let batch = body["batch"] as! [String: Int]
        XCTAssertEqual(batch, ["index": 1, "count": 3])
    }

    func testTestSendDoesNotRetry() async {
        let t = ScriptedTransport([.status(503), .status(200)])
        let rec = SleepRecorder()
        do { _ = try await client(t, rec).sendTest(); XCTFail() } catch {}
        XCTAssertEqual(t.requests.count, 1)
        let body = try? JSONSerialization.jsonObject(with: t.requests[0].httpBody!) as? [String: Any]
        XCTAssertEqual(body?["test"] as? Bool, true)
    }

    func testBadURL() {
        let c = WebhookClient(url: "not a url", headers: [])
        XCTAssertThrowsError(try c.validURL())
        XCTAssertThrowsError(try WebhookClient(url: "ftp://x.com", headers: []).validURL())
        XCTAssertNoThrow(try WebhookClient(url: " https://x.com/a ", headers: []).validURL())
    }
}
