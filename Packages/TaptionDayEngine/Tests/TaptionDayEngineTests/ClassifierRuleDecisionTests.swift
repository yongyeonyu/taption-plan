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
}
