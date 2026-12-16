import CoreLocation
import MapKit
import Observation
import OSLog
import SwiftUI
import UIKit
import TaptionPlanCore

extension MapHomeView {
    /// 사슬이 길면 타입 검사가 수십 초 걸려(43초, ARC1103A01) 세 덩어리로 나눈다. 수식어 순서는 그대로다.
    func lifecycleModifiers(_ content: some View) -> some View {
        // 묶음 사이를 `AnyView`로 끊는다(PRF1210A06). 일곱 묶음의 수정자 수백 개가 한 타입으로 겹치면 타입 이름이
        // 겹칠 때마다 길어져, 첫 그리기의 3분의 1(아이폰 11에서 약 0.1초)이 그 타입을 처음 만드는 데 들었다.
        AnyView(lifecycleLiveRouteModifiers(AnyView(lifecycleDataModifiers(AnyView(lifecycleSessionModifiers(content))))))
    }

    func lifecycleSessionModifiers(_ content: some View) -> some View {
        content
        .onAppear {
            #if DEBUG || BENCH
            MapHomePerfBench.stage("map_home_appear")
            #endif
            if scenePhase == .active { restoreInitialMapZoom() }
            prepareRouteProjectionReadings()
            refreshHomeGrowth(at: .now)
        }
        .onChange(of: model.snapshotRevision) { _, _ in
            refreshHomeGrowth(at: .now)
        }
        .onChange(of: model.dayProjectionRevision) { _, _ in
            routeActualIndex = nil
        }
        // 팝업·시트가 열리는 1.2초 동안의 화면 틱을 잰다(ARC1030A07).
        .onChange(of: isDaySummaryPresented) { _, on in MapHomeInteractionMonitor.shared.begin(on ? "popup_day_summary" : "popup_day_summary_close", duration: 1.2) }
        .onChange(of: counterDetail != nil) { _, on in
            if !on { counterDetailSnapshot.clear() }
            MapHomeInteractionMonitor.shared.begin(on ? "popup_counter_detail" : "popup_counter_detail_close", duration: 1.2)
        }
        .onChange(of: isMenuOpen) { _, on in if on { MapHomeInteractionMonitor.shared.begin("popup_menu", duration: 1.2) } }
        .onChange(of: isDateWeekExpanded) { _, on in if on { MapHomeInteractionMonitor.shared.begin("popup_date_strip", duration: 1.2) } }
        .onChange(of: sectionEditSelection != nil) { _, on in if on { MapHomeInteractionMonitor.shared.begin("popup_clip_editor", duration: 1.2) } }
        .onChange(of: playbackZoomModeRaw) { _, raw in
            // 재생 중에 설정을 바꿔도 곧바로 적용한다.
            playbackDriver?.isAdaptiveZoom = MapHomePlaybackZoomMode(rawValue: raw) != .fixed
        }
        .onChange(of: model.isBootstrapped) { _, isReady in
            if isReady { refreshHomeGrowth(at: .now) }
        }
        .onChange(of: model.selectedDate) { _, _ in
            refreshHomeGrowth(at: .now)
        }
        .onChange(of: isTravelDaySelected, initial: true) { _, isOn in
            HwarangTouristLook.isOn = isOn
        }
        .onDisappear {
            routeReadingsPreparationTask?.cancel()
            routeReadingsPreparationTask = nil
            routeReadingsPreparationGeneration.advance()
            lastPreparedRouteReadingsSignature = nil
            currentLocationRequestTask?.cancel()
            currentLocationRequestTask = nil
            initialLocationRequestTask?.cancel()
            initialLocationRequestTask = nil
            mapSearchTask?.cancel()
            mapSearchTask = nil
            expectedRouteRefreshTask?.cancel()
            expectedRouteRefreshTask = nil
            expectedRouteRefreshGeneration &+= 1
            liveRouteProjectionRefreshTask?.cancel()
            liveRouteProjectionRefreshTask = nil
            transitPOIRefreshTask?.cancel()
            transitPOIRefreshTask = nil
            mapSearchCompleter.clear()
            stopDayPlayback(resetProgress: true)
            headingMonitor.stop()
        }
    }

    func lifecycleDataModifiers(_ content: some View) -> some View {
        content
        .task(id: daySourceTaskKey) { await runDaySourceTask() }
        .task(id: routeReadingsTaskKey) {
            #if DEBUG && targetEnvironment(simulator)
            if ProcessInfo.processInfo.arguments.contains("-demoDay") {
                refreshTimeRailSegments()
                return
            }
            #endif
            await runRouteReadingsTask()
        }
        .task(id: tripLegsOnSelectedDay.map(\.routeKey)) { await TravelRouteStore.home.load(legs: tripLegsOnSelectedDay) }
        // 배지만 선택한 분을 읽게 따로 감싼다. 홈 본문이 읽으면 시간을 끌 때 분마다 홈 전체를 다시 그린다(PRF1202A01).
        .overlay(alignment: .bottom) { MapHomeObservingView { tripLegBadge.padding(.bottom, 150) } }
        // 오른쪽 위 통계 상자와 가운데 고양이 말풍선을 가리지 않게, 조금 줄여 화면 왼쪽 가운데보다 아래(사진 띠 위)에 찍는다.
        .overlay(alignment: .leading) {
            MapHomeObservingView {
                tripArrivalStampOverlay.scaleEffect(0.82, anchor: .leading).padding(.leading, 14).offset(y: 105)
            }
        }
        .onChange(
            of: MapHomeRouteReadingsPreparation.latestRouteInputSignature(
                homeLatestReading
            )
        ) { _, _ in
            guard Calendar.autoupdatingCurrent.isDateInToday(
                model.selectedDate
            ) else { return }
            if refreshTransitBoardingCandidatesIfNeeded(
                at: homeLatestReading?.timestamp ?? .now
            ) {
                scheduleTransitPOIRefresh()
            }
            scheduleLiveRouteProjectionRefresh()
            scheduleExpectedRouteRefresh()
        }
        .onChange(of: currentMapLocationReading?.id) { _, _ in
            applyInitialLocationIfAvailable(using: nil)
            guard selectedTimelineMinute == nil,
                  Calendar.autoupdatingCurrent.isDateInToday(model.selectedDate),
                  userTrackingMode.keepsCameraLocked
            else { return }
            focusDisplayedLocation(using: nil)
        }
        .onChange(of: model.settings.frequentPlaces) { _, _ in
            focusMapIfNeeded()
        }
        .onChange(of: model.snapshot.weather) { _, weather in
            cachedWeatherContexts = MapHomeWeatherDisplayCache.merged(
                cached: cachedWeatherContexts,
                incoming: weather
            )
        }
        .onChange(of: model.selectedDate) { _, _ in sidebarNote = nil }
        .onChange(of: model.settings.mapDisplayStyle) { _, _ in
            mapCameraRevision &+= 1
            persistMapDayCache()
        }
        .onChange(of: isNearHomeLand) { _, near in applyAutoLandStyle(near: near) }
        .onChange(of: timeSidebarVisibleDurationMinutes) { _, _ in recordTimelineWindow("zoom") }
        // 잠금 화면 활동 카드에 같은 연봉 글자를 보여 주기 위해 기기 설정에 적어 둔다.
        .onChange(of: salaryLive) { _, _ in
            persistSalaryForLockScreen()
        }
    }
}
