import CryptoKit
import SeasonPackKit
import XCTest
@testable import TaptionPlan
import TaptionPlanStore

/// ARCH1120A01 2단계: 도시 팩 읽기·거르기·확인일·일정 칸 변환. 도시·장소는 전부 시험용 가짜다.
final class TripPackTests: XCTestCase {
    private func json(items: String, schema: Int = 1, format: String = "bokki-trip-pack") -> Data {
        Data(#"{"format":"\#(format)","schema":\#(schema),"city":"fixture-city","version":2,"items":[\#(items)]}"#.utf8)
    }

    private func item(_ id: String, _ category: String, lat: Double = 10, lng: Double = 20, checkedAt: String = "2026-11-01", name: String = "예시") -> String {
        #"{"id":"\#(id)","category":"\#(category)","name":"Ex","nameKo":"\#(name)","area":"예시구","lat":\#(lat),"lng":\#(lng),"tags":["점심"],"note":"시험용","source":"seed","checkedAt":"\#(checkedAt)","checkedBy":"대표"}"#
    }

    private struct Engine: SeasonPackDownloadEngine {
        let body: Data
        func download(from url: URL, resumeData: Data?, allowsCellular: Bool, to destination: URL,
                      progress: @escaping @Sendable (Int64, Int64) -> Void) async -> SeasonPackEngineOutcome {
            do { try body.write(to: destination); return .finished } catch { return .failed("fixture") }
        }
    }

    func testCatalogDownloadAndOfflineVerification() async throws {
        let body = json(items: item("a", "cafe"))
        let hash = SHA256.hash(data: body).map { String(format: "%02x", $0) }.joined()
        let row = #"{"city":"fixture-city","nameKo":"시험 도시","version":2,"count":1,"archive":{"key":"packs/trip/fixture-city/2/items.json","bytes":\#(body.count),"sha256":"\#(hash)"}}"#
        func catalog(_ text: String) -> [TripPackCatalog.Entry]? {
            TripPackCatalog.decode(Data(#"{"format":"bokki-trip-packs","schema":1,"packs":[\#(text)]}"#.utf8))
        }
        let entry = try XCTUnwrap(catalog(row)?.first)
        XCTAssertNil(catalog(row + "," + row))
        XCTAssertNil(catalog(row.replacingOccurrences(of: "fixture-city", with: "../other")))
        XCTAssertNil(catalog(row.replacingOccurrences(of: "/2/", with: "/3/")))
        XCTAssertNil(entry.verified(body + Data([1])))
        let wrong = try XCTUnwrap(catalog(row.replacingOccurrences(of: "fixture-city", with: "other"))?.first)
        XCTAssertNil(wrong.verified(body))
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let library = TripPackLibrary(root: root)
        let invalid = await library.load(entry, engine: Engine(body: Data(repeating: 0, count: body.count)))
        XCTAssertNil(invalid)
        let loaded = await library.load(entry, engine: Engine(body: body))
        XCTAssertEqual(loaded?.items.first?.id, "a")
        let cached = await TripPackLibrary(root: root).load(entry, engine: nil)
        XCTAssertEqual(cached, loaded)
    }

    func testFirstGapLeavesBookingsIntactAndRejectsMidnightOverflow() {
        func block(_ start: Int, _ end: Int) -> TravelPlanTableModel.Block {
            .init(id: String(start), column: 0, startMinute: start, endMinute: end, title: "", tripStatus: nil, status: .pending)
        }
        var cancelled = block(630, 720)
        cancelled.isCancelled = true
        let bookings = [block(675, 810), block(550, 601), block(600, 628), cancelled]
        let first = TripPackSlot.first(day: "sample", kind: "cafe", blocks: bookings, now: nil)
        XCTAssertEqual(first, TripPackSlot(day: "sample", start: 630, duration: 45))
        XCTAssertEqual(TripPackSlot.first(day: "sample", kind: "meal", blocks: bookings, now: 631)?.start, 810)
        XCTAssertNil(TripPackSlot.first(day: "sample", kind: "meal", blocks: bookings, now: 1400))
    }

    @MainActor
    func testBatchChecksRemainingSlotsBeforeEachWrite() async throws {
        let booking = TravelPlanTableModel.Block(id: "b", column: 0, startMinute: 600, endMinute: 700, title: "", tripStatus: nil, status: .pending)
        let slots = try XCTUnwrap(TripPackSlot.assemble(day: "day", kinds: ["cafe", "cafe", "cafe"], blocks: [booking], now: nil))
        XCTAssertEqual(slots.map(\.start), [540, 705, 750])
        XCTAssertNil(TripPackSlot.assemble(day: "day", kinds: ["cafe", "cafe"], blocks: [], now: 1380))
        var writes = [Int]()
        let interrupted = await TripPackSlot.apply(slots, current: { $0 == 0 ? slots : nil }, save: { writes.append($0); return true })
        XCTAssertEqual(interrupted, 1)
        XCTAssertEqual(writes, [0])
        let failed = await TripPackSlot.apply(slots, current: { Array(slots[$0...]) }, save: { $0 != 1 })
        XCTAssertEqual(failed, 1)
        let complete = await TripPackSlot.apply(slots, current: { Array(slots[$0...]) }, save: { _ in true })
        XCTAssertEqual(complete, 3)
    }

    func testReadsAPackAndDropsUnknownCategoriesBadCoordinatesAndDuplicates() throws {
        let data = json(items: [item("a", "restaurant"), item("b", "unknown_kind"), item("c", "sight", lat: 123), item("a", "cafe"), item("d", "stay")].joined(separator: ","))
        let pack = try XCTUnwrap(TripPackReader.decode(data))
        XCTAssertEqual(pack.items.map(\.id), ["a", "d"], "모르는 카테고리·범위 밖 좌표·겹친 id는 뺀다")
        XCTAssertEqual(pack.version, 2)
    }

    func testRefusesWrongFormatSchemaEmptyAndOversizedPacks() {
        XCTAssertNil(TripPackReader.decode(json(items: item("a", "stay"), schema: 2)))
        XCTAssertNil(TripPackReader.decode(json(items: item("a", "stay"), format: "other")))
        XCTAssertNil(TripPackReader.decode(json(items: "")), "빈 팩은 쓰지 않는다")
        XCTAssertNil(TripPackReader.decode(Data("not json".utf8)))
        XCTAssertNil(TripPackReader.decode(Data(count: TripPackReader.maximumBytes + 1)))
    }

    func testHospitalAndPharmacyAreSafetyInfoAndGoStaleAfterNinetyDays() throws {
        XCTAssertTrue(TripPackCategory.hospital.isSafetyInfo)
        XCTAssertTrue(TripPackCategory.pharmacy.isSafetyInfo)
        XCTAssertFalse(TripPackCategory.restaurant.isSafetyInfo)
        let pack = try XCTUnwrap(TripPackReader.decode(json(items: item("h", "hospital", checkedAt: "2026-08-01"))))
        let now = ISO8601DateFormatter().date(from: "2026-11-21T00:00:00Z")!
        XCTAssertTrue(TripPackReader.isStale(pack.items[0], now: now), "112일 전 확인은 오래된 정보")
        let fresh = try XCTUnwrap(TripPackReader.decode(json(items: item("h", "hospital", checkedAt: "2026-10-30"))))
        XCTAssertFalse(TripPackReader.isStale(fresh.items[0], now: now))
        var broken = fresh.items[0]; broken.checkedAt = "not-a-date"
        XCTAssertTrue(TripPackReader.isStale(broken, now: now), "날짜를 못 읽으면 오래된 것으로 본다")
    }

    func testFilterByCategoryAndText() throws {
        let pack = try XCTUnwrap(TripPackReader.decode(json(items: [item("a", "restaurant", name: "라멘집"), item("b", "sight", name: "공원"), item("c", "restaurant", name: "우동집")].joined(separator: ","))))
        XCTAssertEqual(TripPackReader.filter(pack.items, category: .restaurant).map(\.id), ["a", "c"])
        XCTAssertEqual(TripPackReader.filter(pack.items, query: "라멘").map(\.id), ["a"])
        XCTAssertEqual(TripPackReader.filter(pack.items, category: .sight, query: "라멘").count, 0)
        XCTAssertEqual(TripPackReader.filter(pack.items, query: "점심").count, 3, "태그도 찾는다")
    }

    func testPlacementKeepsNameCoordinatesAndPackReference() throws {
        let pack = try XCTUnwrap(TripPackReader.decode(json(items: item("a", "restaurant", lat: 10.5, lng: 20.5, name: "예시 식당"))))
        let placement = try XCTUnwrap(TripPackPlacement.make(pack.items[0], in: pack))
        XCTAssertEqual(placement.kind, "meal")
        XCTAssertEqual(placement.title, "예시 식당")
        XCTAssertEqual(placement.place.latitude, 10.5)
        XCTAssertEqual(placement.source, "pack")
        XCTAssertEqual(placement.packID, "fixture-city.v2")
        let ref = TravelPackRef(city: placement.city, packID: placement.packID, itemID: placement.itemID)
        XCTAssertEqual(ref, TravelPackRef(city: "fixture-city", packID: "fixture-city.v2", itemID: "a"))
    }

    func testEveryCategoryMapsToARealItemKind() {
        let kinds = Set(TripImportItem.Kind.allCases.map(\.rawValue))
        for category in TripPackCategory.allCases { XCTAssertTrue(kinds.contains(category.itemKind), category.rawValue) }
    }
}
