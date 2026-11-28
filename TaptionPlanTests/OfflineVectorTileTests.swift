import Synchronization
import XCTest
@testable import TaptionPlan

/// 사진 조회가 Swift 비동기 스레드를 막아 벡터 지도·재생이 멈추던 문제(PHO1123A01).
final class PhotoLibraryQueueTests: XCTestCase {
    /// 사진 조회는 한 번에 하나씩만 돈다. 사진 서비스가 느려도 막히는 스레드는 하나뿐이다.
    func testRunsOneAtATime() async {
        // `Mutex`는 복사할 수 없어 `sending` 클로저가 직접 잡으면 CI의 Swift가 거절한다. Sendable 상자에 담아 넘긴다(REV1124A01).
        let counter = PeakCounter()
        await withTaskGroup(of: Void.self) { group in
            for _ in 0..<8 {
                group.addTask {
                    await PhotoLibraryQueue.run {
                        counter.state.withLock { $0.running += 1; $0.peak = max($0.peak, $0.running) }
                        Thread.sleep(forTimeInterval: 0.02)
                        counter.state.withLock { $0.running -= 1 }
                    }
                }
            }
        }
        XCTAssertEqual(counter.state.withLock { $0.peak }, 1)
    }

    /// 조회가 오래 막혀 있어도 다른 비동기 작업(벡터 지도 타일 읽기 등)은 계속 돈다.
    func testBlockedLookupsDoNotStarveOtherTasks() async {
        let gate = DispatchSemaphore(value: 0)
        let waiters = (0..<12).map { _ in
            Task.detached { await PhotoLibraryQueue.run { _ = gate.wait(timeout: .now() + 5) } }
        }
        try? await Task.sleep(for: .milliseconds(50))
        let started = Date()
        let others = await withTaskGroup(of: Int.self) { group in
            for index in 0..<16 { group.addTask { index } }
            return await group.reduce(0, +)
        }
        XCTAssertEqual(others, 120)
        XCTAssertLessThan(Date().timeIntervalSince(started), 1)
        for _ in waiters { gate.signal() }
        for waiter in waiters { await waiter.value }
    }

    func testDetachingBackgroundPauseIsSafeToRepeat() {
        OfflineVectorMap.detachBackgroundFileSourcePause()
        OfflineVectorMap.detachBackgroundFileSourcePause()
    }
}

private final class PeakCounter: Sendable {
    let state = Mutex((running: 0, peak: 0))
}

/// MapLibre 세션에 끼우는 앱 쪽 부분(PKG1128A08: 저장소·캐시 시험은 `TaptionMapCache` 패키지로 옮김).
final class OfflineVectorMapInstallTests: XCTestCase {
    /// 받기 세션에는 가로채기 프로토콜을 끼우지 않아 재귀하지 않는다.
    func testHTTPFetcherSessionSkipsInterception() {
        let classes = OfflineVectorHTTPFetcher.makeConfiguration().protocolClasses ?? []
        XCTAssertFalse(classes.contains { ObjectIdentifier($0) == ObjectIdentifier(OfflineVectorTileURLProtocol.self) })
        XCTAssertTrue(OfflineVectorHTTPFetcher.userAgent.hasPrefix("BOKKIPlan/"))
        XCTAssertTrue(OfflineVectorHTTPFetcher.userAgent.hasSuffix(" (iOS)"))
    }
}
