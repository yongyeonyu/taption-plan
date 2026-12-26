import AppIntents
import Foundation
import TaptionRouteEngine

enum TravelAlertAutomation {
    // 메시지 자동화와 단축어 생성기가 같은 낱말을 쓴다. 결제 자동화의 낱말과는 별개다.
    static let rideTriggerWords = ["예약", "예약번호", "예매", "탑승", "편명", "출발", "기차", "열차", "승차권", "버스", "승선", "터미널", "항구", "출항", "박"]
    static let triggerWords = rideTriggerWords + StayParser.clues

    /// 앱 이름만으로는 친구와 채널을 구별할 수 없다. 채널 형식도 위조할 수 있으므로
    /// 예약 단서가 있는 카톡 자동 수신은 직접 공유하도록 안내하고 그 밖의 글은 즉시 버린다.
    static func blockedMessage(source: String?, text: String, language: MapHomeLanguage) -> String? {
        guard PaymentAlertSources.isKakaoTalk(source) else { return nil }
        let clues = [
            ["예약번호", "예매번호", "편명", "열차번호"],
            ["승차권", "승선권", "탑승권"],
            ["결제금액", "승차일시", "출발시각", "출발시간", "출항시각"],
            ["도착", "터미널", "항구"],
            ["체크인", "체크아웃", "투숙"]
        ]
        let count = clues.filter { group in group.contains(where: text.contains) }.count
        if count >= 2 {
            return language.text("카카오톡 채널인지 확인할 수 없어요. 예약 알림은 직접 공유해 주세요.", "The KakaoTalk channel could not be verified. Please share the booking notice yourself.")
        }
        return language.text("카카오톡 자동 수신 글은 보관하지 않았어요.", "The automatic KakaoTalk message was discarded.")
    }
}

/// 단축어 동작 「항공 알림 넣기」(FLT1119A01). 항공사 문자·알림톡 내용을 읽어 여행의 항공편 카드에 붙인다.
/// 단축어 자동화 「메시지를 받을 때」(SMS)나 「알림 › 앱 푸시」에 걸어 쓴다. 카카오톡 알림톡이 「알림 › 앱 푸시」로 잡히는지는
/// 기기에서 확인하는 항목이다. 발신 채널을 확인할 수 없는 카톡 자동 수신은 직접 붙여넣거나 공유한다.
struct AddFlightAlertIntent: AppIntent {
    static let isDiscoverable = TravelFeature.isEnabled
    static let title: LocalizedStringResource = "항공 알림 넣기"
    static let description = IntentDescription("항공편·기차·버스·배·숙소 예약 알림을 읽어 BOKKI Plan 여행 카드에 붙여요. 읽기만 하고 예약·결제는 하지 않아요.")
    static let openAppWhenRun = false

    @Parameter(title: "알림 내용", inputConnectionBehavior: .connectToPreviousIntentResult)
    var text: String

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: IntentDialog(stringLiteral: await FlightIntentRunner.run(text)))
    }
}

@MainActor
enum FlightIntentRunner {
    private static var inFlight: Set<String> = []

    /// 처리하고 답변 문구를 돌려준다. 앱 모델이 아직 준비되지 않았으면 읽을 수 있는 글만 보관함에 두었다가 앱이 열릴 때 붙인다.
    static func run(_ input: String, now: Date = .now, travelEnabled: Bool = TravelFeature.isEnabled) async -> String {
        let language = MapHomeLanguage.current
        guard travelEnabled else {
            return language.text("현재 여행 알림은 지원하지 않아요.", "Travel alerts aren’t available right now.")
        }
        let (source, text) = PaymentAlertSources.split(input)
        if let blocked = TravelAlertAutomation.blockedMessage(source: source, text: text, language: language) { return blocked }
        // 한 문자에 여러 트리거 낱말이 들어 있을 수 있다. 먼저 시작한 반영이 끝나기 전에는 같은 글을 다시 처리하지 않는다.
        guard inFlight.insert(text).inserted else { return "" }
        defer { inFlight.remove(text) }
        guard let model = AppModel.live, model.isBootstrapped else {
            guard FlightIngest.looksLikeFlightAlert(text, now: now) else { return FlightIngest.message(for: .unreadable, language: language) }
            FlightInbox.stash(text, now: now)
            return language.text("받았어요. 앱을 열면 카드에 붙일게요.", "Got it. I'll attach it to the card when the app opens.")
        }
        let reply = await model.ingestFlightAlert(text, source: .intent, now: now)
        FlightAlertCenter.shared.show(reply)
        return FlightIngest.message(for: reply, language: language)
    }
}

/// 단축어 동작 「글을 일정으로 넣기」(FLT1119A01 확장). 단축어 자동화 「메시지를 받을 때」에서 받은 문자 가운데
/// 항공 알림이면 항공편 카드에 붙이고, 아니면 기기에서 일정으로 읽거나(날짜·시각이 모두 있을 때) 연결된 AI에게 맡기고, AI가 없으면 메모로 남긴다.
/// 앱이 아직 준비되지 않았으면 공유 확장과 같은 보관함에 두었다가 앱이 열릴 때 처리한다.
struct AddSharedTextIntent: AppIntent {
    static let title: LocalizedStringResource = "글을 일정으로 넣기"
    static let description = IntentDescription("받은 문자나 메시지 글을 읽어 BOKKI Plan 일정에 넣어요. 못 읽으면 연결된 AI에게 맡기고, AI가 없으면 메모로 남겨요.")
    static let openAppWhenRun = false

    @Parameter(title: "글 내용", inputConnectionBehavior: .connectToPreviousIntentResult)
    var text: String

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: IntentDialog(stringLiteral: await SharedTextIntentRunner.run(text)))
    }
}

@MainActor
enum SharedTextIntentRunner {
    static func run(_ input: String, now: Date = .now, container: URL? = nil) async -> String {
        let language = MapHomeLanguage.current
        let (source, text) = PaymentAlertSources.split(input)
        if let blocked = TravelAlertAutomation.blockedMessage(source: source, text: text, language: language) { return blocked }
        guard !FlightAlertText.isMarketing(text) else { return FlightIngest.message(for: .unreadable, language: language) }
        guard let model = AppModel.live, model.isBootstrapped else {
            guard FlightShareStore.enqueue(text: text, now: now, container: container) else { return FlightIngest.message(for: .unreadable, language: language) }
            return language.text("받았어요. 앱을 열면 일정으로 넣을게요.", "Got it. I'll add it to your schedule when the app opens.")
        }
        var reply: FlightIngest.Reply = .unreadable
        if TravelFeature.isEnabled { reply = await model.ingestFlightAlert(text, source: .intent, now: now) }
        if case .unreadable = reply { reply = await model.routeSharedText(text, now: now) }
        FlightAlertCenter.shared.show(reply)
        return FlightIngest.message(for: reply, language: language)
    }
}
