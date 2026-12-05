import XCTest
@testable import TaptionPlanStore

final class TravelTripRangeTests: XCTestCase {
    private func trip(_ id: String, _ start: String, _ end: String) -> TravelTrip {
        TravelTrip(id: id, title: "가짜 여행 \(id)", startDay: start, endDay: end)
    }

    func testCoveringTripPrefersTheShortestAndSkipsUndatedTrips() {
        let trips = [trip("long", "2027-01-01", "2027-01-31"), trip("short", "2027-01-10", "2027-01-12"), trip("wish", "", "")]
        XCTAssertEqual(TravelTripRange.trip(covering: "2027-01-10", trips: trips)?.id, "short", "첫날도 들어간다")
        XCTAssertEqual(TravelTripRange.trip(covering: "2027-01-12", trips: trips)?.id, "short", "끝날도 들어간다")
        XCTAssertEqual(TravelTripRange.trip(covering: "2027-01-13", trips: trips)?.id, "long")
        XCTAssertNil(TravelTripRange.trip(covering: "2027-02-01", trips: trips))
        XCTAssertNil(TravelTripRange.trip(covering: "2027-01-10", trips: [trip("wish", "", "")]))
    }

    func testSpanStopsAtTodayAndAtTheLongestAllowedRange() throws {
        let week = trip("a", "2027-01-10", "2027-01-16")
        let done = try XCTUnwrap(TravelTripRange.span(of: week, today: "2027-02-01", maximumDays: 366))
        XCTAssertEqual(done.start, "2027-01-10")
        XCTAssertEqual(done.end, "2027-01-16")
        XCTAssertEqual(try XCTUnwrap(TravelTripRange.span(of: week, today: "2027-01-12", maximumDays: 366)).end, "2027-01-12", "여행 중에는 오늘까지")
        XCTAssertNil(TravelTripRange.span(of: week, today: "2027-01-09", maximumDays: 366), "아직 시작 전")
        XCTAssertEqual(try XCTUnwrap(TravelTripRange.span(of: week, today: "2027-02-01", maximumDays: 3)).end, "2027-01-12", "3일까지만")
        XCTAssertEqual(try XCTUnwrap(TravelTripRange.span(of: trip("y", "2027-01-30", "2027-03-05"), today: "2027-12-31", maximumDays: 5)).end, "2027-02-03", "달을 넘겨 센다")
        XCTAssertNil(TravelTripRange.span(of: trip("wish", "", ""), today: "2027-01-12", maximumDays: 366))
    }
}
