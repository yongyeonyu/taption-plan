import SwiftUI
import TaptionAssistantKit

// 서버 AI 동의(AIG1122A01 Step 4·AIG1126A01): 처음 쓸 때 묻는 시트와 설정에서 거두는 칸.

/// 첫 서버 AI 사용 동의(AIG1122A01 Step 4). 보내는 것·안 보내는 것·학습(선택)을 알리고 고르게 한다.
struct MapHomeAIConsentSheet: View {
    let language: MapHomeLanguage
    var onAccept: (_ learning: Bool) -> Void
    var onDecline: () -> Void
    @State private var learning = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(language.text("서버 AI를 쓰기 전에 알려 드려요", "Before using server AI"))
                        .font(.taptionStyle(.title3, weight: .bold))
                    section("paperplane", language.text("보내는 것", "What is sent"),
                            language.text("말하거나 적은 글과 그때 필요한 문맥(오늘 날짜·시간대, 지금 있는 장소 이름, 오늘 0시부터 지금까지의 활동·이동(장소 이름까지), 오늘·어제 요약, 오늘 날씨, 오늘 일정, 최근 메모 5개, 직전 대화 3줄)을 BOKKI 중계 서버를 거쳐 AI 회사(Amazon Bedrock, 막히면 Microsoft Azure OpenAI)로 보냅니다.",
                                          "Your words and the context they need (today's date and time zone, the name of the place you're at, today's activity and moves since midnight with place names, today's and yesterday's summary, today's weather, today's schedule, 5 recent memos, the last 3 chat lines) go through the BOKKI relay server to an AI provider (Amazon Bedrock, or Microsoft Azure OpenAI if it's unavailable)."))
                    section("tray.full", language.text("AI에게 맡긴 일 (Pro)", "Tasks left for AI (Pro)"),
                            language.text("Pro에서는 연결한 외부 AI가 10분 안에 맡지 않은 일(결제 문자·영수증에서 읽은 글·알림의 글, 버스·지하철 노선 확인)도 같은 길로 서버 AI가 처리하고, 처리한 것마다 쓰는 횟수에 셉니다. 카드·전화번호 같은 긴 숫자는 먼저 가립니다.",
                                          "On Pro, tasks your connected AI doesn't pick up within 10 minutes (text from payment messages, receipts and notifications, bus or subway line checks) are handled by server AI the same way, and each one counts toward your usage. Long numbers such as card or phone numbers are masked first."))
                    section("hand.raised", language.text("보내지 않는 것", "What is never sent"),
                            language.text("위치 좌표·이동 경로·주소, 카드·계좌·주민번호 같은 긴 번호는 기기에서 먼저 지워 보내지 않습니다. 음성은 기기 안에서 글자로 바꾸고 소리는 보내지 않습니다.",
                                          "Coordinates, routes and addresses, and long numbers like card, account or ID numbers are removed on the device first. Speech is turned into text on the device; audio is never sent."))
                    section("gauge.with.dots.needle.33percent", language.text("쓰는 횟수", "Usage"),
                            language.text("서버 AI는 주마다 쓸 수 있는 횟수가 정해져 있고(Pro는 평생 횟수도 함께), 성공한 답만 셉니다. 다 쓰면 기기 안 처리(메모로 저장)로 넘어갑니다. 상단 검색의 단어 찾기는 기기 안에서만 하므로 세지 않습니다.",
                                          "Server AI has a weekly limit (Pro also has a lifetime total) and only successful answers count. When used up, the app falls back to on-device handling (save as memo). Word search at the top runs on the device and never counts."))
                    Toggle(isOn: $learning) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(language.text("비식별 패턴 학습에 함께하기 (선택)", "Help improve with anonymized patterns (optional)"))
                                .font(.taptionStyle(.callout, weight: .semibold))
                            Text(language.text("숫자를 가린 짧은 말의 모양, 가게 이름·분류, 내가 고친 이동 수단·노선, 처리되지 않아 다시 말한 말 같은 패턴만 이름·기기를 떼고 암호화해 모두의 규칙을 고치는 데 씁니다. 「AI 연결」에서 언제든 끌 수 있어요.",
                                               "Only patterns such as the shape of short messages with numbers masked, shop names and categories, travel modes and lines you corrected, and phrases you had to say again are encrypted without your name or device and used to improve shared rules. You can turn this off anytime in AI Connection."))
                                .font(.taptionStyle(.caption))
                                .foregroundStyle(Color.tpSecondary)
                        }
                    }
                    VStack(spacing: 10) {
                        Button { onAccept(learning) } label: {
                            Text(language.text("동의하고 계속", "Agree and continue")).frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        Button { onDecline() } label: {
                            Text(language.text("기기 안에서만 쓰기", "Use on this device only")).frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                    }
                    .controlSize(.large)
                }
                .padding(20)
            }
        }
    }

    private func section(_ icon: String, _ title: String, _ body: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: icon).font(.taptionStyle(.callout, weight: .semibold))
            Text(body).font(.taptionStyle(.callout)).foregroundStyle(Color.tpSecondary)
        }
    }
}

/// 설정 → AI 연결의 「서버 AI 동의」(AIG1126A01 [3]). 처음 쓸 때 받은 동의를 여기서 거두거나 학습만 끌 수 있다.
/// 끄면 미니 채팅은 기기 안에서만 처리하고, 내장 AI가 맡긴 일을 처리하지 않으며 보낸 명령도 받지 않는다.
struct ServerAIConsentSection: View {
    let language: MapHomeLanguage
    @State private var consent = AssistantAIConsent.current()
    @State private var isConfirmingOff = false

    var body: some View {
        Section {
            if consent.cloud {
                Toggle(language.text("서버 AI 쓰기", "Use server AI"), isOn: Binding(get: { true }, set: { on in if !on { isConfirmingOff = true } }))
                Toggle(language.text("비식별 패턴 학습", "Anonymized pattern learning"), isOn: Binding(
                    get: { consent.learning },
                    set: { on in AssistantAIConsent.setLearning(on); consent = AssistantAIConsent.current(); Task { await AITaskQueue.withdrawLearning() } }
                ))
            } else {
                Text(consent.declined ? language.text("서버 AI를 쓰지 않아요. 기기 안에서만 처리합니다.", "Server AI is off. Everything is handled on this device.")
                                      : language.text("아직 동의하지 않았어요. 미니 채팅에서 서버 AI를 처음 쓸 때 묻습니다.", "Not agreed yet. You'll be asked the first time the mini chat needs server AI."))
                    .foregroundStyle(Color.tpSecondary)
                if consent.declined {
                    Button(language.text("다음에 다시 묻기", "Ask me again next time")) {
                        AssistantAIConsent.reset()
                        consent = AssistantAIConsent.current()
                    }
                }
            }
        } header: {
            Text(language.text("서버 AI 동의", "Server AI consent"))
                .tpSectionHeader()
        } footer: {
            Text(language.text("학습을 끄면 다음 요청부터 패턴을 남기지 않습니다. 서버 AI를 끄면 Pro의 맡긴 일 대신 처리도 멈춥니다.",
                               "Turning learning off stops saving patterns from the next request. Turning server AI off also stops it handling tasks on Pro."))
        }
        .onAppear { consent = AssistantAIConsent.current() }
        .alert(language.text("서버 AI를 끌까요?", "Turn off server AI?"), isPresented: $isConfirmingOff) {
            Button(language.text("끄기", "Turn off"), role: .destructive) {
                AssistantAIConsent.decline()
                consent = AssistantAIConsent.current()
                Task { await AITaskQueue.withdrawLearning() }
            }
            Button(language.text("취소", "Cancel"), role: .cancel) {}
        } message: {
            Text(language.text("미니 채팅은 기기 안에서만 처리하고(메모로 저장), 서버 AI가 보낸 명령은 받지 않습니다.",
                               "The mini chat will work on this device only (saving as memos), and commands from server AI won't be applied."))
        }
    }
}
