import Foundation
import Testing
@testable import TaptionLedgerCore

struct LedgerSettlementExtrasTests {
    private let base = Date(timeIntervalSince1970: 1_794_000_000)

    private func makeTrip(id: String = "t1", members: [String] = ["민수", "지영"], checks: [String: Double]? = nil) -> LedgerTrip {
        LedgerTrip(id: id, name: "오사카", start: base, end: base.addingTimeInterval(2 * 86_400), members: members, checks: checks)
    }

    // MARK: - U6 환율 없음 경고

    @Test func missingRateEntriesFindsOnlyUncanceledForeignExpensesWithoutKRW() {
        let missing = LedgerEntry(occurredAt: base.addingTimeInterval(100), amount: 2_500, currency: "JPY", amountKRW: nil, title: "라멘", tripID: "t1")
        let priced = LedgerEntry(occurredAt: base.addingTimeInterval(200), amount: 1_000, currency: "JPY", amountKRW: 9_000, title: "커피", tripID: "t1")
        let krwMissing = LedgerEntry(occurredAt: base.addingTimeInterval(300), amount: 5_000, currency: "KRW", amountKRW: nil, title: "원화", tripID: "t1")
        let canceled = LedgerEntry(occurredAt: base.addingTimeInterval(400), amount: 3_000, currency: "JPY", amountKRW: nil, title: "취소", tripID: "t1", canceledAt: base.addingTimeInterval(500))
        let income = LedgerEntry(occurredAt: base.addingTimeInterval(500), amount: 1_000, currency: "JPY", amountKRW: nil, kind: .income, title: "환불", tripID: "t1")
        let otherTrip = LedgerEntry(occurredAt: base.addingTimeInterval(600), amount: 50, currency: "USD", amountKRW: nil, title: "다른 여행", tripID: "t2")
        let earlier = LedgerEntry(occurredAt: base.addingTimeInterval(50), amount: 40, currency: "USD", amountKRW: nil, title: "면세", tripID: "t1")

        let found = LedgerTripMath.missingRateEntries(
            tripID: "t1",
            entries: [missing, priced, krwMissing, canceled, income, otherTrip, earlier]
        )
        #expect(found.map(\.id) == [earlier.id, missing.id])
    }

    // MARK: - U3 참여자 고정

    @Test func snapshotImplicitParticipantsFreezesOnlyImplicitEveryoneExpenses() {
        let trip = makeTrip(members: ["민수"])
        let implicitManual = LedgerEntry(occurredAt: base, amount: 20_000, amountKRW: 20_000, title: "저녁", tripID: "t1", source: .manual)
        var explicitChosen = LedgerEntry(occurredAt: base, amount: 10_000, amountKRW: 10_000, title: "택시", tripID: "t1", source: .message)
        explicitChosen.shareChosen = true // 자동 기록이지만 사용자가 다 같이 선택
        let autoUnchosen = LedgerEntry(occurredAt: base, amount: 5_000, amountKRW: 5_000, title: "편의점", tripID: "t1", source: .message) // effectiveShareNames == [@me]
        let explicitPick = LedgerEntry(occurredAt: base, amount: 8_000, amountKRW: 8_000, title: "기념품", tripID: "t1", shareNames: [LedgerTrip.me])
        let income = LedgerEntry(occurredAt: base, amount: 10_000, amountKRW: 10_000, kind: .income, title: "환불", tripID: "t1")

        let frozen = LedgerTripMath.snapshotImplicitParticipants(
            trip: trip,
            entries: [implicitManual, explicitChosen, autoUnchosen, explicitPick, income]
        )
        #expect(Set(frozen.map(\.id)) == Set([implicitManual.id, explicitChosen.id]))
        for item in frozen {
            #expect(item.shareNames == [LedgerTrip.me, "민수"])
            #expect(item.shareChosen == true)
        }

        // 동행에 지영을 더해도 고정된 지난 지출은 나·민수 2명만 나눈다.
        var expandedTrip = trip
        expandedTrip.members = ["민수", "지영"]
        let sheet = LedgerTripMath.sheet(expandedTrip, entries: frozen)
        #expect(sheet.myCost == 15_000)
        #expect(sheet.balances["지영"] == 0)
        #expect(sheet.balances["민수"] == -15_000)
    }

    // MARK: - U4 금액·퍼센트 나누기

    @Test func validateWeightsChecksPercentAndExactTolerances() {
        let people = [LedgerTrip.me, "민수", "지영"]
        // 퍼센트 ±0.005 허용
        #expect(LedgerSplit.validateWeights(mode: .percent, totalAmount: 30_000, among: people, weights: [LedgerTrip.me: 33.33, "민수": 33.33, "지영": 33.34]) == .valid)
        #expect(LedgerSplit.validateWeights(mode: .percent, totalAmount: 30_000, among: people, weights: [LedgerTrip.me: 33.33, "민수": 33.33, "지영": 33.344]) == .valid)
        if case .sumMismatch = LedgerSplit.validateWeights(mode: .percent, totalAmount: 30_000, among: people, weights: [LedgerTrip.me: 50, "민수": 30, "지영": 10]) {
            // ok
        } else {
            Issue.record("Expected sumMismatch for 90%")
        }
        // 전원 값 필요
        #expect(LedgerSplit.validateWeights(mode: .percent, totalAmount: 30_000, among: people, weights: [LedgerTrip.me: 60, "민수": 40]) == .missingOrInvalid)
        // 금액 KRW ±0.5 허용, USD ±0.005 허용
        #expect(LedgerSplit.validateWeights(mode: .exact, totalAmount: 10_000, currency: "KRW", among: [LedgerTrip.me, "민수"], weights: [LedgerTrip.me: 6_000, "민수": 4_000]) == .valid)
        #expect(LedgerSplit.validateWeights(mode: .exact, totalAmount: 10.0, currency: "USD", among: [LedgerTrip.me, "민수"], weights: [LedgerTrip.me: 6.002, "민수": 4.002]) == .valid)
        if case .sumMismatch = LedgerSplit.validateWeights(mode: .exact, totalAmount: 10.0, currency: "USD", among: [LedgerTrip.me, "민수"], weights: [LedgerTrip.me: 6.01, "민수": 4.01]) {
            // ok
        } else {
            Issue.record("Expected sumMismatch for USD diff 0.02")
        }
    }

    @Test func splitSharesHandlesExactPercentOverflowAndRemainderToPayer() {
        let people = [LedgerTrip.me, "민수", "지영"]
        // 퍼센트 나누기 + 끝전은 결제자(민수)에게
        let pct = LedgerSplit.shares(10_000, among: people, payer: "민수", mode: .percent, weights: [LedgerTrip.me: 33.33, "민수": 33.33, "지영": 33.33])
        #expect(pct.reduce(0, +) == 10_000)
        #expect(pct[1] == 3_334) // 결제자 민수가 1원 나머지 받음
        #expect(pct[0] == 3_333 && pct[2] == 3_333)

        // 금액 나누기: 합이 넘으면 비율로 줄인다
        let overflow = LedgerSplit.shares(10_000, among: [LedgerTrip.me, "민수"], payer: LedgerTrip.me, mode: .exact, weights: [LedgerTrip.me: 9_000, "민수": 6_000], entryAmount: 10_000)
        #expect(overflow == [6_000, 4_000])

        // 외화 금액 나누기: JPY 3,000 = KRW 27,000을 2,000 : 1,000으로 나누면 18,000 : 9,000
        let jpy = LedgerSplit.shares(27_000, among: [LedgerTrip.me, "민수"], payer: LedgerTrip.me, mode: .exact, weights: [LedgerTrip.me: 2_000, "민수": 1_000], entryAmount: 3_000)
        #expect(jpy == [18_000, 9_000])

        // 깨진 가중치(일부 누락)는 안전하게 균등 분배로 폴백
        let fallback = LedgerSplit.shares(10_000, among: [LedgerTrip.me, "민수"], payer: LedgerTrip.me, mode: .percent, weights: [LedgerTrip.me: 80])
        #expect(fallback == [5_000, 5_000])
    }

    @Test func tripSheetAndRollupsUseWeightedSplitsConsistently() {
        let trip = makeTrip(members: ["민수"])
        let dinner = LedgerEntry(
            occurredAt: base.addingTimeInterval(3_600), amount: 100_000, amountKRW: 100_000,
            title: "고깃집", payer: LedgerTrip.me, tripID: "t1",
            shareNames: [LedgerTrip.me, "민수"], splitMode: .percent,
            shareWeights: [LedgerTrip.me: 70, "민수": 30]
        )
        let refund = LedgerEntry(
            occurredAt: base.addingTimeInterval(7_200), amount: 20_000, amountKRW: 20_000,
            kind: .income, title: "할인 환불", tripID: "t1"
        )
        var linkedRefund = refund
        linkedRefund.refundOf = dinner.id

        let entries = [dinner, linkedRefund]
        let sheet = LedgerTripMath.sheet(trip, entries: entries)
        // 순지출 80,000원의 70% = 56,000원 (내 몫), 30% = 24,000원 (민수 몫)
        #expect(sheet.myCost == 56_000)
        #expect(sheet.transfers == [.init(from: "민수", to: LedgerTrip.me, amountKRW: 24_000)])

        // 일상 달별 여행 묶음 줄의 내 몫도 정산과 정확히 같다
        let rollups = LedgerTripRollups.rollups(trips: [trip], entries: entries, from: base, to: base.addingTimeInterval(86_400))
        #expect(rollups.first?.amountKRW == 56_000)
    }

    @Test func safeDecodeDropsMalformedSplitAndChecksWithoutDroppingRecords() throws {
        let id = UUID().uuidString
        let rawEntry = #"{"id":"\#(id)","occurredAt":800000000,"amount":10000,"splitMode":"weird","shareWeights":"bad"}"#
        let entry = try JSONDecoder().decode(LedgerEntry.self, from: Data(rawEntry.utf8))
        #expect(entry.splitMode == nil)
        #expect(entry.shareWeights == nil)

        let rawTrip = #"{"id":"t1","name":"부산","start":800000000,"end":800086400,"checks":"bad"}"#
        let trip = try JSONDecoder().decode(LedgerTrip.self, from: Data(rawTrip.utf8))
        #expect(trip.checks == nil)
    }

    // MARK: - U7 송금 체크·조사·공유 글

    @Test func settlementCheckTracksUncheckedCheckedAndAmountChanged() {
        let transfer = LedgerTripSheet.Transfer(from: "민수", to: LedgerTrip.me, amountKRW: 25_000)
        #expect(LedgerSettlementCheck.status(for: transfer, checks: nil) == .unchecked)

        let checked = LedgerSettlementCheck.toggled(transfer, in: nil)
        #expect(LedgerSettlementCheck.status(for: transfer, checks: checked) == .checked)

        let changedTransfer = LedgerTripSheet.Transfer(from: "민수", to: LedgerTrip.me, amountKRW: 30_000)
        #expect(LedgerSettlementCheck.status(for: changedTransfer, checks: checked) == .amountChanged(checkedKRW: 25_000))

        // 금액 바뀜 상태에서 다시 누르면 새 금액(30,000)으로 확정된다
        let reconfirmed = LedgerSettlementCheck.toggled(changedTransfer, in: checked)
        #expect(LedgerSettlementCheck.status(for: changedTransfer, checks: reconfirmed) == .checked)

        // 같은 금액에서 다시 누르면 체크 해제
        let unchecked = LedgerSettlementCheck.toggled(changedTransfer, in: reconfirmed)
        #expect(unchecked == nil)
    }

    @Test func koreanParticlesAndShareTextFormatCorrectly() {
        #expect(LedgerKoreanParticle.iGa("민수") == "민수가")
        #expect(LedgerKoreanParticle.iGa("지영") == "지영이")
        #expect(LedgerKoreanParticle.eulReul("15,000원") == "15,000원을")
        #expect(LedgerKoreanParticle.eulReul("커피") == "커피를")

        let transfer = LedgerTripSheet.Transfer(from: "지영", to: "민수", amountKRW: 15_000)
        let checks = LedgerSettlementCheck.toggled(transfer, in: nil)
        let trip = makeTrip(members: ["민수", "지영"], checks: checks)
        let sheet = LedgerTripSheet(
            budget: 0, otherIncome: 0, myPaid: 0, myCost: 15_000, sharedTotal: 45_000,
            balances: ["지영": -15_000, "민수": 15_000], transfers: [transfer]
        )
        let text = LedgerSettlementShareText.build(
            trip: trip,
            sheet: sheet,
            dateRange: "12월 1일 – 12월 3일",
            displayName: { $0 == LedgerTrip.me ? "나" : $0 },
            formatKRW: { "\(Int($0))원" },
            labels: .init(
                titleSuffix: "정산",
                sharedTotalLabel: "다 같이 쓴 돈",
                myShareLabel: "내 몫",
                nothingToSettle: "주고받을 돈이 없어요.",
                checkedTag: "완료",
                amountChangedTag: "금액 바뀜",
                footer: "BOKKI Plan에서 계산했어요.",
                useKoreanParticles: true
            )
        )
        #expect(text.contains("[오사카 정산]"))
        #expect(text.contains("지영이 민수에게 15000원을 보내요 [완료]"))
        #expect(text.contains("BOKKI Plan에서 계산했어요."))
    }
}
