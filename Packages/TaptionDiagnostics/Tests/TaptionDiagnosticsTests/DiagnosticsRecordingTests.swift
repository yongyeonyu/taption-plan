import Foundation
import XCTest
@testable import TaptionDiagnostics

/// RFT1128A07: 기록 대상을 작업 단위로 바꿔 끼울 수 있는지, 기본값은 파일 로그인지 본다.
final class DiagnosticsRecordingTests: XCTestCase {
    private final class Capture: TaptionDiagnosticsRecording, @unchecked Sendable {
        private let lock = NSLock()
        private var events: [(String, TaptionDiagnosticsLevel, [String: String], [String: Double])] = []
        func record(_ event: String, level: TaptionDiagnosticsLevel, fields: [String: String], metrics: [String: Double]) {
            lock.withLock { events.append((event, level, fields, metrics)) }
        }
        var names: [String] { lock.withLock { events.map(\.0) } }
        var first: (String, TaptionDiagnosticsLevel, [String: String], [String: Double])? { lock.withLock { events.first } }
    }

    func testDefaultRecorderIsSharedFileLogger() {
        XCTAssertTrue(TaptionDiagnosticsLog.recorder as AnyObject === TaptionPlanDiagnosticsLogger.shared)
    }

    func testTaskLocalRecorderCapturesEventsWithArguments() {
        let capture = Capture()
        TaptionDiagnosticsLog.$recorder.withValue(capture) {
            TaptionDiagnosticsLog.record("unit_event", level: .error, fields: ["k": "v"], metrics: ["n": 2])
        }
        XCTAssertEqual(capture.names, ["unit_event"])
        XCTAssertEqual(capture.first?.1, .error)
        XCTAssertEqual(capture.first?.2, ["k": "v"])
        XCTAssertEqual(capture.first?.3, ["n": 2])
        TaptionDiagnosticsLog.record("outside_event")
        XCTAssertEqual(capture.names, ["unit_event"])
    }

    func testChildTaskInheritsRecorder() async {
        let capture = Capture()
        await TaptionDiagnosticsLog.$recorder.withValue(capture) {
            await Task { TaptionDiagnosticsLog.record("child_event") }.value
        }
        XCTAssertEqual(capture.names, ["child_event"])
    }

    /// TDB1212A04: 저장 실패는 nil로 이어 가되 `io_failed`를 남긴다. 경로·설명 문구는 남기지 않는다.
    func testAttemptRecordsFailureWithoutPathAndReturnsNil() {
        let capture = Capture()
        let missing = URL(fileURLWithPath: "/nonexistent-\(UUID().uuidString)/secret-name.json")
        let result: Void? = TaptionDiagnosticsLog.$recorder.withValue(capture) {
            TaptionDiagnosticsLog.attempt("unit_write") { try Data([1]).write(to: missing) }
        }
        XCTAssertNil(result)
        XCTAssertEqual(capture.names, ["io_failed"])
        XCTAssertEqual(capture.first?.1, .error)
        let fields = capture.first?.2 ?? [:]
        XCTAssertEqual(fields["op"], "unit_write")
        XCTAssertEqual(fields["error_domain"], NSCocoaErrorDomain)
        XCTAssertFalse(fields.values.contains { $0.contains("secret-name") })
    }

    func testAttemptReturnsValueAndRecordsNothingOnSuccess() async {
        let capture = Capture()
        let value = await TaptionDiagnosticsLog.$recorder.withValue(capture) {
            await TaptionDiagnosticsLog.attempt("unit_async") { () async throws -> Int in 7 }
        }
        XCTAssertEqual(value, 7)
        XCTAssertTrue(capture.names.isEmpty)
    }
}
