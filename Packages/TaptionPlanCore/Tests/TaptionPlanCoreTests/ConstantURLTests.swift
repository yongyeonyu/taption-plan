import XCTest
@testable import TaptionPlanCore

final class ConstantURLTests: XCTestCase {
    func testConstantURLKeepsTheWrittenAddress() {
        XCTAssertEqual(URL(constant: "https://oauth2.googleapis.com/token").absoluteString, "https://oauth2.googleapis.com/token")
        XCTAssertEqual(URL(constant: "https://www.openstreetmap.org/copyright").host, "www.openstreetmap.org")
    }
}
