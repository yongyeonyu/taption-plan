import XCTest
@testable import TaptionPlan
import TaptionPlanStore

/// TRN1120A01 D 조회 화면(대표 결정 2026-11-29 「C 섞어서 보기」): 항공·기차·버스를 한 목록으로. 값은 전부 익명이다.
final class TransportSearchTests: XCTestCase {
    private func flight(_ number: String, dep: String, arr: String) -> FlightListing {
        FlightListing(flight: number, airline: String(number.prefix(2)), origin: "GMP", destination: "PUS", time: dep,
                      departureTime: dep, arrivalTime: arr, durationMinutes: 65, dayOffset: 0, terminal: nil, gate: nil,
                      codeshare: false, master: number, season: nil, status: nil)
    }

    private let train = TrainListing(trainNumber: "101", trainType: "KTX", serviceNumber: "KTX 101", origin: "서울", destination: "부산",
                                     departureTime: "08:00", arrivalTime: "10:39", durationMinutes: 159, dayOffset: 0, fare: 59_800)
    private let bus = BusListing(type: "express", serviceNumber: "08:10 서울경부→부산", serviceName: "우등", origin: "서울경부", destination: "부산",
                                 departureTime: "08:10", arrivalTime: "12:20", durationMinutes: 250, dayOffset: 0, fare: 38_500, grade: "우등")

    func testMixedListIsInDepartureOrder() {
        let flights = FlightSearch.domestic(dep: [flight("AB1101", dep: "07:30", arr: "08:35"), flight("AB1103", dep: "08:00", arr: "09:05")],
                                            arr: [], origin: "GMP", destination: "PUS").rows
        let rows = TransportSearch.merged(flights: flights, trains: [train], buses: [bus])
        XCTAssertEqual(rows.map(\.mode), [.flight, .flight, .train, .bus])
        XCTAssertEqual(rows.map(\.departureMinute), [450, 480, 480, 490])
        XCTAssertEqual(rows[1].service, "AB1103", "same minute: flight before train")
        XCTAssertEqual(rows[2].fare, 59_800)
        XCTAssertEqual(rows[3].service, "우등")
    }

    func testRowsWithoutADepartureAreDropped() {
        var broken = train
        broken.departureTime = "25:00"
        XCTAssertTrue(TransportSearch.merged(flights: [], trains: [broken], buses: []).isEmpty)
    }

    func testFlightsAreAskedOnlyBetweenTwoDomesticAirports() {
        XCTAssertEqual(TransportSearch.flightAirports(from: "서울", to: "부산")?.from, "GMP")
        XCTAssertEqual(TransportSearch.flightAirports(from: "서울", to: "부산")?.to, "PUS")
        XCTAssertNil(TransportSearch.flightAirports(from: "서울", to: "대전"), "no airport in Daejeon")
        XCTAssertNil(TransportSearch.flightAirports(from: "강릉", to: "속초"), "same airport")
        let known = Set(FlightSearch.domesticAirportCodes())
        for code in Set(TransportSearch.airports.values) { XCTAssertTrue(known.contains(code), code) }
        for city in TransportSearch.airports.keys { XCTAssertNotNil(RidePlaceCatalog.cities[city], city) }
    }

    func testTrainAndBusBecomePlannedRideCards() throws {
        let rows = TransportSearch.merged(flights: [], trains: [train], buses: [bus])
        let trainFields = try XCTUnwrap(TransportSearch.rideFields(rows[0], from: "서울", to: "부산"))
        XCTAssertEqual(trainFields.vehicleKind, "train")
        XCTAssertEqual(trainFields.serviceNumber, "KTX 101")
        XCTAssertEqual(trainFields.status, "planned", "a schedule pick is not a booking")
        XCTAssertEqual(trainFields.fareSource, "schedule")
        XCTAssertNil(trainFields.reservationLocal)
        let busFields = try XCTUnwrap(TransportSearch.rideFields(rows[1], from: "서울", to: "부산"))
        XCTAssertEqual(busFields.vehicleKind, "expressBus")
        XCTAssertEqual(busFields.serviceName, "우등")
        XCTAssertEqual(TransportSearch.title(rows[0], from: "서울", to: "부산"), "KTX 101 서울→부산")
        XCTAssertEqual(TransportSearch.duration(rows[0]), 159)
        var noTimes = rows[1]
        noTimes.durationMinutes = nil
        noTimes.arrivalMinute = 30
        XCTAssertEqual(TransportSearch.duration(noTimes), 30 + 1_440 - 490, "arrival after midnight")
    }
}
