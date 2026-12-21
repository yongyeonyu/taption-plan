import Synchronization
import UIKit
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
    @MainActor func testObserverReplacementAndRelease() {
        let name = Notification.Name(UUID().uuidString)
        let calls = Mutex(0)
        let center = NotificationCenter.default
        func listen() -> NSObjectProtocol {
            center.addObserver(forName: name, object: nil, queue: nil) { _ in
                calls.withLock { $0 += 1 }
            }
        }
        var subscription: MapNotificationSubscription? = MapNotificationSubscription()
        subscription?.token = listen()
        subscription?.token = listen()
        center.post(name: name, object: nil)
        XCTAssertEqual(calls.withLock { $0 }, 1)
        subscription?.token = nil
        center.post(name: name, object: nil)
        subscription?.token = listen()
        subscription = nil
        center.post(name: name, object: nil)
        XCTAssertEqual(calls.withLock { $0 }, 1)
    }

    @MainActor func testCourseWindowKeepsCurrentAndVisibleRows() {
        let ids = (0..<500).map { "row-\($0)" }
        for start in [0, 220, 493] {
            let visible = Set(ids[start..<(start + 7)])
            let result = TravelPhotoWindow.ids(ids, current: 22, visible: visible)
            XCTAssertEqual(result.count, 16)
            XCTAssertTrue(visible.isSubset(of: Set(result)))
            XCTAssertTrue(result.contains(ids[22]))
            XCTAssertEqual(result, ids.filter(Set(result).contains))
        }
        XCTAssertEqual(TravelPhotoWindow.ids([], current: nil, visible: []), [])
        XCTAssertEqual(TravelPhotoWindow.ids(["new"], current: 22, visible: [ids[22]]), ["new"])
    }

    @MainActor func testCourseCacheRoundTrip() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let disk = TravelPhotoDisk.shared
        let picture = UIGraphicsImageRenderer(size: CGSize(width: 12, height: 12)).image { context in
            context.fill(CGRect(x: 0, y: 0, width: 12, height: 12))
        }
        await disk.store(TravelPlacePhoto(image: picture, credit: "sample", source: .commons), key: "a", in: folder)
        let cached = await disk.readCache("a", in: folder)
        XCTAssertEqual(cached?.credit, "sample")
        XCTAssertEqual(cached?.source, .commons)
        XCTAssertEqual(cached?.image.cgImage?.width, picture.cgImage?.width)
        await disk.store(nil, key: "b", in: folder)
        let missed = await disk.isRecentMiss("b", in: folder)
        XCTAssertTrue(missed)
    }

    @MainActor func testDiskEvictsPhotoAndCreditTogetherByPhotoAccess() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let picture = UIGraphicsImageRenderer(size: CGSize(width: 12, height: 12)).image { context in
            context.fill(CGRect(x: 0, y: 0, width: 12, height: 12))
        }
        let photo = TravelPlacePhoto(image: picture, credit: "sample", source: .commons)
        let jpeg = try XCTUnwrap(picture.jpegData(compressionQuality: 0.85))
        let size = jpeg.count + "commons\nsample".utf8.count
        let disk = TravelPhotoDisk(limitBytes: size * 2)
        await disk.store(photo, key: "accessed", in: folder)
        await disk.store(photo, key: "older", in: folder)
        let older = Date().addingTimeInterval(-1_000)
        let oldest = older.addingTimeInterval(-1_000)
        for suffix in ["jpg", "txt"] {
            try FileManager.default.setAttributes([.modificationDate: oldest], ofItemAtPath: folder.appendingPathComponent("accessed." + suffix).path)
            try FileManager.default.setAttributes([.modificationDate: older], ofItemAtPath: folder.appendingPathComponent("older." + suffix).path)
        }
        let accessed = await disk.readCache("accessed", in: folder)
        XCTAssertNotNil(accessed)
        await disk.store(photo, key: "newer", in: folder)
        XCTAssertEqual(Set(try FileManager.default.contentsOfDirectory(atPath: folder.path)), ["accessed.jpg", "accessed.txt", "newer.jpg", "newer.txt"])
        let retained = await disk.readCache("accessed", in: folder)
        XCTAssertEqual(retained?.credit, "sample")
    }

    @MainActor func testWebPhotoAccessDoesNotExtendExpiryAndClearsEarlierMiss() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let picture = UIGraphicsImageRenderer(size: CGSize(width: 12, height: 12)).image { context in
            context.fill(CGRect(x: 0, y: 0, width: 12, height: 12))
        }
        let disk = TravelPhotoDisk()
        await disk.store(nil, key: "a", in: folder)
        await disk.store(TravelPlacePhoto(image: picture, credit: "sample", source: .web), key: "a", in: folder)
        let missed = await disk.isRecentMiss("a", in: folder)
        XCTAssertFalse(missed)
        let note = folder.appendingPathComponent("a.txt")
        let recent = Date().addingTimeInterval(-60)
        try FileManager.default.setAttributes([.modificationDate: recent], ofItemAtPath: note.path)
        func savedDate() throws -> Date {
            try XCTUnwrap(FileManager.default.attributesOfItem(atPath: note.path)[.modificationDate] as? Date)
        }
        let saved = try savedDate()
        XCTAssertEqual(saved.timeIntervalSince1970, recent.timeIntervalSince1970, accuracy: 1)
        let cached = await disk.readCache("a", in: folder)
        XCTAssertEqual(cached?.source, .web)
        XCTAssertEqual(try savedDate(), saved)
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(-90_000)], ofItemAtPath: note.path)
        let expired = await disk.readCache("a", in: folder)
        XCTAssertNil(expired)
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty)
    }

    @MainActor func testCourseStoreDropsOldRowsAndRestoresFromDisk() async {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = TravelPlacePhotoStore(cacheFolder: folder)
        let picture = UIGraphicsImageRenderer(size: CGSize(width: 8, height: 8)).image { context in
            context.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        }
        let places = (0..<18).map { TravelPlacePhotoStore.Place(itemID: "test-\($0)", name: "sample\($0)", latitude: 0, longitude: 0) }
        for place in places {
            let key = TravelWikiPhoto.cacheKey(name: place.name, latitude: 0, longitude: 0)
            await TravelPhotoDisk.shared.store(TravelPlacePhoto(image: picture, credit: place.itemID), key: key, in: folder)
        }
        await store.load(places, tripID: "sample")
        XCTAssertEqual(store.photos.count, 16)
        await store.load(Array(places.suffix(16)), tripID: "sample")
        XCTAssertEqual(store.photos.count, 16)
        XCTAssertNil(store.photos["test-0"])
        XCTAssertEqual(store.photos["test-17"]?.credit, "test-17")
        await store.load([places[0]], tripID: "sample")
        XCTAssertEqual(store.photos.count, 1)
        XCTAssertEqual(store.photos["test-0"]?.credit, "test-0")
        await store.load([], tripID: "other")
        XCTAssertTrue(store.photos.isEmpty)
    }

    @MainActor func testThumbnailLimitsAndCancellation() async throws {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        for width in [1280, 64] {
            let size = CGSize(width: width, height: width / 2)
            let data = UIGraphicsImageRenderer(size: size, format: format).pngData { $0.fill(CGRect(origin: .zero, size: size)) }
            let decoded = await TravelPhotoDecoder.shared.thumbnail(data)
            let image = try XCTUnwrap(decoded?.cgImage)
            XCTAssertEqual(image.width, min(640, width))
            XCTAssertEqual(image.height, min(320, width / 2))
            let cancelled = Task {
                withUnsafeCurrentTask { $0?.cancel() }
                return await TravelPhotoDecoder.shared.thumbnail(data)
            }
            let result = await cancelled.value
            XCTAssertNil(result)
        }
        let invalid = await TravelPhotoDecoder.shared.thumbnail(Data([1, 2, 3]))
        XCTAssertNil(invalid)
    }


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
