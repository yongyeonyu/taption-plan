import XCTest
@testable import TaptionPlan

/// RFT1124A01: 중계 서버 부르기 도우미. 요청 모양·상태별 결과·`Retry-After` 읽기·응답 없음.
@MainActor
final class RelayCallTests: XCTestCase {
    private let host = "relay.example.com"
    private let master = String(repeating: "M", count: 21) + String(repeating: "m", count: 22)

    private func environment(host: String? = "relay.example.com", protocolClass: AnyClass = Phase3RelayStub.self,
                             status: @escaping (URLRequest) -> Int = { _ in 200 }) -> AssistantEnvironment {
        Phase3RelayStub.reset(status: status)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [protocolClass]
        let name = "RelayCallTests.\(UUID().uuidString)"
        addTeardownBlock { UserDefaults(suiteName: name)?.removePersistentDomain(forName: name) }
        return AssistantEnvironment(
            secrets: AssistantMemorySecrets([.master: master]), defaults: UserDefaults(suiteName: name)!,
            session: URLSession(configuration: configuration), host: host, clearConnections: {},
            client: { AssistantClientState(level: .summary, debug: false, locked: true) }
        )
    }

    func testLiveRelayStorageIsIsolated() {
        let session = AssistantEnvironment.live.session
        XCTAssertTrue(session === TripRelay.relaySession)
        XCTAssertFalse(session === URLSession.shared)
        XCTAssertNil(session.configuration.urlCache)
        XCTAssertNil(session.configuration.httpCookieStorage)
        XCTAssertNil(session.configuration.urlCredentialStorage)
        XCTAssertFalse(session.configuration.httpShouldSetCookies)
    }

    func testOversizedHeadersAndChunkedBodiesAreRejected() async throws {
        let env = environment(protocolClass: RelayLengthStub.self)
        for path in ["/declared", "/chunked"] {
            let request = try XCTUnwrap(RelayCall(path, method: "GET").request(token: master, env: env))
            do {
                _ = try await TripRelay.sendThrowing(request, session: env.session)
                XCTFail("과대 응답을 수락함")
            } catch {
                XCTAssertEqual((error as? URLError)?.code, .dataLengthExceedsMaximum)
            }
        }
    }

    func testCancelledRequestDoesNotStart() async throws {
        let env = environment()
        let request = try XCTUnwrap(RelayCall("/app", method: "GET").request(token: master, env: env))
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return await TripRelay.send(request, session: env.session)
        }
        let reply = await task.value
        XCTAssertNil(reply)
        XCTAssertTrue(Phase3RelayStub.requests.isEmpty)
    }

    // MARK: - 요청 만들기

    func testRequestCarriesMethodHeadersQueryBodyAndTimeout() throws {
        let env = environment()
        let body = Data(#"{"a":1}"#.utf8)
        let call = RelayCall("/rules/ops", method: "POST", query: [URLQueryItem(name: "since", value: "3")], body: body, timeout: 30)
        let request = try XCTUnwrap(call.request(token: master, env: env))
        XCTAssertEqual(request.url?.absoluteString, "https://\(host)/rules/ops?since=3")
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.timeoutInterval, 30)
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer \(master)")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Content-Type"), "application/json")
        XCTAssertEqual(request.httpBody, body)
        let client = try XCTUnwrap(request.value(forHTTPHeaderField: TripRelay.clientHeaderName))
        XCTAssertTrue(client.hasSuffix(";summary;locked"), client)
    }

    func testRequestMatchesTheOldBuilderAndDefaultsToTenSeconds() throws {
        let env = environment()
        let call = RelayCall("/pin", method: "GET")
        let request = try XCTUnwrap(call.request(token: master, env: env))
        let old = try XCTUnwrap(TripRelay.relayRequest("/pin", method: "GET", token: master, host: env.host, client: env.client()))
        XCTAssertEqual(request, old)
        XCTAssertEqual(request.timeoutInterval, 10)
        XCTAssertNil(request.value(forHTTPHeaderField: "Content-Type"), "no body, no JSON content type")
        XCTAssertNil(request.httpBody)
    }

    func testNoHostMeansNoRequestAndOffline() async {
        let env = environment(host: nil)
        XCTAssertNil(RelayCall("/pin", method: "GET").request(token: master, env: env))
        let result = await RelayCall("/pin", method: "GET").send(token: master, env: env)
        XCTAssertEqual(result, .offline)
        XCTAssertNil(result.reply)
        XCTAssertTrue(Phase3RelayStub.requests.isEmpty)
    }

    // MARK: - 상태별 결과

    func testStatusMapsToTypedResult() async {
        let cases: [(Int, RelayResult)] = [
            (200, .success(status: 200, data: Data("{}".utf8))),
            (204, .success(status: 204, data: Data("{}".utf8))),
            (304, .serverError(status: 304, data: Data("{}".utf8))),
            (401, .unauthorized(status: 401, data: Data("{}".utf8))),
            (403, .unauthorized(status: 403, data: Data("{}".utf8))),
            (404, .notFound(data: Data("{}".utf8))),
            (409, .serverError(status: 409, data: Data("{}".utf8))),
            (503, .serverError(status: 503, data: Data("{}".utf8))),
        ]
        for (code, expected) in cases {
            let env = environment { _ in code }
            let result = await RelayCall("/tasks", method: "DELETE", query: [URLQueryItem(name: "all", value: "1")]).send(token: master, env: env)
            XCTAssertEqual(result, expected, "status \(code)")
            XCTAssertEqual(result.status, code)
            XCTAssertEqual(result.reply?.status, code)
            XCTAssertEqual(result.isSuccess, (200..<300).contains(code))
            XCTAssertEqual(Phase3RelayStub.requests.map(\.summary), ["DELETE /tasks"])
            XCTAssertEqual(Phase3RelayStub.requests.first?.token, master)
            XCTAssertEqual(Phase3RelayStub.requests.first?.query, "all=1")
        }
    }

    // MARK: - 429와 Retry-After

    func testLongRetryAfterHeaderIsReturnedWithoutResending() async {
        let env = environment { _ in 429 }
        Phase3RelayStub.retryAfter = "30"
        let result = await RelayCall("/activity", method: "POST", body: Data("{}".utf8)).send(token: master, env: env)
        XCTAssertEqual(result, .rateLimited(retryAfter: 30, data: Data("{}".utf8)))
        XCTAssertEqual(result.status, 429)
        XCTAssertEqual(Phase3RelayStub.requests.count, 1, "waits longer than five seconds are not retried")
    }

    func testRetryAfterFallsBackToBodyThenFifteenSecondsAndIsClamped() async {
        var env = environment { _ in 429 }
        Phase3RelayStub.body = #"{"error":"daily_limit","retryAfter":12}"#
        var result = await RelayCall("/app", method: "POST").send(token: master, env: env)
        XCTAssertEqual(result, .rateLimited(retryAfter: 12, data: Data(Phase3RelayStub.body.utf8)))

        env = environment { _ in 429 }
        Phase3RelayStub.body = #"{"error":"daily_limit"}"#
        result = await RelayCall("/app", method: "POST").send(token: master, env: env)
        XCTAssertEqual(result, .rateLimited(retryAfter: 15, data: Data(Phase3RelayStub.body.utf8)))

        env = environment { _ in 429 }
        Phase3RelayStub.retryAfter = "600"
        result = await RelayCall("/app", method: "POST").send(token: master, env: env)
        if case .rateLimited(let wait, _) = result { XCTAssertEqual(wait, 60) } else { XCTFail("\(result)") }
        XCTAssertEqual(Phase3RelayStub.requests.count, 1)
    }

    func testShortRetryAfterIsResentTwiceLikeBefore() async {
        let env = environment { _ in 429 }
        Phase3RelayStub.retryAfter = "0"
        let result = await RelayCall("/app", method: "POST").send(token: master, env: env)
        XCTAssertEqual(result, .rateLimited(retryAfter: 0, data: Data("{}".utf8)))
        XCTAssertEqual(Phase3RelayStub.requests.count, 3, "the first send plus two retries")
    }

    func testSingleAttemptDoesNotResend() async {
        let env = environment { _ in 429 }
        Phase3RelayStub.retryAfter = "0"
        let request = RelayCall("/usage/report", method: "POST").request(token: master, env: env)
        let result = await TripRelay.$singleAttempt.withValue(true) { await RelayCall.send(request, session: env.session) }
        XCTAssertEqual(result.status, 429)
        XCTAssertEqual(Phase3RelayStub.requests.count, 1)
    }

    // MARK: - 응답 없음

    func testNetworkFailureIsOffline() async {
        let env = environment(protocolClass: RelayCallOfflineStub.self)
        let result = await RelayCall("/pin", method: "GET").send(token: master, env: env)
        XCTAssertEqual(result, .offline)
        XCTAssertNil(result.status)
        XCTAssertNil(result.data)
        XCTAssertFalse(result.isSuccess)
    }

    func testPreparedMasterIsNilWithoutHost() async {
        let env = environment(host: nil)
        let token = await RelayCall.preparedMaster(env)
        XCTAssertNil(token)
    }
}

/// 연결이 끊긴 것처럼 실패한다.
final class RelayCallOfflineStub: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() { client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet)) }
    override func stopLoading() {}
}

private final class RelayLengthStub: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        guard let url = request.url else { return }
        let declared = url.path == "/declared"
        let headers = declared ? ["Content-Length": String(TripRelay.responseLimit + 1)] : [:]
        guard let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: headers) else { return }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        if !declared {
            let chunk = Data(repeating: 1, count: 65536)
            for _ in 0..<(TripRelay.responseLimit / chunk.count) { client?.urlProtocol(self, didLoad: chunk) }
            client?.urlProtocol(self, didLoad: Data([2]))
        }
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}
