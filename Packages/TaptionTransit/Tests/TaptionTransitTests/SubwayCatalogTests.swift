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

    func testBoardingEditorRouteAndStationSearch() throws {
        let lines = SubwayStationCatalog.lineNames(for: "마곡나루")
        XCTAssertFalse(lines.isEmpty)
        XCTAssertTrue(SubwayStationCatalog.allLineNames.contains(lines[0]))

        let stationsOnLine = SubwayStationCatalog.stationNames(onLine: lines[0])
        XCTAssertTrue(stationsOnLine.contains("마곡나루"))

        let search = SubwayStationCatalog.searchStations("마곡나", line: lines[0], limit: 10)
        XCTAssertEqual(search.first, "마곡나루")

        let direct = try XCTUnwrap(
            SubwayStationCatalog.route(from: "마곡나루", to: "신논현", preferredLine: "9호선")
        )
        XCTAssertEqual(direct.stops.first?.stationName, "마곡나루")
        XCTAssertEqual(direct.stops.last?.stationName, "신논현")
        XCTAssertEqual(direct.lineNames, ["9호선"])

        let transfer = try XCTUnwrap(
            SubwayStationCatalog.route(from: "가정", to: "마곡나루", preferredLine: "인천2호선")
        )
        XCTAssertEqual(transfer.stops.first?.stationName, "가정")
        XCTAssertEqual(transfer.stops.last?.stationName, "마곡나루")
        XCTAssertTrue(SubwayStationCatalog.isValid(transfer))

        XCTAssertNil(SubwayStationCatalog.route(from: "마곡나루", to: "마곡나루", preferredLine: "9호선"))
    }
}
