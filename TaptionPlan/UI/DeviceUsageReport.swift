import Foundation

/// 기기에서만 일어나는 API 사용 수를 하루 한 번 숫자만 보고한다(API1124A01 6절, `POST /usage/report`).
/// - `algolia_search`: 그날 `TripPackSearchBudget`이 센 검색 호출 수(도시 팩 검색·공용 검색이 같은 몫을 쓴다).
/// - `google_map_load`: 구글 지도 화면(`GMSMapView`)을 새로 만든 수. 과금 단위가 지도 로드라 카메라 이동은 세지 않는다.
/// - 앱이 전면이 될 때 그날(UTC) 아직 처리하지 않았으면, 다 끝난 어제의 숫자를 한 번 보낸다. 두 수가 0이면 보내지 않는다.
/// - 실패는 조용히 넘기고 다음 전면에서 한 번만 다시 시도한다. 오프라인 큐는 없다(날이 지나면 그 숫자는 버린다).
/// - 본문에는 형식·날짜·API 이름·횟수만 있다. 검색어·장소 이름·좌표·기기 이름은 없다.

/// 보고 전송. 시험에서는 가짜로 바꾼다. 서버가 받아들였으면(204) true.
@MainActor
protocol DeviceUsageReportTransport {
    func send(_ body: Data) async -> Bool
}

@MainActor
enum DeviceUsageReport {
    /// 마지막으로 보고를 처리한 날(UTC, `YYYY-MM-DD`).
    static let dayKey = "usageReport.day"
    /// 구글 지도 로드 수 `{day, count}`(그날 것만 든다).
    static let googleMapLoadKey = "usageReport.googleMapLoad"

    enum Outcome: Equatable {
        case alreadyHandled, nothingToReport, sent, failed, busy
    }

    struct Item: Equatable {
        var api: String
        var count: Int
    }

    private static var isSending = false

    /// 구글 지도 화면이 새로 만들어질 때 한 번 부른다.
    static func recordGoogleMapLoad(defaults: UserDefaults = .standard, now: Date = .now) {
        let day = TripPackSearchBudget.today(now)
        let current = count(googleMapLoadKey, on: day, defaults: defaults)
        defaults.set(["day": day, "count": current + 1], forKey: googleMapLoadKey)
    }

    static func count(_ key: String, on day: String, defaults: UserDefaults) -> Int {
        let saved = defaults.dictionary(forKey: key)
        return saved?["day"] as? String == day ? saved?["count"] as? Int ?? 0 : 0
    }

    /// 그날의 두 숫자. 그날이 아닌 값(더 지난 날)은 0이다.
    static func items(on day: String, defaults: UserDefaults) -> [Item] {
        let search = TripPackSearchBudget.stored(defaults)
        return [
            Item(api: "algolia_search", count: search.day == day ? search.count : 0),
            Item(api: "google_map_load", count: count(googleMapLoadKey, on: day, defaults: defaults)),
        ]
    }

    static func body(day: String, items: [Item]) -> Data {
        let object: [String: Any] = [
            "format": "bokki-usage-report", "version": 1, "day": day,
            "items": items.map { ["api": $0.api, "count": $0.count] },
        ]
        return (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])) ?? Data()
    }

    /// 앱이 전면이 될 때 부른다. 하루 한 번만 보낸다.
    @discardableResult
    static func reportIfDue(
        transport: any DeviceUsageReportTransport = DeviceUsageReportLive(), defaults: UserDefaults = .standard, now: Date = .now
    ) async -> Outcome {
        let today = TripPackSearchBudget.today(now)
        guard defaults.string(forKey: dayKey) != today else { return .alreadyHandled }
        guard !isSending else { return .busy }
        let yesterday = TripPackSearchBudget.today(now.addingTimeInterval(-86_400))
        let items = items(on: yesterday, defaults: defaults)
        guard items.contains(where: { $0.count > 0 }) else {
            defaults.set(today, forKey: dayKey)
            return .nothingToReport
        }
        isSending = true
        let accepted = await transport.send(body(day: yesterday, items: items))
        isSending = false
        guard accepted else { return .failed }
        defaults.set(today, forKey: dayKey)
        return .sent
    }
}

/// 실제 전송: 주인 키로 `POST /usage/report`. 등록 전·잠금·시험 호스트면 보내지 않는다. 429도 기다려 다시 보내지 않는다.
struct DeviceUsageReportLive: DeviceUsageReportTransport {
    func send(_ body: Data) async -> Bool {
        guard !AssistantRegistration.isTestHost else { return false }
        let env = AssistantEnvironment.live
        guard !env.client().locked, AssistantRegistration.isReady(env), let master = env.secrets.read(.master) else { return false }
        let request = TripRelay.relayRequest("/usage/report", method: "POST", body: body, token: master, host: env.host, client: env.client())
        let reply = await TripRelay.$singleAttempt.withValue(true) { await TripRelay.send(request, session: env.session) }
        return reply?.status == 204
    }
}
