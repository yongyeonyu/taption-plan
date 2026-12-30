@preconcurrency import ActivityKit
import EventKit
import SwiftUI
import UIKit

/// 부모가 셸 값을 다시 만들어도 같은 화면에서는 시작 읽기와 서비스 등록을 반복하지 않는다.
@MainActor
private final class AppShellOwner: ObservableObject {
    let model = AppModel(startsCommerceLocked: true, beginsStartupReadAhead: true)
    let proAccess = TaptionProAccessController(readsTrialRecordNow: TaptionCommercePolicy.gatesAppAccess)
}

struct AppShellView: View {
    @StateObject private var owner = AppShellOwner()
    private var model: AppModel { owner.model }
    private var proAccess: TaptionProAccessController { owner.proAccess }

    private static let liveActivityTicker = Timer.publish(every: 30, on: .main, in: .common).autoconnect() // body마다 새로 만들지 않는다(PRF1101A01)

    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(
        AppLanguagePreference.sharedDefaultsKey,
        store: AppLanguageStorage.shared
    ) private var languageRawValue = AppLanguagePreference.current.rawValue
    /// 테마를 바꾸면 화면을 새로 그려 모든 색을 다시 읽는다(UIX1101A04).
    @AppStorage(TaptionUITheme.storageKey) private var uiThemeRaw = TaptionUITheme.classic.rawValue
    private let sensorLiveActivityController =
        SensorCollectionLiveActivityController.shared
    @State private var isSecurityStateReady = false
    @State private var hasCompletedInitialProRefresh = false
    @State private var hasCompletedInitialMapShellPreparation = false
    /// 전체 로딩이 너무 오래 걸리면 시간 제한 후 홈을 연다.
    @State private var launchTimeoutPassed = false
    /// 오늘 경로(하루 데이터)를 기다리는 유예가 지났다. 스플래시를 붙잡지 않는다.
    @State private var mapShellGraceElapsed = false
    @State private var mapShellGraceTask: Task<Void, Never>?
    @State private var hasRenderedInitialDestination = false
    @State private var isInitialLaunchOverlayVisible = true
    /// 시작 막대 값. 33ms마다 바뀌므로 셸 본문이 읽지 않고 막대만 읽는다(PRF1117A01).
    @State private var launchProgress = AppShellLaunchProgress()
    @State private var initialLaunchProgressTarget = 0.0
    @State private var initialLaunchProgressTask: Task<Void, Never>?
    @State private var initialLaunchStartedAt: TimeInterval?
    @State private var launchEnteredBackground = false
    @State private var lockGeneration = 0
    @State private var automaticBiometricAttemptedGeneration: Int?
    @State private var isBiometricAuthenticationInFlight = false
    @State private var biometricPromptInterruptedScene = false
    @State private var isFirstRunTutorialPending = false
    @State private var pendingBYOASettingsOpen = false
    @State private var isBYOASettingsPresented = false

    /// 사슬이 길면 타입 검사가 17초 걸려(ARC1103A01) 세 덩어리로 나눈다. 수식어 순서는 그대로다.
    private var appLifecycleContent: some View {
        appStateObservers(appEventObservers(appRootWithSheets))
    }

    private var appRootWithSheets: some View {
        NavigationStack {
            Group {
                if proAccess.grantsAccess {
                    content
                } else {
                    Color.tpSurface.ignoresSafeArea()
                }
            }
            .id(uiThemeRaw)
            .onAppear {
                markInitialDestinationRendered()
            }
            .toolbar(.hidden, for: .navigationBar)
        }
        .sheet(isPresented: Bindable(model).isPermissionOnboardingPresented) {
            PermissionOnboardingSheet(
                model: model,
                initialFeature: model.permissionOnboardingStartFeature
            )
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $isBYOASettingsPresented) {
            AssistantSettingsView(model: model, language: .current)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .appleWatchInstallPrompt(model: model, isBlocked: isFirstRunTutorialPending || isInitialLaunchOverlayVisible)
        .fullScreenCover(isPresented: firstRunTutorialBinding) {
            FirstRunTutorialView(model: model) { finishFirstRunTutorial() }
                .planScreen(.first_run)
        }
        .background { LedgerWidgetRefresh(model: model) }
        .font(.taption(size: 17))
        .tint(Color.tpPrimaryFill)
        .preferredColorScheme((TaptionUITheme(rawValue: uiThemeRaw) ?? .classic).colorScheme)
    }

    private func appEventObservers(_ content: some View) -> some View {
        content
        .task {
            await performInitialLaunchPreparation()
            TaptionUITheme.follow(mapStyle: model.settings.mapDisplayStyle)
        }
        .onChange(of: model.settings.mapDisplayStyle) { _, style in
            TaptionUITheme.follow(mapStyle: style)
        }
        .onOpenURL { url in
            handleOpenURL(url)
        }
        .onChange(of: isSecurityStateReady) { _, _ in presentPendingBYOASettingsIfReady() }
        .onChange(of: isInitialLaunchOverlayVisible) { _, _ in presentPendingBYOASettingsIfReady() }
        .onChange(of: isFirstRunTutorialPending) { _, _ in presentPendingBYOASettingsIfReady() }
        .onChange(of: model.isPermissionOnboardingPresented) { _, _ in presentPendingBYOASettingsIfReady() }
        .onChange(of: proAccess.grantsAccess) { _, _ in presentPendingBYOASettingsIfReady() }
        .onChange(of: model.isAppLocked) { _, locked in
            if locked { isBYOASettingsPresented = false }
            else { presentPendingBYOASettingsIfReady() }
        }
        .onReceive(
            NotificationCenter.default.publisher(
                for: .taptionPlanOpenNotificationPlan
            )
        ) { notification in
            handlePlanNotification(notification)
        }
        .onReceive(
            NotificationCenter.default.publisher(
                for: UIApplication.didReceiveMemoryWarningNotification
            )
        ) { _ in
            model.handleMemoryPressure()
        }
        .onReceive(
            NotificationCenter.default.publisher(for: .EKEventStoreChanged)
        ) { _ in
            model.scheduleCalendarStoreRefresh(forceWide: true)
        }
        .onChange(of: scenePhase) { _, phase in
            handleScenePhaseChange(phase)
            presentPendingBYOASettingsIfReady()
        }
    }

    private func appStateObservers(_ content: some View) -> some View {
        content
        .onChange(of: proAccess.state) { _, _ in
            dismissInitialLaunchOverlayIfReady()
        }
        .onChange(of: proAccess.grantsAccess) { _, grantsAccess in
            Task { @MainActor in
                if grantsAccess {
                    await model.sceneBecameActive()
                    scheduleDeferredSensorActivation()
                } else {
                    await model.suspendForCommerceLock()
                }
                await reconcileSensorLiveActivity()
            }
        }
        .onChange(of: model.isBootstrapped) { _, _ in
            recordLaunchGate("bootstrapped")
            advanceInitialLaunchProgress(to: 0.86)
            dismissInitialLaunchOverlayIfReady()
        }
        .onChange(of: model.hasPreparedStartupSettings) { _, _ in
            recordLaunchGate("startup_settings")
            advanceInitialLaunchProgress(to: 0.86)
            dismissInitialLaunchOverlayIfReady()
        }
        .onChange(of: isSecurityStateReady) { _, _ in
            recordLaunchGate("security_state")
            dismissInitialLaunchOverlayIfReady()
        }
        .onChange(of: model.sensorCollectionSessionState) { _, _ in
            Task { await reconcileSensorLiveActivity() }
        }
        .onChange(of: model.sensorCollectionSessionID) { _, _ in
            Task { await reconcileSensorLiveActivity() }
        }
        .onChange(of: model.snapshotSavedAt) { _, _ in
            Task { await reconcileSensorLiveActivity() }
        }
        .onReceive(Self.liveActivityTicker) { _ in
            guard scenePhase == .active else { return }
            Task { await reconcileSensorLiveActivity() }
        }
        .onChange(of: model.lastSensorSavedAt) { _, _ in
            Task { await reconcileSensorLiveActivity() }
        }
        .onChange(of: model.settings.gpsLoggingPreferences) { _, _ in
            Task { await reconcileSensorLiveActivity() }
        }
        .onChange(of: requiredPermissionGate.sensorCollectionReady) { _, ready in
            guard ready else { return }
            Task {
                await activateRequiredSensorsIfReady()
                await reconcileSensorLiveActivity()
            }
        }
    }

    var body: some View {
        ZStack {
            appLifecycleContent
                .accessibilityHidden(shouldHidePrimaryContent)
            securityOverlay
            initialLaunchOverlay
            lockWindow
        }
        .alert(
            MapHomeLanguage.current.text("확인해 주세요", "Please check"),
            isPresented: userFacingErrorBinding
        ) {
            Button(MapHomeLanguage.current.text("확인", "OK")) { model.clearError() }
        } message: {
            userFacingErrorMessage
        }
        .overlay(alignment: .bottom) {
            if let id = model.undoNoticeID, !model.isAppLocked, scenePhase == .active, !isInitialLaunchOverlayVisible {
                HStack {
                    Text(MapHomeLanguage.current.text("변경을 저장했어요", "Change saved"))
                    Button(MapHomeLanguage.current.text("되돌리기", "Undo")) { model.undoOfferedEdit(id) }
                        .buttonStyle(.borderedProminent)
                }
                .padding(10)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
                .padding(.bottom, 60)
                .task(id: id) {
                    do { try await Task.sleep(for: .seconds(UIAccessibility.isVoiceOverRunning ? 12 : 5)) }
                    catch { return }
                    if model.undoNoticeID == id { model.undoNoticeID = nil }
                }
                .onDisappear { if model.undoNoticeID == id { model.undoNoticeID = nil } }
            }
        }
        .overlay(alignment: .top) {
            floorCalibrationNotice
        }
        .animation(
            .easeInOut(duration: 0.25),
            value: model.floorCalibrationNotice
        )
        .id(languageRawValue).environment(\.locale, appLocale) // 언어를 바꾸면 화면을 새로 만들어 바로 반영한다.
    }

    private var appLocale: Locale {
        AppLanguagePreference.resolve(rawValue: languageRawValue).locale
    }

    private var userFacingErrorMessage: some View {
        let message = model.userFacingError ?? ""
        return Text(
            AppLanguagePreference.localized(
                message,
                rawPreference: languageRawValue
            )
        )
    }

    private var userFacingErrorBinding: Binding<Bool> {
        Binding<Bool>(
            get: { model.userFacingError != nil },
            set: { isPresented in
                if !isPresented {
                    model.clearError()
                }
            }
        )
    }

    private var shouldHideAppSnapshot: Bool {
        guard scenePhase != .active else { return false }
        let settings = model.securityStatus.settings
        return settings.lockOnForeground || settings.lockOnLaunch
    }

    private var shouldHidePrimaryContent: Bool {
        isInitialLaunchOverlayVisible
            || !isSecurityStateReady
            || model.isAppLocked
            || !proAccess.grantsAccess
            || shouldHideAppSnapshot
    }

    private var requiredPermissionGate: RequiredPermissionGate {
        model.requiredPermissionGate(
            liveActivitiesEnabled:
                ActivityAuthorizationInfo().areActivitiesEnabled
        )
    }

    private var initialLaunchReady: Bool {
        AppShellInitialLaunchGate.isReady(
            hasCompletedInitialProRefresh: hasCompletedInitialProRefresh,
            isSecurityStateReady: isSecurityStateReady,
            hasRenderedInitialDestination: hasRenderedInitialDestination,
            hasCompletedInitialMapShellPreparation:
                hasCompletedInitialMapShellPreparation,
            mapShellGraceElapsed: mapShellGraceElapsed,
            isBootstrapped: model.isBootstrapped || model.hasStartupDayPreview || launchTimeoutPassed,
            grantsAccess: proAccess.grantsAccess
        )
    }

    /// 지도 첫 화면이 오늘 경로를 다 읽을 때까지 스플래시를 붙잡지 않는다.
    /// 앱을 쓸 수 있는 상태는 갖춰졌는데 지도만 경로를 더 읽는 중이면, 0.6초 뒤
    /// 스플래시를 걷고 경로는 그 위에 채운다(대표 요청: 시작 로딩 최적화).
    private func scheduleMapShellGraceIfNeeded() {
        guard mapShellGraceTask == nil, isInitialLaunchOverlayVisible,
              !hasCompletedInitialMapShellPreparation, hasCompletedInitialProRefresh,
              isSecurityStateReady, hasRenderedInitialDestination,
              model.isBootstrapped, proAccess.grantsAccess else { return }
        mapShellGraceTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled, isInitialLaunchOverlayVisible, !hasCompletedInitialMapShellPreparation else { return }
            mapShellGraceElapsed = true
            recordLaunchGate("map_shell_grace")
            dismissInitialLaunchOverlayIfReady()
        }
    }

    private func advanceInitialLaunchProgress(to target: Double) {
        let target = min(max(target, 0), 1)
        guard target > initialLaunchProgressTarget else { return }
        initialLaunchProgressTarget = target
        startInitialLaunchProgressTicker()
    }

    private func startInitialLaunchProgressTicker() {
        guard initialLaunchProgressTask == nil else { return }
        initialLaunchProgressTask = Task { @MainActor in
            defer { initialLaunchProgressTask = nil }
            while !Task.isCancelled {
                // 목표에 닿았는데 준비가 안 끝났으면 조금씩 계속 간다(예전에는 0.86에서 얼어붙었다).
                // 천장은 적재 전 0.90, 적재 뒤 0.97 — 읽는 내내 97%에 있으면 멈춘 것처럼 보인다.
                let goal = AppShellInitialLaunchProgressMath.goal(
                    current: launchProgress.value,
                    target: initialLaunchProgressTarget,
                    bootstrapped: model.isBootstrapped
                )
                let next = AppShellInitialLaunchProgressMath.next(
                    current: launchProgress.value,
                    target: goal
                )
                // 움직임은 막대가 스스로 건다(PRF1210A05). 여기서 `withAnimation`으로 싸면 그때 밀려 있던 지도 홈의
                // 갱신까지 같은 움직임 안에서 처리돼 시작 구간의 본 스레드 일이 늘었다.
                if next != launchProgress.value { launchProgress.value = next }
                if launchProgress.value >= 1 { break }
                try? await Task.sleep(for: .milliseconds(33))
            }
        }
    }

    private func markInitialDestinationRendered() {
        guard !hasRenderedInitialDestination else { return }
        hasRenderedInitialDestination = true
        recordLaunchGate("destination_rendered")
        // PHG1208A01: 콜드 스타트로 첫 화면이 그려진 때 한 번(백그라운드 복귀에는 보내지 않는다).
        // RVQ1208A02: 앱을 누른 때(프로세스 시작)부터 잰다. 예전 값은 시작 준비 뒤부터라 0~13ms로만 찍혔다.
        PlanAnalytics.appOpen(launchMS: PlanAnalytics.sinceProcessStartMS())
        PlanMainHangWatch.start()
        PlanAnalytics.screen(.schedule)
        advanceInitialLaunchProgress(to: 0.36)
        dismissInitialLaunchOverlayIfReady()
    }

    /// 시작 게이트가 하나씩 열릴 때마다 걸린 시간을 남긴다(자세한 설명은 `AppShellLaunchGateRecorder`).
    private func recordLaunchGate(_ gate: String) {
        AppShellLaunchGateRecorder.record(gate, startedAt: initialLaunchStartedAt)
    }

    static func launchBucket(_ ms: Int) -> String {
        switch ms {
        case ..<2_000: "0-1999"
        case ..<4_000: "2000-3999"
        case ..<8_000: "4000-7999"
        default: "8000+"
        }
    }

    private func dismissInitialLaunchOverlayIfReady() {
        // 아직 안 걷혔으면, 오늘 경로를 기다리느라 스플래시에 갇히지 않도록
        // 짧은 유예를 걸어 둔다(아래).
        scheduleMapShellGraceIfNeeded()
        guard isInitialLaunchOverlayVisible, initialLaunchReady, !launchProgress.hasDismissedOverlay else { return }
        launchProgress.hasDismissedOverlay = true
        initialLaunchProgressTask?.cancel()
        mapShellGraceTask?.cancel()
        #if DEBUG || BENCH
        MapHomePerfBench.stage("overlay_dismissed")
        #endif
        initialLaunchProgressTarget = 1
        withAnimation(.easeOut(duration: 0.18)) {
            launchProgress.value = 1
            isInitialLaunchOverlayVisible = false
        }
        // 권한 시트는 스플래시가 걷힌 뒤에 띄운다. 시작 화면 뒤에서 이벤트킷·건강
        // 권한을 읽고 시트를 올리면 메인 스레드를 먼저 잡아 지도 첫 화면이 늦어진다.
        scheduleDeferredPermissionPreparation()
        // 백그라운드 기동이나 사전 실행 시간은 로딩 화면을 기다린 시간에 포함하지 않는다.
        let processMS = PlanAnalytics.sinceProcessStartMS()
        if let initialLaunchStartedAt {
            // 셸 과제 전의 프로세스 초기화 비용도 실기기 로그에서 구분한다.
            let elapsed = ProcessInfo.processInfo.systemUptime - initialLaunchStartedAt
            let ms = Int(elapsed * 1_000)
            let foreground = !launchEnteredBackground && UIApplication.shared.applicationState != .background
            if foreground {
                PlanAnalytics.perf("launch_ready", milliseconds: ms, valueBucket: Self.launchBucket(ms))
            }
            var fields = ["duration_ms": String(ms), "foreground": String(foreground)]
            if let processMS { fields["process_ms"] = String(processMS) }
            TaptionDiagnosticsLog.record("initial_launch_ready", fields: fields)
        }
    }

    /// 스플래시에 보일 지금 단계. 전체 데이터 → 오늘 경로 순서로 바뀐다.
    private var launchStatusText: String {
        if !model.isBootstrapped {
            return AppLanguagePreference.text(korean: "데이터 불러오는 중…", english: "Loading data…", rawPreference: languageRawValue)
        }
        return AppLanguagePreference.text(korean: "경로 불러오는 중…", english: "Loading routes…", rawPreference: languageRawValue)
    }

    @ViewBuilder
    private var initialLaunchOverlay: some View {
        #if DEBUG || BENCH
        // 전후 비교용: `-benchShellReadsProgress`면 예전처럼 셸 본문이 막대 값을 읽어 틱마다 셸 전체를 다시 계산한다.
        let _ = AppShellLaunchProgress.benchShellReadsProgress ? launchProgress.value : 0
        #endif
        if isInitialLaunchOverlayVisible {
            // LaunchScreen.storyboard와 같게 고정(아이콘 190pt·중심 -70pt·제목 시스템 25pt)해 이어 그릴 때 커지지 않게 한다(UIX1101B03).
            GeometryReader { proxy in
                VStack(spacing: 12) {
                    Image("TaptionSplashIcon").resizable().scaledToFit()
                        .frame(width: 190, height: 190)
                    Text("BOKKI Plan")
                        .font(.taptionFixed(size: 25, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(height: 32)
                        .padding(.top, 10)
                    AppShellLaunchProgressBar(progress: launchProgress, languageRawValue: languageRawValue)
                    Text(launchStatusText)
                        .font(.taptionFixed(size: 13, weight: .medium))
                        .foregroundStyle(.white.opacity(0.85))
                }
                .frame(maxWidth: .infinity)
                .padding(.top, proxy.size.height / 2 - 70 - 95)
            }
            .ignoresSafeArea()
            .background(Color("LaunchBackground").ignoresSafeArea())
            .transition(.opacity)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(
                AppLanguagePreference.text(
                    korean: "BOKKI Plan 불러오는 중",
                    english: "Loading BOKKI Plan",
                    rawPreference: languageRawValue
                )
            )
            .zIndex(10)
        }
    }

    private var lockCover: AppLockCover {
        .resolve(
            isSecurityStateReady: isSecurityStateReady, isAppLocked: model.isAppLocked,
            isLaunchOverlayVisible: isInitialLaunchOverlayVisible,
            grantsAccess: proAccess.grantsAccess, hidesSnapshot: shouldHideAppSnapshot
        )
    }

    /// 잠금 화면은 시트·안내창보다 위에 뜨는 별도 창이다(LCK1204A01). 여기 남는 바탕은 그 창이 뜨기 전 한 장면을 가린다.
    @ViewBuilder
    private var securityOverlay: some View {
        if !isSecurityStateReady || lockCover != .none {
            AppSnapshotCoverView()
        } else if !proAccess.grantsAccess {
            TaptionProAccessView(
                controller: proAccess,
                allowsDismiss: false
            )
        }
    }

    private var lockWindow: some View {
        AppLockWindowPresenter(cover: lockCover) {
            if lockCover == .lock {
                MapHomeAppLockView(
                    model: model,
                    isCheckingInitialState: !isSecurityStateReady,
                    lockGeneration: lockGeneration,
                    languageRawValue: languageRawValue,
                    automaticBiometricAttemptedGeneration: $automaticBiometricAttemptedGeneration,
                    isBiometricAuthenticationInFlight: $isBiometricAuthenticationInFlight
                )
                .font(.taption(size: 17))
                .tint(Color.tpPrimaryFill)
                .environment(\.locale, appLocale)
                .preferredColorScheme((TaptionUITheme(rawValue: uiThemeRaw) ?? .classic).colorScheme)
            } else {
                AppSnapshotCoverView()
            }
        }
        .frame(width: 0, height: 0)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private var floorCalibrationNotice: some View {
        if let notice = model.floorCalibrationNotice {
            Text(
                AppLanguagePreference.localized(
                    notice,
                    rawPreference: languageRawValue
                )
            )
                .font(.taption(size: 14))
                .foregroundStyle(.white)
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(Capsule().fill(Color.tpInk.opacity(0.92)))
                .padding(.top, 6)
                .transition(.move(edge: .top).combined(with: .opacity))
        }
    }

    private func handleScenePhaseChange(_ phase: ScenePhase) {
        if phase == .background && isInitialLaunchOverlayVisible { launchEnteredBackground = true }
        // 시작 순간 화면이 비활성이었으면 튜토리얼 판단을 건너뛰었을 수 있다.
        if phase == .active, !isFirstRunTutorialPending, !isInitialLaunchOverlayVisible,
           proAccess.grantsAccess, FirstRunTutorialStore().defersPermissionPrompts {
            _ = prepareFirstRunTutorial()
        }
        let mustCoverBeforeForeground =
            phase == .active
            && model.securityStatus.settings.lockOnForeground
        if phase == .active, biometricPromptInterruptedScene {
            // Face ID can briefly drive the scene inactive/active while its
            // prompt is finishing. Treat that pair as part of the current
            // unlock generation; otherwise handleForeground() relocks the
            // app immediately after a successful authentication.
            biometricPromptInterruptedScene = false
            isSecurityStateReady = true
            return
        }
        if mustCoverBeforeForeground {
            isSecurityStateReady = false
            lockGeneration &+= 1
            automaticBiometricAttemptedGeneration = nil
        }
        if phase == .inactive, isBiometricAuthenticationInFlight {
            biometricPromptInterruptedScene = true
        }
        Task { @MainActor in
            switch phase {
            case .active:
                TaptionPlanDiagnosticsSession.recordPhase(.active)
                await proAccess.refreshAccess()
                scheduleDeferredStoreKitProductLoad()
                if proAccess.grantsAccess {
                    await model.sceneBecameActive()
                    scheduleDeferredSensorActivation()
                } else {
                    await model.suspendForCommerceLock()
                }
                isSecurityStateReady = true
            case .background:
                TaptionPlanDiagnosticsSession.recordPhase(.background)
                if proAccess.grantsAccess {
                    await model.sceneEnteredBackground()
                } else {
                    await model.suspendForCommerceLock()
                }
            case .inactive:
                TaptionPlanDiagnosticsSession.recordPhase(.inactive)
                if proAccess.grantsAccess {
                    await model.reconcileSensorCollectionLiveActivity(
                        isForeground: true
                    )
                }
            @unknown default:
                break
            }
            await reconcileSensorLiveActivity()
        }
    }

    private func performInitialLaunchPreparation() async {
        // 언어를 바꾸면 `.id`로 화면을 새로 만들어 `.task`가 다시 돈다. 시작 준비는 실행당 한 번이다(REL1128A01 A9).
        guard initialLaunchStartedAt == nil else { return }
        initialLaunchStartedAt = ProcessInfo.processInfo.systemUptime
        launchEnteredBackground = UIApplication.shared.applicationState == .background
        TaptionDiagnosticsLog.record("initial_launch_started", fields: TaptionPlanDiagnosticsSession.launchContextFields())
        recordLaunchGate("launch_task_started")
        model.beginStartupReadAhead()
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 15_000_000_000)
            launchTimeoutPassed = true
            dismissInitialLaunchOverlayIfReady()
        }
        startInitialLaunchProgressTicker()
        advanceInitialLaunchProgress(to: 0.04)
        // 앱을 구매로 잠그지 않는 동안에는 구매 확인을 기다리지 않는다(PRF1210A05). 확인은 그대로 하되 기록 읽기와 나란히 돈다
        // (아이폰 11에서 약 0.17초). 잠그는 판에서는 예전처럼 확인이 끝난 뒤에 넘어간다.
        if TaptionCommercePolicy.gatesAppAccess {
            await proAccess.refreshAccess()
        } else {
            Task { @MainActor in await proAccess.refreshAccess() }
        }
        hasCompletedInitialProRefresh = true
        recordLaunchGate("pro_refresh")
        advanceInitialLaunchProgress(to: 0.18)
        scheduleDeferredStoreKitProductLoad()
        if proAccess.grantsAccess {
            advanceInitialLaunchProgress(to: 0.20)
            await model.sceneBecameActive()
            recordLaunchGate("scene_became_active")
            advanceInitialLaunchProgress(to: 0.86)
            // 권한 준비는 스플래시가 걷힌 뒤로 미룬다(dismissInitialLaunchOverlayIfReady).
        } else {
            advanceInitialLaunchProgress(to: 0.80)
            await model.suspendForCommerceLock()
        }
        if model.isAppLocked {
            lockGeneration &+= 1
            automaticBiometricAttemptedGeneration = nil
        }
        if let planID = TaptionPlanAppDelegate.takePendingPlanID(),
           let url = URL(
                string: "taptionplan://plan/\(planID.uuidString)"
           ) {
            await model.openDeepLink(url)
        }
        advanceInitialLaunchProgress(to: 0.96)
        isSecurityStateReady = true
        advanceInitialLaunchProgress(to: 0.98)
        dismissInitialLaunchOverlayIfReady()
    }

    private func scheduleDeferredPermissionPreparation() {
        Task { @MainActor in
            await Task.yield()
            // 저장해 둔 오늘로 먼저 걷혔으면 기록을 다 읽은 뒤에 판단한다. 빈 기록을 보고 처음 쓰는 사람으로 잘못 보지 않는다.
            if model.hasStartupDayPreview { await model.bootstrapLocalSnapshot() }
            await model.refreshPermissions()
            // 시작 준비 Task가 잡아 둔 뷰 사본의 scenePhase는 실행 직후 값(inactive)에 머물 수 있다.
            // 그러면 앞에서 이미 active가 됐어도 여기서 멈추고 다시 부를 곳이 없다(FUL1118A02). 지금 앱 상태를 읽는다.
            guard UIApplication.shared.applicationState == .active, proAccess.grantsAccess else { return }
            if prepareFirstRunTutorial() { return }
            model.presentPermissionOnboardingIfNeeded()
            await model.requestMissingLocationPermissionAtLaunch()
            await activateRequiredSensorsIfReady()
            await reconcileSensorLiveActivity()
        }
    }

    /// 잠금 화면이나 상점 잠금 위로 올라오지 않는다. 잠금을 풀면 보던 단계에서 다시 뜬다.
    private var firstRunTutorialBinding: Binding<Bool> {
        Binding(
            get: { isFirstRunTutorialPending && !model.isAppLocked && proAccess.grantsAccess },
            set: { _ in }
        )
    }

    /// 튜토리얼을 띄우면 true. 그 동안 권한 시트와 위치 팝업은 나오지 않는다.
    private func prepareFirstRunTutorial() -> Bool {
        guard NSClassFromString("XCTestCase") == nil else { return false }
        let store = FirstRunTutorialStore()
        let snapshot = model.snapshot
        let decision = FirstRunTutorialPolicy.decision(
            outcome: store.outcome,
            savedStep: store.savedStep,
            permissionOnboardingDone: !FirstRunTutorialStore.usesLaunchStore && model.userDefaults.bool(forKey: AppModel.permissionOnboardingKey),
            hasUserData: !FirstRunTutorialStore.usesLaunchStore && (!snapshot.plans.isEmpty
                || !snapshot.actuals.isEmpty
                || !snapshot.places.isEmpty
                || !snapshot.travel.isEmpty
                || model.settings.frequentPlaces.contains { $0.point != nil })
        )
        switch decision {
        case .present(let step):
            let isNewInstall = store.savedStep == nil && step == .welcome
            store.save(step: step)
            isFirstRunTutorialPending = true
            // 새 설치는 카카오 지도를 기본으로(KMP1123A01). 이미 한 번 본 뒤에는 사용자가 고른 지도를 두기.
            let defaults = model.userDefaults
            if let style = MapStyleDefaultPolicy.initialStyle(
                current: model.settings.mapDisplayStyle, kakaoAvailable: KakaoMapAvailability.isAvailable,
                isNewInstall: isNewInstall, alreadyApplied: defaults.bool(forKey: MapStyleDefaultPolicy.appliedKey),
                googleAvailable: GoogleMapAvailability.isAvailable, countryCode: Locale.current.region?.identifier
            ) {
                model.setMapDisplayStyle(style)
            }
            defaults.set(true, forKey: MapStyleDefaultPolicy.appliedKey)
            return true
        case .markExistingUser:
            store.finish(.existingUser)
            return false
        case .none:
            return false
        }
    }

    private func finishFirstRunTutorial() {
        isFirstRunTutorialPending = false
        PlanAnalytics.feature(.first_run, "finished")
        Task { @MainActor in
            await activateRequiredSensorsIfReady()
            await reconcileSensorLiveActivity()
        }
    }

    private func scheduleDeferredStoreKitProductLoad() {
        Task { @MainActor in
            await Task.yield()
            await proAccess.loadProductIfNeeded()
        }
    }

    private func scheduleDeferredSensorActivation() {
        Task { @MainActor in
            await Task.yield()
            guard proAccess.grantsAccess else { return }
            await activateRequiredSensorsIfReady()
        }
    }

    private func reconcileSensorLiveActivity() async {
        guard proAccess.grantsAccess else {
            await sensorLiveActivityController.stop(
                lastSavedAt: model.lastSensorSavedAt,
                collectionKinds: []
            )
            return
        }
        await model.reconcileSensorCollectionLiveActivity(
            isForeground: scenePhase != .background
        )
    }

    private func activateRequiredSensorsIfReady() async {
        guard requiredPermissionGate.sensorCollectionReady else { return }
        await model.activateRequiredSensorCollection()
    }

    /// 위젯·알림·URL이 보낸 링크를 받는다. 지도가 루트 화면이므로 레거시 탭
    /// 스위치와 상관없이 항상 `AppModel`에 넘긴다. 화면을 옮기는 일은
    /// `MapHomeView`가 `pendingMapHomeRoute`를 소비하면서 한다.
    private func handleOpenURL(_ url: URL) {
        if url.scheme == "bokki-byoa-plan", url.host == "registration" {
            let transfer = PlanManagerTransfer.shared
            if transfer.receive(url), !transfer.settingsVisible {
                pendingBYOASettingsOpen = true
                presentPendingBYOASettingsIfReady()
            }
            return
        }
        if PlanBYOAConnectLink.matches(url) {
            pendingBYOASettingsOpen = true
            presentPendingBYOASettingsIfReady()
            return
        }
        Task { @MainActor in
            await model.bootstrap()
            await model.openDeepLink(url)
        }
    }

    private func presentPendingBYOASettingsIfReady() {
        guard pendingBYOASettingsOpen, isSecurityStateReady, !model.isAppLocked,
              proAccess.grantsAccess, !isInitialLaunchOverlayVisible,
              !isFirstRunTutorialPending, !model.isPermissionOnboardingPresented,
              scenePhase == .active else { return }
        pendingBYOASettingsOpen = false
        isBYOASettingsPresented = true
    }

    private func handlePlanNotification(_ notification: Notification) {
        let pendingID = TaptionPlanAppDelegate.takePendingPlanID()
        let planID = pendingID ?? (notification.object as? UUID)
        guard let planID,
              let url = URL(
                string: "taptionplan://plan/\(planID.uuidString)"
              ) else {
            return
        }
        handleOpenURL(url)
    }

    private var content: some View {
        MapHomeView(
            model: model,
            proAccess: proAccess,
            onInitialDataReady: {
                hasCompletedInitialMapShellPreparation = true
                recordLaunchGate("map_shell")
                advanceInitialLaunchProgress(to: 0.98)
                dismissInitialLaunchOverlayIfReady()
            }
        )
        // 처음 실행을 마치고 지도가 처음 보일 때 지도 보는 법을 한 번 띄운다(DRL1213A03).
        .firstOpenTip(.map, isOpen: !isFirstRunTutorialPending && !isInitialLaunchOverlayVisible && !model.isAppLocked)
    }
}

enum PlanBYOAConnectLink {
    static func matches(_ url: URL) -> Bool {
        url.absoluteString == "bokki-byoa-plan://connect"
    }
}

/// 장부 변경으로 앱 전체를 다시 그리지 않도록 관찰 범위를 한정한다.
private struct LedgerWidgetRefresh: View {
    let model: AppModel
    @AppStorage(LedgerWidgetSpending.preference) private var enabled = false

    var body: some View {
        let active = enabled && model.isBootstrapped && !model.isAppLocked
        Color.clear
            .allowsHitTesting(false)
            .task(id: active) {
                if active { await LedgerBook.shared.load() }
                if !Task.isCancelled && active { model.refreshWidgetNow() }
            }
            .onChange(of: active ? LedgerBook.shared.revision : -1) { _, _ in
                if active { model.refreshWidgetNow() }
            }
            .onChange(of: enabled) { _, on in
                if !on {
                    model.publishWidgetPayload(hidesSensitiveContent: model.isAppLocked || TaptionExternalPrivacyStore.isLocked)
                }
            }
    }
}
