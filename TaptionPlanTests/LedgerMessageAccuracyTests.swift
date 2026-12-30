import XCTest
@testable import TaptionPlan

/// 결제 문자 읽기 정확도(PLN1111A01 제안 8-1·8-2). 문자 모양은 실제 카드사 문자가 아니라 코드에서 짚은 빈틈을 재현한 것이다.
final class LedgerMessageAccuracyTests: XCTestCase {
    private var calendar: Calendar {
        var value = Calendar(identifier: .gregorian)
        value.timeZone = TimeZone(identifier: "Asia/Seoul")!
        return value
    }
    private var now: Date { calendar.date(from: DateComponents(year: 2026, month: 11, day: 11, hour: 20))! }
    private func parse(_ text: String) -> LedgerMessageParser.Draft? { LedgerMessageParser.parse(text, now: now, calendar: calendar) }

    func testMerchantThatStartsWithACardCompanyNameIsKept() {
        XCTAssertEqual(parse("삼성1234승인 홍*동\n23,000원 일시불\n11/10 12:30 롯데마트 잠실")?.merchant, "롯데마트 잠실")
        XCTAssertEqual(parse("NH농협카드 승인\n8,000원\n11/10 12:30\n하나로마트")?.merchant, "하나로마트")
        XCTAssertEqual(parse("롯데카드 승인 5,000원\n11/10 12:30 삼성전자서비스")?.merchant, "삼성전자서비스")
        XCTAssertNil(parse("신한카드 승인 5,000원\n11/10 12:30\n현대카드 M")?.merchant, "카드 이름 줄은 가게가 아니다")
    }

    func testCardComesFromTheCardNameNotFromTheMerchant() {
        XCTAssertEqual(parse("롯데카드 승인 5,000원\n11/10 12:30 삼성전자서비스")?.card, "롯데카드")
        XCTAssertEqual(parse("신한카드(1234)승인 홍*동\n3,500원 일시불\n11/10 08:10 이삭토스트")?.card, "신한카드")
        XCTAssertEqual(parse("NH농협카드 승인\n8,000원\n11/10 12:30\n하나로마트")?.card, "NH농협카드")
        XCTAssertEqual(parse("삼성1234승인 홍*동\n23,000원 일시불\n11/10 12:30 롯데마트 잠실")?.card, "삼성카드")
        XCTAssertEqual(parse("[Web발신]\nKB국민카드 1*3*승인\n12,000원\n11/10 12:30\n스타벅스")?.card, "KB국민카드")
        XCTAssertNil(parse("승인 4,500원\n11/10 12:30 이삭토스트")?.card, "가게 이름 속 「토스」는 카드가 아니다")
    }

    func testDeclinedAndCardBillAreNotPayments() {
        XCTAssertFalse(LedgerMessageParser.isPaymentCandidate("신한카드 승인거절 12,000원 잔액부족 11/10 12:30"))
        XCTAssertFalse(LedgerMessageParser.isPaymentCandidate("[우리은행] 신한카드 결제대금 출금 1,200,000원 잔액 300,000원"))
        XCTAssertTrue(LedgerMessageParser.isPaymentCandidate("신한카드(1234)승인 홍*동\n12,000원 일시불\n11/10 12:30 스타벅스"))
        XCTAssertTrue(LedgerMessageParser.isPaymentCandidate("KB국민은행 출금 12,000원 스타벅스강남 잔액 345,000원"))
    }

    func testWonInsideAWordIsNotAnAmount() {
        let soup = parse("하나카드 승인 11/10 12:30 원조국밥 9,000원")
        XCTAssertEqual(soup?.amount, 9_000)
        XCTAssertEqual(soup?.merchant, "원조국밥")
        let store = parse("신한카드 승인\n11/10 12:30 GS25 원효로점\n4,500원")
        XCTAssertEqual(store?.amount, 4_500)
        XCTAssertEqual(store?.merchant, "GS25 원효로점")
        XCTAssertEqual(LedgerMessageParser.amount("12,000원(일시불)")?.value, 12_000)
        XCTAssertEqual(LedgerMessageParser.amount("8,500원 일시불")?.value, 8_500)
        XCTAssertEqual(LedgerMessageParser.amount("결제 금액은 12,000원입니다")?.value, 12_000)
    }

    func testOneLineAppAlertFindsTheMerchant() {
        let bank = parse("KB국민은행 출금 12,000원 스타벅스강남 잔액 345,000원")
        XCTAssertEqual(bank?.amount, 12_000)
        XCTAssertEqual(bank?.merchant, "스타벅스강남")
        XCTAssertEqual(parse("카카오뱅크 체크카드 결제 4,500원 메가커피")?.merchant, "메가커피")
        XCTAssertNil(parse("토스뱅크 출금 30,000원")?.merchant)
        XCTAssertEqual(parse("신한카드 승인 5,000원 CU역삼점 누적 10,000원")?.merchant, "CU역삼점")
    }

    /// 인천e음 앱 알림(EUM1113A01): 첫 줄이 금액, 둘째 줄이 가게, 셋째 줄이 카드와 남은 잔액. 값은 꾸민 것.
    func testIncheonEumAlertReadsAmountMerchantAndCard() {
        for text in ["결제 완료 5,000원\n씨유(CU) 예시점\n서로e음 카드(교통) 총 보유 잔액 12,345원",
                     "인천e음\n결제 완료 5,000원\n씨유(CU) 예시점\n서로e음 카드(교통) 총 보유 잔액 12,345원",
                     "결제 완료 5,000원 씨유(CU) 예시점 서로e음 카드(교통) 총 보유 잔액 12,345원"] {
            XCTAssertTrue(LedgerMessageParser.isPaymentCandidate(text), text)
            let draft = parse(text)
            XCTAssertEqual(draft?.amount, 5_000, text)
            XCTAssertEqual(draft?.currency, "KRW", text)
            // 「(CU)」는 해외 승인의 나라 표시(「(US)」)와 같은 꼴이라 지워진다. 가게 이름은 AI가 다듬는다.
            XCTAssertEqual(draft?.merchant, "씨유 예시점", text)
            XCTAssertEqual(draft?.card, "서로e음카드", text)
            XCTAssertEqual(draft?.isCancel, false, text)
        }
        XCTAssertEqual(parse("결제 완료 12,000원\n가나다식당\n인천e음 카드 총 보유 잔액 1,000원")?.card, "인천e음카드")
        XCTAssertEqual(parse("결제 취소 3,000원\n가나다식당\n연수e음 카드 총 보유 잔액 9,000원")?.isCancel, true)
        XCTAssertFalse(LedgerMessageParser.isPaymentCandidate("인천e음 충전 완료 50,000원\n총 보유 잔액 62,345원"), "충전은 지출이 아니다")
    }

    /// 충전과 결제 실패 안내는 넣지 않는다(TOP1113A01). 글 모양은 꾸민 것.
    func testTopUpsAndFailedPaymentNoticesAreSkipped() {
        for text in ["[KB국민] 출금 50,000원 인천이음카드", "인천e음 충전 완료 50,000원\n총 보유 잔액 62,345원",
                     "토스 50,000원 충전했어요", "결제를 지원하지 않는 매장이에요\n3,500원", "네이버페이 결제 실패 3,500원 가나다카페"] {
            XCTAssertFalse(LedgerMessageParser.isPaymentCandidate(text), text)
            XCTAssertNil(parse(text), text)
        }
        // 전국 지역화폐로 옮긴 돈.
        for text in ["[우리은행] 출금 30,000원 동백전", "신한 이체 100,000원 온통대전", "토스뱅크 출금 20,000원 서울사랑상품권",
                     "카카오뱅크 출금 50,000원 탐나는전", "농협 출금 10,000원 고양사랑상품권"] {
            XCTAssertFalse(LedgerMessageParser.isPaymentCandidate(text), text)
        }
        XCTAssertTrue(LedgerMessageParser.isPaymentCandidate("동백전 결제 12,000원 가나다식당"), "지역화폐로 낸 결제는 지출")
        XCTAssertTrue(LedgerMessageParser.isPaymentCandidate("신한카드 승인 12,000원 가나다 전기차 충전소"), "충전소 결제는 지출")
        XCTAssertTrue(LedgerMessageParser.isPaymentCandidate("결제 완료 5,000원\n씨유(CU) 예시점\n서로e음 카드(교통) 총 보유 잔액 12,345원"), "e음 결제는 그대로")
    }

    func testOnlyPaymentLookingTextGoesToAI() {
        XCTAssertTrue(LedgerMessageParser.looksLikePayment("현대카드 해외승인 12.50 USD 11/10 09:10 AMAZON"))
        XCTAssertTrue(LedgerMessageParser.looksLikePayment("스타벅스\n아메리카노 4,500\n합계 4,500"))
        XCTAssertFalse(LedgerMessageParser.looksLikePayment("내일 3시에 회의 있어요. 자료 챙겨 오세요."))
        XCTAssertFalse(LedgerMessageParser.looksLikePayment("(광고) 오늘만 50% 할인 쿠폰 5,000원"))
        XCTAssertFalse(LedgerMessageParser.looksLikePayment("신한카드 승인거절 12,000원 잔액부족"))
    }

    /// 제안 7-3: 메모의 외화 단위.
    func testMemoAmountReadsYenDollarAndEuro() {
        XCTAssertEqual(LedgerMemoAmount.find("라멘 1200엔"), .init(amount: 1_200, currency: "JPY", kind: .expense, title: "라멘"))
        XCTAssertEqual(LedgerMemoAmount.find("커피 4.5달러")?.currency, "USD")
        XCTAssertEqual(LedgerMemoAmount.find("입장권 €9")?.currency, "EUR")
        XCTAssertEqual(LedgerMemoAmount.find("¥1,200 편의점")?.amount, 1_200)
        XCTAssertEqual(LedgerMemoAmount.find("커피 4500")?.currency, "KRW")
        XCTAssertNotEqual(LedgerMemoAmount.find("2000엔진 오일 교환")?.currency, "JPY", "낱말 속 「엔」은 단위가 아니다")
    }

    /// 리뷰에서 짚은 것: 금액 앞 구두점과 붙여 쓴 결제 낱말은 금액이 맞다.
    func testPunctuationBeforeAndPaymentWordAfterTheAmountStillCount() {
        XCTAssertEqual(LedgerMessageParser.amount("신한카드 승인 금액:12,000원 스타벅스")?.value, 12_000)
        XCTAssertEqual(LedgerMessageParser.amount("홍*동,12,000원")?.value, 12_000)
        XCTAssertEqual(LedgerMessageParser.amount("삼성카드 12,000원결제 스타벅스")?.value, 12_000)
        XCTAssertEqual(LedgerMessageParser.amount("5,000원승인")?.value, 5_000)
        XCTAssertEqual(LedgerMessageParser.amount("12,000원일시불")?.value, 12_000)
        XCTAssertNil(LedgerMessageParser.amount("11/10 12:30 원조국밥"))
        XCTAssertEqual(LedgerMemoAmount.find("라멘 1200엔에 먹음")?.currency, "JPY")
        XCTAssertTrue(LedgerMessageParser.looksLikePayment("REWE\nSUMME 12,50 €"))
        XCTAssertFalse(LedgerMessageParser.looksLikePayment("병원 3시 예약"))
    }

    // MARK: 결제 화면 캡처 (OCR1112A01)

    private var seoul: Calendar { var calendar = Calendar(identifier: .gregorian); calendar.timeZone = TimeZone(identifier: "Asia/Seoul")!; return calendar }
    private var captureNow: Date { seoul.date(from: DateComponents(year: 2026, month: 11, day: 12, hour: 9))! }

    func testReceiptWithTotalLineStaysOneReceipt() {
        let drafts = LedgerScreenshotReader.drafts(["스타벅스", "11/10 12:30", "아메리카노 4,500원", "라떼 5,000원", "합계 9,500원"], now: captureNow, calendar: seoul)
        XCTAssertEqual(drafts.map(\.amount), [9_500])
        XCTAssertEqual(drafts.first?.merchant, "스타벅스")
    }

    func testReceiptItemsWithoutDatesAreNotSeparatePayments() {
        let drafts = LedgerScreenshotReader.drafts(["동네빵집", "소금빵 3,500원", "식빵 6,000원"], now: captureNow, calendar: seoul)
        XCTAssertEqual(drafts.map(\.amount), [6_000], "날짜·시각이 없는 품목 줄은 예전처럼 가장 큰 금액 한 건")
    }

    func testMessageScreenshotUsesMessageRulesAndSkipsRunningTotal() {
        let drafts = LedgerScreenshotReader.drafts(["[Web발신]", "신한카드 승인 홍*동", "12,000원 일시불", "11/10 12:30 스타벅스강남", "누적 1,234,000원"], now: captureNow, calendar: seoul)
        XCTAssertEqual(drafts.count, 1)
        XCTAssertEqual(drafts.first?.amount, 12_000)
        XCTAssertEqual(drafts.first?.merchant, "스타벅스강남")
        XCTAssertEqual(drafts.first?.card, "신한카드")
    }

    func testCardHistoryScreenshotBecomesSeveralPayments() {
        let lines = ["이용내역", "11월 10일", "스타벅스 강남점", "12:30 일시불", "4,500원", "GS25 원효로점", "18:05", "2,300원",
                     "11월 9일", "쿠팡 취소", "09:10", "15,000원", "이번 달 이용금액 21,800원"]
        let drafts = LedgerScreenshotReader.drafts(lines, now: captureNow, calendar: seoul)
        XCTAssertEqual(drafts.map(\.amount), [4_500, 2_300, 15_000])
        XCTAssertEqual(drafts.map(\.merchant), ["스타벅스 강남점", "GS25 원효로점", "쿠팡"])
        XCTAssertEqual(drafts.map(\.isCancel), [false, false, true])
        XCTAssertEqual(drafts[0].occurredAt, seoul.date(from: DateComponents(year: 2026, month: 11, day: 10, hour: 12, minute: 30)))
        XCTAssertEqual(drafts[2].occurredAt, seoul.date(from: DateComponents(year: 2026, month: 11, day: 9, hour: 9, minute: 10)))
    }

    func testOneLineHistoryRowsAndFutureDateFallsToLastYear() {
        let drafts = LedgerScreenshotReader.drafts(["12.30 이마트 35,000원", "12.31 주유소 60,000원"], now: captureNow, calendar: seoul)
        XCTAssertEqual(drafts.map(\.merchant), ["이마트", "주유소"])
        XCTAssertEqual(drafts.first?.occurredAt, seoul.date(from: DateComponents(year: 2025, month: 12, day: 30, hour: 12)))
    }

    func testNoonCaptureKeepsKnownClockSeparateFromDayOnly() throws {
        let noon = try XCTUnwrap(LedgerScreenshotReader.rows(
            ["11월 10일", "테스트상점 12:00 8,000원"], now: captureNow, calendar: seoul
        ).first)
        let dayOnly = try XCTUnwrap(LedgerScreenshotReader.rows(
            ["11월 10일", "테스트상점 8,000원"], now: captureNow, calendar: seoul
        ).first)
        XCTAssertEqual(noon.occurredAt, dayOnly.occurredAt)
        XCTAssertTrue(noon.hasKnownClock)
        XCTAssertFalse(dayOnly.hasKnownClock)

        let knownEntry = try LedgerMessageParser.entry(noon, now: XCTUnwrap(noon.occurredAt), source: .receipt)
        let dayOnlyEntry = try LedgerMessageParser.entry(dayOnly, now: XCTUnwrap(dayOnly.occurredAt), source: .receipt)
        let later = LedgerEntry(occurredAt: knownEntry.occurredAt.addingTimeInterval(3_600), amount: 8_000, title: "다른상점")
        let near = LedgerEntry(occurredAt: knownEntry.occurredAt.addingTimeInterval(60), amount: 8_000, title: "테스트상점")

        let batch = LedgerCaptureBatch(entries: [knownEntry, dayOnlyEntry], unknownClockIDs: [dayOnlyEntry.id], existing: [later], calendar: seoul)
        XCTAssertEqual(batch.selected, [knownEntry.id])
        XCTAssertTrue(LedgerCaptureBatch.exists(knownEntry, hasKnownClock: true, in: [near], calendar: seoul))
    }

    func testUnreadableCaptureGivesNothing() {
        XCTAssertTrue(LedgerScreenshotReader.drafts(["내일 3시 회의", "자료 챙기기"], now: captureNow, calendar: seoul).isEmpty)
    }

    func testBatchTurnsOffRowsAlreadyInTheLedger() {
        let at = seoul.date(from: DateComponents(year: 2026, month: 11, day: 10, hour: 12, minute: 30))!
        let noon = seoul.date(from: DateComponents(year: 2026, month: 11, day: 9, hour: 12))!
        let fresh = LedgerEntry(occurredAt: at, amount: 4_500, title: "스타벅스")
        let other = LedgerEntry(occurredAt: at, amount: 2_300, title: "GS25")
        let dayOnly = LedgerEntry(occurredAt: noon, amount: 9_000, title: "국밥")
        let existing = [LedgerEntry(occurredAt: at.addingTimeInterval(300), amount: 4_500, title: "스타벅스강남"),
                        LedgerEntry(occurredAt: noon.addingTimeInterval(7 * 3_600), amount: 9_000, title: "원조국밥")]
        let batch = LedgerCaptureBatch(entries: [fresh, other, dayOnly], unknownClockIDs: [dayOnly.id], existing: existing, calendar: seoul)
        XCTAssertEqual(batch.selected, [other.id])
    }
}

/// 국내 카드사·은행 결제 문자 147건(KSM1112A01). 공개 저장소의 실제 형식을 모은 것으로 이름·번호는 가짜다.
/// 원본과 출처는 `scripts/ledger-sms/kr-payment-sms.json`. 결제·취소는 금액·통화·가게·시각이 맞아야 하고, 거절·청구·광고·입금은 결제로 잡히면 안 된다.
final class LedgerMessageCorpusTests: XCTestCase {
    private struct Row: Decodable {
        struct Expected: Decodable {
            var amount: Double?, currency: String?, merchant: String?
            var month: Int?, day: Int?, hour: Int?, minute: Int?
            var isCancel: Bool?, isPayment: Bool?
        }
        var issuer: String, kind: String, text: String, expected: Expected
    }

    func testEveryCollectedMessageIsReadOrSkippedAsLabelled() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Seoul")!
        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 31, hour: 23))!
        let rows = try JSONDecoder().decode([Row].self, from: Data(Self.corpus.utf8))
        XCTAssertEqual(rows.count, 147)
        let squeeze = { (text: String) in text.replacingOccurrences(of: " ", with: "") }
        for (index, row) in rows.enumerated() {
            let label = "#\(index) \(row.issuer)/\(row.kind)"
            let expected = row.expected
            guard expected.isPayment == true || expected.isCancel == true else {
                XCTAssertFalse(LedgerMessageParser.isPaymentCandidate(row.text), "\(label): 결제가 아닌 글")
                continue
            }
            guard let draft = LedgerMessageParser.parse(row.text, now: now, calendar: calendar) else { XCTFail("\(label): 못 읽음"); continue }
            if let amount = expected.amount { XCTAssertEqual(draft.amount, amount, accuracy: 0.001, label) }
            if let currency = expected.currency { XCTAssertEqual(draft.currency, currency, label) }
            XCTAssertEqual(draft.isCancel, expected.isCancel == true, label)
            if let merchant = expected.merchant, !merchant.isEmpty {
                let got = squeeze(draft.merchant ?? ""), want = squeeze(merchant)
                XCTAssertTrue(!got.isEmpty && (got.contains(want) || want.contains(got)), "\(label): 가게 \(draft.merchant ?? "nil") ≠ \(merchant)")
            }
            if let month = expected.month, let day = expected.day, let hour = expected.hour, let minute = expected.minute {
                let parts = draft.occurredAt.map { calendar.dateComponents([.month, .day, .hour, .minute], from: $0) }
                XCTAssertEqual([parts?.month, parts?.day, parts?.hour, parts?.minute], [month, day, hour, minute], label)
            }
        }
    }

    private static let corpus = #"""
[{"issuer":"신한카드","kind":"card","text":"신한카드(1234)승인 홍*동\n6,600원(일시불)11/10 06:27\n구글페이먼트 누적1,238,919원","expected":{"amount":6600,"currency":"KRW","merchant":"구글페이먼트","card":"신한카드(1234)","month":11,"day":10,"hour":6,"minute":27,"isCancel":false,"isPayment":true},"confidence":"seen_in_source"},{"issuer":"신한카드","kind":"card","text":"[Web발신]\n신한카드승인 홍*동(1*2*) 11/10 21:31 (일시불)39,500원 (주)페어몬트 누적688,800원","expected":{"amount":39500,"currency":"KRW","merchant":"(주)페어몬트","card":"신한카드(1*2*)","month":11,"day":10,"hour":21,"minute":31,"isCancel":false,"isPayment":true},"confidence":"seen_in_source"},{"issuer":"신한카드","kind":"card","text":"[Web발신] 신한카드승인 홍*동(1*0*) 08/04 18:57 (일시불)1,500원 GS25 노유점 누적4,353,","expected":{"amount":1500,"currency":"KRW","merchant":"GS25 노유점","card":"신한카드(1*0*)","month":8,"day":4,"hour":18,"minute":57,"isCancel":false,"isPayment":true},"confidence":"seen_in_source"},{"issuer":"신한카드","kind":"card","text":"[Web발신]\nRE:신한 카드번호입력승인 홍*동님(1234) 11/10 13:45 18,700원 SK 세븐모바일","expected":{"amount":18700,"currency":"KRW","merchant":"SK 세븐모바일","card":"신한(1234)","month":11,"day":10,"hour":13,"minute":45,"isCancel":false,"isPayment":true},"confidence":"structure_from_real"},{"issuer":"신한카드","kind":"card","text":"[Web발신] 국민지원금신한(1234)승인 홍*동 5,500원 10/21 15:40 (주)코리아세 잔액 182,100원","expected":{"amount":5500,"currency":"KRW","merchant":"(주)코리아세","card":"국민지원금신한(1234)","month":10,"day":21,"hour":15,"minute":40,"isCancel":false,"isPayment":true},"confidence":"seen_in_source"},{"issuer":"신한카드","kind":"cancel","text":"[Web발신] 신한카드취소 홍*동(1*5*) 04/10 14:33 (일시불)330,000원 풀스윙골프클 누적1,675,380원","expected":{"amount":330000,"currency":"KRW","merchant":"풀스윙골프클","card":"신한카드(1*5*)","month":4,"day":10,"hour":14,"minute":33,"isCancel":true,"isPayment":false},"confidence":"seen_in_source"},{"issuer":"신한카드","kind":"decline","text":"[Web발신] 신한카드승인거절 잔액한도부족 10/17 09:41 (일시불)37,900원 쿠쿠렌탈료","expected":{"amount":37900,"currency":"KRW","merchant":"쿠쿠렌탈료","card":"신한카드","month":10,"day":17,"hour":9,"minute":41,"isCancel":false,"isPayment":false},"confidence":"seen_in_source"},{"issuer":"신한카드","kind":"decline","text":"[Web발신] 신한카드승인거절할인대상카드아님11/03 19:00 (일시불)15,900원 (주)롯데월드","expected":{"amount":15900,"currency":"KRW","merchant":"(주)롯데월드","card":"신한카드","month":11,"day":3,"hour":19,"minute":0,"isCancel":false,"isPayment":false},"confidence":"seen_in_source"},{"issuer":"신한카드","kind":"notice","text":"[Web발신]\n[신한카드] 결제대금 인출 안내\n- 홍*동님 결제대금(1234)\n- 120,000원 중 100,000원\n  11/10일 인출 되었습니다.","expected":{"amount":100000,"currency":"KRW","merchant":null,"card":"신한카드(1234)","month":11,"day":10,"hour":null,"minute":null,"isCancel":false,"isPayment":false},"confidence":"structure_from_real"},{"issuer":"신한카드","kind":"notice","text":"[국제발신]\n[신한Globus] 1234카드 04/04승인 986,350원 일시불\n귀하 의사용 아니시면 고객센터로 접수바랍니다","expected":{"amount":986350,"currency":"KRW","merchant":null,"card":"신한Globus","month":4,"day":4,"hour":null,"minute":null,"isCancel":false,"isPayment":false},"confidence":"seen_in_source"},{"issuer":"신한카드(체크)","kind":"check","text":"[Web발신] [신한체크승인] 홍*동(1234) 12/22 15:13 (금액)3,800원 하늘커피후평점","expected":{"amount":3800,"currency":"KRW","merchant":"하늘커피후평점","card":"신한체크(1234)","month":12,"day":22,"hour":15,"minute":13,"isCancel":false,"isPayment":true},"confidence":"seen_in_source"},{"issuer":"신한카드(체크)","kind":"check","text":"[Web발신]\n[신한체크승인] 홍*동(1234)\n02/10 13:10\n(금액)1,000원 PAYCO","expected":{"amount":1000,"currency":"KRW","merchant":"PAYCO","card":"신한체크(1234)","month":2,"day":10,"hour":13,"minute":10,"isCancel":false,"isPayment":true},"confidence":"seen_in_source"},{"issuer":"신한카드(체크)","kind":"overseas","text":"[Web발신]\n신한체크해외승인 홍*동(1234) 06/26 22:54\n5.00 달러 (US)OPENAI","expected":{"amount":5.0,"currency":"USD","merchant":"OPENAI","card":"신한체크(1234)","month":6,"day":26,"hour":22,"minute":54,"isCancel":false,"isPayment":true},"confidence":"seen_in_source"},{"issuer":"신한카드(체크)","kind":"overseas","text":"[Web발신] 신한체크해외승인 홍*동(1234) 10/12 16:59 RUB 299.00 (RU)MORE TV","expected":{"amount":299.0,"currency":"RUB","merchant":"MORE TV","card":"신한체크(1234)","month":10,"day":12,"hour":16,"minute":59,"isCancel":false,"isPayment":true},"confidence":"seen_in_source"},{"issuer":"신한카드(체크)","kind":"overseas","text":"[Web발신] 신한체크해외승인 홍*동(1234) 10/16 16:00 14.99 달러 (US)GOOGLE *Ya","expected":{"amount":14.99,"currency":"USD","merchant":"GOOGLE *Ya","card":"신한체크(1234)","month":10,"day":16,"hour":16,"minute":0,"isCancel":false,"isPayment":true},"confidence":"seen_in_source"},{"issuer":"신한카드(체크)","kind":"cancel","text":"[Web발신] [신한체크취소] 홍*동(1234) 04/18 11:13 (금액)3,700원 구글플레이","expected":{"amount":3700,"currency":"KRW","merchant":"구글플레이","card":"신한체크(1234)","month":4,"day":18,"hour":11,"minute":13,"isCancel":true,"isPayment":false},"confidence":"seen_in_source"},{"issuer":"신한카드(체크)","kind":"cancel","text":"[Web발신]\n신한체크해외취소 홍*동(1234) 07/03 23:15\n5.00 달러 (US)OPENAI","expected":{"amount":5.0,"currency":"USD","merchant":"OPENAI","card":"신한체크(1234)","month":7,"day":3,"hour":23,"minute":15,"isCancel":true,"isPayment":false},"confidence":"seen_in_source"},{"issuer":"신한카드(체크)","kind":"decline","text":"[Web발신] [신한체크거절] 홍*동(1234) 04/24 03:54 17,400원 예금잔액부족","expected":{"amount":17400,"currency":"KRW","merchant":null,"card":"신한체크(1234)","month":4,"day":24,"hour":3,"minute":54,"isCancel":false,"isPayment":false},"confidence":"seen_in_source"},{"issuer":"신한카드(체크)","kind":"decline","text":"[Web발신] 신한체크해외거절 홍*동(1234) 06/20 23:31 KRW 132,693 (NL)IHERB IHER","expected":{"amount":132693,"currency":"KRW","merchant":"IHERB IHER","card":"신한체크(1234)","month":6,"day":20,"hour":23,"minute":31,"isCancel":false,"isPayment":false},"confidence":"seen_in_source"},{"issuer":"신한카드(체크)","kind":"notice","text":"[Web발신] [신한체크] 05월 후불교통이용대금 76,850원이 당일 인출예정입니다.(3*4*)","expected":{"amount":76850,"currency":"KRW","merchant":null,"card":"신한체크(3*4*)","month":null,"day":null,"hour":null,"minute":null,"isCancel":false,"isPayment":false},"confidence":"seen_in_source"},{"issuer":"신한은행","kind":"bank_withdrawal","text":"[Web발신]\n[신한은행] 09/26\n21:31:30.27\n[110-***-123456]\n지급 20,000원\n(홍길동)","expected":{"amount":20000,"currency":"KRW","merchant":"홍길동","card":"신한은행","month":9,"day":26,"hour":21,"minute":31,"isCancel":false,"isPayment":true},"confidence":"seen_in_source"},{"issuer":"신한은행","kind":"bank_withdrawal","text":"[Web발신] 신한11/14 22:42 110-123-456789 출금 10,450 잔액 136,269 유튜브프리미엄","expected":{"amount":10450,"currency":"KRW","merchant":"유튜브프리미엄","card":"신한은행","month":11,"day":14,"hour":22,"minute":42,"isCancel":false,"isPayment":true},"confidence":"seen_in_source"},{"issuer":"신한은행","kind":"bank_withdrawal","text":"[Web발신]\n[신한은행]11/10 13:45:12\n[110-***-123456]\n출금\n12,300원\n스타벅스","expected":{"amount":12300,"currency":"KRW","merchant":"스타벅스","card":"신한은행","month":11,"day":10,"hour":13,"minute":45,"isCancel":false,"isPayment":true},"confidence":"structure_from_real"},{"issuer":"신한은행","kind":"bank_deposit","text":"[Web발신] 신한12/13 18:26 110-123-456789 입금 500,000 잔액 514,112 홍길동","expected":{"amount":500000,"currency":"KRW","merchant":"홍길동","card":"신한은행","month":12,"day":13,"hour":18,"minute":26,"isCancel":false,"isPayment":false},"confidence":"seen_in_source"},{"issuer":"KB국민카드","kind":"card","text":"[Web발신]\nKB국민카드 1*2*\n홍*동님\n03/25 09:30\n2,200원\n미니스톱판교점\n누적 97,440원","expected":{"amount":2200,"currency":"KRW","merchant":"미니스톱판교점","card":"KB국민카드(1*2*)","month":3,"day":25,"hour":9,"minute":30,"isCancel":false,"isPayment":true},"confidence":"seen_in_source"},{"issuer":"KB국민카드","kind":"card","text":"[Web발신]\nKB국민카드1*2*승인\n홍*동님\n12,300원 일시불\n11/10 12:30\n스타벅스\n누적1,234,567원","expected":{"amount":12300,"currency":"KRW","merchant":"스타벅스","card":"KB국민카드(1*2*)","month":11,"day":10,"hour":12,"minute":30,"isCancel":false,"isPayment":true},"confidence":"structure_from_real"},{"issuer":"KB국민카드","kind":"card","text":"KB국민카드1234\n승인\n2,500 원(일시불)\n(주)가나다상사(가나\n고객명 홍*동님\n승인시각 07/30 10:32\n누적 2,040,509원","expected":{"amount":2500,"currency":"KRW","merchant":"(주)가나다상사(가나","card":"KB국민카드(1234)","month":7,"day":30,"hour":10,"minute":32,"isCancel":false,"isPayment":true},"confidence":"seen_in_source"},{"issuer":"KB국민카드","kind":"overseas","text":"[Web발신]\nKB국민카드\n홍*동님\n10/16 04:39\n475.54(US$)\n미국   GOOGLE * 승인","expected":{"amount":475.54,"currency":"USD","merchant":"GOOGLE *","card":"KB국민카드","month":10,"day":16,"hour":4,"minute":39,"isCancel":false,"isPayment":true},"confidence":"seen_in_source"},{"issuer":"KB국민카드","kind":"cancel","text":"[Web발신]\nKB*카드\n홍*동님\n05/29 20:52\n320,000원\n우리동물메디컬 취소\n누적 560,060원","expected":{"amount":320000,"currency":"KRW","merchant":"우리동물메디컬","card":"KB국민카드","month":5,"day":29,"hour":20,"minute":52,"isCancel":true,"isPayment":false},"confidence":"seen_in_source"},{"issuer":"KB국민카드","kind":"cancel","text":"[KB국민카드] 1234 홍*동님 쿠팡(쿠페이)-쿠 01월28일 이용건 02월02일 취소완료(-15,990원)","expected":{"amount":15990,"currency":"KRW","merchant":"쿠팡(쿠페이)-쿠","card":"KB국민카드(1234)","month":2,"day":2,"hour":null,"minute":null,"isCancel":true,"isPayment":false},"confidence":"seen_in_source"},{"issuer":"KB국민카드","kind":"decline","text":"[Web발신] KB국민카드 홍*동님 09/14 17:50 김치만선생 승인거절:한도초과(잔여:1,038원)","expected":{"amount":null,"currency":"KRW","merchant":"김치만선생","card":"KB국민카드","month":9,"day":14,"hour":17,"minute":50,"isCancel":false,"isPayment":false},"confidence":"seen_in_source"},{"issuer":"KB국민카드","kind":"notice","text":"[Web발신]\n[KB국민카드]홍*동님 08/14 카드대금 561,229원(08/03기준) https://m.kbcard.com/z/a1","expected":{"amount":561229,"currency":"KRW","merchant":null,"card":"KB국민카드","month":8,"day":14,"hour":null,"minute":null,"isCancel":false,"isPayment":false},"confidence":"seen_in_source"},{"issuer":"KB국민카드","kind":"notice","text":"[Web발신] KB국민카드 후불교통(신용) 9건 9,700원 03/27 결제예정","expected":{"amount":9700,"currency":"KRW","merchant":null,"card":"KB국민카드","month":3,"day":27,"hour":null,"minute":null,"isCancel":false,"isPayment":false},"confidence":"seen_in_source"},{"issuer":"KB국민카드(체크)","kind":"check","text":"[Web발신]\nKB국민체크(6*3*)\n홍*동님\n04/24 12:13\n20,000원\n효소원판교점 사용","expected":{"amount":20000,"currency":"KRW","merchant":"효소원판교점","card":"KB국민체크(6*3*)","month":4,"day":24,"hour":12,"minute":13,"isCancel":false,"isPayment":true},"confidence":"seen_in_source"},{"issuer":"KB국민카드(체크)","kind":"check","text":"KB국민체크(1*2*) 홍*동님 02/26 18:09 1,500원 지에스25 남산조 사용","expected":{"amount":1500,"currency":"KRW","merchant":"지에스25 남산조","card":"KB국민체크(1*2*)","month":2,"day":26,"hour":18,"minute":9,"isCancel":false,"isPayment":true},"confidence":"seen_in_source"},{"issuer":"KB국민카드(체크)","kind":"overseas","text":"[Web발신]\nKB국민체크1234 해외승인\n홍*동\n12.50(USD) 11/10 12:30\nAMAZON.COM","expected":{"amount":12.5,"currency":"USD","merchant":"AMAZON.COM","card":"KB국민체크(1234)","month":11,"day":10,"hour":12,"minute":30,"isCancel":false,"isPayment":true},"confidence":"structure_from_real"},{"issuer":"KB국민카드(체크)","kind":"cancel","text":"[Web발신]\nKB국민체크카드\n홍*동님\n06/08 08:57\n28,440원\n11PAY 인증\n승인취소","expected":{"amount":28440,"currency":"KRW","merchant":"11PAY 인증","card":"KB국민체크","month":6,"day":8,"hour":8,"minute":57,"isCancel":true,"isPayment":false},"confidence":"seen_in_source"},{"issuer":"KB국민카드(체크)","kind":"decline","text":"[Web발신] KB국민체크 홍*동님 08/21 19:23 롯데리아 야탑역 승인거절:출금 가능한 금액이 부족합니다","expected":{"amount":null,"currency":"KRW","merchant":"롯데리아 야탑역","card":"KB국민체크","month":8,"day":21,"hour":19,"minute":23,"isCancel":false,"isPayment":false},"confidence":"seen_in_source"},{"issuer":"KB국민은행","kind":"bank_withdrawal","text":"[Web발신]\n[KB]05/17 12:33\n123456**789\n대성할인마트\n체크카드출금\n4,350\n잔액3,172,018","expected":{"amount":4350,"currency":"KRW","merchant":"대성할인마트","card":"KB국민은행","month":5,"day":17,"hour":12,"minute":33,"isCancel":false,"isPayment":true},"confidence":"seen_in_source"},{"issuer":"KB국민은행","kind":"bank_withdrawal","text":"[Web발신]\n[KB]04/08 21:27\n123456**789\n주식회사개성\n체크카드출금\n13,000","expected":{"amount":13000,"currency":"KRW","merchant":"주식회사개성","card":"KB국민은행","month":4,"day":8,"hour":21,"minute":27,"isCancel":false,"isPayment":true},"confidence":"seen_in_source"},{"issuer":"KB국민은행","kind":"bank_withdrawal","text":"[KB]11/10 13:45\n1234*5678\n스타벅스출금\n12,300\n잔액100,000","expected":{"amount":12300,"currency":"KRW","merchant":"스타벅스","card":"KB국민은행","month":11,"day":10,"hour":13,"minute":45,"isCancel":false,"isPayment":true},"confidence":"structure_from_real"},{"issuer":"KB국민은행","kind":"cancel","text":"[Web발신]\n[KB]11/10 13:45\n1234*5678\n체크카드출금\n출금취소\n12,300\n잔액112,300","expected":{"amount":12300,"currency":"KRW","merchant":null,"card":"KB국민은행","month":11,"day":10,"hour":13,"minute":45,"isCancel":true,"isPayment":false},"confidence":"structure_from_real"},{"issuer":"KB국민은행","kind":"bank_deposit","text":"[Web발신]\n[KB]11/10 09:00\n123456**789\n홍길동\n입금\n500,000\n잔액1,234,567","expected":{"amount":500000,"currency":"KRW","merchant":"홍길동","card":"KB국민은행","month":11,"day":10,"hour":9,"minute":0,"isCancel":false,"isPayment":false},"confidence":"inferred"},{"issuer":"삼성카드","kind":"card","text":"삼성1234승인 홍*동 100원 일시불 11/09 20:07 세븐일레븐아산음 누적80,090원","expected":{"amount":100,"currency":"KRW","merchant":"세븐일레븐아산음","card":"삼성(1234)","month":11,"day":9,"hour":20,"minute":7,"isCancel":false,"isPayment":true},"confidence":"seen_in_source"},{"issuer":"삼성카드","kind":"card","text":"[Web발신]\n삼성1234승인 홍*동\n120,000원 3개월\n11/10 12:30 하이마트\n누적1,234,567원","expected":{"amount":120000,"currency":"KRW","merchant":"하이마트","card":"삼성(1234)","month":11,"day":10,"hour":12,"minute":30,"isCancel":false,"isPayment":true},"confidence":"structure_from_real"},{"issuer":"삼성카드","kind":"card","text":"[Web발신]\n삼성가족카드승인1234\n03/24 18:45\n10,000원\n일시불\n소문난우동","expected":{"amount":10000,"currency":"KRW","merchant":"소문난우동","card":"삼성가족카드(1234)","month":3,"day":24,"hour":18,"minute":45,"isCancel":false,"isPayment":true},"confidence":"seen_in_source"},{"issuer":"삼성카드","kind":"card","text":"[Web발신]\n홍*동님\n삼성법인1234\n04/22 19:56\n찌개애감동\n16,000원\n일시불\n잔액\n4,968,160원","expected":{"amount":16000,"currency":"KRW","merchant":"찌개애감동","card":"삼성법인(1234)","month":4,"day":22,"hour":19,"minute":56,"isCancel":false,"isPayment":true},"confidence":"seen_in_source"},{"issuer":"삼성카드","kind":"overseas","text":"[Web발신]\n삼성1234해외승인 홍*동\nUSD 22.00\n07/02 09:06 ANTHROPIC,PBC","expected":{"amount":22.0,"currency":"USD","merchant":"ANTHROPIC,PBC","card":"삼성(1234)","month":7,"day":2,"hour":9,"minute":6,"isCancel":false,"isPayment":true},"confidence":"seen_in_source"},{"issuer":"삼성카드","kind":"cancel","text":"[Web발신]\n삼성1234취소 홍*동\n-12,300원 일시불\n11/10 12:30 스타벅스\n누적1,222,267원","expected":{"amount":12300,"currency":"KRW","merchant":"스타벅스","card":"삼성(1234)","month":11,"day":10,"hour":12,"minute":30,"isCancel":true,"isPayment":false},"confidence":"structure_from_real"},{"issuer":"삼성카드","kind":"cancel","text":"[Web발신]\n[삼성카드]1234취소\n10/29 하이마트\n-2,219,800원\n6개월","expected":{"amount":2219800,"currency":"KRW","merchant":"하이마트","card":"삼성카드(1234)","month":10,"day":29,"hour":null,"minute":null,"isCancel":true,"isPayment":false},"confidence":"structure_from_real"},{"issuer":"삼성카드","kind":"notice","text":"[Web발신]\n[삼성카드]1234\n자동결제 11/10접수\n넷플릭스\n17,000원","expected":{"amount":17000,"currency":"KRW","merchant":"넷플릭스","card":"삼성카드(1234)","month":11,"day":10,"hour":null,"minute":null,"isCancel":false,"isPayment":true},"confidence":"structure_from_real"},{"issuer":"현대카드","kind":"card","text":"[Web발신]\n[현대카드]-승인\n홍*동님\n1,500원(일시불)\n마노핀익스프레스신림\n누적:354,220원","expected":{"amount":1500,"currency":"KRW","merchant":"마노핀익스프레스신림","card":"현대카드","month":null,"day":null,"hour":null,"minute":null,"isCancel":false,"isPayment":true},"confidence":"seen_in_source"},{"issuer":"현대카드","kind":"card","text":"현대 ZERO 승인\n2,500원 일시불\n04/10 13:15\n코레일유통서울지사\n누적 560,852원\n0.7%할인","expected":{"amount":2500,"currency":"KRW","merchant":"코레일유통서울지사","card":"현대 ZERO","month":4,"day":10,"hour":13,"minute":15,"isCancel":false,"isPayment":true},"confidence":"seen_in_source"},{"issuer":"현대카드","kind":"card","text":"[Web발신]\n현대카드 M 승인\n홍*동\n12,300원 일시불\n11/10 12:30\n스타벅스\n누적1,234,567원","expected":{"amount":12300,"currency":"KRW","merchant":"스타벅스","card":"현대카드 M","month":11,"day":10,"hour":12,"minute":30,"isCancel":false,"isPayment":true},"confidence":"structure_from_real"},{"issuer":"현대카드","kind":"card","text":"[Web발신]\n가나다상사 1234  승인\n홍*동님\n09/16 11:29\n14,000원 일시불\n명가냉면선릉점","expected":{"amount":14000,"currency":"KRW","merchant":"명가냉면선릉점","card":"현대카드 법인(1234)","month":9,"day":16,"hour":11,"minute":29,"isCancel":false,"isPayment":true},"confidence":"seen_in_source"},{"issuer":"현대카드","kind":"card","text":"[Web발신]\n[가나다상사] 승인\n1234 홍*동님\n16,750원 일시불\n오늘은닭\n잔여한도: 476,000원","expected":{"amount":16750,"currency":"KRW","merchant":"오늘은닭","card":"현대카드 법인(1234)","month":null,"day":null,"hour":null,"minute":null,"isCancel":false,"isPayment":true},"confidence":"seen_in_source"},{"issuer":"현대카드","kind":"card","text":"[Web발신]\n[현대카드]-승인\n홍*동님\n699,200원(일시불)\nBSP대한항공(￦)\n누적:844,350원","expected":{"amount":699200,"currency":"KRW","merchant":"BSP대한항공","card":"현대카드","month":null,"day":null,"hour":null,"minute":null,"isCancel":false,"isPayment":true},"confidence":"seen_in_source"},{"issuer":"현대카드","kind":"card","text":"[Web발신]\n스마일카드승인 홍*동 26,800원 일시불 11/10 14:29 온라인몰 누적100,000원 1.0%적립","expected":{"amount":26800,"currency":"KRW","merchant":"온라인몰","card":"스마일카드","month":11,"day":10,"hour":14,"minute":29,"isCancel":false,"isPayment":true},"confidence":"structure_from_real"},{"issuer":"현대카드","kind":"overseas","text":"[현대카드] 해외승인 홍*동님 12/11 17:48 USD 20.63 aliexpress","expected":{"amount":20.63,"currency":"USD","merchant":"aliexpress","card":"현대카드","month":12,"day":11,"hour":17,"minute":48,"isCancel":false,"isPayment":true},"confidence":"inferred"},{"issuer":"현대카드","kind":"cancel","text":"[Web발신]\n현대카드 MX Black 취소 홍*동\n27,000원 일시불\n06/28 11:51\n주식회사위대","expected":{"amount":27000,"currency":"KRW","merchant":"주식회사위대","card":"현대카드 MX Black","month":6,"day":28,"hour":11,"minute":51,"isCancel":true,"isPayment":false},"confidence":"seen_in_source"},{"issuer":"현대카드","kind":"cancel","text":"[현대카드] 홍*동님 12/22 KCP - 쿠팡 사용 4,930원 취소처리되었습니다","expected":{"amount":4930,"currency":"KRW","merchant":"KCP - 쿠팡","card":"현대카드","month":12,"day":22,"hour":null,"minute":null,"isCancel":true,"isPayment":false},"confidence":"structure_from_real"},{"issuer":"현대카드","kind":"decline","text":"[Web발신] [현대카드] 카드 승인거절 안내 홍*동 회원님, 거래정지된 카드가 사용되어 승인 거절 처리되었습니다. [상세안내] - 사용카드 : olleh-현대카드M (카드번호 뒷자리 1234) - 사용일자 : 2017/08/07 - 사용처 : 씨유성수사랑점 - 사용금액 : 15,000 원 [문의] : 1577-6200","expected":{"amount":15000,"currency":"KRW","merchant":"씨유성수사랑점","card":"현대카드M(1234)","month":8,"day":7,"hour":null,"minute":null,"isCancel":false,"isPayment":false},"confidence":"seen_in_source"},{"issuer":"현대카드","kind":"notice","text":"[Web발신] [현대카드] 홍*동 회원님 05/02 결제예정 71,450원(04/24기준) 우리은행-명세서발송 04/24","expected":{"amount":71450,"currency":"KRW","merchant":null,"card":"현대카드","month":5,"day":2,"hour":null,"minute":null,"isCancel":false,"isPayment":false},"confidence":"seen_in_source"},{"issuer":"롯데카드","kind":"card","text":"[Web발신] 롯데 홍*동(8*4*) 73,000원 일시불 09/12 16:09 누적73,000원 코리아수산물","expected":{"amount":73000,"currency":"KRW","merchant":"코리아수산물","card":"롯데(8*4*)","month":9,"day":12,"hour":16,"minute":9,"isCancel":false,"isPayment":true},"confidence":"seen_in_source"},{"issuer":"롯데카드","kind":"card","text":"롯데1234 승인\n5,200원 일시불\n09/15 18:31\n월드크리닝 롯데마트","expected":{"amount":5200,"currency":"KRW","merchant":"월드크리닝 롯데마트","card":"롯데(1234)","month":9,"day":15,"hour":18,"minute":31,"isCancel":false,"isPayment":true},"confidence":"seen_in_source"},{"issuer":"롯데카드","kind":"card","text":"[Web발신]\n(주)가나다트립\n250,158원 승인\n홍*동 롯데8*2*\n일시불 11/10 13:45","expected":{"amount":250158,"currency":"KRW","merchant":"(주)가나다트립","card":"롯데(8*2*)","month":11,"day":10,"hour":13,"minute":45,"isCancel":false,"isPayment":true},"confidence":"structure_from_real"},{"issuer":"롯데카드","kind":"card","text":"[Web발신]\n스타벅스\n12,300원 승인\n홍*동 롯데1*2*\n3개월 11/10 13:45\n누적100,000원","expected":{"amount":12300,"currency":"KRW","merchant":"스타벅스","card":"롯데(1*2*)","month":11,"day":10,"hour":13,"minute":45,"isCancel":false,"isPayment":true},"confidence":"structure_from_real"},{"issuer":"롯데카드","kind":"overseas","text":"ADOBE\nKRW 39,050 해외승인\n홍*동 롯데법인1234\n일시불 11/10 13:45\n누적100,000원","expected":{"amount":39050,"currency":"KRW","merchant":"ADOBE","card":"롯데법인(1234)","month":11,"day":10,"hour":13,"minute":45,"isCancel":false,"isPayment":true},"confidence":"structure_from_real"},{"issuer":"롯데카드","kind":"cancel","text":"[Web발신] 롯데8*4* 취소 홍*동 10,200원 일시불 08/21 16:10 공차 남부터미널점 누적158,730원","expected":{"amount":10200,"currency":"KRW","merchant":"공차 남부터미널점","card":"롯데(8*4*)","month":8,"day":21,"hour":16,"minute":10,"isCancel":true,"isPayment":false},"confidence":"seen_in_source"},{"issuer":"롯데카드","kind":"cancel","text":"[Web발신]\n스타벅스\n12,300원 취소완료\n홍*동 롯데1*2*\n11/10","expected":{"amount":12300,"currency":"KRW","merchant":"스타벅스","card":"롯데(1*2*)","month":11,"day":10,"hour":null,"minute":null,"isCancel":true,"isPayment":false},"confidence":"structure_from_real"},{"issuer":"롯데카드","kind":"notice","text":"[Web발신]\n[롯데카드] 홍*동님, 4월 결제대금 120,000원 중 100,000원 11/10 출금되었습니다.","expected":{"amount":100000,"currency":"KRW","merchant":null,"card":"롯데카드","month":11,"day":10,"hour":null,"minute":null,"isCancel":false,"isPayment":false},"confidence":"structure_from_real"},{"issuer":"롯데카드","kind":"notice","text":"가맹점\n0원 승인\n홍*동 롯데법인1234\n일시불 05/09 19:58\n누적250,000원","expected":{"amount":0,"currency":"KRW","merchant":"가맹점","card":"롯데법인(1234)","month":5,"day":9,"hour":19,"minute":58,"isCancel":false,"isPayment":false},"confidence":"structure_from_real"},{"issuer":"우리카드","kind":"card","text":"[Web발신] [일시불.승인] 62,900원 우리(1234)홍*동님 04/14 22:20 누적390,872원 씨제이올리브영건대","expected":{"amount":62900,"currency":"KRW","merchant":"씨제이올리브영건대","card":"우리(1234)","month":4,"day":14,"hour":22,"minute":20,"isCancel":false,"isPayment":true},"confidence":"seen_in_source"},{"issuer":"우리카드","kind":"card","text":"[Web발신] [3개월.승인] 400,000원 우리카드(1234)홍*동님 09/30 19:33 누적608,800원 뷰티앤","expected":{"amount":400000,"currency":"KRW","merchant":"뷰티앤","card":"우리카드(1234)","month":9,"day":30,"hour":19,"minute":33,"isCancel":false,"isPayment":true},"confidence":"seen_in_source"},{"issuer":"우리카드","kind":"card","text":"안내 ● 우리카드 이용안내\n우리(1234)승인\n홍*동님\n12,300원 일시불\n11/10 13:45\n스타벅스\n누적100,000원","expected":{"amount":12300,"currency":"KRW","merchant":"스타벅스","card":"우리(1234)","month":11,"day":10,"hour":13,"minute":45,"isCancel":false,"isPayment":true},"confidence":"structure_from_real"},{"issuer":"우리카드","kind":"card","text":"승인내역 [일시불.승인(1690)]05/21 21:10 3,000원 / 누적:188,800원 ㈜아성다이소","expected":{"amount":3000,"currency":"KRW","merchant":"㈜아성다이소","card":"우리(1690)","month":5,"day":21,"hour":21,"minute":10,"isCancel":false,"isPayment":true},"confidence":"seen_in_source"},{"issuer":"우리카드","kind":"check","text":"[Web발신]\n우리(8804) 체크카드승인\n홍*동님\n10,000원\n11/03 10:03\n스타벅스코리아","expected":{"amount":10000,"currency":"KRW","merchant":"스타벅스코리아","card":"우리체크(8804)","month":11,"day":3,"hour":10,"minute":3,"isCancel":false,"isPayment":true},"confidence":"seen_in_source"},{"issuer":"우리카드","kind":"cancel","text":"[Web발신] [승인취소] 5,200원 우리카드(1234)홍*동님 03/19 21:38 GS25성수테크노점","expected":{"amount":5200,"currency":"KRW","merchant":"GS25성수테크노점","card":"우리카드(1234)","month":3,"day":19,"hour":21,"minute":38,"isCancel":true,"isPayment":false},"confidence":"seen_in_source"},{"issuer":"우리카드","kind":"cancel","text":"[Web발신] 우리카드(1234)승인취소 홍*동님 5,600원 08/17 16:37 티머니택시(법인)","expected":{"amount":5600,"currency":"KRW","merchant":"티머니택시(법인)","card":"우리카드(1234)","month":8,"day":17,"hour":16,"minute":37,"isCancel":true,"isPayment":false},"confidence":"seen_in_source"},{"issuer":"우리카드","kind":"cancel","text":"[Web발신]\n우리(4575)승인취소\n홍*동님\n4562원 일시불 \n12/07 20:29\n네이버페이\n누적123,456원","expected":{"amount":4562,"currency":"KRW","merchant":"네이버페이","card":"우리(4575)","month":12,"day":7,"hour":20,"minute":29,"isCancel":true,"isPayment":false},"confidence":"seen_in_source"},{"issuer":"우리은행","kind":"bank_withdrawal","text":"우리 01/17 19:33  *954950  출금 7,580원  굿마트  잔액 604,141원","expected":{"amount":7580,"currency":"KRW","merchant":"굿마트","card":"우리은행","month":1,"day":17,"hour":19,"minute":33,"isCancel":false,"isPayment":true},"confidence":"seen_in_source"},{"issuer":"우리은행","kind":"bank_withdrawal","text":"[Web발신] WOORI 07/29 [11:24] *629644 PAY 25,000WON 아마레 BAL 7,960WON","expected":{"amount":25000,"currency":"KRW","merchant":"아마레","card":"우리은행","month":7,"day":29,"hour":11,"minute":24,"isCancel":false,"isPayment":true},"confidence":"seen_in_source"},{"issuer":"우리은행","kind":"bank_deposit","text":"우리 06/20 11:20 *954950 입금 472원 예금결산 잔액 1,199,234원","expected":{"amount":472,"currency":"KRW","merchant":"예금결산","card":"우리은행","month":6,"day":20,"hour":11,"minute":20,"isCancel":false,"isPayment":false},"confidence":"seen_in_source"},{"issuer":"하나카드","kind":"card","text":"[Web발신]\n하나(6*8*)홍*동님 04/06 15:26 씨유판교 일시불/3,500원/누적-4,645원","expected":{"amount":3500,"currency":"KRW","merchant":"씨유판교","card":"하나(6*8*)","month":4,"day":6,"hour":15,"minute":26,"isCancel":false,"isPayment":true},"confidence":"seen_in_source"},{"issuer":"하나카드","kind":"card","text":"[Web발신] 하나(1*1*) 홍*동님 일시불 25,900원 10/15 11:47 누적 282,132원 양의원","expected":{"amount":25900,"currency":"KRW","merchant":"양의원","card":"하나(1*1*)","month":10,"day":15,"hour":11,"minute":47,"isCancel":false,"isPayment":true},"confidence":"seen_in_source"},{"issuer":"하나카드","kind":"card","text":"[Web발신]\nKEB하나 홍*동님 4*6*\n일시불 30,000원\n(주)이니 11/23 09:58\n누적 2,368,397원","expected":{"amount":30000,"currency":"KRW","merchant":"(주)이니","card":"KEB하나(4*6*)","month":11,"day":23,"hour":9,"minute":58,"isCancel":false,"isPayment":true},"confidence":"seen_in_source"},{"issuer":"하나카드","kind":"card","text":"[Web발신] 하나1234 승인 가나다법 26,000원 일시불 08/18 12:59 스시가게 가용액3,432,999원","expected":{"amount":26000,"currency":"KRW","merchant":"스시가게","card":"하나(1234)","month":8,"day":18,"hour":12,"minute":59,"isCancel":false,"isPayment":true},"confidence":"seen_in_source"},{"issuer":"하나카드","kind":"card","text":"[Web발신]\n금액\n12,300원\n카드\n하나카드*\n손님명\n홍*동\n거래종류\n승인\n거래구분\n일시불\n사용처\n스타벅스\n거래시간\n11/10 13:45","expected":{"amount":12300,"currency":"KRW","merchant":"스타벅스","card":"하나카드","month":11,"day":10,"hour":13,"minute":45,"isCancel":false,"isPayment":true},"confidence":"structure_from_real"},{"issuer":"하나카드","kind":"check","text":"[Web발신] 하나5*5*체크승인 홍*동 9,000원 12/15 13:56 지에스리테일(GS25광나루점)","expected":{"amount":9000,"currency":"KRW","merchant":"지에스리테일(GS25광나루점)","card":"하나체크(5*5*)","month":12,"day":15,"hour":13,"minute":56,"isCancel":false,"isPayment":true},"confidence":"seen_in_source"},{"issuer":"하나카드","kind":"check","text":"[Web발신] 하나(0*5*) 체크승인 홍*동님 17,800원 07/28 15:12 우리마트","expected":{"amount":17800,"currency":"KRW","merchant":"우리마트","card":"하나체크(0*5*)","month":7,"day":28,"hour":15,"minute":12,"isCancel":false,"isPayment":true},"confidence":"seen_in_source"},{"issuer":"하나카드","kind":"card","text":"[Web발신] [하나카드]홍*동님 코웨이(주) 49,490원 정상처리","expected":{"amount":49490,"currency":"KRW","merchant":"코웨이(주)","card":"하나카드","month":null,"day":null,"hour":null,"minute":null,"isCancel":false,"isPayment":true},"confidence":"seen_in_source"},{"issuer":"하나카드","kind":"cancel","text":"[Web발신] 하나0*5*체크취소 홍*동 57,100원 01/02 18:12 쿠팡주식회사","expected":{"amount":57100,"currency":"KRW","merchant":"쿠팡주식회사","card":"하나체크(0*5*)","month":1,"day":2,"hour":18,"minute":12,"isCancel":true,"isPayment":false},"confidence":"seen_in_source"},{"issuer":"하나카드","kind":"cancel","text":"[Web발신] 하나카드취소 홍*동님 2021년09월04일 -109,650 쿠팡(쿠페이)_KCP","expected":{"amount":109650,"currency":"KRW","merchant":"쿠팡(쿠페이)_KCP","card":"하나카드","month":9,"day":4,"hour":null,"minute":null,"isCancel":true,"isPayment":false},"confidence":"seen_in_source"},{"issuer":"하나카드","kind":"decline","text":"[Web발신] 하나0*5* 홍*동 59,900원 10/22 07:28 공영홈쇼핑(ARS무이자)_이니 승인오류:할부불가","expected":{"amount":59900,"currency":"KRW","merchant":"공영홈쇼핑(ARS무이자)_이니","card":"하나(0*5*)","month":10,"day":22,"hour":7,"minute":28,"isCancel":false,"isPayment":false},"confidence":"seen_in_source"},{"issuer":"하나카드","kind":"decline","text":"[Web발신] 하나(1*1*) 홍*동님 103,960원 05/08 14:50 승인오류:한도초과","expected":{"amount":103960,"currency":"KRW","merchant":null,"card":"하나(1*1*)","month":5,"day":8,"hour":14,"minute":50,"isCancel":false,"isPayment":false},"confidence":"seen_in_source"},{"issuer":"하나카드","kind":"card","text":"쿠팡페이(쿠팡이 / 체크카드(일시불) / 05.09 13:14 ║ (결제) 33,900원","expected":{"amount":33900,"currency":"KRW","merchant":"쿠팡페이(쿠팡이","card":"하나체크","month":5,"day":9,"hour":13,"minute":14,"isCancel":false,"isPayment":true},"confidence":"seen_in_source"},{"issuer":"하나은행","kind":"bank_withdrawal","text":"[Web발신] 하나,09/10 11:17 123******45607 출금13,958원 0908_GOOGLE*i 잔액669,942원","expected":{"amount":13958,"currency":"KRW","merchant":"0908_GOOGLE*i","card":"하나은행","month":9,"day":10,"hour":11,"minute":17,"isCancel":false,"isPayment":true},"confidence":"seen_in_source"},{"issuer":"하나은행","kind":"bank_withdrawal","text":"[Web발신] 하나,09/11,02:37 123******45607 출금40,000원 한패스　　　　　 잔액201,610원","expected":{"amount":40000,"currency":"KRW","merchant":"한패스","card":"하나은행","month":9,"day":11,"hour":2,"minute":37,"isCancel":false,"isPayment":true},"confidence":"seen_in_source"},{"issuer":"하나은행","kind":"bank_withdrawal","text":"HANABANK,04/23,13:10 691******62507 W/D:1,000 스타벅스커피코 Bal.:2,495,623","expected":{"amount":1000,"currency":"KRW","merchant":"스타벅스커피코","card":"하나은행","month":4,"day":23,"hour":13,"minute":10,"isCancel":false,"isPayment":true},"confidence":"seen_in_source"},{"issuer":"하나은행","kind":"bank_deposit","text":"[Web발신] 하나,08/31,09:54 123******45607 입금420,000원 홍길동 잔액437,892원","expected":{"amount":420000,"currency":"KRW","merchant":"홍길동","card":"하나은행","month":8,"day":31,"hour":9,"minute":54,"isCancel":false,"isPayment":false},"confidence":"seen_in_source"},{"issuer":"하나은행","kind":"bank_deposit","text":"[Web발신] HANABANK,04/15,15:39 102******12307 Dep.:199,000 Bal.:199,000","expected":{"amount":199000,"currency":"KRW","merchant":null,"card":"하나은행","month":4,"day":15,"hour":15,"minute":39,"isCancel":false,"isPayment":false},"confidence":"seen_in_source"},{"issuer":"BC카드(씨티BC)","kind":"check","text":"[체크.승인]\n22,000원\n씨티BC(1*9*)홍*동님\n01/23 12:34\n매일식당","expected":{"amount":22000,"currency":"KRW","merchant":"매일식당","card":"씨티BC(1*9*)","month":1,"day":23,"hour":12,"minute":34,"isCancel":false,"isPayment":true},"confidence":"seen_in_source"},{"issuer":"BC카드(농협BC)","kind":"card","text":"[Web발신]\n농협BC(4*8*)홍*동님.\n04/14 11:51.\n일시불81,400원.\n누적금액679,780원.\n버거킹 판교유스페","expected":{"amount":81400,"currency":"KRW","merchant":"버거킹 판교유스페","card":"농협BC(4*8*)","month":4,"day":14,"hour":11,"minute":51,"isCancel":false,"isPayment":true},"confidence":"seen_in_source"},{"issuer":"부산은행(부산BC)","kind":"card","text":"부산BC(1234)\n12,300원 사용\n개인\n홍*동님\n일시불 11/10 13:45\n총누적\n100,000원\n스타벅스","expected":{"amount":12300,"currency":"KRW","merchant":"스타벅스","card":"부산BC(1234)","month":11,"day":10,"hour":13,"minute":45,"isCancel":false,"isPayment":true},"confidence":"structure_from_real"},{"issuer":"BC카드","kind":"card","text":"[Web발신]\nBC카드(1234)승인\n홍*동님\n12,000원 일시불\n11/10 12:30\n가나다식당\n누적300,000원","expected":{"amount":12000,"currency":"KRW","merchant":"가나다식당","card":"BC카드(1234)","month":11,"day":10,"hour":12,"minute":30,"isCancel":false,"isPayment":true},"confidence":"inferred"},{"issuer":"NH농협카드","kind":"check","text":"[Web발신]\nNH카드2*7*승인\n홍*동\n10,000원 체크\n03/16 00:44\n(주)가나다커뮤니케이션즈","expected":{"amount":10000,"currency":"KRW","merchant":"(주)가나다커뮤니케이션즈","card":"NH카드(2*7*)","month":3,"day":16,"hour":0,"minute":44,"isCancel":false,"isPayment":true},"confidence":"seen_in_source"},{"issuer":"NH농협카드","kind":"check","text":"[Web발신]\nNH카드2*7*승인 홍*동 2,000원 체크\nNH포인트 14적립예정\n03/10 08:32\n메가엠지씨커피 가","expected":{"amount":2000,"currency":"KRW","merchant":"메가엠지씨커피 가","card":"NH카드(2*7*)","month":3,"day":10,"hour":8,"minute":32,"isCancel":false,"isPayment":true},"confidence":"seen_in_source"},{"issuer":"NH농협카드","kind":"check","text":"[Web발신]\nNH카드7*9*승인\n홍*동\n12,350원 체크\n12/06 20:37\n세븐일레븐 고대안암고 \n잔액222,210원","expected":{"amount":12350,"currency":"KRW","merchant":"세븐일레븐 고대안암고","card":"NH카드(7*9*)","month":12,"day":6,"hour":20,"minute":37,"isCancel":false,"isPayment":true},"confidence":"seen_in_source"},{"issuer":"NH농협카드","kind":"card","text":"[Web발신]\nNH카드1*2*신용승인\n홍*동\n12,300원\n11/10 13:45\n스타벅스\n총누적100,000원","expected":{"amount":12300,"currency":"KRW","merchant":"스타벅스","card":"NH카드(1*2*)","month":11,"day":10,"hour":13,"minute":45,"isCancel":false,"isPayment":true},"confidence":"structure_from_real"},{"issuer":"NH농협카드","kind":"check","text":"[Web발신]\nNH카드5*6*승인\n홍*동 8,000원 체크\n(지역화폐 8,000원 사용)\n11/10 13:45\n더벤티 영천시","expected":{"amount":8000,"currency":"KRW","merchant":"더벤티 영천시","card":"NH카드(5*6*)","month":11,"day":10,"hour":13,"minute":45,"isCancel":false,"isPayment":true},"confidence":"structure_from_real"},{"issuer":"NH농협카드","kind":"cancel","text":"[Web발신]\nNH카드1*2*승인취소\n홍*동\n12,300원\n11/10 13:45\n스타벅스","expected":{"amount":12300,"currency":"KRW","merchant":"스타벅스","card":"NH카드(1*2*)","month":11,"day":10,"hour":13,"minute":45,"isCancel":true,"isPayment":false},"confidence":"structure_from_real"},{"issuer":"NH농협은행","kind":"bank_withdrawal","text":"[Web발신] 농협 출금701,000원 08/22 22:35 352-****-1234-83 한패스오픈뱅 잔액4,308,001원","expected":{"amount":701000,"currency":"KRW","merchant":"한패스오픈뱅","card":"농협","month":8,"day":22,"hour":22,"minute":35,"isCancel":false,"isPayment":true},"confidence":"seen_in_source"},{"issuer":"NH농협은행","kind":"bank_withdrawal","text":"[Web발신] 농협07/22 20:18  352-****-1234-93  자동출금16,421원 (LGU+인터넷)  잔액51,089원","expected":{"amount":16421,"currency":"KRW","merchant":"LGU+인터넷","card":"농협","month":7,"day":22,"hour":20,"minute":18,"isCancel":false,"isPayment":true},"confidence":"seen_in_source"},{"issuer":"NH농협은행","kind":"bank_withdrawal","text":"농협 출금 5000원\n08/31 19:01 123-1234-1234-12\n잔액 200000원","expected":{"amount":5000,"currency":"KRW","merchant":null,"card":"농협","month":8,"day":31,"hour":19,"minute":1,"isCancel":false,"isPayment":true},"confidence":"seen_in_source"},{"issuer":"NH농협은행","kind":"bank_deposit","text":"[Web발신]  농협 입금73,000원  08/14 23:34  352-****-1234-93  홍길동  잔액123,189원","expected":{"amount":73000,"currency":"KRW","merchant":"홍길동","card":"농협","month":8,"day":14,"hour":23,"minute":34,"isCancel":false,"isPayment":false},"confidence":"seen_in_source"},{"issuer":"IBK기업은행","kind":"bank_withdrawal","text":"[Web발신] 2021/08/19 04:55 출금 11,000원 잔액 1,003,145원 홍길동 123***45601015 기업","expected":{"amount":11000,"currency":"KRW","merchant":"홍길동","card":"기업","month":8,"day":19,"hour":4,"minute":55,"isCancel":false,"isPayment":true},"confidence":"seen_in_source"},{"issuer":"IBK기업은행","kind":"bank_deposit","text":"[Web발신] 2021/08/17 19:00 입금 1,000원. 잔액 1,014,145원 홍길동 123***45601015 기업","expected":{"amount":1000,"currency":"KRW","merchant":"홍길동","card":"기업","month":8,"day":17,"hour":19,"minute":0,"isCancel":false,"isPayment":false},"confidence":"seen_in_source"},{"issuer":"IBK기업은행카드","kind":"check","text":"[Web발신]\nIBK체크(1234)\n홍*동님\n11/10 12:30\n12,000원 일시불\n가나다식당","expected":{"amount":12000,"currency":"KRW","merchant":"가나다식당","card":"IBK체크(1234)","month":11,"day":10,"hour":12,"minute":30,"isCancel":false,"isPayment":true},"confidence":"inferred"},{"issuer":"씨티카드","kind":"card","text":"[Web발신]\n씨티카드(1234*56*)\n홍*동님\n11/10 13:45\n일시불 12,300원\n스타벅스","expected":{"amount":12300,"currency":"KRW","merchant":"스타벅스","card":"씨티카드(1234*56*)","month":11,"day":10,"hour":13,"minute":45,"isCancel":false,"isPayment":true},"confidence":"structure_from_real"},{"issuer":"카카오뱅크","kind":"check","text":"[Web발신]\n[카카오뱅크] 카드결제\n홍*동(1234)\n11/10 13:45\n12,300원\n스타벅스\n잔액 100,000원","expected":{"amount":12300,"currency":"KRW","merchant":"스타벅스","card":"카카오뱅크(1234)","month":11,"day":10,"hour":13,"minute":45,"isCancel":false,"isPayment":true},"confidence":"structure_from_real"},{"issuer":"카카오뱅크","kind":"bank_withdrawal","text":"[Web발신]\n[카카오뱅크]\n홍*동(1234)\n11/10 13:45\n출금 12,300원\n스타벅스\n잔액 100,000원","expected":{"amount":12300,"currency":"KRW","merchant":"스타벅스","card":"카카오뱅크(1234)","month":11,"day":10,"hour":13,"minute":45,"isCancel":false,"isPayment":true},"confidence":"structure_from_real"},{"issuer":"카카오뱅크","kind":"bank_withdrawal","text":"출금 1,450,770원 입출금통장(1234) → 홍길동현대카드 잔액 825,430원","expected":{"amount":1450770,"currency":"KRW","merchant":"홍길동현대카드","card":"카카오뱅크 입출금통장(1234)","month":null,"day":null,"hour":null,"minute":null,"isCancel":false,"isPayment":true},"confidence":"seen_in_source"},{"issuer":"카카오뱅크","kind":"bank_deposit","text":"입금 100,000원\n홍길동 → 입출금통장(1234)\n잔액 4,514,631원","expected":{"amount":100000,"currency":"KRW","merchant":"홍길동","card":"카카오뱅크 입출금통장(1234)","month":null,"day":null,"hour":null,"minute":null,"isCancel":false,"isPayment":false},"confidence":"seen_in_source"},{"issuer":"토스뱅크","kind":"check","text":"토스뱅크 체크카드 결제 12,000원","expected":{"amount":12000,"currency":"KRW","merchant":null,"card":"토스뱅크 체크카드","month":null,"day":null,"hour":null,"minute":null,"isCancel":false,"isPayment":true},"confidence":"inferred"},{"issuer":"토스뱅크","kind":"bank_withdrawal","text":"토스뱅크\n홍길동님에게 30,000원을 보냈어요","expected":{"amount":30000,"currency":"KRW","merchant":"홍길동","card":"토스뱅크","month":null,"day":null,"hour":null,"minute":null,"isCancel":false,"isPayment":true},"confidence":"inferred"},{"issuer":"토스뱅크","kind":"bank_deposit","text":"토스뱅크\n홍길동님이 45,000원을 보냈어요\n잔액 1,045,000원","expected":{"amount":45000,"currency":"KRW","merchant":"홍길동","card":"토스뱅크","month":null,"day":null,"hour":null,"minute":null,"isCancel":false,"isPayment":false},"confidence":"inferred"},{"issuer":"케이뱅크","kind":"bank_withdrawal","text":"[Web발신]\n[케이뱅크] 출금\n12,000원\n11/10 12:30\n가나다식당\n잔액 1,234,567원","expected":{"amount":12000,"currency":"KRW","merchant":"가나다식당","card":"케이뱅크","month":11,"day":10,"hour":12,"minute":30,"isCancel":false,"isPayment":true},"confidence":"inferred"},{"issuer":"케이뱅크","kind":"check","text":"[케이뱅크] 체크카드 승인\n12,000원\n11/10 12:30 가나다식당","expected":{"amount":12000,"currency":"KRW","merchant":"가나다식당","card":"케이뱅크 체크","month":11,"day":10,"hour":12,"minute":30,"isCancel":false,"isPayment":true},"confidence":"inferred"},{"issuer":"광주은행카드","kind":"card","text":"광주BC(1234)\n12,300원 사용\n개인\n홍*동님\n일시불 11/10 13:45\n총누적\n100,000원\n가나다식당","expected":{"amount":12300,"currency":"KRW","merchant":"가나다식당","card":"광주BC(1234)","month":11,"day":10,"hour":13,"minute":45,"isCancel":false,"isPayment":true},"confidence":"inferred"},{"issuer":"전북은행카드(JB)","kind":"card","text":"전북BC(1234)\n12,300원 사용\n개인\n홍*동님\n일시불 11/10 13:45\n총누적\n100,000원\n가나다식당","expected":{"amount":12300,"currency":"KRW","merchant":"가나다식당","card":"전북BC(1234)","month":11,"day":10,"hour":13,"minute":45,"isCancel":false,"isPayment":true},"confidence":"inferred"},{"issuer":"대구은행카드(iM뱅크)","kind":"card","text":"대구BC(1234)\n12,300원 사용\n개인\n홍*동님\n일시불 11/10 13:45\n총누적\n100,000원\n가나다식당","expected":{"amount":12300,"currency":"KRW","merchant":"가나다식당","card":"대구BC(1234)","month":11,"day":10,"hour":13,"minute":45,"isCancel":false,"isPayment":true},"confidence":"inferred"},{"issuer":"경남은행카드","kind":"card","text":"경남BC(1234)\n12,300원 사용\n개인\n홍*동님\n일시불 11/10 13:45\n총누적\n100,000원\n가나다식당","expected":{"amount":12300,"currency":"KRW","merchant":"가나다식당","card":"경남BC(1234)","month":11,"day":10,"hour":13,"minute":45,"isCancel":false,"isPayment":true},"confidence":"inferred"},{"issuer":"새마을금고 MG체크","kind":"check","text":"[Web발신] MG체크카드(1234) 홍*동님 3,960원승인(계좌잔액236,739원)11/08.23:07 GS25성수테크노점","expected":{"amount":3960,"currency":"KRW","merchant":"GS25성수테크노점","card":"MG체크카드(1234)","month":11,"day":8,"hour":23,"minute":7,"isCancel":false,"isPayment":true},"confidence":"seen_in_source"},{"issuer":"새마을금고 MG체크","kind":"check","text":"[Web발신] MG체크카드(1234) 홍*동님 40,000원승인(계좌잔액184,239원)04/09.18:36 더스크린골프","expected":{"amount":40000,"currency":"KRW","merchant":"더스크린골프","card":"MG체크카드(1234)","month":4,"day":9,"hour":18,"minute":36,"isCancel":false,"isPayment":true},"confidence":"seen_in_source"},{"issuer":"새마을금고 MG체크","kind":"cancel","text":"[Web발신] [승인취소] MG체크카드(1234).홍*동님. 89,000원. 07/02.취소완료. 롯데쇼핑(주)잠실점","expected":{"amount":89000,"currency":"KRW","merchant":"롯데쇼핑(주)잠실점","card":"MG체크카드(1234)","month":7,"day":2,"hour":null,"minute":null,"isCancel":true,"isPayment":false},"confidence":"seen_in_source"},{"issuer":"새마을금고 MG체크","kind":"decline","text":"[Web발신] 승인거절(MG체크카드) - 홍*동님.체크카드 계좌잔액 부족. 계좌잔액 확인후 재거래 바랍니","expected":{"amount":null,"currency":"KRW","merchant":null,"card":"MG체크카드","month":null,"day":null,"hour":null,"minute":null,"isCancel":false,"isPayment":false},"confidence":"seen_in_source"},{"issuer":"새마을금고","kind":"bank_withdrawal","text":"[Web발신]\n[새마을금고] 1234*5678 입출금알림수수료 500원 출금 1234*5678 11/10 13:45 잔액100,000원","expected":{"amount":500,"currency":"KRW","merchant":"입출금알림수수료","card":"새마을금고(1234*5678)","month":11,"day":10,"hour":13,"minute":45,"isCancel":false,"isPayment":true},"confidence":"structure_from_real"},{"issuer":"우체국 체크","kind":"check","text":"[Web발신]\n우체국체크(1234)승인\n홍*동님\n12,000원\n11/10 12:30\n가나다식당\n잔액 300,000원","expected":{"amount":12000,"currency":"KRW","merchant":"가나다식당","card":"우체국체크(1234)","month":11,"day":10,"hour":12,"minute":30,"isCancel":false,"isPayment":true},"confidence":"inferred"},{"issuer":"신협 체크","kind":"check","text":"[Web발신]\n신협체크(1234)승인\n홍*동님\n12,000원\n11/10 12:30\n가나다식당\n잔액 300,000원","expected":{"amount":12000,"currency":"KRW","merchant":"가나다식당","card":"신협체크(1234)","month":11,"day":10,"hour":12,"minute":30,"isCancel":false,"isPayment":true},"confidence":"inferred"},{"issuer":"수협","kind":"check","text":"[Web발신]\n수협BC(1234)승인\n홍*동님\n12,000원 체크\n11/10 12:30\n가나다식당","expected":{"amount":12000,"currency":"KRW","merchant":"가나다식당","card":"수협BC(1234)","month":11,"day":10,"hour":12,"minute":30,"isCancel":false,"isPayment":true},"confidence":"inferred"},{"issuer":"SC제일은행","kind":"check","text":"[Web발신]\nSC제일체크(1234)\n홍*동님\n11/10 12:30\n12,000원\n가나다식당 승인","expected":{"amount":12000,"currency":"KRW","merchant":"가나다식당","card":"SC제일체크(1234)","month":11,"day":10,"hour":12,"minute":30,"isCancel":false,"isPayment":true},"confidence":"inferred"},{"issuer":"카카오페이","kind":"pay_app","text":"[카카오페이] 결제 완료\n가나다식당\n12,000원\n11/10 12:30","expected":{"amount":12000,"currency":"KRW","merchant":"가나다식당","card":"카카오페이","month":11,"day":10,"hour":12,"minute":30,"isCancel":false,"isPayment":true},"confidence":"inferred"},{"issuer":"네이버페이","kind":"pay_app","text":"[네이버페이] 결제완료\n가나다스토어\n25,000원","expected":{"amount":25000,"currency":"KRW","merchant":"가나다스토어","card":"네이버페이","month":null,"day":null,"hour":null,"minute":null,"isCancel":false,"isPayment":true},"confidence":"inferred"},{"issuer":"토스페이","kind":"pay_app","text":"토스페이\n가나다식당에서 12,000원 결제했어요","expected":{"amount":12000,"currency":"KRW","merchant":"가나다식당","card":"토스페이","month":null,"day":null,"hour":null,"minute":null,"isCancel":false,"isPayment":true},"confidence":"inferred"},{"issuer":"우리카드","kind":"card","text":"[Web발신]\n우리(4575)승인\n홍*동님\n4,562원 일시불\n12/07 20:29\n네이버페이\n누적123,456원","expected":{"amount":4562,"currency":"KRW","merchant":"네이버페이","card":"우리(4575)","month":12,"day":7,"hour":20,"minute":29,"isCancel":false,"isPayment":true},"confidence":"inferred"},{"issuer":"KSNET","kind":"notice","text":"[Web발신]\nKSNET 마이장부 신용카드승인 12건 340,000원 매출접수 집계","expected":{"amount":340000,"currency":"KRW","merchant":null,"card":null,"month":null,"day":null,"hour":null,"minute":null,"isCancel":false,"isPayment":false},"confidence":"structure_from_real"},{"issuer":"신한카드","kind":"notice","text":"[Web발신] [신한카드] 인증번호 [123456]를 입력해 주세요. 승인 요청 3분 내 입력","expected":{"amount":null,"currency":"KRW","merchant":null,"card":"신한카드","month":null,"day":null,"hour":null,"minute":null,"isCancel":false,"isPayment":false},"confidence":"inferred"}]
"""#
}

/// 앱마다 넣을 결제 알림 고르기(PAS1113A01). 값은 꾸민 것.
final class PaymentAlertSourcesTests: XCTestCase {
    private var defaults: UserDefaults!

    override func setUp() {
        defaults = UserDefaults(suiteName: "PaymentAlertSourcesTests")
        defaults.removePersistentDomain(forName: "PaymentAlertSourcesTests")
    }

    func testShortcutPrefixGivesTheAppAndTheBody() {
        let split = PaymentAlertSources.split("[앱: 인천e음]\n결제 완료 5,000원\n가나다식당")
        XCTAssertEqual(split.source, "인천e음")
        XCTAssertEqual(split.body, "결제 완료 5,000원\n가나다식당")
        XCTAssertEqual(PaymentAlertSources.split("[앱:토스] 출금 3,000원").source, "토스")
        XCTAssertNil(PaymentAlertSources.split("[앱: ]\n결제 완료 5,000원").source, "빈 앱 이름은 모르는 앱")
        let plain = PaymentAlertSources.split("[Web발신]\n신한카드 승인 5,000원")
        XCTAssertNil(plain.source)
        XCTAssertEqual(plain.body, "[Web발신]\n신한카드 승인 5,000원", "문자의 머리말은 그대로 둔다")
    }

    func testNewAppStartsWithBothKindsAndUnknownAppIsAllowed() {
        XCTAssertTrue(PaymentAlertSources.allows("인천e음", income: false, defaults: defaults))
        PaymentAlertSources.seen("인천e음", now: Date(timeIntervalSince1970: 0), defaults: defaults)
        PaymentAlertSources.seen("인천e음", now: Date(timeIntervalSince1970: 60), defaults: defaults)
        let list = PaymentAlertSources.all(defaults)
        XCTAssertEqual(list.count, 1)
        XCTAssertEqual(list.first?.lastSeen, Date(timeIntervalSince1970: 60))
        XCTAssertTrue(PaymentAlertSources.allows("인천e음", income: false, defaults: defaults))
        XCTAssertTrue(PaymentAlertSources.allows(nil, income: true, defaults: defaults))
        XCTAssertTrue(PaymentAlertSources.allows("처음 보는 앱", income: true, defaults: defaults))
    }

    func testExpandedShortcutKeepsEverySourceAfterTheFirstForty() {
        for index in 1...94 {
            let app = "시험금융\(index)"
            let notice = PaymentAlertSources.split("[앱: \(app)] 결제 완료 3,000원 예시상점")
            XCTAssertEqual(notice.source, app)
            XCTAssertEqual(notice.body, "결제 완료 3,000원 예시상점")
            PaymentAlertSources.seen(notice.source, defaults: defaults)
        }
        let saved = PaymentAlertSources.all(defaults)
        XCTAssertEqual(saved.map(\.name), (1...94).map { "시험금융\($0)" })
        XCTAssertFalse(saved.contains(where: \.reviewsWithAI))
    }

    func testManyFinancialAppsPreserveChosenSettings() throws {
        typealias Sources = PaymentAlertSources
        let pinned: [Sources.Source] = [
            .init(name: Sources.smsName, lastSeen: .distantPast),
            .init(name: "가상은행", expense: false, lastSeen: .distantPast),
            .init(name: "가상카드", income: false, lastSeen: .distantPast),
            .init(name: "예시은행", lastSeen: .distantPast, aiAnalysis: false),
            .init(name: "예시카드", lastSeen: .distantPast, aiAnalysis: true)
        ]
        let other = (pinned.count..<Sources.limit).map {
            Sources.Source(name: "시험\($0)", lastSeen: Date(timeIntervalSince1970: Double($0)))
        }
        defaults.set(try JSONEncoder().encode(pinned + other), forKey: Sources.key)
        Sources.seen("새은행", defaults: defaults)
        Sources.seen("새은행", defaults: defaults)
        let saved = Sources.all(defaults)
        XCTAssertEqual(Sources.sharedLimit, 40)
        XCTAssertGreaterThanOrEqual(saved.count, 100)
        XCTAssertEqual(saved.count, Sources.limit)
        XCTAssertEqual(Array(saved.prefix(pinned.count)), pinned)
        XCTAssertFalse(saved.contains { $0.name == other.first?.name })
        XCTAssertFalse(Sources.allows("가상카드", income: true, defaults: defaults))
        XCTAssertFalse(Sources.allows("가상은행", income: false, defaults: defaults))
        XCTAssertEqual(saved.filter { $0.name == "새은행" }.count, 1)
        XCTAssertFalse(Sources.allowsAIReview("새은행", defaults: defaults))
    }

    func testFullListOfCustomSettingsIsPreserved() throws {
        let list = (0..<PaymentAlertSources.limit).map {
            PaymentAlertSources.Source(name: "시험\($0)", expense: false, lastSeen: .distantPast)
        }
        defaults.set(try JSONEncoder().encode(list), forKey: PaymentAlertSources.key)
        PaymentAlertSources.seen("새은행", defaults: defaults)
        XCTAssertEqual(PaymentAlertSources.all(defaults), list)
    }

    func testTurnedOffKindIsNotAllowed() {
        PaymentAlertSources.seen("토스", defaults: defaults)
        var source = PaymentAlertSources.all(defaults)[0]
        source.income = false
        PaymentAlertSources.set(source, defaults: defaults)
        XCTAssertFalse(PaymentAlertSources.allows("토스", income: true, defaults: defaults))
        XCTAssertTrue(PaymentAlertSources.allows("토스", income: false, defaults: defaults))
        XCTAssertTrue(PaymentAlertSources.allows(" 토스 ", income: false, defaults: defaults))
        PaymentAlertSources.remove("토스", defaults: defaults)
        XCTAssertTrue(PaymentAlertSources.allows("토스", income: true, defaults: defaults))
    }

    func testOldInboxItemsWithoutSourceStillDecode() throws {
        let old = #"[{"id":"7B0B8E33-3C55-4E9C-9F6D-2B7C0B1E5A11","text":"결제 완료 5,000원","receivedAt":0,"outcome":"unread","message":"m","ruleRequested":false}]"#
        let items = try JSONDecoder().decode([PaymentInbox.Item].self, from: Data(old.utf8))
        XCTAssertNil(items[0].source)
        XCTAssertNil(items[0].choice)
        let written = String(decoding: try JSONEncoder().encode(items), as: UTF8.self)
        XCTAssertFalse(written.contains("source"), "없는 칸은 쓰지 않는다")
    }

    @MainActor
    func testChoosingIncomeMakesAnIncomeEntryNamedAfterTheApp() {
        var item = PaymentInbox.Item(text: "적립 1,200원 들어왔어요", receivedAt: Date(timeIntervalSince1970: 1_000), outcome: .skipped, message: "m")
        item.source = "가나다페이"
        let entry = PaymentInboxChoice.entry(for: item, income: true)
        XCTAssertEqual(entry?.amount, 1_200)
        XCTAssertEqual(entry?.kind, .income)
        XCTAssertEqual(entry?.occurredAt, Date(timeIntervalSince1970: 1_000))
        XCTAssertEqual(PaymentInboxChoice.entry(for: item, income: false)?.kind, .expense)
        XCTAssertNil(PaymentInboxChoice.entry(for: .init(text: "안녕하세요", receivedAt: .now, outcome: .skipped, message: ""), income: false))
    }
}
