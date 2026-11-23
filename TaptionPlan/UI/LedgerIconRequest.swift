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

    /// PostHog 키가 없는 빌드에서는 보낼 곳이 없다. 메뉴·단추를 보이지 않는다.
    static var isAvailable: Bool { PostHogConfig.current != nil }

    /// 지금 보이는 아이콘 이름(통행료 표지·종류·통화 기호).
    static func currentIcon(title: String) -> String {
        LedgerMerchantKind.classify(title: title)?.rawValue ?? "none"
    }

    /// 기록에서 열었으면 이름을 고쳐 적어도 그 기록의 장소·메모·분류를 함께 본다. 목록에서 보던 아이콘과 같게 하려는 것이다(REV1124A03).
    static func currentIcon(merchant: String, entry: LedgerEntry?) -> String {
        guard let entry else { return currentIcon(title: merchant) }
        if LedgerToll.kind(for: entry) != nil { return "toll" }
        return LedgerMerchantKind.classify(title: merchant, place: entry.place, note: entry.note, category: entry.category, isTransfer: entry.transfer != nil)?.rawValue ?? "none"
    }

    /// 보내기를 누를 수 있는가: 이름이 있고, 아이콘을 직접 골랐고, 지금 아이콘과 다르다. 「새 아이콘」은 메모가 있어야 한다.
    static func canSend(merchant: String, current: String, wanted: Wanted?, note: String) -> Bool {
        guard let wanted, !merchant.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        if wanted == .other { return !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        return wanted.raw != current
    }

    /// 메모는 앞뒤 공백·줄바꿈을 정리하고 길이를 자른다. 숫자가 4개 이상 이어지면(전화·카드 번호) 그 숫자를 모두 가린다.
    /// 전각 숫자도 숫자로 보고, 숫자 사이의 `-`·`.`·공백은 한 덩어리로 센다(「010-1234-5678」의 앞 세 자리도 가린다).
    static func cleanNote(_ raw: String) -> String {
        let flat = raw.split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(in: .whitespaces)
        let characters = Array(flat)
        var out = characters
        var index = 0
        while index < characters.count {
            guard LedgerMerchantCollector.isDigit(characters[index]) else { index += 1; continue }
            var last = index, digits = 0, cursor = index
            while cursor < characters.count, LedgerMerchantCollector.isDigit(characters[cursor]) || "-. ".contains(characters[cursor]) {
                if LedgerMerchantCollector.isDigit(characters[cursor]) { digits += 1; last = cursor }
                cursor += 1
            }
            if digits >= 4 {
                for position in index...last where LedgerMerchantCollector.isDigit(characters[position]) { out[position] = "#" }
            }
            index = last + 1
        }
        return String(String(out).prefix(noteLimit))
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
        // 요청마다 새 무작위 값을 쓴다. 진단 업로드의 익명 ID와 같으면 PostHog 안에서 위치 기록과 이어진다(REV1124A03).
        let body = PostHogEvents.body(name: event, insertID: "icon-" + UUID().uuidString, properties: props, config: config,
                                      distinctID: "icon-" + UUID().uuidString, now: now)
        return await uploader.send(body, config) == .ok ? .sent : .failed
    }
}

/// 아이콘 요청·수정 화면. 기록에서 열면 그 가게 이름이 채워져 있다.
struct LedgerIconRequestSheet: View {
    let language: MapHomeLanguage
    var entry: LedgerEntry?

    @Environment(\.dismiss) private var dismiss
    @State private var merchant = ""
    /// 처음에는 아무것도 고르지 않는다. 지금 아이콘이 골라져 있으면 그대로 보내 「지금이 맞다」는 요청이 섞인다(REV1124A03).
    @State private var wanted: LedgerIconRequest.Wanted?
    @State private var note = ""
    @State private var isSending = false
    @State private var status: String?

    private var current: String { LedgerIconRequest.currentIcon(merchant: merchant, entry: entry) }
    private var canSend: Bool { !isSending && LedgerIconRequest.canSend(merchant: merchant, current: current, wanted: wanted, note: note) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(language.text("가게 이름", "Merchant name"), text: $merchant)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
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
                    .accessibilityElement(children: .combine)
                }
                Section {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 72), spacing: 8)], spacing: 10) {
                        ForEach(LedgerMerchantKind.allCases, id: \.self) { kind in
                            choice(.kind(kind), title: kind.title(language)) {
                                LedgerMerchantBadge(kind: kind, size: 32)
                            }
                        }
                        choice(.other, title: language.text("새 아이콘", "New icon")) {
                            Image(systemName: "plus.circle.dashed").font(.system(size: 28)).foregroundStyle(Color.tpSecondary).frame(height: 32)
                        }
                    }
                    .padding(.vertical, 4)
                } header: {
                    Text(language.text("원하는 아이콘", "Icon you want"))
                } footer: {
                    Text(language.text(
                        "지금과 다른 아이콘을 골라 주세요. 「새 아이콘」은 무엇을 그릴지 메모에 적어 주세요.",
                        "Pick an icon different from the current one. For “New icon”, describe what to draw in the note."
                    ))
                }
                Section {
                    TextField(language.text("메모 (예: 꽃집이라 꽃 그림)", "Note (e.g. florist, so a flower)"), text: $note, axis: .vertical)
                        .lineLimit(1...3)
                        .accessibilityIdentifier("iconRequestNote")
                        .onChange(of: note) { _, value in
                            if value.count > LedgerIconRequest.noteLimit { note = String(value.prefix(LedgerIconRequest.noteLimit)) }
                        }
                } footer: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(note.count)/\(LedgerIconRequest.noteLimit)").monospacedDigit()
                        Text(language.text(
                            "가게 이름과 고른 아이콘, 메모만 개발자에게 보내요. 금액·시각·위치·계정은 보내지 않아요.",
                            "Only the merchant name, the chosen icon and your note are sent to the developer. Amounts, times, locations and accounts are never sent."
                        ))
                    }
                }
                if let status {
                    Section {
                        HStack(spacing: 8) {
                            if isSending { ProgressView() }
                            Text(status).foregroundStyle(Color.tpReferenceBlue)
                        }
                    }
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
                        .disabled(!canSend)
                        .accessibilityIdentifier("iconRequestSend")
                }
            }
            .onAppear {
                guard merchant.isEmpty, let entry else { return }
                merchant = entry.title
            }
        }
    }

    private func choice<Icon: View>(_ value: LedgerIconRequest.Wanted, title: String, @ViewBuilder icon: () -> Icon) -> some View {
        let isSelected = wanted == value
        return Button { wanted = value } label: {
            VStack(spacing: 4) {
                icon()
                Text(title)
            }
            .font(.taptionFixed(size: TaptionType.scaled(TaptionType.snapped(11)), weight: .medium))
            .foregroundStyle(Color.tpInk)
            .frame(maxWidth: .infinity, minHeight: 64)
            .background(RoundedRectangle(cornerRadius: 10).stroke(isSelected ? Color.tpReferenceBlue : .clear, lineWidth: 2))
            // 색 테두리만으로 알리지 않게 고른 것에 체크를 붙인다.
            .overlay(alignment: .topTrailing) {
                if isSelected {
                    Image(systemName: "checkmark.circle.fill").font(.system(size: 14)).foregroundStyle(Color.tpReferenceBlue).padding(3)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func send() {
        guard let wanted else { return }
        isSending = true
        status = language.text("보내는 중…", "Sending…")
        Task {
            let outcome = await LedgerIconRequest.send(merchant: merchant, current: current, wanted: wanted, note: note)
            isSending = false
            switch outcome {
            case .sent:
                status = language.text("보냈어요. 고맙습니다!", "Sent. Thank you!")
                try? await Task.sleep(for: .seconds(1))
                dismiss()
            case .invalidName:
                status = language.text(
                    "이 이름은 보낼 수 없어요. 2~40자로, 긴 숫자와 기호(* @ : /)를 빼고 가게 이름만 적어 주세요.",
                    "This name can't be sent. Use 2–40 characters with just the shop name, without long numbers or symbols (* @ : /)."
                )
            case .notConfigured:
                status = language.text("이 빌드에서는 요청을 보낼 수 없어요.", "Requests can't be sent from this build.")
            case .failed:
                status = language.text("보내지 못했어요. 잠시 뒤 다시 해 주세요.", "Couldn't send. Try again shortly.")
            }
        }
    }
}
