import Foundation
import Synchronization
import TaptionPlanCore

public enum AppLanguagePreference: String, Codable, CaseIterable, Identifiable, Sendable {
    case automatic
    case korean
    case english
    case japanese = "ja"
    case simplifiedChinese = "zh-Hans"
    case traditionalChinese = "zh-Hant"
    case german = "de"
    case french = "fr"
    case italian = "it"
    case spanish = "es"
    case brazilianPortuguese = "pt-BR"
    case vietnamese = "vi"
    case indonesian = "id"
    case thai = "th"
    case hindi = "hi"

    /// 언어 팩으로 고른 언어의 번들 코드. 자동·한국어·영어는 nil이다.
    public var translatedCode: String? {
        switch self {
        case .automatic, .korean, .english: nil
        default: rawValue
        }
    }

    public enum ResolvedLanguage: String, Codable, CaseIterable, Sendable {
        case korean
        case english

        public var locale: Locale {
            switch self {
            case .korean: Locale(identifier: "ko_KR")
            case .english: UITextPack.activeLocale ?? Locale(identifier: "en_US")
            }
        }

        /// 이 언어에 맞는 쪽 문구. 화면이 이미 언어를 알고 있을 때 쓴다.
        public func text(_ korean: UIPhrase, _ english: UIPhrase) -> String {
            self == .korean ? korean.text : UITextPack.translate(korean: korean, english: english)
        }

        /// 리터럴이 아니라 값으로 받은 문구. 표에 없으면 영어 쪽을 그대로 쓴다.
        public func runtimeText(_ korean: String, _ english: String) -> String {
            text(UIPhrase(runtime: korean), UIPhrase(runtime: english))
        }
    }

    public static let appGroupIdentifier = TaptionPlanSharedContainer.appGroupIdentifier
    public static let sharedDefaultsKey = "taption.app.language.preference"
    public static let legacyDefaultsKey = "taption.mapHome.language"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .automatic: "자동"
        case .korean: "한국어"
        case .english: "English"
        case .japanese: "日本語"
        case .simplifiedChinese: "简体中文"
        case .traditionalChinese: "繁體中文"
        case .german: "Deutsch"
        case .french: "Français"
        case .italian: "Italiano"
        case .spanish: "Español"
        case .brazilianPortuguese: "Português (Brasil)"
        case .vietnamese: "Tiếng Việt"
        case .indonesian: "Bahasa Indonesia"
        case .thai: "ไทย"
        case .hindi: "हिन्दी"
        }
    }

    public var resolvedLanguage: ResolvedLanguage {
        Self.resolve(rawValue: rawValue)
    }

    public var watchPayloadValue: String? {
        self == .automatic ? nil : rawValue
    }

    /// 워치가 받은 iPhone 선택. 값이 없거나 모르는 값이면 자동(워치 기기 언어)이다.
    public static func fromWatchPayload(_ value: String?) -> Self {
        value.flatMap(Self.init(rawValue:)) ?? .automatic
    }

    /// 워치 앱이 iPhone 선택을 워치 앱 그룹에 남긴다. 워치 위젯과 번역 표가 같은 언어를 읽는다.
    /// 값이 바뀐 때만 쓰고, 바뀌었으면 true다.
    @discardableResult
    public static func adoptPhoneSelection(
        _ payloadValue: String?,
        defaults: UserDefaults? = nil
    ) -> Bool {
        let preference = fromWatchPayload(payloadValue)
        guard storedPreference(in: defaults ?? sharedDefaults, key: sharedDefaultsKey) != preference else {
            return false
        }
        save(preference, to: defaults)
        return true
    }

    public static var current: Self {
        if let rawValue = groupDefaults.withLock({ $0?.string(forKey: sharedDefaultsKey) }) {
            return Self(rawValue: rawValue) ?? .automatic
        }
        let systemDefaults = UserDefaults.standard
        if let rawValue = systemDefaults.string(
            forKey: sharedDefaultsKey
        ) {
            return Self(rawValue: rawValue) ?? .automatic
        }
        if let rawValue = systemDefaults.string(
            forKey: legacyDefaultsKey
        ) {
            return Self(rawValue: rawValue) ?? .automatic
        }
        return .automatic
    }

    public static func load(
        from defaults: UserDefaults,
        key: String = sharedDefaultsKey
    ) -> Self {
        storedPreference(in: defaults, key: key) ?? .automatic
    }

    public static func save(
        _ preference: Self,
        to defaults: UserDefaults? = nil
    ) {
        let target = defaults ?? sharedDefaults
        target.set(preference.rawValue, forKey: sharedDefaultsKey)

        if defaults == nil {
            UITextPack.selectionDidChange(preference)
            let systemDefaults = UserDefaults.standard
            // 시스템이 찾는 문구(Info.plist, 표준 단추)는 다음 실행부터 고른 언어를 따른다.
            if let code = preference.translatedCode {
                systemDefaults.set([code], forKey: "AppleLanguages")
            } else {
                systemDefaults.removeObject(forKey: "AppleLanguages")
            }
            systemDefaults.set(
                preference.rawValue,
                forKey: legacyDefaultsKey
            )
            systemDefaults.set(
                preference.rawValue,
                forKey: sharedDefaultsKey
            )
        }
    }

    public static func resolve(
        rawValue: String?,
        locale: Locale = .current
    ) -> ResolvedLanguage {
        switch Self(rawValue: rawValue ?? "") ?? .automatic {
        case .korean:
            return .korean
        case .english, .japanese, .simplifiedChinese, .traditionalChinese, .german, .french,
             .italian, .spanish, .brazilianPortuguese, .vietnamese, .indonesian, .thai, .hindi:
            return .english
        case .automatic:
            let languageCode = locale.language.languageCode?.identifier ?? ""
            return languageCode.lowercased().hasPrefix("ko")
                ? .korean
                : .english
        }
    }

    /// 지금 설정(`current`)에 맞는 쪽 문구.
    public static func text(_ korean: UIPhrase, _ english: UIPhrase) -> String {
        current.resolvedLanguage.text(korean, english)
    }

    public static func runtimeText(_ korean: String, _ english: String) -> String {
        current.resolvedLanguage.runtimeText(korean, english)
    }

    public static func text(
        korean: UIPhrase,
        english: UIPhrase,
        preference: Self = .current
    ) -> String {
        preference.resolvedLanguage.text(korean, english)
    }

    public static func text(
        korean: UIPhrase,
        english: UIPhrase,
        rawPreference: String?,
        locale: Locale = .current
    ) -> String {
        resolve(rawValue: rawPreference, locale: locale).text(korean, english)
    }

    public static func localized(
        _ key: String,
        rawPreference: String? = nil,
        locale: Locale = .current,
        bundle: Bundle = .main
    ) -> String {
        let resolved = resolve(
            rawValue: rawPreference ?? current.rawValue,
            locale: locale
        )
        let code = resolved == .korean ? "ko" : "en"
        guard let url = bundle.url(
            forResource: code,
            withExtension: "lproj"
        ), let localizedBundle = Bundle(url: url) else {
            return key
        }
        return localizedBundle.localizedString(
            forKey: key,
            value: key,
            table: nil
        )
    }

    /// 앱 그룹 설정은 한 번만 연다(PRF1210A03). 부를 때마다 새로 열면 그때마다 설정 파일을 다시 읽어,
    /// 글자 하나를 번역할 때마다 불리는 `current`가 시작 화면에서 수십 ms를 썼다. 값은 매번 새로 읽는다.
    /// UserDefaults가 Sendable로 표시돼 있지 않아 잠금에 담아 둔다.
    private static let groupDefaults = Mutex<UserDefaults?>(UserDefaults(suiteName: appGroupIdentifier))

    private static var sharedDefaults: UserDefaults {
        UserDefaults(suiteName: appGroupIdentifier) ?? .standard
    }

    private static func storedPreference(
        in defaults: UserDefaults,
        key: String
    ) -> Self? {
        guard let rawValue = defaults.string(forKey: key) else {
            return nil
        }
        return Self(rawValue: rawValue)
    }
}
