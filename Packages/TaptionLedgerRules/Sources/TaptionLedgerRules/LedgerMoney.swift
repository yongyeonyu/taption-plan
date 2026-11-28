import Foundation
import TaptionLedgerCore
import TaptionPlanCore
import TaptionPlanStore
import TaptionDayEngine
import TaptionRules
import TaptionAssistantProtocol
import TaptionWatchSync

@MainActor
public enum LedgerMoney: Sendable {
    private static let whole = formatter(digits: 0)
    private static let cents = formatter(digits: 2)

    private static func formatter(digits: Int) -> NumberFormatter {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.maximumFractionDigits = digits
        return formatter
    }

    public static func text(_ amount: Double, currency: String = "KRW", language: MapHomeLanguage) -> String {
        let formatter = currency == "KRW" || currency == "JPY" ? whole : cents
        let number = formatter.string(from: NSNumber(value: amount)) ?? "\(amount)"
        return currency == "KRW" ? language.text("\(number)원", "₩\(number)") : "\(currency) \(number)"
    }
}
