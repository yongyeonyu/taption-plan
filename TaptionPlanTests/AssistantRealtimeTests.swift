import BOKKIBYOA
import Synchronization
import TaptionLedgerCore
import XCTest
@testable import TaptionPlan

/// RTA1120A02: 앱의 실시간 소켓. 가짜 소켓·가짜 시계만 쓰고 네트워크는 타지 않는다.
@MainActor
final class AssistantRealtimeTests: XCTestCase {
    func testPlanManagerReturnRequiresExactRequest() throws {
        let id = UUID()
        let request = PlanManagerTransfer.requestURL(id)
        XCTAssertEqual(request.absoluteString, "bokkibyoa://register/plan/" + id.uuidString.lowercased())
        let prefix = "bokki-byoa-plan://registration/" + id.uuidString.lowercased() + "/"
        for outcome in PlanManagerTransfer.Outcome.allCases {
            let url = try XCTUnwrap(URL(string: prefix + outcome.rawValue))
            XCTAssertEqual(PlanManagerTransfer.result(url, for: id), outcome)
            XCTAssertNil(PlanManagerTransfer.result(url, for: UUID()))
        }
        for suffix in ["unknown", "success?code=x", "success#x", "cancel/", "SUCCESS"] {
            XCTAssertNil(PlanManagerTransfer.result(try XCTUnwrap(URL(string: prefix + suffix)), for: id))
        }
        XCTAssertThrowsError(try PlanManagerTransfer.deadline(now: 100, expires: 100))
        XCTAssertEqual(try PlanManagerTransfer.deadline(now: 100, expires: 900), 220)
        XCTAssertEqual(try PlanManagerTransfer.deadline(now: 100, expires: 101), 101)
    }

    func testPlanManagerUsesOnlyInstalledNativeAppWithoutSecrets() {
        XCTAssertNil(PlanManagerSection.destination { _ in false })
        let url = PlanManagerSection.destination { _ in true }
        XCTAssertEqual(url?.absoluteString, "bokkibyoa://manage/plan")
        XCTAssertNil(url?.query)
        XCTAssertNil(url?.fragment)
    }

    func testHubRequiresExactLocalOfferAndActiveApproval() {
        let offer = PlanHubRulesOffer()
        let p = offer.proposal
        XCTAssertFalse(offer.permits(p, approved: false, unlocked: true))
        XCTAssertFalse(offer.permits(p, approved: true, unlocked: false))
        XCTAssertFalse(offer.permits(PlanHubRulesOffer().proposal, approved: true, unlocked: true))
        for (revision, tool) in [(p.revision + 1, p.tool), (p.revision, "plan.other")] {
            let changed = AgentProposal(conversation: p.conversation, command: p.command,
                target: p.target, options: p.options, revision: revision, tool: tool)
            XCTAssertFalse(offer.permits(changed, approved: true, unlocked: true))
        }
        XCTAssertTrue(offer.permits(p, approved: true, unlocked: true))
    }

    func testHubCompletionOnlyResendsTheOriginalReceiptForTheSameRunningJob() throws {
        let offer = PlanHubRulesOffer()
        let saved = PlanHubCompletion(proposal: offer.proposal)
        func status(_ phase: String, progress: Int = 0, receipt: UUID? = nil,
                    proposal: AgentProposal? = nil) throws -> AgentStatus {
            let data = try JSONEncoder().encode(proposal ?? offer.proposal)
            var payload: [String: Any] = ["proposal": try JSONSerialization.jsonObject(with: data),
                                          "phase": phase, "progress": progress]
            payload["result"] = receipt?.uuidString
            return try JSONDecoder().decode(AgentStatus.self, from: JSONSerialization.data(withJSONObject: payload))
        }
        XCTAssertTrue(try saved.needsReport(status("running")))
        XCTAssertFalse(try saved.needsReport(status("completed", progress: 100, receipt: saved.receipt)))
        XCTAssertThrowsError(try saved.needsReport(status("completed", progress: 100, receipt: UUID())))
        XCTAssertThrowsError(try saved.needsReport(status("completed", progress: 99, receipt: saved.receipt)))
        XCTAssertThrowsError(try saved.needsReport(status("running", proposal: PlanHubRulesOffer().proposal)))
        for phase in ["accepted", "pending", "rejected", "failed", "cancelled"] {
            XCTAssertThrowsError(try saved.needsReport(status(phase)))
        }
    }

    func testLocalChoiceRequiresCurrentExplicitApproval() throws {
        var choice = PlanLocalChoice(now: 1)
        let line = try XCTUnwrap(choice.reference).line
        XCTAssertFalse(choice.receive(line + " extra", now: 2))
        XCTAssertTrue(choice.receive(line, now: 3))
        XCTAssertFalse(choice.consume(approved: true, unlocked: false, now: 4))
        XCTAssertFalse(choice.receive(line, now: 5))
        let json = String(decoding: try JSONEncoder().encode(XCTUnwrap(choice.reference)), as: UTF8.self)
        XCTAssertTrue(choice.receive(json, now: 6))
        XCTAssertFalse(choice.consume(approved: false, unlocked: true, now: 7))
        let newLine = try XCTUnwrap(choice.reference).line
        XCTAssertTrue(choice.receive(newLine, now: 8))
        XCTAssertTrue(choice.consume(approved: true, unlocked: true, now: 9))
        XCTAssertFalse(choice.consume(approved: true, unlocked: true, now: 10))
        XCTAssertFalse(choice.receive(newLine, now: 11))
        let fresh = try XCTUnwrap(choice.reference).line
        XCTAssertTrue(choice.receive(fresh, now: 12))
        XCTAssertFalse(choice.consume(approved: true, unlocked: true, now: 310))
    }

    private func defaults() -> UserDefaults {
        let name = "realtime-\(UUID().uuidString)"
        let d = UserDefaults(suiteName: name)!
        addTeardownBlock { d.removePersistentDomain(forName: name) }
        return d
    }

    /// 미리 정한 글자를 차례로 돌려주고, 다 주면 오류(연결 끊김)를 던진다.
    private final class ScriptedSocket: AssistantSocket {
        private struct State { var script: [String]; var cancelled = false; var sent: [String] = [] }
        private let state: Mutex<State>
        init(_ script: [String]) { state = Mutex(State(script: script)) }
        var cancelled: Bool { state.withLock { $0.cancelled } }
        func receive() async throws -> String {
            guard let next = state.withLock({ $0.script.isEmpty ? nil : $0.script.removeFirst() }) else { throw URLError(.networkConnectionLost) }
            return next
        }
        func send(_ text: String) async throws { state.withLock { $0.sent.append(text) } }
        func cancel() { state.withLock { $0.cancelled = true } }
    }

    func testParseReadsKnownMessagesAndIgnoresJunk() {
        XCTAssertEqual(AssistantRealtimeMessage.parse(#"{"type":"hello","latest":412,"oldest":213,"now":1}"#), .hello(latest: 412, oldest: 213))
        XCTAssertEqual(AssistantRealtimeMessage.parse(#"{"type":"cmd","e":7,"id":"c1","kind":"addMemo","at":1}"#), .event(RealtimeEvent(e: 7, type: "cmd", entity: nil, id: "c1")))
        XCTAssertEqual(AssistantRealtimeMessage.parse(#"{"type":"patch","e":8,"entity":"plan","at":1}"#), .event(RealtimeEvent(e: 8, type: "patch", entity: "plan", id: nil)))
        XCTAssertEqual(AssistantRealtimeMessage.parse(#"{"type":"resync"}"#), .resync)
        XCTAssertEqual(AssistantRealtimeMessage.parse(#"{"type":"ready","latest":9}"#), .ready(latest: 9))
        for junk in ["null", "pong", "{bad", "[]", #"{"type":5}"#, #"{"type":"nope"}"#, String(repeating: "x", count: 200_000)] {
            XCTAssertNil(AssistantRealtimeMessage.parse(junk), junk.prefix(20).description)
        }
    }

    func testHelloLatestIsNotUsedAsCursorUntilEventsAreAllReceived() {
        var cursor = AssistantRealtimeCursor(value: 3)
        cursor.beginConnection()
        XCTAssertEqual(cursor.apply(.hello(latest: 10, oldest: 1)), [])
        XCTAssertEqual(cursor.value, 3, "hello만으로는 커서가 앞서지 않는다")
        XCTAssertEqual(cursor.apply(.events([RealtimeEvent(e: 4, type: "cmd", entity: nil, id: "a"), RealtimeEvent(e: 5, type: "cmd", entity: nil, id: "b")], more: true)), [.refresh], "같은 종류는 한 번만")
        XCTAssertEqual(cursor.value, 5)
        _ = cursor.apply(.ready(latest: 10))
        XCTAssertEqual(cursor.value, 10)
        XCTAssertEqual(cursor.apply(.event(RealtimeEvent(e: 9, type: "cmd", entity: nil, id: "old"))), [], "이미 본 이벤트는 다시 일하지 않는다")
        XCTAssertEqual(cursor.apply(.resync), [.fullRefresh])
        XCTAssertEqual(cursor.value, 10, "resync는 전체 확인으로 따라잡으므로 hello의 마지막 번호로 옮겨 다시 resync가 되지 않게 한다")
    }

    func testPatchEntitiesMapToOnlyTheScreensThatNeedThem() {
        func act(_ entity: String) -> AssistantRealtimeAction? { AssistantRealtimeCursor.action(for: RealtimeEvent(e: 1, type: "patch", entity: entity, id: nil)) }
        XCTAssertEqual(act("plan"), .refresh)
        XCTAssertEqual(act("tasks"), .tasks)
        XCTAssertEqual(act("rules"), .rules)
        XCTAssertNil(act("day")); XCTAssertNil(act("memo")); XCTAssertNil(act("app"))
    }

    func testBackoffGrowsFromOneSecondToSixtyWithJitter() {
        XCTAssertEqual(AssistantRealtimeBackoff.delay(attempt: 1, jitter: 0), 1)
        XCTAssertEqual(AssistantRealtimeBackoff.delay(attempt: 4, jitter: 0), 8)
        XCTAssertEqual(AssistantRealtimeBackoff.delay(attempt: 20, jitter: 0), 60)
        XCTAssertEqual(AssistantRealtimeBackoff.delay(attempt: 2, jitter: 0.25), 2.5)
    }

    /// REV1124 S8: 붙자마자 끊기면 간격이 계속 늘고(60초 상한), 오래 붙어 있던 접속 뒤에만 1초로 돌아온다.
    func testReconnectBacksOffUntilAStableSessionResetsIt() {
        var reconnect = AssistantRealtimeReconnect()
        let flapping = (0..<8).map { _ in reconnect.delay(afterHello: true, connectedFor: 1, jitter: 0) }
        XCTAssertEqual(flapping, [1, 2, 4, 8, 16, 32, 60, 60], "인사만 받고 곧 끊기면 성공으로 치지 않는다")
        XCTAssertEqual(reconnect.delay(afterHello: false, connectedFor: 600, jitter: 0), 60, "인사 없이 오래 걸린 접속도 실패")
        XCTAssertEqual(reconnect.delay(afterHello: true, connectedFor: AssistantRealtimeReconnect.stableSeconds, jitter: 0), 1)
        XCTAssertEqual(reconnect.delay(afterHello: true, connectedFor: 0, jitter: 0), 2)
        reconnect.reset()
        XCTAssertEqual(reconnect.delay(afterHello: false, connectedFor: 0, jitter: 0.25), 1.25)
        XCTAssertTrue(AssistantRealtime.socketSession === AssistantRealtime.socketSession, "소켓 세션은 하나를 다시 쓴다")
    }

    func testCommandEventRefreshesOnceAndCursorIsSavedAndRestored() async {
        let d = defaults()
        let realtime = AssistantRealtime()
        let socket = ScriptedSocket([#"{"type":"hello","latest":2,"oldest":1,"now":1}"#, #"{"type":"cmd","e":1,"id":"c1","kind":"addMemo","at":1}"#, "pong", #"{"type":"cmd","e":1,"id":"c1","kind":"addMemo","at":1}"#, #"{"type":"ready","latest":2}"#])
        var applied: [AssistantRealtimeAction] = []
        var sockets = 0
        await realtime.run(defaults: d, makeSocket: { since in
            sockets += 1
            XCTAssertEqual(since, 0)
            return sockets == 1 ? socket : nil
        }, wait: { _ in withUnsafeCurrentTask { $0?.cancel() } }, apply: { applied.append($0) })
        XCTAssertEqual(applied, [.refresh], "같은 이벤트 두 번 → 반영 1회")
        XCTAssertEqual(d.integer(forKey: AssistantRealtime.cursorKey), 2)
        XCTAssertTrue(socket.cancelled)
        XCTAssertFalse(realtime.isConnected)
    }

    func testDisabledToggleOrOffModeNeverOpensASocket() async {
        let d = defaults()
        AssistantRealtime.setEnabled(false, defaults: d)
        var opened = 0
        await AssistantRealtime().run(defaults: d, makeSocket: { _ in opened += 1; return nil }, wait: { _ in withUnsafeCurrentTask { $0?.cancel() } }, apply: { _ in })
        XCTAssertEqual(opened, 0, "토글 끔 → 소켓 0개")
        AssistantRealtime.setEnabled(true, defaults: d)
        AssistantLiveSync.setMode(.off, defaults: d)
        await AssistantRealtime().run(defaults: d, makeSocket: { _ in opened += 1; return nil }, wait: { _ in withUnsafeCurrentTask { $0?.cancel() } }, apply: { _ in })
        XCTAssertEqual(opened, 0, "세그먼트 끔 → 소켓 0개")
    }

    func testThreeFailedConnectionsFallBackToPollingAndRetryOnlyAfterThirtyMinutes() async {
        let d = defaults()
        let realtime = AssistantRealtime()
        var waits: [TimeInterval] = []
        var sockets = 0
        await realtime.run(defaults: d, makeSocket: { _ in sockets += 1; return ScriptedSocket([]) }, wait: { seconds in
            waits.append(seconds)
            if seconds >= AssistantRealtime.retryAfterDown { withUnsafeCurrentTask { $0?.cancel() } }
        }, apply: { _ in })
        XCTAssertEqual(sockets, 3)
        XCTAssertTrue(realtime.isDown)
        XCTAssertEqual(waits.last, AssistantRealtime.retryAfterDown)
        XCTAssertFalse(realtime.isConnected, "끊기면 짧은 폴링이 다시 맡는다")
    }

    func testLiveIntervalDropsToSafetyNetOnlyWhileConnected() {
        // 전역 소켓 상태(시험 호스트 앱이 실제로 붙을 수 있음)에 기대지 않고 값을 직접 넘긴다.
        let info = ProcessInfo.processInfo
        XCTAssertEqual(AssistantLiveSync.liveInterval(info: info, realtimeConnected: true, mode: .three, failures: 0), AssistantCommandPolling.idleInterval)
        XCTAssertEqual(AssistantLiveSync.liveInterval(info: info, realtimeConnected: true, mode: .one, failures: 0), AssistantCommandPolling.idleInterval)
        XCTAssertEqual(AssistantLiveSync.liveInterval(info: info, realtimeConnected: false, mode: .three, failures: 0),
                       AssistantLiveSync.interval(mode: .three, lowPower: info.isLowPowerModeEnabled, thermal: info.thermalState), "끊기면 3초로 돌아온다")
        XCTAssertEqual(AssistantLiveSync.liveInterval(info: info, realtimeConnected: false, mode: .one, failures: 0),
                       AssistantLiveSync.interval(mode: .one, lowPower: info.isLowPowerModeEnabled, thermal: info.thermalState))
    }
}

extension AssistantRealtimeTests {
    private func sampleHub(host: String = "sample.invalid", expires: Int = 4_102_444_800) throws -> BYOAHub {
        let token = String((UUID().uuidString + UUID().uuidString).replacingOccurrences(of: "-", with: "").prefix(43))
        struct Fixture: Encodable { let host: String; let expires: Int; let token: String }
        let session = try JSONDecoder().decode(BYOAHub.Session.self, from: JSONEncoder().encode(Fixture(host: host, expires: expires, token: token)))
        return try BYOAHub(connection: XCTUnwrap(AgentConnection(host: host)), session: session)
    }

    func testPlanLinkAppliesEditAndRevokesOnlyOldKeyAfterDeposit() async throws {
        let hub = try sampleHub()
        let store = defaults()
        let previous = PlanBYOALink.Status(linked: true, scope: .read, keyId: "abcd1234", expires: 2_000_000_000, tools: nil)
        PlanBYOALink.rememberLinkedKeyID(previous.keyId, defaults: store)
        Phase3RelayStub.reset { _ in 201 }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [Phase3RelayStub.self]
        let env = AssistantRegistration.Environment(
            secrets: AssistantMemorySecrets([.master: UUID().uuidString]), defaults: store,
            session: URLSession(configuration: configuration), host: "sample.invalid", clearConnections: {}, client: { .live }
        )
        var revoked: [String] = []
        let result = try await PlanBYOALink.link(
            hub: hub, scope: .write, duration: nil, pin: String(Int.random(in: 100000...999999)),
            previous: previous, now: Date(timeIntervalSince1970: 1_900_000_000), env: env,
            transport: { request in
                XCTAssertEqual(request.httpMethod, "PUT")
                let body = try XCTUnwrap(request.httpBody)
                let object = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
                XCTAssertEqual(object["scope"] as? String, "write")
                XCTAssertEqual(object["expires"] as? Int, previous.expires)
                let id = try XCTUnwrap(object["keyId"] as? String)
                let updated = PlanBYOALink.Status(linked: true, scope: .write, keyId: id, expires: previous.expires, tools: nil)
                return (200, try JSONEncoder().encode(updated))
            }, revoke: { revoked.append($0); return true }
        )
        XCTAssertEqual(Phase3RelayStub.requests.map(\.summary), ["POST /keys"])
        XCTAssertEqual(result.scope, .write)
        XCTAssertEqual(result.expires, previous.expires)
        XCTAssertNotEqual(result.keyId, previous.keyId)
        XCTAssertEqual(PlanBYOALink.rememberedLinkedKeyID(defaults: store), result.keyId)
        XCTAssertEqual(revoked, ["abcd1234"])
    }

    func testPlanLinkPermissionChangePreservesAbsoluteExpiry() throws {
        let now = Date(timeIntervalSince1970: 1_000)
        let active = PlanBYOALink.Status(linked: true, scope: .read, keyId: "abcd1234", expires: 9_000, tools: nil)
        let unlimited = PlanBYOALink.Status(linked: true, scope: .write, keyId: "abcd1234", expires: nil, tools: nil)
        XCTAssertEqual(try PlanBYOALink.expiry(duration: nil, previous: active, now: now), Date(timeIntervalSince1970: 9_000))
        XCTAssertNil(try PlanBYOALink.expiry(duration: nil, previous: unlimited, now: now))
        XCTAssertThrowsError(try PlanBYOALink.expiry(duration: nil, previous: nil, now: now))
        XCTAssertThrowsError(try PlanBYOALink.expiry(duration: nil, previous: active, now: Date(timeIntervalSince1970: 8_950)))
        XCTAssertEqual(try PlanBYOALink.expiry(duration: .week, previous: active, now: now), now.addingTimeInterval(604_800))
        XCTAssertNil(try PlanBYOALink.expiry(duration: .unlimited, previous: active, now: now))
    }

    func testPlanBYOALinkEncodesExplicitNullExpiryAndDepositsAndRollsBackOnFailure() async throws {
        let hub = try sampleHub()
        let token = String(repeating: "A", count: 43)
        let captured = Mutex<Data>(Data())
        let ok = try await PlanBYOALink.deposit(hub: hub, token: token, scope: .write, keyID: "abcd1234", expires: nil) { request in
            XCTAssertEqual(request.httpMethod, "PUT")
            XCTAssertEqual(request.url?.path, "/v1/app/plan-link")
            let auth = try XCTUnwrap(request.value(forHTTPHeaderField: "Authorization"))
            XCTAssertTrue(auth.hasPrefix("Bearer "))
            let bearer = String(auth.dropFirst("Bearer ".count))
            XCTAssertEqual(bearer.count, 43)
            XCTAssertNotEqual(bearer, token, "BYOA 세션 토큰과 Plan 위임 키는 서로 달라야 한다")
            captured.withLock { $0 = request.httpBody ?? Data() }
            return (200, Data(#"{"linked":true,"scope":"write","keyId":"abcd1234","tools":105,"expires":null}"#.utf8))
        }
        let capturedBody = captured.withLock { $0 }
        XCTAssertTrue(ok.linked)
        XCTAssertEqual(ok.scope, .write)
        XCTAssertEqual(ok.tools, 105)
        let jsonObject = try XCTUnwrap(JSONSerialization.jsonObject(with: capturedBody) as? [String: Any])
        XCTAssertTrue(jsonObject.keys.contains("expires"), "expires: null must be encoded explicitly")
        XCTAssertTrue(jsonObject["expires"] is NSNull)
        XCTAssertEqual(jsonObject["keyId"] as? String, "abcd1234")
    }

    func testPlanBYOALinkStatusAndUnlinkRevokeBothSides() async throws {
        let hub = try sampleHub()
        let state = try await PlanBYOALink.status(hub: hub) { request in
            XCTAssertEqual(request.httpMethod, "GET")
            return (200, Data(#"{"linked":true,"scope":"read","keyId":"deadbeef","expires":null}"#.utf8))
        }
        XCTAssertEqual(state.scope, .read)
        XCTAssertEqual(state.keyId, "deadbeef")

        var revoked: [String] = []
        let unlinked = try await PlanBYOALink.unlink(hub: hub, keyID: "deadbeef", defaults: defaults(), transport: { request in
            XCTAssertEqual(request.httpMethod, "DELETE")
            return (200, Data(#"{"linked":false}"#.utf8))
        }, revoke: { id in
            revoked.append(id)
            return true
        })
        XCTAssertFalse(unlinked.linked)
        XCTAssertEqual(revoked, ["deadbeef"])

        let d = defaults()
        PlanBYOALink.rememberLinkedKeyID("cafebabe", defaults: d)
        var syncedRevoked: [String] = []
        let synced = await PlanBYOALink.syncRevocationIfNeeded(hub: hub, defaults: d, transport: { _ in
            (200, Data(#"{"linked":false}"#.utf8))
        }, revoke: { id in
            syncedRevoked.append(id)
            return true
        })
        XCTAssertEqual(synced?.linked, false)
        XCTAssertEqual(syncedRevoked, ["cafebabe"])
        XCTAssertNil(PlanBYOALink.rememberedLinkedKeyID(defaults: d))

        PlanBYOALink.rememberLinkedKeyID("feedface", defaults: d)
        var authRevoked: [String] = []
        let unauthorized = await PlanBYOALink.syncRevocationIfNeeded(hub: hub, defaults: d, transport: { _ in
            (401, Data())
        }, revoke: { id in
            authRevoked.append(id)
            return true
        })
        XCTAssertNil(unauthorized)
        XCTAssertEqual(authRevoked, ["feedface"])
        XCTAssertNil(PlanBYOALink.rememberedLinkedKeyID(defaults: d))
    }

    func testStalePlanStatusDoesNotRevokeReplacement() async throws {
        let hub = try sampleHub()
        let d = defaults()
        let replace: @MainActor @Sendable () -> Void = {
            PlanBYOALink.rememberLinkedKeyID("cafebabe", defaults: d)
        }
        for code in [200, 401] {
            PlanBYOALink.rememberLinkedKeyID("deadbeef", defaults: d)
            let status = await PlanBYOALink.syncRevocationIfNeeded(hub: hub, defaults: d, transport: { _ in
                await replace()
                return (code, Data(#"{"linked":false}"#.utf8))
            }, revoke: { _ in
                XCTFail("이전 응답으로 교체한 키를 폐기하면 안 된다")
                return false
            })
            XCTAssertNil(status)
            XCTAssertEqual(PlanBYOALink.rememberedLinkedKeyID(defaults: d), "cafebabe")
        }
    }

    func testFailedPlanRevocationRetriesWithoutLosingNewLink() async throws {
        let hub = try sampleHub()
        let d = defaults()
        PlanBYOALink.rememberLinkedKeyID("deadbeef", defaults: d)
        do {
            _ = try await PlanBYOALink.unlink(hub: hub, keyID: nil, defaults: d, transport: { _ in
                (200, Data(#"{"linked":false}"#.utf8))
            }, revoke: { _ in false })
            XCTFail("Plan 폐기에 실패하면 해제가 완료되지 않는다")
        } catch PlanBYOALink.Failure.revocationFailed {}
        XCTAssertEqual(PlanBYOALink.rememberedLinkedKeyID(defaults: d), "deadbeef")
        PlanBYOALink.rememberLinkedKeyID("cafebabe", defaults: d)
        var retried: [String] = []
        for _ in 0..<2 {
            let result = await PlanBYOALink.syncRevocationIfNeeded(hub: hub, defaults: d, transport: { _ in
                (200, Data(#"{"linked":true,"keyId":"cafebabe","scope":"read"}"#.utf8))
            }, revoke: { id in retried.append(id); return true })
            XCTAssertEqual(result?.keyId, "cafebabe")
        }
        XCTAssertEqual(retried, ["deadbeef"])
        XCTAssertEqual(PlanBYOALink.rememberedLinkedKeyID(defaults: d), "cafebabe")
    }

    func testPlanLinkRejectsInconsistentSuccessResponses() async throws {
        let hub = try sampleHub()
        let d = defaults()
        let transport: PlanBYOALink.Transport = { _ in
            (200, Data(#"{"linked":true,"scope":"read","keyId":"abcd1234"}"#.utf8))
        }
        for (scope, id) in [(AssistantKeyScope.write, "abcd1234"), (.read, "deadbeef")] {
            do {
                _ = try await PlanBYOALink.deposit(hub: hub, token: UUID().uuidString, scope: scope,
                    keyID: id, expires: nil, transport: transport)
                XCTFail("위임 대상과 다른 응답")
            } catch PlanBYOALink.Failure.invalidResponse {}
        }
        do {
            _ = try await PlanBYOALink.unlink(hub: hub, keyID: "abcd1234", defaults: d, transport: transport,
                revoke: { _ in XCTFail("서버 해제 실패"); return false })
            XCTFail("연결이 남아 있다")
        } catch PlanBYOALink.Failure.invalidResponse {}
    }

    func testManagerValidatedRestoreChecksMatchingHostAndExpiry() async throws {
        let host = "sample.invalid"
        let info: [String: Any] = ["PlanBYOADeviceHost": host, "PlanBYOADeviceEnabled": true]
        let account = UUID()
        let data = try JSONEncoder().encode(PlanDeviceIdentity.Binding(account: account, host: host, keyID: UUID().uuidString))
        let now = Date(timeIntervalSince1970: 1_000)

        let expired = try await PlanDeviceIdentity.restoreValidated(info: info, now: now, read: { _ in data }) { conn, id in
            XCTAssertEqual(conn.host, host)
            XCTAssertEqual(id, account)
            return try self.sampleHub(host: host, expires: 1_000)
        }
        XCTAssertNil(expired)

        let mismatch = try await PlanDeviceIdentity.restoreValidated(info: info, now: now, read: { _ in data }) { _, _ in
            return try self.sampleHub(host: "other.invalid", expires: 1_001)
        }
        XCTAssertNil(mismatch)

        let valid = try await PlanDeviceIdentity.restoreValidated(info: info, now: now, read: { _ in data }) { _, _ in
            return try self.sampleHub(host: host, expires: 1_001)
        }
        XCTAssertNotNil(valid)
    }
}

extension AssistantRealtimeTests {
    func testManagerRestorationOnlyForActiveUnlockedEligibleApp() {
        for access in [ServerAIConnectionAccess.open, .locked, .unknown] {
            for locked in [true, false] {
                for active in [true, false] {
                    XCTAssertEqual(PlanDeviceIdentity.canRestore(access: access, locked: locked, active: active),
                                   access == .open && !locked && active)
                }
            }
        }
    }

    func testManagerRestoresOnlyExistingMatchingUnexpiredSession() throws {
        let host = "sample.invalid"
        let info: [String: Any] = ["PlanBYOADeviceHost": host, "PlanBYOADeviceEnabled": true]
        let account = UUID()
        let binding = PlanDeviceIdentity.Binding(account: account, host: host, keyID: UUID().uuidString)
        let data = try JSONEncoder().encode(binding)
        let now = Date(timeIntervalSince1970: 1000)
        let missing: (AgentConnection, UUID) -> BYOAHub? = { _, _ in XCTFail("세션 조회 금지"); return nil }
        XCTAssertNil(try PlanDeviceIdentity.restore(info: [:], read: { _ in XCTFail("저장소 조회 금지"); return nil }, load: missing))
        for value in [nil, Data(), data] {
            var other = info
            other["PlanBYOADeviceHost"] = "other.invalid"
            XCTAssertNil(try PlanDeviceIdentity.restore(info: other, read: { _ in value }, load: missing))
        }
        func recover(_ expiry: Int, _ target: String) throws -> Bool {
            try PlanDeviceIdentity.restore(info: info, now: now, read: { requested in
                XCTAssertEqual(requested, host)
                return data
            }, load: { connection, id in
                XCTAssertEqual(connection.host, host)
                XCTAssertEqual(id, account)
                let fixture: [String: Any] = ["host": target, "expires": expiry,
                                              "token": String((UUID().uuidString + UUID().uuidString).prefix(43))]
                let session = try JSONDecoder().decode(BYOAHub.Session.self, from: JSONSerialization.data(withJSONObject: fixture))
                return try BYOAHub(connection: XCTUnwrap(AgentConnection(host: target)), session: session)
            }) != nil
        }
        XCTAssertFalse(try recover(1000, host))
        XCTAssertFalse(try recover(1001, "other.invalid"))
        XCTAssertTrue(try recover(1001, host))
    }

    func testDeviceBindingRequiresProductConfigurationAndReusesOnlyMatchingHost() async throws {
        let host = "sample.invalid"
        XCTAssertNil(PlanDeviceIdentity.approvedConnection(["PlanBYOADeviceHost": host]))
        XCTAssertNil(PlanDeviceIdentity.approvedConnection(["PlanBYOADeviceEnabled": true]))
        let connection = try XCTUnwrap(PlanDeviceIdentity.approvedConnection(
            ["PlanBYOADeviceHost": host, "PlanBYOADeviceEnabled": true]))
        let store = InMemoryPlanCredentialStore()
        let first = try await PlanDeviceIdentity().binding(for: connection, store: store, allowed: { true }) {
            UUID().uuidString
        }
        let second = try await PlanDeviceIdentity().binding(for: connection, store: store, allowed: { true }) {
            XCTFail("재접속 중 새 키를 생성함")
            return ""
        }
        XCTAssertTrue(first == second)
        let other = try XCTUnwrap(AgentConnection(host: "other.invalid"))
        do {
            _ = try await PlanDeviceIdentity().binding(for: other, store: store, allowed: { true }) { "" }
            XCTFail("다른 허브의 기기 정보를 재사용함")
        } catch BYOAHub.Failure.invalidResponse {}
    }

    func testDeviceBindingLockAndOverlappingRequestsFailClosed() async throws {
        let identity = PlanDeviceIdentity()
        let connection = try XCTUnwrap(AgentConnection(host: "sample.invalid"))
        let store = InMemoryPlanCredentialStore()
        var active = true
        do {
            _ = try await identity.binding(for: connection, store: store, allowed: { active }) {
                do {
                    _ = try await identity.binding(for: connection, store: store, allowed: { true }) { UUID().uuidString }
                    XCTFail("중복 생성 허용")
                } catch BYOAHub.Failure.declined {}
                active = false
                return UUID().uuidString
            }
            XCTFail("잠금 뒤 저장 허용")
        } catch BYOAHub.Failure.declined {}
        XCTAssertNil(try store.read())
    }
}

extension AssistantRealtimeTests {
    func testPlanBYOALinkRejectsUnexpectedResponseOrHTTPStatus() async throws {
        let hub = try sampleHub()
        do {
            _ = try await PlanBYOALink.status(hub: hub) { _ in (409, Data()) }
            XCTFail("HTTP 409 must throw")
        } catch PlanBYOALink.Failure.rejected(409) {}
        do {
            _ = try await PlanBYOALink.deposit(hub: hub, token: String(repeating: "B", count: 43), scope: .read, keyID: "12345678", expires: nil) { _ in
                (200, Data(#"{"linked":false}"#.utf8))
            }
            XCTFail("linked: false must throw after PUT")
        } catch PlanBYOALink.Failure.invalidResponse {}
    }
}

extension AssistantRealtimeTests {
    func testManagerLinkCarriesOnlyPlanAndRejectsExtraFields() throws {
        let url = try XCTUnwrap(BYOAManagement.openURL(product: "plan"))
        XCTAssertEqual(BYOAManagement.product(from: url), "plan")
        XCTAssertEqual(url.path, "/plan")
        XCTAssertNil(url.query)
        XCTAssertNil(url.fragment)
        XCTAssertNil(url.user)
        XCTAssertNil(url.password)
        XCTAssertNil(BYOAManagement.openURL(product: "plan/other"))
        let extra = try XCTUnwrap(URL(string: url.absoluteString + "?extra=sample"))
        XCTAssertNil(BYOAManagement.product(from: extra))
    }
}

extension AssistantRealtimeTests {
    func testPlanSettingsSyncCoalescesAndRetainsChangesDuringSend() async {
        let queue = AssistantSettingsSyncQueue()
        var sent: [Int] = []
        queue.submit { sent.append(1) }
        let task = queue.submit {
            sent.append(2)
            queue.submit { sent.append(3) }
            queue.submit { sent.append(4) }
        }
        await task.value
        XCTAssertEqual(sent, [2, 4])
        await queue.submit { sent.append(5) }.value
        XCTAssertEqual(sent, [2, 4, 5])
    }

    func testBYOAWritePolicyAutoAppliesEditsAndRequiresApprovalForDeletesAndSensitiveActions() {
        let d = defaults()
        PlanBYOALink.rememberLinkedKeyID("byoa1234", defaults: d)
        func cmd(_ action: AssistantCommand.Action, keyID: String = "byoa1234") -> AssistantCommand {
            AssistantCommand(id: UUID().uuidString, action: action, keyID: keyID, source: "mcp")
        }

        // 일반 추가·수정은 자동 반영
        XCTAssertFalse(AssistantBYOAWritePolicy.requiresApproval(cmd(.addMemo(text: "시험", at: .now)), defaults: d))
        XCTAssertFalse(AssistantBYOAWritePolicy.requiresApproval(
            cmd(.addExpense(LedgerEntry(occurredAt: .now, amount: 4500, category: .cafe, title: "커피"))), defaults: d
        ))
        var editOnly = AssistantExpenseChange()
        editOnly.amount = 5000
        XCTAssertFalse(AssistantBYOAWritePolicy.requiresApproval(cmd(.updateExpense(entryID: UUID(), change: editOnly)), defaults: d))
        let lowerShare = AssistantOperations.parse(AssistantFields(values: [
            "format": .text("bokki-command"), "version": .number(1), "action": .text("lowerShareLevel"), "level": .text("summary"),
        ]))!
        XCTAssertFalse(AssistantBYOAWritePolicy.requiresApproval(cmd(.operation(lowerShare)), defaults: d))

        // 삭제·제거·공유 확대·되돌릴 수 없는 동작·기록 합치기는 매번 승인 필수
        XCTAssertTrue(AssistantBYOAWritePolicy.requiresApproval(cmd(.deleteMemo(memoID: "m1")), defaults: d))
        XCTAssertTrue(AssistantBYOAWritePolicy.requiresApproval(cmd(.deleteSchedule(target: .init(planID: UUID().uuidString, startTime: nil))), defaults: d))
        XCTAssertTrue(AssistantBYOAWritePolicy.requiresApproval(cmd(.mergeRecords(day: .now, recordIDs: ["a", "b"], title: nil, categoryID: nil)), defaults: d))
        var deleteExpense = AssistantExpenseChange()
        deleteExpense.delete = true
        XCTAssertTrue(AssistantBYOAWritePolicy.requiresApproval(cmd(.updateExpense(entryID: UUID(), change: deleteExpense)), defaults: d))
        XCTAssertTrue(AssistantBYOAWritePolicy.requiresApproval(cmd(.resolveReview(UUID(), add: false)), defaults: d))
        XCTAssertFalse(AssistantBYOAWritePolicy.requiresApproval(cmd(.resolveReview(UUID(), add: true)), defaults: d))
        for (name, extra) in [
            ("raiseShareLevel", ["level": AssistantJSON.text("visits")]),
            ("extendRetention", ["days": AssistantJSON.number(30)]),
            ("stopTracking", [:]),
            ("turnOffHealth", [:]),
            ("deleteTripItem", ["tripId": AssistantJSON.text("t1"), "itemId": AssistantJSON.text("i1")]),
        ] {
            var fields: [String: AssistantJSON] = ["format": .text("bokki-command"), "version": .number(1), "action": .text(name)]
            fields.merge(extra) { _, new in new }
            let op = AssistantOperations.parse(AssistantFields(values: fields))!
            XCTAssertTrue(AssistantBYOAWritePolicy.requiresApproval(cmd(.operation(op)), defaults: d), name)
        }

        // 비-BYOA 키는 이 정책의 대상이 아님
        XCTAssertFalse(AssistantBYOAWritePolicy.requiresApproval(cmd(.deleteMemo(memoID: "m1"), keyID: "other999"), defaults: d))
    }

    func testDeviceRecordQueryRunnerAnswersFullPeriodLedgerWithoutCoordinatesAndRespectsShareLevelAndLock() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Seoul")!
        let jan = calendar.date(from: DateComponents(year: 2026, month: 1, day: 10, hour: 12))!
        let feb = calendar.date(from: DateComponents(year: 2026, month: 2, day: 15, hour: 13))!
        let mar = calendar.date(from: DateComponents(year: 2026, month: 3, day: 20, hour: 19))!
        let now = calendar.date(from: DateComponents(year: 2026, month: 4, day: 1, hour: 9))!
        let sources = AssistantRecordQueryEngine.Sources(ledger: [
            LedgerEntry(occurredAt: jan, amount: 5000, category: .cafe, title: "가짜 커피", place: "가짜 거리"),
            LedgerEntry(occurredAt: feb, amount: 12000, category: .food, title: "가짜 점심", place: "가짜 역"),
            LedgerEntry(occurredAt: mar, amount: 3000, category: .cafe, title: "가짜 음료", place: "가짜 공원"),
        ])
        let request = DeviceRecordQueryRequest(
            id: "dq-0123456789abcdef",
            createdAt: "2026-04-01T00:00:00Z",
            query: .init(kind: "ledger", aggregation: "sum", from: "2026-01-01", to: "2026-03-31",
                         metric: nil, query: nil, categoryId: nil, income: false, limit: 2, offset: 0)
        )

        let summaryReply = DeviceRecordQueryRunner.answer(
            request: request, sources: sources, shareLevel: .summary, isLocked: false, now: now, calendar: calendar
        )
        XCTAssertEqual(summaryReply.status, "completed")
        XCTAssertEqual(summaryReply.result?.total, 3)
        XCTAssertEqual(summaryReply.result?.value, 20000)
        XCTAssertEqual(summaryReply.result?.byMonth, ["2026-01": 5000, "2026-02": 12000, "2026-03": 3000])
        XCTAssertEqual(summaryReply.result?.byCategory, ["cafe": 8000, "food": 12000])
        XCTAssertEqual(summaryReply.result?.items.count, 2)
        XCTAssertEqual(summaryReply.result?.nextOffset, 2)
        XCTAssertTrue(summaryReply.result?.items.allSatisfy { $0.place == nil } == true, "summary 수준에서는 장소 이름을 비워야 한다")

        let visitsReply = DeviceRecordQueryRunner.answer(
            request: request, sources: sources, shareLevel: .visits, isLocked: false, now: now, calendar: calendar
        )
        XCTAssertEqual(visitsReply.result?.items.first?.place, "가짜 공원")

        let lockedReply = DeviceRecordQueryRunner.answer(
            request: request, sources: sources, shareLevel: .visits, isLocked: true, now: now, calendar: calendar
        )
        XCTAssertEqual(lockedReply.status, "locked")
        XCTAssertNil(lockedReply.result)

        let offReply = DeviceRecordQueryRunner.answer(
            request: request, sources: sources, shareLevel: .off, isLocked: false, now: now, calendar: calendar
        )
        XCTAssertEqual(offReply.status, "failed")
        XCTAssertEqual(offReply.reason, "sharing_off")
        XCTAssertNil(offReply.result)
    }
}
