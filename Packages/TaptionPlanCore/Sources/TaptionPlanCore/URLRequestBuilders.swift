import Foundation

public extension URLRequest {
    static func timed(_ url: URL, timeout: TimeInterval) -> URLRequest {
        URLRequest(url: url, timeoutInterval: timeout)
    }

    /// `Authorization: Bearer` 하나만 붙인 요청(TDB1213A09). 시간 제한을 주지 않으면 시스템 기본값(60초)이다.
    static func bearer(_ url: URL, token: String, timeout: TimeInterval = 60) -> URLRequest {
        var request = timed(url, timeout: timeout)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        return request
    }
}
