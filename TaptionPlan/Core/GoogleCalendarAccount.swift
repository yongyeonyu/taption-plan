import AuthenticationServices
import CryptoKit
import Foundation
import Observation
import Security
import UIKit

/// 구글 OAuth 설정. 클라이언트 ID는 공개 값이라 앱에 둔다. 리디렉트는 iOS 클라이언트 규칙(반전된 ID 스킴)을 따른다.
enum GoogleCalendarConfig {
    static let clientID = "550391792619-kqj6favjige5ub747d8jcvf6kttc8p73.apps.googleusercontent.com"
    static let redirectScheme = "com.googleusercontent.apps.550391792619-kqj6favjige5ub747d8jcvf6kttc8p73"
    static let redirectURI = redirectScheme + ":/oauth2redirect"
    /// 읽기(캘린더 목록·일정)와 일정 쓰기(CAL1123A01: 미니 채팅 「구글 캘린더에 넣어 줘」). 쓰기는 일정만이고 캘린더 자체는 못 바꾼다.
    static let readScope = "https://www.googleapis.com/auth/calendar.readonly"
    static let writeScope = "https://www.googleapis.com/auth/calendar.events"
    static let scope = readScope + " " + writeScope
}

enum GoogleCalendarError: LocalizedError {
    case cancelled
    case notConnected
    case requestFailed
    /// 리프레시 토큰이 거부됐거나 앱 권한이 취소됐다. 다시 연결해야 한다.
    case authExpired
    /// 읽기만 허락한 예전 연결(또는 동의 화면에서 쓰기를 뺌). 다시 연결해 쓰기를 허락해야 한다.
    case writeScopeMissing
    /// 일정을 넣지 못했다(네트워크·구글 거절).
    case writeFailed

    var errorDescription: String? {
        switch self {
        case .cancelled: "구글 로그인이 취소됐어요."
        case .notConnected: "구글 계정이 연결되어 있지 않아요."
        case .requestFailed: "구글 캘린더를 불러오지 못했어요. 네트워크를 확인한 뒤 다시 시도해 주세요."
        case .authExpired: "구글 연결이 만료됐어요. 설정에서 다시 연결해 주세요."
        case .writeScopeMissing: "구글 캘린더에 일정을 넣을 권한이 없어요. 설정에서 구글 캘린더를 다시 연결해 쓰기를 허락해 주세요."
        case .writeFailed: "구글 캘린더에 일정을 넣지 못했어요. 네트워크를 확인한 뒤 다시 시도해 주세요."
        }
    }
}

/// 구글 계정 직접 연동. 로그인 → 리프레시 토큰을 키체인에 보관 → 날짜별 일정을 읽는다.
@MainActor
@Observable
final class GoogleCalendarAccount: NSObject, ASWebAuthenticationPresentationContextProviding {
    static let shared = GoogleCalendarAccount()

    private static let keychainService = "com.taption.plan.googleCalendar"
    private static let keychainAccount = "refreshToken"
    /// 구글이 마지막으로 알려 준 허락 범위(공백 구분). 비밀이 아니라 UserDefaults에 둔다.
    private static let grantedScopesKey = "googleCalendarGrantedScopes"

    private(set) var isConnected: Bool
    @ObservationIgnored private var cachedCalendars: (entries: [CalendarEntry], at: Date)?
    private var accessToken: String?
    private var accessTokenExpiry = Date.distantPast
    private var isConnecting = false

    /// 허락 범위를 적어 두는 저장소(TDB1213A05).
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        isConnected = Self.loadRefreshToken() != nil
        super.init()
    }

    // MARK: 연결·해제

    func connect() async throws {
        guard !isConnecting else { return }
        isConnecting = true
        defer { isConnecting = false }
        let verifier = Self.randomURLSafe(byteCount: 48)
        let challenge = Self.base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
        var components = URLComponents(string: "https://accounts.google.com/o/oauth2/v2/auth")!
        components.queryItems = [
            URLQueryItem(name: "client_id", value: GoogleCalendarConfig.clientID),
            URLQueryItem(name: "redirect_uri", value: GoogleCalendarConfig.redirectURI),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "scope", value: GoogleCalendarConfig.scope),
            URLQueryItem(name: "code_challenge", value: challenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "access_type", value: "offline"),
            URLQueryItem(name: "include_granted_scopes", value: "true"),
            URLQueryItem(name: "prompt", value: "consent"),
        ]
        let callback = try await authenticate(url: components.url!)
        guard let code = URLComponents(url: callback, resolvingAgainstBaseURL: false)?
            .queryItems?.first(where: { $0.name == "code" })?.value else {
            throw GoogleCalendarError.cancelled
        }
        let token = try await postToken([
            "client_id": GoogleCalendarConfig.clientID,
            "code": code,
            "code_verifier": verifier,
            "grant_type": "authorization_code",
            "redirect_uri": GoogleCalendarConfig.redirectURI,
        ], isRefresh: false)
        guard let refresh = token.refreshToken else { throw GoogleCalendarError.requestFailed }
        guard Self.saveRefreshToken(refresh) else { throw GoogleCalendarError.requestFailed }
        accessToken = token.accessToken
        accessTokenExpiry = Self.expiry(afterSeconds: token.expiresIn)
        rememberScopes(token.scope)
        isConnected = true
    }

    /// 일정 쓰기를 허락받았는지. 구글이 범위를 알려 주지 않은 예전 연결은 nil(넣어 보고 403이면 다시 연결을 안내한다).
    var canWriteEvents: Bool? {
        guard isConnected, let scopes = defaults.string(forKey: Self.grantedScopesKey) else { return nil }
        return Self.allowsWrite(scopes)
    }

    nonisolated static func allowsWrite(_ scopes: String) -> Bool {
        scopes.split(separator: " ").contains { $0 == GoogleCalendarConfig.writeScope || $0 == "https://www.googleapis.com/auth/calendar" }
    }

    private func rememberScopes(_ scopes: String?) {
        guard let scopes, !scopes.isEmpty else { return }
        defaults.set(scopes, forKey: Self.grantedScopesKey)
    }

    func disconnect() {
        cachedCalendars = nil
        if let refresh = Self.loadRefreshToken() {
            Task { await Self.revoke(refresh) }
        }
        Self.deleteRefreshToken()
        defaults.removeObject(forKey: Self.grantedScopesKey)
        accessToken = nil
        isConnected = false
    }

    // MARK: 일정

    /// 그날(시작 자정 ~ 다음 날 자정) 구글에서 표시로 켠 캘린더의 일정을 시작 시각순으로 돌려준다.
    /// 화면에서 고른 날짜를 그대로 넘겨 날짜를 바꿔도 같은 경로로 다시 읽는다.
    func events(on day: Date, calendar: Calendar = .current) async throws -> [CalendarRecord] {
        let token = try await validAccessToken()
        let start = calendar.startOfDay(for: day)
        let end = calendar.date(byAdding: .day, value: 1, to: start) ?? start
        let targets = await calendarTargets(token: token)
        let parser = Event.Parser(calendar: calendar)
        var records: [String: CalendarRecord] = [:]
        var failures = 0
        var lastError: Error = GoogleCalendarError.requestFailed
        for target in targets {
            do {
                let list = try await eventList(calendarID: target.id, start: start, end: end, token: token)
                for event in list.items where event.status != "cancelled" {
                    guard var record = event.record(parser: parser) else { continue }
                    if let title = target.summary { record.calendarTitle = title }
                    if records[record.id] == nil { records[record.id] = record }
                }
            } catch GoogleCalendarError.authExpired {
                throw GoogleCalendarError.authExpired
            } catch {
                failures += 1
                lastError = error
            }
        }
        // 일부 캘린더만 실패하면 읽은 일정은 보여 주고, 전부 실패할 때만 실패로 알린다.
        if failures == targets.count { throw lastError }
        TaptionDiagnosticsLog.record(
            "google_calendar_events_loaded",
            metrics: [
                "calendars": Double(targets.count),
                "failed_calendars": Double(failures),
                "events": Double(records.count)
            ]
        )
        return records.values.sorted { lhs, rhs in
            if lhs.isAllDay != rhs.isAllDay { return lhs.isAllDay }
            return lhs.span.start < rhs.span.start
        }
    }

    /// 일정 하나를 넣는다(`POST /calendar/v3/calendars/{id}/events`). 돌려준 일정은 화면 목록과 같은 꼴(`google-<id>`)이다.
    /// 읽기만 허락한 연결이면 `writeScopeMissing`을 던진다. 일정 내용은 진단 기록에 남기지 않는다.
    @discardableResult
    func createEvent(
        title: String, start: Date, end: Date, notes: String? = nil,
        calendarID: String = "primary", timeZone: TimeZone = .autoupdatingCurrent, calendar: Calendar = .current
    ) async throws -> CalendarRecord {
        if canWriteEvents == false { throw GoogleCalendarError.writeScopeMissing }
        let token = try await validAccessToken()
        var components = URLComponents(string: "https://www.googleapis.com")!
        components.percentEncodedPath = Self.eventsPath(calendarID: calendarID)
        var request = URLRequest(url: components.url!)
        request.httpMethod = "POST"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = Self.eventBody(title: title, start: start, end: end, notes: notes, timeZone: timeZone)
        let data: Data, response: URLResponse
        do { (data, response) = try await send(request) } catch { throw GoogleCalendarError.writeFailed }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        let reason = (try? JSONDecoder().decode(ErrorResponse.self, from: data))?.error.errors?.first?.reason
        guard status == 200 || status == 201 else {
            TaptionDiagnosticsLog.record(
                "google_calendar_request_failed", level: .error,
                fields: ["request": "insert_event", "status": String(status), "reason": reason ?? "unknown"]
            )
            // 401은 대개 접근 토큰만 만료된 것이다. 갱신 토큰까지 지우면 다시 로그인해야 했다.
            // 접근 토큰만 버리고, 갱신마저 거절되면 그때 연결을 끊는다(validAccessToken, DBG1212A01).
            if status == 401 { dropAccessToken(); throw GoogleCalendarError.writeFailed }
            if Self.isScopeRefusal(status: status, reason: reason) {
                defaults.set(GoogleCalendarConfig.readScope, forKey: Self.grantedScopesKey)
                throw GoogleCalendarError.writeScopeMissing
            }
            throw GoogleCalendarError.writeFailed
        }
        guard let event = try? JSONDecoder().decode(Event.self, from: data),
              var record = event.record(parser: Event.Parser(calendar: calendar)) else { throw GoogleCalendarError.writeFailed }
        record.calendarTitle = "구글 캘린더"
        TaptionDiagnosticsLog.record("google_calendar_event_created", metrics: ["events": 1])
        return record
    }

    /// 쓰기 범위가 없어 거절된 것인지(구글은 403 `insufficientPermissions`로 답한다).
    nonisolated static func isScopeRefusal(status: Int, reason: String?) -> Bool {
        status == 403 && ["insufficientPermissions", "ACCESS_TOKEN_SCOPE_INSUFFICIENT"].contains(reason ?? "")
    }

    /// 넣을 일정의 본문. 시각은 오프셋이 든 RFC 3339, 시간대 이름을 함께 보내 구글 화면에서도 같은 시각으로 보인다.
    nonisolated static func eventBody(title: String, start: Date, end: Date, notes: String?, timeZone: TimeZone) -> Data {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        formatter.timeZone = timeZone
        var body: [String: Any] = [
            "summary": title,
            "start": ["dateTime": formatter.string(from: start), "timeZone": timeZone.identifier],
            "end": ["dateTime": formatter.string(from: max(end, start)), "timeZone": timeZone.identifier],
        ]
        if let notes, !notes.isEmpty { body["description"] = notes }
        return (try? JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])) ?? Data()
    }

    private func eventList(calendarID: String, start: Date, end: Date, token: String) async throws -> EventList {
        var components = URLComponents(string: "https://www.googleapis.com")!
        components.percentEncodedPath = Self.eventsPath(calendarID: calendarID)
        components.queryItems = [
            URLQueryItem(name: "timeMin", value: Self.rfc3339.string(from: start)),
            URLQueryItem(name: "timeMax", value: Self.rfc3339.string(from: end)),
            URLQueryItem(name: "singleEvents", value: "true"),
            URLQueryItem(name: "orderBy", value: "startTime"),
            URLQueryItem(name: "maxResults", value: "100"),
        ]
        let data = try await authorizedGet(components.url!, token: token, label: "events")
        guard let list = try? JSONDecoder().decode(EventList.self, from: data) else {
            throw GoogleCalendarError.requestFailed
        }
        return list
    }

    /// 읽을 캘린더. 목록을 못 읽으면 기본 캘린더로 돌아간다.
    private func calendarTargets(token: String) async -> [CalendarEntry] {
        if let cachedCalendars, Date.now.timeIntervalSince(cachedCalendars.at) < 600 {
            return cachedCalendars.entries
        }
        let primary = [CalendarEntry(id: "primary", summary: nil, selected: true, primary: true)]
        var components = URLComponents(string: "https://www.googleapis.com/calendar/v3/users/me/calendarList")!
        components.queryItems = [URLQueryItem(name: "minAccessRole", value: "reader")]
        guard let data = try? await authorizedGet(components.url!, token: token, label: "calendar_list"),
              let list = try? JSONDecoder().decode(CalendarList.self, from: data) else { return primary }
        let entries = Self.visibleCalendars(list.items)
        let result = entries.isEmpty ? primary : entries
        cachedCalendars = (result, .now)
        return result
    }

    private func authorizedGet(_ url: URL, token: String, label: String) async throws -> Data {
        var request = URLRequest(url: url)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await send(request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 200 { return data }
        // 일정 내용 없이 상태와 구글의 거절 사유만 남긴다.
        TaptionDiagnosticsLog.record(
            "google_calendar_request_failed",
            level: .error,
            fields: [
                "request": label,
                "status": String(status),
                "reason": (try? JSONDecoder().decode(ErrorResponse.self, from: data))?.error.errors?.first?.reason ?? "unknown",
            ]
        )
        if status == 401 {
            // 접근 토큰만 버린다. 사용자가 구글에서 권한을 취소했다면 다음 갱신이 거절되어 연결이 끊긴다(DBG1212A01).
            dropAccessToken()
            throw GoogleCalendarError.requestFailed
        }
        throw GoogleCalendarError.requestFailed
    }

    /// 구글 캘린더 화면에서 표시로 켠 캘린더. 기본 캘린더는 항상 읽는다.
    nonisolated static func visibleCalendars(_ items: [CalendarEntry]) -> [CalendarEntry] {
        items.filter { $0.primary == true || $0.selected == true }
    }

    /// 캘린더 ID에는 `@`·`#`이 들어가므로 경로에 넣기 전에 인코딩한다.
    nonisolated static func eventsPath(calendarID: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        let encoded = calendarID.addingPercentEncoding(withAllowedCharacters: allowed) ?? calendarID
        return "/calendar/v3/calendars/\(encoded)/events"
    }

    // MARK: 토큰

    private func validAccessToken() async throws -> String {
        if let accessToken, accessTokenExpiry > .now { return accessToken }
        guard let refresh = Self.loadRefreshToken() else {
            forgetConnection()
            throw GoogleCalendarError.notConnected
        }
        do {
            let token = try await postToken([
                "client_id": GoogleCalendarConfig.clientID,
                "refresh_token": refresh,
                "grant_type": "refresh_token",
            ], isRefresh: true)
            accessToken = token.accessToken
            accessTokenExpiry = Self.expiry(afterSeconds: token.expiresIn)
            rememberScopes(token.scope)
            return token.accessToken
        } catch GoogleCalendarError.authExpired {
            forgetConnection()
            throw GoogleCalendarError.authExpired
        }
    }

    private func dropAccessToken() {
        accessToken = nil
        accessTokenExpiry = .distantPast
    }

    /// 앱이 들고 있는 연결 정보를 지운다(구글 쪽 권한 취소는 하지 않는다: 이미 거부된 상태).
    private func forgetConnection() {
        cachedCalendars = nil
        Self.deleteRefreshToken()
        defaults.removeObject(forKey: Self.grantedScopesKey)
        accessToken = nil
        accessTokenExpiry = .distantPast
        isConnected = false
    }

    /// 만료 60초 전에 갱신한다. 아주 짧은 수명(120초 이하)은 절반이 지나면 갱신해 매번 갱신하지 않게 한다.
    private static func expiry(afterSeconds seconds: Int) -> Date {
        let margin = seconds > 120 ? 60 : seconds / 2
        return Date.now.addingTimeInterval(TimeInterval(seconds - margin))
    }

    /// 네트워크 연결 실패를 requestFailed로 통일한다.
    private func send(_ request: URLRequest) async throws -> (Data, URLResponse) {
        do {
            return try await URLSession.shared.data(for: request)
        } catch {
            throw GoogleCalendarError.requestFailed
        }
    }

    private struct TokenResponse: Decodable {
        var accessToken: String
        var expiresIn: Int
        var refreshToken: String?
        /// 허락된 범위(공백 구분).
        var scope: String?

        enum CodingKeys: String, CodingKey {
            case scope
            case accessToken = "access_token"
            case expiresIn = "expires_in"
            case refreshToken = "refresh_token"
        }
    }

    private func postToken(_ fields: [String: String], isRefresh: Bool) async throws -> TokenResponse {
        var request = URLRequest(url: URL(constant: "https://oauth2.googleapis.com/token"))
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = fields
            .map { "\($0.key)=\(Self.formEncode($0.value))" }
            .joined(separator: "&")
            .data(using: .utf8)
        let (data, response) = try await send(request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if isRefresh, status == 400 || status == 401 {
            throw GoogleCalendarError.authExpired
        }
        guard status == 200, let token = try? JSONDecoder().decode(TokenResponse.self, from: data) else {
            throw GoogleCalendarError.requestFailed
        }
        return token
    }

    // MARK: 로그인 창

    private func authenticate(url: URL) async throws -> URL {
        try await withCheckedThrowingContinuation { continuation in
            let session = ASWebAuthenticationSession(url: url, callbackURLScheme: GoogleCalendarConfig.redirectScheme) { callbackURL, error in
                if let callbackURL {
                    continuation.resume(returning: callbackURL)
                } else if (error as? ASWebAuthenticationSessionError)?.code == .canceledLogin {
                    continuation.resume(throwing: GoogleCalendarError.cancelled)
                } else {
                    continuation.resume(throwing: error ?? GoogleCalendarError.cancelled)
                }
            }
            session.presentationContextProvider = self
            // 시작하지 못하면 완료 처리기가 불리지 않아 연결 중 상태로 영원히 멈췄다(DBG1212A01).
            if !session.start() {
                continuation.resume(throwing: GoogleCalendarError.requestFailed)
            }
        }
    }

    nonisolated func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        MainActor.assumeIsolated {
            UIApplication.shared.connectedScenes
                .compactMap { $0 as? UIWindowScene }
                .flatMap(\.windows)
                .first(where: \.isKeyWindow) ?? ASPresentationAnchor()
        }
    }

    // MARK: 일정 응답

    struct CalendarEntry: Decodable, Equatable, Sendable {
        var id: String
        var summary: String?
        var selected: Bool?
        var primary: Bool?
    }

    fileprivate struct CalendarList: Decodable {
        var items: [CalendarEntry]
    }

    fileprivate struct ErrorResponse: Decodable {
        struct Body: Decodable {
            struct Item: Decodable { var reason: String? }
            var errors: [Item]?
        }
        var error: Body
    }

    fileprivate struct EventList: Decodable {
        var items: [Event]
    }

    fileprivate struct Event: Decodable {
        var id: String
        var summary: String?
        var description: String?
        var status: String?
        var start: When?
        var end: When?

        struct When: Decodable {
            var dateTime: String?
            var date: String?
        }

        func record(parser: Parser) -> CalendarRecord? {
            guard let start, let startDate = parser.instant(start) else { return nil }
            let endDate = end.flatMap { parser.instant($0) } ?? startDate.addingTimeInterval(3_600)
            let isAllDay = start.dateTime == nil
            return CalendarRecord(
                id: "google-\(id)",
                calendarID: CalendarRecord.googleAccountCalendarID,
                title: summary ?? "(제목 없음)",
                span: TimeSpan(start: startDate, end: max(endDate, startDate)),
                isAllDay: isAllDay,
                calendarTitle: "구글 캘린더",
                calendarColorHex: nil,
                sourceTitle: "Google",
                notes: CalendarNotesText.plain(description)
            )
        }

        /// 한 번 만든 포매터를 여러 일정에 재사용한다. 종일 일정은 "yyyy-MM-dd", 시간 일정은 RFC 3339다.
        struct Parser {
            private let plain = ISO8601DateFormatter()
            private let fractional: ISO8601DateFormatter = {
                let formatter = ISO8601DateFormatter()
                formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
                return formatter
            }()
            private let day: DateFormatter

            init(calendar: Calendar) {
                day = DateFormatter()
                day.calendar = calendar
                day.timeZone = calendar.timeZone
                day.dateFormat = "yyyy-MM-dd"
            }

            func instant(_ when: When) -> Date? {
                if let dateTime = when.dateTime {
                    return plain.date(from: dateTime) ?? fractional.date(from: dateTime)
                }
                return when.date.flatMap { day.date(from: $0) }
            }
        }
    }

    // MARK: 키체인

    private static func loadRefreshToken() -> String? {
        var query = keychainQuery()
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    @discardableResult
    private static func saveRefreshToken(_ token: String) -> Bool {
        deleteRefreshToken()
        var query = keychainQuery()
        query[kSecValueData as String] = Data(token.utf8)
        query[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(query as CFDictionary, nil) == errSecSuccess
    }

    /// 해제할 때 구글 쪽 권한도 취소한다. 실패해도 로컬 토큰은 지운다.
    private static func revoke(_ token: String) async {
        var request = URLRequest(url: URL(constant: "https://oauth2.googleapis.com/revoke"))
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = "token=\(formEncode(token))".data(using: .utf8)
        _ = try? await URLSession.shared.data(for: request)
    }

    private static func deleteRefreshToken() {
        SecItemDelete(keychainQuery() as CFDictionary)
    }

    private static func keychainQuery() -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: keychainAccount,
        ]
    }

    // MARK: 유틸

    private static let rfc3339: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()

    private static func randomURLSafe(byteCount: Int) -> String {
        var bytes = [UInt8](repeating: 0, count: byteCount)
        _ = SecRandomCopyBytes(kSecRandomDefault, byteCount, &bytes)
        return base64URL(Data(bytes))
    }

    private static func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    private static func formEncode(_ value: String) -> String {
        value.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed.subtracting(CharacterSet(charactersIn: "+&="))) ?? value
    }
}
