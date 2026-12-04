import XCTest
@testable import TaptionPlanStore

final class TravelPlanSheetTests: XCTestCase {
    /// 2027-01-15 08:00 UTC.
    private let base = Date(timeIntervalSince1970: 1_800_000_000)
    private let trip = TravelTrip(id: "t", title: "가짜 여행", startDay: "2027-01-15", endDay: "2027-01-16")

    private let labels = TravelPlanSheet.Labels(
        day: { number, day in number.map { "\($0)일차 \(day)" } ?? day },
        move: { mode, minutes in
            guard mode != nil || minutes != nil else { return nil }
            return [mode, minutes.map { "\($0)분" }].compactMap { $0 }.joined(separator: " ")
        },
        money: { "₩\(Int($0))" },
        header: ["날", "시작", "끝", "일정", "이동", "예상 금액"], total: "예상 합계"
    )

    private func item(_ id: String, _ title: String, hour: Double, hours: Double = 1, trip: String = "t", kind: String = "place",
                      spend: Double? = nil, parent: String? = nil, mode: String? = nil, minutes: Int? = nil,
                      from: String? = nil, to: String? = nil, note: String? = nil) -> TravelTripItem {
        TravelTripItem(
            tripID: trip, itemID: id, kind: kind, title: title, start: base.addingTimeInterval(hour * 3_600),
            end: base.addingTimeInterval((hour + hours) * 3_600), startOffsetSeconds: 32_400, endOffsetSeconds: 32_400, planID: nil,
            note: note, plannedSpendKRW: spend, parentItemID: parent, originCode: from, destinationCode: to, pnrLocal: "SECRET1",
            travelMode: mode, travelMinutes: minutes
        )
    }

    private var items: [TravelTripItem] {
        [
            item("c", "가짜 식당", hour: 3, spend: 30_000, mode: "subway", minutes: 20),
            item("a", "가짜 항공", hour: -4, hours: 2, kind: "flight", from: "AAA", to: "ZZZ"),
            item("b", "가짜 박물관", hour: 1, note: "비밀 메모"),
            item("b1", "가짜 전시실", hour: 1.5, hours: 0, parent: "b"),
            item("d", "가짜 숙소", hour: 24, spend: 0),
            item("x", "다른 여행", hour: 2, trip: "other"),
            item("e", "  ", hour: 5),
        ]
    }

    func testDaysGroupByLocalDayInTimeOrder() {
        let days = TravelPlanSheet.days(trip: trip, items: items)
        // 기준 08:00 UTC에 +9시간: 네 시간 전은 13:00, 한 시간 뒤는 18:00, 하루 뒤는 다음 날 17:00.
        XCTAssertEqual(days.map(\.day), ["2027-01-15", "2027-01-16"])
        XCTAssertEqual(days.map(\.number), [1, 2])
        XCTAssertEqual(days[0].rows.map(\.title), ["가짜 항공 (AAA→ZZZ)", "가짜 박물관", "가짜 전시실", "가짜 식당"], "다른 여행과 빈 제목은 뺀다")
        XCTAssertEqual(days[0].rows[0].start, "13:00")
        XCTAssertEqual(days[0].rows[0].end, "15:00")
        XCTAssertTrue(days[0].rows[2].isDetail)
        XCTAssertEqual(days[0].rows[3].moveMode, "subway")
        XCTAssertEqual(days[0].rows[3].plannedSpendKRW, 30_000)
        XCTAssertNil(days[1].rows[0].plannedSpendKRW, "0원은 금액 없음")
    }

    func testTextTableLeavesOutNotesAndBookingNumbers() {
        let text = TravelPlanSheet.text(trip: trip, days: TravelPlanSheet.days(trip: trip, items: items), labels: labels)
        XCTAssertEqual(text, """
        가짜 여행
        2027-01-15 ~ 2027-01-16

        [1일차 2027-01-15]
        13:00–15:00  가짜 항공 (AAA→ZZZ)
        18:00–19:00  가짜 박물관
           · 18:30  가짜 전시실
           ↓ subway 20분
        20:00–21:00  가짜 식당  ₩30000

        [2일차 2027-01-16]
        17:00–18:00  가짜 숙소

        예상 합계  ₩30000

        """)
        XCTAssertFalse(text.contains("비밀 메모"))
        XCTAssertFalse(text.contains("SECRET1"))
    }

    func testCsvEscapesCellsAndBlocksFormulas() {
        let risky = [item("a", "=1+1, \"가짜\"", hour: 1, spend: 1_200.4)]
        let csv = TravelPlanSheet.csv(days: TravelPlanSheet.days(trip: trip, items: risky), labels: labels)
        XCTAssertEqual(csv, "\u{FEFF}날,시작,끝,일정,이동,예상 금액\r\n1일차 2027-01-15,18:00,19:00,\"'=1+1, \"\"가짜\"\"\",,1200\r\n")
        XCTAssertFalse(TravelPlanSheet.csv(days: TravelPlanSheet.days(trip: trip, items: items), labels: labels).contains("SECRET1"))
    }

    func testOvernightRowsAreMarkedAndTotalsAddUp() {
        // 21:00에 들어가 다음 날 07:00에 나오는 숙소.
        let days = TravelPlanSheet.days(trip: trip, items: [item("a", "가짜 숙소", hour: 4, hours: 10, spend: 90_000), item("b", "가짜 식당", hour: 1, spend: 10_000)])
        XCTAssertEqual(days.count, 1)
        XCTAssertTrue(days[0].rows[1].endsLater)
        XCTAssertEqual(TravelPlanSheet.timeText(days[0].rows[1]), "21:00–07:00+1")
        XCTAssertFalse(days[0].rows[0].endsLater)
        XCTAssertEqual(TravelPlanSheet.plannedTotal(days), 100_000)
        XCTAssertFalse(TravelPlanSheet.text(trip: trip, days: TravelPlanSheet.days(trip: trip, items: [item("b", "가짜 식당", hour: 1)]), labels: labels).contains("예상 합계"), "금액이 없으면 합계 줄도 없다")
    }

    func testDayNumberNeedsAValidFirstDay() {
        XCTAssertEqual(TravelPlanSheet.dayNumber("2027-02-01", first: "2027-01-31"), 2)
        XCTAssertNil(TravelPlanSheet.dayNumber("2027-01-14", first: "2027-01-15"), "첫날보다 앞")
        XCTAssertNil(TravelPlanSheet.dayNumber("2027-01-15", first: ""), "날짜를 아직 안 정한 여행")
    }
}
