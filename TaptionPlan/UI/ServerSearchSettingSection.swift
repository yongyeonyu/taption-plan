import SwiftUI
import TaptionAssistantKit

/// 설정 → AI 연결의 「서버 AI 검색」(VYG1124A01, QTA1124A01 18절). 유료·베타에만 스위치가 있고 기본은 꺼짐이다.
/// 무료는 스위치 없이 「기기 안 검색만」 한 줄, 플랜을 모르면 아무것도 그리지 않는다.
struct ServerSearchSettingSection: View {
    let language: MapHomeLanguage
    var indexing: (any ServerSearchIndexing)? = nil
    @State private var snapshot = AssistantQuotaStore.shared.load()
    @AppStorage(ServerSearchSettings.enabledKey) private var enabled = false
    @AppStorage(PersonalSemanticIndex.enabledKey) private var semantic = false
    @AppStorage(PersonalSemanticIndex.pendingKey) private var pending = false
    @State private var confirmIndex = false
    @State private var isConfirming = false
    @State private var isTurningOff = false

    var body: some View {
        Group {
            if pending {
                Button(language.text("검색 색인 삭제 다시 시도", "Retry deleting search index")) { eraseIndex() }
                    .disabled(isTurningOff)
            }
            switch ServerSearchSettings.access(snapshot) {
            case .available: switchSection
            case .onDeviceOnly:
                TPSection(language.text("기록 검색", "Record search")) {
                    Text(language.text("기기 안 검색만", "On-device search only")).foregroundStyle(Color.tpSecondary)
                }
            case .unknown: Color.clear.frame(height: 0)
            }
        }
        .onAppear {
            if semantic, ServerSearchSettings.access(snapshot) == .onDeviceOnly { eraseIndex() }
        }
        .onReceive(NotificationCenter.default.publisher(for: AssistantQuotaStore.changed)) { _ in
            snapshot = AssistantQuotaStore.shared.load()
            if semantic, ServerSearchSettings.access(snapshot) == .onDeviceOnly { eraseIndex() }
        }
    }

    private var switchSection: some View {
        TPSection(language.text("서버 AI 검색", "Server AI search")) {
            // 끄는 동안(서버 벡터 지우기)은 켜진 채로 두고 「끄는 중」을 보인다(18-1).
            Toggle(language.text("서버 AI 검색", "Server AI search"), isOn: Binding(
                get: { enabled || isTurningOff },
                set: { on in if on { isConfirming = true } else { turnOff() } }
            ))
            .disabled(isTurningOff)
            if enabled && !pending {
                if semantic {
                    Text(language.text("기본 AI에 ‘의미 검색 조용한 카페’처럼 입력하세요. 처음에는 색인을 만드는 데 시간이 걸릴 수 있습니다.", "Ask the built-in AI ‘semantic search quiet cafe’. The first index can take time."))
                        .font(.taptionStyle(.caption))
                }
                Toggle(language.text("의미 색인", "Semantic index"), isOn: Binding(
                    get: { semantic }, set: { if $0 { confirmIndex = true } else { eraseIndex() } }))
                    .alert(language.text("검색용 벡터를 저장할까요?", "Store search vectors?"), isPresented: $confirmIndex) {
                        Button(language.text("동의하고 켜기", "Agree and enable")) { semantic = true }
                        Button(language.text("취소", "Cancel"), role: .cancel) {}
                    } message: {
                        Text(language.text("‘의미 검색’으로 요청할 때 최근 및 과거 표본 중 장소·메모·지출·일정·여행 최대 3천 건에서 변경된 제목과 글 일부를 Voyage AI에 보냅니다. 중단된 색인은 다음 채팅 때 이어집니다. Atlas에 벡터·식별자·종류·날짜를 저장하며 끄면 삭제를 요청합니다.", "When you ask for semantic search, changed titles and excerpts from up to 3,000 sampled and recent places, memos, expenses, plans and trips go to Voyage AI. Indexing resumes when chat reopens. Atlas stores vectors, IDs, types and dates until you turn this off and request deletion."))
                    }
            }
            if isTurningOff {
                Text(language.text("끄는 중…", "Turning off…")).font(.taptionStyle(.caption)).foregroundStyle(Color.tpSecondary)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(language.text("검색할 때 후보 기록의 짧은 글이 순서를 매기러 서버를 거칩니다. 재정렬용 글은 저장하지 않습니다.",
                                   "When you search, short text from matching records passes through the server to be ranked. Ranking text is not stored."))
                Text(language.text("끄면 기기 안 검색만 쓰고, 서버에 검색 자료 지우기를 요청합니다.",
                                   "Turn it off to search on this device only; the app asks the server to delete its search data."))
            }
            .font(.taptionStyle(.caption))
            .foregroundStyle(Color.tpSecondary)
        }
        .alert(language.text("검색할 때 기록의 짧은 글이 서버를 거칩니다", "Short text from your records passes through the server when you search"), isPresented: $isConfirming) {
            Button(language.text("켜기", "Turn on")) { enabled = true }
            Button(language.text("취소", "Cancel"), role: .cancel) {}
        }
    }

    private func turnOff() {
        guard enabled, !isTurningOff else { return }
        enabled = false
        ServerSearchRerankCache().clear()
        eraseIndex()
    }

    private func eraseIndex() {
        guard !isTurningOff else { return }
        semantic = false
        pending = true
        isTurningOff = true
        Task { @MainActor in
            pending = !(await (indexing ?? RelayServerSearch()).deleteAll())
            isTurningOff = false
        }
    }
}
