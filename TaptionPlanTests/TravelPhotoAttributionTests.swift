import XCTest
@testable import TaptionPlan

/// WPA1124A02: 다른 사이트에서 받은 장소 사진의 출처 문구(작가가 있으면 「Photo by 작가 on 사이트」, 없으면 「출처: 사이트」).
final class TravelPhotoAttributionTests: XCTestCase {
    func testSplitsPhotographerFromProviderEitherOrder() {
        XCTAssertEqual(TravelPhotoAttribution.parts("Jane Doe · Unsplash").site, "Unsplash")
        XCTAssertEqual(TravelPhotoAttribution.parts("Jane Doe · Unsplash").photographer, "Jane Doe")
        XCTAssertEqual(TravelPhotoAttribution.parts("Mapillary · walker42").site, "Mapillary")
        XCTAssertEqual(TravelPhotoAttribution.parts("Mapillary · walker42").photographer, "walker42")
        XCTAssertEqual(TravelPhotoAttribution.parts("Sam Lee · Google").photographer, "Sam Lee")
    }

    func testUnknownSiteKeepsWholeCredit() {
        XCTAssertEqual(TravelPhotoAttribution.parts("가짜블로그 · 여행").site, "가짜블로그 · 여행")
        XCTAssertNil(TravelPhotoAttribution.parts("가짜블로그 · 여행").photographer)
        XCTAssertNil(TravelPhotoAttribution.parts("Pexels").photographer)
        XCTAssertEqual(TravelPhotoAttribution.parts(" Pexels ").site, "Pexels")
    }

    func testWebTextWithPhotographer() {
        XCTAssertEqual(TravelPhotoAttribution.text(credit: "Jane Doe · Unsplash", source: .web, language: .english), "Photo by Jane Doe on Unsplash")
        XCTAssertEqual(TravelPhotoAttribution.text(credit: "Kim · Pexels", source: .web, language: .korean), "사진: Kim · Pexels")
    }

    func testWebTextWithoutPhotographer() {
        XCTAssertEqual(TravelPhotoAttribution.text(credit: "가짜블로그", source: .web, language: .korean), "출처: 가짜블로그")
        XCTAssertEqual(TravelPhotoAttribution.text(credit: "Unsplash", source: .web, language: .english), "Source: Unsplash")
        XCTAssertEqual(TravelPhotoAttribution.text(credit: "한국관광공사", source: .web, language: .english), "Source: 한국관광공사")
    }

    func testWikimediaKeepsLicenseLineAndDrawingsHaveNone() {
        let wiki = "Some One · CC BY-SA 4.0 · Wikimedia Commons"
        XCTAssertEqual(TravelPhotoAttribution.text(credit: wiki, source: .wiki, language: .english), wiki)
        XCTAssertEqual(TravelPhotoAttribution.text(credit: wiki, source: .commons, language: .korean), wiki)
        XCTAssertNil(TravelPhotoAttribution.text(credit: "", source: .web, language: .korean))
        XCTAssertNil(TravelPhotoAttribution.text(credit: "  ", source: .wiki, language: .korean))
        XCTAssertNil(TravelPhotoAttribution.text(credit: "x", source: .map, language: .korean))
        XCTAssertNil(TravelPhotoAttribution.text(credit: "x", source: .street, language: .korean))
    }
}

/// SEC1130A02: 바깥 사진은 한도까지만 모으고, 넘으면 버린다.
final class TravelPhotoByteLimitTests: XCTestCase {
    private func stream(_ count: Int) -> AsyncStream<UInt8> {
        AsyncStream { continuation in
            for _ in 0..<count { continuation.yield(0xFF) }
            continuation.finish()
        }
    }

    func testCollectKeepsBytesUpToTheLimit() async {
        let data = await TravelPlacePhotoStore.collect(stream(10), limit: 10)
        XCTAssertEqual(data?.count, 10)
    }

    func testCollectStopsAboveTheLimit() async {
        let data = await TravelPlacePhotoStore.collect(stream(11), limit: 10)
        XCTAssertNil(data)
    }
}
