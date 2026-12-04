import XCTest
@testable import TaptionPlanStore

final class TravelArrivalStampsTests: XCTestCase {
    private let base = Date(timeIntervalSince1970: 1_800_000_000)

    private func item(_ id: String, _ title: String, start: TimeInterval, end: TimeInterval, kind: String = "place", parent: String? = nil, destination: String? = nil) -> TravelTripItem {
        TravelTripItem(
            tripID: "t", itemID: id, kind: kind, title: title, start: base.addingTimeInterval(start), end: base.addingTimeInterval(end),
            startOffsetSeconds: 0, endOffsetSeconds: 32_400, planID: nil, parentItemID: parent, destinationCode: destination
        )
    }

    func testArrivalsUseLandingForFlightsAndSkipDetailsAndEmptyTitles() {
        let arrivals = TravelArrivalStamps.arrivals(items: [
            item("b", "가짜 박물관", start: 10_000, end: 13_600),
            item("a", "가짜 항공", start: 0, end: 7_200, kind: "flight", destination: "ZZZ"),
            item("c", "세부", start: 10_100, end: 10_200, parent: "b"),
            item("d", "  ", start: 20_000, end: 21_000),
        ])
        XCTAssertEqual(arrivals.map(\.title), ["ZZZ", "가짜 박물관"])
        XCTAssertEqual(arrivals[0].at, base.addingTimeInterval(7_200), "비행기는 내리는 시각")
        XCTAssertEqual(arrivals[0].offsetSeconds, 32_400, "내린 곳의 시간대")
        XCTAssertEqual(arrivals[1].at, base.addingTimeInterval(10_000))
    }

    func testStampShowsOnlyForAWhileAfterArrival() throws {
        let arrivals = TravelArrivalStamps.arrivals(items: [
            item("a", "가짜 박물관", start: 0, end: 3_600),
            item("b", "가짜 식당", start: 4_000, end: 4_600),
            item("c", "가짜 전망대", start: 10_000, end: 40_000),
        ])
        XCTAssertNil(TravelArrivalStamps.stamp(at: base.addingTimeInterval(-1), arrivals: arrivals), "닿기 전에는 없다")
        let first = try XCTUnwrap(TravelArrivalStamps.stamp(at: base, arrivals: arrivals))
        XCTAssertEqual(first.title, "가짜 박물관")
        XCTAssertEqual(first.progress, 0, accuracy: 1e-9)
        // 한 시간 머묾의 0.3은 18분.
        XCTAssertEqual(try XCTUnwrap(TravelArrivalStamps.stamp(at: base.addingTimeInterval(540), arrivals: arrivals)).progress, 0.5, accuracy: 1e-9)
        XCTAssertNil(TravelArrivalStamps.stamp(at: base.addingTimeInterval(1_080), arrivals: arrivals))
        // 짧은 머묾은 10분, 긴 머묾은 40분까지만.
        XCTAssertNotNil(TravelArrivalStamps.stamp(at: base.addingTimeInterval(4_000 + 599), arrivals: arrivals))
        XCTAssertNil(TravelArrivalStamps.stamp(at: base.addingTimeInterval(4_000 + 600), arrivals: arrivals))
        XCTAssertNotNil(TravelArrivalStamps.stamp(at: base.addingTimeInterval(10_000 + 2_399), arrivals: arrivals))
        XCTAssertNil(TravelArrivalStamps.stamp(at: base.addingTimeInterval(10_000 + 2_400), arrivals: arrivals))
        XCTAssertNil(TravelArrivalStamps.stamp(at: base, arrivals: []))
    }

    func testNextArrivalReplacesTheStampAndFlightsShowHalfAnHour() throws {
        let arrivals = TravelArrivalStamps.arrivals(items: [
            item("a", "가짜 항공", start: 0, end: 7_200, kind: "flight", destination: "ZZZ"),
            item("b", "가짜 숙소", start: 7_500, end: 9_000),
        ])
        XCTAssertNil(TravelArrivalStamps.stamp(at: base.addingTimeInterval(3_600), arrivals: arrivals), "나는 동안에는 없다")
        XCTAssertEqual(TravelArrivalStamps.stamp(at: base.addingTimeInterval(7_400), arrivals: arrivals)?.title, "ZZZ")
        XCTAssertEqual(TravelArrivalStamps.stamp(at: base.addingTimeInterval(7_500), arrivals: arrivals)?.title, "가짜 숙소", "다음 곳에 닿으면 바로 바뀐다")
        let landed = TravelArrivalStamps.arrivals(items: [item("a", "가짜 항공", start: 0, end: 7_200, kind: "flight", destination: "ZZZ")])
        XCTAssertNotNil(TravelArrivalStamps.stamp(at: base.addingTimeInterval(7_200 + 1_799), arrivals: landed))
        XCTAssertNil(TravelArrivalStamps.stamp(at: base.addingTimeInterval(7_200 + 1_800), arrivals: landed))
    }

    func testDateTextUsesTheLocalCalendarOfThePlace() {
        // 1_800_000_000 = 2027-01-15 08:00 UTC. +16시간이면 다음 날이다.
        let stamp = TravelArrivalStamp(title: "ZZZ", arrival: base, offsetSeconds: 0, progress: 0)
        XCTAssertEqual(TravelArrivalStamps.dateText(stamp), "2027.01.15")
        XCTAssertEqual(TravelArrivalStamps.dateText(TravelArrivalStamp(title: "ZZZ", arrival: base, offsetSeconds: 16 * 3_600, progress: 0)), "2027.01.16")
        XCTAssertEqual(TravelArrivalStamps.dateText(TravelArrivalStamp(title: "ZZZ", arrival: base, offsetSeconds: -9 * 3_600, progress: 0)), "2027.01.14")
    }
}
