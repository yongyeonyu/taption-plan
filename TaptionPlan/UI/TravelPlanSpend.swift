import SwiftUI
import TaptionPlanStore

/// 여행 계획표와 장부를 잇는다(TVZ1112A01): 일정 칸에 그 시간에 쓴 돈을 보이고, 재생 시각으로 지출을 넣는다.
enum TravelPlanSpend {
    /// 돈 줄·여행 카드의 앞 금액(대표 결정 2026-11-13): 예산을 정했으면 남은 돈, 안 정했으면 쓴 돈.
    static func headline(_ sheet: LedgerTripSheet) -> (amount: Double, isLeftover: Bool) {
        sheet.budget > 0 ? (sheet.leftover, true) : (sheet.myCost, false)
    }

    /// 그 여행 일정들의 예상 지출 합(원).
    static func plannedTotal(items: [TravelTripItem], tripID: String) -> Double {
        items.reduce(0) { $0 + ($1.tripID == tripID ? $1.plannedSpendKRW ?? 0 : 0) }
    }

    /// 일정별 쓴 돈(원). 직접 연결한 `tripItemID`가 있으면 우선하고, 없으면 지출 시각이 일정 시간 안에 들 때 붙인다(겹치면 늦게 시작한 일정).
    /// 이체·수입·취소된 결제는 세지 않는다.
    static func byItem(items: [TravelTripItem], tripID: String, entries: [LedgerEntry]) -> [String: Double] {
        let mine = items.filter { $0.tripID == tripID }.sorted { $0.start > $1.start }
        let validIDs = Set(mine.map(\.itemID))
        var result: [String: Double] = [:]
        for entry in entries where entry.tripID == tripID && entry.kind == .expense && entry.transfer == nil && entry.countedKRW > 0 {
            if let linked = entry.tripItemID, validIDs.contains(linked) {
                result[linked, default: 0] += entry.countedKRW
                continue
            }
            guard let item = mine.first(where: { $0.start <= entry.occurredAt && entry.occurredAt < $0.end }) else { continue }
            result[item.itemID, default: 0] += entry.countedKRW
        }
        return result
    }

    /// 여행 지출 가운데 직접 연결(`tripItemID`)도 없고 어느 일정 시각에도 속하지 않는 지출(TAR1215A02).
    static func unlinkedEntries(items: [TravelTripItem], tripID: String, entries: [LedgerEntry]) -> [LedgerEntry] {
        let mine = items.filter { $0.tripID == tripID }
        let validIDs = Set(mine.map(\.itemID))
        return entries.filter { entry in
            guard entry.tripID == tripID, entry.kind == .expense, entry.transfer == nil, entry.countedKRW > 0 else { return false }
            if let linked = entry.tripItemID, validIDs.contains(linked) { return false }
            return !mine.contains { $0.start <= entry.occurredAt && entry.occurredAt < $0.end }
        }.sorted { $0.occurredAt < $1.occurredAt }
    }

    /// 칸·재생 헤드에서 넣는 지출의 시각(TVM1117A02): 일정 칸이면 그 일정의 시차(0시 전부터 이어진 칸은 끝 쪽 시차),
    /// 시각만 있으면 그 날·그 분의 시차(출국 비행 전은 출발지, 도착부터 여행지). 지금 시차를 쓰지 않는다.
    static func date(trip: TravelTrip, items: [TravelTripItem], dayKey: String, minute: Int, itemID: String? = nil) -> Date {
        let item = itemID.flatMap { id in items.first { $0.tripID == trip.id && $0.itemID == id } }
        let offset = item.map { TravelTripDay.string(for: $0.start, offsetSeconds: $0.startOffsetSeconds) == dayKey ? $0.startOffsetSeconds : $0.endOffsetSeconds }
            ?? TravelTimeZones.offset(trip: trip, items: items, dayKey: dayKey, minute: minute)
        return TravelQuickEntrySheet.date(dayKey: dayKey, minute: minute, offsetSeconds: offset)
    }

    /// 그 시각으로 미리 채운 새 지출.
    static func draft(tripID: String, at date: Date) -> LedgerEntry {
        LedgerEntry(occurredAt: date, amount: 0, title: "", tripID: tripID)
    }

    /// 이동 일정의 이름 후보로 먼저 보이는 탈것. 고양이 동작이 이 낱말로 정해진다(`TravelPlayhead.vehicle`).
    static func vehicles(_ language: MapHomeLanguage) -> [String] {
        [("도보", "Walk"), ("지하철", "Subway"), ("버스", "Bus"), ("택시", "Taxi"), ("기차", "Train"), ("비행기", "Flight"), ("배", "Ferry")]
            .map { language.runtimeText($0.0, $0.1) }
    }
}

/// 여행 머리말 아래의 돈 줄(대표 결정 2026-12-15 한 줄 컴팩트 칩):
/// 메인(남은 예산 또는 쓴 돈) + 여행지 통화 현금 + 카드 잔액(초과 시 빨간 마이너스), 나머지 통화는 +N. 누르면 여행 장부(지갑)를 연다.
struct TravelMoneyBar: View {
    let sheet: LedgerTripSheet?
    var wallet: LedgerTripWallet? = nil
    /// 계획표가 올라와 있어 재생 헤드 시각까지만 센 금액인지.
    let isUpTo: Bool
    let language: MapHomeLanguage
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let sheet {
                    let spent = LedgerMoney.text(sheet.myCost, language: language)
                    let spentText = isUpTo ? language.runtimeText("여기까지 \(spent)", "So far \(spent)") : language.runtimeText("쓴 돈 \(spent)", "Spent \(spent)")
                    if TravelPlanSpend.headline(sheet).isLeftover {
                        Label(LedgerMoney.text(sheet.leftover, language: language), systemImage: "wonsign.circle.fill")
                            .fontWeight(TaptionWeight.heading)
                            .foregroundStyle(sheet.leftover < 0 ? TravelInk.actual : TravelInk.plan)
                            .lineLimit(1)
                    } else {
                        Label(spentText, systemImage: "wonsign.circle.fill")
                            .lineLimit(1)
                    }
                    if let wallet, hasWalletChips(wallet) {
                        Spacer(minLength: 4)
                        walletChips(wallet)
                    } else if TravelPlanSpend.headline(sheet).isLeftover {
                        Spacer(minLength: 0)
                        Text(spentText).opacity(0.8).lineLimit(1)
                    } else {
                        Spacer(minLength: 0)
                    }
                } else {
                    Label(language.text("여행 장부 만들기", "Start trip ledger"), systemImage: "wonsign.circle")
                    Spacer(minLength: 0)
                }
            }
            .font(.footnote.weight(TaptionWeight.emphasis).monospacedDigit())
            .padding(.horizontal, 12)
            .frame(height: TaptionControl.chip)
            .background(TravelInk.panel, in: Capsule())
            // 얇은 선(DSN1201A06): 지도 위 판들과 같은 옅은 테두리.
            .overlay { Capsule().strokeBorder(TravelInk.border.opacity(0.8), lineWidth: 1) }
            .taptionTouchTarget(visualWidth: TaptionControl.primary, visualHeight: TaptionControl.chip)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("travelMoneyBar")
    }

    private func hasWalletChips(_ wallet: LedgerTripWallet) -> Bool {
        wallet.primaryForeignPocket != nil || wallet.cardRemainingKRW != nil || wallet.cardSpentKRW > 0
    }

    @ViewBuilder private func walletChips(_ wallet: LedgerTripWallet) -> some View {
        HStack(spacing: 6) {
            if let pocket = wallet.primaryForeignPocket {
                let amount = pocket.remainingCash ?? pocket.spentCash
                Label(LedgerMoney.text(amount, currency: pocket.currency, language: language), systemImage: "banknote")
                    .font(.caption.weight(TaptionWeight.emphasis).monospacedDigit())
                    .foregroundStyle(TravelInk.plan)
                    .lineLimit(1)
            }
            if let cardLeft = wallet.cardRemainingKRW {
                Label(LedgerMoney.text(cardLeft, language: language), systemImage: "creditcard")
                    .font(.caption.weight(TaptionWeight.emphasis).monospacedDigit())
                    .foregroundStyle(cardLeft < 0 ? TravelInk.actual : TravelInk.plan.opacity(0.85))
                    .lineLimit(1)
            } else if wallet.cardSpentKRW > 0 {
                Label(LedgerMoney.text(wallet.cardSpentKRW, language: language), systemImage: "creditcard")
                    .font(.caption.weight(TaptionWeight.emphasis).monospacedDigit())
                    .foregroundStyle(TravelInk.plan.opacity(0.85))
                    .lineLimit(1)
            }
            if wallet.extraPocketCount > 0 {
                Text("+\(wallet.extraPocketCount)")
                    .font(.caption2.weight(TaptionWeight.heading).monospacedDigit())
                    .foregroundStyle(TravelInk.plan.opacity(0.75))
            }
        }
    }
}
