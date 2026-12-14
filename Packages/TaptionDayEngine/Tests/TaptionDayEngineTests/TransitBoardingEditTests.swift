import XCTest
import TaptionPlanCore
import TaptionPlanStore
import TaptionTransit
@testable import TaptionDayEngine

final class TransitBoardingEditTests: XCTestCase {
    func testApplyingSubwayEditReplacesOrCreatesSubwayRoute() throws {
        let start = Date(timeIntervalSince1970: 1_797_200_000)
        let span = TimeSpan(start: start, end: start.addingTimeInterval(25 * 60))
        let segment = TravelSegment(
            mode: .subway,
            span: span,
            distanceMeters: 12_000,
            confidence: .medium,
            evidence: []
        )
        let candidate = TransitBoardingCandidate(
            id: "subway-test-1",
            placeID: "station-1",
            locationID: nil,
            name: "마곡나루역",
            kind: .subwayStation,
            point: GeoPoint(latitude: 37.567, longitude: 126.827, altitude: 0, horizontalAccuracy: 10, verticalAccuracy: 10),
            span: TimeSpan(start: start, end: start.addingTimeInterval(4 * 60)),
            dwellDuration: 4 * 60,
            source: .catalog,
            travelSegmentIDs: [segment.id],
            subwayRoutes: []
        )

        let edited = TransitBoardingDecisionEngine.applyingSubwayEdit(
            to: candidate,
            boardStation: "마곡나루",
            alightStation: "신논현",
            preferredLine: "9호선",
            travel: [segment]
        )
        XCTAssertEqual(edited.subwayRoutes.count, 1)
        let route = try XCTUnwrap(edited.subwayRoutes.first)
        XCTAssertEqual(route.travelSegmentID, segment.id)
        XCTAssertEqual(route.route.stops.first?.stationName, "마곡나루")
        XCTAssertEqual(route.route.stops.last?.stationName, "신논현")
        XCTAssertEqual(route.route.lineNames, ["9호선"])

        // 이미 경로가 있는 후보에서 내린 역을 바꾸면 기존 경로를 교체한다.
        let replaced = TransitBoardingDecisionEngine.applyingSubwayEdit(
            to: edited,
            boardStation: "마곡나루",
            alightStation: "여의도",
            preferredLine: "9호선",
            travel: [segment]
        )
        XCTAssertEqual(replaced.subwayRoutes.count, 1)
        XCTAssertEqual(replaced.subwayRoutes.first?.route.stops.last?.stationName, "여의도")
    }
}
