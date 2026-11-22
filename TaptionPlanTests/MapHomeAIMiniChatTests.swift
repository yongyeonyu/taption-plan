import XCTest
import TaptionAssistantKit
@testable import TaptionPlan

/// AIG1122A01 Step 3: 미니 채팅이 `/ai/command`로 보낼 문맥. 장소는 이름만, 최근 3시간만, 시각은 현지 HH:mm. 값은 모두 가짜다.
@MainActor
final class MapHomeAIMiniChatTests: XCTestCase {
    private let seoul = TimeZone(identifier: "Asia/Seoul")!
    private let base = AssistantConverse.Context(today: "2026-11-22", timeZone: "+09:00", language: "ko")

    private func day() -> AssistantActivityDay {
        var day = AssistantActivityDay(
            date: "2026-11-22", timeZone: "Asia/Seoul",
            summary: .init(categories: [], recordedMinutes: 0, steps: nil, plansScheduled: 1, plansCompleted: 0),
            records: [.init(id: "r1", start: "2026-11-22T12:30+09:00", end: "2026-11-22T13:10+09:00", title: "점심", category: .init(id: "meal", title: "식사"), source: "auto")],
            memos: [.init(id: "m1", time: "12:40", text: "우산 챙기기")],
            plans: [.init(id: "p1", title: "가짜 저녁 약속", start: "2026-11-22T18:00+09:00", end: "2026-11-22T19:00+09:00")]
        )
        day.visits = [
            .init(place: "아침 가짜 카페", start: "2026-11-22T07:00+09:00", end: "2026-11-22T08:00+09:00", minutes: 60),
            .init(place: "가짜 주차장", start: "2026-11-22T13:20+09:00", end: "2026-11-22T14:00+09:00", minutes: 40),
        ]
        day.moves = [.init(from: "가짜 식당", to: "가짜 주차장", mode: "car", start: "2026-11-22T13:10+09:00", end: "2026-11-22T13:20+09:00", minutes: 10)]
        return day
    }

    private var now: Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = seoul
        return calendar.date(from: DateComponents(year: 2026, month: 11, day: 22, hour: 14, minute: 5))!
    }

    func testContextKeepsTheLastThreeHoursWithPlaceNamesOnly() throws {
        let context = MapHomeAICommandContext.make(day: day(), base: base, timeZone: seoul, now: now)
        XCTAssertEqual(context.placeName, "가짜 주차장")
        XCTAssertEqual(context.tz, "Asia/Seoul")
        XCTAssertEqual(context.recent.map(\.kind), ["activity", "move", "visit"])
        XCTAssertFalse(context.recent.contains { $0.placeName == "아침 가짜 카페" }, "3시간보다 오래된 장소는 빼야 한다")
        XCTAssertEqual(context.recent.last?.start, "13:20")
        XCTAssertEqual(context.recent.last?.end, "14:00")
        XCTAssertEqual(context.schedule.first?.title, "가짜 저녁 약속")
        XCTAssertEqual(context.memos.first?.text, "우산 챙기기")

        let body = try XCTUnwrap(AssistantCommandGateway.body(reqID: AssistantCommandGateway.newRequestID(), text: "아까 거기 주차비 2천 원", turns: [], context: context))
        let text = try XCTUnwrap(String(data: body, encoding: .utf8))
        for word in ["latitude", "longitude", "\"lat\"", "\"lng\"", "coordinate"] { XCTAssertFalse(text.contains(word), word) }
    }

    func testPlaceNameIsLeftOutWhenTheLastStayEndedLongAgo() {
        let later = now.addingTimeInterval(40 * 60)
        XCTAssertNil(MapHomeAICommandContext.make(day: day(), base: base, timeZone: seoul, now: later).placeName)
        XCTAssertEqual(MapHomeAICommandContext.make(day: nil, base: base, timeZone: seoul, now: now).recent, [])
    }

    func testDictationHintsAreShortAndUnique() {
        let hints = MapHomeAICommandContext.hints(day: day(), categories: ["식사", "식사", "x"])
        XCTAssertEqual(hints.filter { $0 == "식사" }.count, 1)
        XCTAssertFalse(hints.contains("x"))
        XCTAssertTrue(hints.contains("가짜 주차장"))
        XCTAssertEqual(MapHomeDictation.hints(Array(repeating: "가짜", count: 3) + (0..<200).map { "장소\($0)" }).count, 100)
    }
}
