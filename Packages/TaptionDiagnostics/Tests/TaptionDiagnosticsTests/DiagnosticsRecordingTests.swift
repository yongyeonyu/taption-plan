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
}
