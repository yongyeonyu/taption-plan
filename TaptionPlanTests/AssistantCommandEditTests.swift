import CryptoKit
import XCTest
import TaptionPlanCore
@testable import TaptionPlan

/// AI 비서 2단계: 기존 항목 고치기 명령·안전장치·AI용 키(AIR1110A02·SEC1110A01·CLN1110A01).
@MainActor
final class AssistantCommandEditTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Seoul")!
        return calendar
    }

    private func at(_ hour: Int, _ minute: Int = 0, day: Int = 10) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 11, day: day, hour: hour, minute: minute))!
    }

    private func defaults() -> UserDefaults {
        let name = "AssistantCommandEditTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        addTeardownBlock { UserDefaults(suiteName: name)?.removePersistentDomain(forName: name) }
        return defaults
    }

    private func batch(_ items: [[String: Any]]) throws -> AssistantCommandBatch {
        let data = try JSONSerialization.data(withJSONObject: ["commands": items])
        return try XCTUnwrap(AssistantCommandParser.parse(data, now: at(15), calendar: calendar))
    }

    private func command(_ id: String, _ action: String, _ extra: [String: Any]) -> [String: Any] {
        ["format": "bokki-command", "version": 1, "id": id, "action": action].merging(extra) { $1 }
    }

    private let recordID = UUID().uuidString
    private let planID = UUID().uuidString
    private let memoID = UUID().uuidString

    // MARK: - 읽기·검사

    func testEditCommandsParseAndRejectBadShapes() throws {
        let parsed = try batch([
            command("h1", "hideRecord", ["date": "2026-11-10", "recordId": recordID]),
            command("h2", "hideRecord", ["date": "2026-11-10", "startTime": "12:30"]),
            command("h3", "hideRecord", ["date": "2026-11-10"]),
            command("h4", "hideRecord", ["recordId": recordID]),
            command("g1", "mergeRecords", ["date": "2026-11-10", "recordIds": ["a", "b"], "title": "업무"]),
            command("g2", "mergeRecords", ["date": "2026-11-10", "recordIds": ["a"]]),
            command("g3", "mergeRecords", ["date": "2026-11-10", "recordIds": ["a", "a"]]),
            command("g4", "mergeRecords", ["date": "2026-11-10", "recordIds": (0..<21).map { "r\($0)" }]),
            command("t1", "updateRecordTime", ["date": "2026-11-10", "recordId": recordID, "start": "09:30"]),
            command("t2", "updateRecordTime", ["date": "2026-11-10", "recordId": recordID]),
            command("t3", "updateRecordTime", ["date": "2026-11-10", "recordId": recordID, "end": "25:00"]),
            command("s1", "updateSchedule", ["planId": planID, "title": "치과", "start": "2026-11-12T16:00+09:00"]),
            command("s2", "updateSchedule", ["date": "2026-11-12", "startTime": "15:00", "end": "17:00"]),
            command("s3", "updateSchedule", ["planId": planID]),
            command("s4", "updateSchedule", ["date": "2026-11-12", "title": "치과"]),
            command("d1", "deleteSchedule", ["planId": planID]),
            command("d2", "deleteSchedule", ["date": "2026-11-12", "startTime": "15:00"]),
            command("d3", "deleteSchedule", [:]),
            command("m1", "updateMemo", ["memoId": memoID, "text": "새 글"]),
            command("m2", "updateMemo", ["memoId": memoID, "text": "  "]),
            command("m3", "deleteMemo", ["memoId": memoID]),
            command("m4", "deleteMemo", [:]),
        ])
        XCTAssertEqual(parsed.commands.map(\.id), ["h1", "h2", "g1", "t1", "s1", "s2", "d1", "d2", "m1", "m3"])
        XCTAssertEqual(parsed.invalidIDs, ["h3", "h4", "g2", "g3", "g4", "t2", "t3", "s3", "s4", "d3", "m2", "m4"])
        let actions = parsed.commands.map(\.action)
        XCTAssertEqual(actions[0], .hideRecord(day: at(0), recordID: recordID, startTime: nil))
        XCTAssertEqual(actions[1], .hideRecord(day: at(0), recordID: nil, startTime: at(12, 30)))
        XCTAssertEqual(actions[2], .mergeRecords(day: at(0), recordIDs: ["a", "b"], title: "업무", categoryID: nil))
        XCTAssertEqual(actions[3], .updateRecordTime(day: at(0), recordID: recordID, start: at(9, 30), end: nil))
        XCTAssertEqual(actions[4], .updateSchedule(
            target: AssistantPlanTarget(planID: planID, startTime: nil), title: "치과",
            start: .instant(at(16, day: 12)), end: nil, note: nil
        ))
        XCTAssertEqual(actions[5], .updateSchedule(
            target: AssistantPlanTarget(planID: nil, startTime: at(15, day: 12)), title: nil,
            start: nil, end: .clock(hour: 17, minute: 0), note: nil
        ))
        XCTAssertEqual(actions[7], .deleteSchedule(target: AssistantPlanTarget(planID: nil, startTime: at(15, day: 12))))
        XCTAssertEqual(actions[8], .updateMemo(memoID: memoID, text: "새 글"))
        XCTAssertEqual(actions[9], .deleteMemo(memoID: memoID))
        XCTAssertEqual(actions.map(\.kind), [.hideRecord, .hideRecord, .mergeRecords, .updateRecordTime, .updateSchedule, .updateSchedule, .deleteSchedule, .deleteSchedule, .updateMemo, .deleteMemo])
    }

    func testRetimeCrossesMidnightOnlyWhenBothEndsAreGiven() {
        let span = AssistantMergePlan.retimed(start: at(9), end: at(18), newStart: at(23), newEnd: at(7))
        XCTAssertEqual(span, TimeSpan(start: at(23), end: at(7, day: 11)))
        XCTAssertNil(AssistantMergePlan.retimed(start: at(9), end: at(18), newStart: at(19), newEnd: nil))
        XCTAssertEqual(AssistantMergePlan.retimed(start: at(9), end: at(18), newStart: nil, newEnd: at(17)), TimeSpan(start: at(9), end: at(17)))
    }

    func testMergeNeedsBackToBackRecords() {
        let a = ActualRecord(planID: nil, title: "업무", categoryID: "work", startedAt: at(9), endedAt: at(10), source: .location)
        let b = ActualRecord(planID: nil, title: "회의", categoryID: "work", startedAt: at(10, 10), endedAt: at(11), source: .location)
        let far = ActualRecord(planID: nil, title: "점심", categoryID: "eating", startedAt: at(12), endedAt: at(13), source: .motion)
        XCTAssertEqual(AssistantMergePlan.span([b, a]), TimeSpan(start: at(9), end: at(11)))
        XCTAssertNil(AssistantMergePlan.span([a, b, far]), "a 60 minute gap is not consecutive")
    }

    // MARK: - 안전장치

    func testBatchOverTwentyExistingChangesNeedsConfirmation() throws {
        let store = defaults()
        let memoEdits = (0..<20).map { command("m\($0)", "updateMemo", ["memoId": UUID().uuidString, "text": "글"]) }
        let adds = (0..<10).map { command("a\($0)", "addMemo", ["text": "새 메모"]) }
        let twenty = try batch(memoEdits + adds)
        XCTAssertEqual(AssistantBatchPolicy.changeCount(twenty, defaults: store), 20, "new items do not count")
        XCTAssertFalse(AssistantBatchPolicy.needsConfirmation(twenty, defaults: store))
        let merge = command("g", "mergeRecords", ["date": "2026-11-10", "recordIds": ["a", "b"]])
        let over = try batch(memoEdits + [merge])
        XCTAssertEqual(AssistantBatchPolicy.changeCount(over, defaults: store), 22)
        XCTAssertTrue(AssistantBatchPolicy.needsConfirmation(over, defaults: store))
        AssistantActionToggles.set(.updateMemo, enabled: false, defaults: store)
        XCTAssertFalse(AssistantBatchPolicy.needsConfirmation(over, defaults: store), "turned-off actions are rejected, not counted")
    }

    func testActionTogglesDefaultOnAndRejectWhenOff() async throws {
        let store = defaults()
        // 사용자가 켜기 전에는 꺼져 있는 동작(복원, 공유 넓히기·보관 늘리기·건강 끄기)만 빼고 모두 켜져 있다.
        XCTAssertTrue(AssistantActionKind.allCases.allSatisfy { AssistantActionToggles.isEnabled($0, defaults: store) != (AssistantOperations.spec($0.rawValue)?.startsOff ?? false) })
        XCTAssertEqual(AssistantOperations.all.filter { $0.spec.startsOff }.map { $0.spec.name }, ["restoreFromBackup", "raiseShareLevel", "extendRetention", "turnOffHealth"])
        AssistantActionToggles.set(.deleteMemo, enabled: false, defaults: store)
        XCTAssertFalse(AssistantActionToggles.isEnabled(.deleteMemo, defaults: store))
        XCTAssertTrue(AssistantActionToggles.isEnabled(.updateMemo, defaults: store))

        let model = try await makeModel(actuals: [])
        let applied = await model.applyAssistantCommands(try batch([command("x", "deleteMemo", ["memoId": memoID])]), defaults: store)
        let outcome = try XCTUnwrap(applied)
        XCTAssertEqual(outcome.results, [.init(id: "x", applied: false, reason: "disabled")])
        XCTAssertTrue(outcome.entries.isEmpty)
    }

    /// AIP1114A05: 거절한 명령도 사유·맡긴 일 id와 함께 「AI가 한 일」에 남고, 되돌릴 수는 없다.
    func testRejectedCommandsAreLoggedWithReasonAndTaskID() async throws {
        let store = defaults()
        let journal = AssistantCommandJournal(defaults: store)
        addTeardownBlock { try? FileManager.default.removeItem(at: journal.logFile) }
        AssistantActionToggles.set(.deleteMemo, enabled: false, defaults: store)
        let parsed = try batch([
            command("off", "deleteMemo", ["memoId": memoID, "taskId": "task-1"]),
            command("gone", "updateMemo", ["memoId": memoID, "text": "글", "taskId": "task-1"]),
            command("bad", "updateMemo", ["memoId": memoID, "taskId": "task-1"]),
            command("ok", "addMemo", ["text": "새 메모", "taskId": "task-1"]),
            command("free", "addMemo", ["text": "다른 메모"]),
        ])
        XCTAssertEqual(parsed.commands.map(\.taskID), ["task-1", "task-1", "task-1", nil])
        XCTAssertEqual(parsed.invalidInfo["bad"], .init(kind: .updateMemo, keyID: nil, source: nil, taskID: "task-1"))

        let model = try await makeModel(actuals: [])
        let applied = await model.applyAssistantCommands(parsed, defaults: store, journal: journal)
        let outcome = try XCTUnwrap(applied)
        XCTAssertEqual(outcome.entries.map(\.commandID), ["ok", "free"], "only applied commands count as edits")
        let log = AssistantActionLog.load(from: journal.logFile)
        let reasons = Dictionary(uniqueKeysWithValues: log.map { ($0.commandID, $0.rejectedReason ?? "applied") })
        XCTAssertEqual(reasons["off"], "disabled")
        XCTAssertEqual(reasons["bad"], "invalid")
        XCTAssertEqual(reasons["ok"], "applied")
        XCTAssertEqual(reasons["free"], "applied")
        XCTAssertNotEqual(reasons["gone"], "applied")
        XCTAssertNotNil(reasons["gone"])

        let task = AITaskQueue.Task(id: "task-1", kind: .other, status: .done)
        let linked = AssistantTaskEdits.entries(for: task, in: log)
        XCTAssertEqual(Set(linked.map(\.commandID)), ["off", "gone", "bad", "ok"])
        XCTAssertEqual(linked.filter(\.canUndo).map(\.commandID), ["ok"])
        let rejected = try XCTUnwrap(linked.first { $0.commandID == "gone" })
        XCTAssertTrue(rejected.delta.isEmpty)
        let undone = await model.undoAssistantEntry(rejected, preferences: .test(store))
        XCTAssertFalse(undone, "a rejected command has nothing to undo")

        // 반영 도중 꺼진 명령은 거절 기록만 있으면 반영된 것으로 치지 않는다.
        journal.begin("gone")
        journal.resolveInterrupted()
        XCTAssertEqual(journal.pending.last, .init(id: "gone", applied: false, reason: "interrupted"))
    }

    // MARK: - 기록 교정과 되돌리기

    private lazy var walk = ActualRecord(planID: nil, title: "걷기", categoryID: "movement", startedAt: at(8, 30), endedAt: at(9), source: .motion, evidence: ["걸음"])
    private lazy var work = ActualRecord(planID: nil, title: "업무", categoryID: "work", startedAt: at(9), endedAt: at(18), source: .location, evidence: ["사무실"])

    private func makeModel(actuals: [ActualRecord]) async throws -> AppModel {
        let model = AppModel(repository: InMemoryPlanRepository(snapshot: .empty), cloudSyncService: nil)
        await model.bootstrap()
        model.snapshot.actuals = actuals
        return model
    }

    private func apply(_ model: AppModel, _ item: [String: Any]) async throws -> AssistantLogEntry {
        let applied = await model.applyAssistantCommands(try batch([item]), defaults: defaults())
        let outcome = try XCTUnwrap(applied)
        XCTAssertEqual(outcome.results.map(\.applied), [true], "\(outcome.results)")
        return try XCTUnwrap(outcome.entries.first)
    }

    func testHideRecordIsACorrectionAndCanBeUndone() async throws {
        let model = try await makeModel(actuals: [walk, work])
        let entry = try await apply(model, command("h", "hideRecord", ["date": "2026-11-10", "recordId": work.id.uuidString]))
        XCTAssertEqual(model.snapshot.settings.activityCorrections[work.id]?.categoryID, "unconfirmed")
        let shown = try XCTUnwrap(model.snapshot.actuals.first { $0.id == work.id }, "the automatic record is kept")
        XCTAssertEqual(shown.source, .location)
        XCTAssertEqual(shown.evidence, ["사무실"])
        XCTAssertEqual(shown.startedAt, work.startedAt)
        XCTAssertEqual(entry.delta.actuals.first?.before, work, "the original is kept for undo")
        XCTAssertFalse(model.snapshot.settings.suppressedActualIDs.contains(work.id), "not deleted")

        let undone = await model.undoAssistantEntry(entry)
        XCTAssertTrue(undone)
        XCTAssertNil(model.snapshot.settings.activityCorrections[work.id])
        XCTAssertEqual(model.snapshot.actuals.first { $0.id == work.id }, work)
    }

    func testMergeRecordsAddsOneUserBlockOverUntouchedRecords() async throws {
        let model = try await makeModel(actuals: [walk, work])
        let entry = try await apply(model, command("g", "mergeRecords", [
            "date": "2026-11-10", "recordIds": [walk.id.uuidString, work.id.uuidString], "title": "출근과 업무",
        ]))
        XCTAssertEqual(model.snapshot.actuals.first { $0.id == walk.id }, walk)
        XCTAssertEqual(model.snapshot.actuals.first { $0.id == work.id }, work)
        let block = try XCTUnwrap(model.snapshot.actuals.first { $0.source == .manual })
        XCTAssertEqual(block.title, "출근과 업무")
        XCTAssertEqual(block.categoryID, "work", "the longest record's category")
        XCTAssertEqual(block.startedAt, at(8, 30))
        XCTAssertEqual(block.endedAt, at(18))
        XCTAssertTrue(block.manuallyCorrected)

        let undone = await model.undoAssistantEntry(entry)
        XCTAssertTrue(undone)
        XCTAssertFalse(model.snapshot.actuals.contains { $0.source == .manual })
        XCTAssertEqual(Set(model.snapshot.actuals.map(\.id)), [walk.id, work.id])
    }

    func testUpdateRecordTimeWritesOnlyTheCorrectionAndCanBeUndone() async throws {
        let model = try await makeModel(actuals: [walk, work])
        let entry = try await apply(model, command("t", "updateRecordTime", ["date": "2026-11-10", "recordId": work.id.uuidString, "start": "09:30"]))
        let correction = try XCTUnwrap(model.snapshot.settings.activityCorrections[work.id])
        XCTAssertEqual(correction.startedAt, at(9, 30))
        XCTAssertEqual(correction.endedAt, at(18))
        XCTAssertEqual(correction.title, "업무")
        let shown = try XCTUnwrap(model.snapshot.actuals.first { $0.id == work.id })
        XCTAssertEqual(shown.source, .location, "provenance is kept")
        XCTAssertEqual(entry.before, "09:00–18:00 업무")
        XCTAssertEqual(entry.after, "09:30–18:00 업무")

        let undone = await model.undoAssistantEntry(entry)
        XCTAssertTrue(undone)
        XCTAssertNil(model.snapshot.settings.activityCorrections[work.id])
        XCTAssertEqual(model.snapshot.actuals.first { $0.id == work.id }, work)
    }

    func testUnknownRecordIsRejected() async throws {
        let model = try await makeModel(actuals: [work])
        let applied = await model.applyAssistantCommands(
            try batch([command("t", "updateRecordTime", ["date": "2026-11-10", "recordId": UUID().uuidString, "end": "19:00"])]),
            defaults: defaults()
        )
        let outcome = try XCTUnwrap(applied)
        XCTAssertEqual(outcome.results, [.init(id: "t", applied: false, reason: "no_record")])
    }

    // MARK: - 되돌리기 값

    func testUndoDoesNotReplaceReusedDeletedIDs() {
        let plan = PlanRecord(title: "시험", span: TimeSpan(start: at(15), end: at(16)), categoryID: "activity")
        let memo = ActionMemo(occurredAt: at(15), kind: .idea, text: "시험")
        let actual = ActualRecord(planID: nil, title: "시험", categoryID: "work", startedAt: at(15), endedAt: at(16), source: .manual)
        var before = TaptionDataSnapshot.empty
        before.plans = [plan]
        before.memos = [memo]
        before.actuals = [actual]
        let delta = AssistantEditDelta.difference(from: before, to: .empty, actualIDs: [actual.id])
        var current = TaptionDataSnapshot.empty
        current.plans = [plan]
        current.plans[0].title = "새 일정"
        XCTAssertNil(delta.undoing(in: current))
        current = .empty
        current.memos = [memo]
        current.memos[0].text = "새 메모"
        XCTAssertNil(delta.undoing(in: current))
        current = .empty
        current.actuals = [actual]
        current.actuals[0].title = "새 기록"
        XCTAssertNil(delta.undoing(in: current))
        XCTAssertNotNil(delta.undoing(in: .empty))
    }

    func testLoggedUndoRestoresDeletedPlanOnlyOnceAcrossScreens() async throws {
        let model = await bareModel(), store = defaults()
        let file = AssistantCommandJournal(defaults: store).logFile
        let plan = PlanRecord(title: "시험", span: TimeSpan(start: at(15), end: at(16)), categoryID: "activity")
        var before = model.snapshot
        before.plans.append(plan)
        let delta = AssistantEditDelta.difference(from: before, to: model.snapshot, actualIDs: [])
        let entry = AssistantLogEntry(commandID: "test", kind: .deleteSchedule, appliedAt: .now,
                                      before: "시험", after: "", delta: delta)
        AssistantActionLog.append([entry], to: file)
        let copy = try XCTUnwrap(AssistantActionLog.load(from: file).first)
        var stale = copy
        stale.after = "다른 변경"
        let mismatch = await AssistantActionLog.undo(stale, model: model, file: file, preferences: .test(store))
        XCTAssertFalse(mismatch)
        let first = Task { @MainActor in await AssistantActionLog.undo(copy, model: model, file: file, preferences: .test(store)) }
        let second = Task { @MainActor in await AssistantActionLog.undo(copy, model: model, file: file, preferences: .test(store)) }
        let results = await [first.value, second.value]
        XCTAssertEqual(results.filter { $0 }.count, 1)
        let again = await AssistantActionLog.undo(copy, model: model, file: file, preferences: .test(store))
        XCTAssertFalse(again)
        XCTAssertEqual(model.snapshot.plans.filter { $0.title == plan.title }.count, 1)
        XCTAssertNotNil(AssistantActionLog.load(from: file).first?.undoneAt)
    }

    func testUndoRestoresDeletedPlanUnderNewIDAndRefusesAfterLaterEdits() throws {
        let plan = PlanRecord(title: "치과", span: TimeSpan(start: at(15), end: at(16)), categoryID: "activity")
        let memo = ActionMemo(planID: plan.id, occurredAt: at(15), kind: .idea, text: "검진")
        var before = TaptionDataSnapshot.empty
        before.plans = [plan]
        before.memos = [memo]
        var after = before
        after.plans = []
        after.memos[0].planID = nil
        let delta = AssistantEditDelta.difference(from: before, to: after, actualIDs: [])
        let newID = UUID()
        let restored = try XCTUnwrap(delta.undoing(in: after, newID: { newID }))
        XCTAssertEqual(restored.plans.map(\.id), [newID], "a fresh id avoids the iCloud deletion mark")
        XCTAssertEqual(restored.plans.first?.title, "치과")
        XCTAssertEqual(restored.memos.first?.planID, newID)

        var edited = after
        edited.memos[0].text = "사용자가 고침"
        XCTAssertNil(delta.undoing(in: edited), "a later user edit wins")
    }

    // MARK: - 키

    func testConnectionKeyRequestsAndListParsing() throws {
        let now = at(12)
        XCTAssertEqual(TripRelay.expiry(for: .month, from: now), now.addingTimeInterval(30 * 86_400))
        XCTAssertEqual(TripRelay.expiry(for: .quarter, from: now), now.addingTimeInterval(90 * 86_400))
        XCTAssertEqual(TripRelay.expiry(for: .year, from: now), now.addingTimeInterval(365 * 86_400))
        XCTAssertNil(TripRelay.expiry(for: .never, from: now))
        let token = String(repeating: "S", count: 43)
        let body = try XCTUnwrap(TripRelay.keysBody(token: token, scope: .write, expiresAt: now))
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: [[String: String]]])
        XCTAssertEqual(object["keys"]?.first, ["token": token, "scope": "write", "expiresAt": "2026-11-10T03:00:00Z"])
        XCTAssertEqual(AssistantKeyStore.keyID(token).count, 8)
        XCTAssertTrue(AssistantKeyStore.keyID(token).allSatisfy(\.isHexDigit))

        // 만료 없음은 칸을 빼지 않고 JSON null로 보낸다.
        let never = try XCTUnwrap(TripRelay.keysBody(token: token, scope: .read, expiresAt: nil))
        let neverKey = try XCTUnwrap((JSONSerialization.jsonObject(with: never) as? [String: [[String: Any]]])?["keys"]?.first)
        XCTAssertTrue(neverKey["expiresAt"] is NSNull)
        XCTAssertTrue(String(decoding: never, as: UTF8.self).contains(#""expiresAt":null"#))

        let list = Data(#"{"keys":[{"id":"ab12cd34","scope":"read","expiresAt":"2027-11-10T03:00:00.000Z"},{"id":"cd34ef56","scope":"write","expiresAt":null,"searchCount":3,"searchedAt":"2026-11-10T03:00:00Z"},{"id":"bad","scope":"admin","expiresAt":"x"},{"id":"bad2","scope":"read","expiresAt":"x"}]}"#.utf8)
        let keys = try XCTUnwrap(TripRelay.parseKeys(list))
        XCTAssertEqual(keys.first?.searchCount, 3)
        XCTAssertNotNil(keys.first?.searchedAt)
        XCTAssertEqual(keys.last?.searchCount, 0)
        XCTAssertEqual(keys.map(\.id), ["cd34ef56", "ab12cd34"], "no-expiry first")
        XCTAssertNil(keys.first?.expiresAt)
        XCTAssertEqual(keys.last?.scope, .read)
        XCTAssertFalse(keys[0].expiresSoon(now: now))
        XCTAssertTrue(AssistantScopedKey(id: "x", scope: .read, expiresAt: now.addingTimeInterval(6 * 86_400)).expiresSoon(now: now))
        XCTAssertEqual(TripRelay.rotationDeletionPaths, ["/keys", "/activity", "/command", "/plan"])
    }

    func testConnectionLabelsStayLocalAndAreValidated() throws {
        let store = defaults()
        XCTAssertNil(AssistantKeyLabels.clean("   "))
        XCTAssertNil(AssistantKeyLabels.clean(String(repeating: "가", count: 21)))
        XCTAssertEqual(AssistantKeyLabels.clean(" 피클 "), "피클")
        AssistantKeyLabels.save("ab12cd34", label: "피클", period: .never, defaults: store)
        XCTAssertEqual(AssistantKeyLabels.label("ab12cd34", defaults: store), "피클")
        XCTAssertEqual(AssistantKeyLabels.period("ab12cd34", defaults: store), .never)
        XCTAssertEqual(AssistantKeyLabels.period("unknown", defaults: store), .quarter, "default 90 days")
        let body = try XCTUnwrap(TripRelay.keysBody(token: String(repeating: "S", count: 43), scope: .write, expiresAt: nil))
        XCTAssertFalse(String(decoding: body, as: UTF8.self).contains("피클"), "the label is never sent")
        AssistantKeyLabels.remove("ab12cd34", defaults: store)
        XCTAssertNil(AssistantKeyLabels.label("ab12cd34", defaults: store))
    }

    func testScopedSetupTextNeverCarriesTheMasterKey() {
        let master = String(repeating: "M", count: 43)
        let scoped = String(repeating: "S", count: 43)
        let zone = TimeZone(identifier: "Asia/Seoul")!
        let read = TripRelay.assistantSetupText(host: "relay.example.com", key: scoped, scope: .read, expiresAt: at(12), timeZone: zone)
        let write = TripRelay.assistantSetupText(host: "relay.example.com", key: scoped, scope: .write, expiresAt: at(12), timeZone: zone)
        for text in [read, write] {
            XCTAssertFalse(text.contains(master))
            XCTAssertTrue(text.contains("Bearer \(scoped)"))
            for part in ["https://relay.example.com/mcp", "https://relay.example.com/openapi.json", "GET /activity/summary?range=week|month", "plans (id, title, start, end)"] {
                XCTAssertTrue(text.contains(part), part)
            }
        }
        XCTAssertFalse(read.contains("POST /command"), "a read-only key gets no write instructions")
        XCTAssertFalse(read.contains("/tasks/claim"))
        XCTAssertTrue(write.contains("POST /tasks/claim") && write.contains("POST /tasks/result") && write.contains("every 10 minutes"))
        XCTAssertTrue(read.contains("read-only"))
        let forever = TripRelay.assistantSetupText(host: "relay.example.com", key: scoped, scope: .write, expiresAt: nil, timeZone: zone)
        XCTAssertTrue(forever.contains("does not expire"))
        XCTAssertFalse(forever.contains(master))
        for action in ["hideRecord", "mergeRecords", "updateRecordTime", "updateSchedule", "deleteSchedule", "updateMemo", "deleteMemo"] {
            XCTAssertTrue(write.contains(action), action)
        }
    }

    // MARK: - 하루 기록

    func testDayJSONCarriesPlansWithIDsAndHidesMergedRecords() throws {
        let plan = PlanRecord(title: "치과", span: TimeSpan(start: at(15), end: at(16)), categoryID: "activity")
        let other = PlanRecord(title: "다음 날", span: TimeSpan(start: at(15, day: 11), end: at(16, day: 11)), categoryID: "activity")
        let cover = ActualRecord(planID: nil, title: "업무", categoryID: "work", startedAt: at(8, 30), endedAt: at(18), source: .manual,
                                 modelVersion: ActivitySectionOverrideEngine.modelVersion, manuallyCorrected: true)
        let input = AssistantActivityInput(
            day: at(0), calendar: calendar, language: .korean, categories: [], steps: nil, plansScheduled: 1, plansCompleted: 0,
            actuals: [walk, work, cover], categoryTitles: [:],
            memos: [ActionMemo(occurredAt: at(12), kind: .idea, text: "점심")], stays: [], travel: [],
            registeredNames: [:], now: at(23), plans: [other, plan]
        )
        let day = try XCTUnwrap(AssistantActivityBuilder.make(input, level: .summary))
        // ACT1114A07: 분류와 상태도 함께 나간다(중요·상위 루틴은 있을 때만).
        XCTAssertEqual(day.plans, [.init(
            id: plan.id.uuidString, title: "치과", start: "2026-11-10T15:00+09:00", end: "2026-11-10T16:00+09:00", categoryId: "activity", status: "planned"
        )])
        XCTAssertEqual(day.records.map(\.id), [cover.id.uuidString], "records under a merge cover are not repeated")
        XCTAssertFalse(day.memos.first?.id.isEmpty ?? true)
    }
}

// MARK: - 동작 등록부 (ACT1114A07)

extension AssistantCommandEditTests {
    private func operation(_ action: String, _ extra: [String: Any]) throws -> AssistantCommand.Action {
        try XCTUnwrap(batch([command("op", action, extra)]).commands.first?.action, "\(action) \(extra)")
    }

    private func isInvalid(_ action: String, _ extra: [String: Any]) throws -> Bool {
        try batch([command("op", action, extra)]).invalidIDs == ["op"]
    }

    /// 기기 저장소·가계부만 바꾼 동작의 「AI가 한 일」 항목.
    private func logEntry(_ action: AssistantCommand.Action, _ result: AssistantEditResult) -> AssistantLogEntry {
        var delta = AssistantEditDelta()
        delta.appChange = result.appChange
        delta.ledgerEntryID = result.ledgerEntryID
        delta.ledgerEntry = result.ledgerEntry
        delta.ledgerBefore = result.ledgerBefore
        delta.preferences = result.preferences.isEmpty ? nil : result.preferences
        return AssistantLogEntry(commandID: UUID().uuidString, kind: action.kind, appliedAt: .now, before: result.before, after: result.after, delta: delta)
    }

    private func emptyModel() async -> AppModel {
        let model = AppModel(repository: InMemoryPlanRepository(snapshot: .empty), cloudSyncService: nil)
        await model.bootstrap()
        return model
    }

    /// 서버 등록부에서 뽑은 견본(`npm run actions`)과 앱의 동작 표가 이름·칸까지 같다.
    func testOperationTableMatchesTheServerRegistry() throws {
        #if !targetEnvironment(simulator)
        throw XCTSkip("Mac 소스의 서버 견본을 읽는 시험이라 실기기에서는 건너뜀")
        #endif
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("server/trip-relay/test/fixtures/actions.json")
        let server = try JSONDecoder().decode(AssistantActionManifest.self, from: Data(contentsOf: file)).actions
        let app = AssistantOperations.all.map { $0.spec }
        XCTAssertEqual(Set(server.map(\.action)), Set(app.map(\.name)))
        XCTAssertEqual(app.count, Set(app.map(\.name)).count, "이름이 겹치지 않는다")
        for action in server {
            XCTAssertEqual(AssistantOperations.spec(action.action).map { Set($0.fields) }, Set(action.fields), action.action)
        }
        for spec in app {
            XCTAssertFalse(spec.title(.korean).isEmpty)
            XCTAssertTrue(spec.guide.hasPrefix(spec.fields.isEmpty ? "}" : "\""), spec.name)
            XCTAssertNil(["format", "version", "id", "action", "taskId", "keyId", "source"].first(where: spec.fields.contains), spec.name)
        }
    }

    func testActionKindsKeepTheirStoredNamesAndOldLogsDecode() throws {
        XCTAssertEqual(AssistantActionKind.builtIn.count, 49)
        XCTAssertEqual(Set(AssistantActionKind.builtIn.map(\.rawValue)).count, 49)
        XCTAssertTrue(AssistantActionKind.builtIn.allSatisfy { AssistantActionKind(rawValue: $0.rawValue) == $0 })
        XCTAssertEqual(AssistantActionKind.deleteMemo.rawValue, "deleteMemo")
        XCTAssertEqual(AssistantActionToggles.key(.deleteMemo), "assistantAction.deleteMemo")
        XCTAssertEqual(AssistantActionKind(rawValue: "setFxRate"), .operation("setFxRate"))
        XCTAssertEqual(AssistantActionToggles.key(.operation("setFxRate")), "assistantAction.setFxRate")
        XCTAssertNil(AssistantActionKind(rawValue: "nope"))
        XCTAssertTrue(AssistantActionKind.allCases.contains(.operation("deleteLedgerTrip")))
        XCTAssertNil(AssistantActionKind.builtIn.first { AssistantOperations.spec($0.rawValue) != nil }, "예전 이름과 겹치지 않는다")
        XCTAssertTrue(AssistantActionTogglesView.kinds(deleting: true).contains(.operation("deleteLedgerTrip")))
        XCTAssertFalse(AssistantActionTogglesView.kinds(deleting: false).contains(.operation("deleteLedgerTrip")))
        XCTAssertTrue(AssistantActionTogglesView.kinds(deleting: false).contains(.deleteMemo))

        let json = { (kind: String) in
            Data(#"[{"id":"7E2C3F0A-7E1D-4F2A-9C77-1B9F0F0E0A11","commandID":"x","kind":"\#(kind)","appliedAt":0,"before":"","after":"","delta":{"plans":[],"memos":[],"actuals":[],"corrections":[],"addedSleepSpans":[],"removedSleepSpans":[]}}]"#.utf8)
        }
        XCTAssertEqual(try JSONDecoder().decode([AssistantLogEntry].self, from: json("addMemo")).first?.kind, .addMemo)
        XCTAssertEqual(try JSONDecoder().decode([AssistantLogEntry].self, from: json("setFxRate")).first?.kind, .operation("setFxRate"))
        let unknown = try XCTUnwrap(JSONDecoder().decode([AssistantLogEntry].self, from: json("laterAction")).first)
        XCTAssertEqual(unknown.kind.title(.korean), "laterAction", "모르는 동작이 든 로그도 읽는다")
        let again = try JSONDecoder().decode([AssistantLogEntry].self, from: JSONEncoder().encode([unknown]))
        XCTAssertEqual(again.first?.kind, .operation("laterAction"))
    }

    /// RMN1114A25: 동작을 패키지(읽기)와 앱(적용)으로 가르기 전의 모습을 고정한다.
    /// 종류의 차례(「AI가 할 수 있는 일」·올리는 `actionsOff`), 저장된 「AI가 한 일」의 종류 이름, 동작마다의 칸·수·제목·안내문이 그대로여야 한다.
    func testStoredLogKindNamesOrderAndSpecsSurviveThePackageSplit() throws {
        let names = AssistantActionKind.allCases.map(\.rawValue)
        XCTAssertEqual(names, Self.pinnedKindNames)
        XCTAssertEqual(AssistantOperations.all.map { $0.spec.name }, Array(Self.pinnedKindNames.dropFirst(49)))

        // 아는 이름과 모르는 이름이 섞인 저장 파일을 읽고 다시 써도 이름이 그대로다.
        let stored = names + ["laterAction"]
        let items = stored.enumerated().map { index, kind in
            #"{"id":"00000000-0000-0000-0000-\#(String(format: "%012d", index))","commandID":"c\#(index)","kind":"\#(kind)","appliedAt":0,"before":"","after":"","delta":{"plans":[],"memos":[],"actuals":[],"corrections":[],"addedSleepSpans":[],"removedSleepSpans":[]}}"#
        }
        let entries = try JSONDecoder().decode([AssistantLogEntry].self, from: Data("[\(items.joined(separator: ","))]".utf8))
        XCTAssertEqual(entries.map(\.kind.rawValue), stored)
        XCTAssertEqual(entries.dropLast().map(\.kind), AssistantActionKind.allCases)
        let written = try JSONEncoder().encode(entries)
        let objects = try XCTUnwrap(JSONSerialization.jsonObject(with: written) as? [[String: Any]])
        XCTAssertEqual(objects.map { $0["kind"] as? String }, stored)
        XCTAssertEqual(try JSONDecoder().decode([AssistantLogEntry].self, from: written), entries)

        // 스위치 키와 처음부터 꺼져 있는 동작.
        XCTAssertEqual(names.map { AssistantActionToggles.key(.init(rawValue: $0)!) }, names.map { "assistantAction.\($0)" })
        let store = defaults()
        XCTAssertEqual(
            AssistantActionKind.allCases.filter { !AssistantActionToggles.isEnabled($0, defaults: store) }.map(\.rawValue),
            ["restoreFromBackup", "raiseShareLevel", "extendRetention", "turnOffHealth"]
        )

        // 동작마다의 지문: 칸·세는 곳·지우기·기본 꺼짐·바꾸는 수·제목·안내문.
        var prints: [String: String] = [:]
        for spec in AssistantOperations.all.map({ $0.spec }) {
            let text = [
                spec.fields.joined(separator: ","), "\(spec.counter)", "\(spec.deletes)", "\(spec.startsOff)", "\(spec.changes)",
                spec.title(.korean), spec.guide,
            ].joined(separator: "|")
            prints[spec.name] = SHA256.hash(data: Data(text.utf8)).prefix(4).map { String(format: "%02x", $0) }.joined()
        }
        if prints != Self.pinnedSpecPrints {
            print("PINNED_SPEC_PRINTS " + prints.sorted { $0.key < $1.key }.map { "\"\($0.key)\": \"\($0.value)\"" }.joined(separator: ", "))
        }
        XCTAssertEqual(prints, Self.pinnedSpecPrints)
        let guide = AssistantOperations.guide(command: "X")
        let guidePrint = SHA256.hash(data: Data(guide.utf8)).prefix(8).map { String(format: "%02x", $0) }.joined()
        if guidePrint != Self.pinnedGuidePrint { print("PINNED_GUIDE_PRINT \(guidePrint)") }
        XCTAssertEqual(guidePrint, Self.pinnedGuidePrint)
    }

    /// RMN1114A25: 패키지의 읽기 형마다 앱에 적용(`apply`)이 달려 있고, 패키지가 이름으로 적어 둔 목록이 앱 화면의 형과 같다.
    /// 알림 종류·장식 자리·여행 일정 종류·하루 카드 항목을 앱에서 더하면 패키지의 목록도 함께 고쳐야 한다.
    func testEveryPackageOperationHasAnApplyAndNamedListsMatchTheApp() {
        for type in AssistantOperations.all { XCTAssertTrue(type is any AssistantOperation.Type, type.spec.name) }
        XCTAssertEqual(AssistantOperations.alertKinds, MapHomeAlarmKind.allCases.map(\.rawValue))
        XCTAssertEqual(AssistantOperations.accessoryKinds, MapHomeAccessoryKind.allCases.map(\.rawValue))
        XCTAssertEqual(AssistantOperations.tripItemKinds, TripImportItem.Kind.allCases.map(\.rawValue))
        XCTAssertEqual(AssistantOperations.dayCardItems, MapHomeCardMetricOption.all.map(\.id))
        XCTAssertEqual(AssistantOperations.dayCardItemLimit, MapHomeCardMetricSelection.maximum)
        XCTAssertEqual(Set(AssistantOperations.PlanQuickAction.actionNames), Set(AssistantOperations.PlanQuickAction.actions.keys))
        XCTAssertEqual(TravelPhotoLink.hosts, AssistantOperations.photoHosts)
        XCTAssertEqual(PaymentAlertSources.name("  은행 앱 "), "은행 앱")
        XCTAssertNil(PaymentAlertSources.name(String(repeating: "a", count: 41)))
    }

    private static let pinnedKindNames = [
        "addMemo", "addSchedule", "updateActivity", "hideRecord", "mergeRecords", "updateRecordTime", "updateSchedule", "deleteSchedule", "updateMemo", "deleteMemo",
        "addGoal", "updateGoal", "deleteGoal", "addTripStop", "updateTripStop", "deleteTripStop", "setTripItemStatus",
        "updateSleep", "setLanguage", "setMapStyle", "setDisplayOption", "setBubble", "addExpense", "updateExpense", "classifyUnconfirmed", "setTravelMode",
        "addPaymentRule", "setBudget", "addOwnAccount", "removeOwnAccount", "deletePaymentRule", "resolveReview", "deleteInboxItem", "openScreen", "askUser",
        "addPlace", "updatePlace", "deletePlace", "addCategory", "updateCategory", "addTrip", "updateTrip", "deleteTrip", "setSetting", "requestApproval",
        "resolvePlaceSuggestion", "setCarAudio", "setCalendarTitleDetail", "setTripBudget",
        // 등록부 동작: 가계부 · 일정 · 기록 · 사진 · 분류·장소·설정 · 시스템 · 바로 실행.
        "classifyInboxItem", "setFxRate", "addExchange", "setPaymentSource", "setSkipWords", "addLedgerTrip", "updateLedgerTrip", "deleteLedgerTrip",
        "planQuickAction", "addTripItem", "updateTripItem", "deleteTripItem", "confirmTripItem",
        "deleteManualRecord", "linkRecordToPlan", "resolveBoarding", "splitRecord", "setStayPlace",
        "setTripItemPhoto",
        "moveCategory", "deleteCategory", "setPlaceFloor", "addMyStop", "updateMyStop", "deleteMyStop",
        "setDayCardItems", "setDayCardTime", "setAlert", "setCatOutfit", "setPlaceKind", "setMapActivityColor",
        "refreshNow", "stopTracking", "disconnectCalendar", "restoreFromBackup",
        "lowerShareLevel", "raiseShareLevel", "shortenRetention", "extendRetention", "turnOffHealth", "openBackup",
    ]

    /// 가르기 전(커밋 0ad7ffed 위의 값 타입 이동까지) 코드에서 뽑은 값. 사진 동작은 `tripId` 칸을 더해 다시 뽑았다(REL1128A01), TAR1215A01에서 `addExchange` 및 `addTripItem`/`updateTripItem` 세부 칸 추가, TAR1215A02에서 `confirmTripItem` 추가.
    private static let pinnedSpecPrints: [String: String] = [
        "addExchange": "bdc5939d", "addLedgerTrip": "097e9465", "addMyStop": "5ec85368", "addTripItem": "2ff72b5e", "classifyInboxItem": "ec44fee2", "confirmTripItem": "ab15bf89", "deleteCategory": "a2ef8504",
        "deleteLedgerTrip": "bd70f0ea", "deleteManualRecord": "9db67c89", "deleteMyStop": "414e7552", "deleteTripItem": "69a1100f",
        "disconnectCalendar": "ca014f72", "extendRetention": "1367f581", "linkRecordToPlan": "4896d45c", "lowerShareLevel": "ae53b08d",
        "moveCategory": "03a27304", "openBackup": "7a21b93e", "planQuickAction": "86651dcb", "raiseShareLevel": "b322a8ae", "refreshNow": "c1486930",
        "resolveBoarding": "28b69ea1", "restoreFromBackup": "a2d36827", "setAlert": "46db554f", "setCatOutfit": "98846dc1", "setDayCardItems": "2a2460bc",
        "setDayCardTime": "96fc6da0", "setFxRate": "92700db4", "setMapActivityColor": "3a2b8c53", "setPaymentSource": "6a4531c1",
        "setPlaceFloor": "656197df", "setPlaceKind": "76063f6d", "setSkipWords": "f63c20f3", "setStayPlace": "3d9264ff", "setTripItemPhoto": "4baf7650",
        "shortenRetention": "4aa60173", "splitRecord": "e0e0d022", "stopTracking": "a60657b3", "turnOffHealth": "f3b53880", "updateLedgerTrip": "d36d1e6a",
        "updateMyStop": "21d82c5f", "updateTripItem": "264c92f5",
    ]
    private static let pinnedGuidePrint = "0e61609f4d1cb162"

    func testOperationsParseWithTheServerRulesAndCarryTheirKind() throws {
        let id = UUID().uuidString
        let parsed = try batch([
            command("f1", "setFxRate", ["currency": "USD", "krwPerUnit": 1_400, "keyId": "k1", "source": "mcp", "taskId": "t1", "extra": true]),
            command("f2", "setFxRate", ["currency": "KRW", "krwPerUnit": 1]),
            command("f3", "setFxRate", ["currency": "USD", "krwPerUnit": "1400"]),
            ["format": "bokki-command", "version": 2, "id": "f4", "action": "setFxRate", "currency": "USD", "krwPerUnit": 1_400],
        ])
        XCTAssertEqual(parsed.commands.map(\.id), ["f1"])
        XCTAssertEqual(parsed.invalidIDs, ["f2", "f3", "f4"])
        XCTAssertEqual(parsed.invalidInfo["f2"]?.kind, .operation("setFxRate"))
        let command = try XCTUnwrap(parsed.commands.first)
        XCTAssertEqual([command.keyID, command.source, command.taskID], ["k1", "mcp", "t1"])
        XCTAssertEqual(command.action.kind, .operation("setFxRate"))
        XCTAssertEqual(command.action, try operation("setFxRate", ["currency": "USD", "krwPerUnit": 1_400]), "모르는 칸은 버린다")
        XCTAssertEqual(command.action.existingChangeCount, 1)
        XCTAssertEqual(try operation("addLedgerTrip", ["name": "제주", "start": "2026-12-01"]).existingChangeCount, 0)

        XCTAssertNoThrow(try operation("classifyInboxItem", ["inboxId": id, "choice": "internal"]))
        XCTAssertTrue(try isInvalid("classifyInboxItem", ["inboxId": id, "choice": "maybe"]))
        XCTAssertTrue(try isInvalid("classifyInboxItem", ["inboxId": "x", "choice": "expense"]))
        XCTAssertNoThrow(try operation("setPaymentSource", ["name": "문자", "income": false]))
        XCTAssertNoThrow(try operation("setPaymentSource", ["name": "은행 앱", "remove": true]))
        XCTAssertTrue(try isInvalid("setPaymentSource", ["name": "은행 앱"]))
        XCTAssertTrue(try isInvalid("setPaymentSource", ["name": "은행 앱", "remove": true, "expense": true]))
        XCTAssertTrue(try isInvalid("setPaymentSource", ["name": "은행 앱", "expense": "yes"]))
        XCTAssertNoThrow(try operation("setSkipWords", ["add": ["광고"], "remove": ["자동이체"]]))
        XCTAssertTrue(try isInvalid("setSkipWords", [:]))
        XCTAssertTrue(try isInvalid("setSkipWords", ["add": ["a", "a"]]))
        XCTAssertTrue(try isInvalid("setSkipWords", ["add": [String(repeating: "x", count: 21)]]))
        XCTAssertTrue(try isInvalid("addLedgerTrip", ["name": "제주", "start": "2026-12-03", "end": "2026-12-01"]))
        XCTAssertTrue(try isInvalid("addLedgerTrip", ["name": "제주", "start": "2026-12-01", "members": ["@me"]]))
        XCTAssertNoThrow(try operation("updateLedgerTrip", ["tripId": "ledger-1", "members": [String]()]))
        XCTAssertNoThrow(try operation("updateLedgerTrip", ["tripId": "ledger-1", "autoSettlement": true]))
        XCTAssertTrue(try isInvalid("updateLedgerTrip", ["tripId": "ledger-1"]))
        XCTAssertTrue(try isInvalid("updateLedgerTrip", ["tripId": "ledger-1", "autoSettlement": true, "settlementKRW": 0]))
        XCTAssertTrue(try isInvalid("updateLedgerTrip", ["tripId": "ledger-1", "autoSettlement": false]))
        XCTAssertTrue(try isInvalid("deleteLedgerTrip", [:]))
    }

    func testOperationTogglesCountsLogAndSetupText() async throws {
        let store = defaults()
        let model = await emptyModel()
        let commands = try batch([
            command("r1", "setFxRate", ["currency": "USD", "krwPerUnit": 1_400]),
            command("w1", "setSkipWords", ["add": ["광고"]]),
        ])
        AssistantActionToggles.set(.operation("setSkipWords"), enabled: false, defaults: store)
        let applied = await model.applyAssistantCommands(commands, defaults: store)
        let outcome = try XCTUnwrap(applied)
        XCTAssertEqual(outcome.results.map(\.applied), [true, false])
        XCTAssertEqual(outcome.results.last?.reason, "disabled")
        XCTAssertEqual([outcome.ledger, outcome.settings], [1, 0])
        XCTAssertEqual(outcome.entries.map(\.kind), [.operation("setFxRate")])
        XCTAssertEqual((store.dictionary(forKey: LedgerBook.manualRatesKey) as? [String: Double])?["USD"], 1_400)
        XCTAssertTrue(PaymentAlertSources.skipWords(store).isEmpty)
        XCTAssertEqual(AssistantBatchPolicy.changeCount(commands, defaults: store), 1, "꺼 둔 동작은 세지 않는다")

        let entry = try XCTUnwrap(outcome.entries.first)
        let undone = await model.undoAssistantEntry(entry, preferences: .test(store))
        XCTAssertTrue(undone)
        XCTAssertNil(store.object(forKey: LedgerBook.manualRatesKey))

        let text = TripRelay.assistantSetupText(host: "relay.example", key: "key")
        for spec in AssistantOperations.all.map { $0.spec } {
            XCTAssertTrue(text.contains("\"action\":\"\(spec.name)\"" + (spec.fields.first.map { ",\"\($0)\"" } ?? "}")), spec.name)
        }
        XCTAssertFalse(TripRelay.assistantSetupText(host: "relay.example", key: "key", scope: .read).contains("setFxRate"))
    }

    // MARK: 1묶음 — 가계부

    func testFxRatePaymentSourcesAndSkipWordsApplyAndUndo() async throws {
        let store = defaults()
        let model = await emptyModel()
        let preferences = AssistantPreferenceStore.test(store)
        func run(_ action: String, _ extra: [String: Any]) async throws -> (AssistantCommand.Action, AssistantEditResult) {
            let action = try operation(action, extra)
            return (action, await model.applyAssistantAction(action, preferences: preferences))
        }
        func undo(_ pair: (AssistantCommand.Action, AssistantEditResult)) async -> Bool {
            model.userFacingError = nil
            return await model.undoAssistantEntry(logEntry(pair.0, pair.1), preferences: preferences)
        }
        func rates() -> [String: Double] { (store.dictionary(forKey: LedgerBook.manualRatesKey) as? [String: Double]) ?? [:] }

        let first = try await run("setFxRate", ["currency": "USD", "krwPerUnit": 1_400])
        XCTAssertNil(first.1.reason)
        XCTAssertEqual(rates(), ["USD": 1_400])
        let same = try await run("setFxRate", ["currency": "USD", "krwPerUnit": 1_400])
        XCTAssertEqual(same.1.reason, "no_change")
        let second = try await run("setFxRate", ["currency": "USD", "krwPerUnit": 1_450])
        XCTAssertTrue(second.1.before.contains("USD"))
        let stale = await undo(first)
        XCTAssertFalse(stale, "그 뒤 값이 바뀌었으면 되돌리지 않는다")
        let back = await undo(second)
        XCTAssertTrue(back)
        XCTAssertEqual(rates(), ["USD": 1_400])

        let texts = try await run("setPaymentSource", ["name": PaymentAlertSources.smsName, "income": false])
        XCTAssertNil(texts.1.reason)
        XCTAssertEqual(PaymentAlertSources.all(store).map { [$0.expense, $0.income] }, [[true, false]])
        XCTAssertFalse(PaymentAlertSources.allows(PaymentAlertSources.smsName, income: true, defaults: store))
        let fixed = try await run("setPaymentSource", ["name": PaymentAlertSources.smsName, "remove": true])
        XCTAssertEqual(fixed.1.reason, "not_editable")
        let missing = try await run("setPaymentSource", ["name": "은행 앱", "remove": true])
        XCTAssertEqual(missing.1.reason, "no_source")
        let app = try await run("setPaymentSource", ["name": "은행 앱", "expense": false])
        XCTAssertEqual(PaymentAlertSources.all(store).map(\.name), [PaymentAlertSources.smsName, "은행 앱"])
        let again = try await run("setPaymentSource", ["name": "은행 앱", "expense": false])
        XCTAssertEqual(again.1.reason, "no_change")
        let removed = try await run("setPaymentSource", ["name": "은행 앱", "remove": true])
        XCTAssertNil(removed.1.reason)
        XCTAssertEqual(PaymentAlertSources.all(store).map(\.name), [PaymentAlertSources.smsName])
        let restored = await undo(removed)
        XCTAssertTrue(restored)
        XCTAssertEqual(PaymentAlertSources.all(store).last.map { [$0.expense, $0.income] }, [false, true])
        let appUndone = await undo(app)
        XCTAssertTrue(appUndone)
        let textsUndone = await undo(texts)
        XCTAssertTrue(textsUndone)
        XCTAssertNil(store.object(forKey: PaymentAlertSources.key))

        let words = try await run("setSkipWords", ["add": ["광고", "자동이체"]])
        XCTAssertEqual(PaymentAlertSources.skipWords(store), ["광고", "자동이체"])
        let swapped = try await run("setSkipWords", ["add": ["충전"], "remove": ["광고"]])
        XCTAssertEqual(PaymentAlertSources.skipWords(store), ["자동이체", "충전"])
        XCTAssertEqual(swapped.1.before, "광고, 자동이체")
        let nothing = try await run("setSkipWords", ["remove": ["없는 낱말"]])
        XCTAssertEqual(nothing.1.reason, "no_change")
        let swappedUndone = await undo(swapped)
        XCTAssertTrue(swappedUndone)
        let wordsUndone = await undo(words)
        XCTAssertTrue(wordsUndone)
        XCTAssertTrue(PaymentAlertSources.skipWords(store).isEmpty)

        // 앱 상태에 스위치·낱말·환율이 실린다. 좌표나 번호는 없다.
        _ = try await run("setFxRate", ["currency": "JPY", "krwPerUnit": 9.5])
        _ = try await run("setSkipWords", ["add": ["광고"]])
        _ = try await run("setPaymentSource", ["name": "은행 앱", "income": false])
        let input = await AssistantAppStateSync.input(model: model, preferences: preferences, now: at(15), calendar: calendar)
        let state = AssistantAppStateSync.make(input)
        XCTAssertEqual(state.settings.paymentSources, [.init(name: "은행 앱", expense: true, income: false)])
        XCTAssertEqual(state.settings.skipWords, ["광고"])
        XCTAssertEqual(state.settings.fxRates, ["USD": 1_400, "JPY": 9.5])
    }

    /// REV1117A02(대표 결정): AI는 번호를 가린 메모를 본다. 가린 번호를 그대로 돌려보내도 원문 번호는 남는다.
    func testAnAIMemoEditKeepsTheNumbersItOnlySawMasked() async throws {
        let model = await emptyModel()
        let preferences = AssistantPreferenceStore.test(defaults())
        let original = "택배 기사 010-1234-5678 문 앞"
        let memoID = try XCTUnwrap(model.addMemo(text: original, kind: .idea, categoryID: MemoTimelineEngine.categoryID, on: .now))
        let seen = AITaskQueue.mask(original)
        XCTAssertNotEqual(seen, original)
        let action = try operation("updateMemo", ["memoId": memoID.uuidString, "text": seen.replacingOccurrences(of: "문 앞", with: "문 앞에 두기")])
        let result = await model.applyAssistantAction(action, preferences: preferences)
        XCTAssertNil(result.reason)
        XCTAssertEqual(model.snapshot.memos.first { $0.id == memoID }?.text, "택배 기사 010-1234-5678 문 앞에 두기")
    }

    func testExpenseUndoHonorsLaterDeletionAndReusedID() async throws {
        let model = await emptyModel()
        let preferences = AssistantPreferenceStore.test(defaults())
        let book = preferences.ledger
        let add = try operation("addExpense", ["amount": 4500, "title": "시험", "date": "2026-11-02", "time": "10:00"])
        let result = await model.applyAssistantAction(add, preferences: preferences)
        let original = try XCTUnwrap(result.ledgerEntry)
        let edit = try operation("updateExpense", ["entryId": original.id.uuidString, "note": "변경"])
        let edited = await model.applyAssistantAction(edit, preferences: preferences)
        XCTAssertNil(edited.reason)
        await book.delete(original.id)
        let restored = await model.undoAssistantEntry(logEntry(edit, edited), preferences: preferences)
        XCTAssertFalse(restored)
        XCTAssertFalse(book.entries.contains { $0.id == original.id })

        _ = await book.save(original)
        let remove = try operation("updateExpense", ["entryId": original.id.uuidString, "delete": true])
        let removed = await model.applyAssistantAction(remove, preferences: preferences)
        XCTAssertNil(removed.reason)
        var replacement = original
        replacement.title = "다른 지출"
        let saved = await book.save(replacement)
        XCTAssertEqual(saved.id, original.id)
        let overwritten = await model.undoAssistantEntry(logEntry(remove, removed), preferences: preferences)
        XCTAssertFalse(overwritten)
        XCTAssertEqual(book.entries.first { $0.id == saved.id }, saved)
    }

    /// REV1117A02: 끝난 여행의 지출을 AI가 지우면 자동 정산 짝 기록도 다시 맞춘다.
    func testDeletingAnExpenseOfAnEndedTripResettlesIt() async throws {
        let model = await emptyModel()
        let preferences = AssistantPreferenceStore.test(defaults())
        let book = preferences.ledger
        func run(_ action: String, _ extra: [String: Any]) async throws -> (AssistantCommand.Action, AssistantEditResult) {
            let action = try operation(action, extra)
            return (action, await model.applyAssistantAction(action, preferences: preferences))
        }
        _ = try await run("addLedgerTrip", ["name": "제주", "start": "2026-01-01", "end": "2026-01-03"])
        let trip = try XCTUnwrap(book.trips.first)
        _ = try await run("addExpense", ["amount": 12_000, "title": "저녁", "tripId": trip.id, "date": "2026-01-02", "time": "19:00"])
        let entry = try XCTUnwrap(book.entries.first { $0.title == "저녁" })
        let settlement = { book.entries.filter { $0.transfer == LedgerTransfer(kind: .settlement, tripID: trip.id) } }
        XCTAssertFalse(settlement().isEmpty, "끝난 여행은 모자란 만큼 추가 경비 짝 기록이 생긴다")

        let removed = try await run("updateExpense", ["entryId": entry.id.uuidString, "delete": true])
        XCTAssertNil(removed.1.reason)
        XCTAssertTrue(settlement().isEmpty, "쓴 돈이 없어졌으니 정산 짝 기록도 없어야 한다")
        let undone = await model.undoAssistantEntry(logEntry(removed.0, removed.1), preferences: preferences)
        XCTAssertTrue(undone)
        XCTAssertFalse(settlement().isEmpty)
    }

    func testLedgerTripsAreCreatedEditedDeletedAndUndone() async throws {
        let store = defaults()
        let model = await emptyModel()
        let preferences = AssistantPreferenceStore.test(store)
        let book = preferences.ledger
        func run(_ action: String, _ extra: [String: Any]) async throws -> (AssistantCommand.Action, AssistantEditResult) {
            let action = try operation(action, extra)
            return (action, await model.applyAssistantAction(action, preferences: preferences))
        }
        func undo(_ pair: (AssistantCommand.Action, AssistantEditResult)) async -> Bool {
            model.userFacingError = nil
            return await model.undoAssistantEntry(logEntry(pair.0, pair.1), preferences: preferences)
        }

        let created = try await run("addLedgerTrip", ["name": "제주", "start": "2026-11-01", "end": "2026-11-03", "members": ["민아"]])
        XCTAssertNil(created.1.reason)
        let trip = try XCTUnwrap(book.trips.first)
        XCTAssertEqual([trip.name, trip.members.joined()], ["제주", "민아"])
        XCTAssertEqual(trip.start, calendar.date(from: DateComponents(year: 2026, month: 11, day: 1)))
        XCTAssertTrue(trip.id.hasPrefix("ledger-"))

        let unknown = try await run("updateLedgerTrip", ["tripId": "nope", "name": "부산"])
        XCTAssertEqual(unknown.1.reason, "no_trip")
        let edited = try await run("updateLedgerTrip", ["tripId": trip.id, "name": "부산", "members": ["민아", "준"], "settlementKRW": -30_000, "settlementDate": "2026-11-05"])
        XCTAssertNil(edited.1.reason)
        let saved = try XCTUnwrap(book.trip(trip.id))
        XCTAssertEqual([saved.name, saved.members.joined(separator: ",")], ["부산", "민아,준"])
        XCTAssertEqual(saved.settlementKRW, -30_000)
        XCTAssertNotNil(saved.settlementDate)
        let same = try await run("updateLedgerTrip", ["tripId": trip.id, "name": "부산"])
        XCTAssertEqual(same.1.reason, "no_change")
        let reversed = try await run("updateLedgerTrip", ["tripId": trip.id, "end": "2026-10-01"])
        XCTAssertEqual(reversed.1.reason, "end_before_start")
        let automatic = try await run("updateLedgerTrip", ["tripId": trip.id, "autoSettlement": true])
        XCTAssertNil(automatic.1.reason)
        XCTAssertNil(book.trip(trip.id)?.settlementKRW)
        XCTAssertNil(book.trip(trip.id)?.settlementDate)
        let stale = await undo(edited)
        XCTAssertFalse(stale, "그 뒤 장부가 바뀌었으면 되돌리지 않는다")
        let fixedAgain = await undo(automatic)
        XCTAssertTrue(fixedAgain)
        XCTAssertEqual(book.trip(trip.id)?.settlementKRW, -30_000)

        // 여행 지출: 장부가 있어야 하고, 몫은 동행에게만 나눈다.
        let noTrip = try await run("addExpense", ["amount": 12_000, "title": "저녁", "tripId": "nope"])
        XCTAssertEqual(noTrip.1.reason, "no_trip")
        let stranger = try await run("addExpense", ["amount": 12_000, "title": "저녁", "tripId": trip.id, "shareNames": ["모르는 사람"]])
        XCTAssertEqual(stranger.1.reason, "no_member")
        let dinner = try await run("addExpense", ["amount": 12_000, "title": "저녁", "tripId": trip.id, "shareNames": ["@me", "준"], "note": "둘이서", "date": "2026-11-02", "time": "19:00"])
        XCTAssertNil(dinner.1.reason)
        let entry = try XCTUnwrap(book.entries.first { $0.title == "저녁" })
        XCTAssertEqual([entry.tripID, entry.note, entry.shareNames?.joined(separator: ",")], [trip.id, "둘이서", "@me,준"])
        XCTAssertEqual(LedgerTripMath.sheet(saved, entries: book.entries).myCost, 6_000)

        let local = Calendar.autoupdatingCurrent
        let moved = try await run("updateExpense", ["entryId": entry.id.uuidString, "date": "2026-11-03", "time": "08:15", "note": "아침으로 고침", "shareNames": [String]()])
        XCTAssertNil(moved.1.reason)
        let changed = try XCTUnwrap(book.entries.first { $0.id == entry.id })
        XCTAssertEqual(local.dateComponents([.year, .month, .day, .hour, .minute], from: changed.occurredAt), DateComponents(year: 2026, month: 11, day: 3, hour: 8, minute: 15))
        XCTAssertEqual(changed.note, "아침으로 고침")
        XCTAssertNil(changed.shareNames, "빈 목록은 다 같이")
        let timeOnly = try await run("updateExpense", ["entryId": entry.id.uuidString, "time": "21:40"])
        XCTAssertNil(timeOnly.1.reason)
        let later = try XCTUnwrap(book.entries.first { $0.id == entry.id })
        XCTAssertEqual(local.dateComponents([.day, .hour, .minute], from: later.occurredAt), DateComponents(day: 3, hour: 21, minute: 40))
        let daily = try await run("updateExpense", ["entryId": entry.id.uuidString, "tripId": "none"])
        XCTAssertNil(daily.1.reason)
        XCTAssertNil(book.entries.first { $0.id == entry.id }?.tripID)
        let dailyUndone = await undo(daily)
        XCTAssertTrue(dailyUndone)
        XCTAssertEqual(book.entries.first { $0.id == entry.id }?.tripID, trip.id)
        XCTAssertTrue(try isInvalid("updateExpense", ["entryId": entry.id.uuidString, "time": "25:00"]))
        XCTAssertFalse(try isInvalid("addExpense", ["amount": 1, "title": "x", "shareNames": [String]()]), "AIF1118A01: [] says everyone")

        // AIF1118A01(대표 결정 2026-11-18): AI가 몫을 말했으면 나누고, 말하지 않았으면 나만.
        let taxi = try await run("addExpense", ["amount": 30_000, "title": "택시", "tripId": trip.id, "shareNames": ["@me", "준", "민아"]])
        XCTAssertNil(taxi.1.reason)
        let taxiEntry = try XCTUnwrap(book.entries.first { $0.title == "택시" })
        XCTAssertEqual(taxiEntry.shareChosen, true)
        XCTAssertEqual(taxiEntry.effectiveShareNames, ["@me", "준", "민아"])
        let snack = try await run("addExpense", ["amount": 4_000, "title": "편의점", "tripId": trip.id])
        XCTAssertNil(snack.1.reason)
        let snackEntry = try XCTUnwrap(book.entries.first { $0.title == "편의점" })
        XCTAssertNil(snackEntry.shareChosen)
        XCTAssertEqual(snackEntry.effectiveShareNames, [LedgerTrip.me], "no shares said: only me")
        let everyone = try await run("addExpense", ["amount": 9_000, "title": "숙소 간식", "tripId": trip.id, "shareNames": [String]()])
        XCTAssertNil(everyone.1.reason)
        let everyoneEntry = try XCTUnwrap(book.entries.first { $0.title == "숙소 간식" })
        XCTAssertEqual(everyoneEntry.shareChosen, true)
        XCTAssertNil(everyoneEntry.effectiveShareNames, "[] is everyone")
        let shared = try await run("updateExpense", ["entryId": snackEntry.id.uuidString, "shareNames": [String]()])
        XCTAssertNil(shared.1.reason)
        XCTAssertNil(book.entries.first { $0.id == snackEntry.id }?.effectiveShareNames, "an AI edit that names the shares marks them chosen")

        // TRP1214A01: 여행 지출의 환불은 원래 지출에 이어 같은 사람들에게 되돌려 나눈다.
        let costBeforeRefund = LedgerTripMath.sheet(try XCTUnwrap(book.trip(trip.id)), entries: book.entries).myCost
        let refund = try await run("addExpense", ["amount": 9_000, "title": "택시 환불", "kind": "income", "tripId": trip.id, "refundOf": taxiEntry.id.uuidString])
        XCTAssertNil(refund.1.reason)
        let refundEntry = try XCTUnwrap(book.entries.first { $0.title == "택시 환불" })
        XCTAssertEqual(refundEntry.refundOf, taxiEntry.id)
        let costAfterRefund = LedgerTripMath.sheet(try XCTUnwrap(book.trip(trip.id)), entries: book.entries).myCost
        XCTAssertEqual(costBeforeRefund - costAfterRefund, 3_000, accuracy: 0.001, "택시를 셋이 나눴으니 9,000원 환불의 내 몫은 3,000원")
        let missing = try await run("addExpense", ["amount": 1_000, "title": "모르는 환불", "kind": "income", "tripId": trip.id, "refundOf": UUID().uuidString])
        XCTAssertEqual(missing.1.reason, "no_refund_target")
        let otherCurrency = try await run("addExpense", ["amount": 1_000, "currency": "JPY", "title": "엔화 환불", "kind": "income", "tripId": trip.id, "refundOf": taxiEntry.id.uuidString])
        XCTAssertEqual(otherCurrency.1.reason, "bad_refund_target", "통화가 다르면 잇지 않는다")
        XCTAssertTrue(try isInvalid("addExpense", ["amount": 1_000, "title": "x", "tripId": trip.id, "refundOf": taxiEntry.id.uuidString]), "지출은 환불로 잇지 않는다")
        XCTAssertTrue(try isInvalid("addExpense", ["amount": 1_000, "title": "x", "kind": "income", "refundOf": taxiEntry.id.uuidString]), "일상 가계부에서는 잇지 않는다")
        XCTAssertTrue(try isInvalid("updateExpense", ["entryId": refundEntry.id.uuidString, "refundOf": "later"]))
        let unlinked = try await run("updateExpense", ["entryId": refundEntry.id.uuidString, "refundOf": "none"])
        XCTAssertNil(unlinked.1.reason)
        XCTAssertNil(book.entries.first { $0.id == refundEntry.id }?.refundOf)
        let relinked = try await run("updateExpense", ["entryId": refundEntry.id.uuidString, "refundOf": taxiEntry.id.uuidString])
        XCTAssertNil(relinked.1.reason)
        let toDaily = try await run("updateExpense", ["entryId": refundEntry.id.uuidString, "tripId": "none"])
        XCTAssertNil(toDaily.1.reason)
        XCTAssertNil(book.entries.first { $0.id == refundEntry.id }?.refundOf, "일상 가계부로 옮기면 환불 연결은 끊는다")

        // TRP1215A01: 결제 수단(cash|card) 넣기·고치기.
        let cardAdd = try await run("addExpense", ["amount": 50_000, "title": "호텔", "tripId": trip.id, "paymentMethod": "card"])
        XCTAssertNil(cardAdd.1.reason)
        let cardEntry = try XCTUnwrap(book.entries.first { $0.title == "호텔" })
        XCTAssertEqual(cardEntry.paymentMethod, .card)
        XCTAssertTrue(try isInvalid("addExpense", ["amount": 1_000, "title": "x", "paymentMethod": "crypto"]))
        let toCash = try await run("updateExpense", ["entryId": cardEntry.id.uuidString, "paymentMethod": "cash"])
        XCTAssertNil(toCash.1.reason)
        XCTAssertEqual(book.entries.first { $0.id == cardEntry.id }?.paymentMethod, .cash)
        XCTAssertTrue(try isInvalid("updateExpense", ["entryId": cardEntry.id.uuidString, "paymentMethod": "wire"]))

        let deleted = try await run("deleteLedgerTrip", ["tripId": trip.id])
        XCTAssertNil(deleted.1.reason)
        XCTAssertNil(book.trip(trip.id))
        XCTAssertNotNil(book.entries.first { $0.id == entry.id }, "안의 기록은 남는다")
        let gone = try await run("deleteLedgerTrip", ["tripId": trip.id])
        XCTAssertEqual(gone.1.reason, "no_trip")
        let revived = await undo(deleted)
        XCTAssertTrue(revived)
        XCTAssertEqual(book.trip(trip.id)?.members, ["민아", "준"])

        let fresh = try await run("addLedgerTrip", ["name": "강릉", "start": "2026-12-10"])
        let freshID = try XCTUnwrap(book.trips.first { $0.name == "강릉" }?.id)
        let freshUndone = await undo(fresh)
        XCTAssertTrue(freshUndone)
        XCTAssertNil(book.trip(freshID), "만든 장부는 되돌리면 지운다")
    }

    func testInboxItemIsClassifiedLikeTheScreenChoiceAndUndone() async throws {
        let store = defaults()
        let model = await emptyModel()
        let preferences = AssistantPreferenceStore.test(store)
        let book = preferences.ledger
        PaymentInbox.record("체크카드 승인 12,300원 편의점", outcome: .unread, message: "읽지 못함", now: .now, defaults: store)
        PaymentInbox.record("안내 5,000원 충전", outcome: .unread, message: "읽지 못함", now: .now, defaults: store)
        let items = PaymentInbox.items(store)
        XCTAssertEqual(items.count, 2)

        let missing = await model.applyAssistantAction(try operation("classifyInboxItem", ["inboxId": UUID().uuidString, "choice": "expense"]), preferences: preferences)
        XCTAssertEqual(missing.reason, "no_inbox_item")

        let expense = try operation("classifyInboxItem", ["inboxId": items[0].id.uuidString, "choice": "expense"])
        let added = await model.applyAssistantAction(expense, preferences: preferences)
        XCTAssertNil(added.reason)
        XCTAssertEqual(PaymentInbox.items(store).first?.choice, .expense)
        XCTAssertEqual(PaymentInbox.items(store).first?.outcome, .added)
        XCTAssertEqual(book.entries.map(\.amount), [12_300])
        XCTAssertEqual(added.ledgerEntryID, book.entries.first?.id)

        // 「내부」는 이 글로 들어간 기록을 지운다. 되돌리면 기록도 글도 돌아온다.
        let inner = try operation("classifyInboxItem", ["inboxId": items[0].id.uuidString, "choice": "internal"])
        let internalResult = await model.applyAssistantAction(inner, preferences: preferences)
        XCTAssertNil(internalResult.reason)
        XCTAssertTrue(book.entries.isEmpty)
        XCTAssertEqual(PaymentInbox.items(store).first?.isInternal, true)
        XCTAssertEqual(internalResult.ledgerBefore?.amount, 12_300)
        let innerUndone = await model.undoAssistantEntry(logEntry(inner, internalResult), preferences: preferences)
        XCTAssertTrue(innerUndone)
        XCTAssertEqual(book.entries.map(\.amount), [12_300])
        XCTAssertEqual(PaymentInbox.items(store).first?.choice, .expense)
        let expenseUndone = await model.undoAssistantEntry(logEntry(expense, added), preferences: preferences)
        XCTAssertTrue(expenseUndone)
        XCTAssertTrue(book.entries.isEmpty)
        XCTAssertNil(PaymentInbox.items(store).first { $0.id == items[0].id }?.choice)

        let skip = try operation("classifyInboxItem", ["inboxId": items[1].id.uuidString, "choice": "ignore"])
        let skipped = await model.applyAssistantAction(skip, preferences: preferences)
        XCTAssertNil(skipped.reason)
        XCTAssertNil(PaymentInbox.items(store).first { $0.id == items[1].id }, "넣지 않기로 한 글은 목록에서 빠진다")
        let skipUndone = await model.undoAssistantEntry(logEntry(skip, skipped), preferences: preferences)
        XCTAssertTrue(skipUndone)
        XCTAssertNotNil(PaymentInbox.items(store).first { $0.id == items[1].id })
    }
}

// MARK: - 2묶음 — 일정 (ACT1114A07)

extension AssistantCommandEditTests {
    private func run(_ model: AppModel, _ action: String, _ extra: [String: Any], store: UserDefaults) async throws -> (reason: String?, entry: AssistantLogEntry?) {
        let applied = await model.applyAssistantCommands(try batch([command("c-\(UUID().uuidString)", action, extra)]), defaults: store)
        let outcome = try XCTUnwrap(applied)
        return (outcome.results.first?.reason, outcome.entries.first)
    }

    private func bareModel() async -> AppModel {
        let model = AppModel(repository: InMemoryPlanRepository(snapshot: .empty), cloudSyncService: nil)
        await model.bootstrap()
        return model
    }

    func testScheduleSummaryForNoteAndImportanceOnly() async throws {
        let model = await bareModel()
        let id = try XCTUnwrap(model.addPlan(title: "시험", categoryID: "activity", startAt: at(10), duration: 3600))
        let store = AssistantPreferenceStore.test(defaults())
        for change in [["important": true] as [String: Any], ["note": "sample-private"], ["note": "sample-revised"]] {
            let action = try operation("updateSchedule", change.merging(["planId": id.uuidString]) { _, new in new })
            let result = await model.applyAssistantAction(action, preferences: store)
            XCTAssertNil(result.reason)
            XCTAssertNotEqual(result.before, result.after)
            XCTAssertFalse((result.before + result.after).contains("sample-"))
        }
    }

    func testSchedulesTakeCategoryImportantAndParentGoal() async throws {
        let store = defaults()
        let model = await bareModel()
        let goalStart = at(0, day: 9), goalEnd = at(0, day: 20)
        let goalID = try XCTUnwrap(model.addPlan(title: GoalRecordPolicy.displayTitle("운동"), categoryID: "activity", startAt: goalStart, duration: goalEnd.timeIntervalSince(goalStart)))
        XCTAssertNotNil(model.assistantParentGoal(goalID.uuidString))

        XCTAssertTrue(try batch([command("x", "addSchedule", ["title": "달리기", "start": "2026-11-12T07:00+09:00", "parentGoalId": "none"])]).invalidIDs == ["x"])
        XCTAssertTrue(try batch([command("x", "updateSchedule", ["planId": planID, "parentGoalId": "goal"])]).invalidIDs == ["x"])
        XCTAssertEqual(
            try batch([command("x", "updateSchedule", ["planId": planID, "important": true])]).commands.first?.action,
            .updateSchedule(target: .init(planID: planID, startTime: nil), title: nil, start: nil, end: nil, note: nil, extras: .init(important: true))
        )

        let unknown = try await run(model, "addSchedule", ["title": "달리기", "start": "2026-11-12T07:00+09:00", "categoryId": "nope"], store: store)
        XCTAssertEqual(unknown.reason, "unknown_category")
        let outside = try await run(model, "addSchedule", ["title": "달리기", "start": "2026-11-25T07:00+09:00", "parentGoalId": goalID.uuidString], store: store)
        XCTAssertEqual(outside.reason, "outside_goal")
        let noGoal = try await run(model, "addSchedule", ["title": "달리기", "start": "2026-11-12T07:00+09:00", "parentGoalId": UUID().uuidString], store: store)
        XCTAssertEqual(noGoal.reason, "no_goal")

        let added = try await run(model, "addSchedule", [
            "title": "달리기", "start": "2026-11-12T07:00+09:00", "end": "2026-11-12T08:00+09:00", "categoryId": "activity", "important": true, "parentGoalId": goalID.uuidString,
        ], store: store)
        XCTAssertNil(added.reason)
        let plan = try XCTUnwrap(model.snapshot.plans.first { $0.title == "달리기" })
        XCTAssertEqual(plan.parentID, goalID)
        XCTAssertTrue(plan.isImportant)
        XCTAssertEqual(plan.span.start, at(7, day: 12))

        let edited = try await run(model, "updateSchedule", ["planId": plan.id.uuidString, "important": false, "parentGoalId": "none"], store: store)
        XCTAssertNil(edited.reason)
        let detached = try XCTUnwrap(model.snapshot.plans.first { $0.id == plan.id })
        XCTAssertNil(detached.parentID)
        XCTAssertFalse(detached.isImportant)
        XCTAssertEqual(detached.span, plan.span, "시각은 그대로")
        let bad = try await run(model, "updateSchedule", ["planId": plan.id.uuidString, "categoryId": "nope"], store: store)
        XCTAssertEqual(bad.reason, "unknown_category")

        let undone = await model.undoAssistantEntry(try XCTUnwrap(edited.entry), preferences: .test(store))
        XCTAssertTrue(undone)
        let back = try XCTUnwrap(model.snapshot.plans.first { $0.id == plan.id })
        XCTAssertEqual(back.parentID, goalID)
        XCTAssertTrue(back.isImportant)
        let removed = await model.undoAssistantEntry(try XCTUnwrap(added.entry), preferences: .test(store))
        XCTAssertTrue(removed)
        XCTAssertFalse(model.snapshot.plans.contains { $0.title == "달리기" })
    }

    func testPlanQuickActionsCompletePostponeAndUndo() async throws {
        let store = defaults()
        let model = await bareModel()
        let start = Date.now.addingTimeInterval(2 * 3_600)
        let id = try XCTUnwrap(model.addPlan(title: "회의 준비", categoryID: "activity", startAt: start, duration: 1_800))
        let before = try XCTUnwrap(model.snapshot.plans.first { $0.id == id })

        XCTAssertTrue(try batch([command("x", "planQuickAction", ["planId": id.uuidString, "quickAction": "skip"])]).invalidIDs == ["x"])
        let missing = try await run(model, "planQuickAction", ["planId": UUID().uuidString, "quickAction": "complete"], store: store)
        XCTAssertEqual(missing.reason, "no_plan")
        let idle = try await run(model, "planQuickAction", ["planId": id.uuidString, "quickAction": "stop"], store: store)
        XCTAssertEqual(idle.reason, "not_running")

        let later = try await run(model, "planQuickAction", ["planId": id.uuidString, "quickAction": "postpone30"], store: store)
        XCTAssertNil(later.reason)
        XCTAssertEqual(model.snapshot.plans.first { $0.id == id }?.span.start, before.span.start.addingTimeInterval(1_800))
        let moved = await model.undoAssistantEntry(try XCTUnwrap(later.entry), preferences: .test(store))
        XCTAssertTrue(moved)
        XCTAssertEqual(model.snapshot.plans.first { $0.id == id }?.span, before.span)

        let done = try await run(model, "planQuickAction", ["planId": id.uuidString, "quickAction": "complete"], store: store)
        XCTAssertNil(done.reason)
        XCTAssertEqual(model.snapshot.plans.first { $0.id == id }?.status, .completed)
        XCTAssertEqual(model.snapshot.actuals.filter { $0.planID == id }.count, 1, "계획한 시간만큼 한 것으로 남는다")
        let twice = try await run(model, "planQuickAction", ["planId": id.uuidString, "quickAction": "complete"], store: store)
        XCTAssertEqual(twice.reason, "no_change")
        let reopened = await model.undoAssistantEntry(try XCTUnwrap(done.entry), preferences: .test(store))
        XCTAssertTrue(reopened)
        XCTAssertEqual(model.snapshot.plans.first { $0.id == id }?.status, .planned)
        XCTAssertTrue(model.snapshot.actuals.filter { $0.planID == id }.isEmpty)

        // 캘린더 고정 일정은 미루지 않는다.
        var fixed = PlanRecord(title: "고정", span: TimeSpan(start: start, end: start.addingTimeInterval(1_800)), categoryID: "activity")
        fixed.isFixed = true
        model.snapshot.plans.append(fixed)
        let refused = try await run(model, "planQuickAction", ["planId": fixed.id.uuidString, "quickAction": "moveToNextFree"], store: store)
        XCTAssertEqual(refused.reason, "not_editable")
    }

    func testTimedTripItemsAreAddedEditedDeletedAndUndone() async throws {
        let store = defaults()
        let model = await bareModel()
        let saved = await model.saveTravelTrip(TravelTrip(id: "trip-1", title: "여행", startDay: "2026-12-01", endDay: "2026-12-03"))
        XCTAssertTrue(saved)
        func items() -> [TravelTripItem] { model.snapshot.settings.travelTripItems ?? [] }
        let stamp = { (text: String) in AssistantCommandParser.instant(text) }

        XCTAssertTrue(try batch([command("x", "addTripItem", ["tripId": "trip-1", "title": "저녁", "start": "2026-12-01T19:00+09:00", "end": "2026-12-01T18:00+09:00"])]).invalidIDs == ["x"])
        XCTAssertTrue(try batch([command("x", "addTripItem", ["tripId": "trip-1", "title": "저녁", "start": "2026-12-01T19:00+09:00", "end": "2026-12-01T20:00+09:00", "kind": "party"])]).invalidIDs == ["x"])
        XCTAssertTrue(try batch([command("x", "updateTripItem", ["tripId": "trip-1", "itemId": "m-1"])]).invalidIDs == ["x"])
        XCTAssertEqual(AssistantOperations.offsetSeconds("2026-12-01T19:00+09:00"), 32_400)
        XCTAssertEqual(AssistantOperations.offsetSeconds("2026-12-01T19:00:00Z"), 0)
        XCTAssertEqual(AssistantOperations.offsetSeconds("2026-12-01T19:00-03:30"), -12_600)

        let noTrip = try await run(model, "addTripItem", ["tripId": "nope", "title": "저녁", "start": "2026-12-01T19:00+09:00", "end": "2026-12-01T20:00+09:00"], store: store)
        XCTAssertEqual(noTrip.reason, "no_trip")
        let added = try await run(model, "addTripItem", [
            "tripId": "trip-1", "title": "저녁", "start": "2026-12-01T19:00+09:00", "end": "2026-12-01T20:00+09:00", "kind": "meal", "note": "창가 자리",
        ], store: store)
        XCTAssertNil(added.reason)
        let item = try XCTUnwrap(items().first)
        XCTAssertTrue(TravelAIHighlight.shared.contains(trip: item.tripID, item: item.itemID))
        XCTAssertFalse(TravelAIHighlight.shared.contains(trip: "other", item: item.itemID))
        try await Task.sleep(for: .milliseconds(1350))
        XCTAssertFalse(TravelAIHighlight.shared.contains(trip: item.tripID, item: item.itemID))
        XCTAssertEqual([item.tripID, item.title, item.kind, item.note ?? ""], ["trip-1", "저녁", "meal", "창가 자리"])
        XCTAssertEqual([item.start, item.end], [stamp("2026-12-01T19:00+09:00"), stamp("2026-12-01T20:00+09:00")])
        XCTAssertEqual(item.startOffsetSeconds, 32_400)
        let linked = try XCTUnwrap(item.planID)
        XCTAssertEqual(model.snapshot.plans.first { $0.id == linked }?.title, "저녁", "일상 쪽 계획이 함께 생긴다")

        let missing = try await run(model, "updateTripItem", ["tripId": "trip-1", "itemId": "nope", "title": "x"], store: store)
        XCTAssertEqual(missing.reason, "no_trip_item")
        let same = try await run(model, "updateTripItem", ["tripId": "trip-1", "itemId": item.itemID, "title": "저녁"], store: store)
        XCTAssertEqual(same.reason, "no_change")
        let moved = try await run(model, "updateTripItem", ["tripId": "trip-1", "itemId": item.itemID, "title": "늦은 저녁", "start": "2026-12-01T20:30+09:00"], store: store)
        XCTAssertNil(moved.reason)
        let later = try XCTUnwrap(items().first)
        XCTAssertEqual(later.title, "늦은 저녁")
        XCTAssertEqual([later.start, later.end], [stamp("2026-12-01T20:30+09:00"), stamp("2026-12-01T21:30+09:00")], "시작만 옮기면 길이를 지킨다")
        XCTAssertEqual(model.snapshot.plans.first { $0.id == linked }?.span.start, later.start)
        let movedBack = await model.undoAssistantEntry(try XCTUnwrap(moved.entry), preferences: .test(store))
        XCTAssertTrue(movedBack)
        XCTAssertEqual(items().first?.start, item.start)
        XCTAssertEqual(model.snapshot.plans.first { $0.id == linked }?.title, "저녁")

        let deleted = try await run(model, "deleteTripItem", ["tripId": "trip-1", "itemId": item.itemID], store: store)
        XCTAssertNil(deleted.reason)
        XCTAssertTrue(items().isEmpty)
        XCTAssertFalse(model.snapshot.plans.contains { $0.title == "저녁" })
        let gone = try await run(model, "deleteTripItem", ["tripId": "trip-1", "itemId": item.itemID], store: store)
        XCTAssertEqual(gone.reason, "no_trip_item")
        let revived = await model.undoAssistantEntry(try XCTUnwrap(deleted.entry), preferences: .test(store))
        XCTAssertTrue(revived)
        let again = try XCTUnwrap(items().first)
        XCTAssertEqual([again.itemID, again.title], [item.itemID, "저녁"])
        XCTAssertEqual(again.planID.flatMap { id in model.snapshot.plans.first { $0.id == id } }?.title, "저녁", "되살린 계획에 다시 이어진다")

        // 사진 주소(AIP1114A08): 허용한 사진 서버의 https 주소만, 되돌리면 뗀다.
        let photo = "https://upload.wikimedia.org/wikipedia/commons/a/ab/Sample.jpg"
        for bad in ["http://upload.wikimedia.org/a.jpg", "https://example.com/a.jpg", "https://user@upload.wikimedia.org/a.jpg", "https://upload.wikimedia.org:8443/a.jpg"] {
            XCTAssertTrue(try batch([command("x", "setTripItemPhoto", ["itemId": again.itemID, "photoUrl": bad])]).invalidIDs == ["x"], bad)
        }
        XCTAssertTrue(try batch([command("x", "setTripItemPhoto", ["itemId": again.itemID])]).invalidIDs == ["x"])
        XCTAssertTrue(try batch([command("x", "setTripItemPhoto", ["itemId": again.itemID, "photoUrl": photo, "remove": true])]).invalidIDs == ["x"])
        let unknown = try await run(model, "setTripItemPhoto", ["itemId": "nope", "photoUrl": photo], store: store)
        XCTAssertEqual(unknown.reason, "no_trip_item")
        let pictured = try await run(model, "setTripItemPhoto", ["itemId": again.itemID, "photoUrl": photo, "credit": "Author, CC BY-SA 4.0"], store: store)
        XCTAssertNil(pictured.reason)
        XCTAssertEqual(TravelPhotoLink.link(again.itemID, defaults: store), .init(url: try XCTUnwrap(URL(string: photo)), credit: "Author, CC BY-SA 4.0"))
        let samePhoto = try await run(model, "setTripItemPhoto", ["itemId": again.itemID, "photoUrl": photo, "credit": "Author, CC BY-SA 4.0"], store: store)
        XCTAssertEqual(samePhoto.reason, "no_change")
        let unpictured = await model.undoAssistantEntry(try XCTUnwrap(pictured.entry), preferences: .test(store))
        XCTAssertTrue(unpictured)
        XCTAssertNil(TravelPhotoLink.link(again.itemID, defaults: store))

        AssistantActionToggles.set(.operation("deleteTripItem"), enabled: false, defaults: store)
        let off = try await run(model, "deleteTripItem", ["tripId": "trip-1", "itemId": item.itemID], store: store)
        XCTAssertEqual(off.reason, "disabled")
        XCTAssertEqual(items().count, 1)
    }
}

// MARK: - 3묶음 — 기록 (ACT1114A07)

extension AssistantCommandEditTests {
    private func send(_ model: AppModel, _ action: String, _ extra: [String: Any], store: UserDefaults) async throws -> (reason: String?, entry: AssistantLogEntry?) {
        let applied = await model.applyAssistantCommands(try batch([command("c-\(UUID().uuidString)", action, extra)]), defaults: store)
        let outcome = try XCTUnwrap(applied)
        return (outcome.results.first?.reason, outcome.entries.first)
    }

    private func seeded(_ seed: TaptionDataSnapshot) async -> AppModel {
        let model = AppModel(repository: InMemoryPlanRepository(snapshot: seed), cloudSyncService: nil)
        await model.bootstrap()
        return model
    }

    func testMoreTravelModesAndMemoTimesParseApplyAndUndo() async throws {
        let store = defaults()
        var seed = TaptionDataSnapshot.empty
        let ride = TravelSegment(mode: .car, span: TimeSpan(start: at(8, 30), end: at(9)), distanceMeters: 8_000, confidence: .medium, evidence: [])
        seed.travel = [ride]
        let model = await seeded(seed)
        XCTAssertEqual(["run", "cycling", "taxi", "ship", "other"].map(AssistantCommandParser.travelMode), [.running, .cycling, .taxi, .ship, nil])
        XCTAssertEqual([TravelMode.cycling, .ship, .running, .taxi].map(AssistantActivityBuilder.mode), ["cycling", "ship", "walk", "car"])
        let cycled = try await send(model, "setTravelMode", ["date": "2026-11-10", "moveId": ride.id.uuidString, "mode": "cycling"], store: store)
        XCTAssertNil(cycled.reason)
        XCTAssertEqual(model.snapshot.travel.first?.mode, .cycling)
        let rideBack = await model.undoAssistantEntry(try XCTUnwrap(cycled.entry), preferences: .test(store))
        XCTAssertTrue(rideBack)
        XCTAssertEqual(model.snapshot.travel.first?.mode, .car)

        // 메모: 글만, 때만, 둘 다.
        let local = Calendar.autoupdatingCurrent
        let written = try XCTUnwrap(local.date(from: DateComponents(year: 2026, month: 11, day: 10, hour: 12, minute: 5)))
        let memoID = try XCTUnwrap(model.addMemo(text: "점심 약속", kind: .idea, categoryID: MemoTimelineEngine.categoryID, on: written))
        XCTAssertEqual(
            try batch([command("x", "updateMemo", ["memoId": memoID.uuidString, "time": "08:30"])]).commands.first?.action,
            .updateMemo(memoID: memoID.uuidString, text: nil, when: .init(minutes: 510))
        )
        XCTAssertTrue(try batch([command("x", "updateMemo", ["memoId": memoID.uuidString])]).invalidIDs == ["x"])
        XCTAssertTrue(try batch([command("x", "updateMemo", ["memoId": memoID.uuidString, "time": "8시"])]).invalidIDs == ["x"])
        XCTAssertTrue(try batch([command("x", "updateMemo", ["memoId": memoID.uuidString, "date": "2026-13-01"])]).invalidIDs == ["x"])

        let timed = try await send(model, "updateMemo", ["memoId": memoID.uuidString, "time": "08:30"], store: store)
        XCTAssertNil(timed.reason)
        var memo = try XCTUnwrap(model.snapshot.memos.first { $0.id == memoID })
        XCTAssertEqual(memo.text, "점심 약속")
        XCTAssertEqual(local.dateComponents([.day, .hour, .minute], from: memo.occurredAt), DateComponents(day: 10, hour: 8, minute: 30))
        let same = try await send(model, "updateMemo", ["memoId": memoID.uuidString, "time": "08:30"], store: store)
        XCTAssertEqual(same.reason, "no_change")
        let moved = try await send(model, "updateMemo", ["memoId": memoID.uuidString, "date": "2026-11-12", "text": "저녁 약속"], store: store)
        XCTAssertNil(moved.reason)
        memo = try XCTUnwrap(model.snapshot.memos.first { $0.id == memoID })
        XCTAssertEqual(memo.text, "저녁 약속")
        XCTAssertEqual(local.dateComponents([.day, .hour, .minute], from: memo.occurredAt), DateComponents(day: 12, hour: 8, minute: 30), "날짜만 주면 시각은 그대로")
        let movedBack = await model.undoAssistantEntry(try XCTUnwrap(moved.entry), preferences: .test(store))
        XCTAssertTrue(movedBack)
        memo = try XCTUnwrap(model.snapshot.memos.first { $0.id == memoID })
        XCTAssertEqual(memo.text, "점심 약속")
        XCTAssertEqual(local.component(.day, from: memo.occurredAt), 10)
    }

    func testManualRecordsAreDeletedAndRecordsLinkToPlans() async throws {
        let store = defaults()
        var seed = TaptionDataSnapshot.empty
        let mine = ActualRecord(planID: nil, title: "산책", categoryID: "activity", startedAt: at(10), endedAt: at(11), source: .manual)
        let sensed = ActualRecord(planID: nil, title: "업무", categoryID: "work", startedAt: at(13), endedAt: at(15), source: .location)
        let plan = PlanRecord(title: "보고서", span: TimeSpan(start: at(13), end: at(16)), categoryID: "work")
        let far = PlanRecord(title: "다음 날 일정", span: TimeSpan(start: at(13, day: 11), end: at(16, day: 11)), categoryID: "work")
        seed.actuals = [mine, sensed]
        seed.plans = [plan, far]
        let model = await seeded(seed)

        XCTAssertTrue(try batch([command("x", "deleteManualRecord", ["recordId": "r1"])]).invalidIDs == ["x"])
        XCTAssertTrue(try batch([command("x", "linkRecordToPlan", ["recordId": mine.id.uuidString])]).invalidIDs == ["x"])
        let automatic = try await send(model, "deleteManualRecord", ["recordId": sensed.id.uuidString], store: store)
        XCTAssertEqual(automatic.reason, "not_editable", "자동 기록은 지우지 않는다")
        let missing = try await send(model, "deleteManualRecord", ["recordId": UUID().uuidString], store: store)
        XCTAssertEqual(missing.reason, "no_record")
        let deleted = try await send(model, "deleteManualRecord", ["recordId": mine.id.uuidString], store: store)
        XCTAssertNil(deleted.reason)
        XCTAssertFalse(model.snapshot.actuals.contains { $0.id == mine.id })
        XCTAssertTrue(model.snapshot.settings.suppressedActualIDs.contains(mine.id))
        XCTAssertEqual(deleted.entry?.kind, .operation("deleteManualRecord"))
        let restored = await model.undoAssistantEntry(try XCTUnwrap(deleted.entry), preferences: .test(store))
        XCTAssertTrue(restored)
        XCTAssertEqual(model.snapshot.actuals.first { $0.id == mine.id }?.title, "산책")
        XCTAssertFalse(model.snapshot.settings.suppressedActualIDs.contains(mine.id), "되살린 기록이 다시 가려지지 않는다")

        let noPlan = try await send(model, "linkRecordToPlan", ["recordId": sensed.id.uuidString, "planId": UUID().uuidString], store: store)
        XCTAssertEqual(noPlan.reason, "no_plan")
        let apart = try await send(model, "linkRecordToPlan", ["recordId": sensed.id.uuidString, "planId": far.id.uuidString], store: store)
        XCTAssertEqual(apart.reason, "not_linkable", "시간이 겹치지 않으면 잇지 않는다")
        XCTAssertNil(model.userFacingError, "실패는 AI 결과로만 알린다")
        let linked = try await send(model, "linkRecordToPlan", ["recordId": sensed.id.uuidString, "planId": plan.id.uuidString], store: store)
        XCTAssertNil(linked.reason)
        XCTAssertEqual(model.snapshot.actuals.first { $0.id == sensed.id }?.planID, plan.id)
        let twice = try await send(model, "linkRecordToPlan", ["recordId": sensed.id.uuidString, "planId": plan.id.uuidString], store: store)
        XCTAssertEqual(twice.reason, "no_change")
        let unlinked = await model.undoAssistantEntry(try XCTUnwrap(linked.entry), preferences: .test(store))
        XCTAssertTrue(unlinked)
        XCTAssertNil(model.snapshot.actuals.first { $0.id == sensed.id }?.planID)
    }

    func testBoardingCandidatesAreSharedWithoutCoordinatesAndResolved() async throws {
        let store = defaults()
        var seed = TaptionDataSnapshot.empty
        let ride = TravelSegment(mode: .car, span: TimeSpan(start: at(8, 30), end: at(9)), distanceMeters: 8_000, confidence: .medium, evidence: [])
        seed.travel = [ride]
        let model = await seeded(seed)
        let candidate = TransitBoardingCandidate(
            id: "stop-key-1", placeID: "stop-1", name: "시험 정류장", kind: .busStop, point: GeoPoint(latitude: 1.25, longitude: 2.5, altitude: 0, horizontalAccuracy: 10, verticalAccuracy: 10),
            span: TimeSpan(start: at(8, 25), end: at(8, 30)), dwellDuration: 300, source: .catalog, travelSegmentIDs: [ride.id]
        )
        AssistantBoardingCandidates.current = [candidate]
        addTeardownBlock { @MainActor in AssistantBoardingCandidates.current = [] }
        let publicID = AssistantBoardingCandidates.publicID(candidate)
        XCTAssertEqual(publicID.count, 16)
        XCTAssertFalse(publicID.contains("stop"))

        // 앱 상태: 장소 이름 공유 수준에서만, 좌표 없이.
        let preferences = AssistantPreferenceStore.test(store)
        var input = await AssistantAppStateSync.input(model: model, preferences: preferences, now: at(15), calendar: calendar)
        input.shareLevel = .summary
        XCTAssertNil(AssistantAppStateSync.make(input).boarding)
        input.shareLevel = .visits
        let state = AssistantAppStateSync.make(input)
        XCTAssertEqual(state.boarding, [.init(id: publicID, name: "시험 정류장", kind: "busStop", mode: "bus", start: "2026-11-10T08:25+09:00", end: "2026-11-10T08:30+09:00")])
        let body = String(decoding: try XCTUnwrap(AssistantAppStateSync.body(state)), as: UTF8.self)
        XCTAssertFalse(body.contains("1.25") || body.contains("stop-1") || body.contains("stop-key-1"))

        XCTAssertTrue(try batch([command("x", "resolveBoarding", ["candidateId": "stop-key-1", "decision": "confirm"])]).invalidIDs == ["x"])
        XCTAssertTrue(try batch([command("x", "resolveBoarding", ["candidateId": publicID, "decision": "maybe"])]).invalidIDs == ["x"])
        let unknown = try await send(model, "resolveBoarding", ["candidateId": "0123456789abcdef", "decision": "confirm"], store: store)
        XCTAssertEqual(unknown.reason, "no_candidate")

        let confirmed = try await send(model, "resolveBoarding", ["candidateId": publicID, "decision": "confirm"], store: store)
        XCTAssertNil(confirmed.reason)
        XCTAssertEqual(model.snapshot.travel.first?.mode, .bus)
        XCTAssertEqual(model.snapshot.settings.transitBoardingDecisions.map(\.candidateKey), ["stop-key-1"])
        XCTAssertTrue(AssistantBoardingCandidates.current.isEmpty, "답한 후보는 목록에서 빠진다")
        let undone = await model.undoAssistantEntry(try XCTUnwrap(confirmed.entry), preferences: .test(store))
        XCTAssertTrue(undone)
        XCTAssertEqual(model.snapshot.travel.first?.mode, .car)
        XCTAssertTrue(model.snapshot.settings.transitBoardingDecisions.isEmpty)

        AssistantBoardingCandidates.current = [candidate]
        let rejected = try await send(model, "resolveBoarding", ["candidateId": publicID, "decision": "reject"], store: store)
        XCTAssertNil(rejected.reason)
        XCTAssertEqual(model.snapshot.travel.first?.mode, .car)
        XCTAssertNil(model.snapshot.settings.transitBoardingDecisions.first?.mode, "거절은 수단 없이 남는다")
        let back = await model.undoAssistantEntry(try XCTUnwrap(rejected.entry), preferences: .test(store))
        XCTAssertTrue(back)
        XCTAssertTrue(model.snapshot.settings.transitBoardingDecisions.isEmpty)
    }
}

// MARK: - 4묶음 — 설정 표 (ACT1114A07)

extension AssistantCommandEditTests {
    func testMoreDisplayOptionsSettingsScreensAndKakaoMap() async throws {
        let store = defaults()
        let model = AppModel(repository: InMemoryPlanRepository(snapshot: .empty), cloudSyncService: nil)
        await model.bootstrap()
        let preferences = AssistantPreferenceStore.test(store)
        func entry(_ kind: AssistantActionKind, _ result: AssistantEditResult) -> AssistantLogEntry {
            var delta = AssistantEditDelta()
            delta.preferences = result.preferences.isEmpty ? nil : result.preferences
            delta.appChange = result.appChange
            return AssistantLogEntry(commandID: UUID().uuidString, kind: kind, appliedAt: .now, before: result.before, after: result.after, delta: delta)
        }

        let parsed = try batch([
            command("d1", "setDisplayOption", ["option": "sidebar", "enabled": false]),
            command("d2", "setDisplayOption", ["option": "vehicles", "enabled": false]),
            command("d3", "setDisplayOption", ["option": "memos", "enabled": false]),
            command("s1", "setSetting", ["setting": "memoDisplay", "value": "located"]),
            command("s2", "setSetting", ["setting": "memoDisplay", "value": "none"]),
            command("o1", "openScreen", ["screen": "dayCard"]),
            command("o2", "openScreen", ["screen": "aiRules"]),
            command("o3", "openScreen", ["screen": "backup"]),
            command("k1", "setMapStyle", ["mapStyle": "kakao"]),
        ])
        XCTAssertEqual(parsed.invalidIDs, ["d3", "s2", "o3"])
        XCTAssertEqual(parsed.commands.map(\.action), [
            .setDisplayOption(.sidebar, enabled: false), .setDisplayOption(.vehicles, enabled: false), .setSetting(.memoDisplay, value: "located"),
            .openScreen(.dayCard), .openScreen(.aiRules), .setMapStyle(.kakao),
        ])
        XCTAssertEqual(AssistantDisplayOption.sidebar.defaultsKey, "mapHomeSidebarVisible")
        XCTAssertEqual(AssistantDisplayOption.vehicles.defaultsKey, MapHomeStickmanAction.vehicleDisplayKey)
        XCTAssertEqual(AssistantSetting.memoDisplay.key, "mapHomeMemoDisplay")
        XCTAssertFalse(AssistantScreen.allCases.contains { $0.title(.korean).isEmpty })

        let hidden = await model.applyAssistantAction(.setDisplayOption(.sidebar, enabled: false), preferences: preferences)
        XCTAssertNil(hidden.reason)
        XCTAssertEqual(store.object(forKey: "mapHomeSidebarVisible") as? Bool, false)
        let shown = await model.undoAssistantEntry(entry(.setDisplayOption, hidden), preferences: preferences)
        XCTAssertTrue(shown)
        XCTAssertEqual(store.object(forKey: "mapHomeSidebarVisible") as? Bool, true)

        let memos = await model.applyAssistantAction(.setSetting(.memoDisplay, value: "located"), preferences: preferences)
        XCTAssertNil(memos.reason)
        XCTAssertEqual(store.string(forKey: "mapHomeMemoDisplay"), MapHomeMemoDisplayMode.located.rawValue)
        let same = await model.applyAssistantAction(.setSetting(.memoDisplay, value: "located"), preferences: preferences)
        XCTAssertEqual(same.reason, "no_change")
        let cleared = await model.undoAssistantEntry(entry(.setSetting, memos), preferences: preferences)
        XCTAssertTrue(cleared)
        XCTAssertNil(store.object(forKey: "mapHomeMemoDisplay"), "정하기 전으로 돌아간다")

        let rules = await model.applyAssistantAction(.openScreen(.aiRules), preferences: preferences)
        XCTAssertNil(rules.reason)
        XCTAssertEqual(preferences.screens.take(), .aiRules)

        // 카카오 지도는 키가 든 빌드에서만 바뀐다.
        let kakao = await model.applyAssistantAction(.setMapStyle(.kakao), preferences: preferences)
        if KakaoMapAvailability.isAvailable {
            XCTAssertNil(kakao.reason)
            XCTAssertEqual(model.snapshot.settings.mapDisplayStyle, .kakao)
        } else {
            XCTAssertEqual(kakao.reason, "not_available")
            XCTAssertNotEqual(model.snapshot.settings.mapDisplayStyle, .kakao)
        }

        let input = await AssistantAppStateSync.input(model: model, preferences: preferences, now: at(15), calendar: calendar)
        XCTAssertEqual(AssistantAppStateSync.make(input).settings.display.keys.sorted(), ["mapFootprints", "mapPhotos", "mapRoutes", "sidebar", "vehicles"])
        XCTAssertEqual(AssistantActionKind.setSetting.title(.english), "Change app settings (pay, tolls, weather, alerts…)")
    }
}

/// 서버가 뽑아 둔 동작 목록(`server/trip-relay/test/fixtures/actions.json`).
private struct AssistantActionManifest: Decodable {
    struct Action: Decodable {
        let action: String
        let fields: [String]
    }

    let actions: [Action]
}

/// REL1128A01: 여러 여행에 같은 일정 번호가 있으면 사진은 `tripId`로 가려서 붙인다.
extension AssistantCommandEditTests {
    func testTripPhotoNeedsTheTripWhenTheItemIDRepeats() async throws {
        let store = defaults()
        let model = await bareModel()
        let start = at(18)
        model.snapshot.settings.travelTripItems = ["trip-a", "trip-b"].map {
            TravelTripItem(tripID: $0, itemID: "i1", kind: "meal", title: $0, start: start, end: start.addingTimeInterval(3_600),
                           startOffsetSeconds: 0, endOffsetSeconds: 0, planID: nil)
        }
        let photo = "https://upload.wikimedia.org/wikipedia/commons/a/ab/Sample.jpg"
        let unclear = try await run(model, "setTripItemPhoto", ["itemId": "i1", "photoUrl": photo], store: store)
        XCTAssertEqual(unclear.reason, "ambiguous_trip_item")
        let wrong = try await run(model, "setTripItemPhoto", ["itemId": "i1", "tripId": "trip-z", "photoUrl": photo], store: store)
        XCTAssertEqual(wrong.reason, "no_trip_item")
        let pictured = try await run(model, "setTripItemPhoto", ["itemId": "i1", "tripId": "trip-b", "photoUrl": photo], store: store)
        XCTAssertNil(pictured.reason)
        let saved = store.dictionary(forKey: TravelPhotoLink.key) ?? [:]
        XCTAssertEqual(saved.count, 1)
        XCTAssertNil(saved["i1"], "다른 여행의 같은 번호 카드에는 붙지 않는다")
        let undone = await model.undoAssistantEntry(try XCTUnwrap(pictured.entry), preferences: .test(store))
        XCTAssertTrue(undone)
        XCTAssertEqual((store.dictionary(forKey: TravelPhotoLink.key) ?? [:]).count, 0)
    }

    /// ACC1214A07 D2·D3: `splitRecord`·`setStayPlace` 실행·거절·되돌리기와 `get_activity` 근거·분류 목록.
    func testSplitRecordSetStayPlaceAndActivityEvidence() async throws {
        let store = defaults()
        let model = await bareModel()
        let start = at(10)
        let end = at(12)
        let stay = ActualRecord(
            id: UUID(), planID: nil, title: "머무름", categoryID: "activity",
            startedAt: start, endedAt: end, source: .location, confidence: .medium,
            behavior: StationaryContextKind.unknownStay.rawValue,
            evidence: [StayPlaceNaming.evidence, StayPlaceNaming.candidatePrefix + "가나카페·다라식당", PaymentStayAnchor.evidencePrefix + "다라식당"]
        )
        model.snapshot.actuals = [stay]

        // D3: visits 수준에는 근거(확신·후보·결제)·분류 목록이 실리고, summary 수준에는 가게 후보·결제 이름이 빠진다.
        let input = AssistantActivityInput(
            day: start, calendar: Calendar.autoupdatingCurrent, language: .korean,
            categories: [], steps: nil, plansScheduled: 0, plansCompleted: 0,
            actuals: [stay], categoryTitles: ["work": "업무", "eating": "식사", "activity": "활동"],
            memos: [], stays: [], travel: [], registeredNames: [:], now: end.addingTimeInterval(600)
        )
        let visitsDay = try XCTUnwrap(AssistantActivityBuilder.make(input, level: .visits))
        XCTAssertEqual(visitsDay.categoryIds, ["activity", "eating", "work"])
        XCTAssertEqual(visitsDay.records.first?.confidence, "medium")
        XCTAssertEqual(visitsDay.records.first?.candidates, ["가나카페", "다라식당"])
        XCTAssertEqual(visitsDay.records.first?.paymentMerchant, "다라식당")

        let summaryDay = try XCTUnwrap(AssistantActivityBuilder.make(input, level: .summary))
        XCTAssertEqual(summaryDay.records.first?.confidence, "medium")
        XCTAssertNil(summaryDay.records.first?.candidates, "요약 단계에는 가게 후보를 싣지 않는다")
        XCTAssertNil(summaryDay.records.first?.paymentMerchant, "요약 단계에는 결제 가게 이름을 싣지 않는다")

        // D2: setStayPlace 후보 번호(2번 = 다라식당) + 분류 변경
        let badIdx = try await run(model, "setStayPlace", ["recordId": stay.id.uuidString, "candidateIndex": 5], store: store)
        XCTAssertEqual(badIdx.reason, "bad_candidate")
        let picked = try await run(model, "setStayPlace", ["recordId": stay.id.uuidString, "candidateIndex": 2, "categoryId": "eating"], store: store)
        XCTAssertNil(picked.reason)
        XCTAssertEqual(model.snapshot.actuals.first { $0.id == stay.id }?.title, "다라식당")
        XCTAssertEqual(model.snapshot.actuals.first { $0.id == stay.id }?.categoryID, "eating")

        // D2: splitRecord 11:00 기준으로 둘로 나누기
        let badTime = try await run(model, "splitRecord", ["recordId": stay.id.uuidString, "splitAt": "09:00"], store: store)
        XCTAssertEqual(badTime.reason, "bad_time")
        let split = try await run(model, "splitRecord", [
            "recordId": stay.id.uuidString, "splitAt": "11:00",
            "firstTitle": "오전 업무", "firstCategoryId": "work",
            "secondTitle": "점심 식사", "secondCategoryId": "eating",
        ], store: store)
        XCTAssertNil(split.reason)
        XCTAssertEqual(model.snapshot.actuals.count, 2)
        XCTAssertEqual(model.snapshot.actuals[0].title, "오전 업무")
        XCTAssertEqual(model.snapshot.actuals[0].endedAt, at(11))
        XCTAssertEqual(model.snapshot.actuals[1].title, "점심 식사")
        XCTAssertEqual(model.snapshot.actuals[1].startedAt, at(11))
        XCTAssertEqual(model.snapshot.actuals[1].endedAt, at(12))
    }

    /// TAR1215A01: AI 여행 연결 v2 — `get_trip` 지갑(`spend`)·빈 시간(`freeSlots`), `addTripItem`/`updateTripItem` 세부 칸, `addExchange`, `send_trip_plan` v2 merge·판 번호 검사.
    func testAITripV2SpendFreeSlotsExchangeDetailsAndMerge() async throws {
        let store = defaults()
        let preferences = AssistantPreferenceStore.test(store)
        let book = preferences.ledger
        let model = await bareModel()
        func runOp(_ action: String, _ extra: [String: Any]) async throws -> AssistantEditResult {
            await model.applyAssistantAction(try operation(action, extra), preferences: preferences)
        }
        let tripID = "trip-tokyo-v2"
        var seoul = Calendar(identifier: .gregorian)
        seoul.timeZone = try XCTUnwrap(TimeZone(identifier: "Asia/Seoul"))
        let day1 = try XCTUnwrap(seoul.date(from: DateComponents(year: 2026, month: 12, day: 20, hour: 12)))
        let day2 = try XCTUnwrap(seoul.date(from: DateComponents(year: 2026, month: 12, day: 21, hour: 12)))

        await model.saveTravelTrip(TravelTrip(id: tripID, title: "도쿄", startDay: "2026-12-20", endDay: "2026-12-21", countryCode: "JP", regionName: "Tokyo", currencyCode: "JPY"))
        // 아래 여행 요약과 같은 기준일에 장부를 만든다. 실행일에 따라 귀국 정산이 발생하면 안 된다.
        let ledgerTrip = LedgerTrip(id: tripID, name: "시험 여행", start: day1, end: day2, budgetKRW: 1_000_000)
        await book.saveTrip(ledgerTrip, now: day1, calendar: seoul)
        XCTAssertFalse(book.tripEntries(tripID).contains { $0.transfer?.kind == .settlement })

        // 1) addExchange 명령으로 환전 기록 적재
        let exResult = try await runOp("addExchange", ["currency": "JPY", "amount": 40_000, "krwPerUnit": 10, "date": "2026-12-19"])
        XCTAssertNil(exResult.reason)
        XCTAssertEqual(book.exchanges.count, 1)
        XCTAssertEqual(book.exchanges.first?.amount, 40_000)

        // 2) addTripItem + updateTripItem에 이동 수단·분·예상 지출 반영
        let added = try await runOp("addTripItem", [
            "tripId": tripID, "title": "점심 라멘",
            "start": "2026-12-20T12:00+09:00", "end": "2026-12-20T13:00+09:00",
            "kind": "meal", "mode": "subway", "minutes": 25, "plannedSpendKRW": 15_000,
        ])
        XCTAssertNil(added.reason)
        let createdItem = try XCTUnwrap(model.snapshot.settings.travelTripItems?.first { $0.tripID == tripID })
        XCTAssertEqual(createdItem.travelMode, "subway")
        XCTAssertEqual(createdItem.travelMinutes, 25)
        XCTAssertEqual(createdItem.plannedSpendKRW, 15_000)

        let updated = try await runOp("updateTripItem", [
            "tripId": tripID, "itemId": createdItem.itemID,
            "mode": "walk", "minutes": 10, "plannedSpendKRW": 20_000,
        ])
        XCTAssertNil(updated.reason)
        let editedItem = try XCTUnwrap(model.snapshot.settings.travelTripItems?.first { $0.itemID == createdItem.itemID })
        XCTAssertEqual(editedItem.travelMode, "walk")
        XCTAssertEqual(editedItem.travelMinutes, 10)
        XCTAssertEqual(editedItem.plannedSpendKRW, 20_000)

        // 3) get_trip의 spend(지갑 요약) + freeSlots(08:00~22:00 중 60분 이상 빈 시간) 확인
        let plans = AssistantTripPlans.make(
            trips: model.snapshot.settings.travelTrips ?? [],
            items: model.snapshot.settings.travelTripItems ?? [],
            today: "2026-12-20",
            ledgerTrips: book.trips, entries: book.entries,
            exchanges: book.exchanges, exchangeSales: book.exchangeSales,
            calendar: seoul, mask: { text, limit in String(text.prefix(limit)) }
        )
        let plan = try XCTUnwrap(plans.first { $0.tripId == tripID })
        XCTAssertEqual(plan.spend?.budgetKRW, 1_000_000)
        XCTAssertEqual(plan.spend?.cardRemainingKRW, 600_000)
        XCTAssertEqual(plan.spend?.pockets?.first?.currency, "JPY")
        XCTAssertEqual(plan.spend?.pockets?.first?.remainingCash, 40_000)
        // 12/20은 12:00~13:00이 차 있으므로 08:00~12:00(240분), 13:00~22:00(540분), 12/21은 08:00~22:00(840분)이 빈 시간.
        XCTAssertEqual(plan.freeSlots?.count, 3)
        XCTAssertEqual(plan.freeSlots?.first?.minutes, 240)

        // 4) send_trip_plan v2: baseRevision 불일치 시 거절, 일치하면 merge로 기존 일정 보존 + 새 일정 합치기
        let staleJSON = """
        {"format":"bokki-trip","version":2,"tripId":"\(tripID)","title":"도쿄","mode":"merge","baseRevision":"wrong-rev","items":[{"id":"ai-dinner","type":"meal","title":"저녁","start":"2026-12-20T18:00+09:00","end":"2026-12-20T19:30+09:00","plannedSpendKRW":40000}]}
        """
        guard case .success(let stalePlan) = TripImportParser.parse(staleJSON) else { return XCTFail("parse v2 failed") }
        XCTAssertEqual(stalePlan.mode, .merge)
        let staleApplied = await model.applyTripImport(stalePlan)
        XCTAssertFalse(staleApplied, "판 번호가 다르면 거절한다")

        let goodJSON = staleJSON.replacingOccurrences(of: "wrong-rev", with: plan.revision)
        guard case .success(let goodPlan) = TripImportParser.parse(goodJSON) else { return XCTFail("parse v2 failed") }
        let merged = await model.applyTripImport(goodPlan)
        XCTAssertTrue(merged)
        let allItems = (model.snapshot.settings.travelTripItems ?? []).filter { $0.tripID == tripID }
        XCTAssertEqual(allItems.count, 2, "merge는 기존 일정을 지우지 않고 새 일정만 합친다")
        XCTAssertEqual(allItems.first { $0.itemID == "ai-dinner" }?.plannedSpendKRW, 40_000)
    }

    /// TAR1215A02: AI 여행 연결 v2 나머지 — `updateTrip` 여행지·통화, `confirmTripItem`, `addExpense` `itemId`, `modeDiffers`·`unlinkedExpenses`, 여행 AI 확인 목록 4종.
    func testAITripV2RemainderCompareConfirmUpdateExpenseAndTasks() async throws {
        let store = defaults()
        let preferences = AssistantPreferenceStore.test(store)
        let book = preferences.ledger
        let model = await bareModel()
        func runOp(_ action: String, _ extra: [String: Any]) async throws -> AssistantEditResult {
            await model.applyAssistantAction(try operation(action, extra), preferences: preferences)
        }
        let tripID = "trip-v2-rem"
        var seoul = Calendar(identifier: .gregorian)
        seoul.timeZone = try XCTUnwrap(TimeZone(identifier: "Asia/Seoul"))
        let day1 = try XCTUnwrap(seoul.date(from: DateComponents(year: 2026, month: 12, day: 20, hour: 12)))
        let day2 = try XCTUnwrap(seoul.date(from: DateComponents(year: 2026, month: 12, day: 21, hour: 12)))
        await model.saveTravelTrip(TravelTrip(id: tripID, title: "가상 여행", startDay: "2026-12-20", endDay: "2026-12-21"))
        await book.saveTrip(LedgerTrip(id: tripID, name: "가상 여행", start: day1, end: day2, budgetKRW: 500_000))

        // 1) updateTrip으로 여행지(countryCode·regionName)·통화(currency) 변경
        let upTrip = try await run(model, "updateTrip", [
            "tripId": tripID, "countryCode": "JP", "regionName": "가상 도시", "currency": "JPY",
        ], store: store)
        XCTAssertNil(upTrip.reason)
        let savedTrip = try XCTUnwrap(model.snapshot.settings.travelTrips?.first { $0.id == tripID })
        XCTAssertEqual(savedTrip.countryCode, "JP")
        XCTAssertEqual(savedTrip.regionName, "가상 도시")
        XCTAssertEqual(savedTrip.currencyCode, "JPY")

        // 2) 일정 추가 + confirmTripItem (booked 보존하며 visited → skipped → clear)
        let addRes = try await runOp("addTripItem", [
            "tripId": tripID, "title": "가상 박물관",
            "start": "2026-12-20T10:00+09:00", "end": "2026-12-20T12:00+09:00",
            "kind": "sight", "status": "booked", "mode": "subway", "minutes": 20,
        ])
        XCTAssertNil(addRes.reason)
        let item = try XCTUnwrap(model.snapshot.settings.travelTripItems?.first { $0.tripID == tripID })

        let visited = try await runOp("confirmTripItem", ["tripId": tripID, "itemId": item.itemID, "decision": "visited"])
        XCTAssertNil(visited.reason)
        XCTAssertEqual(model.snapshot.settings.travelTripItems?.first { $0.itemID == item.itemID }?.status, "visited/booked")
        let cleared = try await runOp("confirmTripItem", ["tripId": tripID, "itemId": item.itemID, "decision": "clear"])
        XCTAssertNil(cleared.reason)
        XCTAssertEqual(model.snapshot.settings.travelTripItems?.first { $0.itemID == item.itemID }?.status, "booked")

        // 3) addExpense itemId: 일정 시간 밖(16:00)이어도 itemId로 묶이고, 안 묶인 지출(18:00)은 unlinkedExpenses에 남는다.
        let linkedCmd = try batch([command("e-link", "addExpense", [
            "amount": 15_000, "currency": "KRW", "title": "입장권", "date": "2026-12-20", "time": "16:00", "tripId": tripID, "itemId": item.itemID,
        ])])
        let linkedEntry = try XCTUnwrap(linkedCmd.commands.first?.action)
        let linkedApply = await model.applyAssistantAction(linkedEntry, preferences: preferences)
        XCTAssertNil(linkedApply.reason)

        let unlinkedCmd = try batch([command("e-free", "addExpense", [
            "amount": 8_000, "currency": "KRW", "title": "길거리 간식", "date": "2026-12-20", "time": "18:00", "tripId": tripID,
        ])])
        let unlinkedApply = await model.applyAssistantAction(try XCTUnwrap(unlinkedCmd.commands.first?.action), preferences: preferences)
        XCTAssertNil(unlinkedApply.reason)

        let tripItems = model.snapshot.settings.travelTripItems ?? []
        let spentByItem = TravelPlanSpend.byItem(items: tripItems, tripID: tripID, entries: book.entries)
        XCTAssertEqual(spentByItem[item.itemID], 15_000)
        let unlinkedList = TravelPlanSpend.unlinkedEntries(items: tripItems, tripID: tripID, entries: book.entries)
        XCTAssertEqual(unlinkedList.map(\.title), ["길거리 간식"])

        // 4) modeDiffers: 계획은 subway인데 실제 이동이 walking이면 modeDiffers에 잡힌다.
        let actualWalk = TravelSegment(
            mode: .walking,
            span: TimeSpan(start: item.start.addingTimeInterval(-15 * 60), end: item.start.addingTimeInterval(5 * 60)),
            distanceMeters: 800, confidence: .high, evidence: []
        )
        let differs = AssistantTripPlans.modeDiffers(items: tripItems, travel: [actualWalk])
        XCTAssertTrue(differs.contains(AssistantTripPlans.resultKey(tripID, item.itemID)))

        // 5) AssistantTripPlans + AITaskProducer.tripCandidates 4종 모두 생성
        let plans = AssistantTripPlans.make(
            trips: model.snapshot.settings.travelTrips ?? [],
            items: tripItems,
            today: "2026-12-20",
            results: [AssistantTripPlans.resultKey(tripID, item.itemID): "late"],
            modeDiffers: differs,
            ledgerTrips: book.trips, entries: book.entries,
            calendar: seoul, mask: { text, limit in String(text.prefix(limit)) }
        )
        let plan = try XCTUnwrap(plans.first { $0.tripId == tripID })
        XCTAssertEqual(plan.items.first?.modeDiffers, true)
        XCTAssertEqual(plan.unlinkedExpenses?.map(\.title), ["길거리 간식"])

        let tasks = AITaskProducer.tripCandidates(
            plans: plans, trips: model.snapshot.settings.travelTrips ?? [],
            rainyDatesByTrip: [tripID: ["2026-12-20"]],
            today: "2026-12-20", language: .korean
        )
        let kinds = Set(tasks.map(\.kind))
        XCTAssertTrue(kinds.contains(.tripGap))
        XCTAssertTrue(kinds.contains(.tripMismatch))
        XCTAssertTrue(kinds.contains(.tripExpenseUnlinked))
        XCTAssertTrue(kinds.contains(.tripWeatherSwap))
    }
}
