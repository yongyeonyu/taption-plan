import Foundation

/// 영업소 좌표 바로잡기와 민자 고정 요금(TOL1123A07, 대표 지시 2026-11-23 「톨게이트 정보는 하드코딩」).
/// 서버·바닥 목록의 좌표 일부는 이름으로 지오코딩한 값이라 실제 요금소와 수 km 어긋났다.
/// 실제 주행 기록으로 도로 위 자리를 확인한 영업소만 여기서 덮어쓰고, 자리를 확인하지 못한 잘못된 좌표는 판정에서 뺀다.
/// 서버 목록이 바닥 목록보다 우선이므로 이 표는 둘을 합친 뒤 마지막에 적용한다(서버 배포 없이도 바로 맞는다).
public enum TollUnitCorrections: Sendable {
    /// 실제 도로 위 요금소 자리.
    public static let positions: [String: (lat: Double, lng: Double)] = [
        // 청라IC(인천국제공항선): 지오코딩 값(청라 지구 가운데)이 요금소에서 약 4km 떨어져 지나도 못 잡았다.
        "099": (37.571, 126.66833),
        // 인천(경인선 본선): 지오코딩 값이 도로에서 약 110m 떨어져 늘 「확실하지 않음」으로 갔다.
        "011": (37.52402, 126.74859),
    ]

    /// 좌표가 틀린 것을 알지만 실제 자리를 확인하지 못한 영업소. 다른 영업소(청라IC) 자리에 찍혀 있어 잘못 이름 붙였다.
    public static let excluded: Set<String> = ["097"]

    /// 도로공사 요금표에 없는 민자 노선 본선·나들목 요금(1종, 원). 이 금액을 「요금을 앎」으로 쓴다.
    public static let fixedFares: [String: Double] = [
        "099": 2_500,
    ]

    public static func apply(_ units: [TollUnit]) -> [TollUnit] {
        units.compactMap { unit in
            guard !excluded.contains(unit.code) else { return nil }
            guard let fixed = positions[unit.code] else { return unit }
            var corrected = unit
            corrected.lat = fixed.lat
            corrected.lng = fixed.lng
            return corrected
        }
    }

    /// 민자 고정 요금이 있는 본선(한 곳만 지난) 길이면 그 요금. 1종이 아니면 금액을 몰라 nil.
    public static func fixedFare(_ trip: LedgerTollGate.Trip, fareClass: Int) -> LedgerTollGate.Fare? {
        guard fareClass == 1, case let .single(pass) = trip.kind, let normal = fixedFares[pass.code] else { return nil }
        return .known(normal: normal, distanceKm: nil)
    }
}
