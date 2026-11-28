import Foundation
import StoreKit

/// 앱이 어디로 배포됐는지(ASR1128A04). 시연용 단추처럼 App Store 정식 빌드에서는 숨길 것을 가른다.
/// 대표 결정 2026-11-28(PAS1125A01): 여권 시연 도장은 TestFlight까지만 보인다.
enum AppDistribution {
    enum Channel: Equatable, Sendable {
        case debug
        case testFlight
        case appStore
    }

    /// 디버그 빌드는 바로 `.debug`. 그 밖에는 App Store 거래 정보의 환경으로 가른다(TestFlight는 샌드박스).
    /// 확인하지 못하면 정식 빌드로 보고 시연 기능을 숨긴다.
    static func channel() async -> Channel {
        #if DEBUG
        return .debug
        #else
        guard let result = try? await AppTransaction.shared else { return .appStore }
        let environment: AppStore.Environment
        switch result {
        case .verified(let transaction): environment = transaction.environment
        case .unverified(let transaction, _): environment = transaction.environment
        }
        return environment == .production ? .appStore : .testFlight
        #endif
    }

    static func showsPreReleaseTools(_ channel: Channel) -> Bool { channel != .appStore }
}
