import TaptionPlanStore
import XCTest
@testable import TaptionPlan

/// RTA1120A01: 앱 전면 실시간 반영(끔/3초/1초) 값·반복·편집 보호·실패 표시·계획 카드.
@MainActor
final class AssistantLiveSyncTests: XCTestCase {
    private func defaults() -> UserDefaults {
        let name = "live-sync-\(UUID().uuidString)"
        let d = UserDefaults(suiteName: name)!
        addTeardownBlock { d.removePersistentDomain(forName: name) }
        return d
    }

    private final class Counter { var commands = 0, plans = 0, lights: [Bool] = []; var failed = false }

    private func hooks(_ c: Counter) -> AssistantLiveSync.Hooks {
        .init(commands: { light, _ in c.commands += 1; c.lights.append(light) }, plan: { c.plans += 1 }, failed: { c.failed })
    }

    func testIntervalsFollowModeLowPowerAndHeat() {
        typealias S = AssistantLiveSync
        XCTAssertEqual(S.interval(mode: .three, lowPower: false, thermal: .nominal), 3)
        XCTAssertEqual(S.interval(mode: .one, lowPower: false, thermal: .nominal), 1)
        XCTAssertEqual(S.interval(mode: .one, lowPower: true, thermal: .nominal), 3, "저전력에서 1초는 3초")
        XCTAssertEqual(S.interval(mode: .one, lowPower: false, thermal: .serious), 10)
        XCTAssertEqual(S.interval(mode: .three, lowPower: false, thermal: .critical), 10)
        XCTAssertEqual(S.interval(mode: .off, lowPower: false, thermal: .nominal), AssistantCommandPolling.idleInterval)
    }

    func testDefaultIsThreeSecondsAndOneSecondFallsBackAfterThirtyMinutes() {
        let d = defaults(), t0 = Date(timeIntervalSinceReferenceDate: 1_000_000)
        XCTAssertEqual(AssistantLiveSync.mode(defaults: d, now: t0), .three)
        AssistantLiveSync.setMode(.one, defaults: d, now: t0)
        XCTAssertEqual(AssistantLiveSync.mode(defaults: d, now: t0.addingTimeInterval(29 * 60)), .one)
        XCTAssertEqual(AssistantLiveSync.mode(defaults: d, now: t0.addingTimeInterval(31 * 60)), .three)
        XCTAssertEqual(AssistantLiveSync.mode(defaults: d, now: t0), .three, "돌아온 값이 저장된다")
        AssistantLiveSync.setMode(.off, defaults: d)
        XCTAssertEqual(AssistantLiveSync.mode(defaults: d), .off)
    }

    /// SET1204A01: 간격 고르기를 숨긴 뒤 예전 선택(끔·실시간 끔)은 한 번만 기본으로 되돌린다.
    func testHiddenChoicesResetOnce() {
        let d = defaults()
        AssistantLiveSync.setMode(.off, defaults: d)
        AssistantRealtime.setEnabled(false, defaults: d)
        AssistantLiveSync.resetHiddenChoices(defaults: d)
        XCTAssertEqual(AssistantLiveSync.mode(defaults: d), .three)
        XCTAssertTrue(AssistantRealtime.isEnabled(defaults: d))
        AssistantLiveSync.setMode(.off, defaults: d)
        AssistantLiveSync.resetHiddenChoices(defaults: d)
        XCTAssertEqual(AssistantLiveSync.mode(defaults: d), .off, "두 번째는 건드리지 않는다")
    }

    func testLoopDoesNotRefreshWhenSceneIsNotActive() async {
        var calls = 0
        await AssistantLiveSync.runLoop(isActive: { false }, interval: { 1 }, wait: { _ in }, refresh: { calls += 1 })
        XCTAssertEqual(calls, 0)
    }

    func testLoopWaitsTheIntervalBeforeEachRefreshAndStopsWhenInactive() async {
        var waits: [TimeInterval] = [], calls = 0, active = true
        await AssistantLiveSync.runLoop(isActive: { active }, interval: { 3 }, wait: { waits.append($0) }, refresh: { calls += 1; if calls == 3 { active = false } })
        XCTAssertEqual(calls, 3)
        XCTAssertEqual(waits, [3, 3, 3, 3])
    }

    func testShortRefreshKeepsHeavyChoresOnTheFiveMinutePath() async {
        let sync = AssistantLiveSync(), c = Counter(), t0 = Date(timeIntervalSinceReferenceDate: 2_000_000)
        await sync.refresh(reason: .poll, language: .current, hooks: hooks(c), now: t0)
        await sync.refresh(reason: .poll, language: .current, hooks: hooks(c), now: t0.addingTimeInterval(3))
        await sync.refresh(reason: .poll, language: .current, hooks: hooks(c), now: t0.addingTimeInterval(6))
        XCTAssertEqual(c.lights, [false, true, true], "처음 한 번만 무거운 곁일, 이후 3초 확인은 가볍게")
        await sync.refresh(reason: .poll, language: .current, hooks: hooks(c), now: t0.addingTimeInterval(301))
        XCTAssertEqual(c.lights.last, false, "5분이 지나면 다시 무거운 곁일")
    }

    func testTripEditProtectionSurvivesRelaunchUntilOriginalDeadline() {
        let store = defaults(), now = Date()
        let item = TravelTripItem(tripID: "test", itemID: "item", kind: "meal", title: "시험", start: now, end: now.addingTimeInterval(60), startOffsetSeconds: 0, endOffsetSeconds: 0, planID: nil)
        AssistantLiveSync(editStore: store).noteItemChange(item, now: now)
        let later = now.addingTimeInterval(299)
        let restored = AssistantLiveSync(editStore: store, now: later)
        XCTAssertEqual(restored.protection(for: .deleteTrip(tripID: "test"), plans: [], now: later), .confirm)
        XCTAssertEqual(AssistantLiveSync(editStore: defaults()).protection(for: .deleteTrip(tripID: "test"), plans: []), .allow)
        let expired = AssistantLiveSync(editStore: store, now: now.addingTimeInterval(300))
        XCTAssertEqual(expired.protection(for: .deleteTrip(tripID: "test"), plans: [], now: now), .allow)
    }

    func testItemEditingAndRecentSaveBoundary() {
        let sync = AssistantLiveSync(), now = Date(), a = UUID(), b = UUID()
        let item = TravelTripItem(tripID: "t", itemID: "i", kind: "meal", title: "시험", start: now, end: now.addingTimeInterval(60), startOffsetSeconds: 0, endOffsetSeconds: 0, planID: nil)
        sync.beginItemEdit(a, item: item)
        sync.beginItemEdit(b, item: item)
        sync.deferForEdit()
        sync.endItemEdit(a)
        XCTAssertFalse(sync.retryAfterEdit)
        XCTAssertEqual(sync.protection(for: .deleteTrip(tripID: "t"), plans: []), .wait)
        XCTAssertEqual(sync.protection(for: .deleteTrip(tripID: "other"), plans: []), .allow)
        sync.noteItemChange(item, now: now)
        sync.endItemEdit(b)
        XCTAssertTrue(sync.retryAfterEdit)
        XCTAssertEqual(sync.protection(for: .deleteTrip(tripID: "t"), plans: [], now: now.addingTimeInterval(299)), .confirm)
        XCTAssertEqual(sync.protection(for: .deleteTrip(tripID: "t"), plans: [], now: now.addingTimeInterval(300)), .allow)
    }

    func testRefreshDefersWhileEditingThenApplies() async {
        let sync = AssistantLiveSync(), c = Counter()
        let sheet = UUID()
        sync.beginEditing(sheet)
        for reason in [AssistantLiveSync.Reason.poll, .push, .socket, .manual] {
            await sync.refresh(reason: reason, language: .current, hooks: hooks(c))
        }
        XCTAssertEqual(sync.refreshSequence, 0)
        XCTAssertEqual(c.commands, 0, "편집 중에는 반영하지 않고 서버 큐에 둔다")
        sync.endEditing(sheet)
        XCTAssertTrue(sync.retryAfterEdit)
        await sync.refresh(reason: .socket, language: .current, hooks: hooks(c))
        XCTAssertFalse(sync.retryAfterEdit)
        XCTAssertEqual(c.commands, 1)
        XCTAssertEqual(sync.refreshSequence, 1)
    }

    func testASheetThatAppearsTwiceStillEndsEditing() async {
        let sync = AssistantLiveSync(), c = Counter(), first = UUID(), second = UUID()
        sync.beginEditing(first)
        sync.beginEditing(first)
        sync.endEditing(first)
        sync.endEditing(second)
        XCTAssertEqual(sync.editing, 0)
        sync.beginEditing(second)
        sync.endEditing(first)
        await sync.refresh(reason: .poll, language: .current, hooks: hooks(c))
        XCTAssertEqual(c.commands, 0, "다른 시트의 짝 없는 닫힘이 편집 중 표시를 지우지 않는다")
    }

    func testRepeatedFailuresSlowPollingUntilOneSucceeds() {
        XCTAssertEqual(AssistantLiveSync.backedOff(3, failures: 2), 3)
        XCTAssertEqual(AssistantLiveSync.backedOff(3, failures: 3), 6)
        XCTAssertEqual(AssistantLiveSync.backedOff(3, failures: 5), 24)
        XCTAssertEqual(AssistantLiveSync.backedOff(3, failures: 500), AssistantCommandPolling.idleInterval)
        XCTAssertEqual(AssistantLiveSync.backedOff(AssistantCommandPolling.idleInterval, failures: 9), AssistantCommandPolling.idleInterval)
        let sync = AssistantLiveSync()
        for _ in 0..<4 { sync.record(failed: true, language: .current, now: .now) }
        XCTAssertEqual(AssistantLiveSync.liveInterval(realtimeConnected: false, mode: .three, failures: sync.failures),
                       AssistantLiveSync.backedOff(AssistantLiveSync.interval(mode: .three, lowPower: ProcessInfo.processInfo.isLowPowerModeEnabled,
                                                                              thermal: ProcessInfo.processInfo.thermalState), failures: 4))
        sync.record(failed: false, language: .current, now: .now)
        XCTAssertEqual(sync.failures, 0)
        AssistantInbox.current.show(nil)
    }

    func testPlanIsCheckedOnlyWhileTravelScreenIsOpen() async {
        let sync = AssistantLiveSync(), c = Counter()
        await sync.refresh(reason: .poll, language: .current, hooks: hooks(c))
        XCTAssertEqual(c.plans, 0)
        let screen = UUID()
        sync.hold("travel", screen)
        await sync.refresh(reason: .poll, language: .current, hooks: hooks(c))
        XCTAssertEqual(c.plans, 1)
        sync.release("travel", screen)
        await sync.refresh(reason: .poll, language: .current, hooks: hooks(c))
        XCTAssertEqual(c.plans, 1)
    }

    func testNewPlanBecomesCardOnceAndSameHashIsNotShownAgain() {
        let sync = AssistantLiveSync(), d = defaults()
        sync.offer(plan: "{\"a\":1}", defaults: d)
        XCTAssertEqual(sync.pendingPlan, "{\"a\":1}")
        sync.dismissPlan()
        sync.offer(plan: "{\"a\":1}", defaults: d)
        XCTAssertNil(sync.pendingPlan, "같은 내용은 다시 뜨지 않는다")
        sync.offer(plan: "{\"a\":2}", defaults: d)
        sync.acceptPlan()
        XCTAssertEqual(sync.acceptedPlan, "{\"a\":2}")
        XCTAssertNil(sync.pendingPlan)
    }

    func testFailureLineAppearsAfterThreeInARowOncePerFiveMinutes() {
        let sync = AssistantLiveSync(), t0 = Date(timeIntervalSinceReferenceDate: 3_000_000)
        AssistantInbox.current.show(nil)
        sync.record(failed: true, language: .current, now: t0)
        sync.record(failed: true, language: .current, now: t0.addingTimeInterval(3))
        XCTAssertNil(AssistantInbox.current.notice)
        sync.record(failed: true, language: .current, now: t0.addingTimeInterval(6))
        XCTAssertNotNil(AssistantInbox.current.notice)
        AssistantInbox.current.show(nil)
        sync.record(failed: true, language: .current, now: t0.addingTimeInterval(9))
        XCTAssertNil(AssistantInbox.current.notice, "5분 안에는 다시 띄우지 않는다")
        sync.record(failed: true, language: .current, now: t0.addingTimeInterval(400))
        XCTAssertNotNil(AssistantInbox.current.notice)
        sync.record(failed: false, language: .current, now: t0.addingTimeInterval(403))
        XCTAssertNil(AssistantInbox.current.notice, "성공하면 거둔다")
    }
}

/// REL1128A01: 시간대를 바꿔도 AI 일 글의 시각이 기기 시간대를 따른다.
@MainActor
final class AITaskProducerTimeZoneTests: XCTestCase {
    func testClockTextFollowsTheDeviceTimeZoneAfterItChanges() throws {
        let original = NSTimeZone.default
        defer { NSTimeZone.default = original }
        func text() throws -> String {
            let day = AssistantActivityDay(
                date: "2026-11-10", timeZone: "Asia/Seoul", summary: .init(categories: [], recordedMinutes: 0, steps: nil, plansScheduled: 0, plansCompleted: 0),
                records: [], memos: [],
                visits: [.init(place: "머문 곳", start: "2026-11-10T03:00+00:00", end: "2026-11-10T04:00+00:00", minutes: 60)])
            let found = AITaskProducer.candidates(day, language: .korean, now: Date(timeIntervalSince1970: 1_800_000_000 + 40_000_000))
            return try XCTUnwrap(found.first?.text)
        }
        NSTimeZone.default = TimeZone(identifier: "Asia/Seoul")!
        let seoul = try text()
        XCTAssertTrue(seoul.hasPrefix("12:00–13:00"), seoul)
        NSTimeZone.default = TimeZone(identifier: "Europe/London")!
        let london = try text()
        XCTAssertTrue(london.hasPrefix("03:00–04:00"), london)
    }
}
