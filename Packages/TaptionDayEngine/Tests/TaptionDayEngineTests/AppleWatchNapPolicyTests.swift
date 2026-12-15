import Foundation
import XCTest
import TaptionPlanCore
import TaptionPlanStore
import TaptionWatchSync
import TaptionTransit
@testable import TaptionDayEngine

/// 낮잠은 Apple Watch가 잰 낮 수면만이다(RIG1103A02).
final class AppleWatchNapPolicyTests: XCTestCase {
    private let calendar = Calendar.autoupdatingCurrent
    private let hour: TimeInterval = 3_600

    private var day: Date {
        calendar.startOfDay(for: Date(timeIntervalSince1970: 1_790_000_000))
    }

    private var daySpan: TimeSpan {
        TimeSpan(start: day, end: day.addingTimeInterval(24 * hour))
    }

    private func watch(_ from: Double, _ to: Double) -> SleepSegment {
        SleepSegment(
            stage: .core,
            span: TimeSpan(start: day.addingTimeInterval(from * hour), end: day.addingTimeInterval(to * hour)),
            sourceName: "Apple Watch",
            deviceName: "Apple Watch"
        )
    }

    private func iPhone(_ from: Double, _ to: Double) -> SleepSegment {
        SleepSegment(
            stage: .asleepUnspecified,
            span: TimeSpan(start: day.addingTimeInterval(from * hour), end: day.addingTimeInterval(to * hour)),
            sourceName: "iPhone",
            sourceBundleIdentifier: "com.apple.Health"
        )
    }

    private func sessions(_ segments: [SleepSegment]) -> [SleepSession] {
        SleepAnalysisEngine().sessions(from: segments)
    }

    private func healthActual(_ session: SleepSession) -> ActualRecord {
        ActualRecord(
            id: session.id, planID: nil, title: "수면", categoryID: "sleep",
            startedAt: session.span.start, endedAt: session.span.end,
            source: session.isAppleWatchConfirmed ? .appleWatch : .healthKit,
            behavior: "sleep", evidence: ["HealthKit 수면 기록"], modelVersion: "healthkit-sleep-v1"
        )
    }

    func testWatchDaytimeSleepBecomesNapWithProvenance() throws {
        let all = sessions([watch(0, 7), watch(14, 15)])
        XCTAssertEqual(all.count, 2)
        let labeled = AppleWatchNapPolicy.labeling(all.map(healthActual), sessions: all, inside: daySpan, calendar: calendar)
        let nap = try XCTUnwrap(labeled.first { $0.id == all[1].id })
        XCTAssertEqual(nap.title, "낮잠")
        XCTAssertEqual(nap.behavior, "nap")
        XCTAssertEqual(nap.categoryID, "sleep")
        XCTAssertEqual(nap.source, .appleWatch)
        XCTAssertTrue(nap.evidence.contains(AppleWatchNapPolicy.evidence))
        XCTAssertTrue(nap.evidence.contains("HealthKit 수면 기록"), "원래 근거는 남는다")
        XCTAssertEqual(nap.modelVersion, "healthkit-sleep-v1", "HealthKit 원본 버전은 그대로")
        XCTAssertEqual(nap.startedAt, all[1].span.start)
        XCTAssertEqual(nap.endedAt, all[1].span.end)
        XCTAssertNotNil(RecordClassificationCatalog.options.first { $0.categoryID == "sleep" && $0.behavior == nap.behavior })
        XCTAssertEqual(RecordAnalysisCategoryPolicy.categoryID(for: nap), "sleep", "낮잠도 수면으로 분석한다")
    }

    func testNightSleepIsUnchanged() throws {
        let all = sessions([watch(0, 7), watch(14, 15)])
        let night = healthActual(all[0])
        let labeled = AppleWatchNapPolicy.labeling([night], sessions: all, inside: daySpan, calendar: calendar)
        XCTAssertEqual(labeled, [night])
        XCTAssertFalse(AppleWatchNapPolicy.isNap(all[0], among: all, calendar: calendar))
    }

    func testIPhoneOnlyDaytimeSleepIsNotNap() {
        let all = sessions([watch(0, 7), iPhone(14, 15)])
        XCTAssertFalse(AppleWatchNapPolicy.isNap(all[1], among: all, calendar: calendar))
        let actual = healthActual(all[1])
        XCTAssertEqual(AppleWatchNapPolicy.labeling([actual], sessions: all, inside: daySpan, calendar: calendar), [actual])
    }

    func testPhoneStillnessRecordIsNeverNap() {
        let all = sessions([watch(0, 7), watch(14, 15)])
        // 휴대폰 정지로 만든 자동 수면은 같은 시간에 워치 낮잠이 있어도 바꾸지 않는다.
        let stillness = ActualRecord(
            planID: nil, title: "수면", categoryID: "sleep",
            startedAt: all[1].span.start, endedAt: all[1].span.end,
            source: .motion, behavior: "sleep", modelVersion: "classifier-v1/sleep"
        )
        XCTAssertEqual(AppleWatchNapPolicy.labeling([stillness], sessions: all, inside: daySpan, calendar: calendar), [stillness])
    }

    func testUserEnteredWatchSampleAndLongDaySleepAreNotNaps() {
        var entered = watch(14, 15)
        entered.isUserEntered = true
        let manual = sessions([watch(0, 7), entered])
        XCTAssertFalse(AppleWatchNapPolicy.isNap(manual[1], among: manual, calendar: calendar))
        let long = sessions([watch(0, 7), watch(12, 16.5)])
        XCTAssertFalse(AppleWatchNapPolicy.isNap(long[1], among: long, calendar: calendar), "4시간보다 길면 낮잠이 아니다")
        let evening = sessions([watch(0, 7), watch(20.5, 22)])
        XCTAssertFalse(AppleWatchNapPolicy.isNap(evening[1], among: evening, calendar: calendar), "21시를 넘기면 낮잠이 아니다")
    }

    func testLateMorningSleepWithoutNightSessionIsMainSleep() {
        // 밤에 워치를 차지 않았다면 오전 잠이 그 밤의 본 수면이다.
        let all = sessions([watch(10, 11.5)])
        XCTAssertFalse(AppleWatchNapPolicy.isNap(all[0], among: all, calendar: calendar))
        let withNight = sessions([watch(0, 7), watch(10, 11.5)])
        XCTAssertTrue(AppleWatchNapPolicy.isNap(withNight[1], among: withNight, calendar: calendar))
    }

    func testUserEditedRecordIsUntouched() {
        let all = sessions([watch(0, 7), watch(14, 15)])
        var edited = healthActual(all[1])
        edited.title = "독서"
        edited.categoryID = "sleep"
        edited.manuallyCorrected = true
        XCTAssertEqual(AppleWatchNapPolicy.labeling([edited], sessions: all, inside: daySpan, calendar: calendar), [edited])
    }

    func testNapReturnsToSleepWhenRuleNoLongerMatches() throws {
        let napSessions = sessions([watch(0, 7), watch(14, 15)])
        let nap = try XCTUnwrap(AppleWatchNapPolicy.labeling(
            [healthActual(napSessions[1])], sessions: napSessions, inside: daySpan, calendar: calendar
        ).first)
        XCTAssertEqual(nap.behavior, "nap")
        // 밤 세션 없이 오전 잠만 남으면 그날의 본 수면이므로 다시 수면이 된다.
        var morning = napSessions[1]
        morning.span = TimeSpan(start: day.addingTimeInterval(10 * hour), end: day.addingTimeInterval(11 * hour))
        let reverted = try XCTUnwrap(AppleWatchNapPolicy.labeling([nap], sessions: [morning], inside: daySpan, calendar: calendar).first)
        XCTAssertEqual(reverted.title, "수면")
        XCTAssertEqual(reverted.behavior, "sleep")
        XCTAssertFalse(reverted.evidence.contains(AppleWatchNapPolicy.evidence))
    }

    /// 수면 반영 경로(`SleepActualReconciliationEngine`)가 워치 낮 수면을 낮잠으로 만든다.
    func testSleepReconciliationCreatesNapFromWatchSession() throws {
        let all = sessions([watch(0, 7), watch(14, 15)])
        let result = SleepActualReconciliationEngine.applying(
            [], sessions: all, inside: daySpan, asOf: daySpan.end
        )
        XCTAssertEqual(result.count, 2)
        XCTAssertEqual(result.map(\.title), ["수면", "낮잠"])
        XCTAssertEqual(result.map(\.behavior), ["sleep", "nap"])
    }

    /// 휴대폰 수면은 낮잠과 같은 낮 창 규칙을 따른다: 저녁 18:44–20:09 정지는 버리고 밤 수면은 남긴다(ALG1102A01, AE321FD9 모양).
    func testPhoneOnlySleepInsideDaytimeWindowIsRejected() {
        let eveningStart = day.addingTimeInterval(18 * hour + 39 * 60)
        func darkRun(from start: Date, minutes: Int) -> [SensorReading] {
            stride(from: 0, through: minutes, by: 5).map { minute in
                SensorReading(timestamp: start.addingTimeInterval(Double(minute) * 60), motion: .stationary, motionConfidence: .high,
                              stepCount: 0, powerState: .unplugged, screenBrightness: 0.1, screenIsOn: false)
            }
        }
        let wake = (0...5).map { index in
            SensorReading(timestamp: eveningStart.addingTimeInterval(Double(110 + index * 5) * 60), motion: .walking, motionConfidence: .high,
                          stepCount: 40 * (index + 1), screenBrightness: 0.8, screenIsOn: true)
        }
        let nightStart = day.addingTimeInterval(23 * hour)
        let readings = darkRun(from: eveningStart, minutes: 90) + wake + darkRun(from: nightStart, minutes: 180)
        let span = TimeSpan(start: day.addingTimeInterval(18 * hour), end: day.addingTimeInterval(36 * hour))
        let records = PhoneSleepFusion.records(readings: readings, actuals: [], inside: span, nominalMaximumSampleGap: 20 * 60, asOf: span.end)
        XCTAssertFalse(records.isEmpty)
        XCTAssertTrue(records.allSatisfy { $0.startedAt >= nightStart }, "낮 창 안 휴대폰 정지는 수면이 아니다")
        XCTAssertFalse(PhoneSleepWakeEngine.records(readings: readings, actuals: [], inside: span, watchAvailable: false,
                                                    maximumSampleGap: 20 * 60, asOf: span.end)
            .allSatisfy { $0.startedAt >= nightStart }, "감지기 자체는 후보를 낸다(거르기는 SleepFusion 한 곳)")
    }

    /// 건강 갱신으로 워치 수면이 들어오면 겹치는 휴대폰 수면은 빠지고 사용자 기록은 남는다.
    func testSleepReconciliationDropsOverlappingPhoneSleepButKeepsUserRecords() {
        let all = sessions([watch(0, 7)])
        let phone = ActualRecord(planID: nil, title: "수면", categoryID: "sleep", startedAt: day.addingTimeInterval(-hour),
                                 endedAt: day.addingTimeInterval(2 * hour), source: .motion, behavior: "iphone-sleep",
                                 modelVersion: AutomaticModelVersion.phoneSleep)
        var edited = phone
        edited.id = UUID()
        edited.manuallyCorrected = true
        let result = SleepActualReconciliationEngine.applying([phone, edited], sessions: all, inside: daySpan, asOf: daySpan.end)
        XCTAssertFalse(result.contains { $0.id == phone.id })
        XCTAssertTrue(result.contains { $0.id == edited.id })
        XCTAssertTrue(result.contains { $0.source == .appleWatch && $0.categoryID == "sleep" })
    }

    /// REV1117A03: HealthKit 수면과 1분만 겹친 자동 기록은 잘린 나머지가 원래 ID를 유지하므로 coveredAutomaticIDs에서 제외해 수동 교정을 보존하고,
    /// 수면이 기록 전체를 완전히 덮을 때만 coveredAutomaticIDs에 포함한다.
    func testPartialSleepOverlapPreservesManualCorrectionWhileFullCoverMarksCovered() {
        let all = sessions([watch(1, 7)])
        let partial = ActualRecord(
            planID: nil,
            title: "활동",
            categoryID: "activity",
            startedAt: day.addingTimeInterval(0),
            endedAt: day.addingTimeInterval(hour + 60),
            source: .motion,
            behavior: "walking",
            modelVersion: "classifier-v1"
        )
        let fullyCovered = ActualRecord(
            planID: nil,
            title: "활동",
            categoryID: "activity",
            startedAt: day.addingTimeInterval(2 * hour),
            endedAt: day.addingTimeInterval(3 * hour),
            source: .motion,
            behavior: "stationary",
            modelVersion: "classifier-v1"
        )
        let covered = SleepActualReconciliationEngine.coveredAutomaticIDs(
            in: [partial, fullyCovered],
            by: all,
            inside: daySpan,
            asOf: daySpan.end
        )
        XCTAssertFalse(covered.contains(partial.id), "1분 부분 겹침은 수동 교정을 지우지 않는다")
        XCTAssertTrue(covered.contains(fullyCovered.id), "완전히 덮인 기록만 covered로 본다")
    }
}
