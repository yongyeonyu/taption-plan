import SwiftUI

/// 가계부 항목의 컬러 아이콘(대표 지시 2026-11-21). 고속도로 방패처럼 색이 든 표지로, 가맹점 이름·장소·메모에서 종류를 알아본다.
/// 병원과 약국, 버스와 지하철, 자동차·주유·주차장, 배, 비행기, 식사와 커피숍을 나눈다.
/// 나눌 수 없으면 그 통화의 기호(₩ 등)를 보이고, 그 가맹점 이름은 「가맹점 이름 보내기」를 켠 사용자에 한해 서버로 모인다(`LedgerMerchantCollector`).
enum LedgerMerchantKind: String, CaseIterable, Sendable {
    case hospital, pharmacy, bus, subway, car, fuel, parking, ship, airplane, meal, coffee, bank, repair, laundry, mart, kakao

    var symbol: String {
        switch self {
        case .hospital: "cross.fill"
        case .pharmacy: "pills.fill"
        case .bus: "bus.fill"
        case .subway: "tram.fill"
        case .car: "car.fill"
        case .fuel: "fuelpump.fill"
        case .parking: "parkingsign"
        case .ship: "ferry.fill"
        case .airplane: "airplane"
        case .meal: "fork.knife"
        case .coffee: "cup.and.saucer.fill"
        case .bank: "building.columns.fill"
        // 드라이버와 스패너가 X자로 겹친 그림(대표 지시 2026-11-23).
        case .repair: "wrench.and.screwdriver.fill"
        case .laundry: "washer.fill"
        case .mart: "cart.fill"
        case .kakao: "message.fill"
        }
    }

    /// 종류마다 겹치지 않는 색(앱 분류 팔레트와 같은 결의 채도). 세탁소·마트는 병원·비행기·배와 멀리 벌렸다(REV1124A04).
    var tintHex: String {
        switch self {
        case .hospital: "#DC2626"
        case .pharmacy: "#16A34A"
        case .bus: "#2F80ED"
        case .subway: "#7C5CE0"
        case .car: "#64748B"
        case .fuel: "#D97706"
        case .parking: "#4F46E5"
        case .ship: "#0E7490"
        case .airplane: "#38A9E8"
        case .meal: "#F76B15"
        case .coffee: "#8B5A2B"
        case .bank: "#475D8A"
        case .repair: "#0F766E"
        case .laundry: "#14B8A6"
        case .mart: "#C026D3"
        case .kakao: "#FEE500"
        }
    }

    var tint: Color { Color(hex: tintHex) }

    /// 아이콘 요청 화면에서 고를 때 쓰는 이름.
    func title(_ language: MapHomeLanguage) -> String {
        switch self {
        case .hospital: language.text("병원", "Hospital")
        case .pharmacy: language.text("약국", "Pharmacy")
        case .bus: language.text("버스", "Bus")
        case .subway: language.text("지하철", "Subway")
        case .car: language.text("자동차·택시", "Car / taxi")
        case .fuel: language.text("주유", "Fuel")
        case .parking: language.text("주차", "Parking")
        case .ship: language.text("배", "Ferry")
        case .airplane: language.text("비행기", "Flight")
        case .meal: language.text("식사", "Meal")
        case .coffee: language.text("커피", "Coffee")
        case .bank: language.text("은행", "Bank")
        case .repair: language.text("수리", "Repair")
        case .laundry: language.text("세탁소", "Laundry")
        case .mart: language.text("마트", "Mart")
        case .kakao: language.text("카카오", "Kakao")
        }
    }

    // 키워드는 소문자이고 공백·`-`·`.`·`&`가 없는 글에서 찾는다. 먼저 맞는 종류가 이긴다: 「카페리」가 커피숍이, 「현대오일뱅크」가 은행이 되지 않게 배·주유를 앞에 둔다.
    private static let fuelWords = ["주유", "오일뱅크", "에스오일", "soil", "gs칼텍스", "칼텍스", "sk에너지", "알뜰주유", "충전소", "gasstation", "fuel"]
    private static let parkingWords = ["주차", "파킹", "parking"]
    private static let airplaneWords = ["항공", "airlines", "airline", "에어부산", "에어서울", "에어프레미아", "진에어", "티웨이", "이스타", "플라이강원"]
    private static let shipWords = ["여객선", "카페리", "크루즈", "선박", "배편", "ferry"]
    private static let subwayWords = ["지하철", "도시철도", "서울교통공사", "전철", "subway"]
    private static let busWords = ["버스"]
    private static let carWords = ["택시", "카카오t", "쏘카", "그린카", "렌터카", "렌트카", "대리운전", "세차", "카센터", "정비", "자동차", "taxi"]
    private static let laundryWords = ["세탁", "크린토피아", "빨래방", "런드리", "크리닝", "클리닝", "laundry", "cleaners"]
    private static let repairWords = ["수리", "리페어", "수선", "repair", "fixit"]
    private static let pharmacyWords = ["약국", "pharmacy"]
    private static let hospitalWords = ["병원", "의원", "클리닉", "치과", "한의원", "정형외과", "내과", "외과", "이비인후과", "피부과", "안과", "소아과", "산부인과", "비뇨기과", "의료원", "의학과", "통증", "재활", "정신건강", "보건소", "검진", "hospital", "clinic", "dental"]
    private static let coffeeWords = ["카페", "커피", "스타벅스", "이디야", "투썸", "빽다방", "메가mgc", "메가커피", "컴포즈", "할리스", "폴바셋", "블루보틀", "공차", "탐앤탐스", "엔제리너스", "cafe", "coffee", "starbucks"]
    private static let mealWords = ["식당", "음식", "한식", "중식", "일식", "양식", "분식", "치킨", "피자", "국밥", "삼겹", "고기", "갈비", "초밥", "스시", "돈까스", "돈가스", "맥도날드", "롯데리아", "버거킹", "맘스터치", "서브웨이",
                                   "김밥", "족발", "보쌈", "횟집", "순대", "설렁탕", "곱창", "라멘", "우동", "냉면", "칼국수", "짜장", "짬뽕", "만두", "샤브", "뷔페", "배달의민족", "요기요", "쿠팡이츠", "반점", "포차",
                                   "주점", "이자카야", "호프", "restaurant", "pizza", "burger", "sushi", "ramen"]
    // 「마트」「mart」만 있어도 마트로 본다. 「스마트」「smart」(스마트스토어 등)는 정규화에서 미리 뺀다(대표 지시 2026-11-24).
    private static let martWords = ["마트", "홈플러스", "코스트코", "트레이더스", "농협하나로", "노브랜드", "킴스클럽", "gs더프레시", "gsthefresh", "롯데슈퍼", "슈퍼", "식자재",
                                   "mart", "costco", "homeplus", "supermarket", "grocery", "traderjoes"]
    private static let bankWords = ["은행", "뱅크", "bank"]

    // 낱말이 다른 말 속에 우연히 들어 있는 경우. 이 말들을 먼저 지운 뒤 찾는다(REV1124A04).
    private static let shipExclusions = ["카페리조트", "카페리뷰"]
    private static let busExclusions = ["리버스", "유버스", "유니버스", "옴니버스", "메타버스", "컨버스", "캔버스", "콜럼버스", "콜롬버스", "버스킹"]
    private static let laundryExclusions = ["세탁기", "세탁세제", "세탁조", "세탁망", "세탁비누", "세탁용품", "세탁볼"]
    private static let martExclusions = ["martin", "martial", "martini"]

    /// 한 필드를 찾기 좋게 고른다: 소문자, 「네이버」「스마트」「smart」 빼기, 공백·`-`·`.`·`&` 빼기. 필드마다 한 번만 한다.
    /// 「네이버 스마트스토어」가 「네이버스…」로 버스가, 「E-Mart」가 못 알아보는 이름이 되지 않게 한다.
    static func normalized(_ raw: String?) -> String? {
        guard let raw, !raw.isEmpty else { return nil }
        var text = raw.lowercased()
        for token in ["네이버", "스마트", "smart"] where text.contains(token) {
            text = text.replacingOccurrences(of: token, with: " ")
        }
        text.removeAll { $0 == " " || $0 == "-" || $0 == "." || $0 == "&" || $0.isNewline }
        return text.isEmpty ? nil : text
    }

    /// 이미 고른 필드들에서 종류를 찾는다. 낱말은 한 필드 안에서만 찾는다(필드를 이어 붙이면 「카페」+「리스」가 「카페리」가 된다).
    private static func kind(in fields: [String], isTransfer: Bool) -> LedgerMerchantKind? {
        func has(_ words: [String], excluding exclusions: [String] = []) -> Bool {
            fields.contains { field in
                var text = field
                for exclusion in exclusions where text.contains(exclusion) { text = text.replacingOccurrences(of: exclusion, with: " ") }
                return words.contains { text.contains($0) }
            }
        }
        if !isTransfer, has(fuelWords) { return .fuel }
        if has(parkingWords) { return .parking }
        if has(airplaneWords) { return .airplane }
        if has(shipWords, excluding: shipExclusions) { return .ship }
        if has(subwayWords) { return .subway }
        if has(busWords, excluding: busExclusions) { return .bus }
        // 「아이폰수리」「자동차 수리」처럼 「수리」가 들면 차보다 먼저 수리점으로 본다(대표 지시 2026-11-23).
        // 세탁소는 수선도 하므로 「수리」보다 먼저 본다(대표 지시 2026-11-24). 「세탁기」「세탁세제」는 세탁소가 아니다. 「세탁소」가 함께 있으면 세탁소다.
        if has(["세탁소"]) || has(laundryWords, excluding: laundryExclusions) { return .laundry }
        if has(repairWords) { return .repair }
        if has(carWords) { return .car }
        if has(pharmacyWords) { return .pharmacy }
        if has(hospitalWords) { return .hospital }
        if has(coffeeWords) { return .coffee }
        if has(mealWords) { return .meal }
        if has(martWords, excluding: martExclusions) { return .mart }
        if has(bankWords) { return .bank }
        return nil
    }

    /// 이름·장소·메모로 종류를 알아본다. 모르면 nil. 이름·장소로 못 정할 때만 메모를 본다(메모는 상황을 적는 곳이라 틀리기 쉽다).
    /// 그래도 모르면 분류가 식사·카페로 정해져 있을 때 그 분류를 따른다.
    static func classify(title: String, place: String? = nil, note: String? = nil, category: LedgerCategory = .other, isTransfer: Bool = false) -> LedgerMerchantKind? {
        let name = normalized(title)
        let main = [name, normalized(place)].compactMap { $0 }
        if let kind = kind(in: main, isTransfer: isTransfer) { return kind }
        // 결제 수단으로만 언급된 경우와 택시·은행 등 이미 판정한 업종은 유지한다.
        if !isTransfer, let name, isKakaoMerchant(name) { return .kakao }
        if let memo = normalized(note), let kind = kind(in: [memo], isTransfer: isTransfer) { return kind }
        switch category {
        case .cafe: return .coffee
        case .food: return .meal
        default: return nil
        }
    }

    private static func isKakaoMerchant(_ name: String) -> Bool {
        guard name.hasPrefix("카카오") || name.hasPrefix("kakao") else { return false }
        if ["카카오", "카카오페이", "카카오톡", "kakao", "kakaopay", "kakaotalk"].contains(name) { return true }
        guard let marker = name.range(of: "(카드"), name.hasSuffix("승인)") else { return false }
        let merchant = name[..<marker.lowerBound]
        return !["닙스", "버터", "초콜릿", "파우더", "원두"].contains { merchant.contains($0) }
    }

    static func classify(_ entry: LedgerEntry) -> LedgerMerchantKind? {
        classify(title: entry.title, place: entry.place, note: entry.note, category: entry.category, isTransfer: entry.transfer != nil)
    }
}

/// 통화 기호. 한국어·원화는 ₩.
enum LedgerCurrencySymbol {
    private static let symbols: [String: String] = [
        "KRW": "₩", "USD": "$", "JPY": "¥", "EUR": "€", "CNY": "¥", "TWD": "NT$", "HKD": "HK$", "THB": "฿", "VND": "₫",
        "SGD": "S$", "PHP": "₱", "IDR": "Rp", "GBP": "£", "AUD": "A$", "CAD": "C$",
    ]

    static func symbol(for currency: String) -> String { symbols[currency] ?? currency }
}

/// 색이 든 둥근 표지 안에 흰 그림.
struct LedgerMerchantBadge: View {
    let kind: LedgerMerchantKind
    var size: CGFloat = 28

    var body: some View {
        Group {
            if kind == .kakao {
                RoundedRectangle(cornerRadius: size * 0.29, style: .continuous)
                    .fill(kind.tint)
                    .overlay {
                        Text(verbatim: "kakao")
                            .font(.system(size: size * 0.32, weight: .bold, design: .rounded))
                            .tracking(-size * 0.012)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .foregroundStyle(Color(hex: "#191919"))
                    }
            } else {
                Circle().fill(kind.tint.gradient)
                    .overlay {
                        Image(systemName: kind.symbol)
                            .font(.system(size: size * 0.48, weight: .semibold))
                            .foregroundStyle(.white)
                    }
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// 종류를 알 수 없을 때: 그 통화의 기호를 담은 표지.
struct LedgerCurrencyBadge: View {
    let currency: String
    var size: CGFloat = 28

    var body: some View {
        let symbol = LedgerCurrencySymbol.symbol(for: currency)
        Circle().fill(Color.tpSecondary.opacity(0.16))
            .frame(width: size, height: size)
            .overlay {
                Text(symbol)
                    .font(.system(size: size * (symbol.count > 2 ? 0.34 : 0.5), weight: .bold, design: .rounded))
                    .minimumScaleFactor(0.6)
                    .foregroundStyle(Color.tpSecondary)
            }
            .accessibilityHidden(true)
    }
}
