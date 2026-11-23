import Synchronization
import XCTest
@testable import TaptionPlan

/// 가계부 컬러 아이콘 분류(대표 지시 2026-11-21). 가맹점 이름은 모두 지어낸 것이다.
final class LedgerMerchantIconTests: XCTestCase {
    private func kind(_ title: String, place: String? = nil, category: LedgerCategory = .other, transfer: Bool = false) -> LedgerMerchantKind? {
        LedgerMerchantKind.classify(title: title, place: place, category: category, isTransfer: transfer)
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

    func testNoteHidesLongNumbersAndIsCut() {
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
        let none = await LedgerIconRequest.send(merchant: "크린토피아", current: "none", wanted: .other, note: "x", config: nil, uploader: uploader)
        XCTAssertEqual(none, .notConfigured)
    }

    func testMoreMenuHasIconRequest() {
        XCTAssertTrue(LedgerMoreMenuItem.all(language: .korean).contains { $0.action == .iconRequest })
    }
}

private final class CapturedBodies: Sendable {
    private let bodies = Mutex<[Data]>([])
    func append(_ data: Data) { bodies.withLock { $0.append(data) } }
    var all: [Data] { bodies.withLock { $0 } }
}
