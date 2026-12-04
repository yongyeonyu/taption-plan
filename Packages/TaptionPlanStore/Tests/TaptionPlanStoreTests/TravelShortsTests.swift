import XCTest
@testable import TaptionPlanStore

final class TravelShortsTests: XCTestCase {
    private let base = Date(timeIntervalSince1970: 1_800_000_000)

    private func photo(_ id: String, _ seconds: TimeInterval, favorite: Bool = false, place: String? = nil) -> TravelShorts.Photo {
        TravelShorts.Photo(id: id, takenAt: base.addingTimeInterval(seconds), isFavorite: favorite, placeKey: place)
    }

    func testBurstsKeepOnePhotoAndPreferFavorites() {
        let photos = [photo("a1", 0), photo("a2", 5), photo("a3", 10), photo("b1", 100), photo("b2", 110, favorite: true), photo("c1", 500)]
        XCTAssertEqual(TravelShorts.withoutBursts(photos).map(\.id), ["a2", "b2", "c1"], "가운데 장, 즐겨찾기가 있으면 그 장")
    }

    func testRecommendationSpreadsAcrossPlacesInTimeOrder() {
        var photos: [TravelShorts.Photo] = []
        for index in 0..<10 { photos.append(photo("m\(index)", Double(index) * 60, place: "museum")) }
        photos.append(photo("r0", 4_000, place: "restaurant"))
        photos.append(photo("v0", 8_000, place: "view"))
        photos.append(photo("v1", 8_100, favorite: true, place: "view"))
        let picked = TravelShorts.recommended(photos, limit: 5)
        XCTAssertEqual(picked, ["m0", "m1", "r0", "v0", "v1"], "곳마다 돌아가며 뽑고 찍은 순서로 돌려준다")
        XCTAssertEqual(TravelShorts.recommended(photos, limit: 3), ["m0", "r0", "v1"], "한 장씩일 때는 즐겨찾기가 먼저")
        XCTAssertEqual(TravelShorts.recommended(photos, limit: 100).count, 13, "모자라면 있는 만큼")
        XCTAssertEqual(TravelShorts.recommended(photos, limit: 0), [])
        XCTAssertEqual(TravelShorts.recommended([]), [])
    }

    func testPhotosWithoutAPlaceAreGroupedByHourAndRevisitsStartANewGroup() {
        let photos = [
            photo("a", 0), photo("b", 600), photo("c", 4_000),
            photo("x1", 9_000, place: "p"), photo("y1", 10_000, place: "q"), photo("x2", 11_000, place: "p"),
        ]
        // 묶음: [a, b] [c] [x1] [y1] [x2] → 첫 바퀴에 a, c, x1, y1.
        XCTAssertEqual(TravelShorts.recommended(photos, limit: 4), ["a", "c", "x1", "y1"])
    }

    func testLengthStaysBetweenSixAndThirtySeconds() throws {
        XCTAssertEqual(TravelShorts.secondsPerPhoto(count: 0), 0)
        XCTAssertEqual(TravelShorts.secondsPerPhoto(count: 3), 2.0, accuracy: 1e-9, "적으면 6초를 채운다")
        XCTAssertEqual(TravelShorts.secondsPerPhoto(count: 1), 2.5, accuracy: 1e-9, "한 장은 2.5초까지만")
        XCTAssertEqual(TravelShorts.secondsPerPhoto(count: 10), 1.2, accuracy: 1e-9)
        XCTAssertEqual(TravelShorts.secondsPerPhoto(count: 40), 0.75, accuracy: 1e-9, "많으면 30초에 맞춘다")
        let middle = try XCTUnwrap(TravelShorts.frame(atSecond: 1.8, count: 10))
        XCTAssertEqual(middle.index, 1)
        XCTAssertEqual(middle.progress, 0.5, accuracy: 1e-9)
        let after = try XCTUnwrap(TravelShorts.frame(atSecond: 99, count: 10))
        XCTAssertEqual(after.index, 9)
        XCTAssertEqual(after.progress, 1, accuracy: 1e-9)
        XCTAssertNil(TravelShorts.frame(atSecond: 0, count: 0))
    }
}
