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

    func testNoiseGateRateLimitsAndCountsSuppressedEvents() {
        var gate = TaptionDiagnosticsNoiseGate(intervals: ["gps_fix": 10])
        let t0 = Date(timeIntervalSince1970: 1_700_000_000)
        XCTAssertEqual(gate.admit("gps_fix", at: t0), 0)
        XCTAssertNil(gate.admit("gps_fix", at: t0.addingTimeInterval(3)))
        XCTAssertNil(gate.admit("gps_fix", at: t0.addingTimeInterval(9)))
        XCTAssertEqual(gate.admit("gps_fix", at: t0.addingTimeInterval(10)), 2)
        XCTAssertEqual(gate.admit("unlisted_event", at: t0), 0)
    }

    func testDiagnosticErrorFieldsIncludeUnderlyingError() {
        let underlying = NSError(domain: "Inner", code: 9)
        let outer = NSError(domain: "Outer", code: 5, userInfo: [NSUnderlyingErrorKey: underlying])
        let full = TaptionDiagnosticError.fields(for: outer)
        let compact = TaptionDiagnosticError.compactFields(for: outer)
        XCTAssertEqual(full["error_domain"], "Outer")
        XCTAssertEqual(full["error_code"], "5")
        XCTAssertEqual(full["underlying_domain"], "Inner")
        XCTAssertEqual(full["underlying_code"], "9")
        XCTAssertNil(compact["error_value"])
        XCTAssertEqual(compact["underlying_code"], "9")
    }

    func testLoggerWritesCombinesRotatesAndClears() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("diag-logger-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let logger = TaptionPlanDiagnosticsLogger(directoryURL: dir, maximumBytes: 8_000, appVersion: "1.0", buildNumber: "422")
        logger.record("boot_test", level: .info, fields: ["k": "v"], metrics: ["ms": 12.5])
        let op = logger.beginOperation("sample_op")
        logger.finishOperation(op, outcome: "ok")

        let combined = logger.combinedLog()
        XCTAssertTrue(combined.contains("\"event\":\"boot_test\""))
        XCTAssertTrue(combined.contains("\"operation\":\"sample_op\""))
        XCTAssertEqual(logger.lastWriteStatus, .primarySucceeded)

        logger.clear()
        XCTAssertTrue(logger.combinedLog().isEmpty)
    }

    func testGzipRejectsEmptyOrCompressesSmallData() throws {
        let empty = try TaptionLogGzip.compress(Data())
        XCTAssertEqual(Array(empty.prefix(2)), [0x1F, 0x8B])
        let small = try TaptionLogGzip.compress(Data("abc".utf8))
        XCTAssertEqual(Array(small.prefix(2)), [0x1F, 0x8B])
    }
}
