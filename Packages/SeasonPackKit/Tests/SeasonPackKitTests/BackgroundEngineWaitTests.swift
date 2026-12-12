import Foundation
import Synchronization
import Testing
@testable import SeasonPackKit

/// 백그라운드 엔진의 기다림 장부: 등록 전에 끝난 결과도 잃지 않는다. (DBG1212A02)
struct BackgroundEngineWaitTests {
    typealias State = SeasonPackBackgroundEngine.State

    @Test func outcomeBeforeRegistrationIsDeliveredOnRegister() async {
        let state = Mutex(State())
        // 기다리는 쪽이 없을 때 끝남 → 남겨 둔다.
        #expect(state.withLock { $0.settle(7, .finished) } == nil)
        let outcome = await withCheckedContinuation { (continuation: CheckedContinuation<SeasonPackEngineOutcome, Never>) in
            let waiter = SeasonPackBackgroundEngine.Pending(continuation: continuation, progress: { _, _ in })
            if let early = state.withLock({ $0.register(7, waiter) }) {
                continuation.resume(returning: early)
            } else {
                Issue.record("남겨 둔 결과가 있는데 등록됨")
                continuation.resume(returning: .failed("test"))
            }
        }
        #expect(outcome == .finished)
        #expect(state.withLock { $0.unclaimed.isEmpty && $0.pending.isEmpty })
    }

    @Test func firstUnclaimedOutcomeWins() {
        var state = State()
        // 미리 취소(이어받기 데이터)가 먼저, 뒤이은 완료 알림은 덮어쓰지 않는다.
        _ = state.settle(3, .interrupted(resumeData: Data([1, 2])))
        _ = state.settle(3, .interrupted(resumeData: nil))
        #expect(state.unclaimed[3] == .interrupted(resumeData: Data([1, 2])))
    }

    @Test func registeredWaiterIsResumedOnce() async {
        let state = Mutex(State())
        let outcome = await withCheckedContinuation { (continuation: CheckedContinuation<SeasonPackEngineOutcome, Never>) in
            let waiter = SeasonPackBackgroundEngine.Pending(continuation: continuation, progress: { _, _ in })
            #expect(state.withLock { $0.register(5, waiter) } == nil)
            // 첫 결과는 기다리는 쪽에, 두 번째는 장부에만 남는다(두 번 재개 없음).
            state.withLock { $0.settle(5, .finished) }?.continuation.resume(returning: .finished)
            #expect(state.withLock { $0.settle(5, .failed("late")) } == nil)
        }
        #expect(outcome == .finished)
    }
}
