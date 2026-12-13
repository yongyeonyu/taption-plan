import Foundation
import XCTest
@testable import TaptionPlanCore

final class URLRequestBuildersTests: XCTestCase {
    func testBearerSetsOnlyTheTokenAndTimeout() {
        let url = URL(constant: "https://example.invalid/a")
        let request = URLRequest.bearer(url, token: "T", timeout: 7)
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer T")
        XCTAssertEqual(request.timeoutInterval, 7)
        XCTAssertEqual(request.httpMethod, "GET")
        XCTAssertEqual(URLRequest.bearer(url, token: "T").timeoutInterval, URLRequest(url: url).timeoutInterval)
    }
}
