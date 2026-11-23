import SwiftUI

/// 가계부 아이콘 요청·수정(ICN1124A02, 대표 지시 2026-11-24). 사용자가 직접 고르고 「보내기」를 눌렀을 때만 PostHog로 한 건 보낸다.
/// 보내는 것: 가게 이름(`LedgerMerchantCollector.clean`을 통과한 것), 지금 아이콘, 원하는 아이콘, 짧은 메모. 금액·시각·위치·계정·분류는 보내지 않는다.
@MainActor
enum LedgerIconRequest {
    static let event = "plan_icon_request"
    static let noteLimit = 100

    /// 원하는 아이콘: 이미 있는 종류이거나, 없는 새 아이콘(메모에 적는다).
    enum Wanted: Hashable {
        case kind(LedgerMerchantKind)
        case other

        var raw: String {
            switch self {
            case .kind(let kind): kind.rawValue
            case .other: "other"
            }
        }
    }

    /// 지금 보이는 아이콘 이름(통행료 표지·종류·통화 기호).
    static func currentIcon(title: String) -> String {
        LedgerMerchantKind.classify(title: title)?.rawValue ?? "none"
    }

    static func currentIcon(entry: LedgerEntry) -> String {
        if LedgerToll.kind(for: entry) != nil { return "toll" }
        return LedgerMerchantKind.classify(entry)?.rawValue ?? "none"
    }

    /// 메모는 앞뒤 공백·줄바꿈을 정리하고 길이를 자른다. 숫자 4개 이상 연속(전화·카드 번호)이 있으면 그 숫자를 가린다.
    static func cleanNote(_ raw: String) -> String {
        let flat = raw.split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(in: .whitespaces)
        var out = ""
        var digits = ""
        func flush() {
            out += digits.count >= 4 ? String(repeating: "#", count: digits.count) : digits
            digits = ""
        }
        for character in flat {
            if character.isASCII, character.isNumber { digits.append(character) } else { flush(); out.append(character) }
        }
        flush()
        return String(out.prefix(noteLimit))
    }

    /// 보낼 속성. 이름이 걸러지면 nil(보내지 않는다).
    static func properties(merchant: String, current: String, wanted: Wanted, note: String) -> [String: Any]? {
        guard let name = LedgerMerchantCollector.clean(merchant) else { return nil }
        let request = current == "none" ? "new" : (current == wanted.raw ? "same" : "fix")
        var props: [String: Any] = [
            "source": "ledger_icon_request", "request_type": request, "merchant": name,
            "current_icon": current, "wanted_icon": wanted.raw,
            "app_version": Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "",
            "app_build": Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "",
        ]
        let cleaned = cleanNote(note)
        if !cleaned.isEmpty { props["note"] = cleaned }
        return props
    }

    enum Outcome: Equatable { case sent, invalidName, notConfigured, failed }

    static func send(
        merchant: String, current: String, wanted: Wanted, note: String,
        config: PostHogConfig? = .current, uploader: PostHogDiagnosticsUploader = .live, now: Date = .now
    ) async -> Outcome {
        guard let props = properties(merchant: merchant, current: current, wanted: wanted, note: note) else { return .invalidName }
        guard let config else { return .notConfigured }
        let id = "icon-" + UUID().uuidString
        let body = PostHogEvents.body(name: event, insertID: id, properties: props, config: config, distinctID: PostHogUploadModel.anonymousID(), now: now)
        return await uploader.send(body, config) == .ok ? .sent : .failed
    }
}

/// 아이콘 요청·수정 화면. 기록에서 열면 그 가게 이름이 채워져 있다.
struct LedgerIconRequestSheet: View {
    let language: MapHomeLanguage
    var entry: LedgerEntry?

    @Environment(\.dismiss) private var dismiss
    @State private var merchant = ""
    @State private var wanted: LedgerIconRequest.Wanted = .other
    @State private var note = ""
    @State private var isSending = false
    @State private var status: String?

    private var current: String {
        if let entry, entry.title == merchant { return LedgerIconRequest.currentIcon(entry: entry) }
        return LedgerIconRequest.currentIcon(title: merchant)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(language.text("가게 이름", "Merchant name"), text: $merchant)
                        .accessibilityIdentifier("iconRequestMerchant")
                    HStack {
                        Text(language.text("지금 아이콘", "Current icon"))
                        Spacer()
                        if let kind = LedgerMerchantKind(rawValue: current) {
                            LedgerMerchantBadge(kind: kind, size: 26)
                            Text(kind.title(language)).foregroundStyle(Color.tpSecondary)
                        } else if current == "toll" {
                            Text(language.text("통행료", "Toll")).foregroundStyle(Color.tpSecondary)
                        } else {
                            LedgerCurrencyBadge(currency: entry?.currency ?? "KRW", size: 26)
                            Text(language.text("없음", "None")).foregroundStyle(Color.tpSecondary)
                        }
                    }
                }
                Section {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 72), spacing: 8)], spacing: 10) {
                        ForEach(LedgerMerchantKind.allCases, id: \.self) { kind in
                            choice(.kind(kind)) {
                                LedgerMerchantBadge(kind: kind, size: 32)
                                Text(kind.title(language))
                            }
                        }
                        choice(.other) {
                            Image(systemName: "plus.circle.dashed").font(.system(size: 28)).foregroundStyle(Color.tpSecondary).frame(height: 32)
                            Text(language.text("새 아이콘", "New icon"))
                        }
                    }
                    .padding(.vertical, 4)
                } header: {
                    Text(language.text("원하는 아이콘", "Icon you want"))
                }
                Section {
                    TextField(language.text("메모 (예: 꽃집이라 꽃 그림)", "Note (e.g. florist, so a flower)"), text: $note, axis: .vertical)
                        .lineLimit(1...3)
                        .accessibilityIdentifier("iconRequestNote")
                } footer: {
                    Text(language.text(
                        "가게 이름과 고른 아이콘, 메모만 개발자에게 보내요. 금액·시각·위치·계정은 보내지 않아요.",
                        "Only the merchant name, the chosen icon and your note are sent to the developer. Amounts, times, locations and accounts are never sent."
                    ))
                }
                if let status {
                    Section { Text(status).foregroundStyle(Color.tpReferenceBlue) }
                }
            }
            .tpListStyle()
            .font(.taptionStyle(.subheadline))
            .navigationTitle(language.text("아이콘 요청·수정", "Request or fix an icon"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(language.text("닫기", "Close")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(language.text("보내기", "Send")) { send() }
                        .disabled(isSending || merchant.trimmingCharacters(in: .whitespaces).isEmpty || (wanted == .other && note.trimmingCharacters(in: .whitespaces).isEmpty))
                        .accessibilityIdentifier("iconRequestSend")
                }
            }
            .onAppear {
                guard merchant.isEmpty, let entry else { return }
                merchant = entry.title
                if let kind = LedgerMerchantKind.classify(entry) { wanted = .kind(kind) }
            }
        }
    }

    private func choice<Label: View>(_ value: LedgerIconRequest.Wanted, @ViewBuilder label: () -> Label) -> some View {
        Button { wanted = value } label: {
            VStack(spacing: 4) { label() }
                .font(.taptionFixed(size: TaptionType.scaled(TaptionType.snapped(11)), weight: .medium))
                .foregroundStyle(Color.tpInk)
                .frame(maxWidth: .infinity, minHeight: 64)
                .background(RoundedRectangle(cornerRadius: 10).stroke(wanted == value ? Color.tpReferenceBlue : .clear, lineWidth: 2))
        }
        .buttonStyle(.plain)
    }

    private func send() {
        isSending = true
        status = nil
        Task {
            let outcome = await LedgerIconRequest.send(merchant: merchant, current: current, wanted: wanted, note: note)
            isSending = false
            switch outcome {
            case .sent:
                status = language.text("보냈어요. 고맙습니다!", "Sent. Thank you!")
                try? await Task.sleep(for: .seconds(1))
                dismiss()
            case .invalidName:
                status = language.text("이 이름은 보낼 수 없어요. 숫자·기호를 빼고 가게 이름만 적어 주세요.", "This name can't be sent. Write just the shop name without numbers or symbols.")
            case .notConfigured, .failed:
                status = language.text("보내지 못했어요. 잠시 뒤 다시 해 주세요.", "Couldn't send. Try again shortly.")
            }
        }
    }
}
