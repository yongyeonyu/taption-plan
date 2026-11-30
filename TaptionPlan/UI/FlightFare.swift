import Foundation
import SwiftUI
import TaptionPlanStore
import TaptionPlanCore

/// 항공권 결제 문자·알림 → 항공편 카드 가격(FLT1120A01 C). 이 파일은 순수 판정·매칭만 한다.
/// 판정은 규칙(무료·결정적)이 먼저이고, 확실하지 않으면 아무것도 붙이지 않는다. 문자 원문은 이 파일 밖으로 나가지 않는다.
enum FlightFare {
    enum Verdict: Equatable, Sendable {
        /// 항공권 결제로 본다(항공사 코드를 알면 담는다).
        case flight(airline: String?)
        /// 항공사·OTA 이름만 있고 편명·탑승 단서가 없다. 카드에 자동으로 붙이지 않는다.
        case ambiguous
        case notFlight
    }

    enum Status: Equatable, Sendable { case normal, canceled, partialCancel, installment }

    /// 이름 → IATA 두 글자(국내 항공사).
    static let airlines: [(name: String, code: String)] = [
        ("대한항공", "KE"), ("아시아나", "OZ"), ("제주항공", "7C"), ("티웨이", "TW"), ("진에어", "LJ"),
        ("에어부산", "BX"), ("에어서울", "RS"), ("에어프레미아", "YP"), ("이스타", "ZE"),
    ]
    /// 항공권과 숙박을 같이 파는 곳이 많아 이름만으로 항공권이라 정하지 않는다.
    static let agencies = ["마이리얼트립", "야놀자", "트립닷컴", "스카이스캐너", "하나투어", "모두투어", "노랑풍선", "Expedia", "Booking"]
    /// 숙박 단서(H-3이 정본). 있으면 항공권이 아니다.
    static let lodgingClues = ["체크인", "체크아웃", "투숙", "객실", "숙소", "호텔", "펜션", "리조트"]
    static let flightClues = ["탑승", "편명", "항공권", "항공편", "출발", "도착", "공항"]

    /// 두 글자 → 이름(`7C` → 제주항공). 모르면 코드 그대로.
    static func airlineName(_ code: String) -> String { airlines.first { $0.code == code }?.name ?? code }

    static func airlineCode(in text: String) -> String? {
        airlines.first { text.contains($0.name) }?.code
    }

    /// 문자에서 편명(`KE1201`)을 읽는다. 아는 항공사 코드로 시작할 때만(카드 번호 같은 숫자를 편명으로 보지 않는다).
    static func flightNumber(in text: String) -> String? {
        let known = Set(airlines.map(\.code))
        let upper = text.uppercased()
        let pattern = #"(?<![A-Z0-9])([A-Z0-9]{2})\s?(\d{2,4})(?![0-9])"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let ns = upper as NSString
        for match in regex.matches(in: upper, range: NSRange(location: 0, length: ns.length)) {
            let code = ns.substring(with: match.range(at: 1)), digits = ns.substring(with: match.range(at: 2))
            if known.contains(code) { return code + digits }
        }
        return nil
    }

    static func classify(_ text: String) -> Verdict {
        let named = airlines.contains { text.contains($0.name) } || agencies.contains { text.localizedCaseInsensitiveContains($0) }
        // 「2박 3일」처럼 숫자 뒤의 박만 숙박 단서다(이름의 「박」은 아니다).
        if lodgingClues.contains(where: { text.contains($0) }) || text.range(of: #"\d\s?박"#, options: .regularExpression) != nil { return .notFlight }
        let number = flightNumber(in: text)
        let clues = flightClues.contains { text.contains($0) }
        if number != nil || (named && clues && text.contains("항공")) { return .flight(airline: airlineCode(in: text) ?? number.map { String($0.prefix(2)) }) }
        return named ? .ambiguous : .notFlight
    }

    static func status(of text: String) -> Status {
        if text.contains("부분취소") { return .partialCancel }
        if text.contains("취소") { return .canceled }
        if text.contains("할부") { return .installment }
        return .normal
    }

    struct Expense: Equatable, Sendable {
        var id: String
        var amount: Int
        var currency: String
        var tripID: String?
        var flightNumber: String?
        var airlineCode: String?
        var isRoundTrip: Bool
        /// 반올림 전 금액(외화 소수점).
        var exactAmount: Double?
    }

    enum Match: Equatable, Sendable {
        case attach(tripID: String, itemID: String, roundTrip: Bool)
        /// 1:1로 정해지지 않았다. 자동으로 붙이지 않고 사용자가 고른다.
        case candidates([String])
        case none
    }

    /// 카드 ↔ 지출. ① 편명 ③ 항공사(왕복 한 건은 한 카드에만). 한 지출은 한 카드, 이미 가격이 붙은 카드는 건너뛴다.
    static func match(_ expense: Expense, cards: [TravelTripItem]) -> Match {
        let free = cards.filter { $0.isFlight && ($0.fareExpenseID == nil || $0.fareExpenseID == expense.id) }
            .filter { expense.tripID == nil || $0.tripID == expense.tripID }
        func pick(_ list: [TravelTripItem], roundTrip: Bool) -> Match {
            let sorted = list.sorted { $0.start < $1.start }
            if let own = sorted.first(where: { $0.fareExpenseID == expense.id }) { return .attach(tripID: own.tripID, itemID: own.itemID, roundTrip: roundTrip) }
            if sorted.count == 1 { return .attach(tripID: sorted[0].tripID, itemID: sorted[0].itemID, roundTrip: roundTrip) }
            // 왕복 한 건은 같은 여행의 첫 카드에만 붙이고 「왕복 결제」로 표시한다.
            if roundTrip, sorted.count > 1, Set(sorted.map(\.tripID)).count == 1, let first = sorted.first {
                return .attach(tripID: first.tripID, itemID: first.itemID, roundTrip: true)
            }
            return sorted.isEmpty ? .none : .candidates(sorted.map { FlightCardMapping.cardID(tripID: $0.tripID, itemID: $0.itemID) })
        }
        if let number = expense.flightNumber {
            return pick(free.filter { $0.flightNumber?.uppercased() == number.uppercased() }, roundTrip: false)
        }
        if let code = expense.airlineCode {
            return pick(free.filter { ($0.flightNumber ?? "").uppercased().hasPrefix(code) }, roundTrip: expense.isRoundTrip)
        }
        return .none
    }

    /// 카드에 보이는 한 줄: `₩89,000 · 결제 문자`. 원화가 아니면 통화 코드를 그대로.
    static func fareText(_ item: TravelTripItem, language: MapHomeLanguage) -> String? {
        guard let amount = item.fareAmount, item.fareSource != "canceled" else {
            return item.fareSource == "canceled" ? language.text("취소됨", "Canceled") : nil
        }
        let currency = item.fareCurrency ?? "KRW"
        // 예전 빌드가 금액만 바꾼 경우에는 남아 있는 소수 값을 쓰지 않는다.
        let number = item.fareAmountExact.flatMap { Int(saturating: $0.rounded()) == amount ? $0.formatted(.number.precision(.fractionLength(0...2))) : nil }
            ?? amount.formatted()
        let money = currency == "KRW" ? "₩\(number)" : "\(currency) \(number)"
        let raw = item.fareSource ?? ""
        let merged = raw.hasSuffix(FlightAutoCard.mergedSuffix)
        let origin = merged ? language.text("문자+알림 합침", "text + alert merged") : language.text("결제 문자", "payment text")
        let source = FlightAutoCard.isAutomatic(item) ? language.text("자동 추가됨", "Added automatically") + " · " + origin
            : raw.hasPrefix("paymentText") ? origin : language.text("직접", "manual")
        let round = raw.contains(":roundTrip") ? language.text(" · 왕복 결제", " · round trip") : ""
        return "\(money) · \(source)\(round)"
    }
}

/// 결제 문자로 자동 만든 카드의 기억(C-9-6). 기기 안에만 둔다(서버·백업 없음).
enum FlightAutoCard {
    static let rejectedKey = "flightAutoRejectedExpenses"
    static let autoTripKey = "flightAutoTripEnabled"
    static let source = "paymentText:auto"
    static let limit = 200

    /// 「예약 알림으로 여행 자동 만들기」(I-1-3, 기본 켜짐).
    static func autoTripEnabled(_ defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: autoTripKey) as? Bool ?? true
    }

    /// 사용자가 되돌린 결제. 다시 자동으로 넣지 않는다(C-9-6-3).
    static func isRejected(_ expenseID: String, defaults: UserDefaults = .standard) -> Bool {
        (defaults.stringArray(forKey: rejectedKey) ?? []).contains(expenseID)
    }

    static func reject(_ expenseID: String, defaults: UserDefaults = .standard) {
        var all = defaults.stringArray(forKey: rejectedKey) ?? []
        guard !all.contains(expenseID) else { return }
        all.append(expenseID)
        defaults.set(Array(all.suffix(limit)), forKey: rejectedKey)
    }

    /// 자동으로 만든 카드(`paymentText:auto`, 문자+알림을 합쳤으면 `paymentText:auto:merged`).
    static func isAutomatic(_ item: TravelTripItem) -> Bool { item.fareSource == source || item.fareSource == source + mergedSuffix }
    static let mergedSuffix = ":merged"

    /// 공항이 있는 도시 이름(한국어·영어 첫 낱말) — 자동 여행의 `regionName`과 맞춰 본다.
    static func cityNames(airport code: String) -> [String] {
        guard let airport = FlightPlacement.choice(code) else { return [] }
        return [airport.nameKo, airport.nameEn].compactMap { $0.split(separator: " ").first.map(String.init) }
    }

    /// 자동 여행 이름(I-2-2): 「도착지 n박 n+1일」, 하루면 「도착지 당일」. 같은 이름이 있으면 뒤에 2, 3….
    static func tripTitle(city: String, nights: Int, existing: [String], language: MapHomeLanguage) -> String {
        let base = nights <= 0 ? language.text("\(city) 당일", "\(city) day trip")
            : language.text("\(city) \(nights)박 \(nights + 1)일", "\(city) \(nights)N\(nights + 1)D")
        guard existing.contains(base) else { return base }
        var number = 2
        while existing.contains("\(base) \(number)") { number += 1 }
        return "\(base) \(number)"
    }
}

/// 가계부에 결제를 넣은 직후 그 결제를 항공편 카드에 잇는다. 알 수 없거나 여럿이면 아무것도 붙이지 않는다.
@MainActor
enum FlightFareLinker {
    /// `draft`: 편명이 없어 「항공편을 골라 넣을까요?」를 띄웠다(확신도 ②, 일정은 그대로).
    enum Outcome: Equatable { case attached, candidates, draft, ignored }

    @discardableResult
    static func handle(_ entry: LedgerEntry, text: String, model: AppModel? = AssistantCommandRefresh.model) async -> Outcome {
        await handle(entry, texts: [text], model: model)
    }

    /// 같은 결제의 글 여럿(문자+알림, C-9-2)을 함께 본다. 한쪽에만 있는 편명·공항도 버리지 않는다.
    @discardableResult
    static func handle(_ entry: LedgerEntry, texts: [String], model: AppModel? = AssistantCommandRefresh.model) async -> Outcome {
        let text = texts.joined(separator: "\n")
        guard let model, entry.kind == .expense, entry.canceledAt == nil, case let .flight(airline) = FlightFare.classify(text) else { return .ignored }
        let status = FlightFare.status(of: text)
        // 취소·부분취소·할부는 금액을 카드에 옮기지 않는다(카드사 확인).
        guard status == .normal else { return .ignored }
        let expense = FlightFare.Expense(
            id: entry.id.uuidString, amount: Int(saturating: entry.amount.rounded()), currency: entry.currency, tripID: entry.tripID,
            flightNumber: texts.lazy.compactMap(FlightFare.flightNumber(in:)).first, airlineCode: airline, isRoundTrip: text.contains("왕복"),
            exactAmount: entry.amount
        )
        // 같은 결제의 글이 둘 이상이면 카드에 「문자+알림 합침」으로 보인다(C-9-2).
        let merged = texts.count > 1 ? FlightAutoCard.mergedSuffix : ""
        let cards = model.snapshot.settings.travelTripItems ?? []
        switch FlightFare.match(expense, cards: cards) {
        case let .attach(tripID, itemID, roundTrip):
            // 이 결제로 자동으로 만든 카드면 다시 처리돼도 자동 표시(되돌리기 단추)를 지킨다.
            let wasAutomatic = cards.contains { $0.tripID == tripID && $0.itemID == itemID && $0.fareExpenseID == expense.id && FlightAutoCard.isAutomatic($0) }
            let source = wasAutomatic ? FlightAutoCard.source + merged : "paymentText" + (roundTrip ? ":roundTrip" : "") + merged
            return await model.attachFare(tripID: tripID, itemID: itemID, amount: expense.amount, currency: expense.currency, source: source, expenseID: expense.id,
                                          exactAmount: expense.exactAmount) ? .attached : .ignored
        case .candidates: return .candidates
        case .none:
            // 맞는 카드가 없으면, 편명·탑승일·출발 공항이 다 있을 때만 카드를 새로 만든다(FLT1125A01, 확신도 ①).
            guard let created = await model.autoAddFlight(fromPayment: texts, expenseID: expense.id) else {
                // 편명은 없고 항공사·노선만 있으면 초안으로 묻는다(C-9-8 ②). 노선도 모르면 가계부에만 둔다(③).
                guard let draft = model.flightFareDraft(texts: texts, expense: expense) else { return .ignored }
                FlightAlertCenter.shared.offer(draft)
                return .draft
            }
            return await model.attachFare(tripID: created.tripID, itemID: created.itemID, amount: expense.amount, currency: expense.currency,
                                          source: FlightAutoCard.source + merged, expenseID: expense.id, exactAmount: expense.exactAmount) ? .attached : .ignored
        }
    }

    /// 같은 결제로 본 두 번째 글(C-9-2): 버리지 않고 먼저 넣은 지출의 글과 합쳐 다시 본다. 지출은 한 건 그대로.
    @discardableResult
    static func merge(_ text: String, into existing: LedgerEntry, now: Date = .now, model: AppModel? = AssistantCommandRefresh.model) async -> Outcome {
        await handle(existing, texts: PaymentFlightTexts.remember(text, for: existing.id, now: now), model: model)
    }

    /// 지출을 지우면 연결을 푼다(카드는 남는다).
    static func released(_ expenseID: UUID, model: AppModel? = AssistantCommandRefresh.model) async {
        await model?.releaseFare(expenseID: expenseID.uuidString)
    }

    /// 지출이 취소되면 카드 금액도 「취소됨」으로.
    static func canceled(_ expenseID: UUID, model: AppModel? = AssistantCommandRefresh.model) async {
        await model?.markFareCanceled(expenseID: expenseID.uuidString)
    }
}

extension AppModel {
    func attachFare(tripID: String, itemID: String, amount: Int, currency: String, source: String, expenseID: String, exactAmount: Double? = nil) async -> Bool {
        var items = snapshot.settings.travelTripItems ?? []
        guard acceptsDataMutation(), let index = items.firstIndex(where: { $0.tripID == tripID && $0.itemID == itemID }), items[index].isFlight else { return false }
        items[index].applyFare(amount: amount, currency: currency, source: source, expenseID: expenseID, exactAmount: exactAmount)
        snapshot.settings.travelTripItems = items
        return await persist()
    }

    func releaseFare(expenseID: String) async {
        var items = snapshot.settings.travelTripItems ?? []
        let hits = items.indices.filter { items[$0].fareExpenseID == expenseID }
        guard !hits.isEmpty, acceptsDataMutation() else { return }
        for index in hits { items[index].clearFare() }
        snapshot.settings.travelTripItems = items
        _ = await persist()
    }

    func markFareCanceled(expenseID: String) async {
        var items = snapshot.settings.travelTripItems ?? []
        let hits = items.indices.filter { items[$0].fareExpenseID == expenseID }
        guard !hits.isEmpty, acceptsDataMutation() else { return }
        for index in hits { items[index].fareSource = "canceled" }
        snapshot.settings.travelTripItems = items
        _ = await persist()
    }
}

/// 비행 일정 속성 화면의 가격 한 줄과, 자동으로 넣은 카드의 「자동 추가 취소」(FLT1125A01, C-9-5-4·C-9-6).
struct FlightFareRow: View {
    let model: AppModel
    let item: TravelTripItem
    let language: MapHomeLanguage
    var onUndone: () -> Void

    @State private var isConfirming = false

    var body: some View {
        if let text = FlightFare.fareText(item, language: language) {
            HStack(spacing: 8) {
                Label(text, systemImage: "creditcard")
                    .font(.taptionStyle(.footnote, weight: .medium))
                    .foregroundStyle(TravelInk.plan)
                    .lineLimit(2)
                Spacer(minLength: 0)
                if FlightAutoCard.isAutomatic(item) {
                    Button(language.text("자동 추가 취소", "Undo auto add")) { isConfirming = true }
                        .font(.taptionStyle(.footnote, weight: .semibold))
                        .foregroundStyle(TravelInk.actual)
                        .accessibilityIdentifier("travelEntryUndoAutoFlight")
                }
            }
            .confirmationDialog(language.text("자동으로 넣은 비행 일정을 지울까요? 가계부 지출은 남아요.", "Remove this automatically added flight? The expense stays in the ledger."),
                                isPresented: $isConfirming, titleVisibility: .visible) {
                Button(language.text("일정 지우기", "Remove plan"), role: .destructive) {
                    Task { if await model.undoAutomaticFlight(item) { onUndone() } }
                }
            }
        }
    }
}

/// 알림 설정의 「예약 알림으로 여행 자동 만들기」 스위치(AUTO1120A01 I-1-3, 기본 켜짐).
struct FlightAutoTripSettingRow: View {
    let language: MapHomeLanguage
    @AppStorage(FlightAutoCard.autoTripKey) private var isEnabled = true

    var body: some View {
        Toggle(isOn: $isEnabled) {
            HStack(spacing: 10) {
                Image(systemName: "airplane.circle")
                    .foregroundStyle(Color.tpAccent)
                    .frame(width: 22)
                VStack(alignment: .leading, spacing: 2) {
                    Text(language.text("예약 알림으로 여행 자동 만들기", "Create trips from booking alerts"))
                        .font(.tp(14, .semibold))
                    Text(language.text(
                        "편명과 탑승일이 적힌 항공권 결제 문자가 오면 그 날 여행이 없을 때 「도착지 당일」 여행을 만들고 비행 일정을 넣어요. 끄면 일정 카드만 기존 여행에 붙여요.",
                        "When a flight payment text has a flight number and boarding date and no trip covers that day, a “destination day trip” is created with the flight. Turn off to only add flights to existing trips."
                    ))
                    .font(.tp(11))
                    .foregroundStyle(Color.tpSecondary)
                }
            }
        }
        .tint(Color.tpAccent)
        .padding(.vertical, 8)
        .padding(.horizontal, 14)
        .background(Color.tpSurface, in: RoundedRectangle(cornerRadius: TaptionCorner.medium, style: .continuous))
    }
}

/// 방금 넣은 결제의 원문을 10분만 기억한다(C-9-2: 같은 결제가 문자와 앱 알림으로 따로 온다). 메모리에만, 기기 밖으로 나가지 않는다.
@MainActor
enum PaymentFlightTexts {
    static let window: TimeInterval = LedgerMessageParser.duplicateWindow
    static let maximum = 20
    private static var recent: [UUID: (texts: [String], at: Date)] = [:]

    /// 글을 더하고 그 지출의 글 전부(먼저 온 것부터)를 돌려준다. 같은 글은 한 번.
    @discardableResult
    static func remember(_ text: String, for id: UUID, now: Date = .now) -> [String] {
        recent = recent.filter { abs(now.timeIntervalSince($0.value.at)) <= window }
        var texts = recent[id]?.texts ?? []
        if !texts.contains(text) { texts.append(text) }
        recent[id] = (texts, recent[id]?.at ?? now)
        if recent.count > maximum, let oldest = recent.min(by: { $0.value.at < $1.value.at })?.key { recent[oldest] = nil }
        return texts
    }

    static func reset() { recent = [:] }
}
