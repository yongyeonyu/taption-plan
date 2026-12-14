import Foundation
import XCTest
import TaptionPlanCore
import TaptionPlanStore
import TaptionWatchSync
import TaptionTransit
@testable import TaptionDayEngine

/// 대표 결정 2026-11-24(리뷰 D2·D4): 순수 판정 규칙.
final class ClassifierRuleDecisionTests: XCTestCase {
    func testWalkingWorkoutIsNotAuthoritativeAtVehicleSpeed() {
        XCTAssertTrue(TravelModeClassifier.workoutContradictsSpeed(.walking, averageSpeed: 15), "걷기 운동 켠 채 운전(54km/h)")
        XCTAssertTrue(TravelModeClassifier.workoutContradictsSpeed(nil, averageSpeed: 12))
        XCTAssertFalse(TravelModeClassifier.workoutContradictsSpeed(.walking, averageSpeed: 1.4))
        XCTAssertFalse(TravelModeClassifier.workoutContradictsSpeed(.running, averageSpeed: 4.5))
        XCTAssertFalse(TravelModeClassifier.workoutContradictsSpeed(.cycling, averageSpeed: 9), "자전거 32km/h는 그대로")
        XCTAssertTrue(TravelModeClassifier.workoutContradictsSpeed(.cycling, averageSpeed: 22))
    }

    func testMealWordsNoLongerCatchTimeOfDayOrNames() {
        XCTAssertFalse(StationaryContextClassifier.containsMealWord("저녁 회의"))
        XCTAssertFalse(StationaryContextClassifier.containsMealWord("아침햇살 카페"))
        XCTAssertFalse(StationaryContextClassifier.containsMealWord("점심 미팅 준비 자료 검토하기"))
        XCTAssertTrue(StationaryContextClassifier.containsMealWord("팀 점심 식사"))
        XCTAssertTrue(StationaryContextClassifier.containsMealWord("저녁"))
        XCTAssertTrue(StationaryContextClassifier.containsMealWord("가족 회식"))
        XCTAssertTrue(StationaryContextClassifier.containsMealWord("Lunch with Mina"))
    }

    // MARK: RST1124A02·A03 (대표 결정 2026-11-24): 식당 관측 10분이면 식사, 식당 반경 조각은 잠긴 근무를 물려받지 않음

    private func point(_ north: Double) -> GeoPoint {
        GeoPoint(latitude: 37.5 + north / 111_320, longitude: 127, altitude: 30, horizontalAccuracy: 10, verticalAccuracy: 5)
    }

    func testRestaurantMealCountsAfterTenObservedMinutesWithMediumConfidence() {
        let base = Date(timeIntervalSinceReferenceDate: 817_000_000)
        let restaurant = FrequentPlace(kind: .restaurant, name: "식당", point: point(0), radiusMeters: 60)
        func meals(minutes: Int) -> [ActualRecord] {
            let readings = (0...minutes).map { SensorReading(timestamp: base.addingTimeInterval(Double($0) * 60), point: point(0)) }
            let end = base.addingTimeInterval(Double(minutes) * 60)
            return RestaurantMealActualEngine.records(restaurants: [restaurant], readings: readings,
                                                      inside: TimeSpan(start: base, end: end), asOf: end)
        }
        XCTAssertTrue(meals(minutes: 9).isEmpty, "9분은 아직 식사 아님")
        XCTAssertEqual(meals(minutes: 10).first?.categoryID, "eating", "오늘 점심(894초)처럼 10~15분이면 식사")
        XCTAssertEqual(meals(minutes: 12).first?.confidence, .medium)
        XCTAssertEqual(meals(minutes: 20).first?.confidence, .high)
    }

    func testStationaryPieceInsideRestaurantRadiusDoesNotInheritLockedWork() {
        let start = Date(timeIntervalSinceReferenceDate: 817_000_000)
        let kinds: [String: FrequentPlaceKind] = ["office": .company, "restaurant": .restaurant]
        let anchors = ["office": FrequentPlaceAnchor(point: point(0), radiusMeters: 70),
                       "restaurant": FrequentPlaceAnchor(point: point(130), radiusMeters: 70)]
        func piece(_ north: Double) -> PlaceStay {
            PlaceStay(placeKey: "stationary-gap", displayName: "정지", span: TimeSpan(start: start, end: start.addingTimeInterval(540)),
                      confidence: .low, point: point(north))
        }
        XCTAssertEqual(RestaurantRadiusEvidence.label(for: piece(125), placeKinds: kinds, anchors: anchors), RestaurantRadiusEvidence.label)
        XCTAssertNil(RestaurantRadiusEvidence.label(for: piece(10), placeKinds: kinds, anchors: anchors), "회사 실내 빈 시간은 근무를 지킨다")
        XCTAssertNil(RestaurantRadiusEvidence.label(for: piece(400), placeKinds: kinds, anchors: anchors), "식당 반경 밖")

        let span = TimeSpan(start: start, end: start.addingTimeInterval(3_600))
        let locked = ActualRecord(planID: nil, title: "근무", categoryID: "work", startedAt: start, endedAt: start.addingTimeInterval(540),
                                  source: .location, behavior: StationaryContextKind.work.rawValue,
                                  modelVersion: StationaryContextClassifier.modelVersion, isClassificationLocked: true)
        func fresh(_ evidence: [String]) -> ActualRecord {
            ActualRecord(planID: nil, title: "머무름", categoryID: "activity", startedAt: start, endedAt: start.addingTimeInterval(540),
                         source: .location, behavior: StationaryContextKind.unknownStay.rawValue,
                         evidence: evidence, modelVersion: StationaryContextClassifier.modelVersion)
        }
        let atRestaurant = ActivityClassificationLockEngine.mergingLockedClassifications(
            existing: [locked], fresh: [fresh(["장소 문맥 근거 부족", RestaurantRadiusEvidence.label])], inside: span)
        XCTAssertEqual(atRestaurant.map(\.categoryID), ["activity"])
        let atOffice = ActivityClassificationLockEngine.mergingLockedClassifications(
            existing: [locked], fresh: [fresh(["장소 문맥 근거 부족"])], inside: span)
        XCTAssertEqual(atOffice.map(\.categoryID), ["work"], "회사 실내 빈 시간은 지금처럼 근무")
    }

    /// ACC1114A01 B1: 결제·사용자 확인·노선 확정이 붙은 새 판정은 잠긴 자동 기록을 물려받지 않는다. 사용자가 고친 기록은 이긴다.
    func testStrongEvidenceBeatsAutomaticLockButNotUserCorrection() {
        let start = Date(timeIntervalSinceReferenceDate: 817_000_000)
        let span = TimeSpan(start: start, end: start.addingTimeInterval(3_600))
        func locked(user: Bool = false, evidence: [String] = []) -> ActualRecord {
            var value = ActualRecord(planID: nil, title: "근무", categoryID: "work", startedAt: start, endedAt: span.end,
                                     source: .location, behavior: StationaryContextKind.work.rawValue, evidence: evidence,
                                     modelVersion: StationaryContextClassifier.modelVersion, isClassificationLocked: true)
            if user { value.manuallyCorrected = true }
            return value
        }
        let paid = ActualRecord(planID: nil, title: "카페 · 가짜카페", categoryID: "eating", startedAt: start.addingTimeInterval(600),
                                endedAt: start.addingTimeInterval(2_400), source: .location, behavior: StationaryContextKind.unknownStay.rawValue,
                                evidence: [StrongEvidence.paymentPrefix + "가짜카페"], modelVersion: StationaryContextClassifier.modelVersion)
        let merged = ActivityClassificationLockEngine.mergingLockedClassifications(existing: [locked()], fresh: [paid], inside: span)
        XCTAssertEqual(merged.map(\.title), ["카페 · 가짜카페"], "결제 근거가 잠긴 근무를 이긴다")
        let byUser = ActivityClassificationLockEngine.mergingLockedClassifications(existing: [locked(user: true)], fresh: [paid], inside: span)
        XCTAssertEqual(byUser.map(\.title), ["근무"], "사용자가 고친 기록은 그대로")

        var confirmed = paid
        confirmed.evidence = ["사용자 확인"]
        XCTAssertTrue(StrongEvidence.freshWins(previous: locked(), candidate: confirmed))
        confirmed.evidence = ["사용자 확인 패턴 3회"]
        XCTAssertFalse(StrongEvidence.freshWins(previous: locked(), candidate: confirmed), "짐작한 패턴은 강한 근거가 아니다")

        // 이름 단계 표시는 물려받을 때 같이 옮긴다(다음 이름 단계가 자기 결과를 알아보게).
        let named = locked(evidence: [StrongEvidence.paymentPrefix + "가짜식당", "장소 문맥 근거 부족"])
        var plain = paid
        plain.title = "머무름"
        plain.evidence = ["장소 문맥 근거 부족"]
        let carried = ActivityClassificationLockEngine.mergingLockedClassifications(existing: [named], fresh: [plain], inside: span)
        XCTAssertEqual(carried.map(\.title), ["근무"])
        XCTAssertEqual(carried.first?.evidence.filter(StrongEvidence.isNamingMark), [StrongEvidence.paymentPrefix + "가짜식당"])
    }
}
