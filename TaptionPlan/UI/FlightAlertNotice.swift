import SwiftUI

/// 항공 알림을 읽은 결과를 홈 위쪽에 잠깐 알린다(FLT1119A01). 후보 카드가 둘 이상이면 어느 카드에 붙일지 묻는다.
/// 원문(이름·예약번호가 든 글)은 화면에 보이지 않는다. 결과 문구와 카드 제목·날짜만 보인다.
struct FlightAlertNotice: View {
    @Bindable var model: AppModel
    let language: MapHomeLanguage
    private let center = FlightAlertCenter.shared

    /// 초안에서 고르는 중인 편(확신도 ②). 여행을 새로 만들었으면 아무 편도 넣지 않고 닫을 때 지운다.
    private struct Picking: Identifiable {
        var draft: FlightFareDraft
        var trip: TravelTrip
        var createdTrip: Bool
        var id: String { draft.id }
    }
    @State private var picking: Picking?
    /// 시트가 닫힐 때 `picking`은 이미 nil이라 따로 둔다.
    @State private var opened: Picking?
    @State private var pickedItem = false
    @State private var reviewingRides = false
    @State private var pendingRides: [FlightInbox.Entry] = []
    @State private var retryingRide: FlightInbox.Entry?

    var body: some View {
        // 알림 글이 없을 때도 확인 창이 붙을 자리가 있어야 한다(빈 Group에 붙인 창은 뜨지 않았다).
        ZStack {
            Color.clear.frame(height: 0)
            if let message = center.message, TravelFeature.isEnabled || !center.hasRideReview {
                HStack(spacing: 10) {
                    Image(systemName: TravelFeature.isEnabled ? "airplane" : "tray").foregroundStyle(Color.tpInk)
                    Text(message)
                        .font(.taptionFixed(size: TaptionType.scaled(TaptionType.label), weight: .semibold))
                        .foregroundStyle(Color.tpInk)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    if TravelFeature.isEnabled, center.hasRideReview {
                        Button(language.text("확인", "Review")) {
                            pendingRides = FlightInbox.pending().filter {
                                $0.needsRideReview == true && Date.now.timeIntervalSince($0.at) < FlightInbox.lifetime
                            }
                            reviewingRides = true
                        }
                        .font(.taptionStyle(.callout, weight: .semibold))
                        .frame(minWidth: 44, minHeight: 44)
                    }
                    Button { center.clearMessage() } label: {
                        Image(systemName: "xmark").frame(width: 32, height: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Color.tpSecondary)
                    .accessibilityLabel(language.text("닫기", "Close"))
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .background(Color.tpSurface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .taptionShadow(.banner)
                .padding(.horizontal, 16)
                .transition(.move(edge: .top).combined(with: .opacity))
                .accessibilityIdentifier("flightAlertNotice")
            }
        }
        .confirmationDialog(
            language.text("어느 카드에 붙일까요?", "Which card should this go to?"),
            isPresented: Binding(get: { TravelFeature.isEnabled && center.confirmation != nil }, set: { if !$0 { center.confirmation = nil } }),
            titleVisibility: .visible, presenting: center.confirmation
        ) { request in
            ForEach(request.candidates) { candidate in
                Button(candidate.dateText.isEmpty ? candidate.title : "\(candidate.title) · \(candidate.dateText)") { resolve(request, cardID: candidate.cardID) }
            }
            if request.allowsNew { Button(language.text("새 카드로 만들기", "Create a new card")) { resolve(request, cardID: nil) } }
            Button(language.text("취소", "Cancel"), role: .cancel) {}
        }
        .background { draftDialogHost }
        .sheet(isPresented: $reviewingRides, onDismiss: retryRide) { rideReviewSheet }
        .sheet(item: $picking, onDismiss: finishPicking) { item in
            FlightPickerSheet(
                model: model, language: language, trip: item.trip,
                preset: .init(from: item.draft.origin, to: item.draft.destination, day: item.draft.day, flightQuery: item.draft.airline)
            ) { itemID in
                pickedItem = true
                Task { @MainActor in await model.attachDraftFare(item.draft, tripID: item.trip.id, itemID: itemID) }
            }
        }
    }

    private var rideReviewSheet: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(pendingRides, id: \.text) { entry in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(RideParser.parse(entry.text).map(AppModel.rideTitle) ?? language.text("이동 알림", "Transport notice"))
                            Text(entry.at.formatted(date: .abbreviated, time: .shortened))
                                .font(.caption).foregroundStyle(Color.tpSecondary)
                            if let ride = RideParser.parse(entry.text) {
                                let day = ride.date.resolved(reference: entry.at, calendar: .autoupdatingCurrent)
                                let date = day.map { String(format: "%04d-%02d-%02d", $0.year, $0.month, $0.day) } ?? ""
                                Text([date, ride.departure?.text].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                                    .font(.caption).foregroundStyle(Color.tpSecondary)
                            }
                            HStack(spacing: 16) {
                                Button {
                                    retryingRide = entry
                                    reviewingRides = false
                                } label: {
                                    Text(language.text("다시 확인", "Check again")).frame(minWidth: 44, minHeight: 44)
                                }
                                Button(role: .destructive) {
                                    FlightInbox.remove(entry.text)
                                    pendingRides.removeAll { $0.text == entry.text }
                                } label: {
                                    Text(language.text("지우기", "Delete")).frame(minWidth: 44, minHeight: 44)
                                }
                            }
                            .buttonStyle(.borderless)
                            .font(.callout)
                        }
                    }
                } footer: {
                    Text(FlightIngest.message(for: .rideNeedsReview, language: language))
                }
            }
            .tpListStyle()
            .navigationTitle(language.text("확인 필요", "Needs review"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(language.text("닫기", "Close")) { reviewingRides = false } } }
        }
    }

    private func retryRide() {
        guard let entry = retryingRide else { return }
        retryingRide = nil
        Task { @MainActor in
            center.show(await model.ingestFlightAlert(entry.text, source: .paste, now: entry.at, reviewingRide: true))
        }
    }

    /// 편명 없는 항공권 결제(C-9-8 ②): 「추가할까요?」. 고르기 전에는 일정에 아무것도 넣지 않는다.
    private var draftDialogHost: some View {
        Color.clear.confirmationDialog(
            language.text("항공권 결제를 일정에 넣을까요?", "Add this flight payment to your plan?"),
            isPresented: Binding(get: { TravelFeature.isEnabled && center.draft != nil }, set: { if !$0 { center.draft = nil } }),
            titleVisibility: .visible, presenting: center.draft
        ) { draft in
            Button(language.text("항공편 고르기", "Pick the flight")) { pick(draft) }
            Button(language.text("넣지 않기", "Don't add"), role: .destructive) { FlightAutoCard.reject(draft.expenseID) }
            Button(language.text("나중에", "Later"), role: .cancel) {}
        } message: { draft in
            Text(draftSummary(draft))
        }
    }

    private func draftSummary(_ draft: FlightFareDraft) -> String {
        func city(_ code: String) -> String {
            FlightPlacement.choice(code).map { language == .korean ? $0.nameKo : $0.nameEn } ?? code
        }
        let parts = draft.day.flatMap(TravelTripDay.components)
        let day = parts.map { language.text(" · \($0.month ?? 0)월 \($0.day ?? 0)일", " · \($0.month ?? 0)/\($0.day ?? 0)") } ?? ""
        let money = LedgerMoney.text(draft.exactAmount ?? Double(draft.amount), currency: draft.currency, language: language)
        let route = "\(FlightFare.airlineName(draft.airline)) · \(city(draft.origin)) → \(city(draft.destination))\(day) · \(money)"
        return route + "\n" + language.text("편명이 없어 항공편을 골라야 해요.", "There's no flight number, so pick the flight.")
    }

    private func pick(_ draft: FlightFareDraft) {
        center.draft = nil
        Task { @MainActor in
            guard let found = await model.tripForFlightDraft(draft) else {
                center.say(language.text("탑승일을 몰라 여행을 정하지 못했어요. 여행 화면의 항공편 찾기에서 넣어 주세요.",
                                         "Couldn't tell the boarding day. Add it from Find a flight in the trip."))
                return
            }
            pickedItem = false
            let item = Picking(draft: draft, trip: found.trip, createdTrip: found.created)
            opened = item
            picking = item
        }
    }

    /// 새로 만든 여행에 아무 편도 넣지 않고 닫았으면 그 빈 여행을 지운다.
    private func finishPicking() {
        defer { opened = nil }
        guard let item = opened, item.createdTrip, !pickedItem,
              !(model.snapshot.settings.travelTripItems ?? []).contains(where: { $0.tripID == item.trip.id }) else { return }
        Task { @MainActor in await model.deleteTravelTrip(item.trip.id) }
    }

    private func resolve(_ request: FlightIngest.Confirmation, cardID: String?) {
        center.confirmation = nil
        Task { @MainActor in center.show(await model.resolveFlightConfirmation(request, attachTo: cardID)) }
    }
}
