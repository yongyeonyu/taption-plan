import Foundation

/// 중계 서버 한 번 부르기의 결과(RFT1124A01). 어느 상태를 성공으로 볼지는 부르는 쪽이 정한다.
public enum RelayResult: Equatable, Sendable {
    /// 2xx.
    case success(status: Int, data: Data)
    case notFound(data: Data)
    /// 401·403.
    case unauthorized(status: Int, data: Data)
    /// 다시 보낸 뒤에도 429. 기다릴 초는 `Retry-After`(없으면 몸통 `retryAfter`, 그것도 없으면 15초).
    case rateLimited(retryAfter: Double, data: Data)
    /// 그 밖의 상태(1xx·3xx·4xx·5xx).
    case serverError(status: Int, data: Data)
    /// 요청을 만들지 못했거나(주소·키 없음) 응답이 없다.
    case offline

    public init(status: Int, retryAfterHeader: String?, data: Data) {
        switch status {
        case 200..<300: self = .success(status: status, data: data)
        case 404: self = .notFound(data: data)
        case 401, 403: self = .unauthorized(status: status, data: data)
        case 429: self = .rateLimited(retryAfter: TripRelay.retryDelay(header: retryAfterHeader, body: data), data: data)
        default: self = .serverError(status: status, data: data)
        }
    }

    public var status: Int? {
        switch self {
        case .success(let status, _), .unauthorized(let status, _), .serverError(let status, _): status
        case .notFound: 404
        case .rateLimited: 429
        case .offline: nil
        }
    }

    public var data: Data? {
        switch self {
        case .success(_, let data), .notFound(let data), .unauthorized(_, let data), .rateLimited(_, let data), .serverError(_, let data): data
        case .offline: nil
        }
    }

    /// 예전 `TripRelay.send`와 같은 꼴. 응답이 없으면 nil.
    public var reply: (status: Int, data: Data)? {
        guard let status, let data else { return nil }
        return (status, data)
    }

    public var isSuccess: Bool {
        if case .success = self { return true }
        return false
    }
}

/// 중계 서버의 한 경로 부르기(RFT1124A01): 주소·`Authorization`·`x-bokki-client`·JSON 몸통·시간 제한을 붙인 요청을 만들고,
/// `TripRelay.sendResponse`로 보낸 뒤(429 다시 보내기·`singleAttempt` 그대로) 상태별 결과로 돌려준다.
public struct RelayCall: Sendable {
    public var path: String
    public var method: String
    public var query: [URLQueryItem] = []
    public var body: Data?
    public var timeout: TimeInterval = 10

    public init(_ path: String, method: String, query: [URLQueryItem] = [], body: Data? = nil, timeout: TimeInterval = 10) {
        self.path = path
        self.method = method
        self.query = query
        self.body = body
        self.timeout = timeout
    }

    /// `token`이 nil이면 여행 계획 연동 키(`TripRelay.key`)를 쓴다. 공유 수준·잠금 헤더는 만들 때마다 `env.client()`로 읽는다.
    public func request(token: String?, env: AssistantEnvironment) -> URLRequest? {
        TripRelay.relayRequest(path, method: method, query: query, body: body, token: token, host: env.host, client: env.client(), timeout: timeout)
    }

    /// 부르는 쪽의 actor에서 요청을 만든다(환경은 Sendable이 아니다). 보내기만 밖에서 한다.
    nonisolated(nonsending) public func send(token: String?, env: AssistantEnvironment) async -> RelayResult {
        let request = request(token: token, env: env)
        return await Self.send(request, session: env.session)
    }

    public static func send(_ request: URLRequest?, session: URLSession) async -> RelayResult {
        guard let (http, data) = await TripRelay.sendResponse(request, session: session) else { return .offline }
        return RelayResult(status: http.statusCode, retryAfterHeader: http.value(forHTTPHeaderField: "Retry-After"), data: data)
    }

    /// 등록을 마친(필요하면 지금 등록한) 주 키. 등록하지 못하면 nil.
    @MainActor
    public static func preparedMaster(_ env: AssistantEnvironment) async -> String? {
        guard await AssistantRegistration.prepare(env) else { return nil }
        return env.secrets.read(.master)
    }
}
