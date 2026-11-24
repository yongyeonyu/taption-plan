import XCTest
import TaptionAssistantKit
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

    // QTA1124A01 5-3: AI 처리 자리 수는 UTC 하루마다 새로 세고, 보고 전일 수 있는 어제 것만 하루 더 둔다.
    func testAIRouteCountersResetPerDay() {
        let defaults = store()
        let day1 = start, day2 = start.addingTimeInterval(86_400), day3 = start.addingTimeInterval(2 * 86_400)
        DeviceUsageReport.recordAIRoute(.onDevice, reason: .expense, defaults: defaults, now: day1)
        DeviceUsageReport.recordAIRoute(.onDevice, reason: .expense, defaults: defaults, now: day1)
        DeviceUsageReport.recordAIRoute(.onDevice, reason: .expense, defaults: defaults, now: day2)
        let key1 = TripPackSearchBudget.today(day1), key2 = TripPackSearchBudget.today(day2)
        XCTAssertEqual(DeviceUsageReport.aiRoutes(on: key1, defaults: defaults), [.init(route: "on_device", reason: "expense", count: 2)])
        XCTAssertEqual(DeviceUsageReport.aiRoutes(on: key2, defaults: defaults), [.init(route: "on_device", reason: "expense", count: 1)], "날이 바뀌면 새로 센다")
        DeviceUsageReport.recordAIRoute(.serverBlocked, reason: .freeform, defaults: defaults, now: day3)
        XCTAssertTrue(DeviceUsageReport.aiRoutes(on: key1, defaults: defaults).isEmpty, "그제 것은 버린다")
        XCTAssertEqual(DeviceUsageReport.aiRoutes(on: key2, defaults: defaults).count, 1)
    }

    /// 다른 사용 수가 0이어도 AI 처리 자리 수가 있으면 보낸다. 줄마다 route·reason·count만 있다.
    func testBodyCarriesAIRoutesAsNumbersAndCodesOnly() async throws {
        let defaults = store()
        let yesterday = start.addingTimeInterval(-86_400)
        DeviceUsageReport.recordAIRoute(.onDevice, reason: .expense, defaults: defaults, now: yesterday)
        DeviceUsageReport.recordAIRoute(.onDevice, reason: .expense, defaults: defaults, now: yesterday)
        DeviceUsageReport.recordAIRoute(.serverBlocked, reason: .travel, defaults: defaults, now: yesterday)
        let transport = FakeTransport()
        let outcome = await DeviceUsageReport.reportIfDue(transport: transport, defaults: defaults, now: start)
        XCTAssertEqual(outcome, .sent)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(transport.bodies.first)) as? [String: Any])
        XCTAssertEqual(Set(object.keys), ["format", "version", "day", "items", "aiRoutes"])
        let routes = try XCTUnwrap(object["aiRoutes"] as? [[String: Any]])
        XCTAssertEqual(routes.map { Set($0.keys) }, [["route", "reason", "count"], ["route", "reason", "count"]])
        XCTAssertEqual(routes.compactMap { $0["route"] as? String }, ["on_device", "server_blocked"])
        XCTAssertEqual(routes.compactMap { $0["reason"] as? String }, ["expense", "travel"])
        XCTAssertEqual(routes.compactMap { $0["count"] as? Int }, [2, 1])
    }

    func testAIRoutesAreCappedAtTheServerLimit() {
        let defaults = store()
        for reason in AssistantRequestRoute.Reason.allCases {
            DeviceUsageReport.recordAIRoute(.onDevice, reason: reason, defaults: defaults, now: start)
            DeviceUsageReport.recordAIRoute(.serverBlocked, reason: reason, defaults: defaults, now: start)
        }
        let rows = DeviceUsageReport.aiRoutes(on: TripPackSearchBudget.today(start), defaults: defaults)
        XCTAssertEqual(rows.count, DeviceUsageReport.maxAIRoutes)
        XCTAssertEqual(DeviceUsageReport.maxAIRoutes, 20)
        XCTAssertTrue(rows.allSatisfy { ["on_device", "server_blocked"].contains($0.route) && $0.count > 0 })
        let body = DeviceUsageReport.body(day: "2026-11-24", items: [], aiRoutes: rows + rows)
        let object = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any]
        XCTAssertEqual((object?["aiRoutes"] as? [Any])?.count, 20)
    }
}
