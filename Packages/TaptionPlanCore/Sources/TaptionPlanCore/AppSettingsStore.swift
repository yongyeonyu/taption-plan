import Foundation

public extension UserDefaults {
    /// 앱의 실제 설정 저장소인지(시험이 넣은 따로 만든 저장소가 아닌지). 실제일 때만 서버로 올리거나 알림을 띄우는 곳이 쓴다(TDB1213A06).
    var isAppSettings: Bool { self === UserDefaults.standard }
}
