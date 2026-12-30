import CryptoKit
import Foundation
import os
import SwiftUI

/// PostHog 접속 정보(PHG1120A01). 키는 앱 코드·커밋되는 파일에 두지 않고 `AppSecrets.local.xcconfig` → Info.plist로만 들어온다.
struct PostHogConfig: Equatable, Sendable {
    let host: String
    let apiKey: String

    /// 비었거나 `$(`가 남은 값이면 없는 것으로 본다.
    static func from(info: [String: Any]?) -> PostHogConfig? {
        func value(_ key: String) -> String? {
            guard let text = (info?[key] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty, !text.contains("$(") else { return nil }
            return text
        }
        guard let key = value("POSTHOG_API_KEY") else { return nil }
        return PostHogConfig(host: value("POSTHOG_HOST") ?? "us.i.posthog.com", apiKey: key)
    }

    static var current: PostHogConfig? { from(info: Bundle.main.infoDictionary) }
}

enum PostHogSendResult: Equatable, Sendable {
    case ok
    case http(Int, String)
    case network(String)
}

/// 이벤트 하나를 요청 본문(JSON, 압축 전)까지 만들어 둔 것. 요청 하나에 하나씩 보낸다(재시도가 성공분을 건너뛰게).
struct PostHogEvent: Sendable {
    let name: String
    let insertID: String
    let body: Data
}

/// 이벤트 만들기(순수). 좌표는 원본 배치에만 들어가고, 로그 이벤트에는 요약·로그 글만 들어간다.
enum PostHogEvents {
    static let app = "bokki-plan"
    static let logChunkBytes = 200 * 1024
    static let rawBatchSamples = 500
    static let rawBatchBytes = 256 * 1024
    static let rawMaxSamples = 20_000

    /// 줄 경계에서 자른다. 조각을 이어 붙이면 원문과 같다.
    static func chunks(of text: String, maxBytes: Int = logChunkBytes) -> [String] {
        var result: [String] = [], current = "", size = 0
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let piece = String(line) + "\n"
            let bytes = piece.utf8.count
            if size + bytes > maxBytes, !current.isEmpty { result.append(current); current = ""; size = 0 }
            if bytes > maxBytes { // 한 줄이 상한보다 길면 글자 단위로 자른다.
                var part = "", used = 0
                for character in piece {
                    let n = String(character).utf8.count
                    if used + n > maxBytes { result.append(part); part = ""; used = 0 }
                    part.append(character); used += n
                }
                current = part; size = used
                continue
            }
            current += piece; size += bytes
        }
        if !current.isEmpty { result.append(current) }
        // 마지막에 붙인 줄바꿈은 원문에 없으므로 뗀다.
        if !text.hasSuffix("\n"), var last = result.popLast() { last.removeLast(); result.append(last) }
        return result
    }

    static func sha256(_ text: String) -> String {
        SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    /// 요청 본문. `distinct_id`는 앱이 만든 무작위 값이고 사람 프로필은 만들지 않는다. 시각은 ISO 8601.
    static func body(name: String, insertID: String, properties: [String: Any], config: PostHogConfig, distinctID: String, now: Date) -> Data {
        var props = properties
        props["distinct_id"] = distinctID
        props["$process_person_profile"] = false
        props["$insert_id"] = insertID
        props["app"] = app
        let object: [String: Any] = ["api_key": config.apiKey, "batch": [["event": name, "properties": props,
                                                                           "timestamp": ISO8601DateFormatter().string(from: now)]]]
        return (try? JSONSerialization.data(withJSONObject: object)) ?? Data()
    }

    static func logEvents(summary: [String: String], logText: String, session: String, config: PostHogConfig, distinctID: String, now: Date) -> [PostHogEvent] {
        let parts = chunks(of: logText)
        return parts.enumerated().map { index, part in
            var props: [String: Any] = ["source": "diagnostics", "session_id": session, "chunk": index, "chunks": parts.count,
                                        "chunk_bytes": part.utf8.count, "sha256": sha256(part), "log_text": part]
            if index == 0 { for (key, value) in summary { props[key] = value } }
            let id = "\(session)-log-\(index)"
            return PostHogEvent(name: "plan_diagnostics_log", insertID: id, body: body(name: "plan_diagnostics_log", insertID: id, properties: props, config: config, distinctID: distinctID, now: now))
        }
    }

    struct Raw {
        var events: [PostHogEvent]
        var batches: Int
        var samples: Int
        var truncated: Bool
        var bytes: Int
    }

    /// 어제·오늘 원본 → 날짜별 요약 이벤트 + 표본 배치 이벤트(표본 500개 / 256KB 중 먼저 닿는 쪽). 표본이 20,000개를 넘으면 최근 것만.
    static func rawEvents(_ exports: [TodaySensorRawExport], session: String, config: PostHogConfig, distinctID: String, now: Date) -> Raw {
        let encoder = JSONEncoder() // 앱이 원본 JSON을 쓰는 기본 인코딩과 같게 둔다(재생 시험이 읽는 모양).
        func object<T: Encodable>(_ value: T) -> Any? {
            (try? encoder.encode(value)).flatMap { try? JSONSerialization.jsonObject(with: $0, options: [.fragmentsAllowed]) }
        }
        // 날짜 순서대로 펼친 표본에서 최근 상한만 남긴다.
        var skip = max(0, exports.reduce(0) { $0 + $1.readings.count } - rawMaxSamples)
        var truncated = skip > 0
        var encoded = 0

        var batches: [(day: Int, samples: [Any], bytes: Int)] = []
        var samples: [Any] = [], bytes = 0, currentDay = -1, totalBytes = 0
        func flush() {
            if !samples.isEmpty { batches.append((currentDay, samples, bytes)) }
            samples = []; bytes = 0
        }
        for (index, export) in exports.enumerated() {
            let offset = min(skip, export.readings.count)
            skip -= offset
            currentDay = index
            for reading in export.readings.dropFirst(offset) {
                guard let data = try? encoder.encode(reading), data.count <= rawBatchBytes,
                      let sample = try? JSONSerialization.jsonObject(with: data) else {
                    truncated = true
                    continue
                }
                if !samples.isEmpty, samples.count >= rawBatchSamples || bytes + data.count > rawBatchBytes { flush() }
                samples.append(sample); bytes += data.count; totalBytes += data.count
                encoded += 1
            }
            flush()
        }

        let stamp = ISO8601DateFormatter()
        var events: [PostHogEvent] = []
        // 날짜별 요약(이동·방문 장소·활동 기록은 그대로). 이벤트 하나가 1MB를 넘지 않게 날짜마다 따로 만든다.
        for (index, export) in exports.enumerated() {
            var props: [String: Any] = ["source": "sensor_raw", "session_id": session, "day": stamp.string(from: export.day), "days": exports.count,
                                        "day_complete": export.isComplete, "samples_total": encoded, "batches_total": batches.count,
                                        "truncated": truncated, "raw_bytes_uncompressed": totalBytes]
            if let travel = object(export.travel) { props["travel"] = travel }
            if let places = export.places.flatMap({ object($0) }) { props["places"] = places }
            if let actuals = export.actuals.flatMap({ object($0) }) { props["actuals"] = actuals }
            let id = "\(session)-raw-meta-\(index)"
            events.append(PostHogEvent(name: "plan_diagnostics_raw_meta", insertID: id, body: body(name: "plan_diagnostics_raw_meta", insertID: id, properties: props, config: config, distinctID: distinctID, now: now)))
        }
        for (index, batch) in batches.enumerated() {
            let props: [String: Any] = ["source": "sensor_raw", "session_id": session, "batch": index, "batches": batches.count, "samples_count": batch.samples.count,
                                        "day": stamp.string(from: exports[batch.day].day), "bytes": batch.bytes, "samples": batch.samples]
            let id = "\(session)-raw-\(index)"
            events.append(PostHogEvent(name: "plan_diagnostics_raw_batch", insertID: id, body: body(name: "plan_diagnostics_raw_batch", insertID: id, properties: props, config: config, distinctID: distinctID, now: now)))
        }
        return Raw(events: events, batches: batches.count, samples: encoded, truncated: truncated, bytes: totalBytes)
    }
}

/// 보내기 결과를 화면 문구로. 응답 사유는 감싸지 않고 그대로 보인다.
enum PostHogUploadText {
    static func failure(_ result: PostHogSendResult) -> String {
        switch result {
        case .ok: return ""
        case let .network(reason):
            return AppLanguagePreference.text(korean: "실패 · \(reason)", english: "Failed · \(reason)")
        case let .http(code, body):
            let detail = body.isEmpty ? "" : " (\(body.prefix(300)))"
            switch code {
            case 429: return AppLanguagePreference.text(korean: "한도 초과로 거절됨(429) · 나중에 다시\(detail)", english: "Rate limited (429) · try again later\(detail)")
            case 402, 403: return AppLanguagePreference.text(korean: "한도·결제로 거절됨(\(code))\(detail)", english: "Rejected for quota or billing (\(code))\(detail)")
            default: return AppLanguagePreference.text(korean: "실패 · \(code)\(detail)", english: "Failed · \(code)\(detail)")
            }
        }
    }

    /// 다시 시도해도 같은 결과인 응답(재시도 단추를 숨긴다).
    static func isPermanent(_ result: PostHogSendResult) -> Bool {
        if case let .http(code, _) = result { return [400, 401, 413].contains(code) }
        return false
    }
}

/// 보내기. 전송은 주입받아 시험이 네트워크를 타지 않는다. 요청·응답 본문은 어디에도 남기지 않는다.
struct PostHogDiagnosticsUploader: Sendable {
    typealias Send = @Sendable (_ body: Data, _ config: PostHogConfig) async -> PostHogSendResult

    var send: Send

    /// 진행 중인 묶음. `done`에 든 이벤트는 재시도에서 건너뛴다.
    struct Job: Sendable {
        var session: String
        var events: [PostHogEvent]
        var done: Set<String> = []
        var bytes: Int { events.reduce(0) { $0 + $1.body.count } }
    }

    enum Outcome: Equatable, Sendable {
        case success(sent: Int)
        case failure(PostHogSendResult, sent: Int)
    }

    func run(_ job: inout Job, config: PostHogConfig,
             permitted: @Sendable () async -> Bool = { true },
             progress: @Sendable (Int, Int) async -> Void = { _, _ in }) async -> Outcome {
        var sent = 0
        await progress(job.done.count, job.events.count)
        for event in job.events where !job.done.contains(event.insertID) {
            guard !Task.isCancelled, await permitted() else {
                return .failure(.network(AppLanguagePreference.text(korean: "전송 중단 · 다시 시도해 주세요", english: "Upload paused. Please retry.")), sent: sent)
            }
            guard !event.body.isEmpty else {
                return .failure(.network(AppLanguagePreference.text(korean: "전송 자료를 만들지 못했습니다", english: "Could not prepare upload")), sent: sent)
            }
            let result = await send(event.body, config)
            guard result == .ok else { return .failure(result, sent: sent) }
            job.done.insert(event.insertID)
            sent += 1
            await progress(job.done.count, job.events.count)
        }
        return .success(sent: sent)
    }

    /// 실제 전송: `POST https://<host>/batch/`, gzip 본문. 요청·응답은 기록하지 않는다.
    static let live = PostHogDiagnosticsUploader { body, config in
        guard let url = URL(string: "https://\(config.host)/batch/"), let gz = try? TaptionLogGzip.compress(body) else { return .network("요청을 만들지 못했습니다") }
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("gzip", forHTTPHeaderField: "Content-Encoding")
        request.httpBody = gz
        let session = PlanAnalyticsLink.shared
        do {
            let (data, response) = try await session.data(for: request)
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            let text = String(data: data.prefix(300), encoding: .utf8) ?? ""
            if code == 200, text.contains("Ok") || text.isEmpty { return .ok }
            return .http(code, text)
        } catch {
            return .network((error as NSError).localizedDescription)
        }
    }
}

// MARK: 사용 흐름 이벤트 (PHG1208A01)

/// 사용 흐름 이벤트(PHG1208A01, 대표 지시 2026-12-08). 화면이 뜨거나 기능이 끝날 때 그 자리에서 한 건씩 보낸다(자동·백그라운드 전송 없음).
/// 좌표·메모·가게 이름·금액·파일 이름·자유 입력은 속성에 넣지 않는다(AGENTS.md 3절): 허용한 키만 통과하고, 글 값은 짧은 영문 식별자 모양만 통과한다.
/// 키가 없는 빌드에서는 아무것도 하지 않는다. 실패한 이벤트는 다시 보내지 않고 버린다.
/// 앱 target은 파일을 프로젝트에 하나씩 등록하므로 새 파일 대신 PostHog 전송 코드 옆에 둔다.
enum PlanAnalytics {
    static let schema = 1
    static let anonymousIDKey = "plan_analytics_anon_id"

    @MainActor static func anonymousID(defaults: UserDefaults = .standard) -> String {
        if let id = defaults.string(forKey: anonymousIDKey) { return id }
        let id = UUID().uuidString
        defaults.set(id, forKey: anonymousIDKey)
        return id
    }

    enum Screen: String, CaseIterable, Sendable {
        case schedule, goals, review, settings, ledger, travel, assistant, data_protection, day_detail, backup, search, first_run
    }

    enum Channel: String, Sendable { case debug, testflight, appstore }

    enum Outcome: String, Sendable { case ok, fail, cancel }

    /// 기능과 그 동작(닫힌 목록). 목록에 없는 짝은 보내지 않는다.
    enum Feature: String, CaseIterable, Sendable {
        case plan_edit, actual_edit, ledger_entry, trip_plan, assistant_command, bubble_action, backup, map_layer, data_protection, first_run

        var actions: Set<String> {
            switch self {
            case .plan_edit: ["create", "edit", "delete", "move"]
            case .actual_edit: ["create", "edit", "delete"]
            case .ledger_entry: ["add", "edit", "delete"]
            case .trip_plan: ["create", "open", "share"]
            case .assistant_command: ["send", "apply", "reject"]
            case .bubble_action: ["shown", "tap", "dismiss"]
            case .backup: ["export", "restore"]
            case .map_layer: ["switch"]
            case .data_protection: ["log_upload", "raw_upload", "merchant_names_on", "merchant_names_off"]
            case .first_run: ["page_shown", "finished"]
            }
        }
    }

    /// 속성 이름 허용 목록. 여기에 없는 키는 버린다.
    static let allowedKeys: Set<String> = [
        "launch_ms", "is_first_open", "entry", "screen", "from_screen", "stay_ms",
        "feature", "action", "result", "value_bucket", "size_bucket", "bubble_kind", "layer", "page",
        "error_domain", "error_code", "error_type", "operation", "duration_ms",
    ]

    static var channel: Channel {
        #if DEBUG
        return .debug
        #else
        return Bundle.main.appStoreReceiptURL?.lastPathComponent == "sandboxReceipt" ? .testflight : .appstore
        #endif
    }

    /// 앱이 실제로 쓰는 접속 정보. 단위 시험이 앱을 띄울 때는 보내지 않는다(시험이 이벤트 수를 흐리지 않게).
    static var liveConfig: PostHogConfig? {
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil ? PostHogConfig.current : nil
    }

    /// 수를 구간 이름으로. 숫자를 그대로 보내지 않는다.
    static func bucket(_ count: Int) -> String {
        switch count {
        case ..<1: "0"
        case 1: "1"
        case 2...5: "2-5"
        case 6...20: "6-20"
        default: "21+"
        }
    }

    /// 허용한 키와 안전한 값만 남긴다. 글 값은 영문·숫자·`_.+-`로 된 40자 이하만(사람이 쓴 글·파일 이름·주소는 이 모양이 아니다).
    static func sanitized(_ properties: [String: Any]) -> [String: Any] {
        var result: [String: Any] = [:]
        for (key, value) in properties where allowedKeys.contains(key) {
            switch value {
            case let flag as Bool: result[key] = flag
            case let number as Int: result[key] = number
            case let text as String where text.range(of: #"^[A-Za-z0-9_.+-]{1,40}$"#, options: .regularExpression) != nil: result[key] = text
            default: continue
            }
        }
        return result
    }

    /// 이벤트 하나(순수). `$insert_id`는 `<이벤트>-<UUID>`라 같은 요청이 두 번 가도 한 번만 센다.
    static func event(_ name: String, _ properties: [String: Any], config: PostHogConfig, distinctID: String,
                      info: [String: Any]? = Bundle.main.infoDictionary, language: String? = Locale.current.language.languageCode?.identifier,
                      channel: Channel = PlanAnalytics.channel, id: UUID = UUID(), now: Date = .now) -> PostHogEvent {
        var props = sanitized(properties)
        props["schema"] = schema
        props["build_channel"] = channel.rawValue
        if let version = info?["CFBundleShortVersionString"] as? String { props["app_version"] = version }
        if let build = info?["CFBundleVersion"] as? String { props["build"] = build }
        if let language, (2...3).contains(language.count) { props["locale"] = language }
        let insertID = "\(name)-\(id.uuidString)"
        return PostHogEvent(name: name, insertID: insertID,
                            body: PostHogEvents.body(name: name, insertID: insertID, properties: props, config: config, distinctID: distinctID, now: now))
    }

    /// 오류·성능 이벤트 상한: 60초에 60건. 넘으면 버린다.
    struct Throttle: Sendable {
        var limit = 60
        var window: TimeInterval = 60
        private(set) var stamps: [Date] = []
        private(set) var dropped = 0

        mutating func allows(now: Date) -> Bool {
            stamps.removeAll { now.timeIntervalSince($0) >= window }
            guard stamps.count < limit else { dropped += 1; return false }
            stamps.append(now)
            return true
        }
    }

    /// 한 건 보내기. 키가 없으면 조용히 돌아온다. 보냈으면 true(시험용).
    @MainActor @discardableResult
    static func record(_ name: String, _ properties: [String: Any] = [:], config: PostHogConfig? = PlanAnalytics.liveConfig,
                       distinctID: String? = nil, uploader: PostHogDiagnosticsUploader = .live) -> Bool {
        guard let config else { return false }
        let built = event(name, properties, config: config, distinctID: distinctID ?? anonymousID())
        let body = built.body
        Task(priority: .utility) { await deliver(body, config, uploader) }
        return true
    }

    /// 전송은 메인 밖에서 한다. 실패는 다시 보내지 않는다. 요청·응답 본문은 남기지 않는다.
    private nonisolated static func deliver(_ body: Data, _ config: PostHogConfig, _ uploader: PostHogDiagnosticsUploader) async {
        if await uploader.send(body, config) != .ok { await PlanAnalyticsSession.shared.noteDropped() }
    }

    // MARK: 부르는 자리에서 쓰는 짧은 이름

    @MainActor static func appOpen(launchMS: Int?) { PlanAnalyticsSession.shared.appOpen(launchMS: launchMS) }
    @MainActor static func screen(_ screen: Screen) { PlanAnalyticsSession.shared.enter(screen) }
    @MainActor static func left(_ screen: Screen) { PlanAnalyticsSession.shared.leave(screen) }

    @MainActor static func feature(_ feature: Feature, _ action: String, _ outcome: Outcome = .ok, extra: [String: Any] = [:]) {
        guard feature.actions.contains(action) else { return }
        var props = extra
        props["feature"] = feature.rawValue
        props["action"] = action
        props["result"] = outcome.rawValue
        record("feature_used", props)
    }

    /// 사용자에게 실패가 보인 자리에서만 부른다. 설명 글(localizedDescription)은 넣지 않는다.
    @MainActor static func error(_ error: Error, feature: Feature? = nil, screen: Screen? = nil) {
        guard PlanAnalyticsSession.shared.allowsLimited() else { return }
        let nsError = error as NSError
        var props: [String: Any] = ["error_domain": nsError.domain, "error_code": nsError.code, "error_type": String(describing: type(of: error))]
        if let feature { props["feature"] = feature.rawValue }
        if let screen { props["screen"] = screen.rawValue }
        record("error", props)
    }

    @MainActor static func perf(_ operation: String, milliseconds: Int, outcome: Outcome = .ok, sizeBucket: String? = nil,
                                valueBucket: String? = nil) {
        guard PlanAnalyticsSession.shared.allowsLimited() else { return }
        var props: [String: Any] = ["operation": operation, "duration_ms": milliseconds, "result": outcome.rawValue]
        if let sizeBucket { props["size_bucket"] = sizeBucket }
        if let valueBucket { props["value_bucket"] = valueBucket }
        // RVQ1208A02: 어느 화면에서 느렸는지 함께 본다.
        if let screen = PlanAnalyticsSession.shared.current { props["screen"] = screen.rawValue }
        record("perf", props)
    }

    /// 프로세스가 시작된 뒤 지난 ms(RVQ1208A02: 앱 아이콘을 누른 때부터 잰다). 못 읽으면 nil.
    nonisolated static func sinceProcessStartMS(now: Date = .now) -> Int? {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        guard sysctl(&mib, 4, &info, &size, nil, 0) == 0 else { return nil }
        let start = info.kp_proc.p_starttime
        let ms = (now.timeIntervalSince1970 - Double(start.tv_sec) - Double(start.tv_usec) / 1_000_000) * 1_000
        return ms.isFinite && ms >= 0 && ms < 3_600_000 ? Int(ms) : nil
    }

    /// 손짓·팝업 측정(`interaction_stats`)을 PostHog로도 보낼지. 측정용 이름과 매끄러웠던 것(가장 긴 틱 50ms 미만)은 뺀다.
    nonisolated static func reportsInteraction(name: String, maximumMs: Double) -> Bool {
        !name.hasPrefix("bench_") && maximumMs >= 50
    }
}

/// 이번 실행의 화면 흐름(어느 화면에서 왔고 얼마나 머물렀나)과 상한. 저장하지 않는다.
@MainActor
final class PlanAnalyticsSession {
    static let shared = PlanAnalyticsSession()
    static let firstOpenKey = "plan_analytics_first_open_done"

    /// 보내는 길. 시험이 갈아 끼운다.
    private let send: @MainActor (String, [String: Any]) -> Bool

    init(send: @escaping @MainActor (String, [String: Any]) -> Bool = { PlanAnalytics.record($0, $1) }) { self.send = send }

    private var didOpen = false
    private(set) var current: PlanAnalytics.Screen?
    private var enteredAt = Date.now
    private var throttle = PlanAnalytics.Throttle()
    private var lastDropNote = Date.distantPast
    private var droppedSends = 0

    /// 콜드 스타트로 처음 전면이 됐을 때 한 번. 백그라운드 복귀에는 다시 보내지 않는다.
    func appOpen(launchMS: Int?, defaults: UserDefaults = .standard) {
        guard !didOpen else { return }
        didOpen = true
        var props: [String: Any] = ["is_first_open": !defaults.bool(forKey: Self.firstOpenKey), "entry": "direct"]
        if let launchMS { props["launch_ms"] = launchMS }
        if send("app_open", props) { defaults.set(true, forKey: Self.firstOpenKey) }
    }

    /// 화면이 보였다. `from_screen`은 떠난 화면, `stay_ms`는 그 화면에 머문 시간이다. 같은 화면이 이어서 다시 뜨면 보내지 않는다.
    func enter(_ screen: PlanAnalytics.Screen, now: Date = .now) {
        guard screen != current else { return }
        var props: [String: Any] = ["screen": screen.rawValue]
        if let current {
            props["from_screen"] = current.rawValue
            props["stay_ms"] = max(0, Int(now.timeIntervalSince(enteredAt) * 1000))
        }
        current = screen
        enteredAt = now
        _ = send("screen_view", props)
    }

    /// 시트가 닫히면 지도 홈으로 돌아온 것으로 본다.
    func leave(_ screen: PlanAnalytics.Screen) {
        guard screen == current, screen != .schedule else { return }
        enter(.schedule)
    }

    func allowsLimited(now: Date = .now) -> Bool {
        if throttle.allows(now: now) { return true }
        noteDropped(now: now)
        return false
    }

    /// 버린 수는 진단 로그에 1초에 한 번까지만 남긴다.
    func noteDropped(now: Date = .now) {
        droppedSends += 1
        guard now.timeIntervalSince(lastDropNote) >= 1 else { return }
        lastDropNote = now
        TaptionDiagnosticsLog.record("plan_analytics_dropped", fields: ["count": String(droppedSends)])
        droppedSends = 0
    }
}

extension View {
    /// 이 화면이 보일 때 `screen_view`를 한 건 보내고, 닫히면 지도 홈으로 돌아온 것으로 적는다.
    @MainActor func planScreen(_ screen: PlanAnalytics.Screen) -> some View {
        onAppear { PlanAnalytics.screen(screen) }.onDisappear { PlanAnalytics.left(screen) }
    }
}

/// RVQ1208A02(대표 「앱이 너무 느려」): 메인 스레드가 0.4초 넘게 막히면 `perf` `main_hang`으로 보낸다.
/// 메인 밖에서 0.5초마다 메인으로 한 번 건너가 보고, 건너가는 데 늦은 만큼을 막힌 시간으로 본다.
/// 앱이 뒤에 있다 돌아온 사이(앞으로 나온 시각이 잰 시작보다 뒤)는 세지 않는다.
@MainActor
enum PlanMainHangWatch {
    nonisolated static let interval: Duration = .milliseconds(500)
    nonisolated static let threshold: TimeInterval = 0.4

    private static var started = false
    private static var activeSince: TimeInterval = 0
    private static var observer: NSObjectProtocol?

    /// 앱이 켜질 때 한 번. 단위 시험이 앱을 띄울 때는 돌리지 않는다.
    static func start() {
        guard PlanAnalytics.liveConfig != nil, !started else { return }
        started = true
        activeSince = ProcessInfo.processInfo.systemUptime
        observer = NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: nil) { _ in
            Task { @MainActor in activeSince = ProcessInfo.processInfo.systemUptime }
        }
        for (name, value) in [(UIApplication.didEnterBackgroundNotification, false), (UIApplication.willEnterForegroundNotification, true)] {
            _ = NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { _ in
                PlanAnalyticsLink.isForeground.withLock { $0 = value }
            }
        }
        Task(priority: .utility) { await watch() }
    }

    /// 메인 밖에서 돈다(nonisolated async).
    nonisolated private static func watch() async {
        while !Task.isCancelled {
            try? await Task.sleep(for: interval)
            // 뒤에 있을 때는 재지 않으니 본 스레드도 깨우지 않는다(PRF1211A03).
            guard PlanAnalyticsLink.isForeground.withLock({ $0 }) else { continue }
            let sent = ProcessInfo.processInfo.systemUptime
            await MainActor.run { arrived(sent: sent) }
        }
    }

    private static func arrived(sent: TimeInterval) {
        let late = ProcessInfo.processInfo.systemUptime - sent
        guard let ms = hangMS(late: late), UIApplication.shared.applicationState == .active, activeSince < sent else { return }
        PlanAnalytics.perf("main_hang", milliseconds: ms, valueBucket: bucket(ms))
    }

    /// 늦은 시간 → 보낼 ms. 문턱보다 짧거나 1분 넘게 늦은 것(뒤에서 멈춰 있던 것)은 nil.
    nonisolated static func hangMS(late: TimeInterval) -> Int? {
        guard late >= threshold, late < 60 else { return nil }
        return Int(late * 1_000)
    }

    nonisolated static func bucket(_ ms: Int) -> String {
        switch ms {
        case ..<1_000: "400-999"
        case ..<3_000: "1000-2999"
        default: "3000+"
        }
    }
}

/// 분석 전송이 함께 쓰는 연결(이벤트마다 새 연결을 맺지 않는다)과 앱이 앞에 있는지.
enum PlanAnalyticsLink {
    static let shared: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 20
        configuration.timeoutIntervalForResource = 120
        configuration.waitsForConnectivity = false
        return URLSession(configuration: configuration)
    }()

    static let isForeground = OSAllocatedUnfairLock(initialState: true)
}
