import Foundation
import XCTest
@testable import SeasonPackKit

/// SEA1119A02: 패키지가 그리는 문구가 앱 번들의 언어 표를 찾고, 없으면 영어로 돌아간다.
final class SeasonPackUITextTests: XCTestCase {
    func testKoreanAndEnglishNeedNoLookup() {
        XCTAssertEqual(SeasonPackText.ui("최신 상태", "Up to date", language: "ko"), "최신 상태")
        XCTAssertEqual(SeasonPackText.ui("최신 상태", "Up to date", language: "en-GB"), "Up to date")
    }

    func testMissingTranslationFallsBackToEnglishWithArguments() {
        let text = SeasonPackText.ui("시즌 팩 받는 중 {0}%", "Downloading season pack {0}%", language: "xx", arguments: ["42"])
        XCTAssertEqual(text, "Downloading season pack 42%")
    }

    func testLookupReadsUITextTableOfLanguageBundle() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("SeasonPackUIText-\(UUID().uuidString)")
        let lproj = root.appendingPathComponent("de.lproj")
        try FileManager.default.createDirectory(at: lproj, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        try #""최신 상태|Up to date" = "Aktuell";"#.write(to: lproj.appendingPathComponent("UIText.strings"), atomically: true, encoding: .utf8)
        let bundle = try XCTUnwrap(Bundle(path: root.path))
        XCTAssertEqual(SeasonPackText.lookup(key: "최신 상태|Up to date", language: "de-AT", bundle: bundle), "Aktuell")
        XCTAssertNil(SeasonPackText.lookup(key: "확인 중|Verifying", language: "de", bundle: bundle))
    }

    func testFillReplacesNumberedPlaceholders() {
        XCTAssertEqual(SeasonPackText.fill("{1} · {0}", ["a", "b"]), "b · a")
    }
}
