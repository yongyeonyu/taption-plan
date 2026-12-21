import Foundation
import XCTest
@testable import TaptionAssistantKit
import TaptionAssistantProtocol

/// 기존 설치와의 약속(PKG1114A19). 기기 설정 키·요청 모양·서버 회신 읽기는 코드를 옮겨도 그대로여야 한다.
/// 키체인 자리는 앱 시험(`AssistantRelayTests`)이 시뮬레이터에서 본다.
final class AssistantContractTests: XCTestCase {
    private func defaults() -> UserDefaults {
        let name = "AssistantContractTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        addTeardownBlock { UserDefaults(suiteName: name)?.removePersistentDomain(forName: name) }
        return defaults
    }

    @MainActor
    func testStoredKeysAreUnchanged() {
        XCTAssertEqual(
            [AssistantRegistration.registeredKey, AssistantRegistration.searchRegisteredKey, AssistantRegistration.rotationKey,
             AssistantRegistration.rotationTag, AssistantRegistration.reconnectKey, AssistantPINStore.setKey],
            ["assistantRegisteredMasterID", "assistantRegisteredSearchID", "assistantMasterRotation", "SEC1110A02", "assistantNeedsReconnect", "assistantPINSet"]
        )
        XCTAssertEqual(
            [AssistantKeyLabels.labelsKey, AssistantKeyLabels.periodsKey, AssistantKeyLabels.serverCountKey, AssistantKeyLabels.clientsKey,
             AssistantKeyProviders.defaultsKey, AssistantShareLevel.defaultsKey, AssistantRetention.defaultsKey],
            ["assistantKeyLabels", "assistantKeyPeriods", "assistantServerKeyCount", "assistantKeyClients", "assistantKeyProviders",
             "assistantShareLevel", "assistantRetentionDays"]
        )
        XCTAssertEqual(
            [AssistantActivityUploadGate.defaultsKey, AssistantActivityFlags.sharedKey, AssistantActivityFlags.pendingClearKey,
             AssistantCommandLedger.defaultsKey],
            ["assistantActivityHashes", "assistantActivityShared", "assistantActivityPendingClear", "assistantCommandHandledIDs"]
        )
        XCTAssertEqual(
            [AITaskQueue.uploadsKey, AITaskQueue.cacheKey, AITaskQueue.ackedKey, AITaskQueue.finishedSeenKey,
             AssistantQuestionStore.key, AssistantQuestionStore.dirtyKey],
            ["aiTaskUploads", "aiTaskCache", "aiTaskAcked", "aiTaskFinishedSeen", "assistantQuestions", "assistantQuestionsDirty"]
        )
        XCTAssertEqual(AssistantQuestionNotice.identifier("q1"), "assistant-question-q1")
        XCTAssertEqual(TripRelay.rotationDeletionPaths, ["/keys", "/activity", "/command", "/plan"])
        XCTAssertEqual(AssistantKeyStore.keyID("abc"), "ba7816bf")
        XCTAssertEqual(AssistantShareLevel.allCases.map(\.rawValue), ["off", "summary", "visits"])
        XCTAssertEqual(AssistantRetention.allCases.map(\.rawValue), [1, 7, 30])
    }

    func testRelayRequestShape() throws {
        let client = AssistantClientState(level: .summary, debug: true, locked: false)
        let body = Data(#"{"a":1}"#.utf8)
        let request = try XCTUnwrap(TripRelay.relayRequest(
            "/rules", method: "POST", query: [URLQueryItem(name: "since", value: "3")], body: body, token: "KEY", host: "relay.example.com", client: client
        ))
        XCTAssertEqual(request.url?.absoluteString, "https://relay.example.com/rules?since=3")
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.httpBody, body)
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer KEY")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Content-Type"), "application/json")
        XCTAssertEqual(TripRelay.clientHeaderName, "x-bokki-client")
        XCTAssertEqual(
            TripRelay.clientHeader(model: "iPhone12,3", build: "341", level: client.level, debug: client.debug, locked: client.locked),
            "iPhone12,3;341;summary;debug"
        )
        XCTAssertEqual(TripRelay.clientHeader(model: "iPhone12,3", build: "341", level: .off, debug: false, locked: true), "iPhone12,3;341;off;locked")
        XCTAssertNil(TripRelay.relayRequest("/keys", method: "GET", token: "KEY", host: nil, client: client))
        XCTAssertEqual(TripRelay.isoText(Date(timeIntervalSince1970: 1_800_000_000)), "2027-01-15T08:00:00Z")
    }

    func testShareLevelAndRetentionReadDefaults() {
        let store = defaults()
        XCTAssertEqual(AssistantShareLevel.current(store), .summary)
        XCTAssertEqual(AssistantRetention.current(store), .week)
        store.set("visits", forKey: "assistantShareLevel")
        store.set(30, forKey: "assistantRetentionDays")
        XCTAssertEqual(AssistantShareLevel.current(store), .visits)
        XCTAssertEqual(AssistantRetention.current(store), .month)
        XCTAssertTrue(AssistantShareLevel.isDowngrade(from: .visits, to: .summary))
        XCTAssertFalse(AssistantShareLevel.isDowngrade(from: .off, to: .summary))
    }

    func testServerRefusalReading() {
        func kind(_ status: Int, _ json: String) -> AssistantServerRefusal.Kind? {
            AssistantServerRefusal.parse(status: status, data: Data(json.utf8))?.kind
        }
        XCTAssertEqual(kind(403, #"{"error":"wrong_pin","remaining":2}"#), .wrongPIN)
        XCTAssertEqual(kind(423, #"{"error":"locked","retryAfter":60}"#), .locked)
        XCTAssertEqual(kind(404, #"{"error":"not_found"}"#), .serverOutdated)
        XCTAssertEqual(kind(401, "{}"), .unauthorized)
        XCTAssertEqual(kind(422, #"{"error":"too_many_keys"}"#), .tooManyKeys)
        XCTAssertEqual(kind(429, "{}"), .rateLimited)
        XCTAssertNil(kind(500, "{}"))
        XCTAssertEqual(AssistantServerRefusal.parse(status: 403, data: Data(#"{"error":"wrong_pin","remaining":2}"#.utf8))?.remaining, 2)
    }

    func testHandledCommandIDsKeepTheLatest() {
        let store = defaults()
        AssistantCommandLedger.remember(["a", "b"], defaults: store)
        AssistantCommandLedger.remember(["a"], defaults: store)
        XCTAssertEqual(store.stringArray(forKey: "assistantCommandHandledIDs"), ["b", "a"])
        AssistantCommandLedger.forget(["b"], defaults: store)
        XCTAssertEqual(AssistantCommandLedger.handled(store), ["a"])
    }

    @MainActor
    func testAcknowledgementEvictionCannotResurrectPendingUpload() {
        let store = defaults()
        store.set(["old"], forKey: AITaskQueue.ackedKey)
        AITaskQueue.save(["old", "pending"].map { .init(id: $0, kind: .other, text: "x") }, store)
        let ids = (0..<AITaskQueue.ackedLimit).map { "done-\($0)" }
        AITaskQueue.acknowledge(ids + ids, defaults: store)
        XCTAssertEqual(AITaskQueue.unsent(store).map(\.id), ["pending"])
        XCTAssertEqual(store.stringArray(forKey: AITaskQueue.ackedKey), ids)
    }

    @MainActor
    func testTaskQueueStoresUploadsAndAcknowledges() {
        let store = defaults()
        AITaskQueue.save([AITaskQueue.Upload(id: "t1", kind: .paymentText, text: "x"), AITaskQueue.Upload(id: "t2", kind: .other, text: "y")], store)
        XCTAssertEqual(AITaskQueue.unsent(store).map(\.id), ["t1", "t2"])
        AITaskQueue.acknowledge(["t1"], defaults: store)
        XCTAssertEqual(AITaskQueue.pendingUploads(store).map(\.id), ["t2"])
        XCTAssertEqual(store.stringArray(forKey: "aiTaskAcked"), ["t1"])
        let list = AITaskQueue.decodeList(Data(#"{"tasks":[{"id":"a","kind":"payment_text","status":"done"},{"id":"b","kind":"new_kind","status":"later"},{"kind":1}]}"#.utf8))
        XCTAssertEqual(list.map(\.id), ["a", "b"])
        XCTAssertEqual(list.map(\.kind), [.paymentText, .other])
        XCTAssertEqual(list.map(\.status), [.done, .unknown])
    }

    /// 알림 조각의 한국어 문구. 번역 팩 조회는 앱 번들이 있어야 해서 앱 시험(`PackageTextLookupTests`)이 본다.
    func testNoticePartKeepsKoreanWording() {
        let counters: [AssistantOperationSpec.Counter] = [.memos, .schedules, .edits, .settings, .ledger]
        XCTAssertEqual(counters.map { $0.noticePart(2, .korean) }, ["메모 2개", "일정 2개", "기록 수정 2개", "설정 2개", "가계부 2개"])
    }

    /// 오류 몸통은 칸마다 따로 읽는다(TDB1213A02). 한 칸의 타입이 틀려도 나머지는 예전처럼 읽힌다.
    func testRelayErrorBodyReadsEachFieldOnItsOwn() {
        let mixed = TripRelayErrorBody.read(Data(#"{"error":"daily_limit","retryAfter":"soon","remaining":2}"#.utf8))
        XCTAssertEqual(mixed.error, "daily_limit")
        XCTAssertNil(mixed.retryAfter)
        XCTAssertEqual(mixed.remaining, 2)
        let fractional = TripRelayErrorBody.read(Data(#"{"retryAfter":1.5}"#.utf8))
        XCTAssertEqual(fractional.retryAfter, 1.5)
        XCTAssertNil(fractional.retryAfterWhole, "정수 칸은 예전 `as? Int`처럼 소수를 받지 않는다")
        XCTAssertNil(TripRelayErrorBody.read(Data("[1]".utf8)).error)
        XCTAssertNil(TripRelayErrorBody.read(Data()).error)
        XCTAssertNil(TripRelay.retryWait(header: nil, body: Data(#"{"error":"daily_limit","retryAfter":1}"#.utf8)))
        XCTAssertEqual(TripRelay.retryWait(header: nil, body: Data(#"{"error":"busy","retryAfter":"x"}"#.utf8)), nil, "15초 기본값은 5초 한도를 넘는다")
    }

    /// TDB1213A03: 키 목록은 칸마다 따로 읽고, 보내는 본문의 만료 없음은 `null`로 남는다.
    func testKeyListReadsEachFieldOnItsOwn() throws {
        let list = Data(#"{"keys":[{"id":"ab12cd34","scope":"read","host":7,"clientName":"가짜"},{"id":5,"scope":"read"},{"id":"cd34ef56","scope":"write","expiresAt":"x"}]}"#.utf8)
        let keys = try XCTUnwrap(TripRelay.parseKeys(list))
        XCTAssertEqual(keys.map(\.id), ["ab12cd34"])
        XCTAssertNil(keys[0].host, "타입이 틀린 칸만 비운다")
        XCTAssertEqual(keys[0].client, "가짜")
        XCTAssertNil(TripRelay.parseKeys(Data(#"{"other":[]}"#.utf8)))
        let body = String(decoding: try XCTUnwrap(TripRelay.keysBody(token: "T", scope: .read, expiresAt: nil)), as: UTF8.self)
        XCTAssertTrue(body.contains(#""expiresAt":null"#))
        XCTAssertFalse(body.contains("pin"))
    }
}
