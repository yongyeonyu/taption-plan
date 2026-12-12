import Foundation
import XCTest
@testable import TaptionAssistantKit

/// 쿼리 값의 '+'가 서버에서 공백으로 읽히지 않게 감싸는지 본다(DBG1212A01).
final class TripRelayURLTests: XCTestCase {
    func testPlusInQueryValueIsPercentEncoded() throws {
        let url = try XCTUnwrap(TripRelay.url("/v1/test", query: [URLQueryItem(name: "tz", value: "Etc/GMT+9")], host: "relay.example.test"))
        XCTAssertTrue(url.absoluteString.hasSuffix("tz=Etc/GMT%2B9"), url.absoluteString)
        let parts = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))
        XCTAssertEqual(parts.queryItems?.first?.value, "Etc/GMT+9")
    }

    func testURLWithoutQueryIsUnchanged() throws {
        let url = try XCTUnwrap(TripRelay.url("/v1/test", host: "relay.example.test"))
        XCTAssertEqual(url.absoluteString, "https://relay.example.test/v1/test")
    }
}
