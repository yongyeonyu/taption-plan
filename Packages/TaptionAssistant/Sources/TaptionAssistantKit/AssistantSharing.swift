import Foundation
import TaptionAssistantProtocol

/// 요청 헤더에 싣는 이 기기의 상태. 패키지는 앱 설정·잠금을 모르므로 앱이 넣어 준다(PKG1114A19).
public struct AssistantClientState: Equatable, Sendable {
    public var level: AssistantShareLevel
    public var debug: Bool
    public var locked: Bool

    public init(level: AssistantShareLevel, debug: Bool, locked: Bool) {
        self.level = level
        self.debug = debug
        self.locked = locked
    }
}

/// 중계 서버의 다른 경로(하루 기록·명령)를 부르는 요청(AIR1110A01·TRP1110A07). 공유 수준·잠금 여부는 앱이 넣어 준다.
extension TripRelay {
    public static let clientHeaderName = "x-bokki-client"

    /// `<기기 종류 식별자>;<빌드>;<공유 수준>[;debug][;locked]`. 서버가 AI 응답의 `sync`에 실어 어느 기기의 기록인지 알린다(AIC1112A01).
    /// `locked`는 사생활 잠금 중이라 하루 기록 올리기를 쉬고 있다는 표시다(AIL1112A01).
    /// 기기 이름·사용자 정보는 넣지 않는다. 모양이 맞지 않으면 보내지 않는다.
    public static func clientHeader(
        model: String = hardwareModel, build: String? = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String,
        level: AssistantShareLevel, debug: Bool, locked: Bool
    ) -> String? {
        let device = String(model.unicodeScalars.filter { $0.isASCII && (CharacterSet.alphanumerics.contains($0) || $0 == ",") }.prefix(24))
        guard let build, let first = device.unicodeScalars.first, CharacterSet.letters.contains(first),
              !build.isEmpty, build.count <= 8, build.allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
        return ([device, build, level.rawValue] + (debug ? ["debug"] : []) + (locked ? ["locked"] : [])).joined(separator: ";")
    }

    /// `iPhone12,3` 같은 기기 종류 식별자(사용자가 붙인 기기 이름이 아니다).
    public static let hardwareModel: String = {
        var info = utsname()
        uname(&info)
        return withUnsafeBytes(of: &info.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    }()

    /// 중계 서버로 가는 요청의 공통 뼈대(TDB1212A04): 주소·시간 제한·`Authorization: Bearer`.
    /// 등록 키(`relayRequest`)와 검색 전용 키(검색·카카오·정류장 확인)가 같은 모양으로 만든다.
    public static func bearerRequest(_ url: URL, token: String, timeout: TimeInterval) -> URLRequest {
        var request = URLRequest(url: url, timeoutInterval: timeout)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        return request
    }

    /// `token`을 주면 그 키로 부른다(키를 바꾸기 전 예전 키로 지울 때, SEC1110A01).
    /// `host`는 시험에서만 바꾼다(SEC1110A02). `client`는 헤더에 싣는 공유 수준·잠금 여부로, 앱이 넣어 준다.
    public static func relayRequest(
        _ path: String, method: String, query: [URLQueryItem] = [], body: Data? = nil, token: String? = nil, host: String? = TripRelay.host,
        client: AssistantClientState, timeout: TimeInterval = 10
    ) -> URLRequest? {
        guard let url = url(path, query: query, host: host), let key = token ?? key else { return nil }
        var request = bearerRequest(url, token: key, timeout: timeout)
        request.httpMethod = method
        request.setValue(clientHeader(level: client.level, debug: client.debug, locked: client.locked), forHTTPHeaderField: clientHeaderName)
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = body
        }
        return request
    }
}
