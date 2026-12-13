import SwiftUI
import UIKit

/// 드래그 제스처가 터치를 먼저 가져가므로 탭 두 번은 드래그 종료에서 직접 판정한다.
/// 움직임이 거의 없고 짧은 터치가 가까운 위치에서 연달아 두 번 오면 더블탭이다.
struct MapHomeSidebarDoubleTapDetector: Equatable {
    static let maximumMovement: CGFloat = 10
    static let maximumTapDuration: TimeInterval = 0.35
    static let maximumInterval: TimeInterval = 0.45
    static let maximumSeparation: CGFloat = 40

    private var lastTapUptime: TimeInterval?
    private var lastTapLocation: CGPoint?

    /// 터치 하나가 끝날 때 부르고, 더블탭이면 true를 돌려준다.
    mutating func registerEnd(
        startUptime: TimeInterval,
        endUptime: TimeInterval,
        translation: CGSize,
        location: CGPoint
    ) -> Bool {
        let movement = hypot(translation.width, translation.height)
        guard movement <= Self.maximumMovement,
              endUptime - startUptime <= Self.maximumTapDuration else {
            reset()
            return false
        }
        if let lastTapUptime, let lastTapLocation,
           endUptime - lastTapUptime <= Self.maximumInterval,
           hypot(location.x - lastTapLocation.x, location.y - lastTapLocation.y)
               <= Self.maximumSeparation {
            reset()
            return true
        }
        lastTapUptime = endUptime
        lastTapLocation = location
        return false
    }

    mutating func reset() {
        lastTapUptime = nil
        lastTapLocation = nil
    }
}

/// 사이드바 시각 표시 방식(표시 > 사이드바). 기본은 24시간.
enum MapHomeSidebarTimeFormat: String, CaseIterable, Identifiable {
    case twentyFourHour
    case twelveHour

    static let storageKey = "mapHomeSidebarTimeFormat"
    static var current: MapHomeSidebarTimeFormat { stored() }

    static func stored(in defaults: UserDefaults = .standard) -> MapHomeSidebarTimeFormat {
        defaults.string(forKey: storageKey).flatMap(Self.init(rawValue:)) ?? .twentyFourHour
    }

    var id: String { rawValue }

    func title(_ language: MapHomeLanguage) -> String {
        switch self {
        case .twentyFourHour: language.text("24시간", "24-hour")
        case .twelveHour: language.text("12시간", "12-hour")
        }
    }

    /// 눈금의 정시 글자. 12시간이면 0시·12시에 오전·오후를 적고 나머지는 1~11로 적는다.
    func hourLabel(_ hour: Int, language: MapHomeLanguage = .current) -> String {
        let hour = ((hour % 24) + 24) % 24
        switch self {
        case .twentyFourHour:
            return String(format: "%02d", hour)
        case .twelveHour:
            if hour == 0 { return language.text("오전", "AM") }
            if hour == 12 { return language.text("오후", "PM") }
            return String(hour % 12)
        }
    }

    /// 시각 글자. 12시간이면 "오후 3:05"처럼 적는다(24:00은 자정).
    func timeLabel(_ minute: Int, includesPeriod: Bool = true, language: MapHomeLanguage = .current) -> String {
        let hour = (minute / 60) % 24
        let minutePart = minute % 60
        switch self {
        case .twentyFourHour:
            return String(format: "%02d:%02d", minute / 60, minutePart)
        case .twelveHour:
            let clock = String(format: "%d:%02d", hour % 12 == 0 ? 12 : hour % 12, minutePart)
            guard includesPeriod else { return clock }
            return (hour < 12 ? language.text("오전 ", "AM ") : language.text("오후 ", "PM ")) + clock
        }
    }
}

/// 사이드바 눈금에 시각 글자를 적는 최소 간격(표시 > 사이드바). 자동이면 화면 높이에 맞춘다.
/// 저장된 한국어 활동 이름(정지·휴식, 걷기, 지하철 탑승 …)을 영어 설정에서 영어로 보여 준다.
/// 저장된 기록 글자는 그대로 두고 화면에 그릴 때만 바꾼다. 모르는 이름은 그대로 돌려준다.
enum KnownActivityTitleLocalizer {
    private static let english: [String: String] = [
        "정지·휴식": "Stationary", "정지": "Stopped", "휴식": "Rest", "집에서 휴식": "Resting at home", "집에서휴식": "Resting at home",
        "걷기": "Walking", "달리기": "Running", "뛰기": "Running", "자전거": "Cycling", "버스": "Bus", "지하철": "Subway",
        "택시": "Taxi", "자동차": "Car", "자가용": "Private car", "기차": "Train", "비행기": "Airplane", "배": "Ship",
        "이동": "Movement", "수면": "Sleep", "업무": "Work", "회사 업무": "Office work", "학교 학습": "School", "수업": "Class",
        "식사": "Meal", "운동": "Exercise", "취미": "Hobby", "활동": "Activity", "미확인": "Unconfirmed", "외출": "Out",
    ]

    static func localized(_ title: String, language: MapHomeLanguage) -> String {
        guard language == .english else { return title }
        if let value = english[title] { return UITextPack.translate(english: value) }
        if title.hasSuffix(" 탑승") || title.hasSuffix(" 하차") {
            let base = String(title.dropLast(3))
            let name = english[base].map { UITextPack.translate(english: $0) } ?? base
            return title.hasSuffix(" 하차") ? language.text("\(name) 하차", "Leaving \(name)") : language.text("\(name) 탑승", "\(name) ride")
        }
        return title
    }
}

/// 사이드바 세로 펼침·접힘: 위쪽 기준으로 높이만 늘고 줄며 투명도가 함께 바뀐다.
private struct SidebarVerticalStretch: ViewModifier {
    let amount: CGFloat

    func body(content: Content) -> some View {
        content
            .scaleEffect(x: 1, y: max(amount, 0.001), anchor: .top)
            .opacity(Double(min(max(amount, 0), 1)))
    }
}

extension AnyTransition {
    /// 사이드바가 날짜 배지 아래에서 쫙 펼쳐지고, 접힐 때는 아래부터 배지 쪽으로 줄어든다.
    static var sidebarDrop: AnyTransition {
        .modifier(
            active: SidebarVerticalStretch(amount: 0),
            identity: SidebarVerticalStretch(amount: 1)
        )
    }
}
