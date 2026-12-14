import Foundation
import TaptionPlanEngine

/// 강한 근거(ACC1114A01 B1): 결제 확인·사용자 확인·노선 확정. 이런 근거가 붙은 새 판정은 잠긴 자동 기록의
/// 분류·이름을 물려받지 않는다. 사용자가 고친 기록은 그대로 이긴다.
public enum StrongEvidence {
    /// 결제로 체류 자리를 확정한 표시(PAY1114A01). 앱의 `PaymentStayAnchor.evidencePrefix`가 이 값을 쓴다.
    public static let paymentPrefix = "결제 확인: "
    /// 버스 이름 단계가 붙이는 표시(`BusRideRecognizer`).
    public static let busRideConfirmed = "버스 구간 확정"
    /// 지하철 이름 단계가 붙이는 표시(`RailJourneyRecognizer`).
    public static let subwayRouteConfirmed = "지하철 노선 후보 확정"
    /// 사용자가 직접 확인한 분류(`ActivityClassifier`의 덮어쓰기). 「사용자 확인 패턴 N회」처럼 짐작한 것은 넣지 않는다.
    static let userConfirmed: Set<String> = ["사용자 확인", "사용자 확인 수면"]

    /// 이름 단계(결제·버스·지하철)가 붙이는 표시인가. 물려받을 때 같이 옮겨 다음 이름 단계가 자기 결과를 알아보게 한다.
    public static func isNamingMark(_ evidence: String) -> Bool {
        evidence.hasPrefix(paymentPrefix) || evidence == busRideConfirmed || evidence == subwayRouteConfirmed
    }

    public static func isStrong(_ evidence: String) -> Bool {
        isNamingMark(evidence) || userConfirmed.contains(evidence)
    }

    public static func has(_ actual: ActualRecord) -> Bool {
        actual.evidence.contains(where: isStrong)
    }

    /// 새 기록에 강한 근거가 있으면 잠긴 자동 기록을 물려받지 않는다. 사용자가 고친 기록은 물려받는다.
    public static func freshWins(previous: ActualRecord, candidate: ActualRecord) -> Bool {
        !previous.manuallyCorrected && !ActualRecord.userOwned(previous) && has(candidate)
    }
}
