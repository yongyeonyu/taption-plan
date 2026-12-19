import BOKKIBYOA
import Synchronization
import XCTest
@testable import TaptionPlan

/// RTA1120A02: 앱의 실시간 소켓. 가짜 소켓·가짜 시계만 쓰고 네트워크는 타지 않는다.
@MainActor
final class AssistantRealtimeTests: XCTestCase {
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
    func testBYOABiometricsRequireEnrollmentAndExplicitChoice() async throws {
        let input = String(Int.random(in: 100000...999999))
        for enabled in [false, true] {
            let vault = PlanBYOALock(store: InMemoryPlanCredentialStore())
            let auth = MockPlanLocalBiometricAuthenticator()
            let before = try await vault.verifyBiometric(using: auth, reason: "시험")
            XCTAssertFalse(before)
            try await vault.enroll(input, confirmation: input, biometric: enabled)
            let granted = try await vault.verifyBiometric(using: auth, reason: "시험")
            XCTAssertEqual(granted, enabled)
            let cancelled = try await vault.verifyBiometric(using: MockPlanLocalBiometricAuthenticator(result: false), reason: "시험")
            XCTAssertFalse(cancelled)
        }
    }

    func testBYOALocalCredentialIsolationAndRetry() async throws {
        let vault = PlanBYOALock(store: InMemoryPlanCredentialStore())
        let correct = String(Int.random(in: 100000...999999))
        let wrong = String(correct.dropLast()) + (correct.last == "0" ? "1" : "0")
        do {
            try await vault.enroll(correct, confirmation: wrong, biometric: true)
            XCTFail("불일치한 입력을 저장함")
        } catch PlanSecurityError.invalidPIN {}
        let initial = try await vault.configuredBiometric()
        XCTAssertNil(initial)
        try await vault.enroll(correct, confirmation: correct, biometric: false)
        let option = try await vault.configuredBiometric()
        XCTAssertEqual(option, false)
        do {
            try await vault.enroll(wrong, confirmation: wrong, biometric: true)
            XCTFail("등록된 검증값을 덮어씀")
        } catch PlanSecurityError.invalidPIN {}
        let start = Date.now
        for _ in 0..<5 {
            let allowed = try await vault.verify(wrong, now: start)
            XCTAssertFalse(allowed)
        }
        let blocked = try await vault.verify(correct, now: start.addingTimeInterval(29))
        let valid = try await vault.verify(correct, now: start.addingTimeInterval(30))
        XCTAssertFalse(blocked)
        XCTAssertTrue(valid)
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
    private final class CancelledFaceResponse: PlanLocalBiometricAuthenticator {
        func authenticate(reason: String) async -> Bool {
            withUnsafeCurrentTask { $0?.cancel() }
            return true
        }
    }

    func testBYOACancellationPreventsEnrollmentAndLateUnlock() async throws {
        let vault = PlanBYOALock(store: InMemoryPlanCredentialStore())
        let input = String(Int.random(in: 100000...999999))
        let setup = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            try await vault.enroll(input, confirmation: input, biometric: true)
        }
        do {
            try await setup.value
            XCTFail("취소 후 PIN이 저장됨")
        } catch is CancellationError {}
        let saved = try await vault.configuredBiometric()
        XCTAssertNil(saved)
        try await vault.enroll(input, confirmation: input, biometric: true)
        let face = Task {
            try await vault.verifyBiometric(using: CancelledFaceResponse(), reason: "시험")
        }
        let allowed = try await face.value
        XCTAssertFalse(allowed)
        let verify = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await vault.verify(input)
        }
        do {
            _ = try await verify.value
            XCTFail("취소된 PIN 검증이 반환됨")
        } catch is CancellationError {}
        let next = try await vault.verify(input)
        XCTAssertTrue(next)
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
}
