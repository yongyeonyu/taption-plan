import XCTest
import TaptionPlanCore
@testable import TaptionPlan

/// 미니 채팅 「구글 캘린더에 넣어 줘」·「캘린더에 넣어 줘」(CAL1123A01): 명령 읽기, 구글 본문·권한, 갈 곳 고르기, 알림 문구.
@MainActor
final class ExternalCalendarWriteTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Seoul")!
        return calendar
    }

    private func parse(_ extra: [String: Any]) throws -> AssistantCommandBatch {
        var item: [String: Any] = ["format": "bokki-command", "version": 1, "id": "c1", "action": "addSchedule",
                                   "title": "회의", "start": "2026-11-24T11:00:00+09:00"]
        item.merge(extra) { $1 }
        let data = try JSONSerialization.data(withJSONObject: ["commands": [item]])
        return try XCTUnwrap(AssistantCommandParser.parse(data, now: Date(timeIntervalSince1970: 1_795_000_000), calendar: calendar))
    }

    private func target(_ batch: AssistantCommandBatch) -> AssistantCalendarTarget? {
        guard case let .addSchedule(_, _, _, _, extras) = batch.commands.first?.action else { return nil }
        return extras.calendarTarget
    }

    func testAddScheduleReadsTheCalendarTarget() throws {
        XCTAssertEqual(target(try parse(["target": "google_calendar"])), .googleCalendar)
        XCTAssertEqual(target(try parse(["target": "apple_calendar"])), .appleCalendar)
        XCTAssertEqual(target(try parse(["target": "calendar"])), .calendar)
        XCTAssertEqual(target(try parse(["target": "plan"])), .plan)
        XCTAssertNil(target(try parse([:])), "말하지 않으면 앱 일정만")
        let bad = try parse(["target": "outlook"])
        XCTAssertTrue(bad.commands.isEmpty)
        XCTAssertEqual(bad.invalidIDs, ["c1"])
    }

    func testGoogleScopeAsksForEventWriteAndKeepsRead() {
        let scopes = GoogleCalendarConfig.scope.split(separator: " ").map(String.init)
        XCTAssertEqual(Set(scopes), ["https://www.googleapis.com/auth/calendar.readonly", "https://www.googleapis.com/auth/calendar.events"])
        XCTAssertTrue(GoogleCalendarAccount.allowsWrite(GoogleCalendarConfig.scope))
        XCTAssertTrue(GoogleCalendarAccount.allowsWrite("https://www.googleapis.com/auth/calendar"))
        XCTAssertFalse(GoogleCalendarAccount.allowsWrite("https://www.googleapis.com/auth/calendar.readonly"), "예전 읽기 전용 연결")
        XCTAssertTrue(GoogleCalendarAccount.isScopeRefusal(status: 403, reason: "insufficientPermissions"))
        XCTAssertFalse(GoogleCalendarAccount.isScopeRefusal(status: 403, reason: "rateLimitExceeded"))
        XCTAssertFalse(GoogleCalendarAccount.isScopeRefusal(status: 500, reason: "insufficientPermissions"))
    }

    func testGoogleEventBodyKeepsTheLocalTimeAndZone() throws {
        let start = calendar.date(from: DateComponents(year: 2026, month: 11, day: 24, hour: 11))!
        let data = GoogleCalendarAccount.eventBody(
            title: "회의", start: start, end: start.addingTimeInterval(3_600), notes: "자료 챙기기", timeZone: calendar.timeZone)
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(body["summary"] as? String, "회의")
        XCTAssertEqual(body["description"] as? String, "자료 챙기기")
        XCTAssertEqual((body["start"] as? [String: String])?["dateTime"], "2026-11-24T11:00:00+09:00")
        XCTAssertEqual((body["start"] as? [String: String])?["timeZone"], "Asia/Seoul")
        XCTAssertEqual((body["end"] as? [String: String])?["dateTime"], "2026-11-24T12:00:00+09:00")
        let bare = try XCTUnwrap(JSONSerialization.jsonObject(
            with: GoogleCalendarAccount.eventBody(title: "회의", start: start, end: start, notes: nil, timeZone: calendar.timeZone)) as? [String: Any])
        XCTAssertNil(bare["description"], "메모가 없으면 칸을 보내지 않는다")
    }

    func testPlainCalendarGoesToGoogleFirstThenTheDevice() {
        XCTAssertEqual(ExternalCalendarWriteOutcome.resolve(.calendar, googleConnected: true), .googleCalendar)
        XCTAssertEqual(ExternalCalendarWriteOutcome.resolve(.calendar, googleConnected: false), .appleCalendar)
        XCTAssertEqual(ExternalCalendarWriteOutcome.resolve(.googleCalendar, googleConnected: false), .googleCalendar, "구글을 말했으면 바꾸지 않는다")
        XCTAssertEqual(ExternalCalendarWriteOutcome.resolve(.appleCalendar, googleConnected: true), .appleCalendar)
    }

    func testNoticesSayExactlyWhereItWent() {
        // 시험은 -testLanguage ko로 돈다(앱 언어 자동 = 한국어).
        XCTAssertEqual(ExternalCalendarWriteOutcome.google.notice, "구글 캘린더에 넣었어요.")
        XCTAssertEqual(ExternalCalendarWriteOutcome.apple.notice, "애플 캘린더에 넣었어요.")
        XCTAssertTrue(ExternalCalendarWriteOutcome.googleNeedsReconnect.notice.contains("다시 연결"))
        for failed in [ExternalCalendarWriteOutcome.googleNotConnected, .googleNeedsReconnect, .googleFailed, .appleNotAllowed, .appleNoWritableCalendar, .appleFailed, .noCalendar] {
            XCTAssertFalse(failed.isSuccess)
            XCTAssertTrue(failed.notice.contains("앱 일정에만"), "\(failed)")
        }
        var outcome = AssistantCommandOutcome()
        outcome.results = [.init(id: "c1", applied: true, reason: nil)]
        outcome.count(.addSchedule)
        outcome.calendarNotices = [ExternalCalendarWriteOutcome.google.notice]
        XCTAssertEqual(outcome.notice(.korean), "AI 비서 요청을 반영했어요: 일정 1개\n구글 캘린더에 넣었어요.")
    }

    func testConfirmLabelNamesTheCalendar() {
        XCTAssertEqual(AssistantCalendarTargetLabel.text(.googleCalendar, .korean), "구글 캘린더에도")
        XCTAssertNil(AssistantCalendarTargetLabel.text(.plan, .korean))
    }
}
