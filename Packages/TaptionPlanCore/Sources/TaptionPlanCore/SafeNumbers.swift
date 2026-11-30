import Foundation

extension Int {
    /// `Int(Double)`는 NaN·무한·Int 범위 밖 값에서 앱을 멈춘다. 이 변환은 NaN이면 0, 범위 밖이면 가장 가까운 끝값으로 맞춘다(REL1130A04).
    /// 사용자가 넣은 금액·분처럼 크기를 장담할 수 없는 값을 화면 글자·기록으로 바꿀 때 쓴다.
    @inlinable
    public init(saturating value: Double) {
        if value.isNaN {
            self = 0
        } else if value >= Double(Int.max) {
            // Double(Int.max)는 2^63으로 올림되어 Int 범위 밖이다. 그 값 이상은 모두 끝값.
            self = .max
        } else if value < Double(Int.min) {
            self = .min
        } else {
            self = Int(value)
        }
    }
}
