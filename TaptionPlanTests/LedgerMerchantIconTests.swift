import Synchronization
import UIKit
import XCTest
@testable import TaptionPlan

/// 가계부 컬러 아이콘 분류(대표 지시 2026-11-21). 가맹점 이름은 모두 지어낸 것이다.
final class LedgerMerchantIconTests: XCTestCase {
    private func kind(_ title: String, place: String? = nil, category: LedgerCategory = .other, transfer: Bool = false) -> LedgerMerchantKind? {
        LedgerMerchantKind.classify(title: title, place: place, category: category, isTransfer: transfer)
    }

    func testKakaoCardApprovalKeepsMoreSpecificMerchantsAndTransfers() {
        XCTAssertEqual(kind("카카오가상서비스 (카드 모의 승인)"), .kakao)
        XCTAssertEqual(kind("Kakao Pay"), .kakao)
        XCTAssertEqual(kind("카카오T 택시 (카드 모의 승인)"), .car)
        XCTAssertEqual(kind("카카오뱅크"), .bank)
        XCTAssertEqual(kind("카카오페이", place: "상상커피"), .coffee)
        XCTAssertNil(kind("카카오닙스 (카드 모의 승인)"))
        XCTAssertNil(kind("카카오페이", transfer: true))
        XCTAssertNil(LedgerMerchantKind.classify(title: "모의상회", note: "카카오페이"))
    }

    func testMedicalAndPharmacyAreSeparated() {
        XCTAssertEqual(kind("하늘정형외과의원"), .hospital)
        XCTAssertEqual(kind("바른치과"), .hospital)
        XCTAssertEqual(kind("햇살약국"), .pharmacy)
        XCTAssertEqual(kind("병원 앞 햇살약국"), .pharmacy, "약국이 병원보다 먼저")
    }

    func testTransportKindsAreSeparated() {
        XCTAssertEqual(kind("시내버스 운임"), .bus)
        XCTAssertEqual(kind("서울교통공사 지하철"), .subway)
        XCTAssertEqual(kind("카카오T 택시"), .car)
        XCTAssertEqual(kind("현대오일뱅크 가정셀프주유소 주유"), .fuel, "오일뱅크는 은행이 아니라 주유")
        XCTAssertEqual(kind("한강공영주차장"), .parking)
        XCTAssertEqual(kind("한일카페리 승선권"), .ship, "카페리는 커피숍이 아니라 배")
        XCTAssertEqual(kind("제주항공 항공권"), .airplane)
    }

    func testMealAndCoffeeAreSeparated() {
        XCTAssertEqual(kind("메가MGC커피 인천루원중암점"), .coffee)
        XCTAssertEqual(kind("스타벅스 부평역점"), .coffee)
        XCTAssertEqual(kind("해운대 돼지국밥"), .meal, "해운대는 배가 아니다")
        XCTAssertEqual(kind("페리카나 치킨"), .meal, "페리카나는 배가 아니다")
        XCTAssertEqual(kind("모모 가게", category: .cafe), .coffee, "분류가 카페면 따른다")
        XCTAssertEqual(kind("모모 가게", category: .food), .meal)
    }

    func testBankIsKeptAndUnknownStaysUnknown() {
        XCTAssertEqual(kind("카카오뱅크"), .bank)
        // 대표 지시 2026-11-23: 「수리」는 공구 그림, 마취통증의학과 같은 「○○의학과」는 병원.
        XCTAssertEqual(kind("부천아이폰수리 수리마블"), .repair)
        XCTAssertEqual(LedgerMerchantKind.repair.symbol, "wrench.and.screwdriver.fill")
        // 대표 지시 2026-11-24: 세탁소는 세탁기 그림. 수선을 함께 해도 세탁소다.
        XCTAssertEqual(kind("크린토피아 부천점"), .laundry)
        XCTAssertEqual(kind("행복세탁소"), .laundry)
        XCTAssertEqual(kind("코인빨래방"), .laundry)
        XCTAssertEqual(kind("명품세탁수선"), .laundry)
        XCTAssertEqual(kind("손세차"), .car)
        XCTAssertEqual(LedgerMerchantKind.laundry.symbol, "washer.fill")
        // 대표 지시 2026-11-24: 마트는 장바구니. 「스마트」는 마트가 아니다.
        for name in ["이마트 부천점", "롯데마트", "홈플러스 작전점", "코스트코 일산점", "이마트 트레이더스", "농협하나로마트", "동네마트"] {
            XCTAssertEqual(kind(name), .mart, name)
        }
        XCTAssertNil(kind("한빛 스마트스토어"))
        XCTAssertNil(kind("네이버 스마트스토어"), "네이버스… 가 버스가 되면 안 된다")
        XCTAssertEqual(kind("네이버 버스 예매"), .bus)
        XCTAssertEqual(LedgerMerchantKind.mart.symbol, "cart.fill")
        XCTAssertEqual(kind("더본마취통증의학과"), .hospital)
        XCTAssertEqual(kind("가정의학과의원"), .hospital)
        XCTAssertEqual(kind("카센터 정비"), .car)
        XCTAssertNil(kind("다이소 부천점", category: .shopping))
        XCTAssertNil(kind("모모 가게", category: .health), "건강 분류만으로는 병원·약국을 가르지 않는다")
    }

    /// 브리지 리뷰(20261124-0205) P1-8 표: 메모·장소가 섞였을 때와 낱말이 우연히 들어 있는 이름.
    func testFieldsAreMatchedSeparatelyAndNoteIsLastResort() {
        func kind(_ title: String, place: String? = nil, note: String? = nil) -> LedgerMerchantKind? {
            LedgerMerchantKind.classify(title: title, place: place, note: note)
        }
        XCTAssertEqual(kind("이마트 세탁세제"), .mart, "세탁세제는 세탁소가 아니다")
        XCTAssertEqual(kind("아이폰 수리", note: "세탁소 옆"), .repair, "이름으로 정해지면 메모는 보지 않는다")
        XCTAssertNil(kind("세탁기 설치비"), "세탁기는 세탁소가 아니다")
        XCTAssertEqual(kind("세탁소 세탁기 수리"), .laundry, "세탁소가 함께 있으면 세탁소")
        XCTAssertEqual(kind("카페", note: "리스 내일"), .coffee, "필드를 이어 붙여 「카페리」를 만들지 않는다")
        XCTAssertEqual(kind("카페리조트"), .coffee)
        XCTAssertNil(kind("리버스"))
        XCTAssertNil(kind("유버스"))
        XCTAssertEqual(kind("마블상회", note: "햇살약국에서 삼"), .pharmacy, "이름·장소로 못 정하면 메모를 본다")
        XCTAssertEqual(kind("마블상회", place: "바른치과", note: "스타벅스 옆"), .hospital, "장소가 메모보다 먼저")
    }

    /// 같은 리뷰 P1-9 표: 영문·하이픈 상호.
    func testEnglishAndHyphenatedMartNames() {
        for name in ["E-Mart", "GS THE FRESH", "Walmart", "Lotte Mart", "슈퍼", "동네 슈퍼", "Trader Joe's Grocery"] {
            XCTAssertEqual(kind(name), .mart, name)
        }
        XCTAssertNil(kind("Smart Store"), "smart는 마트가 아니다")
        XCTAssertNil(kind("Martin Tailor"))
        XCTAssertEqual(kind("S-OIL 셀프"), .fuel, "하이픈을 빼도 주유소는 그대로")
        XCTAssertEqual(kind("Coin Laundry"), .laundry)
        XCTAssertEqual(kind("ABC Dry Cleaners"), .laundry)
    }

    func testNormalizedRemovesNoiseOnce() {
        XCTAssertEqual(LedgerMerchantKind.normalized("  E-Mart & Co. "), "emartco")
        XCTAssertEqual(LedgerMerchantKind.normalized("네이버 스마트스토어"), "스토어")
        XCTAssertNil(LedgerMerchantKind.normalized("  "))
        XCTAssertNil(LedgerMerchantKind.normalized(nil))
    }

    /// 작은 배지에서 헷갈리지 않게 색 사이가 벌어져 있다(P2-9). 세탁소·마트는 다른 모든 색과 더 멀다.
    func testLaundryAndMartColorsAreFarFromTheOthers() {
        func rgb(_ hex: String) -> [Double] {
            let value = Int(hex.dropFirst(), radix: 16) ?? 0
            return [Double((value >> 16) & 0xFF), Double((value >> 8) & 0xFF), Double(value & 0xFF)]
        }
        func distance(_ a: LedgerMerchantKind, _ b: LedgerMerchantKind) -> Double {
            zip(rgb(a.tintHex), rgb(b.tintHex)).map { ($0 - $1) * ($0 - $1) }.reduce(0, +).squareRoot()
        }
        for kind in [LedgerMerchantKind.laundry, .mart] {
            for other in LedgerMerchantKind.allCases where other != kind {
                XCTAssertGreaterThan(distance(kind, other), 70, "\(kind) ↔ \(other)")
            }
        }
    }

    func testTransfersDoNotBecomeFuel() {
        XCTAssertNil(kind("주유 적립금 이체", transfer: true))
    }

    func testEveryKindHasAColorAndSymbol() {
        let hexes = LedgerMerchantKind.allCases.map(\.tintHex)
        XCTAssertEqual(Set(hexes).count, hexes.count, "색이 겹치지 않는다")
        XCTAssertTrue(LedgerMerchantKind.allCases.allSatisfy { !$0.symbol.isEmpty })
    }

    func testCurrencySymbols() {
        XCTAssertEqual(LedgerCurrencySymbol.symbol(for: "KRW"), "₩")
        XCTAssertEqual(LedgerCurrencySymbol.symbol(for: "JPY"), "¥")
        XCTAssertEqual(LedgerCurrencySymbol.symbol(for: "USD"), "$")
        XCTAssertEqual(LedgerCurrencySymbol.symbol(for: "XYZ"), "XYZ", "모르는 통화는 코드를 그대로")
    }
}

/// 구분 못 한 가맹점 이름 모으기(MER1121A01): 무엇을 모으고 무엇을 거르는가.
@MainActor
final class LedgerMerchantCollectorTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func entry(_ title: String, source: LedgerEntry.Source = .message, kind: LedgerEntry.Kind = .expense, daysAgo: Double = 1,
                       category: LedgerCategory = .other, canceled: Bool = false) -> LedgerEntry {
        var value = LedgerEntry(occurredAt: now.addingTimeInterval(-daysAgo * 86_400), amount: 5_000, title: title)
        value.source = source
        value.kind = kind
        value.category = category
        if canceled { value.canceledAt = now }
        return value
    }

    func testOnlyUnclassifiedPaymentTextExpensesAreCollectedByNameAndCount() {
        let entries = [
            entry("마블상회"), entry("마블상회"), entry("다이소 부천점", category: .shopping),
            entry("스타벅스 부평점"),                 // 종류를 아는 것은 보내지 않는다
            entry("경인고속도로 통행료"),              // 통행료
            entry("마블상회", source: .manual),        // 직접 쓴 것
            entry("마블상회", source: .assistant),     // AI가 쓴 것
            entry("월급", kind: .income),               // 수입
            entry("취소된 가게", canceled: true),       // 취소
            entry("옛 가게", daysAgo: 90),             // 기간 밖
        ]
        let pending = LedgerMerchantCollector.pending(entries: entries, reported: [], now: now)
        XCTAssertEqual(pending.items, [.init(name: "마블상회", count: 2), .init(name: "다이소 부천점", count: 1)])
        XCTAssertEqual(pending.entryIDs.count, 3)
    }

    func testReportedEntriesAreNotCountedAgain() {
        let first = entry("마블상회"), second = entry("마블상회")
        let pending = LedgerMerchantCollector.pending(entries: [first, second], reported: [first.id], now: now)
        XCTAssertEqual(pending.items, [.init(name: "마블상회", count: 1)])
    }

    func testNamesThatCouldCarryPersonalDataAreFilteredOnTheDevice() {
        for bad in ["홍*동", "김철수 4567", "a@b.com", "https://x.example", "010-1234-5678", "x", String(repeating: "가", count: 41), "카드 1234567"] {
            XCTAssertNil(LedgerMerchantCollector.clean(bad), bad)
        }
        XCTAssertEqual(LedgerMerchantCollector.clean("  부천아이폰수리   수리마블 "), "부천아이폰수리 수리마블")
        XCTAssertEqual(LedgerMerchantCollector.clean("지에스25 부평점"), "지에스25 부평점", "숫자 두 자리는 괜찮다")
    }

    func testBodyCarriesOnlyNamesAndCounts() throws {
        let data = LedgerMerchantCollector.body([.init(name: "마블상회", count: 2)])
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(Set(object.keys), ["format", "version", "items"])
        let item = try XCTUnwrap((object["items"] as? [[String: Any]])?.first)
        XCTAssertEqual(Set(item.keys), ["name", "count"], "금액·시각·분류·위치는 없다")
    }

    func testNothingIsSentWhileOffAndTheSwitchDefaultsToOff() async {
        let defaults = UserDefaults(suiteName: "LedgerMerchantCollectorTests-\(UUID().uuidString)")!
        XCTAssertFalse(LedgerMerchantCollector.isEnabled(defaults))
        let result = await LedgerMerchantCollector.sendIfDue(defaults: defaults, now: now, entries: [entry("마블상회")])
        XCTAssertEqual(result.failure, .disabled)
    }
}

/// 가계부 아이콘 요청·수정(ICN1124A02): 사용자가 고른 것만, 이름·아이콘·메모만 보낸다.
@MainActor
final class LedgerIconRequestTests: XCTestCase {
    func testPropertiesCarryOnlyNameIconsAndNote() throws {
        let props = try XCTUnwrap(LedgerIconRequest.properties(merchant: "  꽃담  플라워 ", current: "none", wanted: .other, note: "꽃집이라\n꽃 그림"))
        XCTAssertEqual(props["merchant"] as? String, "꽃담 플라워")
        XCTAssertEqual(props["request_type"] as? String, "new")
        XCTAssertEqual(props["current_icon"] as? String, "none")
        XCTAssertEqual(props["wanted_icon"] as? String, "other")
        XCTAssertEqual(props["note"] as? String, "꽃집이라 꽃 그림")
        XCTAssertEqual(Set(props.keys), ["source", "request_type", "merchant", "current_icon", "wanted_icon", "note", "app_version", "app_build"])
    }

    func testFixRequestAndRejectedNames() throws {
        let fix = try XCTUnwrap(LedgerIconRequest.properties(merchant: "더본마취통증의학과", current: "meal", wanted: .kind(.hospital), note: ""))
        XCTAssertEqual(fix["request_type"] as? String, "fix")
        XCTAssertNil(fix["note"])
        XCTAssertNil(LedgerIconRequest.properties(merchant: "홍*동 1234-5678", current: "none", wanted: .other, note: "x"))
    }

    /// 리뷰 P1-3: 지금 아이콘을 그대로 보내는 요청(same)은 화면에서 막는다. 아무것도 고르지 않았으면 보낼 수 없다.
    func testCanSendNeedsAChoiceDifferentFromCurrent() throws {
        let same = try XCTUnwrap(LedgerIconRequest.properties(merchant: "행복세탁", current: "laundry", wanted: .kind(.laundry), note: ""))
        XCTAssertEqual(same["request_type"] as? String, "same")
        XCTAssertFalse(LedgerIconRequest.canSend(merchant: "행복세탁", current: "laundry", wanted: .kind(.laundry), note: ""))
        XCTAssertFalse(LedgerIconRequest.canSend(merchant: "행복세탁", current: "laundry", wanted: nil, note: "메모"))
        XCTAssertTrue(LedgerIconRequest.canSend(merchant: "행복세탁", current: "laundry", wanted: .kind(.repair), note: ""))
        XCTAssertFalse(LedgerIconRequest.canSend(merchant: "  ", current: "none", wanted: .kind(.repair), note: ""))
        XCTAssertFalse(LedgerIconRequest.canSend(merchant: "꽃담", current: "none", wanted: .other, note: " "), "새 아이콘은 메모가 있어야 한다")
        XCTAssertTrue(LedgerIconRequest.canSend(merchant: "꽃담", current: "none", wanted: .other, note: "꽃"))
    }

    /// 리뷰 P1-4: 이름을 고쳐 적어도 그 기록의 장소 문맥으로 지금 아이콘을 본다(fix가 new로 바뀌지 않는다).
    func testCurrentIconKeepsEntryContextWhenNameIsEdited() throws {
        var entry = LedgerEntry(occurredAt: Date(timeIntervalSince1970: 1_800_000_000), amount: 30_000, title: "마블")
        entry.place = "바른치과"
        XCTAssertEqual(LedgerIconRequest.currentIcon(merchant: "마블", entry: entry), "hospital")
        XCTAssertEqual(LedgerIconRequest.currentIcon(merchant: "마블상회", entry: entry), "hospital")
        let props = try XCTUnwrap(LedgerIconRequest.properties(
            merchant: "마블상회", current: LedgerIconRequest.currentIcon(merchant: "마블상회", entry: entry), wanted: .kind(.repair), note: ""))
        XCTAssertEqual(props["request_type"] as? String, "fix")
        XCTAssertEqual(LedgerIconRequest.currentIcon(merchant: "마블상회", entry: nil), "none")
    }

    func testNoteHidesLongNumbersAndIsCut() {
        XCTAssertEqual(LedgerIconRequest.cleanNote("전화 010-1234-5678 로"), "전화 ###-####-#### 로", "하이픈으로 이은 번호는 통째로 가린다")
        XCTAssertEqual(LedgerIconRequest.cleanNote("０１０１２３４５６７８"), "###########", "전각 숫자도 가린다")
        XCTAssertEqual(LedgerIconRequest.cleanNote("카드 1234 5678"), "카드 #### ####")
        XCTAssertEqual(LedgerIconRequest.cleanNote("2층 3번 창구"), "2층 3번 창구")
        XCTAssertNil(LedgerMerchantCollector.clean("가게 ０１０１２３４"), "이름 거르기도 전각 숫자를 센다")
        XCTAssertEqual(LedgerIconRequest.cleanNote("전화 01012345678 로 연락"), "전화 ########### 로 연락")
        XCTAssertEqual(LedgerIconRequest.cleanNote("3층 가게"), "3층 가게")
        XCTAssertEqual(LedgerIconRequest.cleanNote(String(repeating: "가", count: 300)).count, LedgerIconRequest.noteLimit)
    }

    func testSendBuildsOnePostHogEvent() async {
        let captured = CapturedBodies()
        let uploader = PostHogDiagnosticsUploader { body, _ in captured.append(body); return .ok }
        let outcome = await LedgerIconRequest.send(merchant: "크린토피아", current: "none", wanted: .kind(.laundry), note: "",
                                                   config: PostHogConfig(host: "example.invalid", apiKey: "test"), uploader: uploader)
        XCTAssertEqual(outcome, .sent)
        let bodies = captured.all
        XCTAssertEqual(bodies.count, 1)
        let object = (try? JSONSerialization.jsonObject(with: bodies[0])) as? [String: Any]
        let event = (object?["batch"] as? [[String: Any]])?.first
        XCTAssertEqual(event?["event"] as? String, LedgerIconRequest.event)
        XCTAssertEqual((event?["properties"] as? [String: Any])?["wanted_icon"] as? String, "laundry")
        // 리뷰 P1-6: 진단 업로드의 익명 ID와 다른, 요청마다 새 값.
        let distinct = try? XCTUnwrap(event?["distinct_id"] as? String ?? (event?["properties"] as? [String: Any])?["distinct_id"] as? String)
        XCTAssertEqual(distinct?.hasPrefix("icon-"), true)
        XCTAssertNotEqual(distinct, PostHogUploadModel.anonymousID())
        _ = await LedgerIconRequest.send(merchant: "크린토피아", current: "none", wanted: .kind(.laundry), note: "",
                                         config: PostHogConfig(host: "example.invalid", apiKey: "test"), uploader: uploader)
        let second = ((try? JSONSerialization.jsonObject(with: captured.all[1])) as? [String: Any]).flatMap { ($0["batch"] as? [[String: Any]])?.first }
        XCTAssertNotEqual(second?["distinct_id"] as? String ?? (second?["properties"] as? [String: Any])?["distinct_id"] as? String, distinct)
        let none = await LedgerIconRequest.send(merchant: "크린토피아", current: "none", wanted: .other, note: "x", config: nil, uploader: uploader)
        XCTAssertEqual(none, .notConfigured)
    }

    func testMoreMenuHasIconRequest() {
        XCTAssertTrue(LedgerMoreMenuItem.all(language: .korean, canRequestIcon: true).contains { $0.action == .iconRequest })
        XCTAssertFalse(LedgerMoreMenuItem.all(language: .korean, canRequestIcon: false).contains { $0.action == .iconRequest }, "보낼 곳이 없으면 숨긴다")
    }
}

private final class CapturedBodies: Sendable {
    private let bodies = Mutex<[Data]>([])
    func append(_ data: Data) { bodies.withLock { $0.append(data) } }
    var all: [Data] { bodies.withLock { $0 } }
}


/// 전체 코드 리뷰(RVW1124A01)에서 나온 가계부 결함의 회귀 시험. 이름은 모두 지어낸 것이다.
@MainActor
final class LedgerReviewFixTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func expense(_ title: String, _ amount: Double, at date: Date) -> LedgerEntry {
        LedgerEntry(occurredAt: date, amount: amount, amountKRW: amount, title: title)
    }

    func testSecondCopyOfTheSameCancelIsNotAppliedAgain() {
        var paid = expense("마블상회", 12_000, at: now.addingTimeInterval(-3_600))
        let other = expense("마블상회", 12_000, at: now.addingTimeInterval(-86_400))
        var cancel = expense("마블상회", 12_000, at: now)
        cancel.kind = .income
        XCTAssertFalse(LedgerMessageParser.cancelAlreadyApplied(cancel, in: [paid, other]))
        XCTAssertEqual(LedgerMessageParser.canceledOriginal(for: cancel, in: [paid, other])?.id, paid.id)
        paid.canceledAt = now.addingTimeInterval(-40)
        XCTAssertTrue(LedgerMessageParser.cancelAlreadyApplied(cancel, in: [paid, other]), "같은 취소가 다른 길로 한 번 더 온 것")
        var later = cancel
        later.occurredAt = now.addingTimeInterval(3_600)
        XCTAssertFalse(LedgerMessageParser.cancelAlreadyApplied(later, in: [paid, other]), "한 시간 뒤의 취소는 다른 취소다")
        var differentAmount = cancel
        differentAmount.amount = 9_000
        XCTAssertFalse(LedgerMessageParser.cancelAlreadyApplied(differentAmount, in: [paid, other]))
    }

    func testPersonNamesAreNotCollectedAsMerchants() {
        for name in ["홍길동", "김철수", "이영희님", "남궁민수", "박 지 성"] {
            XCTAssertTrue(LedgerMerchantCollector.looksLikePersonName(name), name)
        }
        for name in ["다이소 부천점", "마블상회", "마블상회 본점", "ABC Store", "올리브영", "행복한 꽃집", "정육"] {
            XCTAssertFalse(LedgerMerchantCollector.looksLikePersonName(name), name)
        }
        var transfer = expense("홍길동", 30_000, at: now.addingTimeInterval(-3_600))
        transfer.source = .message
        var shop = expense("다이소 부천점", 5_000, at: now.addingTimeInterval(-3_600))
        shop.source = .message
        let pending = LedgerMerchantCollector.pending(entries: [transfer, shop], reported: [], now: now)
        XCTAssertEqual(pending.items.map(\.name), ["다이소 부천점"], "이체 상대 이름은 보내지 않는다")
    }

    func testHomeExpenseSummarySkipsTransfersAndOtherMonths() {
        let calendar = Calendar(identifier: .gregorian)
        let day = now
        var funding = expense("여행 경비", 500_000, at: day)
        funding.transfer = LedgerTransfer(kind: .funding, tripID: "trip")
        let spent = expense("마블상회", 40_000, at: day)
        let earlier = expense("마블상회", 10_000, at: calendar.date(byAdding: .day, value: -1, to: day)!)
        var income = expense("월급", 3_000_000, at: day)
        income.kind = .income
        let lastYear = expense("옛 가게", 99_000, at: calendar.date(byAdding: .year, value: -1, to: day)!)
        var canceled = spent
        canceled.canceledAt = day
        let rows = LedgerMemoHeader.dailyTransactions([funding, canceled, earlier, income, lastYear, spent], day: day, calendar: calendar)
        XCTAssertEqual(Set(rows.map(\.id)), [income.id, spent.id])
        XCTAssertEqual(rows.count, 2)
        let totals = LedgerMemoHeader.expenseTotals([funding, spent, earlier, income, lastYear], day: day, calendar: calendar)
        XCTAssertEqual(totals.day, 40_000)
        let sameMonth = calendar.isDate(earlier.occurredAt, equalTo: day, toGranularity: .month)
        XCTAssertEqual(totals.month, sameMonth ? 50_000 : 40_000)
    }

    func testImportedGoodsAreNotIncome() {
        XCTAssertFalse(LedgerMemoAmount.hasIncomeWord("수입맥주 4캔 11,000원"))
        XCTAssertFalse(LedgerMemoAmount.hasIncomeWord("수입과자 5000"))
        XCTAssertTrue(LedgerMemoAmount.hasIncomeWord("수입 300,000원"))
        XCTAssertTrue(LedgerMemoAmount.hasIncomeWord("이번 달 수입"))
        XCTAssertTrue(LedgerMemoAmount.hasIncomeWord("수입맥주 말고 수입 5만원"))
        XCTAssertEqual(LedgerMemoAmount.find("수입맥주 4캔 11,000원")?.kind, .expense)
    }

    func testTripSheetSurvivesDuplicateMemberNames() {
        let trip = LedgerTrip(id: "trip", name: "여행", start: now, end: now.addingTimeInterval(86_400), members: ["가을", "가을"])
        var entry = expense("저녁", 30_000, at: now)
        entry.tripID = trip.id
        let sheet = LedgerTripMath.sheet(trip, entries: [entry])
        XCTAssertEqual(sheet.balances.keys.filter { $0 == "가을" }.count, 1)
    }

    func testPhotoCacheHasAByteLimitAndCountsBitmapBytes() {
        let image = UIGraphicsImageRenderer(size: CGSize(width: 10, height: 10), format: { let f = UIGraphicsImageRendererFormat(); f.scale = 1; return f }())
            .image { _ in }
        XCTAssertGreaterThanOrEqual(MapHomePhotoImageLoader.byteCost(of: image), 300)
        XCTAssertEqual(MapHomePhotoImageLoader.cacheByteLimit, 150 * 1_024 * 1_024)
    }
}

