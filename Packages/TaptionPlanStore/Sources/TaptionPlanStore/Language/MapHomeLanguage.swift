import Foundation
import TaptionPlanCore
import TaptionWatchSync

// 화면 언어(한·영)와 언어별 날짜 형식(PKG1128A02). 앱 전용 문구 표라 번역 추출은 앱 카탈로그에만 넣는다.

public enum MapHomeLanguage: String, CaseIterable, Identifiable, Sendable {
    case korean
    case english

    /// 저장된 앱 언어 설정을 따른다(화면 밖 알림·카드 생성에서도 같은 언어를 쓴다).
    public static var current: MapHomeLanguage {
        let raw = UserDefaults(suiteName: AppLanguagePreference.appGroupIdentifier)?.string(forKey: AppLanguagePreference.sharedDefaultsKey)
        switch AppLanguagePreference.resolve(rawValue: raw) {
        case .korean: return .korean
        case .english: return .english
        }
    }

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .korean: "한국어"
        case .english: "English"
        }
    }

    public var locale: Locale { resolvedLanguage.locale }

    public var dateTitleFormat: String {
        switch self {
        case .korean: "M월 d일 EEEE"
        case .english: packDateFormat("EEEEMMMd") ?? "EEE, MMM d"
        }
    }

    public var monthTitleFormat: String {
        switch self {
        case .korean: "yyyy년 M월"
        case .english: packDateFormat("yMMMM") ?? "MMMM yyyy"
        }
    }

    public var datePartFormat: String {
        switch self {
        case .korean: "M월 d일"
        case .english: packDateFormat("MMMd") ?? "MMM d"
        }
    }

    public var weekdayFormat: String {
        switch self {
        case .korean: "EEEE"
        case .english: packDateFormat("EEEE") ?? "EEE"
        }
    }

    /// 달력 머리글. 일요일부터 시작한다.
    public var weekdayHeaderSymbols: [String] {
        switch self {
        case .korean: return ["일", "월", "화", "수", "목", "금", "토"]
        case .english:
            guard UITextPack.activeLanguageCode != nil else {
                return ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
            }
            let formatter = DateFormatter()
            formatter.locale = locale
            return formatter.veryShortStandaloneWeekdaySymbols
        }
    }

    private func packDateFormat(_ template: String) -> String? {
        UITextPack.activeLocale.flatMap {
            DateFormatter.dateFormat(fromTemplate: template, options: 0, locale: $0)
        }
    }

    public var resolvedLanguage: AppLanguagePreference.ResolvedLanguage {
        switch self {
        case .korean: .korean
        case .english: .english
        }
    }

    public func text(_ korean: UIPhrase, _ english: UIPhrase) -> String {
        resolvedLanguage.text(korean, english)
    }

    /// 리터럴이 아니라 값으로 받은 문구.
    public func runtimeText(_ korean: String, _ english: String) -> String {
        resolvedLanguage.runtimeText(korean, english)
    }
}

public enum MapHomeMovementEditOption: Sendable {
    public static let modes: [TravelMode] = [
        .walking,
        .cycling,
        .car,
        .subway,
        .bus,
        .ship,
        .airplane,
        .train,
    ]

    public static func mode(
        categoryID: String,
        behavior: String?,
        title: String
    ) -> TravelMode? {
        guard categoryID == "movement" else { return nil }
        if let behavior,
           let mode = TravelMode(rawValue: behavior),
           modes.contains(mode) {
            return mode
        }
        return modes.first {
            MovementPresentation.title(for: $0) == title
                || englishTitle(for: $0) == title
        }
    }

    public static func localizedTitle(
        for mode: TravelMode,
        language: MapHomeLanguage
    ) -> String {
        language.runtimeText(
            MovementPresentation.title(for: mode),
            englishTitle(for: mode)
        )
    }

    private static func englishTitle(for mode: TravelMode) -> String {
        switch mode {
        case .walking: "Walking"
        case .cycling: "Bicycle"
        case .car: "Car"
        case .subway: "Subway"
        case .bus: "Bus"
        case .ship: "Ship"
        case .airplane: "Airplane"
        case .train: "Train"
        case .running: "Running"
        case .taxi: "Taxi"
        }
    }
}

extension RecordClassificationCategory {
    public func localizedTitle(_ language: MapHomeLanguage) -> String {
        language.runtimeText(title, englishTitle ?? title)
    }
}

extension RecordClassificationDetail {
    public func localizedTitle(_ language: MapHomeLanguage) -> String {
        language.runtimeText(title, englishTitle ?? title)
    }
}

extension RecordClassificationCatalog {
    /// 저장된 한국어 상세 이름을 표시 언어로 바꾼다. 분류표에 없으면 사용자가 쓴 이름이라 그대로 둔다.
    public static func localizedDetailTitle(_ title: String, language: MapHomeLanguage) -> String {
        categories.lazy.flatMap(\.details).first { $0.title == title }?.localizedTitle(language) ?? title
    }
}

