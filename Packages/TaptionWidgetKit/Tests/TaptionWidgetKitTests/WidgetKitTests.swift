import Foundation
import XCTest
import TaptionPlanCore
import TaptionPlanStore
@testable import TaptionWidgetKit

/// 앱 `FeatureEngineTests+Widget`에서 옮긴 위젯 계산 시험(TDB1212A02). 위젯 패키지는 iOS 전용이라
/// 맥 `swift test`가 아니라 시뮬레이터 `xcodebuild test`로 돌린다.
final class WidgetKitTests: XCTestCase, UTCDateFixture {
    let hour: TimeInterval = 3_600

    func testWidgetPlaybackAlwaysKeepsAutomaticLanes() {
        let base = makeDate(2026, 8, 1, 12, 0)

        XCTAssertEqual(
            TaptionWidgetPlaybackEngine.lanes(
                for: [],
                at: base
            ),
            [.schedule, .location, .movement, .sleep, .activity, .appUsage]
        )

        let action = TaptionWidgetItem(
            id: UUID(),
            title: "여행 준비",
            categoryID: "travel",
            startsAt: base.addingTimeInterval(-30 * 60),
            endsAt: base.addingTimeInterval(30 * 60),
            status: "planned",
            isFixed: false,
            lane: .action
        )
        XCTAssertEqual(
            TaptionWidgetPlaybackEngine.lanes(
                for: [action],
                at: base
            ),
            [.schedule, .location, .movement, .sleep, .activity, .appUsage, .action]
        )
        XCTAssertEqual(
            TaptionWidgetPlaybackEngine.activeItems(
                in: .action,
                from: [action],
                at: base
            ),
            [action]
        )
    }

    func testWidgetPayloadIsAlwaysCurrentCenteredAtSixHours() {
        let now = makeDate(2026, 8, 1, 18, 0)
        var snapshot = TaptionDataSnapshot.empty
        snapshot.settings.locationEnabled = true
        snapshot.settings.permissions[.location] = .authorized
        let payload = TaptionWidgetPayloadFactory.make(
            from: snapshot,
            now: now
        )

        XCTAssertEqual(payload.displayCenterDate, now)
        XCTAssertEqual(
            payload.displayDuration,
            TaptionWidgetPlaybackEngine.defaultWindowDuration
        )
        XCTAssertEqual(
            payload.displayResolutionLabel,
            TaptionWidgetPlaybackEngine.defaultResolutionLabel
        )
        XCTAssertEqual(payload.displayDuration, 6 * hour)
        XCTAssertEqual(payload.locationTrackingEnabled, true)
        XCTAssertEqual(
            payload.locationPermissionState,
            PermissionState.authorized.rawValue
        )
        XCTAssertEqual(
            payload.sourceFingerprint,
            TaptionWidgetSyncFingerprint.make(items: payload.items)
        )

        let oldOffice = TaptionWidgetItem(
            id: UUID(),
            title: "회사",
            categoryID: "location",
            startsAt: now.addingTimeInterval(-6 * hour),
            endsAt: now.addingTimeInterval(-4 * hour),
            status: "recorded",
            isFixed: true,
            lane: .location
        )
        let currentHome = TaptionWidgetItem(
            id: UUID(),
            title: "집",
            categoryID: "location",
            startsAt: now.addingTimeInterval(-hour),
            endsAt: now.addingTimeInterval(hour),
            status: "recorded",
            isFixed: true,
            lane: .location
        )
        let oldMovement = TaptionWidgetItem(
            id: UUID(),
            title: "자가용",
            categoryID: "movement",
            startsAt: now.addingTimeInterval(-5 * hour),
            endsAt: now.addingTimeInterval(-4 * hour),
            status: "recorded",
            isFixed: true,
            lane: .movement
        )

        XCTAssertEqual(
            TaptionWidgetPlaybackEngine.visibleItems(
                in: .location,
                from: [oldOffice, currentHome, oldMovement],
                at: now
            ).map(\.title),
            ["집"]
        )
        XCTAssertTrue(
            TaptionWidgetPlaybackEngine.visibleItems(
                in: .movement,
                from: [oldOffice, currentHome, oldMovement],
                at: now
            ).isEmpty
        )
    }

    func testWidgetRejectsNewerLegacyCacheWithoutGroundTruthFingerprint() {
        let now = makeDate(2026, 8, 1, 18, 0)
        var groundTruth = TaptionWidgetPayloadFactory.make(
            from: .empty,
            now: now
        )
        groundTruth.sourceFingerprint = "ground-truth"
        var legacyCache = groundTruth
        legacyCache.generatedAt = now.addingTimeInterval(60)
        legacyCache.sourceFingerprint = nil
        legacyCache.items = [
            TaptionWidgetItem(
                id: UUID(),
                title: "회사",
                categoryID: "location",
                startsAt: now.addingTimeInterval(-hour),
                endsAt: now.addingTimeInterval(hour),
                status: "recorded",
                isFixed: true,
                lane: .location
            )
        ]

        XCTAssertEqual(
            TaptionWidgetPayloadSyncPolicy.freshest(
                groundTruth: groundTruth,
                cached: legacyCache
            ),
            groundTruth
        )

        var staleCache = groundTruth
        staleCache.generatedAt = now.addingTimeInterval(120)
        staleCache.sourceSnapshotUpdatedAt = now.addingTimeInterval(-hour)
        groundTruth.sourceSnapshotUpdatedAt = now
        XCTAssertEqual(
            TaptionWidgetPayloadSyncPolicy.freshest(
                groundTruth: groundTruth,
                cached: staleCache
            ),
            groundTruth
        )
    }

    func testWidgetGroundTruthWinsWhenFingerprintsDifferAtSameSourceRevision() {
        let now = makeDate(2026, 8, 1, 18, 0)
        var groundTruth = TaptionWidgetPayload.empty
        groundTruth.generatedAt = now
        groundTruth.sourceSnapshotUpdatedAt = now
        groundTruth.sourceFingerprint = "app-ground-truth"
        groundTruth.items = [
            TaptionWidgetItem(
                id: UUID(),
                title: "집",
                categoryID: "location",
                startsAt: now.addingTimeInterval(-hour),
                endsAt: now.addingTimeInterval(hour),
                status: "recorded",
                isFixed: true,
                lane: .location
            ),
        ]
        var cached = groundTruth
        cached.generatedAt = now.addingTimeInterval(60)
        cached.sourceFingerprint = "stale-cache"
        cached.items = []

        XCTAssertEqual(
            TaptionWidgetPayloadSyncPolicy.selectionReason(
                groundTruth: groundTruth,
                cached: cached
            ),
            .groundTruth
        )
        XCTAssertEqual(
            TaptionWidgetPayloadSyncPolicy.freshest(
                groundTruth: groundTruth,
                cached: cached
            ).items.map(\.title),
            ["집"]
        )
    }

    func testWidgetPayloadDecodesLegacyCacheWithoutSyncMetadata() throws {
        let payload = TaptionWidgetPayloadFactory.make(
            from: .empty,
            now: makeDate(2026, 8, 1, 18, 0)
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        let encoded = try encoder.encode(payload)
        var object = try XCTUnwrap(
            JSONSerialization.jsonObject(with: encoded) as? [String: Any]
        )
        object.removeValue(forKey: "sourceSnapshotUpdatedAt")
        object.removeValue(forKey: "sourceFingerprint")
        object.removeValue(forKey: "locationTrackingEnabled")
        object.removeValue(forKey: "locationPermissionState")
        let legacyData = try JSONSerialization.data(withJSONObject: object)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        let decoded = try decoder.decode(
            TaptionWidgetPayload.self,
            from: legacyData
        )

        XCTAssertNil(decoded.sourceSnapshotUpdatedAt)
        XCTAssertNil(decoded.sourceFingerprint)
        XCTAssertNil(decoded.locationTrackingEnabled)
        XCTAssertNil(decoded.locationPermissionState)
    }

    func testWidgetAutomaticallyScrollsOverflowingRowsAndReturns() {
        let reference = Date(timeIntervalSinceReferenceDate: 0)

        XCTAssertEqual(
            TaptionWidgetAutoScrollEngine.progress(
                at: reference,
                rowCount: 4
            ),
            0,
            accuracy: 0.001
        )
        XCTAssertEqual(
            TaptionWidgetAutoScrollEngine.progress(
                at: reference.addingTimeInterval(2.5),
                rowCount: 5
            ),
            0.5,
            accuracy: 0.001
        )
        XCTAssertEqual(
            TaptionWidgetAutoScrollEngine.offset(
                at: reference.addingTimeInterval(3.5),
                contentHeight: 100,
                viewportHeight: 80,
                rowCount: 5
            ),
            20,
            accuracy: 0.001
        )
        XCTAssertEqual(
            TaptionWidgetAutoScrollEngine.offset(
                at: reference.addingTimeInterval(3.5),
                contentHeight: 80,
                viewportHeight: 100,
                rowCount: 5
            ),
            0,
            accuracy: 0.001
        )
        XCTAssertEqual(
            TaptionWidgetAutoScrollEngine.progress(
                at: reference.addingTimeInterval(5.5),
                rowCount: 5
            ),
            0.5,
            accuracy: 0.001
        )
        XCTAssertEqual(
            TaptionWidgetAutoScrollEngine.progress(
                at: reference.addingTimeInterval(60),
                rowCount: 5,
                reducesMotion: true
            ),
            1,
            accuracy: 0.001
        )
    }

    func testWidgetPlaybackUsesMinuteTicksAndExactItemBoundaries() {
        let base = makeDate(2026, 8, 1, 12, 0)
        let startsAt = base.addingTimeInterval(95)
        let endsAt = base.addingTimeInterval(185)
        let movement = TaptionWidgetItem(
            id: UUID(),
            title: "자가용",
            categoryID: "movement",
            startsAt: startsAt,
            endsAt: endsAt,
            status: "recorded",
            isFixed: true,
            lane: .movement
        )
        let dates = TaptionWidgetPlaybackEngine.timelineDates(
            for: [movement],
            from: base,
            horizon: base.addingTimeInterval(5 * 60)
        )

        XCTAssertTrue(dates.contains(base.addingTimeInterval(60)))
        XCTAssertTrue(dates.contains(startsAt))
        XCTAssertTrue(dates.contains(endsAt))
        XCTAssertEqual(dates, dates.sorted())
    }

    /// A3: 갱신 예산이 바닥나도 몇 시간 동안 분 단위로 넘어가고, 다시 묻는 시각은 15분 뒤 그대로다.
    func testWidgetTimelinePlanCoversHoursWhileRefreshStaysAtFifteenMinutes() {
        let base = makeDate(2026, 8, 1, 12, 0)
        let lunch = TaptionWidgetItem(
            id: UUID(),
            title: "점심",
            categoryID: "calendar",
            startsAt: base.addingTimeInterval(3 * 3_600 + 17),
            endsAt: base.addingTimeInterval(3 * 3_600 + 3_617),
            status: "planned",
            isFixed: true,
            lane: .schedule
        )
        let plan = TaptionWidgetTimelinePlanner.plan(
            for: [lunch],
            from: base,
            reducesMotion: false
        )

        XCTAssertEqual(plan.refreshDate, base.addingTimeInterval(15 * 60))
        XCTAssertEqual(plan.entryDates.first, base)
        XCTAssertEqual(plan.entryDates.last, base.addingTimeInterval(4 * 3_600))
        XCTAssertEqual(plan.entryDates, plan.entryDates.sorted())
        XCTAssertEqual(Set(plan.entryDates).count, plan.entryDates.count)
        // 15분 뒤에도 분마다 항목이 있어 시각·현재선이 넘어간다.
        for minute in stride(from: 16, through: 240, by: 1) {
            XCTAssertTrue(
                plan.entryDates.contains(base.addingTimeInterval(TimeInterval(minute * 60))),
                "missing minute \(minute)"
            )
        }
        // 15분 밖의 일정 경계도 정확한 시각에 항목이 있다.
        XCTAssertTrue(plan.entryDates.contains(lunch.startsAt))
        // 4시간 밖은 만들지 않는다.
        XCTAssertFalse(plan.entryDates.contains(lunch.endsAt))
        // 고양이 걸음 한 바퀴(0.5초 × 40)는 그대로다.
        let walkFrames = plan.entryDates.filter {
            $0.timeIntervalSince(base).truncatingRemainder(dividingBy: 60) != 0
                && $0.timeIntervalSince(base) <= TaptionWidgetCatWalkEngine.sequenceDuration
        }
        XCTAssertEqual(walkFrames.count, TaptionWidgetCatWalkEngine.stepCount)
        XCTAssertLessThanOrEqual(plan.entryDates.count, TaptionWidgetTimelinePlanner.maxEntryCount)

        let calm = TaptionWidgetTimelinePlanner.plan(
            for: [lunch],
            from: base,
            reducesMotion: true
        )
        XCTAssertEqual(calm.entryDates.count, 241 + 1)
        XCTAssertEqual(calm.refreshDate, plan.refreshDate)
    }

    func testWidgetTimelinePlanCapsEntryCountForDenseBoundaries() {
        let base = makeDate(2026, 8, 1, 12, 0)
        let dense: [TaptionWidgetItem] = (0..<600).map { (index: Int) -> TaptionWidgetItem in
            let offset = TimeInterval(index) * 13
            return TaptionWidgetItem(
                id: UUID(),
                title: "앱",
                categoryID: "appUsage",
                startsAt: base.addingTimeInterval(offset + 7),
                endsAt: base.addingTimeInterval(offset + 11),
                status: "recorded",
                isFixed: true,
                lane: .appUsage
            )
        }
        let plan = TaptionWidgetTimelinePlanner.plan(
            for: dense,
            from: base,
            reducesMotion: false
        )

        XCTAssertEqual(plan.entryDates.count, TaptionWidgetTimelinePlanner.maxEntryCount)
        XCTAssertEqual(plan.entryDates.first, base)
        XCTAssertEqual(plan.entryDates, plan.entryDates.sorted())
    }

    func testWidgetCatShowsDetailSceneOnlyWhileRestingWithAtlasCoat() {
        func scene(
            style: String = "calico",
            title: String = "요리",
            action: TaptionWidgetCatAction = .eating,
            reducesMotion: Bool = false
        ) -> TaptionHwarangPose? {
            TaptionHwarangPose.widgetScene(
                style: style,
                categoryID: "routine",
                title: title,
                action: action,
                reducesMotion: reducesMotion
            )
        }

        XCTAssertEqual(scene(), .cooking)
        XCTAssertEqual(scene(style: "white"), .cooking)
        XCTAssertEqual(scene(style: "mackerel"), .cooking)
        XCTAssertNil(scene(style: "black"))
        XCTAssertNil(scene(title: "근무"))
        XCTAssertNil(scene(action: .walking))
        XCTAssertNil(scene(action: .running))
        XCTAssertNil(scene(action: .startled))
        XCTAssertEqual(scene(action: .walking, reducesMotion: true), .cooking)

        // 20초 주기 안에서 장면이 실제로 나오는 칸이 있어야 한다.
        let reference = Date(timeIntervalSinceReferenceDate: 0)
        let resting = (0..<TaptionWidgetCatWalkEngine.stepCount).filter { step in
            let pose = TaptionWidgetCatWalkEngine.pose(
                at: reference.addingTimeInterval(Double(step) * TaptionWidgetCatWalkEngine.defaultStepDuration),
                preferredAction: .eating
            )
            return scene(action: pose.action) != nil
        }
        XCTAssertEqual(resting, Array(20..<24) + Array(30..<34))
    }

    func testEveryCatActionHasFinitePoseAtEveryPhase() {
        let phases = Array(-3...(TaptionCatAnimationEngine.phaseCount + 3))

        for action in TaptionCatAnimationAction.allCases {
            for phase in phases {
                let motion = TaptionCatAnimationEngine.motionDetails(
                    for: action,
                    phase: phase
                )
                XCTAssertTrue(motion.tailSwing.isFinite, "\(action) \(phase)")
                XCTAssertTrue(
                    motion.headTiltDegrees.isFinite,
                    "\(action) \(phase)"
                )
                XCTAssertTrue(motion.legSwing.isFinite, "\(action) \(phase)")
                XCTAssertLessThanOrEqual(abs(motion.tailSwing), 1.01)
                XCTAssertLessThanOrEqual(abs(motion.legSwing), 1.01)
                XCTAssertLessThanOrEqual(abs(motion.headTiltDegrees), 24)

                let pose = TaptionCatAnimationEngine.pose(
                    from: action.rawValue,
                    progress: 0.5,
                    phase: phase,
                    facesLeft: false,
                    tailSwing: motion.tailSwing,
                    headTiltDegrees: motion.headTiltDegrees,
                    legSwing: motion.legSwing
                )
                XCTAssertEqual(pose.action, action)
                XCTAssertTrue((0...1).contains(pose.cycleEase))
            }
        }

        // 위젯이 도는 40스텝 시퀀스가 6프레임 주기를 빠짐없이 채운다.
        let walkPhases = (0..<40).map {
            TaptionWidgetCatWalkEngine.pose(
                at: Date(
                    timeIntervalSinceReferenceDate:
                        Double($0)
                            * TaptionWidgetCatWalkEngine.defaultStepDuration
                            + 0.01
                )
            ).legPhase
        }
        XCTAssertEqual(
            Set(walkPhases),
            Set(0..<TaptionCatAnimationEngine.phaseCount)
        )
    }

    func testCatActionVocabulariesShareRawValuesAndTolerateUnknownStored() {
        XCTAssertEqual(
            Set(TaptionWidgetCatAction.allCases.map(\.rawValue)),
            Set(TaptionCatAnimationAction.allCases.map(\.rawValue))
        )
        for action in TaptionWidgetCatAction.allCases {
            XCTAssertEqual(action.animationAction.rawValue, action.rawValue)
        }

        // 옛 저장본이나 알 수 없는 동작 이름은 기본 동작으로 떨어진다.
        XCTAssertNil(TaptionWidgetCatAction(rawValue: "zoomies"))
        XCTAssertEqual(
            TaptionCatAnimationEngine.pose(
                from: "zoomies",
                progress: 0.5,
                phase: 0,
                facesLeft: false,
                tailSwing: 0,
                headTiltDegrees: 0
            ).action,
            .walking
        )
        XCTAssertEqual(
            TaptionCatAnimationEngine.pose(
                from: "",
                progress: 2,
                phase: 0,
                facesLeft: false,
                tailSwing: 0,
                headTiltDegrees: 0
            ).progress,
            1,
            accuracy: 0.0001
        )
    }

    func testStoredSettingsKeepCatChoiceWhenActionNamesAreUnknown() throws {
        let legacy = """
        {
            "startScale": "day",
            "rememberLastScale": true,
            "catStyle": "cheese",
            "reduceMotion": true,
            "catAction": "zoomies",
            "showsPhotos": false,
            "showsPhotosInWidgets": false,
            "selectedCalendarIDs": [],
            "healthEnabled": false,
            "locationEnabled": false,
            "backgroundPreciseLocationEnabled": false,
            "weatherEnabled": false,
            "notificationsEnabled": false,
            "permissions": []
        }
        """
        let decoded = try JSONDecoder().decode(
            AppFeatureSettings.self,
            from: Data(legacy.utf8)
        )

        XCTAssertEqual(decoded.catStyle, .cheese)
        XCTAssertTrue(decoded.reduceMotion)
        XCTAssertTrue(decoded.rememberLastScale)
        XCTAssertEqual(
            decoded.sensorCollectionProfile,
            AppFeatureSettings.defaults.sensorCollectionProfile
        )
        XCTAssertEqual(
            decoded.gpsLoggingPreferences,
            GPSLoggingPreferences.standard
        )
    }

    func testCatIdleBeatBlinksAndStirsAcrossOneMinute() {
        let step = TaptionCatAnimationEngine.stepDuration
        let beats = (0..<750).map {
            TaptionCatIdleBeat.beat(
                at: Date(timeIntervalSinceReferenceDate: Double($0) * step)
            )
        }

        XCTAssertTrue(beats.allSatisfy {
            $0.eyeOpenness.isFinite
                && $0.earFlick.isFinite
                && $0.tailTip.isFinite
        })
        XCTAssertTrue(beats.allSatisfy { (0...1).contains($0.eyeOpenness) })
        XCTAssertTrue(beats.allSatisfy { abs($0.earFlick) <= 1 })
        XCTAssertTrue(beats.allSatisfy { abs($0.tailTip) <= 1 })

        let closedFrames = beats.filter { $0.eyeOpenness < 0.5 }.count
        XCTAssertGreaterThan(closedFrames, 8)
        // 눈을 감고 있는 시간이 뜨고 있는 시간을 넘으면 졸려 보인다.
        XCTAssertLessThan(Double(closedFrames) / Double(beats.count), 0.15)
        XCTAssertTrue(beats.contains { abs($0.earFlick) > 0.6 })
        XCTAssertTrue(beats.contains { $0.tailTip > 0.7 })
        XCTAssertTrue(beats.contains { $0.tailTip < -0.7 })

        // 기준일 이전 날짜에서도 나머지 연산이 음수로 새지 않는다.
        let past = (1...400).map {
            TaptionCatIdleBeat.beat(
                at: Date(timeIntervalSinceReferenceDate: Double(-$0) * step)
            )
        }
        XCTAssertTrue(past.allSatisfy { (0...1).contains($0.eyeOpenness) })
        XCTAssertTrue(past.allSatisfy { abs($0.earFlick) <= 1 })
        XCTAssertTrue(past.allSatisfy { abs($0.tailTip) <= 1 })
        XCTAssertTrue(past.contains { $0.eyeOpenness < 0.5 })

        XCTAssertEqual(
            TaptionCatIdleBeat.beat(at: Date(timeIntervalSinceReferenceDate: .nan)),
            .still
        )
    }

    /// 열린 자동 기록 막대는 위젯 타임라인 칸마다 그 시각까지 자란다(WLA1117A01).
    func testWidgetOpenAutomaticRecordBarGrowsWithTimelineEntries() throws {
        let now = makeDate(2026, 8, 1, 18, 0)
        var snapshot = TaptionDataSnapshot.empty
        snapshot.updatedAt = now
        snapshot.actuals = [
            ActualRecord(
                planID: nil,
                title: "걷기",
                categoryID: "walking",
                startedAt: now.addingTimeInterval(-10 * 60),
                source: .healthKit
            ),
        ]
        let payload = TaptionWidgetPayloadFactory.make(from: snapshot, now: now)
        let open = try XCTUnwrap(payload.items.first { $0.isOpenEnded == true })
        XCTAssertEqual(open.endsAt, now)

        let later = now.addingTimeInterval(5 * 60)
        let extended = payload.extendingOpenEndedItems(to: later)
        let grown = try XCTUnwrap(extended.items.first { $0.id == open.id })
        XCTAssertGreaterThan(grown.endsAt, later)
        XCTAssertEqual(
            TaptionWidgetPlaybackEngine.activeItems(in: open.resolvedLane, from: extended.items, at: later).map(\.id),
            [open.id]
        )

        let closed = TaptionWidgetItem(
            id: UUID(),
            title: "독서",
            categoryID: "activity",
            startsAt: now.addingTimeInterval(-3_600),
            endsAt: now.addingTimeInterval(-1_800),
            status: "recorded",
            isFixed: true,
            lane: .activity
        )
        var mixed = payload
        mixed.items.append(closed)
        XCTAssertEqual(mixed.extendingOpenEndedItems(to: later).items.last?.endsAt, closed.endsAt)
    }
}
