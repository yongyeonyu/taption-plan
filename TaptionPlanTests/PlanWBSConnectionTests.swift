import XCTest
import TaptionPlanCore
@testable import TaptionPlan

final class PlanWBSConnectionTests: XCTestCase {
    func testSafeActivityProjection() throws {
        let now = Date(timeIntervalSince1970: 1_780_000_000)
        let records = ActualSource.allCases.map { source in
            ActualRecord(planID: UUID(), title: "private-title", categoryID: "work",
                         startedAt: now.addingTimeInterval(-900), endedAt: now,
                         source: source, evidence: ["private-evidence"])
        }
        var sleep = try XCTUnwrap(records.first)
        sleep.id = UUID()
        sleep.categoryID = "sleep"
        sleep.source = .manual
        var old = sleep
        old.categoryID = "study"
        old.startedAt = now.addingTimeInterval(-50 * 86400)
        old.endedAt = now.addingTimeInterval(-49 * 86400)
        let output = WBSActivityProjection.make(records + [sleep, old], now: now)
        XCTAssertEqual(output.items.map(\.source).sorted(), ["manual", "timer"])
        XCTAssertTrue(output.items.allSatisfy { $0.category == "업무" })
        let data = try JSONEncoder().encode(output)
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("private-"))
        XCTAssertEqual(records.first?.title, "private-title")
    }

    func testOnlyDirectCoreMotionRecordsAreShared() throws {
        let now = Date()
        let motion = ActualRecord(planID: nil, title: "walking", categoryID: "movement",
                                  startedAt: now.addingTimeInterval(-600), endedAt: now, source: .motion,
                                  evidence: ["iPhone Core Motion", "행동 구간 600초", "짧은 멈춤 1곳 합침"],
                                  modelVersion: "classifier-v1/motion")
        var location = motion
        location.id = UUID()
        location.routeID = UUID()
        var health = motion
        health.id = UUID()
        health.evidence.append("HealthKit")
        var inferred = motion
        inferred.id = UUID()
        inferred.modelVersion = "classifier-v1/transport"
        let items = WBSActivityProjection.make([motion, location, health, inferred], now: now).items
        XCTAssertEqual(items.map(\.id), [motion.id])
    }

    func testPlanDoesNotWriteActualsUntilBothSidesConnect() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let exchange = PlanWBSExchange(directory: dir)
        let a = UUID(), b = UUID(), now = Date()
        let record = ActualRecord(planID: nil, title: "private", categoryID: "work",
                                  startedAt: now.addingTimeInterval(-600), endedAt: now, source: .manual)
        let batch = WBSActivityProjection.make([record], now: now)
        _ = try exchange.join(.plan, token: a)
        XCTAssertNil(try exchange.publish(batch, token: a).actuals)
        XCTAssertNil(try exchange.join(.wbs, token: b).actuals)
        XCTAssertEqual(try exchange.publish(batch, token: a).actuals?.items.first?.id, record.id)
        try exchange.leave(.wbs, token: b)
        XCTAssertThrowsError(try exchange.publish(batch, token: a))
    }

    func testPlanReadsWorkWithoutGeneratingActuals() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let plan = PlanWBSExchange(directory: dir)
        let wbs = PlanWBSExchange(directory: dir)
        let a = UUID(), b = UUID()
        _ = try plan.join(.plan, token: a)
        _ = try wbs.join(.wbs, token: b)
        let start = Date()
        let item = PlanWBSExchange.Work(id: UUID(), title: "기획", category: "업무", start: start, end: start.addingTimeInterval(3600), allDay: false)
        _ = try wbs.publish(.init(updated: start, project: UUID(), document: UUID(), zone: "Asia/Seoul", items: [item]), token: b)
        let read = try plan.read(.plan, token: a)
        XCTAssertEqual(read.schedule?.items, [item])
        XCTAssertNil(read.actuals)
        try plan.leave(.plan, token: a)
        XCTAssertThrowsError(try wbs.read(.wbs, token: b))
    }
}
