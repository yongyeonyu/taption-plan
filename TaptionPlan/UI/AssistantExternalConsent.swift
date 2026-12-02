import SwiftUI

/// 외부 AI(ChatGPT·Claude·Gemini 등)를 잇기 전에 그 AI가 읽게 되는 내용을 알리고 동의를 받는다
/// (ASR1128A03, 심사 지침 5.1.2(i)·5.1.3). 대표 결정 2026-11-28: 걸음·수면은 지금처럼 보내고 이 화면에 밝힌다.
/// 동의는 AI마다 한 번 받는다. 이미 연결해 쓰던 AI는 동의한 것으로 본다.
enum AssistantExternalConsent {
    static func key(_ provider: AssistantAIProvider) -> String { "assistantExternalConsent.\(provider.rawValue)" }

    static func isGiven(_ provider: AssistantAIProvider, defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: key(provider))
    }

    static func give(_ provider: AssistantAIProvider, defaults: UserDefaults = .standard) {
        defaults.set(true, forKey: key(provider))
    }

    /// 연결 안내를 보여도 되는가. 연결된 AI는 예전에 이미 이어 썼으므로 다시 묻지 않는다.
    static func allowsSetup(_ provider: AssistantAIProvider, isConnected: Bool, defaults: UserDefaults = .standard) -> Bool {
        isConnected || isGiven(provider, defaults: defaults)
    }

    /// 화면에 보이는 항목. 공유 수준에 따라 「머문 곳 이름」 줄이 달라진다.
    static func items(_ provider: AssistantAIProvider, level: AssistantShareLevel, language: MapHomeLanguage) -> [String] {
        let name = provider.title(language)
        let places = level == .visits
            ? language.text("머문 곳 이름과 시각(공유 수준이 「머문 곳 이름과 시각」이라서)", "Names and times of places you stayed (your sharing level is Place names and times)")
            : language.text("머문 곳 이름은 보내지 않아요(공유 수준을 올려야 보내요)", "Place names are not sent unless you raise the sharing level")
        return [
            language.text("하루 기록: 일과의 시각·종류·제목, 메모, 일정", "Day records: times, kinds and titles of activities, memos and schedules"),
            language.text("건강: 걸음 수와 수면 시간", "Health: step counts and sleep times"),
            language.text("가계부: 지출 제목·금액·분류, 받은 결제 문자(긴 숫자는 가림)", "Ledger: spending titles, amounts and categories, payment texts (long numbers masked)"),
            places,
            language.text("좌표·경로·주소·사진·센서 원본은 보내지 않아요.", "Coordinates, routes, addresses, photos and raw sensor data are never sent."),
            language.text("이 내용은 BOKKI Plan 중계 서버를 거쳐 \(name)이(가) 읽고, 그 뒤에는 \(name)의 개인정보 처리방침을 따라요. 중계 서버에는 고른 보관 기간만 남아요.",
                          "This goes through the BOKKI Plan relay server and is read by \(name), which then handles it under its own privacy policy. The relay keeps it only for the retention period you chose."),
            language.text("언제든 연결을 끊거나 공유 수준을 「보내지 않음」으로 바꿀 수 있어요.", "You can disconnect or set sharing to Don't send at any time.")
        ]
    }
}

/// 연결 안내 앞에 놓이는 동의 칸. 동의하기 전에는 연결 키·코드·주소를 만들 수 없다.
struct AssistantExternalConsentSection: View {
    let provider: AssistantAIProvider
    let language: MapHomeLanguage
    let onAgree: () -> Void

    var body: some View {
        Section {
            ForEach(AssistantExternalConsent.items(provider, level: .current(), language: language), id: \.self) { line in
                Label {
                    Text(verbatim: line).font(.taptionStyle(.footnote))
                } icon: {
                    Image(systemName: "circle.fill").font(.system(size: 5)).foregroundStyle(Color.tpSecondary)
                }
            }
            Button(language.text("동의하고 연결 안내 보기", "Agree and show setup")) {
                AssistantExternalConsent.give(provider)
                onAgree()
            }
            .font(.taptionStyle(.subheadline, weight: .semibold))
        } header: {
            Text(language.text("\(provider.title(language))이(가) 읽게 되는 내용", "What \(provider.title(language)) will read"))
                .tpSectionHeader()
        } footer: {
            Text(language.text("동의하지 않으면 이 AI와 연결되지 않고, 아무것도 보내지 않아요.", "If you don't agree, this AI isn't connected and nothing is sent."))
        }
    }
}
