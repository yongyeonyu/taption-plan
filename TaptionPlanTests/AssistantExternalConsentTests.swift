import XCTest
@testable import TaptionPlan

/// 외부 AI 연결 전 동의(ASR1128A03)와 시연 기능 배포 경로(ASR1128A04).
final class AssistantExternalConsentTests: XCTestCase {
    private var defaults: UserDefaults!
    private let suite = "AssistantExternalConsentTests"

    override func setUp() {
        defaults = UserDefaults(suiteName: suite)
        defaults.removePersistentDomain(forName: suite)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suite)
    }

    func testSetupNeedsConsentUntilGivenPerProvider() {
        XCTAssertFalse(AssistantExternalConsent.allowsSetup(.chatGPT, isConnected: false, defaults: defaults))
        AssistantExternalConsent.give(.chatGPT, defaults: defaults)
        XCTAssertTrue(AssistantExternalConsent.allowsSetup(.chatGPT, isConnected: false, defaults: defaults))
        XCTAssertFalse(AssistantExternalConsent.allowsSetup(.gemini, isConnected: false, defaults: defaults), "동의는 AI마다 따로")
    }

    func testAlreadyConnectedProviderIsNotAskedAgain() {
        XCTAssertTrue(AssistantExternalConsent.allowsSetup(.claude, isConnected: true, defaults: defaults))
    }

    /// 걸음·수면을 보낸다는 것과 좌표를 보내지 않는다는 것을 반드시 밝힌다(대표 결정 2026-11-28).
    func testItemsDiscloseHealthAndExcludeCoordinates() {
        let ko = MapHomeLanguage.korean
        let summary = AssistantExternalConsent.items(.chatGPT, level: .summary, language: ko).joined(separator: "\n")
        XCTAssertTrue(summary.contains("걸음 수와 수면"))
        XCTAssertTrue(summary.contains("좌표·경로·주소"))
        XCTAssertTrue(summary.contains("머문 곳 이름은 보내지 않아요"))
        let visits = AssistantExternalConsent.items(.chatGPT, level: .visits, language: ko).joined(separator: "\n")
        XCTAssertTrue(visits.contains("머문 곳 이름과 시각("))
    }

    func testDemoToolsHiddenOnlyOnAppStore() {
        XCTAssertTrue(AppDistribution.showsPreReleaseTools(.debug))
        XCTAssertTrue(AppDistribution.showsPreReleaseTools(.testFlight))
        XCTAssertFalse(AppDistribution.showsPreReleaseTools(.appStore))
    }
}
