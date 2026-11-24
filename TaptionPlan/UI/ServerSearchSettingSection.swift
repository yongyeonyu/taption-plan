import SwiftUI
import TaptionAssistantKit

/// 설정 → AI 연결의 「서버 AI 검색」(VYG1124A01, QTA1124A01 18절). 유료·베타에만 스위치가 있고 기본은 꺼짐이다.
/// 무료는 스위치 없이 「기기 안 검색만」 한 줄, 플랜을 모르면 아무것도 그리지 않는다.
struct ServerSearchSettingSection: View {
    let language: MapHomeLanguage
    var indexing: (any ServerSearchIndexing)? = nil
    @State private var snapshot = AssistantQuotaStore.shared.load()
    @AppStorage(ServerSearchSettings.enabledKey) private var enabled = false
    @State private var isConfirming = false
    @State private var isTurningOff = false

    var body: some View {
        Group {
            switch ServerSearchSettings.access(snapshot) {
            case .available: switchSection
            case .onDeviceOnly:
                Section(language.text("기록 검색", "Record search")) {
                    Text(language.text("기기 안 검색만", "On-device search only")).foregroundStyle(.secondary)
                }
            case .unknown: Color.clear.frame(height: 0)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: AssistantQuotaStore.changed)) { _ in
            snapshot = AssistantQuotaStore.shared.load()
        }
    }

    private var switchSection: some View {
        Section(language.text("서버 AI 검색", "Server AI search")) {
            // 끄는 동안(서버 벡터 지우기)은 켜진 채로 두고 「끄는 중」을 보인다(18-1).
            Toggle(language.text("서버 AI 검색", "Server AI search"), isOn: Binding(
                get: { enabled || isTurningOff },
                set: { on in if on { isConfirming = true } else { turnOff() } }
            ))
            .disabled(isTurningOff)
            if isTurningOff {
                Text(language.text("끄는 중…", "Turning off…")).font(.taptionStyle(.caption)).foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(language.text("켜면 “지난달에 부산 갔을 때 어디 들렀지?”처럼 날짜나 단어가 기억나지 않아도 의미로 과거 기록을 찾아 줍니다.",
                                   "Turn this on and you can find past records by meaning — even when you don't remember the date or the exact word."))
                Text(language.text("AI가 과거 맥락을 함께 보므로 여행 계획과 요약이 훨씬 정확해집니다.",
                                   "The AI sees the past context too, so trip plans and summaries get much more accurate."))
                Text(language.text("기록 원문은 기기에 있고, 서버에는 검색용 벡터만 올라갑니다.",
                                   "Your records stay on this device; only search vectors go to the server."))
                Text(language.text("끄면 기기 안 검색만 쓰고, 서버에 올린 벡터는 바로 지웁니다.",
                                   "Turn it off to search on this device only — the vectors on the server are deleted right away."))
            }
            .font(.taptionStyle(.caption))
            .foregroundStyle(.secondary)
        }
        .alert(language.text("서버에 검색용 벡터가 올라갑니다", "Search vectors will be uploaded to the server"), isPresented: $isConfirming) {
            Button(language.text("켜기", "Turn on")) { enabled = true }
            Button(language.text("취소", "Cancel"), role: .cancel) {}
        }
    }

    /// 끄면 바로 서버 검색을 멈추고(다음 질문부터 네트워크 0회), 서버 문서 지우기를 한 번 부른다.
    /// 지금 앱은 서버에 벡터를 올리지 않아(저장소 닫힘, 503) 지울 것이 없으므로 답과 상관없이 꺼짐으로 끝낸다.
    private func turnOff() {
        guard enabled, !isTurningOff else { return }
        enabled = false
        isTurningOff = true
        ServerSearchRerankCache().clear()
        Task { @MainActor in
            _ = await (indexing ?? RelayServerSearch()).deleteAll()
            isTurningOff = false
        }
    }
}
