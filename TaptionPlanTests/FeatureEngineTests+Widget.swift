import XCTest
import UIKit
import CoreLocation
import StoreKit
import StoreKitTest
import TaptionPlanCore
@testable import TaptionPlan

extension FeatureEngineTests {
    func testCatTapRoutingAcceptsOnlyTapsInsideMarkerBounds() {
        let marker = CGPoint(x: 100, y: 200)
        XCTAssertTrue(
            MapHomeCatTapRouting.contains(
                tapPoint: CGPoint(x: 120, y: 200),
                markerPoint: marker
            )
        )
        XCTAssertFalse(
            MapHomeCatTapRouting.contains(
                tapPoint: CGPoint(x: 137, y: 200),
                markerPoint: marker
            )
        )
        // 집에 있을 때 화랑이는 아바타 원 안 오른쪽 아래에 있다(핀 좌표 = 아바타 중심).
        let catAtHome = MapHomeCatTapRouting.markerPoint(
            locationPoint: marker,
            isAtHome: true
        )
        XCTAssertGreaterThan(catAtHome.x, marker.x)
        XCTAssertGreaterThan(catAtHome.y, marker.y)
        XCTAssertLessThan(
            hypot(catAtHome.x - marker.x, catAtHome.y - marker.y),
            MapHomePlacePinLayout.avatarSize / 2,
            "화랑이는 아바타 원 안에 있어야 한다"
        )
        XCTAssertEqual(
            MapHomeCatTapRouting.markerPoint(
                locationPoint: marker,
                isAtHome: false
            ),
            CGPoint(x: 100, y: 182)
        )
    }

    func testIslandClosedSensorProjectionUsesFreshSavedSampleAndExpires() {
        let now = Date()
        let sampleDate = now.addingTimeInterval(-5)
        let walking = ActualRecord(planID: nil, title: "걷기", categoryID: "activity", startedAt: now.addingTimeInterval(-60), endedAt: sampleDate, source: .motion)
        XCTAssertEqual(TaptionCurrentActivityPolicy.categoryID(actuals: [walking], plans: [], at: now, latestSavedAt: sampleDate), "movement")
        let older = ActualRecord(planID: nil, title: "업무", categoryID: "work", startedAt: now.addingTimeInterval(-600), source: .motion)
        XCTAssertEqual(TaptionCurrentActivityPolicy.categoryID(actuals: [older, walking], plans: [], at: now, latestSavedAt: sampleDate), "movement")
        XCTAssertNil(TaptionCurrentActivityPolicy.categoryID(actuals: [walking], plans: [], at: sampleDate.addingTimeInterval(91), latestSavedAt: sampleDate))
        let manual = ActualRecord(planID: nil, title: "수면", categoryID: "sleep", startedAt: now.addingTimeInterval(-60), endedAt: sampleDate, source: .manual)
        XCTAssertNil(TaptionCurrentActivityPolicy.categoryID(actuals: [manual], plans: [], at: now, latestSavedAt: sampleDate))
        XCTAssertNil(TaptionCurrentActivityPolicy.categoryID(actuals: [walking], plans: [], at: now, latestSavedAt: now.addingTimeInterval(1)))
    }

    func testSensorLiveActivityStartsForForegroundSensorSessions() {
        XCTAssertFalse(
            SensorCollectionActivityPolicy.canStart(
                isForeground: true,
                intervalSeconds: 1,
                activitiesEnabled: true
            )
        )
        XCTAssertFalse(
            SensorCollectionActivityPolicy.canStart(
                isForeground: false,
                intervalSeconds: 1,
                activitiesEnabled: true
            )
        )
        XCTAssertFalse(
            SensorCollectionActivityPolicy.canStart(
                isForeground: true,
                intervalSeconds: 10,
                activitiesEnabled: true
            )
        )
        XCTAssertTrue(
            SensorCollectionActivityPolicy.canStart(
                isForeground: true,
                intervalSeconds: 60,
                activitiesEnabled: true
            )
        )
        XCTAssertTrue(
            SensorCollectionActivityPolicy.canStart(
                isForeground: true,
                intervalSeconds: 900,
                activitiesEnabled: true
            )
        )
        XCTAssertFalse(
            SensorCollectionActivityPolicy.canStart(
                isForeground: true,
                intervalSeconds: 0,
                activitiesEnabled: true
            )
        )

        let startedAt = Date(timeIntervalSinceReferenceDate: 10_000)
        let justBeforeExpiration = startedAt.addingTimeInterval(
            SensorCollectionActivityPolicy.maximumDuration - 1
        )
        XCTAssertFalse(
            SensorCollectionActivityPolicy.isExpired(
                startedAt: startedAt,
                now: justBeforeExpiration
            )
        )
        XCTAssertTrue(
            SensorCollectionActivityPolicy.isExpired(
                startedAt: startedAt,
                now: SensorCollectionActivityPolicy.expirationDate(
                    startedAt: startedAt
                )
            )
        )
    }

    func testSensorLiveActivitySaveTokenPublishesBeforePeriodicInterval() {
        let startedAt = Date(timeIntervalSinceReferenceDate: 21_000)
        XCTAssertFalse(
            SensorCollectionActivityPolicy.hasNewSavedSample(
                previousSaveToken: nil,
                currentSaveToken: 0,
                previousSavedAt: nil,
                currentSavedAt: nil
            )
        )
        XCTAssertTrue(
            SensorCollectionActivityPolicy.hasNewSavedSample(
                previousSaveToken: 10,
                currentSaveToken: 11,
                previousSavedAt: startedAt,
                currentSavedAt: startedAt
            )
        )
        XCTAssertFalse(
            SensorCollectionActivityPolicy.hasNewSavedSample(
                previousSaveToken: 11,
                currentSaveToken: 11,
                previousSavedAt: startedAt,
                currentSavedAt: startedAt.addingTimeInterval(1)
            )
        )
        XCTAssertTrue(
            SensorCollectionActivityPolicy.hasNewSavedSample(
                previousSaveToken: nil,
                currentSaveToken: nil,
                previousSavedAt: startedAt,
                currentSavedAt: startedAt.addingTimeInterval(1)
            )
        )
    }

    func testWidgetCommandMutatesSharedSnapshotWithoutOpeningApp() throws {
        let base = makeDate(2026, 7, 30, 9)
        let plan = PlanRecord(
            title: "집중 작업",
            span: TimeSpan(
                start: base,
                end: base.addingTimeInterval(hour)
            ),
            categoryID: "project"
        )
        var source = TaptionDataSnapshot.empty
        source.plans = [plan]

        let postponed = try TaptionWidgetCommandEngine.apply(
            TaptionWidgetCommand(
                planID: plan.id,
                kind: .postponeThirtyMinutes,
                requestedAt: base
            ),
            to: source
        )
        XCTAssertEqual(
            postponed.plans[0].span.start,
            base.addingTimeInterval(30 * 60)
        )
        XCTAssertEqual(
            postponed.plans[0].span.end,
            base.addingTimeInterval(90 * 60)
        )

        let completed = try TaptionWidgetCommandEngine.apply(
            TaptionWidgetCommand(
                planID: plan.id,
                kind: .complete,
                requestedAt: base.addingTimeInterval(45 * 60)
            ),
            to: source
        )
        XCTAssertEqual(completed.plans[0].status, .completed)
        XCTAssertEqual(completed.actuals.count, 1)
        XCTAssertEqual(
            completed.actuals[0].endedAt,
            base.addingTimeInterval(hour)
        )
    }

    /// REV1124 A4: 위젯이 저장소에 쓴 명령은 그 계획·실제 기록만 옮기고, 메모리에만 있던 다른 변경은 남긴다.
    func testWidgetCommandMergeKeepsUnsavedChangesAndIsIdempotent() throws {
        let base = makeDate(2026, 7, 30, 9)
        let plan = PlanRecord(
            title: "집중 작업",
            span: TimeSpan(start: base, end: base.addingTimeInterval(hour)),
            categoryID: "project"
        )
        let other = PlanRecord(
            title: "가짜 산책",
            span: TimeSpan(start: base.addingTimeInterval(2 * hour), end: base.addingTimeInterval(3 * hour)),
            categoryID: "exercise"
        )
        var stored = TaptionDataSnapshot.empty
        stored.plans = [plan, other]
        stored = try TaptionWidgetCommandEngine.apply(
            TaptionWidgetCommand(planID: plan.id, kind: .complete, requestedAt: base.addingTimeInterval(45 * 60)),
            to: stored
        )

        var current = TaptionDataSnapshot.empty
        var editedOther = other
        editedOther.title = "메모리에서 고친 산책"
        current.plans = [plan, editedOther]

        let merged = TaptionWidgetCommandMerge.merging(planIDs: [plan.id], from: stored, into: current)
        XCTAssertEqual(merged.plans.first { $0.id == plan.id }?.status, .completed)
        XCTAssertEqual(merged.plans.first { $0.id == other.id }?.title, "메모리에서 고친 산책", "다른 계획의 저장 안 한 변경은 남는다")
        XCTAssertEqual(merged.actuals.count, 1)
        XCTAssertEqual(merged.actuals.first?.planID, plan.id)

        let again = TaptionWidgetCommandMerge.merging(planIDs: [plan.id], from: stored, into: merged)
        XCTAssertEqual(again, merged, "두 번 불러도 같다")
        XCTAssertEqual(
            TaptionWidgetCommandMerge.merging(planIDs: [], from: stored, into: current),
            current
        )
    }

    func testWidgetSyncStatusUsesGroundTruthFingerprint() {
        var groundTruth = TaptionWidgetPayload.empty
        groundTruth.sourceFingerprint = "ground-truth"
        var cached = groundTruth
        cached.generatedAt = .now
        XCTAssertEqual(
            TaptionWidgetSyncStatus.compare(
                groundTruth: groundTruth,
                cached: cached
            ),
            .synchronized(cached.generatedAt)
        )

        cached.sourceFingerprint = "old"
        XCTAssertEqual(
            TaptionWidgetSyncStatus.compare(
                groundTruth: groundTruth,
                cached: cached
            ),
            .pending
        )
        groundTruth.sourceFingerprint = nil
        XCTAssertEqual(
            TaptionWidgetSyncStatus.compare(
                groundTruth: groundTruth,
                cached: cached
            ),
            .unavailable
        )
    }
}
