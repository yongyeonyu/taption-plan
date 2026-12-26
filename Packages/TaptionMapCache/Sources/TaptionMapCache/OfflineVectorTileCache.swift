import Foundation
import Network
import Synchronization

/// iOS가 알려 준 연결 상태. 셀룰러·개인용 핫스폿(isExpensive)과 저데이터 모드(isConstrained)에서는 저장하지 않는다.
public struct OfflineVectorNetworkPath: Equatable, Sendable {
    public var isOnline: Bool
    public var isExpensive: Bool
    public var isConstrained: Bool

    public init(isOnline: Bool, isExpensive: Bool, isConstrained: Bool) {
        self.isOnline = isOnline
        self.isExpensive = isExpensive
        self.isConstrained = isConstrained
    }

    /// Wi-Fi(또는 유선)처럼 비싸지 않고 제한되지 않은 연결일 때만 저장한다.
    public var allowsCaching: Bool { isOnline && !isExpensive && !isConstrained }

    public static let wifi = Self(isOnline: true, isExpensive: false, isConstrained: false)
    /// 첫 갱신 전: 지도는 받되 저장은 하지 않는다.
    public static let unknown = Self(isOnline: true, isExpensive: true, isConstrained: false)
}

public protocol OfflineVectorNetworkPathProviding: Sendable {
    var current: OfflineVectorNetworkPath { get }
}

public final class OfflineVectorNetworkStatus: OfflineVectorNetworkPathProviding {
    public static let shared = OfflineVectorNetworkStatus()
    public static let connectivityChanged = Notification.Name("OfflineVectorNetworkStatus.connectivityChanged")

    private let path = Mutex(OfflineVectorNetworkPath.unknown)
    private let monitor = NWPathMonitor()

    public var current: OfflineVectorNetworkPath { path.withLock { $0 } }

    public func start() {
        monitor.pathUpdateHandler = { [weak self] update in
            let next = OfflineVectorNetworkPath(
                isOnline: update.status == .satisfied,
                isExpensive: update.isExpensive,
                isConstrained: update.isConstrained
            )
            guard let self else { return }
            let changed = self.path.withLock { current in
                let changed = current.isOnline != next.isOnline
                current = next
                return changed
            }
            if changed {
                NotificationCenter.default.post(name: Self.connectivityChanged, object: nil)
            }
        }
        monitor.start(queue: DispatchQueue(label: "OfflineVectorNetworkStatus"))
    }
}

public protocol OfflineVectorFetching: Sendable {
    func fetch(_ request: URLRequest) async throws -> (Data, URLResponse)
}

/// MapLibre가 요청한 OpenFreeMap 자원을 저장본 우선으로 돌려주고, 없으면 받아 돌려주며 Wi-Fi일 때만 저장한다.
public final class OfflineVectorTileCache: Sendable {
    public struct Loaded: Sendable {
        public let response: HTTPURLResponse
        public let data: Data
        public let fromStore: Bool

        public init(response: HTTPURLResponse, data: Data, fromStore: Bool) {
            self.response = response
            self.data = data
            self.fromStore = fromStore
        }
    }

    /// 이 표시가 붙은 요청은 다시 가로채지 않는다.
    public static let handledKey = "BOKKIPlanOfflineVectorHandled"
    /// 저장 뒤 정리는 이만큼 쓰거나 이 간격이 지났을 때만 돌린다.
    public static let writesPerMaintenance = 200
    public static let maintenanceInterval: TimeInterval = 600

    private struct Maintenance: Sendable {
        var isRunning = false
        var writesSinceRun = 0
        var lastRun = Date.distantPast
        /// 메모리 경고 뒤 이 시각까지는 저장 뒤 정리를 미룬다(색인을 다시 만들지 않는다).
        var deferredUntil = Date.distantPast
    }

    public let store: OfflineVectorTileStore
    public let network: any OfflineVectorNetworkPathProviding
    public let fetcher: any OfflineVectorFetching
    public let limits: OfflineVectorLimits
    private let now: @Sendable () -> Date
    private let maintenance = Mutex(Maintenance())

    public init(
        store: OfflineVectorTileStore,
        network: any OfflineVectorNetworkPathProviding,
        fetcher: any OfflineVectorFetching,
        limits: OfflineVectorLimits = .standard,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.store = store
        self.network = network
        self.fetcher = fetcher
        self.limits = limits
        self.now = now
    }

    /// OpenFreeMap GET 요청만 맡는다. 다른 주소와 이미 맡은 요청은 그대로 지나간다.
    public static func handles(_ request: URLRequest) -> Bool {
        guard let url = request.url, request.httpMethod ?? "GET" == "GET",
              OfflineVectorKey(url: url) != nil else { return false }
        return URLProtocol.property(forKey: handledKey, in: request) == nil
    }

    public static func marked(_ request: URLRequest) -> URLRequest {
        let mutable = (request as NSURLRequest).mutableCopy() as! NSMutableURLRequest
        URLProtocol.setProperty(true, forKey: handledKey, in: mutable)
        return mutable as URLRequest
    }

    public func load(_ request: URLRequest) async throws -> Loaded {
        guard let url = request.url, let key = OfflineVectorKey(url: url) else { throw URLError(.unsupportedURL) }
        try Task.checkCancellation()
        let current = network.current
        if store.shouldServe(url, isOnline: current.isOnline, canRefresh: current.allowsCaching), let stored = stored(key, url: url) {
            return stored
        }
        do {
            var outgoing = Self.marked(request)
            if network.current.allowsCaching {
                // 저장할 200 본문을 받도록 MapLibre 자체 캐시의 조건부 요청 머리를 뺀다.
                outgoing.setValue(nil, forHTTPHeaderField: "If-None-Match")
                outgoing.setValue(nil, forHTTPHeaderField: "If-Modified-Since")
            }
            let (data, response) = try await fetcher.fetch(outgoing)
            try Task.checkCancellation()
            guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
            // 받는 사이 연결이 바뀌었을 수 있어 저장 직전에 다시 본다.
            if http.statusCode == 200, !data.isEmpty, key.isStorable(limits: limits), network.current.allowsCaching,
               (try? store.write(data, for: key)) != nil {
                noteWrite()
            }
            return Loaded(response: Self.passthrough(http, url: url, bytes: data.count), data: data, fromStore: false)
        } catch {
            // 연결은 있다고 나오지만 실제로 못 받으면 저장본(판 정보·글꼴 포함)으로 대신한다.
            if Task.isCancelled || error is CancellationError || (error as? URLError)?.code == .cancelled { throw error }
            if let stored = stored(key, url: url) { return stored }
            throw error
        }
    }

    /// 상한·기간 정리. 메인 스레드 밖에서 돌리고, 이미 돌고 있으면 건너뛴다.
    public func scheduleMaintenance(after delay: TimeInterval = 0) {
        let shouldStart = maintenance.withLock { state -> Bool in
            guard !state.isRunning else { return false }
            state.isRunning = true
            return true
        }
        guard shouldStart else { return }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + delay) { [self] in
            runMaintenance()
        }
    }

    /// 지금 바로 정리한다(시험·백그라운드 큐용). 지운 개수를 돌려준다.
    @discardableResult
    public func runMaintenance() -> Int {
        let removed = store.evict(limits: limits)
        let date = now()
        let pressured = maintenance.withLock { state -> Bool in
            state.isRunning = false
            state.writesSinceRun = 0
            state.lastRun = date
            return date < state.deferredUntil
        }
        // 메모리 경고 직후라면 정리하며 만든 색인을 다시 버린다.
        if pressured { store.purgeMemory() }
        return removed
    }

    public func handleMemoryPressure() {
        let date = now()
        maintenance.withLock { $0.deferredUntil = date.addingTimeInterval(Self.maintenanceInterval) }
        store.purgeMemory()
    }

    private func noteWrite() {
        let date = now()
        let due = maintenance.withLock { state -> Bool in
            state.writesSinceRun += 1
            guard !state.isRunning, date >= state.deferredUntil else { return false }
            return state.writesSinceRun >= Self.writesPerMaintenance
                || date.timeIntervalSince(state.lastRun) >= Self.maintenanceInterval
        }
        if due { scheduleMaintenance() }
    }

    private func stored(_ key: OfflineVectorKey, url: URL) -> Loaded? {
        guard let data = store.data(for: key),
              let response = HTTPURLResponse(
                url: url,
                statusCode: 200,
                httpVersion: "HTTP/1.1",
                headerFields: ["Content-Type": key.contentType, "Content-Length": "\(data.count)"]
              )
        else { return nil }
        return Loaded(response: response, data: data, fromStore: true)
    }

    /// URLSession이 이미 압축을 풀었으므로 압축·길이 머리는 실제 본문에 맞춘다.
    private static func passthrough(_ response: HTTPURLResponse, url: URL, bytes: Int) -> HTTPURLResponse {
        var headers: [String: String] = [:]
        for (name, value) in response.allHeaderFields {
            guard let name = name as? String, let value = value as? String else { continue }
            let lower = name.lowercased()
            guard lower != "content-encoding", lower != "content-length" else { continue }
            headers[name] = value
        }
        headers["Content-Length"] = "\(bytes)"
        return HTTPURLResponse(url: url, statusCode: response.statusCode, httpVersion: "HTTP/1.1", headerFields: headers)
            ?? response
    }
}

