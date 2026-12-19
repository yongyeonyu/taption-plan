import Foundation
import Observation
import SwiftUI
import UIKit

/// AI가 보낸 화랑이 말풍선 글(BUB1110A01). `[이름](https://…)` 링크는 이름으로, 맨 https 주소는 호스트로 보인다.
/// 서버(`validate.js`의 `bubbleText`)와 같은 문법 하나로 다시 본다(REV1110A06, `docs/ACTIVITY_RELAY_API.md` 4.2).
/// 글자 수는 유니코드 코드 포인트로 센다: 보이는 글 1~80자(맨 주소는 빼고 링크는 이름만), 전체 300자, 링크 3개, 이름 20자.
struct AssistantBubbleText: Equatable, Sendable {
    struct Link: Equatable, Sendable, Identifiable {
        var label: String
        var url: URL
        /// 같은 링크가 두 번 있어도 줄에서 겹치지 않게 차례를 붙인다.
        var index = 0
        var id: String { "\(index)|\(url.absoluteString)" }
    }

    static let limit = 80
    static let totalLimit = 300
    static let linkLimit = 3
    static let labelLimit = 20

    var display: String
    var links: [Link]

    private static let urlCharacters = #"[A-Za-z0-9\-._~:/?#@!$&*+,;=%]"#
    /// 링크 둘: `[이름](https://…)` 또는 맨 `https://…`(scheme은 대소문자 무관). 왼쪽부터 찾는다.
    private static let link = try? NSRegularExpression(
        pattern: #"\[([^\[\]<>\\]*)\]\((https://"# + urlCharacters + #"+)\)|(?<![A-Za-z0-9+.\-])(https://"# + urlCharacters + "+)",
        options: .caseInsensitive
    )
    private static let host = try? NSRegularExpression(pattern: #"^[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)*\.[a-z]{2,}$"#)
    /// 링크 밖에 남은 `글자들:` + 공백 아닌 글자는 다른 scheme으로 본다(tel:1, http://, ETA:15, 못 읽은 https:).
    private static let scheme = try? NSRegularExpression(pattern: #"(?<![A-Za-z0-9+.\-])[A-Za-z][A-Za-z0-9+.\-]*:(?=\S)"#)
    /// 이름이 주소처럼 보이면 안 된다: `://`, `www.`, 글자·숫자 + 점 + 영문 2자 이상(apple.com).
    private static let addressLikeLabel = try? NSRegularExpression(
        pattern: #"://|www[.．。｡]|[\p{L}\p{N}][.．。｡][A-Za-z]{2,}"#, options: .caseInsensitive
    )
    private static let badPercent = try? NSRegularExpression(pattern: "%(?![0-9A-Fa-f]{2})")

    init?(_ raw: String) {
        guard let text = Self.cleaned(raw), !text.contains("\\"), let link = Self.link, let scheme = Self.scheme else { return nil }
        let source = text as NSString
        var display = "", visible = "", total = 0, links: [Link] = []
        var last = 0
        func plain(_ range: NSRange) {
            let chunk = source.substring(with: range)
            display += chunk
            visible += chunk
            total += chunk.unicodeScalars.count
        }
        for match in link.matches(in: text, range: NSRange(location: 0, length: source.length)) {
            plain(NSRange(location: last, length: match.range.location - last))
            if match.range(at: 2).location != NSNotFound {
                let label = source.substring(with: match.range(at: 1))
                guard let url = Self.https(source.substring(with: match.range(at: 2))), Self.isLabel(label) else { return nil }
                links.append(Link(label: label, url: url))
                display += label
                visible += label
                total += label.unicodeScalars.count + url.absoluteString.unicodeScalars.count + 4
                last = match.range.location + match.range.length
            } else {
                // 끝의 문장 부호는 주소가 아니라 글이다.
                let bare = Self.droppingTrailingPunctuation(source.substring(with: match.range(at: 3)))
                guard let url = Self.https(bare), let host = url.host() else { return nil }
                links.append(Link(label: host, url: url))
                display += host
                total += url.absoluteString.unicodeScalars.count
                last = match.range.location + (bare as NSString).length
            }
        }
        plain(NSRange(location: last, length: source.length - last))
        let shown = visible.trimmingCharacters(in: .whitespaces)
        guard scheme.firstMatch(in: visible, range: NSRange(location: 0, length: (visible as NSString).length)) == nil,
              visible.rangeOfCharacter(from: CharacterSet(charactersIn: "[]<>\\")) == nil,
              links.count <= Self.linkLimit, (1...Self.limit).contains(shown.unicodeScalars.count), total <= Self.totalLimit else { return nil }
        self.display = display
        self.links = links.enumerated().map { Link(label: $1.label, url: $1.url, index: $0) }
    }

    /// 보이지 않는 글자(제어 Cc·서식 Cf·줄/문단 구분 Zl·Zp)를 지우고 앞뒤 공백을 자른다. 방향 바꿈 글자로 주소를 속이지 못한다.
    static func cleaned(_ raw: String) -> String? {
        let hidden: Set<Unicode.GeneralCategory> = [.control, .format, .lineSeparator, .paragraphSeparator]
        let kept = raw.unicodeScalars.filter { !hidden.contains($0.properties.generalCategory) }
        let text = String(String.UnicodeScalarView(kept)).trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }

    private static func droppingTrailingPunctuation(_ text: String) -> String {
        var result = Substring(text)
        while let last = result.last, ".,;:!?".contains(last) { result = result.dropLast() }
        return String(result)
    }

    static func isLabel(_ label: String) -> Bool {
        guard !label.trimmingCharacters(in: .whitespaces).isEmpty, label.unicodeScalars.count <= labelLimit, let pattern = addressLikeLabel else { return false }
        return pattern.firstMatch(in: label, range: NSRange(location: 0, length: (label as NSString).length)) == nil
    }

    /// https 주소 하나. 호스트는 ASCII 도메인만(IP·퓨니코드 `xn--`·계정 `@` 없음), 포트는 숫자, `%`는 16진수 두 자리와 함께.
    /// 여는 주소는 scheme과 호스트를 소문자로 맞춘다.
    static func https(_ text: String) -> URL? {
        guard text.lowercased().hasPrefix("https://"), let hostPattern = host, let badPercent else { return nil }
        let rest = String(text.dropFirst("https://".count))
        let authority = String(rest.prefix { !"/?#".contains($0) }).lowercased()
        let parts = authority.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
        let portOK = parts.count == 1 || ((1...5).contains(parts[1].count) && parts[1].allSatisfy { $0.isASCII && $0.isNumber })
        guard let name = parts.first, parts.count <= 2, portOK else { return nil }
        guard hostPattern.firstMatch(in: name, range: NSRange(location: 0, length: (name as NSString).length)) != nil, name.count <= 253,
              !name.split(separator: ".").contains(where: { $0.hasPrefix("xn--") || $0.count > 63 }),
              badPercent.firstMatch(in: rest, range: NSRange(location: 0, length: (rest as NSString).length)) == nil,
              let url = URL(string: "https://" + authority + rest.dropFirst(authority.count)),
              url.scheme == "https", url.host() == name, url.user() == nil, url.password() == nil else { return nil }
        return url
    }
}

/// 말풍선 하나. 그날 그 시각 사이에 활동 이름 대신 보인다.
/// BUB1110A02: routine은 기록으로 남아 재생·사이드바 핸들로 그 시각을 보면 다시 보인다.
/// event는 앱을 켤 때 한 번 맨 앞에 보이고(BUB1120A01, `AssistantBubbleLaunchReveal`) 시간대 말풍선으로 넘어가며, 날이 지나면 기기에서 지운다.
struct AssistantBubble: Codable, Equatable, Identifiable, Sendable {
    typealias Kind = AssistantBubbleKind

    var id = UUID()
    var start: Date
    var end: Date
    var text: String
    var hidden = false
    var kind: Kind = .routine
    var createdAt: Date?

    var parsed: AssistantBubbleText? { AssistantBubbleText(text) }

    init(id: UUID = UUID(), start: Date, end: Date, text: String, hidden: Bool = false, kind: Kind = .routine, createdAt: Date? = .now) {
        self.id = id
        self.start = start
        self.end = end
        self.text = text
        self.hidden = hidden
        self.kind = kind
        self.createdAt = createdAt
    }

    /// 예전 파일(kind·createdAt 없음)도 읽는다.
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        start = try values.decode(Date.self, forKey: .start)
        end = try values.decode(Date.self, forKey: .end)
        text = try values.decode(String.self, forKey: .text)
        hidden = try values.decodeIfPresent(Bool.self, forKey: .hidden) ?? false
        kind = (try? values.decodeIfPresent(Kind.self, forKey: .kind)) ?? .routine
        createdAt = try values.decodeIfPresent(Date.self, forKey: .createdAt)
    }
}

/// 하루 48개까지 기기 파일에 두고, 같은 내용을 앱 DB(`assistant-bubble` 기록, 월별 백업에 들어감)에도 남긴다(BUB1110A02).
/// routine은 지우지 않고, event는 그날이 지나면 지운다. 기록(활동·메모)은 바꾸지 않는다.
@MainActor
enum AssistantBubbleStore {
    static let dayLimit = 48

    static var url: URL {
        #if DEBUG && targetEnvironment(simulator)
        if let folder = BubbleRestartPreview.folder { return folder.appendingPathComponent("bubbles.json") }
        #endif
        return AssistantActionLog.url.deletingLastPathComponent().appendingPathComponent("assistant-bubbles.json")
    }

    static func load(from file: URL = url) -> [AssistantBubble] {
        read(from: file) ?? []
    }

    /// 파일이 없으면 빈 목록, 있는데 읽지 못하면(잠금 중·깨짐) nil. nil을 빈 목록으로 보고 쓰면 남은 말풍선이 사라진다(REL1128A01).
    static func read(from file: URL = url) -> [AssistantBubble]? {
        snapshot(file)?.bubbles
    }

    static func snapshot(_ file: URL) -> AssistantBubbleArchive.Snapshot? {
        guard FileManager.default.fileExists(atPath: file.path) else { return .init() }
        guard let data = try? Data(contentsOf: file, options: .mappedIfSafe),
              var value = AssistantBubbleArchive.decode(data) else { return nil }
        if file == url {
            if AssistantBubbleArchive.isCommitted(value) { value.pending = [] }
            else { AssistantBubbleArchive.schedule(value) }
        }
        return value
    }

    /// 읽을 수 없는 파일은 건드리지 않고, 깨진 파일은 옆에 보관한다.
    static func editable(_ file: URL = url) -> AssistantBubbleArchive.Snapshot? {
        if let stored = snapshot(file) { return stored }
        guard let data = try? Data(contentsOf: file),
              (try? data.write(to: file.appendingPathExtension("unreadable"), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])) != nil
        else { return nil }
        return .init()
    }

    @discardableResult
    static func save(_ bubbles: [AssistantBubble], to file: URL = url, previous: AssistantBubbleArchive.Snapshot? = nil) -> Bool {
        guard let old = previous ?? snapshot(file) else { return false }
        let value = old.replacing(with: bubbles)
        let written = TaptionDiagnosticsLog.attempt("assistant_bubble_save") {
            let data = try JSONEncoder().encode(value)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            return true
        }
        guard written == true else { return false }
        if file == url { AssistantBubbleArchive.schedule(value) }
        AssistantBubbleBoard.current.replace(bubbles, file: file)
        return true
    }

    /// 날이 지난 event. 그날 끝(다음 날 0시)이 지나면 지운다.
    static func isExpired(_ bubble: AssistantBubble, now: Date = .now, calendar: Calendar = .autoupdatingCurrent) -> Bool {
        guard bubble.kind == .event else { return false }
        return bubble.end <= calendar.startOfDay(for: now) || !calendar.isDate(bubble.start, inSameDayAs: now) && bubble.start < calendar.startOfDay(for: now)
    }

    /// 앱을 켤 때·날이 바뀔 때 부른다. 지울 것이 없으면 쓰지 않는다.
    static func cleanExpired(now: Date = .now, calendar: Calendar = .autoupdatingCurrent, file: URL = url) {
        guard let stored = editable(file) else { return }
        let bubbles = stored.bubbles
        let kept = bubbles.filter { !isExpired($0, now: now, calendar: calendar) }
        if kept.count != bubbles.count { save(kept, to: file, previous: stored) }
    }

    enum AddFailure: String, Error {
        case dayLimit = "bubble_limit"
        case storage = "bubble_save_failed"
    }

    static func insert(_ bubble: AssistantBubble, now: Date = .now, calendar: Calendar = .autoupdatingCurrent,
                       file: URL = url) -> Result<AssistantBubble, AddFailure> {
        guard let stored = editable(file) else { return .failure(.storage) }
        var bubbles = stored.bubbles.filter { !isExpired($0, now: now, calendar: calendar) }
        guard bubbles.lazy.filter({ calendar.isDate($0.start, inSameDayAs: bubble.start) }).prefix(dayLimit).count < dayLimit
        else { return .failure(.dayLimit) }
        bubbles.append(bubble)
        return save(bubbles, to: file, previous: stored) ? .success(bubble) : .failure(.storage)
    }

    static func add(_ bubble: AssistantBubble, now: Date = .now, calendar: Calendar = .autoupdatingCurrent, file: URL = url) -> AssistantBubble? {
        try? insert(bubble, now: now, calendar: calendar, file: file).get()
    }

    @discardableResult
    static func remove(_ id: UUID, file: URL = url) -> Bool {
        guard let stored = snapshot(file) else { return false }
        let bubbles = stored.bubbles
        guard bubbles.contains(where: { $0.id == id }) else { return true }
        return save(bubbles.filter { $0.id != id }, to: file, previous: stored)
    }

    static func hide(_ id: UUID, file: URL = url) {
        guard let stored = editable(file) else { return }
        let bubbles = stored.bubbles
        guard bubbles.contains(where: { $0.id == id && !$0.hidden }) else { return }
        save(bubbles.map { var copy = $0; if copy.id == id { copy.hidden = true }; return copy }, to: file, previous: stored)
    }

    /// 그 시각에 보일 말풍선(BUB1110A02). 1순위 그날의 event(시간대가 있으면 그 안), 2순위 그 시각의 routine.
    /// 겹치면 늦게 시작한 것. 3순위(대분류 기본 문구)는 `MapHomeDefaultBubblePool`이 맡는다.
    static func active(at now: Date, in bubbles: [AssistantBubble]) -> AssistantBubble? {
        let shown = valid(at: now, in: bubbles)
        return shown.filter { $0.kind == .event }.max { $0.start < $1.start }
            ?? shown.filter { $0.kind == .routine }.max { $0.start < $1.start }
    }
}

extension AssistantBubbleStore {
    /// 그 시각에 창 안에 있고 숨기지 않았으며 글이 읽히는 것.
    nonisolated static func valid(at now: Date, in bubbles: [AssistantBubble]) -> [AssistantBubble] {
        bubbles.filter { !$0.hidden && $0.start <= now && now < $0.end && $0.parsed != nil }
    }
}

/// 오늘의 event 하나를 켤 때 한 번 보여 주고 시간대 말풍선으로 넘기는 규칙(BUB1120A01). 시계·싱글턴 없이 시험한다.
enum AssistantBubbleLaunchReveal {
    /// event를 먼저 보여 주는 시간(초). 다른 곳에 10을 흩어 쓰지 않는다.
    static let seconds: TimeInterval = 10
    struct Session: Equatable { var bubbleID: UUID; var until: Date }

    /// 켤 때 연출할 event. 지금 창 안의 것 중 늦게 시작한 하나(`excluding`은 이미 보여 준 것). 없으면 nil.
    static func start(at now: Date, in bubbles: [AssistantBubble], excluding: Set<UUID> = [], seconds: TimeInterval = seconds) -> Session? {
        guard let event = AssistantBubbleStore.valid(at: now, in: bubbles)
            .filter({ $0.kind == .event && !excluding.contains($0.id) }).max(by: { $0.start < $1.start }) else { return nil }
        return Session(bubbleID: event.id, until: now.addingTimeInterval(seconds))
    }

    /// 지금 보일 말풍선. 연출 중이면 그 event, 아니면 event를 뺀 시간대 말풍선(routine).
    static func shown(at now: Date, in bubbles: [AssistantBubble], session: Session?) -> AssistantBubble? {
        let valid = AssistantBubbleStore.valid(at: now, in: bubbles)
        if let session, now < session.until, let event = valid.first(where: { $0.id == session.bubbleID && $0.kind == .event }) { return event }
        return valid.filter { $0.kind == .routine }.max { $0.start < $1.start }
    }
}

/// 시작 시각 순으로 찾아 겹치는 긴 말풍선도 빠뜨리지 않는다.
struct AssistantBubbleTimeline {
    private let sorted: [AssistantBubble]
    private let latestEnds: [Date]
    var isEmpty: Bool { sorted.isEmpty }

    init(_ values: [AssistantBubble]) {
        sorted = values.sorted { $0.start < $1.start }
        var latest = Date.distantPast
        latestEnds = sorted.map { latest = max(latest, $0.end); return latest }
    }

    private func boundary(_ included: (Date) -> Bool) -> Int {
        var low = 0, high = sorted.count
        while low < high {
            let mid = low + (high - low) / 2
            if included(sorted[mid].start) { low = mid + 1 } else { high = mid }
        }
        return low
    }

    func overlapping(_ time: Date) -> [AssistantBubble] {
        let end = boundary { $0 <= time }
        var start = end
        while start > 0 && latestEnds[start - 1] > time { start -= 1 }
        return sorted[start..<end].filter { $0.end > time }
    }

    func starting(in span: DateInterval) -> [AssistantBubble] {
        let first = boundary { $0 < span.start }
        let last = boundary { $0 < span.end }
        return Array(sorted[first..<last])
    }
}

/// 지금 말풍선. 바뀔 때만 값을 바꿔 말풍선 뷰만 다시 그린다.
/// 파일은 처음 한 번과 저장할 때만 읽고, 시간 창은 메모리의 목록으로 본다(REV1110A06).
@MainActor
@Observable
final class AssistantBubbleBoard {
    static let current = AssistantBubbleBoard()
    var searchPhrase: String?
    private(set) var active: AssistantBubble?
    @ObservationIgnored private var file = AssistantBubbleStore.url
    @ObservationIgnored private var timeline: AssistantBubbleTimeline?

    private func loadTimeline() -> AssistantBubbleTimeline? {
        if let timeline { return timeline }
        timeline = AssistantBubbleStore.read(from: file).map(AssistantBubbleTimeline.init)
        return timeline
    }

    func videoBubbles(on day: Date, calendar: Calendar = .current) -> [AssistantBubble] {
        guard let span = calendar.dateInterval(of: .day, for: day) else { return [] }
        return loadTimeline()?.starting(in: span) ?? []
    }

    var text: AssistantBubbleText? { active?.parsed }
    /// 재생·사이드바 핸들이 보여 주는 시각(BUB1110A02). nil이면 지금.
    @ObservationIgnored private(set) var viewedTime: Date?
    @ObservationIgnored private var triedArchive = false

    // 켤 때 연출(BUB1120A01). 세션 상태는 이 보드에만 있고 저장하지 않는다(다음 실행은 새 세션).
    @ObservationIgnored private var reveal: AssistantBubbleLaunchReveal.Session?
    @ObservationIgnored private var revealed: Set<UUID> = []
    @ObservationIgnored private var revealPending = false
    @ObservationIgnored private var revealArmed = false
    @ObservationIgnored private var coldRequested = false
    @ObservationIgnored private var sawBackground = false
    @ObservationIgnored private var revealTask: Task<Void, Never>?

    /// 앱이 처음 전면에 올랐다. 한 실행에 한 번만 받는다(지도 화면이 다시 만들어져도 새 시작이 아니다).
    func noteColdLaunch() {
        guard !coldRequested else { return }
        coldRequested = true
        requestReveal()
    }

    /// 장면 단계가 바뀌었다. 백그라운드를 다녀온 전면 복귀만 새 시작이고, 알림 센터 같은 `.inactive`는 아니다.
    func noteScene(background: Bool, active: Bool) {
        if background { sawBackground = true }
        if active, sawBackground { sawBackground = false; requestReveal() }
    }

    private func requestReveal() {
        revealPending = true
        revealArmed = false
        reveal = nil
        revealTask?.cancel()
    }

    /// 지도가 실제로 보이는 때(잠금·덮개 없음)에 시작한다. 이미 시작했거나 과거 시각을 보는 중이면 하지 않는다.
    func startPendingReveal(covered: Bool, now: Date = .now) {
        guard revealPending, !covered, viewedTime == nil else { return }
        revealPending = false
        revealArmed = true
        revealed = []
        refresh(now: now)
    }

    /// 연출 중이면 곧바로 시간대 말풍선으로 넘기고 true(말풍선 누름).
    @discardableResult
    func endLaunchReveal(now: Date = .now) -> Bool {
        guard reveal != nil else { return false }
        reveal = nil
        revealTask?.cancel()
        refresh(now: now)
        return true
    }

    private func beginReveal(_ session: AssistantBubbleLaunchReveal.Session, now: Date) {
        reveal = session
        revealed.insert(session.bubbleID)
        revealTask?.cancel()
        let wait = max(session.until.timeIntervalSince(now), 0)
        revealTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(wait))
            if !Task.isCancelled { self?.refresh() }
        }
    }

    func refresh(now: Date = .now) {
        // 읽지 못한 결과는 담아 두지 않고 다음에 다시 읽는다.
        let read = loadTimeline()
        let list = read?.overlapping(viewedTime ?? now) ?? []
        let next: AssistantBubble?
        if let viewedTime {
            next = AssistantBubbleStore.active(at: viewedTime, in: list)
        } else {
            if let session = reveal, now >= session.until { reveal = nil }
            // 켠 뒤에 창이 열린 새 event(항공편 등)도 한 번 먼저 보여 준다. 같은 event는 이 실행에서 다시 오지 않는다.
            if reveal == nil, revealArmed,
               let session = AssistantBubbleLaunchReveal.start(at: now, in: list, excluding: revealed) { beginReveal(session, now: now) }
            next = AssistantBubbleLaunchReveal.shown(at: now, in: list, session: reveal)
        }
        if next != active { active = next }
        // 새 기기·백업 복원처럼 파일이 비었으면 앱 DB에서 한 번 되살린다.
        if read?.isEmpty == true, !triedArchive, file == AssistantBubbleStore.url {
            triedArchive = true
            Task { @MainActor in
                let stored = await AssistantBubbleArchive.all()
                if !stored.isEmpty, let current = AssistantBubbleStore.snapshot(AssistantBubbleStore.url),
                   current.bubbles.isEmpty, current.pending.isEmpty {
                    AssistantBubbleStore.save(stored, to: AssistantBubbleStore.url, previous: .init(bubbles: stored))
                }
            }
        }
    }

    /// 지도 화랑이가 보여 주는 시각을 바꾼다. 같은 분이면 아무것도 하지 않는다.
    func show(at time: Date?) {
        let minute = time.map { floor($0.timeIntervalSinceReferenceDate / 60) }
        guard minute != viewedTime.map({ floor($0.timeIntervalSinceReferenceDate / 60) }) else { return }
        viewedTime = time
        if time != nil { reveal = nil; revealTask?.cancel() } // 과거 시각을 보면 연출은 취소
        refresh()
    }

    /// 저장한 목록을 받아 다시 고른다. 다른 파일(시험)의 저장은 무시한다.
    func replace(_ list: [AssistantBubble], file saved: URL, now: Date = .now) {
        guard saved == file else { return }
        timeline = AssistantBubbleTimeline(list)
        refresh(now: now)
    }
}

/// 말풍선 글 폭 재기와 VoiceOver 글(REV1110A06). 화면에 쓰는 글꼴(`Font.taptionFixed`)과 같은 글꼴로 재고,
/// 화면 전체가 아니라 앱 창의 폭을 기준으로 한다(iPad 분할 화면).
@MainActor
enum AssistantBubbleLayout {
    static func font(size: CGFloat, weight: UIFont.Weight = .semibold) -> UIFont {
        let name: String? = switch TaptionFont.packScript {
        case .selected: TaptionFont.current.name(for: .semibold)
        case .latinFallback: TaptionFont.pretendard.name(for: .semibold)
        case .system: nil
        }
        return name.flatMap { UIFont(name: $0, size: size) } ?? .systemFont(ofSize: size, weight: weight)
    }

    /// 앱 창의 폭. 창을 찾지 못하면 좁은 화면 값으로 둔다.
    static var windowWidth: CGFloat {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        return scene?.keyWindow?.bounds.width ?? scene?.coordinateSpace.bounds.width ?? 320
    }

    /// 아래로 늘어나는 최대 줄 수(대표 결정 2026-11-11: 옆으로 좁게, 아래로 길게).
    static let maxLines = 8
    /// 한 줄에 들어가는 글자 수(한글 기준).
    static let wrapCharacters = 10

    /// 글 폭. 10자 안팎에서 접어 아래로 늘리고(BBL1111A01), 여덟 줄에 안 들어갈 때만 창 폭의 60%까지 넓힌다.
    /// `padding`은 말풍선 좌우 여백 합.
    static func width(_ text: String, size: CGFloat, padding: CGFloat = 16, container: CGFloat? = nil) -> CGFloat {
        let attributes: [NSAttributedString.Key: Any] = [.font: font(size: size)]
        let measured = ceil((text as NSString).size(withAttributes: attributes).width) + 2
        let wrap = ceil((String(repeating: "가", count: wrapCharacters) as NSString).size(withAttributes: attributes).width) + 2
        guard measured > wrap else { return max(1, measured) }
        let wide = (container ?? windowWidth) * 0.6 - padding
        // 줄이 단어 사이에서 끊겨 남는 자리를 글자 두 개만큼 둔다.
        let fullLines = ceil(measured / CGFloat(maxLines)) + size * 2
        return max(1, min(max(wrap, wide), max(wrap, fullLines)))
    }
}

/// 지도 아래 링크 줄(BUB1110A01). 말풍선 자체는 누를 수 없고, 링크와 숨기기는 여기서 한다.
/// 지도의 말풍선은 VoiceOver가 읽지 못하므로 말풍선 글도 여기서 읽어 주고, 새 말풍선이 뜨면 알린다(REV1110A06).
struct AssistantBubbleLinkBar: View {
    let language: MapHomeLanguage
    @State private var pending: AssistantBubbleText.Link?
    private var board: AssistantBubbleBoard { .current }

    var body: some View {
        if let bubble = board.active, let text = bubble.parsed {
            let spoken = language.text("AI 말풍선: \(text.display)", "AI speech bubble: \(text.display)")
            HStack(spacing: 0) {
                // 보이지 않는 한 점. VoiceOver가 말풍선 글을 읽고 숨길 수 있게 한다.
                Color.clear.frame(width: 1, height: 1)
                    .accessibilityElement()
                    .accessibilityLabel(spoken)
                    .accessibilityAction(named: language.text("이 말풍선 숨기기", "Hide this bubble")) { AssistantBubbleStore.hide(bubble.id) }
                if !text.links.isEmpty { bar(bubble, text) }
            }
            .task(id: bubble.id) { UIAccessibility.post(notification: .announcement, argument: spoken) }
        }
    }

    private func bar(_ bubble: AssistantBubble, _ text: AssistantBubbleText) -> some View {
        HStack(spacing: 6) {
            ForEach(text.links) { link in
                Button { pending = link } label: { Label(link.label, systemImage: "link").lineLimit(1) }
            }
            Button { AssistantBubbleStore.hide(bubble.id) } label: { Image(systemName: "xmark") }
                .accessibilityLabel(language.text("이 말풍선 숨기기", "Hide this bubble"))
        }
        .font(.taptionFixed(size: TaptionType.scaled(TaptionType.caption), weight: .semibold))
        .buttonStyle(.bordered)
        .padding(6)
        .mapHomeGlass(in: Capsule())
        .alert(language.text("이 주소를 열까요?", "Open this address?"), isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } })) {
            Button(language.text("열기", "Open")) {
                // 대문자 scheme(HTTPS://)도 열 수 있게 소문자로 견준다.
                if let url = pending?.url, url.scheme?.lowercased() == "https" { UIApplication.shared.open(url) }
                pending = nil
            }
            Button(language.text("취소", "Cancel"), role: .cancel) { pending = nil }
        } message: {
            Text(pending?.url.host() ?? "")
        }
    }
}

/// 말풍선을 앱 DB에도 남긴다(BUB1110A02). 건강 기록 가져오기처럼 같은 SQLite에 자기 종류로 두어
/// 월별 백업에 함께 들어간다. 파일이 지워져도(새 기기·복원) 여기서 되살린다.
enum AssistantBubbleArchive {
    static let kind = "assistant-bubble"
    struct Change: Codable, Sendable {
        let id: UUID
        let start: Date
        let end: Date
        let updated: Date
        let deleted: Bool
    }

    /// 본문은 한 번만 저장한다. 삭제한 것은 백업의 월과 삭제 표시를 복구할 정보만 남긴다.
    struct Snapshot: Codable, Sendable {
        var revision = UUID()
        var bubbles: [AssistantBubble] = []
        var pending: [Change] = []

        func replacing(with next: [AssistantBubble], now: Date = .now) -> Self {
            var before = Dictionary(bubbles.map { ($0.id, $0) }, uniquingKeysWith: { $1 })
            var changes = Dictionary(pending.map { ($0.id, $0) }, uniquingKeysWith: { $1 })
            func mark(_ bubble: AssistantBubble, deleted: Bool) {
                let previous = changes[bubble.id]?.updated.timeIntervalSince1970
                let updated = previous.map { Date(timeIntervalSince1970: max(now.timeIntervalSince1970, $0.nextUp)) } ?? now
                changes[bubble.id] = Change(id: bubble.id, start: bubble.start, end: bubble.end, updated: updated, deleted: deleted)
            }
            for bubble in next where before.removeValue(forKey: bubble.id) != bubble { mark(bubble, deleted: false) }
            for bubble in before.values { mark(bubble, deleted: true) }
            return Snapshot(bubbles: next, pending: Array(changes.values))
        }

        @discardableResult
        func flush(to store: TaptionStoreV2) async throws -> Int {
            guard !pending.isEmpty else { return 0 }
            let index = Dictionary(bubbles.map { ($0.id, $0) }, uniquingKeysWith: { $1 })
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            let rows = try pending.map { change -> TaptionStoreRecord in
                let body: String
                if change.deleted { body = "{}" }
                else {
                    guard let bubble = index[change.id] else { throw CocoaError(.fileReadCorruptFile) }
                    body = String(decoding: try encoder.encode(bubble), as: UTF8.self)
                }
                var row = TaptionStoreRecord(id: change.id.uuidString, kind: AssistantBubbleArchive.kind,
                                             start: change.start, end: change.end, updatedAt: change.updated,
                                             origin: .imported, body: body)
                row.isDeleted = change.deleted
                return row
            }
            return try await store.upsertRecordsKeepingNewer(rows)
        }
    }

    static func decode(_ data: Data) -> Snapshot? {
        let decoder = JSONDecoder()
        if let snapshot = try? decoder.decode(Snapshot.self, from: data) { return snapshot }
        guard let old = try? decoder.decode([AssistantBubble].self, from: data) else { return nil }
        return Snapshot(bubbles: old)
    }

    private static var committedKey: String {
        #if DEBUG && targetEnvironment(simulator)
        if BubbleRestartPreview.folder != nil { return "test.bubble.archive.revision" }
        #endif
        return "assistantBubbleArchiveRevision"
    }

    static func database() throws -> TaptionStoreV2 {
        #if DEBUG && targetEnvironment(simulator)
        if let folder = BubbleRestartPreview.folder {
            return try TaptionStoreV2.shared(at: folder.appendingPathComponent("isolated.sqlite"))
        }
        #endif
        return try TaptionStoreV2.applicationSupport()
    }

    @MainActor private static var pendingWrite: Task<Void, Never>?
    @MainActor private static var scheduled: UUID?

    @MainActor static func isCommitted(_ value: Snapshot) -> Bool {
        value.pending.isEmpty || UserDefaults.standard.string(forKey: committedKey) == value.revision.uuidString
    }

    @MainActor static func schedule(_ value: Snapshot) {
        guard !isCommitted(value), scheduled != value.revision else { return }
        let previous = pendingWrite
        scheduled = value.revision
        pendingWrite = Task(priority: .utility) {
            await previous?.value
            guard scheduled == value.revision else { return }
            defer { if scheduled == value.revision { scheduled = nil } }
            do {
                try await value.flush(to: database())
                UserDefaults.standard.set(value.revision.uuidString, forKey: committedKey)
            } catch {
                TaptionDiagnosticsLog.recordFailure("assistant_bubble_archive", error)
            }
        }
    }

    @MainActor static func waitForWrites() async {
        await pendingWrite?.value
    }

    static func all() async -> [AssistantBubble] {
        await pendingWrite?.value
        guard let store = try? database(),
              let rows = try? await store.records(kind: kind) else { return [] }
        let decoder = JSONDecoder()
        return rows.compactMap { try? decoder.decode(AssistantBubble.self, from: Data($0.body.utf8)) }.sorted { $0.start < $1.start }
    }
}

#if DEBUG && targetEnvironment(simulator)
struct BubbleRestartPreview: View {
    nonisolated static let folder: URL? = {
        guard ProcessInfo.processInfo.arguments.contains("-bubbleRestartPreview"),
              let name = ProcessInfo.processInfo.environment["BUBBLE_RUN_ID"], let id = UUID(uuidString: name) else { return nil }
        return FileManager.default.temporaryDirectory.appendingPathComponent(id.uuidString, isDirectory: true)
    }()
    @State private var status = "준비 중"

    var body: some View {
        Text(status).task {
            do {
                guard let folder = Self.folder else { return }
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                let store = try AssistantBubbleArchive.database()
                let file = AssistantBubbleStore.url
                if ProcessInfo.processInfo.arguments.contains("-stageBubbleWrite") {
                    let now = Date()
                    let one = AssistantBubble(start: now, end: now.addingTimeInterval(60), text: "시험")
                    let two = AssistantBubble(start: now, end: now.addingTimeInterval(60), text: "보관")
                    let original = AssistantBubbleArchive.Snapshot().replacing(with: [one], now: now.addingTimeInterval(-60))
                    try await original.flush(to: store)
                    // 다른 파일에 저장해 자동 반영을 멈추고, 원자적 교체 직후 종료 시점을 재현한다.
                    let staged = folder.appendingPathComponent("staged.json")
                    guard AssistantBubbleStore.save([two], to: staged, previous: original) else { return }
                    try FileManager.default.moveItem(at: staged, to: file)
                    status = "파일만 변경"
                } else {
                    guard AssistantBubbleStore.load().map(\.text) == ["보관"] else { return }
                    let live = await AssistantBubbleArchive.all()
                    let rows = try await store.recordsIncludingDeleted(kind: AssistantBubbleArchive.kind)
                    guard live.map(\.text) == ["보관"], rows.count == 2, rows.filter(\.isDeleted).count == 1,
                          AssistantBubbleStore.snapshot(file)?.pending.isEmpty == true else { return }
                    status = "DB 복구 확인"
                }
            } catch { status = "시험 저장 실패" }
        }
    }
}
#endif


/// 월별 백업은 SQLite를 읽는다. 복원 뒤에는 다른 달의 파일 전용 기록도 유지한다.
@MainActor
struct AssistantBubbleBackup {
    let store: TaptionStoreV2
    let file: URL

    func flush() async throws {
        if file == AssistantBubbleStore.url { await AssistantBubbleArchive.waitForWrites() }
        guard let current = AssistantBubbleStore.snapshot(file) else { throw CocoaError(.fileReadCorruptFile) }
        if !current.pending.isEmpty { try await current.flush(to: store) }
    }

    func reload(month: TaptionBackupMonth, calendar: Calendar, now: Date) async throws {
        guard let bounds = month.interval(calendar: calendar) else { throw CocoaError(.fileReadCorruptFile) }
        let range = DateInterval(start: bounds.start, end: bounds.end)
        for _ in 0..<3 {
            guard let saved = AssistantBubbleStore.snapshot(file) else { throw CocoaError(.fileReadCorruptFile) }
            if !saved.pending.isEmpty { try await saved.flush(to: store) }
            let rows = try await store.recordsIncludingDeleted(kind: AssistantBubbleArchive.kind, in: range)
            guard !rows.isEmpty else { return }
            guard let latest = AssistantBubbleStore.snapshot(file) else { throw CocoaError(.fileReadCorruptFile) }
            guard latest.bubbles == saved.bubbles else { continue }
            var merged = Dictionary(saved.bubbles.map { ($0.id, $0) }, uniquingKeysWith: { $1 })
            let decoder = JSONDecoder()
            for row in rows {
                guard let id = UUID(uuidString: row.id) else { throw CocoaError(.fileReadCorruptFile) }
                if row.isDeleted { merged[id] = nil; continue }
                let bubble = try decoder.decode(AssistantBubble.self, from: Data(row.body.utf8))
                guard bubble.id == id else { throw CocoaError(.fileReadCorruptFile) }
                merged[id] = AssistantBubbleStore.isExpired(bubble, now: now, calendar: calendar) ? nil : bubble
            }
            var result = saved.bubbles.compactMap { merged.removeValue(forKey: $0.id) }
            result += merged.values.sorted { ($0.start, $0.id.uuidString) < ($1.start, $1.id.uuidString) }
            // DB에서 읽은 값에 새 수정 시각을 붙이면 이후 복원을 가로막는다.
            guard AssistantBubbleStore.save(result, to: file, previous: .init(bubbles: result)) else {
                throw CocoaError(.fileWriteUnknown)
            }
            return
        }
        throw CocoaError(.fileWriteUnknown)
    }
}
