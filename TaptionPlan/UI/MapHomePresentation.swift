import SwiftUI

/// 홈 화면이 한 번에 하나만 띄우는 시트·패널·알림·말풍선(RFT1125A03, 대표 「하나로 묶어 29개」).
/// 예전에는 `is…Presented` 불리언 29개가 따로 있어 두 개가 동시에 켜질 수 있었다.
/// 이제 `MapHomeView.presentation` 하나가 현재 것을 들고, 새로 켜면 열려 있던 것은 닫힌다.
enum MapHomePresentation: String, CaseIterable, Sendable {
    case calendar
    case daySummary
    case dailyCard
    case transitLocations
    case categoryAdd
    case strideCalibration
    case salarySettings
    case carAudio
    case shortcutsGuide
    case planReality
    case homeMissingAlert
    case dataProtection
    case settingsResetConfirmation
    case calendarConnect
    case mapAttribution
    /// 홈 사용법 한 장과 메뉴 찾기·최근에 연 줄(HUX1116A05).
    case homeGuide
    case alarmSettings
    case recordingOptions
    case playbackVideo
    case unconfirmedReview
    case searchPinMenu
    /// 지도를 길게 눌렀을 때 핀 위에 뜨는 말풍선. 시트가 아니라 겹침 그림이다.
    case longPressMenu
    /// 하단 가운데 AI 단추의 미니 채팅(AIG1122A01 Step 3).
    case aiChat
    case ledgerReview
    case placeBook
    case passport
    case locationAlwaysPrompt
    /// 메뉴 → AI 비서 화면과 명령 반영 알림(AIR1110A01·TRP1110A07).
    case assistant
    /// 여행 모드 화면(TVB1112A01): 지구본과 여행 목록, 여행별 화면.
    case travelHome

    /// 넓은 화면에서 왼쪽 패널로 뜨는 셋. 서로 바꿀 때 기다리지 않는다.
    var isWidePanel: Bool {
        switch self {
        case .calendar, .daySummary, .dailyCard: true
        default: false
        }
    }

    /// 사진 링(반달)을 가리는지. 예전 `isPhotoRingCovered`의 패널·시트 줄과 같은 목록이다.
    var coversPhotoRing: Bool {
        switch self {
        case .calendar, .daySummary, .dailyCard,
             .recordingOptions, .playbackVideo, .carAudio, .salarySettings, .strideCalibration,
             .transitLocations, .searchPinMenu, .alarmSettings, .mapAttribution, .placeBook,
             .calendarConnect, .dataProtection, .categoryAdd, .unconfirmedReview:
            true
        default:
            false
        }
    }

    /// 한 화면에서 다른 화면으로 바로 바꾸면 SwiftUI가 뒤 것을 놓칠 수 있다. 말풍선과 넓은 패널끼리를 뺀 바꿈은 닫힌 뒤에 연다.
    static func needsSettle(from old: MapHomePresentation, to new: MapHomePresentation) -> Bool {
        if old == new || old == .longPressMenu || new == .longPressMenu { return false }
        return !(old.isWidePanel && new.isWidePanel)
    }

    /// 닫힘이 끝나기를 기다리는 시간. 녹화 옵션 → 영상 시트가 쓰던 값과 같다.
    static let settleNanoseconds: UInt64 = 450_000_000
}

extension MapHomeView {
    /// `presentation`을 `new`로 바꾼다. 다른 것이 열려 있으면 먼저 닫고 기다린 뒤 연다.
    func present(_ new: MapHomePresentation) {
        guard let old = presentation, MapHomePresentation.needsSettle(from: old, to: new) else {
            presentation = new
            return
        }
        presentation = nil
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: MapHomePresentation.settleNanoseconds)
            if presentation == nil { presentation = new }
        }
    }

    /// `new`가 열려 있을 때만 닫는다. 다른 것이 열려 있으면 건드리지 않는다.
    func dismiss(_ new: MapHomePresentation) {
        if presentation == new { presentation = nil }
    }

    func isPresenting(_ kind: MapHomePresentation) -> Bool { presentation == kind }

    func setPresenting(_ kind: MapHomePresentation, _ on: Bool) {
        if on { present(kind) } else { dismiss(kind) }
    }

    /// `.sheet(isPresented:)` 같은 곳에 넘기는 묶음. 켜기는 `present`, 끄기는 `dismiss`를 거친다.
    func presentationBinding(_ kind: MapHomePresentation) -> Binding<Bool> {
        Binding(
            get: { presentation == kind },
            set: { on in
                if on { presentation = kind } else if presentation == kind { presentation = nil }
            }
        )
    }

    var isPhotoRingCoveredByPresentation: Bool { presentation?.coversPhotoRing ?? false }

    var isCalendarPresented: Bool { get { isPresenting(.calendar) } nonmutating set { setPresenting(.calendar, newValue) } }
    var isDaySummaryPresented: Bool { get { isPresenting(.daySummary) } nonmutating set { setPresenting(.daySummary, newValue) } }
    var isDailyCardPresented: Bool { get { isPresenting(.dailyCard) } nonmutating set { setPresenting(.dailyCard, newValue) } }
    var isTransitLocationsPresented: Bool { get { isPresenting(.transitLocations) } nonmutating set { setPresenting(.transitLocations, newValue) } }
    var isCategoryAddPresented: Bool { get { isPresenting(.categoryAdd) } nonmutating set { setPresenting(.categoryAdd, newValue) } }
    var isStrideCalibrationPresented: Bool { get { isPresenting(.strideCalibration) } nonmutating set { setPresenting(.strideCalibration, newValue) } }
    var isSalarySettingsPresented: Bool { get { isPresenting(.salarySettings) } nonmutating set { setPresenting(.salarySettings, newValue) } }
    var isCarAudioSheetPresented: Bool { get { isPresenting(.carAudio) } nonmutating set { setPresenting(.carAudio, newValue) } }
    var isShortcutsGuidePresented: Bool { get { isPresenting(.shortcutsGuide) } nonmutating set { setPresenting(.shortcutsGuide, newValue) } }
    var isPlanRealityPresented: Bool { get { isPresenting(.planReality) } nonmutating set { setPresenting(.planReality, newValue) } }
    var isHomeMissingAlertPresented: Bool { get { isPresenting(.homeMissingAlert) } nonmutating set { setPresenting(.homeMissingAlert, newValue) } }
    var isDataProtectionPresented: Bool { get { isPresenting(.dataProtection) } nonmutating set { setPresenting(.dataProtection, newValue) } }
    var isSettingsResetConfirmationPresented: Bool { get { isPresenting(.settingsResetConfirmation) } nonmutating set { setPresenting(.settingsResetConfirmation, newValue) } }
    var isCalendarConnectPresented: Bool { get { isPresenting(.calendarConnect) } nonmutating set { setPresenting(.calendarConnect, newValue) } }
    var isMapAttributionPresented: Bool { get { isPresenting(.mapAttribution) } nonmutating set { setPresenting(.mapAttribution, newValue) } }
    var isHomeGuidePresented: Bool { get { isPresenting(.homeGuide) } nonmutating set { setPresenting(.homeGuide, newValue) } }
    var isAlarmSettingsPresented: Bool { get { isPresenting(.alarmSettings) } nonmutating set { setPresenting(.alarmSettings, newValue) } }
    var isRecordingOptionsPresented: Bool { get { isPresenting(.recordingOptions) } nonmutating set { setPresenting(.recordingOptions, newValue) } }
    var isPlaybackVideoPresented: Bool { get { isPresenting(.playbackVideo) } nonmutating set { setPresenting(.playbackVideo, newValue) } }
    var isUnconfirmedReviewPresented: Bool { get { isPresenting(.unconfirmedReview) } nonmutating set { setPresenting(.unconfirmedReview, newValue) } }
    var isSearchPinMenuPresented: Bool { get { isPresenting(.searchPinMenu) } nonmutating set { setPresenting(.searchPinMenu, newValue) } }
    var isLongPressMenuPresented: Bool { get { isPresenting(.longPressMenu) } nonmutating set { setPresenting(.longPressMenu, newValue) } }
    var isAIChatPresented: Bool { get { isPresenting(.aiChat) } nonmutating set { setPresenting(.aiChat, newValue) } }
    var isLedgerReviewSheetPresented: Bool { get { isPresenting(.ledgerReview) } nonmutating set { setPresenting(.ledgerReview, newValue) } }
    var isPlaceBookPresented: Bool { get { isPresenting(.placeBook) } nonmutating set { setPresenting(.placeBook, newValue) } }
    var isPassportPresented: Bool { get { isPresenting(.passport) } nonmutating set { setPresenting(.passport, newValue) } }
    var isLocationAlwaysPromptPresented: Bool { get { isPresenting(.locationAlwaysPrompt) } nonmutating set { setPresenting(.locationAlwaysPrompt, newValue) } }
    var isAssistantPresented: Bool { get { isPresenting(.assistant) } nonmutating set { setPresenting(.assistant, newValue) } }
    var isTravelHomePresented: Bool { get { isPresenting(.travelHome) } nonmutating set { setPresenting(.travelHome, newValue) } }
}
