import Foundation

/// 여행 정산 송금 체크 상태(U7, TRP1215A06).
/// `"보내는사람>받는사람"`을 열쇠로 체크 당시 원화 금액을 적고, 이후 지출이 바뀌어 송금액이 달라지면 「금액 바뀜」으로 알린다.
public enum LedgerSettlementCheck {
    public enum Status: Equatable, Sendable {
        case unchecked
        case checked
        case amountChanged(checkedKRW: Double)
    }

    public static func key(from: String, to: String) -> String {
        "\(from)>\(to)"
    }

    public static func status(for transfer: LedgerTripSheet.Transfer, checks: [String: Double]?) -> Status {
        guard let stored = checks?[key(from: transfer.from, to: transfer.to)] else { return .unchecked }
        if LedgerSplit.won(stored) == LedgerSplit.won(transfer.amountKRW) { return .checked }
        return .amountChanged(checkedKRW: stored)
    }

    /// 송금 한 줄의 체크를 토글한다. 이미 같은 금액으로 체크돼 있으면 풀고, 미체크·금액 바뀜이면 지금 금액으로 체크한다.
    public static func toggled(_ transfer: LedgerTripSheet.Transfer, in checks: [String: Double]?) -> [String: Double]? {
        var next = checks ?? [:]
        let k = key(from: transfer.from, to: transfer.to)
        let currentWon = Double(LedgerSplit.won(transfer.amountKRW))
        if let existing = next[k], LedgerSplit.won(existing) == LedgerSplit.won(currentWon) {
            next.removeValue(forKey: k)
        } else {
            next[k] = currentWon
        }
        return next.isEmpty ? nil : next
    }

    public static func checkedCount(transfers: [LedgerTripSheet.Transfer], checks: [String: Double]?) -> Int {
        transfers.filter { status(for: $0, checks: checks) == .checked }.count
    }
}

/// 한국어 받침 조사 도우미(U7, TRP1215A06). 카톡 공유 글에서 「을/를」「이/가」「은/는」을 자연스럽게 붙인다.
public enum LedgerKoreanParticle {
    /// 마지막 글자(한글 음절·숫자)에 받침이 있는지 판정한다.
    public static func hasBatchim(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let last = trimmed.unicodeScalars.last else { return false }
        let value = last.value
        if (0xAC00...0xD7A3).contains(value) {
            return (value - 0xAC00) % 28 != 0
        }
        // 숫자의 한국어 읽기: 0(영)·1(일)·3(삼)·6(육)·7(칠)·8(팔)은 받침 있음, 2·4·5·9는 없음.
        switch last {
        case "0", "1", "3", "6", "7", "8": return true
        case "2", "4", "5", "9": return false
        default: return false
        }
    }

    public static func eulReul(_ text: String) -> String {
        text + (hasBatchim(text) ? "을" : "를")
    }

    public static func iGa(_ text: String) -> String {
        text + (hasBatchim(text) ? "이" : "가")
    }

    public static func eunNeun(_ text: String) -> String {
        text + (hasBatchim(text) ? "은" : "는")
    }
}

/// 카톡·메신저용 여행 정산 공유 글 생성기(U7, TRP1215A06).
/// 순수 엔진이라 언어별 문구는 호출부(`Labels`)에서 넘긴다(12개 언어 지원).
public enum LedgerSettlementShareText {
    public struct Labels: Sendable {
        public var titleSuffix: String
        public var sharedTotalLabel: String
        public var myShareLabel: String
        public var nothingToSettle: String
        public var checkedTag: String
        public var amountChangedTag: String
        public var missingRateNote: String?
        public var footer: String
        public var useKoreanParticles: Bool

        public init(
            titleSuffix: String,
            sharedTotalLabel: String,
            myShareLabel: String,
            nothingToSettle: String,
            checkedTag: String,
            amountChangedTag: String,
            missingRateNote: String? = nil,
            footer: String,
            useKoreanParticles: Bool
        ) {
            self.titleSuffix = titleSuffix
            self.sharedTotalLabel = sharedTotalLabel
            self.myShareLabel = myShareLabel
            self.nothingToSettle = nothingToSettle
            self.checkedTag = checkedTag
            self.amountChangedTag = amountChangedTag
            self.missingRateNote = missingRateNote
            self.footer = footer
            self.useKoreanParticles = useKoreanParticles
        }
    }

    public static func build(
        trip: LedgerTrip,
        sheet: LedgerTripSheet,
        dateRange: String,
        displayName: (String) -> String,
        formatKRW: (Double) -> String,
        labels: Labels
    ) -> String {
        var lines: [String] = []
        lines.append("[\(trip.name) \(labels.titleSuffix)]")
        if !dateRange.isEmpty { lines.append(dateRange) }
        lines.append("\(labels.sharedTotalLabel): \(formatKRW(sheet.sharedTotal)) · \(labels.myShareLabel): \(formatKRW(sheet.myCost))")
        if let note = labels.missingRateNote, !note.isEmpty {
            lines.append("※ \(note)")
        }
        lines.append("")
        if sheet.transfers.isEmpty {
            lines.append(labels.nothingToSettle)
        } else {
            for transfer in sheet.transfers {
                let from = displayName(transfer.from)
                let to = displayName(transfer.to)
                let amount = formatKRW(transfer.amountKRW)
                let status = LedgerSettlementCheck.status(for: transfer, checks: trip.checks)
                let tag: String = switch status {
                case .unchecked: ""
                case .checked: " [\(labels.checkedTag)]"
                case .amountChanged: " [\(labels.amountChangedTag)]"
                }
                if labels.useKoreanParticles {
                    lines.append("• \(LedgerKoreanParticle.iGa(from)) \(to)에게 \(LedgerKoreanParticle.eulReul(amount)) 보내요\(tag)")
                } else {
                    lines.append("• \(from) → \(to): \(amount)\(tag)")
                }
            }
        }
        lines.append("")
        lines.append(labels.footer)
        return lines.joined(separator: "\n")
    }
}
