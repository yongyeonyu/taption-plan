import Foundation

/// 처음 실행 튜토리얼의 묶음. 무엇부터 할지 이 순서로 알려 준다(FRT1104A01).
enum FirstRunTutorialChapter: Int, CaseIterable {
    case start
    case setup
    case learn
    case connect
    case finish
}

/// 처음 실행 튜토리얼 단계. 저장 값이 이름이라 순서를 바꿔도 이어 보기가 어긋나지 않는다.
enum FirstRunTutorialStep: String, CaseIterable, Identifiable {
    case welcome
    /// AI 연결(AIR1110A04, AIT1116A01에서 첫 소개 바로 뒤로). 피클·ChatGPT·Claude·Gemini·Cue·Muse를 받고 잇는다.
    case aiConnect
    case permissions
    case dayCardTime
    case home
    case workAndSchool
    /// 블루투스로 잡힌 기기 중 내 차 고르기(CRT1111A01).
    case car
    case salary
    case cat
    case map
    case playback
    case sidebarCalendar
    case clipEditor
    case memos
    case summary
    case counters
    case calendar
    case appleWatch
    /// 결제 문자·알림 자동 넣기와 Siri(SHT1111A01).
    case shortcuts
    case password
    case finish

    /// FRT1102A01이 번호로 저장하던 단계.
    static let legacyOrder: [FirstRunTutorialStep] = [
        .permissions, .home, .workAndSchool, .salary, .password, .clipEditor, .counters,
    ]

    var id: String { rawValue }
    var number: Int { Self.allCases.firstIndex(of: self)! + 1 }

    /// 처음 실행에 거치는 단계(DRL1213A03). 「화면 익히기」 장은 빼고, 그 화면을 처음 열 때 한 번씩 보인다.
    static let firstRunFlow: [FirstRunTutorialStep] = allCases.filter { $0.chapter != .learn }

    /// 다시 보기는 「화면 익히기」까지 모두 거친다.
    static func flow(replay: Bool) -> [FirstRunTutorialStep] { replay ? allCases : firstRunFlow }

    /// 흐름에 없는 단계(예: 예전에 보던 익히기 단계)에서도 원래 순서 다음 단계로 잇는다.
    func next(in flow: [FirstRunTutorialStep]) -> FirstRunTutorialStep? { flow.first { $0.number > number } }
    func previous(in flow: [FirstRunTutorialStep]) -> FirstRunTutorialStep? { flow.last { $0.number < number } }

    /// 처음 실행을 이어 볼 단계. 예전 버전에서 익히기 단계를 보던 사람은 그 장 다음(연결과 보호)부터 본다.
    static func resumeStep(_ saved: FirstRunTutorialStep?) -> FirstRunTutorialStep {
        guard let saved else { return .welcome }
        return saved.chapter == .learn ? saved.next(in: firstRunFlow) ?? .finish : saved
    }

    var chapter: FirstRunTutorialChapter {
        switch self {
        case .welcome, .aiConnect: .start
        case .permissions, .dayCardTime, .home, .workAndSchool, .car, .salary, .cat: .setup
        case .map, .playback, .sidebarCalendar, .clipEditor, .memos, .summary, .counters: .learn
        case .calendar, .appleWatch, .shortcuts, .password: .connect
        case .finish: .finish
        }
    }

    /// 입력이 있는 단계에만 건너뛰기를 둔다. 설명 단계는 다음이 곧 건너뛰기다.
    var hasInput: Bool {
        switch self {
        case .permissions, .dayCardTime, .home, .workAndSchool, .car, .salary, .cat, .counters, .calendar, .appleWatch, .shortcuts, .password: true
        // AI 연결은 아래 「지금 연결」·「나중에」가 맡는다.
        default: false
        }
    }
}

/// 튜토리얼이 어떻게 끝났는지. 값이 있으면 다시 띄우지 않는다.
enum FirstRunTutorialOutcome: String {
    case completed
    case skipped
    /// 튜토리얼 없이 이미 앱을 쓰던 설치.
    case existingUser
}

/// 「화면 익히기」 안내를 그 화면을 처음 열 때 한 번씩 보여 준다(DRL1213A03).
/// 이 방식의 처음 실행을 마치거나 건너뛴 설치에서만 켠다. 예전 튜토리얼로 이미 익힌 사람에게는 띄우지 않는다.
/// 튜토리얼 기록처럼 기기마다 따로 둔다.
struct FirstOpenTipStore {
    static let enabledKey = "taption.firstOpenTips.enabled"
    static func seenKey(_ step: FirstRunTutorialStep) -> String { "taption.firstOpenTips.seen." + step.rawValue }

    var defaults: UserDefaults = FirstRunTutorialStore.launchDefaults

    func enable() { defaults.set(true, forKey: Self.enabledKey) }

    func shouldShow(_ step: FirstRunTutorialStep) -> Bool {
        step.chapter == .learn && defaults.bool(forKey: Self.enabledKey) && !defaults.bool(forKey: Self.seenKey(step))
    }

    /// 띄우는 순간 본 것으로 둔다. 닫지 않고 앱을 꺼도 다시 뜨지 않는다.
    func markSeen(_ step: FirstRunTutorialStep) { defaults.set(true, forKey: Self.seenKey(step)) }
}

/// 끝난 결과와 보던 단계를 기기에 남긴다. 권한처럼 기기마다 다르므로 iCloud로 보내지 않는다.
struct FirstRunTutorialStore {
    static let outcomeKey = "taption.firstRunTutorial.outcome"
    static let stepKey = "taption.firstRunTutorial.step"

    var defaults: UserDefaults = FirstRunTutorialStore.launchDefaults

    /// 화면 시험용(Debug 전용, RMN1114A25): `-firstRunStore <이름>`이면 끝난 결과와 보던 단계를 그 이름의 따로 둔 저장소에 둔다.
    /// 쓰던 설치에서도 첫 실행처럼 뜨고, 본래 저장소와 기록은 건드리지 않는다.
    static var launchDefaults: UserDefaults {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        if let index = arguments.firstIndex(of: "-firstRunStore"), arguments.indices.contains(index + 1),
           let suite = UserDefaults(suiteName: "taption.firstRunTutorial." + arguments[index + 1]) {
            return suite
        }
        #endif
        return .standard
    }

    static var usesLaunchStore: Bool { !launchDefaults.isAppSettings }

    /// 첫 실행에는 튜토리얼이 권한을 물을 때까지 앱이 먼저 시스템 팝업을 띄우지 않는다.
    var defersPermissionPrompts: Bool {
        guard outcome == nil else { return false }
        return !defaults.bool(forKey: AppModel.permissionOnboardingKey)
    }

    /// 튜토리얼을 거친 사람이 건너뛴 권한은 앱이 다시 먼저 묻지 않는다. 직접 켜거나 누를 때만 묻는다.
    var allowsUnaskedPermissionPrompts: Bool {
        switch outcome {
        case .existingUser: true
        case nil: defaults.bool(forKey: AppModel.permissionOnboardingKey)
        case .completed, .skipped: false
        }
    }

    var outcome: FirstRunTutorialOutcome? {
        defaults.string(forKey: Self.outcomeKey).flatMap(FirstRunTutorialOutcome.init(rawValue:))
    }

    var savedStep: FirstRunTutorialStep? {
        guard let raw = defaults.string(forKey: Self.stepKey) else { return nil }
        // 없앤 센서 주기 단계를 보던 사람은 다음 단계부터 잇는다(VER1109A01).
        if raw == "sensorInterval" { return .dayCardTime }
        if let step = FirstRunTutorialStep(rawValue: raw) { return step }
        let legacy = FirstRunTutorialStep.legacyOrder
        return Int(raw).flatMap { legacy.indices.contains($0) ? legacy[$0] : nil }
    }

    func save(step: FirstRunTutorialStep) {
        defaults.set(step.rawValue, forKey: Self.stepKey)
    }

    func finish(_ outcome: FirstRunTutorialOutcome) {
        defaults.set(outcome.rawValue, forKey: Self.outcomeKey)
        defaults.removeObject(forKey: Self.stepKey)
    }
}

enum FirstRunTutorialPolicy {
    /// 비밀번호가 없는 설치의 초기값(대표 지시). 앱 잠금은 켜지 않는다.
    static let defaultPIN = "000000"

    enum Decision: Equatable {
        case present(FirstRunTutorialStep)
        case markExistingUser
        case none
    }

    /// 시작하다 만 튜토리얼은 그 사이 기록이 쌓였어도 이어서 보여 준다.
    static func decision(
        outcome: FirstRunTutorialOutcome?,
        savedStep: FirstRunTutorialStep?,
        permissionOnboardingDone: Bool,
        hasUserData: Bool
    ) -> Decision {
        if outcome != nil { return .none }
        if let savedStep { return .present(savedStep) }
        if permissionOnboardingDone || hasUserData { return .markExistingUser }
        return .present(.welcome)
    }

    /// 등록된 비밀번호는 덮어쓰지 않는다. 다시 설치해도 Keychain에 남아 있을 수 있다.
    static func pinToRegister(hasPIN: Bool) -> String? {
        hasPIN ? nil : defaultPIN
    }

    enum PasswordEntry: Equatable {
        case keepCurrent
        case save(String)
        case incomplete
        case mismatch
    }

    static func passwordEntry(pin: String, confirmation: String) -> PasswordEntry {
        if pin.isEmpty, confirmation.isEmpty { return .keepCurrent }
        guard PlanPINVerifier.isValid(pin), PlanPINVerifier.isValid(confirmation) else { return .incomplete }
        return pin == confirmation ? .save(pin) : .mismatch
    }

    /// 권한 줄의 상태 문구. iOS가 알려 준 값만 말한다. 건강 읽기는 iOS가 허용 여부를 알려 주지 않아 요청 사실만 말한다.
    static func permissionLabel(
        _ feature: PermissionFeature,
        state: PermissionState,
        isLocationAlways: Bool,
        language: MapHomeLanguage
    ) -> String {
        switch state {
        case .notDetermined:
            return language.text("아직 안 물음", "Not asked")
        case .denied:
            return language.text("허용 안 함", "Not allowed")
        case .limited:
            return language.text("일부 허용", "Partly allowed")
        case .unavailable:
            // 앱 사용 기록이 오지 않는 기기·지역(비유럽연합)은 사용 불가가 아니라
            // 「앱 기록 없이 판정」 정상 상태다(SLP1210A01).
            return feature == .appUsage
                ? language.text("앱 기록 없이 판정", "Estimated without it")
                : language.text("사용 불가", "Unavailable")
        case .authorized:
            switch feature {
            case .location where isLocationAlways: return language.text("항상 허용", "Always")
            case .location: return language.text("앱 사용 중에만", "While using")
            default: return language.text("허용됨", "Allowed")
            }
        }
    }
}

/// 튜토리얼 Apple Watch 단계. 설치 여부는 `WCSession`이 알려 준 값으로만 판단한다(WCH1105A01).
enum FirstRunWatchStage: Equatable {
    case ask
    case skipped
    case unavailable
    case notPaired
    case explain
    case installing
    case installed

    static func make(
        state: AppleWatchConnectionState,
        hasWatchAnswer: Bool?,
        wantsInstall: Bool
    ) -> Self {
        switch state {
        case .noRecentData, .background, .reachable:
            return .installed
        case .unsupported:
            return .unavailable
        case .notPaired, .appNotInstalled:
            break
        }
        guard let hasWatchAnswer else { return .ask }
        guard hasWatchAnswer else { return .skipped }
        guard state == .appNotInstalled else { return .notPaired }
        return wantsInstall ? .installing : .explain
    }
}

/// 첫 실행 장소 고르기의 차례(FRT1117A01). 늦게 끝난 옛 검색이 그 뒤에 고른 위치를 덮지 않게 한다.
@MainActor
final class FirstRunPlaceSelection {
    private var turn = 0

    /// 바로 정해지는 위치(지도 핀·다녀온 곳·현재 위치). 기다리던 검색은 버린다.
    func choose(_ save: () -> Void) {
        turn += 1
        save()
    }

    /// 찾아서 정하는 위치. 찾는 사이 다른 위치를 고르면 결과(실패 포함)를 버린다. 저장했으면 true.
    @discardableResult
    func search<Found>(_ find: () async -> Found?, save: (Found?) -> Void) async -> Bool {
        turn += 1
        let mine = turn
        let found = await find()
        guard mine == turn else { return false }
        save(found)
        return true
    }
}
