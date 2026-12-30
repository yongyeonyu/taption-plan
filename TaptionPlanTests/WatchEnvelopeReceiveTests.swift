import TaptionPlanCore
import WatchConnectivity
import XCTest
@testable import TaptionPlan

/// 워치가 보낸 봉투 하나를 받을 때 하는 일(받음 여부, 부른 처리기와 순서, 저장, 마지막 연락 시각)을 고정한다.
final class WatchEnvelopeReceiveTests: XCTestCase {
    func testOnlyTransientWatchErrorsPauseTheLiveCopy() throws {
        var gate = WatchLiveDeliveryGate()
        XCTAssertNil(gate.ticket(reachable: false, now: 1))
        let ticket = try XCTUnwrap(gate.ticket(reachable: true, now: 1))
        XCTAssertFalse(gate.failed(NSError(domain: "test", code: 7007), ticket: ticket, now: 1))
        XCTAssertFalse(gate.failed(WCError(.payloadTooLarge), ticket: ticket, now: 1))
        XCTAssertNotNil(gate.ticket(reachable: true, now: 2))
        XCTAssertTrue(gate.failed(WCError(.notReachable), ticket: ticket, now: 3))
        XCTAssertNil(gate.ticket(reachable: true, now: 17))
        XCTAssertNotNil(gate.ticket(reachable: true, now: 18))
        XCTAssertTrue(gate.failed(WCError(.transferTimedOut), ticket: ticket, now: 19))
        XCTAssertNil(gate.ticket(reachable: true, now: 20))
        gate.reset()
        _ = gate.failed(WCError(.notReachable), ticket: ticket, now: 21)
        XCTAssertNotNil(gate.ticket(reachable: true, now: 21))
    }

    func testWatchContextFailureDoesNotIncludeDescription() {
        let error = NSError(domain: "test", code: 7009, userInfo: [NSLocalizedDescriptionKey: "hidden"])
        XCTAssertEqual(AppleWatchConnectivityService.contextErrorFields(error, bytes: 123),
                       ["error_domain": "test", "error_code": "7009", "payload_bytes": "123"])
    }

    private final class Trace: @unchecked Sendable {
        private let lock = NSLock()
        private var values: [String] = []
        func add(_ value: String) { lock.withLock { values.append(value) } }
        func take() -> [String] {
            lock.withLock {
                defer { values = [] }
                return values
            }
        }
    }

    private struct Outcome: Equatable {
        var accepted: Bool
        var calls: [String]
        var contact: Bool
    }

    private static let contactKey = "TaptionPlan.lastWatchDataAt.v2"
    private static let confirmationKey = "TaptionPlan.appliedWatchConfirmationIDs"

    private let trace = Trace()
    private var service: AppleWatchConnectivityService!
    private var shared: UserDefaults!
    private var saved: [(UserDefaults, String, Any?)] = []

    private let date = Date(timeIntervalSince1970: 1_790_000_000)
    private let sessionID = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!

    override func setUp() {
        super.setUp()
        shared = UserDefaults(suiteName: TaptionPlanSharedContainer.appGroupIdentifier) ?? .standard
        saved = [
            (shared, Self.contactKey), (shared, Self.confirmationKey),
            (.standard, "TaptionPlan.watchLaunchReport"), (.standard, "TaptionPlan.watchLaunchReportDate"),
            (.standard, "taption.watch.diagnostics.report.v1"),
            (.standard, "taption.watch.diagnostics.received-at.v1"),
        ].map { ($0.0, $0.1, $0.0.object(forKey: $0.1)) }
        service = AppleWatchConnectivityService()
        let previousDelegate = WCSession.isSupported() ? WCSession.default.delegate : nil
        let trace = trace
        service.activate(
            onCommand: { _ in trace.add("command") },
            onSensorSummary: { summary, _, requestID, ambientID in
                trace.add("summary \(summary.sequence) \(requestID ?? "-") \(ambientID ?? "-")")
            },
            onAccelerationChunk: { chunk, _, requestID, ambientID in
                trace.add("chunk \(chunk.sequence) \(requestID ?? "-") \(ambientID ?? "-")")
            },
            onHealthSnapshot: { snapshot, _, requestID in
                trace.add("health \(snapshot.workoutCount) \(requestID ?? "-")")
            },
            onActivityConfirmation: { confirmation, _ in trace.add("confirmation \(confirmation.isCorrect)") },
            onLocationTracking: { trace.add("location \($0)") },
            onLocationTrackingGuidance: { trace.add("guidance") },
            onStatusChange: { _ in },
            onDataSyncLiveFailure: { _ in }
        )
        if WCSession.isSupported() { WCSession.default.delegate = previousDelegate }
        clearStores()
    }

    override func tearDown() {
        for (defaults, key, value) in saved {
            if let value { defaults.set(value, forKey: key) } else { defaults.removeObject(forKey: key) }
        }
        service = nil
        super.tearDown()
    }

    private func clearStores() {
        for (defaults, key, _) in saved { defaults.removeObject(forKey: key) }
        _ = trace.take()
    }

    private func receive(_ envelope: [String: Any]) -> Outcome {
        shared.removeObject(forKey: Self.contactKey)
        var reply: [String: Any] = [:]
        service.session(WCSession.default, didReceiveMessage: envelope) { reply = $0 }
        return Outcome(
            accepted: reply[TaptionWatchEnvelope.acceptedKey] as? Bool == true,
            calls: trace.take(),
            contact: shared.object(forKey: Self.contactKey) != nil
        )
    }

    private func ignored() -> Outcome { Outcome(accepted: false, calls: [], contact: false) }
    private func taken(_ calls: [String] = [], contact: Bool = false) -> Outcome {
        Outcome(accepted: true, calls: calls, contact: contact)
    }

    private func summaryData() throws -> Data {
        try JSONEncoder().encode(TaptionWatchSensorSummary(
            sessionID: sessionID, sequence: 7, workoutKind: .walking,
            linkedPlanID: nil, linkedPlanTitle: nil, linkedCategoryID: nil,
            startedAt: date, endedAt: date.addingTimeInterval(60), isFinal: false,
            accelerometerSampleCount: 50, accelerometerAverageG: nil, peakAccelerationG: nil,
            gyroscopeSampleCount: 0, gyroscopeAverageRadiansPerSecond: nil,
            peakRotationRateRadiansPerSecond: nil, gravity: nil, userAccelerationG: nil,
            rotationRateRadiansPerSecond: nil, attitudeRadians: nil, relativeAltitudeMeters: nil,
            pressureKilopascals: nil, stepCount: nil, distanceMeters: nil, floorsAscended: nil,
            floorsDescended: nil, latestHeartRate: nil, averageHeartRate: nil, maximumHeartRate: nil,
            activeEnergyKilocalories: nil, routePoints: nil, behavior: nil,
            isAmbient: true, ambientWindowStart: nil, ambientRevision: nil
        ))
    }

    private func chunkData() throws -> Data {
        try JSONEncoder().encode(TaptionWatchAccelerationChunk(
            sessionID: sessionID, sequence: 3, startedAt: date, endedAt: date.addingTimeInterval(10), samples: []
        ))
    }

    private func healthData() throws -> Data {
        try JSONEncoder().encode(TaptionWatchHealthSnapshot(
            capturedAt: date, dayStart: date.addingTimeInterval(-3_600), workoutCount: 2, source: "test"
        ))
    }

    private func confirmationData() throws -> Data {
        try JSONEncoder().encode(TaptionWatchActivityConfirmation(
            observedStartedAt: date, observedEndedAt: date.addingTimeInterval(60), isCorrect: true
        ))
    }

    func testEmptyAndUnknownEnvelopesAreIgnored() {
        XCTAssertEqual(receive([:]), ignored())
        XCTAssertEqual(receive(["unknown": true]), ignored())
        XCTAssertEqual(receive([TaptionWatchEnvelope.commandKey: Data("x".utf8)]), ignored())
    }

    func testRefreshAndFlagKeys() {
        XCTAssertEqual(receive([TaptionWatchEnvelope.refreshRequestKey: true]), taken())
        XCTAssertEqual(receive([TaptionWatchEnvelope.refreshRequestKey: false]), ignored())
        XCTAssertEqual(receive([TaptionWatchEnvelope.locationTrackingKey: true]), taken(["location true"]))
        XCTAssertEqual(receive([TaptionWatchEnvelope.locationTrackingKey: false]), taken(["location false"]))
        XCTAssertEqual(receive([TaptionWatchEnvelope.locationTrackingGuidanceKey: true]), taken(["guidance"]))
        XCTAssertEqual(receive([TaptionWatchEnvelope.locationTrackingGuidanceKey: false]), ignored())
    }

    func testPurgeAcknowledgementNeedsRequestID() {
        XCTAssertEqual(receive([TaptionWatchEnvelope.purgeAcknowledgedKey: true]), ignored())
        XCTAssertEqual(receive([
            TaptionWatchEnvelope.purgeAcknowledgedKey: false,
            TaptionWatchEnvelope.purgeRequestIDKey: "p",
        ]), taken())
    }

    func testLaunchReportIsSavedWithinLimit() {
        let key = TaptionWatchEnvelope.launchDiagnosticsKey
        let tooLong = String(repeating: "a", count: TaptionWatchEnvelope.diagnosticsMaximumBytes + 1)
        XCTAssertEqual(receive([key: tooLong]), ignored())
        XCTAssertNil(WatchLaunchReportStore.read())
        // 빈 보고도 받은 것으로 치지만 저장하지는 않는다.
        XCTAssertEqual(receive([key: ""]), taken())
        XCTAssertNil(WatchLaunchReportStore.read())
        XCTAssertEqual(receive([key: "launch ok"]), taken())
        XCTAssertEqual(WatchLaunchReportStore.read()?.report, "launch ok")
    }

    func testDiagnosticsLogIsSavedWithinLimit() {
        let key = TaptionWatchEnvelope.diagnosticsLogKey
        let tooLong = String(repeating: "a", count: TaptionWatchEnvelope.diagnosticsMaximumBytes + 1)
        XCTAssertEqual(receive([key: ""]), ignored())
        XCTAssertEqual(receive([key: tooLong]), ignored())
        XCTAssertNil(WatchDiagnosticsLogStore.read())
        XCTAssertEqual(receive([key: "log ok"]), taken())
        XCTAssertEqual(WatchDiagnosticsLogStore.read(), "log ok")
    }

    func testMeasurementsCallHandlerAndRecordContact() throws {
        let request = TaptionWatchEnvelope.dataSyncRequestIDKey
        let ambient = TaptionWatchEnvelope.ambientDeliveryIDKey
        XCTAssertEqual(
            receive([TaptionWatchEnvelope.sensorSummaryKey: try summaryData(), request: "r", ambient: "a"]),
            taken(["summary 7 r a"], contact: true)
        )
        XCTAssertEqual(
            receive([TaptionWatchEnvelope.accelerationChunkKey: try chunkData()]),
            taken(["chunk 3 - -"], contact: true)
        )
        XCTAssertEqual(
            receive([TaptionWatchEnvelope.healthSnapshotKey: try healthData(), request: "r"]),
            taken(["health 2 r"], contact: true)
        )
    }

    func testBrokenOrOversizedMeasurementsAreIgnored() {
        let limits = [
            (TaptionWatchEnvelope.sensorSummaryKey, TaptionWatchEnvelope.sensorSummaryMaximumBytes),
            (TaptionWatchEnvelope.accelerationChunkKey, TaptionWatchEnvelope.accelerationChunkMaximumBytes),
            (TaptionWatchEnvelope.healthSnapshotKey, TaptionWatchEnvelope.healthSnapshotMaximumBytes),
            (TaptionWatchEnvelope.activityConfirmationKey, TaptionWatchEnvelope.confirmationMaximumBytes),
        ]
        for (key, limit) in limits {
            XCTAssertEqual(receive([key: Data("{".utf8)]), ignored(), key)
            XCTAssertEqual(receive([key: Data(count: limit + 1)]), ignored(), key)
        }
    }

    func testConfirmationIsAppliedOnce() throws {
        let envelope: [String: Any] = [TaptionWatchEnvelope.activityConfirmationKey: try confirmationData()]
        XCTAssertEqual(receive(envelope), taken(["confirmation true"]))
        XCTAssertEqual(receive(envelope), ignored())
    }

    func testEverythingInOneEnvelopeKeepsOrder() throws {
        let envelope: [String: Any] = [
            TaptionWatchEnvelope.locationTrackingGuidanceKey: true,
            TaptionWatchEnvelope.locationTrackingKey: true,
            TaptionWatchEnvelope.activityConfirmationKey: try confirmationData(),
            TaptionWatchEnvelope.healthSnapshotKey: try healthData(),
            TaptionWatchEnvelope.accelerationChunkKey: try chunkData(),
            TaptionWatchEnvelope.sensorSummaryKey: try summaryData(),
            TaptionWatchEnvelope.launchDiagnosticsKey: "launch ok",
            TaptionWatchEnvelope.diagnosticsLogKey: "log ok",
        ]
        XCTAssertEqual(receive(envelope), taken(
            ["summary 7 - -", "chunk 3 - -", "health 2 -", "confirmation true", "location true", "guidance"],
            contact: true
        ))
        XCTAssertEqual(WatchLaunchReportStore.read()?.report, "launch ok")
        XCTAssertEqual(WatchDiagnosticsLogStore.read(), "log ok")
    }

    func testBrokenMeasurementDoesNotBlockTheOthers() throws {
        XCTAssertEqual(
            receive([
                TaptionWatchEnvelope.sensorSummaryKey: Data("{".utf8),
                TaptionWatchEnvelope.healthSnapshotKey: try healthData(),
            ]),
            taken(["health 2 -"], contact: true)
        )
    }

    func testUserInfoDeliveryRunsTheSameHandlers() throws {
        service.session(WCSession.default, didReceiveUserInfo: [
            TaptionWatchEnvelope.healthSnapshotKey: try healthData(),
        ])
        XCTAssertEqual(trace.take(), ["health 2 -"])
        service.session(WCSession.default, didReceiveMessage: [TaptionWatchEnvelope.locationTrackingKey: true])
        XCTAssertEqual(trace.take(), ["location true"])
    }
}
