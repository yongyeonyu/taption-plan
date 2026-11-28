import Foundation
import XCTest
@testable import TaptionDiagnostics

/// 패키지로 옮긴 진단 로그 도구(PKG1128A04)가 앱 밖에서도 그대로 동작하는지 본다.
final class DiagnosticsLogPolicyTests: XCTestCase {
    func testGzipWritesGzipHeader() throws {
        let packed = try TaptionLogGzip.compress(Data(String(repeating: "log line\n", count: 200).utf8))
        XCTAssertEqual(Array(packed.prefix(2)), [0x1F, 0x8B])
        XCTAssertLessThan(packed.count, 1_800)
    }

    func testBoundedKeepsWholeTrailingLines() {
        let log = "first line\nsecond line\nthird line"
        XCTAssertEqual(TaptionPlanDiagnosticsLogPolicy.bounded(log, maximumBytes: 1_000), log)
        XCTAssertEqual(TaptionPlanDiagnosticsLogPolicy.bounded(log, maximumBytes: 16), "third line")
    }

    func testRedactsHealthFieldsButKeepsTechnicalOnes() {
        let line = #"{"event":"sleep_import","fields":{"duration_ms":"12","sleep_minutes":"400"}}"#
        let redacted = TaptionPlanDiagnosticsLogPolicy.redactingPersonalHealthFields(in: line)
        XCTAssertTrue(redacted.contains("duration_ms"))
        XCTAssertFalse(redacted.contains("sleep_minutes"))
        XCTAssertEqual(TaptionPlanDiagnosticsLogPolicy.redactingPersonalHealthFields(in: "heart rate 80"), "")
    }
}
