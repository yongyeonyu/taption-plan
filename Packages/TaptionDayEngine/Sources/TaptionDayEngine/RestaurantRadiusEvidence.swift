import Foundation
import TaptionPlanEngine
import TaptionPlanStore
import TaptionWatchSync
import TaptionTransit
import TaptionDiagnostics
import TaptionRules

/// 등록 곳이 아닌 정지 조각이 등록 식당 반경 안(가장 가까운 등록 곳이 식당)이면 근거에 표시한다.
/// 그 조각은 예전 갱신에서 잠긴 자동 「근무」를 물려받지 않는다(대표 결정 2026-11-24 「식당 반경이면 안 물려받음」, RST1124A03).
/// 회사 실내에서 위치가 끊긴 조각은 가장 가까운 곳이 회사라 표시되지 않고, 지금처럼 근무를 지킨다.
public enum RestaurantRadiusEvidence: Sendable {
    public static let label = "등록 식당 반경 안"

    public static func label(
        for stay: PlaceStay,
        placeKinds: [String: FrequentPlaceKind],
        anchors: [String: FrequentPlaceAnchor]
    ) -> String? {
        guard placeKinds[stay.placeKey] == nil, let point = stay.point else { return nil }
        let nearest = anchors
            .filter { placeKinds[$0.key] != nil }
            .min { lhs, rhs in
                let left = distanceMeters(point, lhs.value.point), right = distanceMeters(point, rhs.value.point)
                return left == right ? lhs.key < rhs.key : left < right
            }
        guard let nearest, placeKinds[nearest.key] == .restaurant,
              distanceMeters(point, nearest.value.point) <= nearest.value.radiusMeters else { return nil }
        return label
    }

    /// 잠긴 자동 「근무」보다 새 판정을 따른다. 사용자가 고친 기록은 그대로 이긴다.
    public static func freshWins(previous: ActualRecord, candidate: ActualRecord) -> Bool {
        previous.source == .location && candidate.source == .location
            && !previous.manuallyCorrected && !ActualRecord.userOwned(previous)
            && previous.categoryID == "work" && candidate.evidence.contains(label)
    }
}
