import XCTest
@testable import TaptionTransit

/// 지하철 노선표와 경로 찾기(PKG1128A01)가 패키지 단독으로 동작하는지 본다.
final class SubwayCatalogTests: XCTestCase {
    func testRouteNeedsTwoKnownStations() {
        XCTAssertNil(SubwayStationCatalog.route(for: ["가정"]))
        XCTAssertNil(SubwayStationCatalog.route(for: ["없는역", "가정"]))
    }

    func testRouteAcrossTransferKeepsEndpoints() throws {
        let route = try XCTUnwrap(SubwayStationCatalog.route(for: ["가정", "검암", "마곡나루"]))
        XCTAssertEqual(route.stops.first?.stationName, "가정")
        XCTAssertEqual(route.stops.last?.stationName, "마곡나루")
        XCTAssertTrue(SubwayStationCatalog.isValid(route))
    }

    func testCoordinateTrajectoryNeedsReadings() {
        XCTAssertNil(SubwayStationCatalog.coordinateTrajectory(from: []))
    }
}
