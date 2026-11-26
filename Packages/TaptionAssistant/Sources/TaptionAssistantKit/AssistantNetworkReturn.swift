import Foundation
import Network
import os

/// 끊겼던 네트워크가 다시 이어질 때마다 한 번씩 알린다(AIG1126A01 [25]). 미니 채팅이 열려 있는 동안 연결이 없을 때 맡겨 둔 말을 바로 처리하는 데 쓴다.
/// 처음 상태는 알리지 않는다(열 때는 이미 따로 처리한다). 스트림을 끝내면 감시도 멈춘다.
public enum AssistantNetworkReturn {
    /// 이전 상태와 지금 상태로 「다시 이어짐」인지. 처음(`previous == nil`)은 아니다.
    public static func isReturn(previous: Bool?, now: Bool) -> Bool { previous == false && now }

    public static func stream() -> AsyncStream<Void> {
        AsyncStream { continuation in
            let monitor = NWPathMonitor()
            let queue = DispatchQueue(label: "bokki.network-return")
            let previous = OSAllocatedUnfairLock<Bool?>(initialState: nil)
            monitor.pathUpdateHandler = { path in
                let now = path.status == .satisfied
                let back = previous.withLock { last in
                    defer { last = now }
                    return isReturn(previous: last, now: now)
                }
                if back { continuation.yield(()) }
            }
            continuation.onTermination = { _ in monitor.cancel() }
            monitor.start(queue: queue)
        }
    }
}
