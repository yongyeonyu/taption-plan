import Foundation

/// 지도 카메라 거리(m)와 배율(0~100) 사이의 계산. 거리는 `CLLocationDistance`와 같은 `Double`이다.
/// 지도 좌표가 필요한 `centerPreservingAnchor`는 MapKit을 쓰므로 앱(`MapHomeInteractionPolicy.swift`)에 남았다(PKG1212A03).
public enum MapHomeCameraZoomMath {
    public static let minimumDistance: Double = 80
    public static let maximumDistance: Double = 30_000_000
    public static let zoomInFactor = 0.68
    public static let zoomOutFactor = 1.48

    public static func clampedDistance(_ distance: Double) -> Double {
        min(max(distance, minimumDistance), maximumDistance)
    }

    public static func distance(
        from currentDistance: Double,
        direction: Int
    ) -> Double {
        clampedDistance(
            currentDistance * (direction > 0 ? zoomInFactor : zoomOutFactor)
        )
    }

    public static func isAtLimit(
        distance: Double?,
        direction: Int
    ) -> Bool {
        guard let distance else { return false }
        return direction > 0
            ? distance <= minimumDistance
            : distance >= maximumDistance
    }

    /// 지도 배율(0~100)에 해당하는 카메라 거리. `scale(distance:)`의 역함수다.
    public static func distance(forScale scale: Double) -> Double {
        let ratio = min(max(scale, 0), 100) / 100
        return exp(log(maximumDistance) - ratio * (log(maximumDistance) - log(minimumDistance)))
    }

    /// 지도 배율 표시(0~100). 최대 축소(`maximumDistance`)가 0, 최대 확대(`minimumDistance`)가 100이고
    /// 그 사이는 카메라 거리의 로그에 비례한다(확대·축소 버튼의 한 단계가 비슷한 폭으로 보이게).
    public static func scale(distance: Double?) -> Int? {
        guard let distance, distance.isFinite, distance > 0 else { return nil }
        let clamped = min(max(distance, minimumDistance), maximumDistance)
        let ratio = (log(maximumDistance) - log(clamped)) / (log(maximumDistance) - log(minimumDistance))
        return Int((ratio * 100).rounded())
    }
}
