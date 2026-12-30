import TaptionPlanCore
import XCTest
@testable import TaptionPlan

/// PHG1120A01: PostHog 진단 업로드. 네트워크는 타지 않고 전송은 가짜로 갈아끼운다. 좌표는 가짜 값만 쓴다.
final class PostHogDiagnosticsUploaderTests: XCTestCase {
    private let config = PostHogConfig(host: "example.test", apiKey: "test-key")
    private let day = Date(timeIntervalSinceReferenceDate: 700_000_000)

    private func readings(_ count: Int) -> [SensorReading] {
        (0..<count).map { index in
            SensorReading(
                timestamp: day.addingTimeInterval(Double(index)),
                point: GeoPoint(latitude: 12.3456 + Double(index) * 1e-6, longitude: 65.4321, altitude: 1, horizontalAccuracy: 5, verticalAccuracy: 5),
                motion: .walking, motionConfidence: .high)
        }
    }

    private func exports(_ count: Int) -> [TodaySensorRawExport] {
        [TodaySensorRawExport(day: day, isComplete: true, readings: readings(count), travel: [], places: [], actuals: [])]
    }

    private func object(_ event: PostHogEvent) throws -> [String: Any] {
        let root = try XCTUnwrap(JSONSerialization.jsonObject(with: event.body) as? [String: Any])
        let batch = try XCTUnwrap(root["batch"] as? [[String: Any]])
        return try XCTUnwrap(batch.first?["properties"] as? [String: Any])
    }

    func testLogEventsCarryNoCoordinatesOrRawSensors() throws {
        let summary = ["app_version": "1", "travel_mode_counts": "subway:2", "subway_lines": "2호선"]
        let events = PostHogEvents.logEvents(summary: summary, logText: "{\"event\":\"a\"}\n{\"event\":\"b\"}", session: "s1", config: config, distinctID: "anon", now: day)
        XCTAssertEqual(events.count, 1)
        let text = String(decoding: events[0].body, as: UTF8.self)
        for banned in ["latitude", "longitude", "SensorReading", "\"lat\"", "\"lon\""] { XCTAssertFalse(text.contains(banned), banned) }
        let props = try object(events[0])
        XCTAssertEqual(props["travel_mode_counts"] as? String, "subway:2")
        XCTAssertEqual(props["subway_lines"] as? String, "2호선")
        XCTAssertEqual(props["app"] as? String, "bokki-plan")
        XCTAssertEqual(props["source"] as? String, "diagnostics")
        XCTAssertEqual(props["$process_person_profile"] as? Bool, false)
        XCTAssertEqual(props["$insert_id"] as? String, "s1-log-0")
        XCTAssertEqual(props["distinct_id"] as? String, "anon")
    }

    func testRawBatchesStayUnderLimitsAndKeepCoordinates() throws {
        let raw = PostHogEvents.rawEvents(exports(1_200), session: "s2", config: config, distinctID: "anon", now: day)
        XCTAssertEqual(raw.samples, 1_200)
        let batches = raw.events.filter { $0.insertID.contains("-raw-") && !$0.insertID.contains("meta") }
        XCTAssertEqual(batches.count, raw.batches)
        XCTAssertEqual(batches.count, 3, "500 + 500 + 200")
        var sampleSum = 0
        for event in batches {
            XCTAssertLessThanOrEqual(event.body.count, 1_000_000)
            let props = try object(event)
            let samples = try XCTUnwrap(props["samples"] as? [[String: Any]])
            XCTAssertLessThanOrEqual(samples.count, PostHogEvents.rawBatchSamples)
            sampleSum += samples.count
            XCTAssertEqual(props["source"] as? String, "sensor_raw")
        }
        XCTAssertEqual(sampleSum, 1_200)
        let first = try XCTUnwrap(try object(batches[0])["samples"] as? [[String: Any]]).first
        let point = try XCTUnwrap(first?["point"] as? [String: Any])
        XCTAssertEqual(point["longitude"] as? Double, 65.4321)
        XCTAssertEqual(raw.events.filter { $0.name == "plan_diagnostics_raw_meta" }.count, 1)
    }

    func testRawKeepsOnlyTheLatest20000Samples() {
        let raw = PostHogEvents.rawEvents(exports(20_050), session: "s3", config: config, distinctID: "anon", now: day)
        XCTAssertTrue(raw.truncated)
        XCTAssertEqual(raw.samples, PostHogEvents.rawMaxSamples)
    }

    func testMissingOrUnresolvedKeyMeansNotConfigured() {
        XCTAssertNil(PostHogConfig.from(info: ["POSTHOG_API_KEY": ""]))
        XCTAssertNil(PostHogConfig.from(info: ["POSTHOG_API_KEY": "$(POSTHOG_API_KEY)"]))
        XCTAssertNil(PostHogConfig.from(info: nil))
        XCTAssertEqual(PostHogConfig.from(info: ["POSTHOG_API_KEY": "k", "POSTHOG_HOST": "h.test"]), PostHogConfig(host: "h.test", apiKey: "k"))
        XCTAssertEqual(PostHogConfig.from(info: ["POSTHOG_API_KEY": "k"])?.host, "us.i.posthog.com")
    }

    func testPausedUploadLeavesLastBatchForExplicitRetry() async {
        let sent = SentLog()
        let uploader = PostHogDiagnosticsUploader { _, _ in
            await sent.add("sent")
            return .ok
        }
        let events = PostHogEvents.rawEvents(exports(600), session: "pause", config: config, distinctID: "anon", now: day).events
        var job = PostHogDiagnosticsUploader.Job(session: "pause", events: events)
        let paused = await uploader.run(&job, config: config, permitted: { await sent.ids.count < 2 })
        guard case .failure(_, sent: 2) = paused else { return XCTFail("마지막 묶음 전 중단 필요") }
        XCTAssertEqual(job.done.count, 2)
        let retry = await uploader.run(&job, config: config)
        XCTAssertEqual(retry, .success(sent: 1))
        let count = await sent.ids.count
        XCTAssertEqual(count, events.count)
    }

    func testFailureKeepsTheReasonVerbatimAndRetrySkipsSentEvents() async {
        let events = PostHogEvents.rawEvents(exports(1_200), session: "s4", config: config, distinctID: "anon", now: day).events
        let sentLog = SentLog()
        let failAt = FailPoint("s4-raw-1")
        let uploader = PostHogDiagnosticsUploader { body, _ in
            let id = (try? JSONSerialization.jsonObject(with: body) as? [String: Any]).flatMap { ($0["batch"] as? [[String: Any]])?.first?["properties"] as? [String: Any] }?["$insert_id"] as? String ?? ""
            if await id == failAt.id { return .http(500, "boom") }
            await sentLog.add(id)
            return .ok
        }
        var job = PostHogDiagnosticsUploader.Job(session: "s4", events: events)
        let first = await uploader.run(&job, config: config)
        XCTAssertEqual(first, .failure(.http(500, "boom"), sent: 2), "meta + 첫 배치까지 보냈다")
        XCTAssertTrue(PostHogUploadText.failure(.http(500, "boom")).contains("500"))
        XCTAssertTrue(PostHogUploadText.failure(.http(500, "boom")).contains("boom"))
        await failAt.clear()
        let before = await sentLog.ids.count
        let second = await uploader.run(&job, config: config)
        XCTAssertEqual(second, .success(sent: 2))
        let ids = await sentLog.ids
        XCTAssertEqual(Array(ids[before...]), ["s4-raw-1", "s4-raw-2"], "성공한 것은 건너뛴다")
        XCTAssertEqual(Set(ids).count, ids.count)
    }

    func testFailureTextsDifferByResponseCode() {
        let limit = PostHogUploadText.failure(.http(429, ""))
        let billing = PostHogUploadText.failure(.http(402, ""))
        let other = PostHogUploadText.failure(.http(500, ""))
        XCTAssertEqual(Set([limit, billing, other]).count, 3)
        XCTAssertTrue(PostHogUploadText.isPermanent(.http(401, "")))
        XCTAssertFalse(PostHogUploadText.isPermanent(.http(500, "")))
        XCTAssertFalse(PostHogUploadText.isPermanent(.network("offline")))
    }

    func testLogChunksStayUnderLimitAndJoinBackToTheOriginal() {
        let line = String(repeating: "가", count: 300)
        let text = (0..<2_000).map { "\($0) \(line)" }.joined(separator: "\n")
        XCTAssertGreaterThan(text.utf8.count, 500_000)
        let chunks = PostHogEvents.chunks(of: text)
        XCTAssertGreaterThan(chunks.count, 1)
        XCTAssertTrue(chunks.allSatisfy { $0.utf8.count <= PostHogEvents.logChunkBytes })
        XCTAssertEqual(chunks.joined(), text)
        XCTAssertEqual(PostHogEvents.sha256(chunks.joined()), PostHogEvents.sha256(text))
    }

    func testPackageTextIsReturnedAlongsideTheLocalCopy() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("posthog-pkg-\(UUID().uuidString)")
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        let builder = TaptionPlanDiagnosticsLogPackageBuilder(packageDirectoryURL: directory)
        let result = try builder.makePackageText(summary: ["k": "v"], iphoneLog: "{\"event\":\"x\"}", watchLog: nil)
        XCTAssertTrue(result.text.contains("k: v"))
        XCTAssertTrue(FileManager.default.fileExists(atPath: result.fileURL.path), "전송 전에 로컬 사본이 있다")
    }
}

private actor FailPoint {
    private(set) var id: String?
    init(_ id: String?) { self.id = id }
    func clear() { id = nil }
}

private actor SentLog {
    private(set) var ids: [String] = []
    func add(_ id: String) { ids.append(id) }
}

/// PHG1208A01: 사용 흐름 이벤트 래퍼. 네트워크는 타지 않는다. 값은 모두 가짜다.
final class PlanAnalyticsTests: XCTestCase {
    private let config = PostHogConfig(host: "example.test", apiKey: "test-key")
    private let now = Date(timeIntervalSinceReferenceDate: 700_000_000)

    private func properties(_ event: PostHogEvent) throws -> [String: Any] {
        let root = try XCTUnwrap(JSONSerialization.jsonObject(with: event.body) as? [String: Any])
        let batch = try XCTUnwrap(root["batch"] as? [[String: Any]])
        return try XCTUnwrap(batch.first?["properties"] as? [String: Any])
    }

    @MainActor
    func testNoKeySendsNothing() async throws {
        let sent = SendCounter()
        let uploader = PostHogDiagnosticsUploader { _, _ in await sent.add(); return .ok }
        XCTAssertFalse(PlanAnalytics.record("screen_view", ["screen": "ledger"], config: nil, distinctID: "anon", uploader: uploader))
        XCTAssertNil(PostHogConfig.from(info: ["POSTHOG_API_KEY": "$(POSTHOG_API_KEY)"]))
        try await Task.sleep(for: .milliseconds(50))
        let count = await sent.count
        XCTAssertEqual(count, 0)
    }

    @MainActor
    func testKeyedBuildSendsOneRequestPerEvent() async throws {
        let sent = SendCounter()
        let uploader = PostHogDiagnosticsUploader { _, _ in await sent.add(); return .ok }
        XCTAssertTrue(PlanAnalytics.record("screen_view", ["screen": "ledger"], config: config, distinctID: "anon", uploader: uploader))
        for _ in 0..<40 {
            if await sent.count > 0 { break }
            try await Task.sleep(for: .milliseconds(25))
        }
        let count = await sent.count
        XCTAssertEqual(count, 1)
    }

    func testOnlyAllowedKeysAndSafeValuesPass() throws {
        let event = PlanAnalytics.event("feature_used", [
            "feature": "ledger_entry", "action": "add", "result": "ok", "value_bucket": "2-5",
            "amount": 4500, "title": "가짜 카페", "latitude": 12.3456, "memo": "free text",
            "screen": "가짜 가게 이름", "error_type": "a path/with spaces.txt", "page": 2, "is_first_open": true,
        ], config: config, distinctID: "anon", info: ["CFBundleShortVersionString": "1.0", "CFBundleVersion": "410"], language: "ko", channel: .debug, now: now)
        let props = try properties(event)
        XCTAssertEqual(props["feature"] as? String, "ledger_entry")
        XCTAssertEqual(props["value_bucket"] as? String, "2-5")
        XCTAssertEqual(props["page"] as? Int, 2)
        XCTAssertEqual(props["is_first_open"] as? Bool, true)
        for banned in ["amount", "title", "latitude", "memo", "screen", "error_type"] { XCTAssertNil(props[banned], banned) }
        let text = String(decoding: event.body, as: UTF8.self)
        for banned in ["가짜", "4500", "12.3456", "free text", "spaces"] { XCTAssertFalse(text.contains(banned), banned) }
        XCTAssertEqual(props["app"] as? String, "bokki-plan")
        XCTAssertEqual(props["schema"] as? Int, 1)
        XCTAssertEqual(props["build_channel"] as? String, "debug")
        XCTAssertEqual(props["app_version"] as? String, "1.0")
        XCTAssertEqual(props["build"] as? String, "410")
        XCTAssertEqual(props["locale"] as? String, "ko")
        XCTAssertEqual(props["distinct_id"] as? String, "anon")
        XCTAssertEqual(props["$process_person_profile"] as? Bool, false)
    }

    @MainActor
    func testUsageAnalyticsIDIsIndependentFromDiagnosticID() throws {
        let suite = "PlanAnalyticsIdentityTests-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let diagnosticsID = PostHogUploadModel.anonymousID(defaults: defaults)
        let usageID = PlanAnalytics.anonymousID(defaults: defaults)
        XCTAssertNotEqual(usageID, diagnosticsID)
        XCTAssertEqual(PlanAnalytics.anonymousID(defaults: defaults), usageID)
        XCTAssertEqual(PostHogUploadModel.anonymousID(defaults: defaults), diagnosticsID)
        defaults.removeObject(forKey: PlanAnalytics.anonymousIDKey)
        XCTAssertNotEqual(PlanAnalytics.anonymousID(defaults: defaults), usageID)
    }

    @MainActor
    func testRevokingRawConsentClearsRetryState() throws {
        let suite = "PlanRawConsentTests-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let upload = PostHogUploadModel(defaults: defaults)
        upload.setRawConsent(true)
        upload.canRetryRaw = true
        upload.rawStatus = "retry"
        upload.revokeRawConsent()
        XCTAssertFalse(upload.hasRawConsent)
        XCTAssertFalse(upload.canRetryRaw)
        XCTAssertTrue(upload.rawStatus.isEmpty)
    }

    func testInsertIDIsEventNameAndUUID() throws {
        let id = UUID()
        let event = PlanAnalytics.event("app_open", [:], config: config, distinctID: "anon", info: nil, language: nil, channel: .debug, id: id, now: now)
        XCTAssertEqual(event.insertID, "app_open-\(id.uuidString)")
        XCTAssertEqual(try properties(event)["$insert_id"] as? String, event.insertID)
        let other = PlanAnalytics.event("app_open", [:], config: config, distinctID: "anon", info: nil, language: nil, channel: .debug, now: now)
        XCTAssertNotEqual(other.insertID, event.insertID)
    }

    func testBucketsAndClosedLists() {
        XCTAssertEqual([0, 1, 2, 5, 6, 20, 21, 500].map(PlanAnalytics.bucket), ["0", "1", "2-5", "2-5", "6-20", "6-20", "21+", "21+"])
        XCTAssertTrue(PlanAnalytics.Feature.ledger_entry.actions.contains("add"))
        XCTAssertFalse(PlanAnalytics.Feature.ledger_entry.actions.contains("pay"))
        XCTAssertEqual(PlanAnalytics.Screen.allCases.count, 12)
    }

    func testErrorAndPerfThrottleSixtyPerMinute() {
        var throttle = PlanAnalytics.Throttle()
        let passed = (0..<70).filter { _ in throttle.allows(now: now) }.count
        XCTAssertEqual(passed, 60)
        XCTAssertEqual(throttle.dropped, 10)
        XCTAssertTrue(throttle.allows(now: now.addingTimeInterval(60)))
    }

    @MainActor
    func testScreenFlowSkipsRepeatsAndReturnsHome() {
        let log = ScreenLog()
        let session = PlanAnalyticsSession { name, props in log.sent.append((name, props)); return true }
        session.enter(.schedule, now: now)
        session.enter(.ledger, now: now.addingTimeInterval(2))
        session.enter(.ledger, now: now.addingTimeInterval(3))
        XCTAssertEqual(session.current, .ledger)
        session.leave(.travel)
        XCTAssertEqual(session.current, .ledger)
        session.leave(.ledger)
        XCTAssertEqual(session.current, .schedule)
        let sent = log.sent
        XCTAssertEqual(sent.map(\.name), ["screen_view", "screen_view", "screen_view"])
        XCTAssertEqual(sent.compactMap { $0.props["screen"] as? String }, ["schedule", "ledger", "schedule"])
        XCTAssertNil(sent[0].props["from_screen"])
        XCTAssertEqual(sent[1].props["from_screen"] as? String, "schedule")
        XCTAssertEqual(sent[1].props["stay_ms"] as? Int, 2000)
    }
}

@MainActor
private final class ScreenLog {
    var sent: [(name: String, props: [String: Any])] = []
}

private actor SendCounter {
    private(set) var count = 0
    func add() { count += 1 }
}

/// RVQ1208A02(대표 「앱이 너무 느려」): 느림을 보는 성능 이벤트의 순수 판정.
final class PlanPerfSignalTests: XCTestCase {
    func testLaunchIsMeasuredFromProcessStart() throws {
        let ms = try XCTUnwrap(PlanAnalytics.sinceProcessStartMS())
        XCTAssertGreaterThan(ms, 0, "시험 프로세스도 이미 떠 있던 시간이 있다")
        XCTAssertEqual(AppShellView.launchBucket(1_500), "0-1999")
        XCTAssertEqual(AppShellView.launchBucket(5_000), "4000-7999")
        XCTAssertEqual(AppShellView.launchBucket(12_000), "8000+")
    }

    func testHangThresholdAndBuckets() {
        XCTAssertNil(PlanMainHangWatch.hangMS(late: 0.39))
        XCTAssertEqual(PlanMainHangWatch.hangMS(late: 0.75), 750)
        XCTAssertNil(PlanMainHangWatch.hangMS(late: 120), "뒤에 있다 돌아온 시간은 막힘이 아니다")
        XCTAssertEqual(PlanMainHangWatch.bucket(750), "400-999")
        XCTAssertEqual(PlanMainHangWatch.bucket(2_000), "1000-2999")
        XCTAssertEqual(PlanMainHangWatch.bucket(5_000), "3000+")
    }

    func testOnlyJankyRealInteractionsAreReported() {
        XCTAssertTrue(PlanAnalytics.reportsInteraction(name: "popup_ai_chat", maximumMs: 80))
        XCTAssertFalse(PlanAnalytics.reportsInteraction(name: "popup_ai_chat", maximumMs: 30))
        XCTAssertFalse(PlanAnalytics.reportsInteraction(name: "bench_pan", maximumMs: 300))
    }

    func testPerfPropertiesSurviveSanitizing() {
        let kept = PlanAnalytics.sanitized(["operation": "ui_popup_ai_chat", "duration_ms": 120, "value_bucket": "2-5", "screen": "assistant", "result": "ok"])
        XCTAssertEqual(kept.count, 5)
    }
}
