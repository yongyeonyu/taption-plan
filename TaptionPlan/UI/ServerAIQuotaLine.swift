import SwiftUI

/// 서버 AI 남은 주간 한도(QTA1124A01 9-2·9-3). 숫자는 서버가 준 값만 쓰고 앱이 스스로 세지 않는다.
/// 새 규격(주 창) 값이 없으면(오프라인 첫 실행·옛 서버) 아무것도 그리지 않는다 — 모르는 값을 0으로 그리지 않는다.
enum ServerAIQuotaText {
    struct Line: Equatable {
        var text: String
        /// 한도의 20% 이하. 색만이 아니라 글자도 바뀐다(접근성).
        var isLow: Bool
    }

    static func line(_ quota: AssistantCommandGateway.Quota?, language: MapHomeLanguage, calendar: Calendar = .current) -> Line? {
        guard let quota, quota.isWeekly, let limit = quota.limit, limit > 0, let remaining = quota.remaining else { return nil }
        // 체험이 끝난 무료: 주 한도가 남아 있어도 서버 AI는 닫혀 있다.
        if quota.plan != "pro", quota.reason == "trial_expired" || (quota.trialDaysLeft.map { $0 <= 0 } ?? false) {
            return Line(text: language.text("서버 AI 체험 종료 · 기기에서 계속 무료", "Server AI trial ended · still free on this device"), isLow: false)
        }
        if remaining <= 0 {
            var text = language.text("이번 주 서버 AI는 다 썼어요. 기기에서 무료로 계속 됩니다.", "You've used this week's server AI. It continues free on this device.")
            if let reset = resetText(quota.resetAt, language: language, calendar: calendar) { text += " · " + reset }
            return Line(text: text, isLow: true)
        }
        var text = language.text("이번 주 서버 AI \(remaining) / \(limit) 남음", "\(remaining) of \(limit) server AI left this week")
        if quota.plan != "pro", let days = quota.trialDaysLeft {
            text += " · " + language.text("체험 \(days)일 남음", "\(days) days of trial left")
        }
        let isLow = remaining * 5 <= limit
        if isLow { text += " · " + language.text("곧 다 써요", "almost used up") }
        return Line(text: text, isLow: isLow)
    }

    /// 평생 잔여는 설정에만(9-3). 평생 한도가 없으면(무료·베타) 그리지 않고, 적게 남아도 경고하지 않는다.
    static func lifetime(_ quota: AssistantCommandGateway.Quota?, language: MapHomeLanguage) -> String? {
        guard let quota, quota.isWeekly, let limit = quota.lifetimeLimit else { return nil }
        let left = max(0, limit - (quota.lifetimeUsed ?? 0)).formatted(.number)
        return language.text("평생 남은 서버 AI \(left)회", "\(left) server AI uses left in total")
    }

    static func resetText(_ iso: String?, language: MapHomeLanguage, calendar: Calendar = .current) -> String? {
        guard let iso, let date = (try? Date(iso, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)))
                ?? (try? Date(iso, strategy: .iso8601)) else { return nil }
        var style = Date.FormatStyle(date: .omitted, time: .shortened).weekday(.abbreviated)
        style.timeZone = calendar.timeZone
        style.locale = Locale(identifier: language == .english ? "en_US" : "ko_KR")
        let when = date.formatted(style)
        return language.text("\(when)에 다시 열려요", "opens again \(when)")
    }

    /// 실패(한도·체험·예산)를 한 줄로. 서버 사정은 설명하지 않는다(8절).
    static func failure(_ failure: AssistantCommandGateway.Failure, language: MapHomeLanguage, weekly: Bool) -> String? {
        switch failure {
        case .proRequired:
            language.text("기기 AI는 계속 무료예요. 복잡한 대화와 여행 계획은 구매 후 쓸 수 있어요.",
                          "On-device AI stays free. Longer conversations and trip planning come with the purchase.")
        case .quotaExceeded:
            weekly
                ? language.text("이번 주 서버 AI는 다 썼어요. 기기에서 무료로 계속 됩니다.", "You've used this week's server AI. It continues free on this device.")
                : language.text("오늘 쓸 수 있는 AI를 다 썼어요.", "You've used today's AI.")
        case .lifetimeExceeded:
            language.text("구매하신 서버 AI를 다 썼어요. 기기에서 무료로 계속 됩니다.",
                          "You've used all the server AI included with your purchase. It continues free on this device.")
        case .budgetPaused:
            language.text("지금은 기기에서 처리할게요.", "Handling this on the device for now.")
        default: nil
        }
    }
}

/// 미니 채팅 입력줄 위·설정 「서버 AI 사용량」에 같은 값을 보여 주는 한 줄.
struct ServerAIQuotaLine: View {
    let language: MapHomeLanguage
    var alignment: Alignment = .trailing
    @State private var snapshot = AssistantQuotaStore.shared.load()

    var body: some View {
        Group {
            if let line = ServerAIQuotaText.line(snapshot?.quota, language: language) {
                Text(line.text)
                    .font(.taptionStyle(.caption2))
                    .foregroundStyle(line.isLow ? Color.tpWarning : Color.tpSecondary)
                    .frame(maxWidth: .infinity, alignment: alignment)
                    .accessibilityLabel(line.text)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: AssistantQuotaStore.changed)) { _ in
            snapshot = AssistantQuotaStore.shared.load()
        }
    }
}

/// 설정 → AI 연결의 「서버 AI 사용량」 섹션(9-2 둘째 자리). 평생 잔여는 여기에만 있다(9-3).
struct ServerAIQuotaSection: View {
    let language: MapHomeLanguage
    @State private var snapshot = AssistantQuotaStore.shared.load()

    var body: some View {
        if let line = ServerAIQuotaText.line(snapshot?.quota, language: language) {
            TPSection(language.text("서버 AI 사용량", "Server AI usage")) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(line.text).foregroundStyle(line.isLow ? Color.tpWarning : Color.primary)
                    if let lifetime = ServerAIQuotaText.lifetime(snapshot?.quota, language: language) {
                        Text(lifetime).font(.taptionStyle(.caption)).foregroundStyle(Color.tpSecondary)
                    }
                    if let checked = snapshot?.checkedAt, Date.now.timeIntervalSince(checked) > 3600 {
                        Text(lastChecked(checked))
                            .font(.taptionStyle(.caption2)).foregroundStyle(Color.tpSecondary)
                    }
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: AssistantQuotaStore.changed)) { _ in
                snapshot = AssistantQuotaStore.shared.load()
            }
        } else {
            Color.clear.frame(height: 0)
                .onReceive(NotificationCenter.default.publisher(for: AssistantQuotaStore.changed)) { _ in
                    snapshot = AssistantQuotaStore.shared.load()
                }
        }
    }
}

private extension ServerAIQuotaSection {
    func lastChecked(_ date: Date) -> String {
        let when = date.formatted(date: .abbreviated, time: .shortened)
        return language.text("마지막 확인 \(when)", "Last checked \(when)")
    }
}

/// 외부 AI 연결 UI를 열어도 되는지(4-3·9-5). 서버가 준 `plan`만 따른다(베타도 서버가 pro로 준다).
enum ServerAIConnectionAccess: Equatable {
    case open, locked, unknown

    static func from(_ snapshot: AssistantQuotaStore.Snapshot?) -> Self {
        guard let quota = snapshot?.quota else { return .unknown }
        // 옛 서버(주 창 이전 규격)는 플랜 잠금이 없다 — 지금처럼 연다. 새 서버 배포 뒤부터 잠근다.
        guard quota.isWeekly else { return .open }
        return quota.hasProAccess ? .open : .locked
    }
}
