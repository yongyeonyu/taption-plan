import Foundation
import XCTest
import TaptionLedgerCore
@testable import TaptionLedgerRules

/// TGT1118A01 ⑤: 한국어·영어가 아닌 언어로 쓴 통행료 제목도 통행료로 알아본다.
final class LedgerTollTitleTests: XCTestCase {
    private func transport(_ title: String) -> LedgerEntry {
        LedgerEntry(occurredAt: Date(timeIntervalSince1970: 0), amount: 900, category: .transport, title: title)
    }

    func testRecognizesTollTitlesInAppLanguages() {
        let titles = [
            "인천 → 서울 통행료", "Toll: Seoul", "高速料金", "通行料 首都高", "过路费", "過路費",
            "Maut A1", "Péage A6", "Pedaggio A1", "Peaje AP-7", "Pedágio Anhanguera",
            "Phí cầu đường", "Bayar tol Jagorawi", "ค่าทางด่วน", "टोल"
        ]
        for title in titles {
            XCTAssertTrue(LedgerTollRepeat.isToll(transport(title)), title)
        }
    }

    func testIgnoresOtherTransportAndNonTransport() {
        XCTAssertFalse(LedgerTollRepeat.isToll(transport("Tolong taksi")))
        XCTAssertFalse(LedgerTollRepeat.isToll(transport("地下鉄")))
        let food = LedgerEntry(occurredAt: Date(timeIntervalSince1970: 0), amount: 900, category: .food, title: "Péage café")
        XCTAssertFalse(LedgerTollRepeat.isToll(food))
    }
}
