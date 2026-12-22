import Foundation

/// 가계부(LED1110A01, 추천안으로 만듦 2026-11-11 — 바꿀 수 있음).
/// 저장: 앱 SQLite(`TaptionStoreV2`)에 자기 종류(`ledger-entry`·`ledger-budget`)로 둔다. 말풍선·건강 기록과 같은 방식이라
/// 월별 백업(TAPTBK03)에 그대로 들어가고 옛 백업 형식은 바뀌지 않는다. 지운 것은 지움 표시로 남긴다.
public enum LedgerCategory: String, Codable, CaseIterable, Identifiable, Sendable {
    case food, cafe, transport, shopping, living, health, culture, travel, lodging, education, gift, salary, other

    public var id: String { rawValue }

    public var symbol: String {
        switch self {
        case .food: "fork.knife"
        case .cafe: "cup.and.saucer.fill"
        case .transport: "tram.fill"
        case .shopping: "bag.fill"
        case .living: "house.fill"
        case .health: "cross.case.fill"
        case .culture: "ticket.fill"
        case .travel: "airplane"
        case .lodging: "bed.double.fill"
        case .education: "book.fill"
        case .gift: "gift.fill"
        case .salary: "banknote.fill"
        case .other: "ellipsis.circle.fill"
        }
    }
}

public struct LedgerEntry: Codable, Identifiable, Equatable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable { case expense, income }
    public enum Source: String, Codable, Sendable { case manual, assistant, message, receipt }
    /// 마지막으로 메모가 제안한 값. 장부에서 직접 고친 값과 메모의 새 변경을 구분한다.
    public struct MemoSourceSnapshot: Codable, Equatable, Sendable {
        public var occurredAt: Date
        public var amount: Double
        public var currency: String
        public var kind: Kind
        public var title: String
        public var category: LedgerCategory

        public init(occurredAt: Date, amount: Double, currency: String, kind: Kind, title: String, category: LedgerCategory) {
            self.occurredAt = occurredAt
            self.amount = amount
            self.currency = currency
            self.kind = kind
            self.title = title
            self.category = category
        }
    }
    /// 결제 수단(TRP1215A01, U10 지갑): 현금과 카드를 가른다. 예전 기록에는 없다(`source == .message`면 카드, 그 밖은 현금).
    public enum PaymentMethod: String, Codable, CaseIterable, Sendable { case cash, card }
    /// 여행 지출 나누기 방식(TRP1215A05, U4): 똑같이·금액·퍼센트. 비어 있으면 똑같이(`.even`).
    public enum SplitMode: String, Codable, CaseIterable, Sendable { case even, exact, percent }

    public var id = UUID()
    public var occurredAt: Date
    /// 그 통화의 금액(양수).
    public var amount: Double
    public var currency = "KRW"
    /// 넣을 때의 원화 환산(원화면 같은 값). 환율을 몰랐으면 nil.
    public var amountKRW: Double?
    public var kind: Kind = .expense
    public var category: LedgerCategory = .other
    public var title: String
    public var place: String?
    /// 단체 정산용. 비우면 나.
    public var payer: String?
    public var tripID: String?
    /// 메모에서 금액을 알아봐 만든 기록이면 그 메모 id(LED1111A03). 메모를 고치거나 지우면 따라간다.
    public var memoID: UUID?
    public var memoSourceSnapshot: MemoSourceSnapshot?
    public var note: String?
    public var source: Source = .manual
    public var createdAt = Date()
    /// 여행 지출의 몫을 나누는 사람(LED1111A05). nil이면 「다 같이 n분의 1」(= 공금), `[LedgerTrip.me]`면 나만.
    public var shareNames: [String]?
    /// 일상↔여행 사이를 오가는 짝 기록(예산 이체·정산). 비용 계산에서 뺀다.
    public var transfer: LedgerTransfer?
    /// 취소된 결제면 그 시각(LCN1111A01, 대표 결정). 기록은 남기고 합계에서만 뺀다. 예전 기록에는 없다.
    public var canceledAt: Date?
    /// 사용자가 지출 폼에서 몫(다 같이·나만·골라서)을 직접 골랐으면 true(TSA1117A01, 대표 결정 2026-11-18).
    /// 자동으로 들어온 기록의 「다 같이」(nil)와 사용자가 고른 「다 같이」를 가른다. 예전 기록에는 없다.
    public var shareChosen: Bool?
    /// 이 수입이 어떤 지출의 환불인지(TRP1111A01 U5, 대표 결정 2026-12-14). 여행 정산에서 원 지출의 결제자·몫으로
    /// 순액을 나눈다. 맞지 않는 연결(통화 다름·원 지출보다 이름·넘치는 환불)은 보통 수입으로 센다(`LedgerRefunds`). 예전 기록에는 없다.
    public var refundOf: UUID?
    /// 결제 수단(현금·카드, TRP1215A01 U10). 비어 있으면 `effectivePaymentMethod`가 출처로 판단한다. 예전 기록에는 없다.
    public var paymentMethod: PaymentMethod?
    /// 나누기 방식(TRP1215A05 U4). 비어 있으면 똑같이(`.even`). 예전 기록에는 없다.
    public var splitMode: SplitMode?
    /// 사람별 몫 가중치(TRP1215A05 U4). `.exact`면 기록 통화 기준 금액, `.percent`면 백분율(합 100). 예전 기록에는 없다.
    public var shareWeights: [String: Double]?
    /// 직접 연결한 여행 일정 번호(TAR1215A02). 있으면 시각 매칭보다 우선해 그 일정 지출로 묶는다. 예전 기록에는 없다.
    public var tripItemID: String?
    /// 실제 카드 청구 원화액. 원결제 통화와 금액은 amount·currency에 남긴다.
    public var cardBilledKRW: Double?
    /// 결제 전에 할인받은 원통화 금액. amount는 언제나 할인 뒤 결제액이다.
    public var couponDiscount: Double?

    public var supportsCardBilling: Bool {
        kind == .expense && transfer == nil && effectivePaymentMethod == .card && currency.uppercased() != "KRW"
    }

    public mutating func applyCardBilling(_ billed: Double?) {
        let previous = cardBilledKRW
        cardBilledKRW = supportsCardBilling ? billed.flatMap { $0.isFinite && $0 >= 0 && $0 < 1e15 ? $0.rounded() : nil } : nil
        if let cardBilledKRW { amountKRW = cardBilledKRW }
        else if previous != nil { amountKRW = nil }
    }

    public init(id: UUID = UUID(), occurredAt: Date, amount: Double, currency: String = "KRW", amountKRW: Double? = nil, kind: Kind = .expense, category: LedgerCategory = .other, title: String, place: String? = nil, payer: String? = nil, tripID: String? = nil, memoID: UUID? = nil, note: String? = nil, source: Source = .manual, createdAt: Date = Date(), shareNames: [String]? = nil, transfer: LedgerTransfer? = nil, canceledAt: Date? = nil, paymentMethod: PaymentMethod? = nil, splitMode: SplitMode? = nil, shareWeights: [String: Double]? = nil, tripItemID: String? = nil) {
        self.id = id
        self.occurredAt = occurredAt
        self.amount = amount
        self.currency = currency
        self.amountKRW = amountKRW
        self.kind = kind
        self.category = category
        self.title = title
        self.place = place
        self.payer = payer
        self.tripID = tripID
        self.memoID = memoID
        self.note = note
        self.source = source
        self.createdAt = createdAt
        self.shareNames = shareNames
        self.transfer = transfer
        self.canceledAt = canceledAt
        self.paymentMethod = paymentMethod
        self.splitMode = splitMode
        self.shareWeights = shareWeights
        self.tripItemID = tripItemID
    }

    /// 실제로 쓰는 결제 수단. 기록에 값이 없으면 결제 문자(`.message`)는 카드, 나머지는 현금으로 본다.
    public var effectivePaymentMethod: PaymentMethod {
        paymentMethod ?? (source == .message ? .card : .cash)
    }

    /// 실제로 몫을 나누는 사람(nil이면 「다 같이」). 화면·정산·공유가 모두 이 값을 쓴다.
    /// 표지 없는 자동 기록(문자·영수증·AI)의 「다 같이」(nil)는 나만이다: 사용자가 몫을 고르기 전에는 나눠 세지 않는다(대표 결정 2026-11-18).
    public var effectiveShareNames: [String]? {
        if shareNames == nil, source != .manual, shareChosen != true { return [LedgerTrip.me] }
        return shareNames
    }

    /// 합계에 더하는 원화 금액. 취소된 결제는 0이다.
    public var countedKRW: Double { canceledAt == nil ? (amountKRW ?? 0) : 0 }
    public var signedKRW: Double { countedKRW * (kind == .expense ? -1 : 1) }
}

public struct LedgerBudget: Codable, Equatable, Identifiable, Sendable {
    /// `yyyy-MM` 또는 여행 id(`trip:<id>`).
    public var period: String
    public var category: LedgerCategory?
    public var amountKRW: Double

    public init(period: String, category: LedgerCategory? = nil, amountKRW: Double) {
        self.period = period
        self.category = category
        self.amountKRW = amountKRW
    }

    public var id: String { "\(period)|\(category?.rawValue ?? "all")" }
}

/// 읽기 안전망(LDS1111A01). 꼭 있어야 하는 칸(id·시각·금액)만 필수로 읽고 나머지는 없으면 기본값으로 둔다.
/// 모르는 분류는 기타, 모르는 출처는 직접 넣음으로 읽는다. 돈 방향(지출/수입)과 이체 종류는 모르면 읽지 않는다:
/// 잘못 세는 것보다 빼고 알리는 게 낫다(`LedgerBook.unreadable`). 새 칸을 더하면 여기에도 더한다(왕복 시험이 잡는다).
extension LedgerEntry {
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        occurredAt = try values.decode(Date.self, forKey: .occurredAt)
        amount = try values.decode(Double.self, forKey: .amount)
        currency = try values.decodeIfPresent(String.self, forKey: .currency) ?? "KRW"
        amountKRW = try values.decodeIfPresent(Double.self, forKey: .amountKRW)
        kind = try values.decodeIfPresent(Kind.self, forKey: .kind) ?? .expense
        category = try values.decodeIfPresent(String.self, forKey: .category).flatMap(LedgerCategory.init(rawValue:)) ?? .other
        title = try values.decodeIfPresent(String.self, forKey: .title) ?? ""
        place = try values.decodeIfPresent(String.self, forKey: .place)
        payer = try values.decodeIfPresent(String.self, forKey: .payer)
        tripID = try values.decodeIfPresent(String.self, forKey: .tripID)
        memoID = try values.decodeIfPresent(UUID.self, forKey: .memoID)
        memoSourceSnapshot = try? values.decodeIfPresent(MemoSourceSnapshot.self, forKey: .memoSourceSnapshot)
        note = try values.decodeIfPresent(String.self, forKey: .note)
        source = try values.decodeIfPresent(String.self, forKey: .source).flatMap(Source.init(rawValue:)) ?? .manual
        createdAt = try values.decodeIfPresent(Date.self, forKey: .createdAt) ?? occurredAt
        shareNames = try values.decodeIfPresent([String].self, forKey: .shareNames)
        transfer = try values.decodeIfPresent(LedgerTransfer.self, forKey: .transfer)
        canceledAt = try values.decodeIfPresent(Date.self, forKey: .canceledAt)
        // 표지가 이상하면 표지만 버린다(기록은 읽는다).
        shareChosen = (try? values.decodeIfPresent(Bool.self, forKey: .shareChosen)) ?? nil
        // 연결이 이상하면 연결만 버린다(기록은 읽는다).
        do { refundOf = try values.decodeIfPresent(UUID.self, forKey: .refundOf) } catch { refundOf = nil }
        // 결제 수단이 이상하면 비워 둔다(기록은 읽는다).
        do { paymentMethod = try values.decodeIfPresent(String.self, forKey: .paymentMethod).flatMap(PaymentMethod.init(rawValue:)) } catch { paymentMethod = nil }
        // 나누기 방식·가중치가 이상하면 비워 둔다(기록은 읽고 똑같이 나눈다, TRP1215A05).
        do { splitMode = try values.decodeIfPresent(String.self, forKey: .splitMode).flatMap(SplitMode.init(rawValue:)) } catch { splitMode = nil }
        do {
            if let raw = try values.decodeIfPresent([String: Double].self, forKey: .shareWeights) {
                let clean = raw.filter { $0.value.isFinite && $0.value >= 0 }
                shareWeights = clean.isEmpty ? nil : clean
            } else {
                shareWeights = nil
            }
        } catch { shareWeights = nil }
        // 연결된 여행 일정 id가 이상하면 비워 둔다(기록은 읽는다, TAR1215A02).
        do {
            let raw = try values.decodeIfPresent(String.self, forKey: .tripItemID)?.trimmingCharacters(in: .whitespacesAndNewlines)
            tripItemID = (raw?.isEmpty == false) ? raw : nil
        } catch { tripItemID = nil }
        let billed = (try? values.decodeIfPresent(Double.self, forKey: .cardBilledKRW)) ?? nil
        applyCardBilling(billed)
        let discount = (try? values.decodeIfPresent(Double.self, forKey: .couponDiscount)) ?? nil
        couponDiscount = kind == .expense && transfer == nil
            ? discount.flatMap { $0.isFinite && $0 > 0 && $0 < 1e15 ? $0 : nil } : nil
    }
}

/// 사용자가 말한 하나의 결제 표현. 메모 자동 분류와는 별개로 대화의 확인 또는 명시적인 Siri 입력에서만 쓴다.
public enum LedgerSpokenExpense {
    public struct Draft: Equatable, Sendable {
        public var amount: Double
        public var currency: String
        public var title: String
        public var kind: LedgerEntry.Kind
    }

    public enum Result: Equatable, Sendable {
        case found(Draft)
        case ambiguous
        case unrecognized
    }

    private static let units = ["원": "KRW", "엔": "JPY", "달러": "USD", "유로": "EUR"]
    private static let spokenDigits: [Character: Double] = ["일": 1, "한": 1, "이": 2, "두": 2, "삼": 3, "세": 3, "사": 4, "네": 4,
        "오": 5, "육": 6, "칠": 7, "팔": 8, "구": 9, "영": 0, "공": 0]

    public static func parse(_ text: String) -> Result {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, clean.count <= 200 else { return .unrecognized }
        let matches = clean.matches(of: /([0-9,。·.일이삼사오육칠팔구영공한두세네십백천만억\s]+?)\s*(원|엔|달러|유로)(?![0-9])/).filter { match in
            // 화폐 단위 뒤가 다른 이름(원효로, 엔진)이면 금액이 아니다.
            let candidate = String(match.1).trimmingCharacters(in: .whitespaces)
            let hasMagnitude = candidate.contains(where: { $0.isASCII && $0.isNumber || "십백천만억".contains($0) })
            if !hasMagnitude {
                guard let value = number(candidate), value > 0 else { return false }
                if match.2 == "원", !String(match.1).hasSuffix(" ") { return false }
            }
            let tail = clean[match.range.upperBound...]
            if let next = tail.first, ("가"..."힣").contains(next) {
                return ["을", "를", "에", "이", "은", "는", "도", "씩", "어치", "짜리", "썼", "입니다", "과", "와", "하고", "쯤", "정도", "가량", "부터", "까지", "이상", "이하"].contains { tail.hasPrefix($0) }
            }
            return true
        }
        guard !matches.isEmpty else { return .unrecognized }
        let excluded = ["얼마나", "얼마", "몇", "언제", "어디", "찾아", "보여", "이상", "이하", "예산", "가격", "환율",
                        "정도", "대략", "쯤", "가량", "이거나", "부터", "까지", "차이", "비교", "합계", "총액"]
        if matches.count != 1 || excluded.contains(where: clean.contains) { return .ambiguous }
        let match = matches[0]
        let leading = clean[..<match.range.lowerBound].trimmingCharacters(in: .whitespaces)
        guard !leading.hasSuffix("약") else { return .ambiguous }
        let token = String(match.1).trimmingCharacters(in: .whitespaces)
        guard let amount = number(token), let currency = units[String(match.2)],
              amount > 0, amount <= 1e10 else { return .ambiguous }
        guard currency != "KRW" && currency != "JPY" || amount.rounded() == amount else { return .ambiguous }
        let lowered = clean.lowercased()
        let income = lowered.contains("수입 ") || lowered.hasSuffix("수입") || lowered.contains("입금 받")
        var title = clean
        title.replaceSubrange(match.range, with: " ")
        title = title.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        for prefix in ["오늘 ", "방금 ", "지금 ", "수입 ", "지출 ", "짜리 ", "어치 "] where title.hasPrefix(prefix) {
            title = String(title.dropFirst(prefix.count))
        }
        // 음성 인식이 붙인 금액 뒤의 조사와 결제 요청 끝말을 제거한다.
        for suffix in ["기록해 줘", "기록해줘", "넣어 줘", "넣어줘", "추가해 줘", "추가해줘", "등록해 줘", "등록해줘",
                       "결제했어요", "결제했어", "썼어요", "썼어", "샀어요", "샀어", "받았어요", "받았어", "지출", "수입", "결제",
                       "으로", "을", "를", "에"] {
            if title.hasSuffix(" " + suffix) { title = String(title.dropLast(suffix.count + 1)) }
            else if title == suffix { title = "" }
        }
        title = title.trimmingCharacters(in: .punctuationCharacters.union(.whitespaces))
        guard !title.isEmpty, title.count <= 60 else { return .ambiguous }
        return .found(Draft(amount: amount, currency: currency, title: title, kind: income ? .income : .expense))
    }

    /// 검색에서 분리한 원화 숫자만 해석한다. 문장을 지출 초안으로 만들지 않는다.
    public static func wonValue(_ token: String) -> Double? {
        guard token.count <= 40, let value = number(token), value > 0, value < 1e10,
              value.rounded() == value else { return nil }
        return value
    }

    private static func number(_ token: String) -> Double? {
        let compact = token.filter { !$0.isWhitespace }
        guard !compact.isEmpty else { return nil }
        // 아라비아 표기의 쉼표는 정상적인 천 단위 묶음에만 허용한다.
        func coefficient(_ text: String) -> Double? {
            if text.isEmpty { return 1 }
            if text.count == 1, let char = text.first, let digit = spokenDigits[char] { return digit }
            if text.contains(","),
               text.wholeMatch(of: /[0-9]{1,3}(?:,[0-9]{3})+(?:\.[0-9]+)?/) == nil { return nil }
            let normalized = text.replacingOccurrences(of: ",", with: "")
            guard normalized.wholeMatch(of: /[0-9]+(?:\.[0-9]+)?/) != nil,
                  let value = Double(normalized), value.isFinite else { return nil }
            return value
        }
        var total = 0.0, section = 0.0, pending = ""
        var lastSmall = Double.infinity, lastLarge = Double.infinity
        for char in compact {
            if let scale: Double = ["십": 10, "백": 100, "천": 1000][char] {
                guard scale < lastSmall, let value = coefficient(pending), value > 0 else { return nil }
                section += value * scale
                pending = ""
                lastSmall = scale
            } else if let scale: Double = ["만": 10_000, "억": 100_000_000][char] {
                guard scale < lastLarge else { return nil }
                let value: Double
                if pending.isEmpty { value = section == 0 ? 1 : section }
                else { guard let rest = coefficient(pending) else { return nil }; value = section + rest }
                guard value > 0 else { return nil }
                total += value * scale
                section = 0
                pending = ""
                lastSmall = .infinity
                lastLarge = scale
            } else { pending.append(char) }
        }
        if !pending.isEmpty { guard let value = coefficient(pending) else { return nil }; section += value }
        let result = total + section
        return result.isFinite ? result : nil
    }
}

/// 환율(원화 환산). 중계 서버 `GET /fx`(하루 한 번 공개 환율)를 쓰고, 사용자가 넣은 값이 있으면 그것을 먼저 쓴다.
public enum LedgerFX {
    public struct Table: Codable, Equatable, Sendable {
        public var base: String
        public var rates: [String: Double]
        public var day: String

        public init(base: String, rates: [String: Double], day: String) {
            self.base = base
            self.rates = rates
            self.day = day
        }
    }

    /// 1 `currency` = 몇 원.
    public static func krwPerUnit(_ currency: String, table: Table?, manual: [String: Double]) -> Double? {
        let code = currency.uppercased()
        if code == "KRW" { return 1 }
        // 유한한 양수만 환율로 쓴다(PBT1130A01 반례: 표의 원화 값이 NaN·무한·0·음수면 NaN·무한·0 환율이 나와 합계가 깨졌다).
        if let value = manual[code], value.isFinite, value > 0 { return value }
        guard let table, let krw = table.rates["KRW"], let unit = table.rates[code],
              krw.isFinite, krw > 0, unit.isFinite, unit > 0 else { return nil }
        let rate = krw / unit
        return rate.isFinite && rate > 0 ? rate : nil
    }

    public static func parse(_ data: Data) -> Table? {
        try? JSONDecoder().decode(Table.self, from: data)
    }
}

/// 단체 정산: 누가 냈는지와 나눌 사람으로 최소 송금 목록을 만든다(`LedgerSplit`, 원 단위).
public enum LedgerSettlement {
    public struct Transfer: Equatable, Sendable {
        public var from: String
        public var to: String
        public var amountKRW: Double

        public init(from: String, to: String, amountKRW: Double) {
            self.from = from
            self.to = to
            self.amountKRW = amountKRW
        }
    }

    /// `entries`의 지출을 `people`이 똑같이 나눈다. 낸 사람이 비었으면 `me`가 낸 것이다.
    public static func transfers(_ entries: [LedgerEntry], people: [String], me: String) -> [Transfer] {
        // 낸 사람 칸에 적힌 이름은 목록에 없어도 함께한 사람으로 센다(다른 표기를 「나」로 돌리지 않는다).
        // 함께한 사람도 다듬는다: 「민수 」와 「민수」가 두 사람으로 세여 몫이 두 번 빠지던 것(PBT1130A01, 화면은 이미 다듬어 넘긴다).
        let trimmed = (people + [me]).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let payers = entries.compactMap { $0.payer?.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let members = Array(Set(trimmed + payers)).sorted()
        guard members.count >= 2 else { return [] }
        var balance = Dictionary(uniqueKeysWithValues: members.map { ($0, 0) })
        let meKey = me.trimmingCharacters(in: .whitespaces)
        for entry in entries where entry.kind == .expense {
            let won = LedgerSplit.won(entry.countedKRW)
            // 목록을 만들 때처럼 다듬어 찾는다(「민수 」처럼 끝에 빈칸이 붙은 낸 사람이 「나」로 세이던 것, REV1117A04).
            // 낸 사람이 비었을 때도 다듬은 「나」로 센다. 다듬지 않은 「나 」는 목록에 없는 키라 끝전 배분에서 빠졌다(REV1130A02).
            let payer = entry.payer.map { $0.trimmingCharacters(in: .whitespaces) }.flatMap { members.contains($0) ? $0 : nil } ?? meKey
            balance[payer, default: 0] += won
            for (member, share) in zip(members, LedgerSplit.even(won, among: members, payer: payer)) { balance[member, default: 0] -= share }
        }
        return LedgerSplit.transfers(balance, order: members).map { Transfer(from: $0.from, to: $0.to, amountKRW: Double($0.amount)) }
    }
}
