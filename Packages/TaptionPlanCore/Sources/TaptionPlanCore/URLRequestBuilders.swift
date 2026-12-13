import Foundation

public extension URLRequest {
    /// `Authorization: Bearer` 하나만 붙인 요청(TDB1213A09). 시간 제한을 주지 않으면 시스템 기본값(60초)이다.
    static func bearer(_ url: URL, token: String, timeout: TimeInterval = 60) -> URLRequest {
        var request = URLRequest(url: url, timeoutInterval: timeout)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        return request
    }
}
