import SwiftUI
import WatchKit
import TaptionPlanCore

@main
struct TaptionPlanWatchApp: App {
    @WKApplicationDelegateAdaptor(WatchAppDelegate.self) private var appDelegate
    @StateObject private var connectivity: WatchConnectivityController
    @StateObject private var workout: WatchWorkoutManager

    init() {
        TaptionPlanSharedContainer.configure(
            provider: FixedTaptionPlanAppGroupProvider(
                identifier: TaptionPlanSharedContainer.defaultAppGroupIdentifier
            )
        )
        TaptionPlanDeviceLocalStorage.excludeFromBackup()
        // 워치 앱은 iPhone 앱과 별도로 업데이트되어 뒤처질 수 있다.
        // 어느 빌드가 실제로 돌고 있는지 기록에 남긴다.
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String
        WatchLaunchDiagnostics.mark("build \(build ?? "unknown")")
        WatchLaunchDiagnostics.mark("app-init-begin")
        let connectivity = WatchConnectivityController()
        let workout = WatchWorkoutManager()
        #if DEBUG && targetEnvironment(simulator)
        if WatchLocalPreview.page != nil {
            connectivity.payload = WatchLocalPreview.payload()
            _connectivity = StateObject(wrappedValue: connectivity)
            _workout = StateObject(wrappedValue: workout)
            return
        }
        #endif
        workout.onSensorSummary = { [weak connectivity] summary in
            connectivity?.sendSensorSummary(summary)
        }
        workout.onAmbientDrain = {
            [weak connectivity] summaries, accelerationChunks in
            guard let connectivity else { return false }
            return await connectivity.sendAmbientDrainAndWait(
                summaries: summaries,
                accelerationChunks: accelerationChunks
            )
        }
        workout.onAccelerationChunk = { [weak connectivity] chunk in
            await connectivity?.sendAccelerationChunkAndWait(chunk)
        }
        workout.onHealthSnapshot = { [weak connectivity] snapshot in
            connectivity?.sendHealthSnapshot(snapshot)
        }
        connectivity.onPayloadChange = { [weak workout] payload in
            Task { @MainActor in
                // 활성화 뒤 첫 값이 오는 때다. 이때 Watch 앱 버전도 iPhone에 알린다.
                WatchAppVersionReporter.report()
                await workout?.applySettings(
                    acceleration: payload.accelerationSettings,
                    dataSyncProfile: payload.dataSyncProfile,
                    commerceLocked: payload.commerceLocked == true
                )
            }
        }
        connectivity.onDataSyncRequest = { [weak connectivity, weak workout] requestID in
            Task { @MainActor in
                guard let workout else {
                    connectivity?.finishDataSyncRequest(requestID)
                    return
                }
                await workout.syncNow(requestID: requestID)
                connectivity?.finishDataSyncRequest(requestID)
            }
        }
        connectivity.onPurgeRequest = { [weak workout] deleteWatchDatabase in
            await workout?.deleteAllLocalData(
                deleteWatchDatabase: deleteWatchDatabase
            ) ?? false
        }
        connectivity.onWorkoutRequest = {
            [weak connectivity, weak workout] request in
            guard let workout else { return }
            Task { @MainActor in
                switch request.action {
                case .start:
                    let linkedPlan = request.linkedPlanID.flatMap { planID in
                        connectivity?.orderedItems.first { $0.id == planID }
                    }
                    _ = await workout.start(
                        kind: request.kind,
                        linkedPlan: linkedPlan,
                        sessionID: request.sessionID
                    )
                case .stop:
                    if workout.isActive {
                        _ = await workout.stop()
                    }
                }
            }
        }
        WatchAppDelegate.onRefresh = { @MainActor [weak connectivity, weak workout] in
            guard let workout else { return }
            // 화면 없이 백그라운드로만 켜지면 첫 화면의 .task가 돌지 않아 설정·대기열이 비어 있다.
            // 여기서 복원하고 설정을 바로 적용한다(WCH1110A01).
            if let connectivity {
                connectivity.prepare()
                if workout.accelerationSettings == nil, let payload = connectivity.payload {
                    await workout.applySettings(
                        acceleration: payload.accelerationSettings,
                        dataSyncProfile: payload.dataSyncProfile,
                        commerceLocked: payload.commerceLocked == true
                    )
                }
            }
            // 수집을 끈 동안에는 백그라운드에서 아무것도 하지 않는다.
            guard workout.accelerationSettings?.isEnabled == true else { return }
            await workout.syncNow(requestID: "background", isBackground: true)
        }
        connectivity.activateConnectivity()
        _connectivity = StateObject(wrappedValue: connectivity)
        _workout = StateObject(wrappedValue: workout)
        WatchLaunchDiagnostics.mark("app-init-end")
    }

    var body: some Scene {
        WindowGroup {
            WatchContentView(workout: workout)
                .environmentObject(connectivity)
                .environmentObject(workout)
        }
    }
}
