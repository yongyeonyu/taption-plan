import Foundation

/// 일상↔여행 짝 기록의 종류(LED1111A05).
public struct LedgerTransfer: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable {
        /// 여행 예산: 일상 지출 「○○ 여행 경비」 ↔ 여행 수입 「경비 받음」.
        case funding
        /// 여행이 끝난 뒤 정산: 남으면 여행 지출 「정산 반납」 ↔ 일상 수입, 모자라면 일상 지출 「추가 경비」 ↔ 여행 수입.
        case settlement
    }

    public var kind: Kind
    public var tripID: String

    public init(kind: Kind, tripID: String) {
        self.kind = kind
        self.tripID = tripID
    }
}

/// 개인 여행 교통카드. 충전·잔액 반환은 자금 이동이며 기존 장부의 교통 지출과 별도로 계산한다.
public struct LedgerTransitCard: Codable, Equatable, Identifiable, Sendable {
    public struct Movement: Codable, Equatable, Identifiable, Sendable {
        public enum Kind: String, Codable, CaseIterable, Sendable { case load, returnBalance }
        public var id = UUID()
        public var kind: Kind
        public var amount: Double
        public var date: Date

        public init(kind: Kind, amount: Double, date: Date) {
            self.kind = kind
            self.amount = amount
            self.date = date
        }
    }

    public var id = UUID()
    public var name: String
    public var currency: String
    public var movements: [Movement] = []
    public var fareIDs: [UUID] = []

    public init(name: String, currency: String) {
        self.name = name
        self.currency = currency
    }

    public func accepts(_ entry: LedgerEntry, tripID: String) -> Bool {
        entry.tripID == tripID && entry.kind == .expense && entry.category == .transport
            && entry.transfer == nil && entry.canceledAt == nil
            && (entry.payer == nil || entry.payer == LedgerTrip.me)
            && entry.currency == currency && entry.amount.isFinite && entry.amount > 0
    }

    public func spent(tripID: String, entries: [LedgerEntry], refunded: [UUID: Double]) -> Double {
        let ids = Set(fareIDs)
        return entries.filter { ids.contains($0.id) && accepts($0, tripID: tripID) }.reduce(0) {
            $0 + max(0, $1.amount - refunded[$1.id, default: 0])
        }
    }

    public func balance(tripID: String, entries: [LedgerEntry], refunded: [UUID: Double]) -> Double {
        let loaded = movements.reduce(0.0) { sum, movement in
            guard movement.amount.isFinite, movement.amount > 0 else { return sum }
            return sum + (movement.kind == .load ? movement.amount : -movement.amount)
        }
        return loaded - spent(tripID: tripID, entries: entries, refunded: refunded)
    }
}

/// 여행 장부 하나. 앱의 여행 계획(여행 번호)과 같은 id를 쓰고, 계획 없는 여행은 가계부에서 만든 id다.
public struct LedgerTrip: Codable, Equatable, Identifiable, Sendable {
    public static let kind = "ledger-trip"
    /// 나를 가리키는 이름. 화면에는 「나」로 보인다.
    public static let me = "@me"

    public var id: String
    public var name: String
    public var start: Date
    public var end: Date
    /// 일상에서 이 여행으로 보낸 예산(원). nil이면 예산 없이 쓰고 끝난 뒤 모두 정산한다.
    public var budgetKRW: Double?
    /// 함께 간 사람(나 빼고). 이름만 기기에 둔다.
    public var members: [String] = []
    /// 예산 이체 날짜를 고쳤으면 그 날(LED1111A09). nil이면 여행 첫날.
    public var fundingDate: Date?
    /// 정산을 손으로 고쳤으면 그 금액(+면 일상으로 반납, −면 추가 경비, 0이면 정산 없음). nil이면 자동 정산.
    public var settlementKRW: Double?
    /// 정산 날짜를 고쳤으면 그 날. nil이면 여행 다음 날 아침.
    public var settlementDate: Date?
    /// 송금 체크 기록(TRP1215A06 U7): `"보내는사람>받는사람"` → 체크했을 때의 원화 금액. 다시 계산한 금액이 다르면 「금액 바뀜」.
    public var checks: [String: Double]?
    public var transitCards: [LedgerTransitCard]?

    public init(id: String, name: String, start: Date, end: Date, budgetKRW: Double? = nil, members: [String] = [], fundingDate: Date? = nil, settlementKRW: Double? = nil, settlementDate: Date? = nil, checks: [String: Double]? = nil) {
        self.id = id
        self.name = name
        self.start = start
        self.end = end
        self.budgetKRW = budgetKRW
        self.members = members
        self.fundingDate = fundingDate
        self.settlementKRW = settlementKRW
        self.settlementDate = settlementDate
        self.checks = checks
    }

    /// 편집 시작 뒤 다른 카드가 바뀌어도 최신 여행 데이터에 이 카드만 합친다.
    public mutating func setTransitCard(_ card: LedgerTransitCard, replacing original: LedgerTransitCard?, entries: [LedgerEntry]) -> Bool {
        var cards = transitCards ?? []
        guard !card.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              card.name.count <= 80, card.currency.count == 3,
              card.movements.allSatisfy({ $0.amount.isFinite && $0.amount > 0 }),
              Set(card.movements.map(\.id)).count == card.movements.count,
              Set(card.fareIDs).count == card.fareIDs.count,
              cards.first(where: { $0.id == card.id }) == original else { return false }
        if let original, card.currency != original.currency { return false }
        let ids = Set(card.fareIDs)
        let otherIDs = Set(cards.filter { $0.id != card.id }.flatMap(\.fareIDs))
        guard ids.isDisjoint(with: otherIDs) else { return false }
        let added = ids.subtracting(original?.fareIDs ?? [])
        let available = Set(entries.filter { card.accepts($0, tripID: id) }.map(\.id))
        guard added.isSubset(of: available) else { return false }
        if let index = cards.firstIndex(where: { $0.id == card.id }) { cards[index] = card }
        else { cards.append(card) }
        transitCards = cards
        return true
    }

    public var everyone: [String] { [Self.me] + members }

    public func defaultSettlementDate(calendar: Calendar) -> Date {
        let next = calendar.nextStartOfDay(after: end)
        return calendar.date(bySettingHour: 9, minute: 0, second: 0, of: next) ?? next
    }

    public func hasEnded(asOf now: Date, calendar: Calendar) -> Bool {
        // 서머타임 날은 하루가 24시간이 아니므로 달력으로 다음 0시를 잡는다(DBG1212A01).
        now >= calendar.nextStartOfDay(after: end)
    }
}

/// 읽기 안전망(LDS1111A01): id·이름·기간만 필수, 나머지는 없으면 기본값. 새 칸을 더하면 여기에도 더한다.
extension LedgerTrip {
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(String.self, forKey: .id)
        name = try values.decode(String.self, forKey: .name)
        start = try values.decode(Date.self, forKey: .start)
        end = try values.decode(Date.self, forKey: .end)
        budgetKRW = try values.decodeIfPresent(Double.self, forKey: .budgetKRW)
        members = try values.decodeIfPresent([String].self, forKey: .members) ?? []
        fundingDate = try values.decodeIfPresent(Date.self, forKey: .fundingDate)
        settlementKRW = try values.decodeIfPresent(Double.self, forKey: .settlementKRW)
        settlementDate = try values.decodeIfPresent(Date.self, forKey: .settlementDate)
        // 송금 체크 값이 이상하면 체크만 버린다(여행은 읽는다, TRP1215A06).
        do {
            if let raw = try values.decodeIfPresent([String: Double].self, forKey: .checks) {
                let clean = raw.filter { $0.value.isFinite && $0.value > 0 }
                checks = clean.isEmpty ? nil : clean
            } else {
                checks = nil
            }
        } catch { checks = nil }
        transitCards = try? values.decodeIfPresent([LedgerTransitCard].self, forKey: .transitCards)
    }
}

/// 여행 장부 맨 아래 정산(내 기준 대차대조).
public struct LedgerTripSheet: Equatable, Sendable {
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

    /// 일상에서 받은 예산.
    public var budget: Double
    /// 예산 밖 내 수입(환불 등). 짝 기록과 친구에게 받은 돈은 뺀다.
    public var otherIncome: Double
    /// 친구에게 미리 받은 돈(총무일 때). 내 손에 있지만 내 돈이 아니라 정산에서 그 사람이 낸 돈으로 친다.
    public var receivedFromOthers: Double = 0
    /// 여행이 끝난 뒤 일상과 오간 정산 짝 기록(LTR1214A02). +면 「추가 경비 받음」, −면 「정산 반납」.
    /// 손에 남은 돈에만 든다. `leftover`는 정산할 금액을 정하는 값이라 넣지 않는다(넣으면 정산이 0으로 돌아간다).
    public var settled: Double = 0
    /// 내가 실제로 낸 돈.
    public var myPaid: Double
    /// 내 몫(나만 쓴 것 + 나눈 것의 내 몫). 여행이 내게 든 진짜 비용.
    public var myCost: Double
    /// 함께 쓴 돈 전체(공금).
    public var sharedTotal: Double
    /// 사람별 차액(+면 받을 돈, −면 줄 돈).
    public var balances: [String: Double]
    /// 최소 송금 경로.
    public var transfers: [Transfer]

    public init(budget: Double, otherIncome: Double, receivedFromOthers: Double = 0, settled: Double = 0, myPaid: Double, myCost: Double, sharedTotal: Double, balances: [String: Double], transfers: [Transfer]) {
        self.budget = budget
        self.otherIncome = otherIncome
        self.receivedFromOthers = receivedFromOthers
        self.settled = settled
        self.myPaid = myPaid
        self.myCost = myCost
        self.sharedTotal = sharedTotal
        self.balances = balances
        self.transfers = transfers
    }

    /// 지금 손에 남은 돈(친구 정산 전). 친구에게 미리 받은 돈과 일상과 오간 정산도 손에 있다.
    public var cashLeft: Double { budget + otherIncome + receivedFromOthers + settled - myPaid }
    /// 친구와 정산까지 끝났을 때 남는 돈. +면 일상으로 반납, −면 일상에서 더 보냄.
    public var leftover: Double { budget + otherIncome - myCost }
    public var receivable: Double { transfers.filter { $0.to == LedgerTrip.me }.reduce(0) { $0 + $1.amountKRW } }
    public var payable: Double { transfers.filter { $0.from == LedgerTrip.me }.reduce(0) { $0 + $1.amountKRW } }
    public var mine: [Transfer] { transfers.filter { $0.from == LedgerTrip.me || $0.to == LedgerTrip.me } }
}

public enum LedgerTripMath {
    /// 공금은 따로 두지 않는다(대표 결정): 「다 같이」는 n분의 1, 낸 사람은 비면 나, 몫은 비면 다 같이(표지 없는 자동 기록은 나만, `effectiveShareNames`).
    /// 여행 수입에 낸 사람(A)이 있으면 「A에게 미리 받은 돈」이다(총무): A가 낸 돈으로 치고 내 쪽에서 뺀다.
    public static func sheet(_ trip: LedgerTrip, entries: [LedgerEntry]) -> LedgerTripSheet {
        let mine = entries.filter { $0.tripID == trip.id }
        let everyone = trip.everyone
        // 동행 목록에서 빠지거나 이름이 바뀐 사람도 자기 줄로 남긴다(리뷰: 그 사람이 낸 돈이 「내가 낸 돈」이 되던 것).
        var people = everyone
        for entry in mine {
            for name in [entry.payer].compactMap({ $0 }) + (entry.effectiveShareNames ?? []) where !people.contains(name) { people.append(name) }
        }
        // 모두 원 단위 정수로 센다: 지출마다 몫의 합이 그 지출과 같아 잔액 합이 늘 0이다(STL1111A01).
        // 이름이 겹쳐도 죽지 않게 한다(잘린 긴 이름·복원한 옛 자료, RVW1124A02).
        var balances = Dictionary(people.map { ($0, 0) }, uniquingKeysWith: { first, _ in first })
        var myPaid = 0, myCost = 0, shared = 0, received = 0, otherIncome = 0.0
        // 환불은 원 지출에서 빼고 원 지출의 결제자·몫으로 나눈다(TRP1111A01 U5). 맞지 않는 환불은 아래에서 보통 수입이 된다.
        let refunds = LedgerRefunds.applied(mine)
        for entry in mine where entry.transfer == nil && !refunds.refundIDs.contains(entry.id) {
            let amount = entry.kind == .expense ? max(0, entry.countedKRW - refunds.refundedKRW[entry.id, default: 0]) : entry.countedKRW
            let won = LedgerSplit.won(amount)
            guard entry.kind == .expense else {
                if let giver = entry.payer, giver != LedgerTrip.me {
                    balances[giver, default: 0] += won
                    balances[LedgerTrip.me, default: 0] -= won
                    received += won
                } else {
                    otherIncome += amount
                }
                continue
            }
            let payer = entry.payer ?? LedgerTrip.me
            let sharers = entry.effectiveShareNames ?? everyone
            let split = sharers.isEmpty ? [payer] : sharers
            balances[payer, default: 0] += won
            let entryShares = LedgerSplit.shares(
                won, among: split, payer: payer,
                mode: entry.splitMode, weights: entry.shareWeights, entryAmount: entry.amount
            )
            for (name, share) in zip(split, entryShares) {
                balances[name, default: 0] -= share
                if name == LedgerTrip.me { myCost += share }
            }
            if payer == LedgerTrip.me { myPaid += won }
            if split.count > 1 { shared += won }
        }
        let budget = mine.filter { $0.transfer?.kind == .funding }.reduce(0) { $0 + $1.countedKRW }
        let settled = mine.filter { $0.transfer?.kind == .settlement }.reduce(0) { $0 + ($1.kind == .income ? $1.countedKRW : -$1.countedKRW) }
        let transfers = LedgerSplit.transfers(balances, order: people).map {
            LedgerTripSheet.Transfer(from: $0.from, to: $0.to, amountKRW: Double($0.amount))
        }
        return LedgerTripSheet(
            budget: budget, otherIncome: otherIncome, receivedFromOthers: Double(received), settled: settled, myPaid: Double(myPaid), myCost: Double(myCost),
            sharedTotal: Double(shared), balances: balances.mapValues(Double.init), transfers: transfers
        )
    }

    /// 원화 환산이 비어 정산·합계에서 0원으로 빠진 여행 지출(U6, TRP1215A03).
    public static func missingRateEntries(tripID: String, entries: [LedgerEntry]) -> [LedgerEntry] {
        entries
            .filter {
                $0.tripID == tripID
                    && $0.transfer == nil
                    && $0.canceledAt == nil
                    && $0.kind == .expense
                    && $0.currency.uppercased() != "KRW"
                    && $0.amountKRW == nil
            }
            .sorted { $0.occurredAt < $1.occurredAt }
    }

    /// 자동 정산의 합계가 확정되려면 독립 수입도 환율이 있어야 한다.
    /// 원 지출에 유효하게 연결된 환불은 이미 원 거래 환율로 계산한다.
    public static func settlementMissingRateEntries(tripID: String, entries: [LedgerEntry]) -> [LedgerEntry] {
        let tripEntries = entries.filter { $0.tripID == tripID }
        let applied = LedgerRefunds.applied(tripEntries)
        return tripEntries.filter {
            $0.transfer == nil && $0.canceledAt == nil && $0.currency.uppercased() != "KRW"
                && $0.amount > 0 && $0.amountKRW == nil && !applied.refundIDs.contains($0.id)
        }.sorted { $0.occurredAt < $1.occurredAt }
    }

    /// 동행 목록을 바꾸기 직전에 암묵적 「다 같이」(`effectiveShareNames == nil`) 지출을
    /// 그때의 `trip.everyone`으로 고정한다(U3, TRP1215A04). 바뀐 기록만 돌려준다.
    public static func snapshotImplicitParticipants(trip: LedgerTrip, entries: [LedgerEntry]) -> [LedgerEntry] {
        let participants = trip.everyone
        return entries.compactMap { entry in
            guard entry.tripID == trip.id,
                  entry.transfer == nil,
                  entry.kind == .expense,
                  entry.effectiveShareNames == nil else { return nil }
            var updated = entry
            updated.shareNames = participants
            updated.shareChosen = true
            return updated
        }
    }
}

/// 일상 가계부에 보이는 여행 묶음 줄(LTR1204A01, 대표 결정 2026-12-04 「쓴 날짜 기준 묶음 줄」).
/// 그 기간에 그 여행에서 쓴 내 몫을 한 줄로 묶는다. 미리 끊은 항공권은 결제한 달에, 현지 지출은 여행 간 달에 잡힌다.
public struct LedgerTripRollup: Equatable, Identifiable, Sendable {
    public var tripID: String
    public var name: String
    /// 내 몫 순지출(지출의 내 몫 − 예산 밖 내 수입). 환불이 더 크면 음수다.
    public var amountKRW: Double
    /// 묶인 기록(이체 짝 기록 제외), 시각 순서.
    public var entries: [LedgerEntry]

    public var id: String { tripID }

    public init(tripID: String, name: String, amountKRW: Double, entries: [LedgerEntry]) {
        self.tripID = tripID
        self.name = name
        self.amountKRW = amountKRW
        self.entries = entries
    }
}

public enum LedgerTripRollups {
    /// 여행 기록 하나가 일상 합계에 더하는 내 몫(원). 지출은 +, 예산 밖 내 수입(환불 등)은 −.
    /// 이체 짝 기록과 친구에게 미리 받은 돈은 0이다(내 돈이 아니다). 몫 나누기는 `LedgerTripMath.sheet`와 같다.
    public static func myShareKRW(_ entry: LedgerEntry, trip: LedgerTrip) -> Double {
        myShareKRW(entry, trip: trip, refunds: nil, originalsByID: [:])
    }

    /// 전체 기록 맥락을 함께 넘기면 원 지출에 연결된 유효 환불(`refundOf`)도 원 지출의 결제자·몫·환율 기준으로 내 몫만 뺀다(TRP1215A01).
    public static func myShareKRW(_ entry: LedgerEntry, trip: LedgerTrip, entries: [LedgerEntry]) -> Double {
        let sameTrip = entries.filter { $0.tripID == trip.id }
        let refunds = LedgerRefunds.applied(sameTrip)
        let byID = Dictionary(sameTrip.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return myShareKRW(entry, trip: trip, refunds: refunds, originalsByID: byID)
    }

    /// 각 여행의 환불과 원거래를 한 번만 연결한다. 월 밖 원거래도 포함한다.
    public static func shares(trips: [LedgerTrip], entries: [LedgerEntry]) -> [UUID: Double] {
        let grouped = Dictionary(grouping: entries.compactMap { $0.tripID == nil ? nil : $0 }) { $0.tripID }
        var result = [UUID: Double]()
        for trip in trips {
            guard let rows = grouped[trip.id] else { continue }
            let refunds = LedgerRefunds.applied(rows)
            let originals = Dictionary(rows.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            for row in rows {
                result[row.id] = myShareKRW(row, trip: trip, refunds: refunds, originalsByID: originals)
            }
        }
        return result
    }

    private static func myShareKRW(
        _ entry: LedgerEntry,
        trip: LedgerTrip,
        refunds: LedgerRefunds.Applied?,
        originalsByID: [UUID: LedgerEntry]
    ) -> Double {
        guard entry.transfer == nil, entry.tripID == trip.id else { return 0 }
        guard entry.kind == .expense else {
            if let refunds, refunds.refundIDs.contains(entry.id),
               let originalID = refunds.originalByRefundID[entry.id],
               let original = originalsByID[originalID] {
                let refundWon = LedgerSplit.won(refunds.krwByRefundID[entry.id] ?? 0)
                return -Double(myWonShare(totalWon: refundWon, for: original, trip: trip))
            }
            if let giver = entry.payer, giver != LedgerTrip.me { return 0 }
            return -entry.countedKRW
        }
        return Double(myWonShare(totalWon: LedgerSplit.won(entry.countedKRW), for: entry, trip: trip))
    }

    private static func myWonShare(totalWon: Int, for expense: LedgerEntry, trip: LedgerTrip) -> Int {
        let payer = expense.payer ?? LedgerTrip.me
        let sharers = expense.effectiveShareNames ?? trip.everyone
        let split = sharers.isEmpty ? [payer] : sharers
        let entryShares = LedgerSplit.shares(
            totalWon, among: split, payer: payer,
            mode: expense.splitMode, weights: expense.shareWeights, entryAmount: expense.amount
        )
        var mine = 0
        for (name, share) in zip(split, entryShares) where name == LedgerTrip.me { mine += share }
        return mine
    }

    /// `from` 이상 `to` 미만에 일어난 여행 기록을 여행별로 묶는다. 기록이 없는 여행은 빼고, 금액이 큰 순서(같으면 이름·번호).
    public static func rollups(trips: [LedgerTrip], entries: [LedgerEntry], from: Date, to: Date) -> [LedgerTripRollup] {
        let allByTrip = Dictionary(grouping: entries.filter { $0.transfer == nil && $0.tripID != nil }) { $0.tripID ?? "" }
        let byTrip = Dictionary(grouping: entries.filter { $0.transfer == nil && $0.tripID != nil && $0.occurredAt >= from && $0.occurredAt < to }) { $0.tripID ?? "" }
        return trips.compactMap { trip -> LedgerTripRollup? in
            guard let rows = byTrip[trip.id], !rows.isEmpty else { return nil }
            let allRows = allByTrip[trip.id] ?? rows
            let refunds = LedgerRefunds.applied(allRows)
            let byID = Dictionary(allRows.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            let amount = rows.reduce(0) { $0 + myShareKRW($1, trip: trip, refunds: refunds, originalsByID: byID) }
            return LedgerTripRollup(tripID: trip.id, name: trip.name, amountKRW: amount, entries: rows.sorted { $0.occurredAt < $1.occurredAt })
        }
        .sorted { $0.amountKRW == $1.amountKRW ? ($0.name, $0.tripID) < ($1.name, $1.tripID) : $0.amountKRW > $1.amountKRW }
    }

    /// `date` 전까지 여행에서 쓴 내 몫 합(이월잔액에서 뺀다).
    public static func spentKRW(trips: [LedgerTrip], entries: [LedgerEntry], before date: Date) -> Double {
        let byID = Dictionary(trips.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let allByTrip = Dictionary(grouping: entries.filter { $0.transfer == nil && $0.tripID != nil }) { $0.tripID ?? "" }
        var refundsByTrip: [String: (LedgerRefunds.Applied, [UUID: LedgerEntry])] = [:]
        for (tripID, list) in allByTrip {
            refundsByTrip[tripID] = (
                LedgerRefunds.applied(list),
                Dictionary(list.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            )
        }
        return entries.reduce(0) { total, entry in
            guard entry.occurredAt < date, let id = entry.tripID, let trip = byID[id] else { return total }
            let info = refundsByTrip[id]
            return total + myShareKRW(entry, trip: trip, refunds: info?.0, originalsByID: info?.1 ?? [:])
        }
    }
}

/// 원 단위 나누기와 최소 송금(Taption Trip `TripSettlementEngine`에서 옮김, STL1111A01). 같은 입력이면 결과와 순서가 늘 같다.
public enum LedgerSplit {
    public struct Transfer: Equatable, Sendable {
        public var from: String
        public var to: String
        public var amount: Int

        public init(from: String, to: String, amount: Int) {
            self.from = from
            self.to = to
            self.amount = amount
        }
    }

    /// 원화 금액을 원 단위로. 셀 수 없는 값은 0.
    public static func won(_ amount: Double) -> Int {
        guard amount.isFinite, abs(amount) < 1e15 else { return 0 }
        return Int(amount.rounded())
    }

    /// `total`원을 `people` 자리마다 똑같이 원 단위로 나눈다. 남는 원은 낸 사람 자리부터, 그다음 목록 순서로 1원씩 준다. 합은 늘 `total`.
    public static func even(_ total: Int, among people: [String], payer: String) -> [Int] {
        guard !people.isEmpty else { return [] }
        guard total >= 0 else { return even(-total, among: people, payer: payer).map { -$0 } }
        var shares = Array(repeating: total / people.count, count: people.count)
        var left = total % people.count
        let order = people.indices.filter { people[$0] == payer } + people.indices.filter { people[$0] != payer }
        for index in order where left > 0 {
            shares[index] += 1
            left -= 1
        }
        return shares
    }

    /// 금액 나누기 검증 허용 오차(최소 화폐 단위의 절반, U4 TRP1215A05). 원·엔·동·루피아는 0.5, 소수 통화는 0.005.
    public static func halfUnit(currency: String) -> Double {
        switch currency.uppercased() {
        case "KRW", "JPY", "VND", "IDR", "CLP", "ISK", "HUF", "TWD":
            return 0.5
        default:
            return 0.005
        }
    }

    /// 퍼센트 나누기 검증 허용 오차(±0.005%).
    public static let percentTolerance: Double = 0.005

    /// 나누기 가중치 검증 결과(U4, TRP1215A05).
    public enum WeightValidation: Equatable, Sendable {
        case valid
        /// 일부 참여자의 값이 비었거나 음수·비정상 숫자다.
        case missingOrInvalid
        /// 합이 목표와 맞지 않는다(`diff = 합 - 목표`: 음수면 모자람, 양수면 넘침).
        case sumMismatch(sum: Double, expected: Double, diff: Double)
    }

    /// 금액·퍼센트 나누기 입력 검증: 전원 값 유무, 음수/NaN 거부, 퍼센트 ±0.005·금액 최소 단위 절반 허용.
    public static func validateWeights(
        mode: LedgerEntry.SplitMode?,
        totalAmount: Double,
        currency: String = "KRW",
        among people: [String],
        weights: [String: Double]?
    ) -> WeightValidation {
        guard let mode, mode != .even else { return .valid }
        guard !people.isEmpty, let weights else { return .missingOrInvalid }
        var sum = 0.0
        for person in people {
            guard let value = weights[person], value.isFinite, value >= 0 else { return .missingOrInvalid }
            sum += value
        }
        switch mode {
        case .even:
            return .valid
        case .percent:
            let diff = sum - 100.0
            return abs(diff) <= percentTolerance ? .valid : .sumMismatch(sum: sum, expected: 100.0, diff: diff)
        case .exact:
            guard totalAmount.isFinite, totalAmount >= 0 else { return .missingOrInvalid }
            let diff = sum - totalAmount
            return abs(diff) <= halfUnit(currency: currency) ? .valid : .sumMismatch(sum: sum, expected: totalAmount, diff: diff)
        }
    }

    /// 쿠폰 전 각자의 금액을 할인 뒤 실제 결제액으로 비례 배분한다.
    /// 최소 화폐 단위에서 나눈 몫들의 합을 결제액과 일치시킨다.
    public static func discountedWeights(
        net: Double, discount: Double, currency: String, among people: [String], payer: String,
        grossWeights: [String: Double]?
    ) -> [String: Double]? {
        guard net.isFinite, net > 0, discount.isFinite, discount > 0,
              Set(people).count == people.count,
              validateWeights(mode: .exact, totalAmount: net + discount, currency: currency, among: people, weights: grossWeights) == .valid else { return nil }
        let scale = 0.5 / halfUnit(currency: currency)
        let units = net * scale
        guard units.isFinite, units < 1e15 else { return nil }
        let allocated = shares(Int(units.rounded()), among: people, payer: payer, mode: .exact,
                               weights: grossWeights, entryAmount: net + discount)
        return Dictionary(uniqueKeysWithValues: zip(people, allocated.map { Double($0) / scale }))
    }

    /// `totalWon`원을 `mode`·`weights`에 따라 원 단위로 나눈다(U4, TRP1215A05).
    /// - 합이 목표를 넘으면 비율대로 줄이고, 1원 미만 반올림·부족분 나머지는 결제자(목록에 없으면 첫 사람)에게 더한다.
    /// - 가중치가 비었거나 깨졌으면 안전하게 `even`으로 떨어져 합이 늘 `totalWon`이다.
    public static func shares(
        _ totalWon: Int,
        among people: [String],
        payer: String,
        mode: LedgerEntry.SplitMode?,
        weights: [String: Double]?,
        entryAmount: Double? = nil
    ) -> [Int] {
        guard !people.isEmpty else { return [] }
        guard totalWon >= 0 else {
            return shares(-totalWon, among: people, payer: payer, mode: mode, weights: weights, entryAmount: entryAmount).map { -$0 }
        }
        guard totalWon > 0 else { return Array(repeating: 0, count: people.count) }
        guard let mode, mode != .even, let weights else {
            return even(totalWon, among: people, payer: payer)
        }
        var raw: [Double] = []
        raw.reserveCapacity(people.count)
        for person in people {
            guard let value = weights[person], value.isFinite, value >= 0 else {
                return even(totalWon, among: people, payer: payer)
            }
            raw.append(value)
        }
        let weightSum = raw.reduce(0, +)
        guard weightSum > 0, weightSum.isFinite else {
            return even(totalWon, among: people, payer: payer)
        }

        let targets: [Double]
        switch mode {
        case .even:
            return even(totalWon, among: people, payer: payer)
        case .percent:
            let denominator = weightSum > 100.0 ? weightSum : 100.0
            targets = raw.map { Double(totalWon) * ($0 / denominator) }
        case .exact:
            let reference: Double = {
                if let entryAmount, entryAmount.isFinite, entryAmount > 0 { return entryAmount }
                return Double(totalWon)
            }()
            let denominator = weightSum > reference ? weightSum : reference
            targets = raw.map { Double(totalWon) * ($0 / denominator) }
        }

        var result = targets.map { max(0, Int(floor($0 + 1e-9))) }
        var sum = result.reduce(0, +)
        let payerIndex = people.firstIndex(of: payer) ?? 0
        if sum < totalWon {
            result[payerIndex] += (totalWon - sum)
        } else if sum > totalWon {
            // 부동소수 보정(+1e-9)으로 1원 넘친 드문 경우: 큰 몫부터 1원씩 뺀다.
            var excess = sum - totalWon
            let order = result.indices.sorted { result[$0] == result[$1] ? $0 > $1 : result[$0] > result[$1] }
            for index in order where excess > 0 && result[index] > 0 {
                let take = min(excess, result[index])
                result[index] -= take
                excess -= take
            }
            sum = result.reduce(0, +)
            if sum != totalWon { result[payerIndex] += (totalWon - sum) }
        }
        return result
    }

    /// 송금 수를 줄인다. 큰 빚 ↔ 큰 받을 돈을 짝짓는 결과(같은 금액은 `order` 순서)를 기본으로 하고, 0이 아닌 사람이 4~12명이고
    /// 합이 0인 묶음 여럿으로 나뉠 때 묶음마다 짝지은 결과가 더 적을 때만 그것을 쓴다(k명 묶음은 k−1건).
    public static func transfers(_ balances: [String: Int], order: [String]) -> [Transfer] {
        var seen = Set<String>()
        let names = (order + balances.keys.sorted()).filter { balances[$0] != nil && seen.insert($0).inserted }
        let nets = names.map { (name: $0, net: balances[$0] ?? 0) }
        let plain = greedy(nets)
        guard plain.count > 2, let groups = zeroSumGroups(nets), groups.count > 1 else { return plain }
        let grouped = groups.flatMap { greedy($0.map { nets[$0] }) }
        return grouped.count < plain.count ? grouped : plain
    }

    private typealias Side = (name: String, amount: Int, order: Int)

    public static func greedy(_ nets: [(name: String, net: Int)]) -> [Transfer] {
        let first: (Side, Side) -> Bool = { $0.amount == $1.amount ? $0.order < $1.order : $0.amount > $1.amount }
        var creditors: [Side] = nets.enumerated().filter { $0.element.net > 0 }.map { ($0.element.name, $0.element.net, $0.offset) }.sorted(by: first)
        var debtors: [Side] = nets.enumerated().filter { $0.element.net < 0 }.map { ($0.element.name, -$0.element.net, $0.offset) }.sorted(by: first)
        var result: [Transfer] = []
        var creditor = 0, debtor = 0
        while creditor < creditors.count, debtor < debtors.count {
            let amount = min(creditors[creditor].amount, debtors[debtor].amount)
            result.append(Transfer(from: debtors[debtor].name, to: creditors[creditor].name, amount: amount))
            creditors[creditor].amount -= amount
            debtors[debtor].amount -= amount
            if creditors[creditor].amount == 0 { creditor += 1 }
            if debtors[debtor].amount == 0 { debtor += 1 }
        }
        return result
    }

    /// 0이 아닌 잔액을 합이 0인 묶음으로 가장 많이 나눈다(`nets` 자리 번호, 묶음 안은 목록 순서). 4~12명이 아니거나 합이 0이 아니면 nil.
    public static func zeroSumGroups(_ nets: [(name: String, net: Int)]) -> [[Int]]? {
        let indices = nets.indices.filter { nets[$0].net != 0 }
        let units = indices.map { nets[$0].net }
        let count = indices.count
        guard count >= 4, count <= 12, units.reduce(0, +) == 0 else { return nil }
        let full = (1 << count) - 1
        var sums = [Int](repeating: 0, count: full + 1)
        for mask in 1...full { sums[mask] = sums[mask & (mask - 1)] + units[mask.trailingZeroBitCount] }
        // best[mask]: mask에서 한 명씩 빼 나갈 때 만날 수 있는 합 0 묶음의 최대 수.
        var best = [Int](repeating: 0, count: full + 1)
        for mask in 1...full {
            var value = 0, rest = mask
            while rest != 0 {
                let bit = rest & -rest
                value = max(value, best[mask ^ bit])
                rest ^= bit
            }
            best[mask] = value + (sums[mask] == 0 ? 1 : 0)
        }
        // 같은 사슬을 낮은 자리부터 거슬러 가며 합이 0이 될 때마다 묶음을 끊는다.
        var groups: [[Int]] = [], current: [Int] = [], mask = full
        while mask != 0 {
            let target = best[mask] - (sums[mask] == 0 ? 1 : 0)
            var rest = mask, chosen = -1
            while rest != 0 {
                let bit = rest & -rest
                if best[mask ^ bit] == target { chosen = bit.trailingZeroBitCount; break }
                rest ^= bit
            }
            guard chosen >= 0 else { return nil }
            current.append(chosen)
            mask ^= 1 << chosen
            if sums[mask] == 0 {
                groups.append(current.sorted().map { indices[$0] })
                current = []
            }
        }
        guard current.isEmpty else { return nil }
        return groups.sorted { ($0.first ?? 0) < ($1.first ?? 0) }
    }
}

extension Calendar {
    /// 그 날짜 다음 날 0시. 서머타임으로 23·25시간인 날도 맞다(DBG1212A01).
    func nextStartOfDay(after date: Date) -> Date {
        let start = startOfDay(for: date)
        return self.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86_400)
    }
}
