import Foundation
import XCTest
@testable import TaptionPlanCore

/// TDB1213A06: 시험용 저장소는 앱 설정 저장소로 보지 않는다.
final class AppSettingsStoreTests: XCTestCase {
    func testOnlyTheStandardStoreIsTheAppSettings() throws {
        XCTAssertTrue(UserDefaults.standard.isAppSettings)
        let name = "AppSettingsStoreTests-\(UUID().uuidString)"
        let suite = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { suite.removePersistentDomain(forName: name) }
        XCTAssertFalse(suite.isAppSettings)
    }
}
