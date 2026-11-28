import Foundation
@preconcurrency import MapLibre
@_exported import TaptionMapCache
import Synchronization
import UIKit

/// 앱이 쓰는 하나뿐인 캐시. 받기는 MapLibre 가로채기를 뺀 세션으로 한다(PKG1128A08: 캐시 본체는 `TaptionMapCache`).
extension OfflineVectorTileCache {
    static let shared = OfflineVectorTileCache(
        store: .shared,
        network: OfflineVectorNetworkStatus.shared,
        fetcher: OfflineVectorHTTPFetcher()
    )
}

/// 가로채기 프로토콜을 끼우지 않은 별도 세션으로 받는다(재귀 방지). 앱을 밝히는 User-Agent만 붙이고 개인 정보는 넣지 않는다.
struct OfflineVectorHTTPFetcher: OfflineVectorFetching {
    static var userAgent: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1"
        return "BOKKIPlan/\(version) (iOS)"
    }

    static func makeConfiguration() -> URLSessionConfiguration {
        // ephemeral: MapLibre가 자체 캐시를 두므로 URLCache에 한 번 더 쌓지 않는다.
        let configuration = URLSessionConfiguration.ephemeral
        let ours = ObjectIdentifier(OfflineVectorTileURLProtocol.self)
        configuration.protocolClasses = (configuration.protocolClasses ?? []).filter { ObjectIdentifier($0) != ours }
        return configuration
    }

    private let session = URLSession(configuration: makeConfiguration())

    func fetch(_ request: URLRequest) async throws -> (Data, URLResponse) {
        var request = request
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        return try await session.data(for: request)
    }
}

/// MapLibre 세션의 OpenFreeMap 요청을 모두 맡아 `OfflineVectorTileCache`로 처리한다.
/// 클라이언트 알림은 Apple 예제처럼 불러 준 스레드의 런루프에서 보낸다.
final class OfflineVectorTileURLProtocol: URLProtocol {
    private var loadTask: Task<Void, Never>?
    private var clientRunLoop: CFRunLoop?
    private var clientMode: CFRunLoopMode = .defaultMode
    private let stopped = Mutex(false)

    override class func canInit(with request: URLRequest) -> Bool {
        OfflineVectorTileCache.handles(request)
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        clientRunLoop = CFRunLoopGetCurrent()
        clientMode = CFRunLoopMode((RunLoop.current.currentMode ?? .default).rawValue as CFString)
        let request = request
        // URLProtocol은 iOS에서 Sendable이 아니라, 결과는 한 번만 전하는 상자로 넘긴다.
        let reply = OneShotReply<Result<OfflineVectorTileCache.Loaded, any Error>> { [self] in deliver($0) }
        loadTask = Task(priority: .userInitiated) {
            do {
                reply.finish(.success(try await OfflineVectorTileCache.shared.load(request)))
            } catch {
                reply.finish(.failure(error))
            }
        }
    }

    private func deliver(_ result: Result<OfflineVectorTileCache.Loaded, any Error>) {
        guard let runLoop = clientRunLoop else { return }
        CFRunLoopPerformBlock(runLoop, clientMode.rawValue) { [self] in finish(result) }
        CFRunLoopWakeUp(runLoop)
    }

    override func stopLoading() {
        stopped.withLock { $0 = true }
        loadTask?.cancel()
    }

    private func finish(_ result: Result<OfflineVectorTileCache.Loaded, any Error>) {
        guard !stopped.withLock({ $0 }), let client else { return }
        switch result {
        case .success(let loaded):
            client.urlProtocol(self, didReceive: loaded.response, cacheStoragePolicy: .notAllowed)
            client.urlProtocol(self, didLoad: loaded.data)
            client.urlProtocolDidFinishLoading(self)
        case .failure(let error):
            client.urlProtocol(self, didFailWithError: error)
        }
    }
}

enum OfflineVectorMap {
    /// 지도 화면이 만들어지기 전에 한 번 부른다. MapLibre 세션에만 끼우고 Apple 지도(MapKit)는 건드리지 않는다.
    @MainActor
    static func install() {
        OfflineVectorNetworkStatus.shared.start()
        detachBackgroundFileSourcePause()
        let manager = MLNNetworkConfiguration.sharedManager
        let configuration: URLSessionConfiguration = manager.sessionConfiguration
        let existing = configuration.protocolClasses ?? []
        let ours = ObjectIdentifier(OfflineVectorTileURLProtocol.self)
        guard !existing.contains(where: { ObjectIdentifier($0) == ours }) else { return }
        configuration.protocolClasses = [OfflineVectorTileURLProtocol.self] + existing
        manager.sessionConfiguration = configuration

        let cache = OfflineVectorTileCache.shared
        // 시작 직후 화면을 방해하지 않도록 조금 뒤에 정리한다.
        cache.scheduleMaintenance(after: 10)
        let center = NotificationCenter.default
        center.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: nil) { _ in
            cache.scheduleMaintenance()
        }
        center.addObserver(forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: nil) { _ in
            cache.handleMemoryPressure()
        }
    }

    /// MapLibre는 앱이 백그라운드로 갈 때 메인 스레드에서 지도 파일 스레드가 멈출 때까지 기다린다(`pauseFileSource:`).
    /// 그 스레드가 다른 대기열에 막혀 있으면 메인이 영영 풀리지 않아 시스템이 앱을 강제 종료했다
    /// (2026-11-23 23:03, 빌드 374, 0x8BADF00D, PHO1123A01). 백그라운드에서는 지도를 그리지 않고 시스템이 앱을 멈추므로
    /// 이 기다림은 빼도 된다. 앞으로 돌아올 때 부르는 `unpauseFileSource:`는 멈춘 적이 없으면 아무 일도 하지 않는다.
    static func detachBackgroundFileSourcePause(center: NotificationCenter = .default) {
        center.removeObserver(
            MLNOfflineStorage.shared,
            name: UIApplication.didEnterBackgroundNotification,
            object: nil
        )
    }
}
