import Foundation

/// 진단 기록을 받는 쪽(RFT1128A07). 앱·패키지는 `TaptionPlanDiagnosticsLogger.shared`를 직접 부르지 않고
/// `TaptionDiagnosticsLog.record`를 부른다. 시험은 `TaptionDiagnosticsLog.$recorder.withValue(...)`로
/// 기록을 가로챌 수 있다. 기본값은 지금처럼 파일 로그(`shared`)라 동작은 같다.
public protocol TaptionDiagnosticsRecording: Sendable {
    func record(_ event: String, level: TaptionDiagnosticsLevel, fields: [String: String], metrics: [String: Double])
}

extension TaptionPlanDiagnosticsLogger: TaptionDiagnosticsRecording {}

public enum TaptionDiagnosticsLog {
    /// 이 작업(과 자식 작업)이 쓰는 기록 대상. 분리된 작업(detached)은 물려받지 않으므로 기본 파일 로그로 간다.
    @TaskLocal public static var recorder: any TaptionDiagnosticsRecording = TaptionPlanDiagnosticsLogger.shared

    public static func record(
        _ event: String,
        level: TaptionDiagnosticsLevel = .info,
        fields: [String: String] = [:],
        metrics: [String: Double] = [:]
    ) {
        recorder.record(event, level: level, fields: fields, metrics: metrics)
    }
}

extension TaptionDiagnosticsLog {
    /// 실패해도 화면은 이어 가지만 조용히 삼키면 안 되는 저장·파일 작업(TDB1212A04). `try?` 대신 쓴다.
    /// 실패하면 `io_failed`(작업 이름·오류 종류·도메인·코드)를 남기고 nil을 돌려준다.
    /// 파일 경로·내용·설명 문구는 남기지 않는다(설명에 파일 이름이 들어갈 수 있다).
    @discardableResult
    public static func attempt<T>(_ operation: StaticString, _ body: () throws -> T) -> T? {
        do {
            return try body()
        } catch {
            recordFailure(operation, error)
            return nil
        }
    }

    /// `attempt`의 비동기판.
    @discardableResult
    public static func attempt<T>(_ operation: StaticString, _ body: () async throws -> T) async -> T? {
        do {
            return try await body()
        } catch {
            recordFailure(operation, error)
            return nil
        }
    }

    /// 파일·폴더가 실제로 있을 때만 지우고, 실패하면 `io_failed`(경로 비노출)를 남긴다(TDB1215A01).
    /// 원래 없는 파일이면 잡음 로그를 남기지 않고 true를 돌려준다.
    @discardableResult
    public static func removeItemIfPresent(
        _ operation: StaticString,
        at url: URL,
        fileManager: FileManager = .default
    ) -> Bool {
        guard fileManager.fileExists(atPath: url.path) else { return true }
        return attempt(operation) { try fileManager.removeItem(at: url) } != nil
    }

    public static func recordFailure(_ operation: StaticString, _ error: Error) {
        recordFailure(operationName: "\(operation)", error)
    }

    public static func recordFailure(operationName: String, _ error: Error) {
        let value = error as NSError
        record("io_failed", level: .error, fields: [
            "op": operationName,
            "error_type": String(reflecting: type(of: error)),
            "error_domain": value.domain,
            "error_code": String(value.code),
        ])
    }
}
