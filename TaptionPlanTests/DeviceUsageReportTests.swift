import XCTest
@testable import TaptionPlan

/// API1124A01 6절·8절(앱 14·15): 기기 사용 수 보고 `POST /usage/report`. 서버는 가짜 전송으로 바꾼다.
@MainActor
final class DeviceUsageReportTests: XCTestCase {
    private final class FakeTransport: DeviceUsageReportTransport {
        var bodies: [Data] = []
        var accepts: Bool
        init(accepts: Bool = true) { self.accepts = accepts }
        func send(_ body: Data) async -> Bool {
            bodies.append(body)
            return accepts
        }
    }

    private let start = Date(timeIntervalSince1970: 1_790_000_000)

    private func store() -> UserDefaults {
        UserDefaults(suiteName: "DeviceUsageReportTests-\(UUID().uuidString)")!
    }

    /// 어제(UTC) 검색 7회·지도 로드 2회를 남겨 둔다.
    private func seedYesterday(_ defaults: UserDefaults, now: Date) {
        let yesterday = now.addingTimeInterval(-86_400)
        defaults.set(["day": TripPackSearchBudget.today(yesterday), "count": 7], forKey: TripPackSearchBudget.storageKey)
        DeviceUsageReport.recordGoogleMapLoad(defaults: defaults, now: yesterday)
        DeviceUsageReport.recordGoogleMapLoad(defaults: defaults, now: yesterday)
    }

    // 14. 하루 1회만 보낸다.
    func testSendsOncePerDay() async {
        let defaults = store()
        seedYesterday(defaults, now: start)
        let transport = FakeTransport()
        let first = await DeviceUsageReport.reportIfDue(transport: transport, defaults: defaults, now: start)
        let second = await DeviceUsageReport.reportIfDue(transport: transport, defaults: defaults, now: start.addingTimeInterval(600))
        XCTAssertEqual(first, .sent)
        XCTAssertEqual(second, .alreadyHandled)
        XCTAssertEqual(transport.bodies.count, 1)
        XCTAssertEqual(defaults.string(forKey: DeviceUsageReport.dayKey), TripPackSearchBudget.today(start))
    }

    // 14. 실패해도 큐에 쌓지 않고, 다음 전면에서 한 번만 다시 시도한다.
    func testFailureRetriesOnceOnTheNextForeground() async {
        let defaults = store()
        seedYesterday(defaults, now: start)
        let transport = FakeTransport(accepts: false)
        let failed = await DeviceUsageReport.reportIfDue(transport: transport, defaults: defaults, now: start)
        XCTAssertEqual(failed, .failed)
        XCTAssertEqual(transport.bodies.count, 1, "실패해도 그 자리에서 다시 보내지 않는다")
        XCTAssertNil(defaults.string(forKey: DeviceUsageReport.dayKey))
        transport.accepts = true
        let retried = await DeviceUsageReport.reportIfDue(transport: transport, defaults: defaults, now: start.addingTimeInterval(60))
        XCTAssertEqual(retried, .sent)
        XCTAssertEqual(transport.bodies.count, 2)
        let after = await DeviceUsageReport.reportIfDue(transport: transport, defaults: defaults, now: start.addingTimeInterval(120))
        XCTAssertEqual(after, .alreadyHandled)
        XCTAssertEqual(transport.bodies.count, 2)
    }

    func testNothingIsSentWhenYesterdayHadNoUseAndOlderDaysAreDropped() async {
        let defaults = store()
        // 사흘 전 숫자는 보내지 않는다(오프라인 큐 없음).
        let old = start.addingTimeInterval(-3 * 86_400)
        defaults.set(["day": TripPackSearchBudget.today(old), "count": 9], forKey: TripPackSearchBudget.storageKey)
        DeviceUsageReport.recordGoogleMapLoad(defaults: defaults, now: old)
        let transport = FakeTransport()
        let outcome = await DeviceUsageReport.reportIfDue(transport: transport, defaults: defaults, now: start)
        XCTAssertEqual(outcome, .nothingToReport)
        XCTAssertTrue(transport.bodies.isEmpty)
        XCTAssertEqual(defaults.string(forKey: DeviceUsageReport.dayKey), TripPackSearchBudget.today(start))
    }

    // 15. 본문에는 형식·날짜·API 이름·횟수만 있다.
    func testBodyCarriesOnlyNumbersApiNamesAndDay() async throws {
        let defaults = store()
        seedYesterday(defaults, now: start)
        let transport = FakeTransport()
        _ = await DeviceUsageReport.reportIfDue(transport: transport, defaults: defaults, now: start)
        let body = try XCTUnwrap(transport.bodies.first)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        XCTAssertEqual(Set(object.keys), ["format", "version", "day", "items"])
        XCTAssertEqual(object["format"] as? String, "bokki-usage-report")
        XCTAssertEqual(object["version"] as? Int, 1)
        XCTAssertEqual(object["day"] as? String, TripPackSearchBudget.today(start.addingTimeInterval(-86_400)))
        let items = try XCTUnwrap(object["items"] as? [[String: Any]])
        XCTAssertEqual(items.map { Set($0.keys) }, [["api", "count"], ["api", "count"]])
        XCTAssertEqual(items.compactMap { $0["api"] as? String }, ["algolia_search", "google_map_load"])
        XCTAssertEqual(items.compactMap { $0["count"] as? Int }, [7, 2])
    }

    func testGoogleMapLoadCountsOnlyTheCurrentDay() {
        let defaults = store()
        DeviceUsageReport.recordGoogleMapLoad(defaults: defaults, now: start)
        DeviceUsageReport.recordGoogleMapLoad(defaults: defaults, now: start)
        let day = TripPackSearchBudget.today(start)
        XCTAssertEqual(DeviceUsageReport.count(DeviceUsageReport.googleMapLoadKey, on: day, defaults: defaults), 2)
        DeviceUsageReport.recordGoogleMapLoad(defaults: defaults, now: start.addingTimeInterval(86_400))
        XCTAssertEqual(DeviceUsageReport.count(DeviceUsageReport.googleMapLoadKey, on: day, defaults: defaults), 0, "날이 바뀌면 새로 센다")
        XCTAssertEqual(DeviceUsageReport.count(DeviceUsageReport.googleMapLoadKey, on: TripPackSearchBudget.today(start.addingTimeInterval(86_400)), defaults: defaults), 1)
    }
}
