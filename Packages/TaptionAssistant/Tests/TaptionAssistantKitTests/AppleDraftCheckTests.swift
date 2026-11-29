import XCTest
@testable import TaptionAssistantKit

/// Apple 모델이 뽑은 초안은 원문에 있는 값만 받는다(PCC1118A01).
final class AppleDraftCheckTests: XCTestCase {
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Seoul")!
        return calendar
    }()
    // 2026-11-29 10:00 KST
    private let now = Date(timeIntervalSince1970: 1_795_914_000)

    func testPaymentNeedsTheAmountInTheText() {
        let text = "[Web발신] 가나카드 승인 홍*동 12,500원 일시불 11/29 12:03 다라국밥"
        XCTAssertEqual(AppleDraftCheck.payment(isPayment: true, amount: 12_500, merchant: "다라국밥", isCancel: false, text: text),
                       .init(amount: 12_500, merchant: "다라국밥", isCancel: false))
        XCTAssertNil(AppleDraftCheck.payment(isPayment: true, amount: 13_500, merchant: "다라국밥", isCancel: false, text: text), "made-up amount")
        XCTAssertNil(AppleDraftCheck.payment(isPayment: false, amount: 12_500, merchant: "다라국밥", isCancel: false, text: text))
        XCTAssertNil(AppleDraftCheck.payment(isPayment: true, amount: 0, merchant: "", isCancel: false, text: text))
        // 원문에 없는 가게 이름은 버리고 금액만 쓴다.
        XCTAssertEqual(AppleDraftCheck.payment(isPayment: true, amount: 12_500, merchant: "마바식당", isCancel: false, text: text)?.merchant, nil)
        XCTAssertEqual(AppleDraftCheck.payment(isPayment: true, amount: 25_000, merchant: "", isCancel: false, text: "카페 2만5000원 결제")?.amount, 25_000)
        XCTAssertEqual(AppleDraftCheck.payment(isPayment: true, amount: 30_000, merchant: "", isCancel: true, text: "3만원 승인취소")?.isCancel, true)
        XCTAssertNil(AppleDraftCheck.payment(isPayment: true, amount: 12, merchant: "", isCancel: false, text: "승인 USD 12.50 가나몰"), "foreign money goes the old way")
    }

    func testScheduleNeedsDayAndHourInTheText() throws {
        let text = "12월 3일 오후 2시 치과 예약"
        let draft = try XCTUnwrap(AppleDraftCheck.schedule(isSchedule: true, title: "치과 예약", date: "2026-12-03", time: "14:00", minutes: 30,
                                                           text: text, now: now, calendar: calendar))
        XCTAssertEqual(draft.title, "치과 예약")
        XCTAssertEqual(draft.durationMinutes, 30)
        XCTAssertEqual(calendar.dateComponents([.month, .day, .hour], from: draft.start), DateComponents(month: 12, day: 3, hour: 14))
        XCTAssertNil(AppleDraftCheck.schedule(isSchedule: true, title: "치과 예약", date: "2026-12-04", time: "14:00", minutes: 30,
                                              text: text, now: now, calendar: calendar), "the day must appear")
        XCTAssertNil(AppleDraftCheck.schedule(isSchedule: true, title: "치과 예약", date: "2026-12-03", time: "16:00", minutes: 30,
                                              text: text, now: now, calendar: calendar), "the hour must appear")
        XCTAssertNil(AppleDraftCheck.schedule(isSchedule: true, title: "", date: "2026-12-03", time: "14:00", minutes: 30,
                                              text: text, now: now, calendar: calendar))
        XCTAssertNil(AppleDraftCheck.schedule(isSchedule: true, title: "치과", date: "2026-02-30", time: "14:00", minutes: 30,
                                              text: "2월 30일 2시", now: now, calendar: calendar))
        XCTAssertNil(AppleDraftCheck.schedule(isSchedule: true, title: "치과", date: "2026-11-01", time: "14:00", minutes: 30,
                                              text: "11월 1일 2시", now: now, calendar: calendar), "long past")
    }

    func testRelativeDaysAndDefaultDuration() {
        let draft = AppleDraftCheck.schedule(isSchedule: true, title: "점심", date: "2026-11-30", time: "12:30", minutes: 0,
                                             text: "내일 12시 반 점심", now: now, calendar: calendar)
        XCTAssertEqual(draft?.durationMinutes, AppleDraftCheck.defaultDuration)
        // 날짜 숫자도 말도 없으면 받지 않는다.
        XCTAssertNil(AppleDraftCheck.schedule(isSchedule: true, title: "점심", date: "2026-11-30", time: "12:30", minutes: 60,
                                              text: "12시 반 점심", now: now, calendar: calendar))
        // 말로 적힌 날은 2주 안일 때만.
        XCTAssertNil(AppleDraftCheck.schedule(isSchedule: true, title: "점심", date: "2027-01-30", time: "12:30", minutes: 60,
                                              text: "다음 주 12시 점심", now: now, calendar: calendar))
        XCTAssertTrue(AppleDraftCheck.mentionsHour(14, in: "1430 출발"))
    }
}
