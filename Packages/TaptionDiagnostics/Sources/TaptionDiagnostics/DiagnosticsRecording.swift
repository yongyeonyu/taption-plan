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
