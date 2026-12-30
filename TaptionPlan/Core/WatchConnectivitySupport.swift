import Foundation
import TaptionPlanCore
import WatchConnectivity

/// 배경 경로에 먼저 맡긴 메시지만 적용한다. 재연결 전에 보낸 응답은 새 세션을 막지 않는다.
struct WatchLiveDeliveryGate {
    private(set) var generation: UInt = 0
    private var retryAt: TimeInterval = 0

    func ticket(reachable: Bool, now: TimeInterval = ProcessInfo.processInfo.systemUptime) -> UInt? {
        reachable && now >= retryAt ? generation : nil
    }

    mutating func failed(_ error: Error, ticket: UInt, now: TimeInterval = ProcessInfo.processInfo.systemUptime) -> Bool {
        guard let failure = error as? WCError,
              failure.code == .notReachable || failure.code == .transferTimedOut else { return false }
        if ticket == generation { retryAt = now + 15 }
        return true
    }

    mutating func reset() {
        generation &+= 1
        retryAt = 0
    }
}

final class AppleWatchConnectivityService: NSObject, WCSessionDelegate, @unchecked Sendable {
    let encoder = JSONEncoder()
    private let decoder = JSONDecoder()
    private let commandDefaults: UserDefaults
    private let commandDefaultsKey = "TaptionPlan.appliedWatchCommandIDs"
    private let confirmationDefaultsKey =
        "TaptionPlan.appliedWatchConfirmationIDs"
    private let lastContactDefaultsKey = "TaptionPlan.lastWatchDataAt.v2"
    private let watchAppVersionDefaultsKey = "TaptionPlan.watchAppVersion"
    private let lock = NSLock()
    private var liveDelivery = WatchLiveDeliveryGate()
    private var lastAutomaticSyncUptime: TimeInterval?
    private var latestPayloadData: Data?
    private var commandHandler: (@Sendable (TaptionWatchCommand) -> Void)?
    private var sensorSummaryHandler:
        (@Sendable (TaptionWatchSensorSummary, Date, String?, String?) -> Void)?
    private var accelerationChunkHandler:
        (@Sendable (TaptionWatchAccelerationChunk, Date, String?, String?) -> Void)?
    var onAmbientAcknowledgementRequested: (@Sendable (String) -> Void)?
    private var healthSnapshotHandler:
        (@Sendable (TaptionWatchHealthSnapshot, Date, String?) -> Void)?
    /// 워치가 보낸 "맞아요 / 아니에요" 응답. AppModel이 별도로 연결한다.
    private var activityConfirmationHandler:
        (@Sendable (TaptionWatchActivityConfirmation, Date) -> Void)?
    private var locationTrackingHandler: (@Sendable (Bool) -> Void)?
    private var locationTrackingGuidanceHandler: (@Sendable () -> Void)?
    private var statusHandler: (@Sendable (AppleWatchConnectionState) -> Void)?
    private var dataSyncLiveFailureHandler: (@Sendable (String) -> Void)?

    var isWatchPaired: Bool {
        guard WCSession.isSupported() else { return false }
        let session = WCSession.default
        return session.activationState == .activated && session.isPaired
    }

    override init() {
        commandDefaults = UserDefaults(
            suiteName: TaptionPlanSharedContainer.appGroupIdentifier
        ) ?? .standard
        super.init()
    }

    func activate(
            onCommand: @escaping @Sendable (TaptionWatchCommand) -> Void,
            onSensorSummary: @escaping @Sendable (
                TaptionWatchSensorSummary,
                Date,
                String?,
                String?
            ) -> Void,
            onAccelerationChunk: @escaping @Sendable (
                TaptionWatchAccelerationChunk,
                Date,
                String?,
                String?
            ) -> Void = { _, _, _, _ in },
            onHealthSnapshot: @escaping @Sendable (
                TaptionWatchHealthSnapshot,
                Date,
                String?
            ) -> Void = { _, _, _ in },
        onActivityConfirmation: @escaping @Sendable (
            TaptionWatchActivityConfirmation,
            Date
        ) -> Void = { _, _ in },
        onLocationTracking: @escaping @Sendable (Bool) -> Void = { _ in },
        onLocationTrackingGuidance: @escaping @Sendable () -> Void = {},
        onStatusChange: @escaping @Sendable (AppleWatchConnectionState) -> Void,
        onDataSyncLiveFailure: @escaping @Sendable (String) -> Void
    ) {
        commandHandler = onCommand
        sensorSummaryHandler = onSensorSummary
        accelerationChunkHandler = onAccelerationChunk
        healthSnapshotHandler = onHealthSnapshot
        activityConfirmationHandler = onActivityConfirmation
        locationTrackingHandler = onLocationTracking
        locationTrackingGuidanceHandler = onLocationTrackingGuidance
        statusHandler = onStatusChange
        dataSyncLiveFailureHandler = onDataSyncLiveFailure
        guard WCSession.isSupported() else {
            onStatusChange(.unsupported)
            return
        }
        let session = WCSession.default
        session.delegate = self
        session.activate()
        onStatusChange(connectionState(for: session))
    }

    func refreshConnectionState() {
        guard WCSession.isSupported() else {
            statusHandler?(.unsupported)
            return
        }
        let session = WCSession.default
        session.delegate = self
        session.activate()
        statusHandler?(connectionState(for: session))
    }

    func acknowledgeAmbientDelivery(_ id: String) {
        guard id.hasPrefix("summary:") || id.hasPrefix("chunk:") else {
            return
        }
        onAmbientAcknowledgementRequested?(id)
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated else { return }
        let envelope: [String: Any] = [
            TaptionWatchEnvelope.ambientAcknowledgementKey: id,
        ]
        session.transferUserInfo(envelope)
        sendLiveCopy(envelope, session: session, event: "watch_ambient_live_ack_failed")
    }

    @discardableResult
    private func sendLiveCopy(_ message: [String: Any], session: WCSession, event: String,
                              requestID: String? = nil) -> Bool {
        let reachable = session.isReachable
        guard let ticket = lock.withLock({ liveDelivery.ticket(reachable: reachable) }) else { return false }
        session.sendMessage(message, replyHandler: nil) { [weak self] error in
            guard let self else { return }
            let transient = self.lock.withLock { self.liveDelivery.failed(error, ticket: ticket) }
            let failure = error as NSError
            var fields = ["error_code": String(failure.code), "error_domain": failure.domain,
                          "transport": "sendMessage"]
            if let requestID { fields["request_id"] = requestID }
            TaptionDiagnosticsLog.record(event, level: transient ? .notice : .error, fields: fields)
            if let requestID { self.dataSyncLiveFailureHandler?(requestID) }
        }
        return true
    }

    @discardableResult
    func update(payload: TaptionWatchPayload) throws -> Bool {
        let data = try encoder.encode(payload)
        storeLatestPayload(data)
        guard WCSession.isSupported() else { return false }
        let message: [String: Any] = [TaptionWatchEnvelope.payloadKey: data]
        let session = WCSession.default
        let state = connectionState(for: session)
        guard session.activationState == .activated,
              state == .noRecentData
                || state == .background
                || state == .reachable else {
            return false
        }
        try session.updateApplicationContext(message)
        TaptionDiagnosticsLog.record(
            "watch_payload_context_updated",
            fields: ["reachable": String(session.isReachable)]
        )
        sendLiveCopy(message, session: session, event: "watch_payload_message_failed")
        return true
    }

    @discardableResult
    func requestWatchDataSync(requestID requestedRequestID: String? = nil) -> Bool {
        let logger = TaptionPlanDiagnosticsLogger.shared
        let requestID = requestedRequestID ?? UUID().uuidString
        guard WCSession.isSupported() else {
            logger.record(
                "watch_data_sync_skipped",
                level: .notice,
                fields: [
                    "request_id": requestID,
                    "reason": "unsupported",
                ]
            )
            return false
        }
        let session = WCSession.default
        func statusFields(reason: String) -> [String: String] {
            [
                "request_id": requestID,
                "reason": reason,
                "activation_state": String(session.activationState.rawValue),
                "paired": String(session.isPaired),
                "watch_app_installed": String(session.isWatchAppInstalled),
                "reachable": String(session.isReachable),
                "connection_state": connectionState(for: session).rawValue,
            ]
        }
        guard session.activationState == .activated else {
            logger.record(
                "watch_data_sync_skipped",
                level: .notice,
                fields: statusFields(reason: "inactive")
            )
            return false
        }
        guard session.isPaired else {
            logger.record(
                "watch_data_sync_skipped",
                level: .notice,
                fields: statusFields(reason: "not_paired")
            )
            return false
        }
        guard session.isWatchAppInstalled else {
            logger.record(
                "watch_data_sync_skipped",
                level: .notice,
                fields: statusFields(reason: "watch_app_not_installed")
            )
            return false
        }
        let envelope: [String: Any] = [
            TaptionWatchEnvelope.dataSyncRequestKey: true,
            TaptionWatchEnvelope.dataSyncRequestIDKey: requestID,
        ]
        session.transferUserInfo(envelope)
        let reachable = session.isReachable
        let sentLive = sendLiveCopy(envelope, session: session, event: "watch_data_sync_message_failed", requestID: requestID)
        logger.record(
            "watch_data_sync_requested",
            fields: [
                "request_id": requestID,
                "activation_state": String(session.activationState.rawValue),
                "paired": String(session.isPaired),
                "reliable_transport": "transferUserInfo",
                "reachable": String(reachable),
                "live_transport": sentLive ? "sendMessage" : "none",
                "watch_app_installed": String(session.isWatchAppInstalled),
            ]
        )
        if !sentLive { dataSyncLiveFailureHandler?(requestID) }
        return true
    }

    func requestWatchDataDeletion(
        generation: UInt64,
        requestID: String = UUID().uuidString
    ) async -> Bool {
        let logger = TaptionPlanDiagnosticsLogger.shared
        guard WCSession.isSupported() else { return false }
        let session = WCSession.default
        guard session.activationState == .activated,
              session.isPaired,
              session.isWatchAppInstalled else {
            logger.record(
                "watch_purge_request_rejected",
                level: .notice,
                fields: ["request_id": requestID]
            )
            return false
        }
        let envelope: [String: Any] = [
            TaptionWatchEnvelope.purgeRequestKey: true,
            TaptionWatchEnvelope.purgeRequestIDKey: requestID,
            TaptionWatchEnvelope.purgeGenerationKey: String(generation),
        ]
        session.transferUserInfo(envelope)
        guard session.isReachable else {
            logger.record(
                "watch_purge_queued_without_ack",
                level: .notice,
                fields: ["request_id": requestID]
            )
            return false
        }
        return await withCheckedContinuation { continuation in
            let gate = OneShotReply(continuation)
            session.sendMessage(
                envelope,
                replyHandler: { reply in
                    let acknowledged = reply[
                        TaptionWatchEnvelope.purgeAcknowledgedKey
                    ] as? Bool == true
                    let replyID = reply[
                        TaptionWatchEnvelope.purgeRequestIDKey
                    ] as? String
                    logger.record(
                        "watch_purge_reply_received",
                        fields: [
                            "request_id": requestID,
                            "acknowledged": String(
                                acknowledged && replyID == requestID
                            ),
                        ]
                    )
                    gate.finish(acknowledged && replyID == requestID)
                },
                errorHandler: { error in
                    logger.record(
                        "watch_purge_message_failed",
                        level: .error,
                        fields: TaptionDiagnosticError.fields(for: error)
                            .merging(["request_id": requestID]) {
                                _, new in new
                            }
                    )
                    gate.finish(false)
                }
            )
            DispatchQueue.global(qos: .utility).asyncAfter(
                deadline: .now() + 5
            ) {
                gate.finish(false)
            }
        }
    }

    func watchDataDeletionRequired() -> Bool {
        guard WCSession.isSupported() else { return false }
        let session = WCSession.default
        return session.activationState == .activated
            && session.isPaired
            && session.isWatchAppInstalled
    }

    func clearLocalState() {
        lock.lock()
        latestPayloadData = nil
        liveDelivery.reset()
        lastAutomaticSyncUptime = nil
        lock.unlock()
        commandDefaults.removeObject(forKey: commandDefaultsKey)
        commandDefaults.removeObject(forKey: confirmationDefaultsKey)
        commandDefaults.removeObject(forKey: lastContactDefaultsKey)
        commandDefaults.removeObject(forKey: watchAppVersionDefaultsKey)
        TaptionWatchCommandCapabilityStore.clear()
    }

    func requestWatchDataSyncIfDue() {
        guard AppleWatchLink.isEnabled() else { return }
        let now = ProcessInfo.processInfo.systemUptime
        lock.lock()
        let shouldRequest = AppleWatchAutomaticSyncPolicy.shouldRequest(
            lastRequestUptime: lastAutomaticSyncUptime,
            nowUptime: now
        )
        if shouldRequest {
            lastAutomaticSyncUptime = now
        }
        lock.unlock()
        guard shouldRequest else { return }
        guard !requestWatchDataSync() else { return }
        lock.lock()
        if lastAutomaticSyncUptime == now {
            lastAutomaticSyncUptime = nil
        }
        lock.unlock()
    }

    func requestDiagnosticsLog() async -> String? {
        let cached = WatchDiagnosticsLogStore.read()
        guard WCSession.isSupported() else { return cached }
        let session = WCSession.default
        guard session.activationState == .activated, session.isPaired else {
            return cached
        }
        let request: [String: Any] = [
            TaptionWatchEnvelope.diagnosticsRequestKey: true,
        ]
        session.transferUserInfo(request)
        guard session.isReachable else { return cached }
        return await withCheckedContinuation { continuation in
            let gate = OneShotReply(continuation)
            session.sendMessage(
                request,
                replyHandler: { reply in
                    let report = reply[
                        TaptionWatchEnvelope.diagnosticsLogKey
                    ] as? String
                    if let report, !report.isEmpty {
                        WatchDiagnosticsLogStore.save(report)
                    }
                    gate.finish(report?.isEmpty == false ? report : cached)
                },
                errorHandler: { _ in
                    gate.finish(cached)
                }
            )
            DispatchQueue.global(qos: .utility).asyncAfter(
                deadline: .now() + 2
            ) {
                gate.finish(WatchDiagnosticsLogStore.read() ?? cached)
            }
        }
    }

    var watchAppVersion: TaptionWatchAppVersion? {
        commandDefaults.data(forKey: watchAppVersionDefaultsKey)
            .flatMap { try? JSONDecoder().decode(TaptionWatchAppVersion.self, from: $0) }
    }

    private func storeWatchAppVersion(from context: [String: Any]) {
        guard let version = TaptionWatchAppVersion(context: context),
              let data = try? JSONEncoder().encode(version) else { return }
        commandDefaults.set(data, forKey: watchAppVersionDefaultsKey)
    }

    nonisolated func session(
        _ session: WCSession,
        didReceiveApplicationContext applicationContext: [String: Any]
    ) {
        storeWatchAppVersion(from: applicationContext)
        statusHandler?(connectionState(for: session))
    }

    nonisolated func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: (any Error)?
    ) {
        storeWatchAppVersion(from: session.receivedApplicationContext)
        TaptionDiagnosticsLog.record(
            "watch_connectivity_activation",
            fields: [
                "state": String(activationState.rawValue),
                "error": error == nil ? "false" : "true",
            ]
        )
        statusHandler?(connectionState(for: session))
        if activationState == .activated {
            lock.withLock { liveDelivery.reset() }
            publishLatestPayload()
            requestWatchDataSyncIfDue()
        }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {
        statusHandler?(connectionState(for: session))
    }

    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
        statusHandler?(connectionState(for: session))
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        if session.isReachable { lock.withLock { liveDelivery.reset() } }
        statusHandler?(connectionState(for: session))
        if session.isReachable {
            publishLatestPayload()
            requestWatchDataSyncIfDue()
        }
    }

    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        statusHandler?(connectionState(for: session))
        publishLatestPayload()
        requestWatchDataSyncIfDue()
    }

    nonisolated func session(
        _ session: WCSession,
        didReceiveMessage message: [String: Any]
    ) {
        receiveEnvelope(message, transport: "live_message")
    }

    nonisolated func session(
        _ session: WCSession,
        didReceiveMessage message: [String: Any],
        replyHandler: @escaping ([String: Any]) -> Void
    ) {
        let accepted = receiveEnvelope(message, transport: "live_message_reply")
        var reply: [String: Any] = [
            TaptionWatchEnvelope.acceptedKey: accepted,
        ]
        if message[TaptionWatchEnvelope.refreshRequestKey] as? Bool == true,
           let data = loadLatestPayload() {
            reply[TaptionWatchEnvelope.payloadKey] = data
        }
        replyHandler(reply)
    }

    nonisolated func session(
        _ session: WCSession,
        didReceiveUserInfo userInfo: [String: Any] = [:]
    ) {
        receiveEnvelope(userInfo, transport: "user_info")
    }

    @discardableResult
    private func receiveEnvelope(
        _ envelope: [String: Any],
        transport: String
    ) -> Bool {
        let receivedAt = Date.now
        var accepted = receiveCommand(from: envelope, receivedAt: receivedAt)
        let requestID = envelope[
            TaptionWatchEnvelope.dataSyncRequestIDKey
        ] as? String
        let ambientDeliveryID = envelope[
            TaptionWatchEnvelope.ambientDeliveryIDKey
        ] as? String
        recordEnvelopeReceived(envelope, transport: transport, requestID: requestID)
        // 각 수신 함수는 앞의 결과와 상관없이 모두 부른다(순서도 지킨다).
        if receiveRefreshRequest(envelope) { accepted = true }
        if receiveLaunchReport(envelope) { accepted = true }
        if receiveDiagnosticsLog(envelope) { accepted = true }
        if receivePurgeAcknowledgement(envelope) { accepted = true }
        let measuredDates = [
            receiveSensorSummary(
                envelope, transport: transport, receivedAt: receivedAt,
                requestID: requestID, ambientDeliveryID: ambientDeliveryID
            ),
            receiveAccelerationChunk(
                envelope, transport: transport, receivedAt: receivedAt,
                requestID: requestID, ambientDeliveryID: ambientDeliveryID
            ),
            receiveHealthSnapshot(
                envelope, transport: transport, receivedAt: receivedAt, requestID: requestID
            ),
        ].compactMap { $0 }
        if !measuredDates.isEmpty { accepted = true }
        if receiveActivityConfirmation(envelope, receivedAt: receivedAt) { accepted = true }
        if receiveLocationTracking(envelope) { accepted = true }
        if receiveLocationTrackingGuidance(envelope) { accepted = true }
        if let latestWatchDataAt = measuredDates.max() {
            recordWatchContact(
                measuredAt: latestWatchDataAt,
                receivedAt: receivedAt,
                requestID: requestID
            )
        }
        return accepted
    }

    private func recordEnvelopeReceived(
        _ envelope: [String: Any],
        transport: String,
        requestID: String?
    ) {
        var envelopeFields: [String: String] = [
            "transport": transport,
            "keys": envelope.keys.sorted().joined(separator: ","),
        ]
        if let requestID {
            envelopeFields["request_id"] = requestID
        }
        if let data = envelope[TaptionWatchEnvelope.sensorSummaryKey] as? Data {
            envelopeFields["sensor_bytes"] = String(data.count)
        }
        if let data = envelope[TaptionWatchEnvelope.accelerationChunkKey]
            as? Data {
            envelopeFields["acceleration_bytes"] = String(data.count)
        }
        if let data = envelope[TaptionWatchEnvelope.healthSnapshotKey] as? Data {
            envelopeFields["health_bytes"] = String(data.count)
        }
        TaptionDiagnosticsLog.record(
            "watch_envelope_received",
            fields: envelopeFields
        )
    }

    private func receiveRefreshRequest(_ envelope: [String: Any]) -> Bool {
        guard envelope[TaptionWatchEnvelope.refreshRequestKey] as? Bool == true else {
            return false
        }
        publishLatestPayload()
        return true
    }

    private func receiveLaunchReport(_ envelope: [String: Any]) -> Bool {
        guard let report = envelope[
            TaptionWatchEnvelope.launchDiagnosticsKey
        ] as? String,
              report.utf8.count <= TaptionWatchEnvelope.diagnosticsMaximumBytes else {
            return false
        }
        WatchLaunchReportStore.save(report)
        return true
    }

    private func receiveDiagnosticsLog(_ envelope: [String: Any]) -> Bool {
        guard let report = envelope[
            TaptionWatchEnvelope.diagnosticsLogKey
        ] as? String, !report.isEmpty,
              report.utf8.count <= TaptionWatchEnvelope.diagnosticsMaximumBytes else {
            return false
        }
        WatchDiagnosticsLogStore.save(report)
        TaptionDiagnosticsLog.record(
            "watch_diagnostics_received",
            fields: ["bytes": String(report.utf8.count)]
        )
        return true
    }

    private func receivePurgeAcknowledgement(_ envelope: [String: Any]) -> Bool {
        guard let acknowledged = envelope[
            TaptionWatchEnvelope.purgeAcknowledgedKey
        ] as? Bool,
              let purgeRequestID = envelope[
                  TaptionWatchEnvelope.purgeRequestIDKey
              ] as? String else {
            return false
        }
        TaptionDiagnosticsLog.record(
            "watch_purge_background_ack_received",
            fields: [
                "request_id": purgeRequestID,
                "acknowledged": String(acknowledged),
            ]
        )
        return true
    }

    /// 받았으면 측정 시각을, 없거나 못 읽었으면 nil을 돌려준다(아래 두 수신 함수도 같다).
    private func receiveSensorSummary(
        _ envelope: [String: Any],
        transport: String,
        receivedAt: Date,
        requestID: String?,
        ambientDeliveryID: String?
    ) -> Date? {
        guard let data = envelope[
            TaptionWatchEnvelope.sensorSummaryKey
        ] as? Data else { return nil }
        guard data.count <= TaptionWatchEnvelope.sensorSummaryMaximumBytes else {
            recordOversizedPayload("watch_sensor_summary_decode_failed", bytes: data.count)
            return nil
        }
        do {
            let summary = try decoder.decode(
                TaptionWatchSensorSummary.self,
                from: data
            )
            TaptionDiagnosticsLog.record(
                "watch_sensor_summary_received",
                fields: [
                    "transport": transport,
                    "sequence": String(summary.sequence),
                    "samples": String(summary.accelerometerSampleCount),
                    "final": String(summary.isFinal),
                ].merging(
                    requestID.map { ["request_id": $0] } ?? [:]
                ) { _, new in new }
            )
            // Live and reliable delivery can contain the same summary.
            // Persistence is idempotent, so forwarding both avoids loss.
            sensorSummaryHandler?(
                summary,
                receivedAt,
                requestID,
                ambientDeliveryID
            )
            return summary.endedAt
        } catch {
            TaptionDiagnosticsLog.record(
                "watch_sensor_summary_decode_failed",
                level: .error,
                fields: TaptionDiagnosticError.fields(for: error).merging([
                    "bytes": String(data.count),
                ]) { _, new in new }
            )
            return nil
        }
    }

    private func receiveAccelerationChunk(
        _ envelope: [String: Any],
        transport: String,
        receivedAt: Date,
        requestID: String?,
        ambientDeliveryID: String?
    ) -> Date? {
        guard let data = envelope[
            TaptionWatchEnvelope.accelerationChunkKey
        ] as? Data else { return nil }
        guard data.count <= TaptionWatchEnvelope.accelerationChunkMaximumBytes else {
            recordOversizedPayload("watch_acceleration_chunk_decode_failed", bytes: data.count)
            return nil
        }
        do {
            let chunk = try decoder.decode(
                TaptionWatchAccelerationChunk.self,
                from: data
            )
            TaptionDiagnosticsLog.record(
                "watch_acceleration_chunk_received",
                fields: [
                    "transport": transport,
                    "chunk": chunk.id.uuidString,
                    "samples": String(chunk.samples.count),
                    "sequence": String(chunk.sequence),
                    "final": String(chunk.isFinal),
                ].merging(
                    requestID.map { ["request_id": $0] } ?? [:]
                ) { _, new in new }
            )
            accelerationChunkHandler?(
                chunk,
                receivedAt,
                requestID,
                ambientDeliveryID
            )
            return chunk.endedAt
        } catch {
            TaptionDiagnosticsLog.record(
                "watch_acceleration_chunk_decode_failed",
                level: .error,
                fields: TaptionDiagnosticError.fields(for: error).merging([
                    "bytes": String(data.count),
                ]) { _, new in new }
            )
            return nil
        }
    }

    private func receiveHealthSnapshot(
        _ envelope: [String: Any],
        transport: String,
        receivedAt: Date,
        requestID: String?
    ) -> Date? {
        guard let data = envelope[
            TaptionWatchEnvelope.healthSnapshotKey
        ] as? Data else { return nil }
        guard data.count <= TaptionWatchEnvelope.healthSnapshotMaximumBytes else {
            recordOversizedPayload("watch_health_snapshot_decode_failed", bytes: data.count)
            return nil
        }
        do {
            let snapshot = try decoder.decode(
                TaptionWatchHealthSnapshot.self,
                from: data
            )
            var fields = [
                "transport": transport,
                "workout_count": String(snapshot.workoutCount),
                "captured_at": String(snapshot.capturedAt.timeIntervalSince1970),
            ]
            if let requestID {
                fields["request_id"] = requestID
            }
            TaptionDiagnosticsLog.record(
                "watch_health_snapshot_received",
                fields: fields
            )
            healthSnapshotHandler?(snapshot, receivedAt, requestID)
            return snapshot.capturedAt
        } catch {
            var fields = TaptionDiagnosticError.fields(for: error)
            fields["transport"] = transport
            fields["bytes"] = String(data.count)
            if let requestID {
                fields["request_id"] = requestID
            }
            TaptionDiagnosticsLog.record(
                "watch_health_snapshot_decode_failed",
                level: .error,
                fields: fields
            )
            return nil
        }
    }

    private func recordOversizedPayload(_ event: String, bytes: Int) {
        TaptionDiagnosticsLog.record(
            event,
            level: .error,
            fields: ["reason": "payload_too_large", "bytes": String(bytes)]
        )
    }

    private func receiveActivityConfirmation(
        _ envelope: [String: Any],
        receivedAt: Date
    ) -> Bool {
        guard let data = envelope[
            TaptionWatchEnvelope.activityConfirmationKey
        ] as? Data,
              data.count <= TaptionWatchEnvelope.confirmationMaximumBytes,
              let confirmation = try? decoder.decode(
                  TaptionWatchActivityConfirmation.self,
                  from: data
              ),
              // 확인 응답은 실시간 메시지와 백그라운드 큐로 두 번 도착할 수 있다.
              markAsNew(confirmation.id, key: confirmationDefaultsKey) else {
            return false
        }
        activityConfirmationHandler?(confirmation, receivedAt)
        return true
    }

    private func receiveLocationTracking(_ envelope: [String: Any]) -> Bool {
        guard let enabled = envelope[
            TaptionWatchEnvelope.locationTrackingKey
        ] as? Bool else { return false }
        locationTrackingHandler?(enabled)
        return true
    }

    private func receiveLocationTrackingGuidance(_ envelope: [String: Any]) -> Bool {
        guard envelope[
            TaptionWatchEnvelope.locationTrackingGuidanceKey
        ] as? Bool == true else { return false }
        locationTrackingGuidanceHandler?()
        return true
    }

    private func publishLatestPayload() {
        guard let data = loadLatestPayload(), WCSession.isSupported() else {
            return
        }
        let session = WCSession.default
        let state = connectionState(for: session)
        guard session.activationState == .activated,
              state == .noRecentData
                || state == .background
                || state == .reachable else {
            return
        }
        let message: [String: Any] = [TaptionWatchEnvelope.payloadKey: data]
        do {
            try session.updateApplicationContext(message)
            TaptionDiagnosticsLog.record(
                "watch_payload_republished",
                fields: ["reachable": String(session.isReachable)]
            )
        } catch {
            TaptionDiagnosticsLog.record("watch_payload_republish_failed", level: .error,
                fields: Self.contextErrorFields(error, bytes: data.count))
        }
        sendLiveCopy(message, session: session, event: "watch_payload_message_failed")
    }

    static func contextErrorFields(_ error: Error, bytes: Int? = nil) -> [String: String] {
        let failure = error as NSError
        var fields = ["error_code": String(failure.code), "error_domain": failure.domain]
        if let bytes { fields["payload_bytes"] = String(bytes) }
        return fields
    }

    private func storeLatestPayload(_ data: Data) {
        lock.lock()
        latestPayloadData = data
        lock.unlock()
    }

    private func loadLatestPayload() -> Data? {
        lock.lock()
        defer { lock.unlock() }
        return latestPayloadData
    }

    static let maximumCommandDelay = TaptionWatchCommandCapabilityStore.expiredGrace

    @discardableResult
    private func receiveCommand(
        from envelope: [String: Any],
        receivedAt: Date
    ) -> Bool {
        guard !TaptionExternalPrivacyStore.isLocked,
              let data = envelope[TaptionWatchEnvelope.commandKey] as? Data,
              data.count <= TaptionWatchEnvelope.commandMaximumBytes,
              let command = try? decoder.decode(
                TaptionWatchCommand.self,
                from: data
              ),
              let command = command.retainingData(receivedAt: receivedAt),
              // 워치가 연결 없이 누른 명령은 늦게 도착한다. 누른 시각에 권한이 살아 있었으면 받는다.
              // 너무 오래된 것(7일)은 받지 않는다(WCH1110A01).
              receivedAt.timeIntervalSince(command.requestedAt) <= Self.maximumCommandDelay,
              TaptionWatchCommandCapabilityStore.consume(
                  command,
                  at: min(command.requestedAt, receivedAt)
              ) else {
            return false
        }
        commandHandler?(command)
        return true
    }

    private func markAsNew(_ id: UUID, key storeKey: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        var values = commandDefaults.stringArray(forKey: storeKey) ?? []
        let key = id.uuidString
        guard !values.contains(key) else { return false }
        values.append(key)
        if values.count > 100 {
            values.removeFirst(values.count - 100)
        }
        commandDefaults.set(values, forKey: storeKey)
        return true
    }

    private func connectionState(
        for session: WCSession
    ) -> AppleWatchConnectionState {
        guard WCSession.isSupported() else { return .unsupported }
        guard session.isPaired else { return .notPaired }
        guard session.activationState == .activated else {
            // isWatchAppInstalled is not reliable until WCSession finishes
            // activation. Do not expose that transient false value as an
            // installation failure.
            return .noRecentData
        }
        return AppleWatchConnectionPolicy.state(
            isSupported: WCSession.isSupported(),
            isPaired: session.isPaired,
            isWatchAppInstalled: session.isWatchAppInstalled,
            isReachable: session.isReachable,
            lastContactAt: commandDefaults.object(
                forKey: lastContactDefaultsKey
            ) as? Date
        )
    }

    private func recordWatchContact(
        measuredAt: Date,
        receivedAt: Date,
        requestID: String? = nil
    ) {
        let receivedDataAt = receivedAt
        let dataAt = max(
            commandDefaults.object(forKey: lastContactDefaultsKey) as? Date
                ?? receivedDataAt,
            receivedDataAt
        )
        commandDefaults.set(dataAt, forKey: lastContactDefaultsKey)
        let session = WCSession.default
        let state = connectionState(for: session)
        statusHandler?(state)
        var fields = [
                "state": state.rawValue,
                "installed_flag": String(session.isWatchAppInstalled),
                "reachable": String(session.isReachable),
                "measured_at": String(measuredAt.timeIntervalSince1970),
                "received_at": String(dataAt.timeIntervalSince1970),
        ]
        if let requestID {
            fields["request_id"] = requestID
        }
        TaptionDiagnosticsLog.record(
            "watch_contact_received",
            fields: fields
        )
    }
}
