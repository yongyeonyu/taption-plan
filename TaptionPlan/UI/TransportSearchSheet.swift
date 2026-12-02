import SwiftUI
import TaptionPlanStore

/// 이동편 찾기(TRN1120A01 D 조회 화면, 대표 결정 2026-11-29 「C 섞어서 보기」). 출발·도착 도시와 날을 고르면
/// 국내선·기차·고속버스를 한꺼번에 묻고 출발 시각 순 한 목록으로 보인다. 한 줄을 누르면 그 편을 일정에 넣는다.
/// 서버로는 도시(역·터미널) 이름·공항 코드·날짜만 보낸다. 한쪽 조회가 안 돼도 나머지는 보인다.
struct TransportSearchSheet: View {
    @Bindable var model: AppModel
    let language: MapHomeLanguage
    let trip: TravelTrip
    var onAdded: (String) -> Void = { _ in }

    private enum Side: Identifiable { case from, to; var id: Int { self == .from ? 0 : 1 } }

    @Environment(\.dismiss) private var dismiss
    @State private var from = "서울"
    @State private var to = ""
    @State private var day = ""
    @State private var rows: [TransportSearch.Row] = []
    @State private var missing: [TransportSearch.Mode] = []
    @State private var isLoading = false
    @State private var loadToken = 0
    @State private var isSaving = false
    @State private var didFail = false

    private var conditionKey: String { "\(from)|\(to)|\(day)" }

    private var stripDays: [String] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let first = trip.startDay.isEmpty ? TravelTripDay.string(for: .now, offsetSeconds: TimeZone.current.secondsFromGMT()) : trip.startDay
        guard let start = TravelTripDay.components(first).flatMap({ calendar.date(from: $0) }) else { return [first] }
        var days: [String] = []
        for offset in -1...7 {
            if let date = calendar.date(byAdding: .day, value: offset, to: start) { days.append(TravelTripDay.string(for: date, offsetSeconds: 0)) }
        }
        if !day.isEmpty, !days.contains(day) { days = ([day] + days).sorted() }
        return days
    }

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    searchCard
                    resultSection
                    if didFail {
                        Section { Text(language.text("일정에 넣지 못했어요. 다시 해 주세요.", "Could not add it. Try again.")).foregroundStyle(Color.tpReferenceRose) }
                    }
                }
                .tpListRows()
            }
            .tpListStyle()
            .navigationTitle(language.text("이동편 찾기", "Find transport"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(language.text("닫기", "Close")) { dismiss() } } }
            .onAppear {
                if day.isEmpty { day = trip.startDay.isEmpty ? stripDays.dropFirst().first ?? "" : trip.startDay }
                // 여행 이름에 도시가 있으면 도착으로 둔다(「부산 당일」 → 부산).
                if to.isEmpty, let city = TransportSearch.cities.first(where: { trip.title.contains($0) }), city != from { to = city }
            }
            .task(id: conditionKey) {
                try? await Task.sleep(for: .milliseconds(300))
                guard !Task.isCancelled else { return }
                await load()
            }
        }
        .accessibilityIdentifier("transportSearchSheet")
    }

    // MARK: 검색 카드

    private var searchCard: some View {
        Section {
            HStack(spacing: 8) {
                cityMenu(from, placeholder: language.text("출발", "From"), id: "transportFrom") { from = $0; if to == $0 { to = "" } }
                Button { (from, to) = (to.isEmpty ? from : to, from) } label: { Image(systemName: "arrow.left.arrow.right").frame(width: 44, height: 44) }
                    .buttonStyle(.plain)
                    .foregroundStyle(Color.tpReferenceBlue)
                    .accessibilityLabel(language.text("출발·도착 바꾸기", "Swap"))
                cityMenu(to, placeholder: language.text("도착", "To"), id: "transportTo") { to = $0; if from == $0 { from = "" } }
            }
            FlightDateStrip(language: language, days: stripDays, selected: $day, marked: Set([trip.startDay, trip.endDay].filter { !$0.isEmpty }))
        } header: {
            Text(language.text("항공·기차·버스", "Air · Train · Bus"))
                .tpSectionHeader()
        } footer: {
            Text(language.text("도시 이름·공항 코드·날짜만 서버로 보냅니다. 버스는 고속버스만 찾습니다.", "Only city names, airport codes and the date are sent. Buses are express buses only."))
        }
    }

    private func cityMenu(_ city: String, placeholder: String, id: String, pick: @escaping (String) -> Void) -> some View {
        Menu {
            ForEach(TransportSearch.cities, id: \.self) { name in
                Button(language.runtimeText(name, RidePlaceCatalog.cities[name]?.nameEn ?? name)) { pick(name) }
            }
        } label: {
            VStack(alignment: .leading, spacing: 1) {
                Text(city.isEmpty ? placeholder : language.runtimeText(city, RidePlaceCatalog.cities[city]?.nameEn ?? city))
                    .font(.title3.weight(TaptionWeight.heading)).foregroundStyle(city.isEmpty ? Color.tpSecondary : Color.tpInk)
                Text(placeholder).font(.caption).foregroundStyle(Color.tpSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(8)
            .overlay(RoundedRectangle(cornerRadius: TaptionCorner.small).stroke(Color.tpReferenceGray.opacity(0.3)))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }

    // MARK: 결과

    @ViewBuilder
    private var resultSection: some View {
        Section {
            if from.isEmpty || to.isEmpty {
                Text(language.text("출발과 도착 도시를 고르세요.", "Choose where you leave from and go to.")).foregroundStyle(Color.tpSecondary)
            } else if isLoading, rows.isEmpty {
                HStack { ProgressView(); Text(language.text("찾는 중…", "Searching…")).foregroundStyle(Color.tpSecondary) }
            } else if rows.isEmpty {
                Text(language.text("찾은 편이 없어요.", "Nothing found.")).foregroundStyle(Color.tpSecondary)
            } else {
                ForEach(rows) { row in
                    Button { Task { await add(row) } } label: { resultRow(row) }
                        .buttonStyle(.plain)
                        .disabled(isSaving)
                        .accessibilityIdentifier("transportRow-\(row.mode.rawValue)-\(row.departureMinute)")
                }
            }
        } footer: {
            if !missing.isEmpty, !from.isEmpty, !to.isEmpty {
                Text(language.text("받지 못함: ", "Not available: ") + missing.map(modeName).joined(separator: " · "))
            }
        }
    }

    private func resultRow(_ row: TransportSearch.Row) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol(row.mode)).foregroundStyle(TravelInk.plan).frame(width: 24)
            VStack(alignment: .leading, spacing: 1) {
                Text(row.service).font(.subheadline.weight(.semibold))
                Text(times(row)).font(.caption.monospacedDigit()).foregroundStyle(Color.tpSecondary)
            }
            Spacer(minLength: 4)
            if let fare = row.fare {
                Text(LedgerMoney.text(Double(fare), language: language)).font(.footnote.weight(.medium).monospacedDigit())
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private func times(_ row: TransportSearch.Row) -> String {
        var text = Self.clock(row.departureMinute)
        if let arrival = row.arrivalMinute { text += " → " + Self.clock(arrival) }
        if let minutes = row.durationMinutes, minutes > 0 {
            text += " · " + (minutes >= 60 ? language.text("\(minutes / 60)시간 \(minutes % 60)분", "\(minutes / 60) h \(minutes % 60) min") : language.text("\(minutes)분", "\(minutes) min"))
        }
        return text
    }

    private static func clock(_ minute: Int) -> String { String(format: "%02d:%02d", minute / 60 % 24, minute % 60) }

    private func symbol(_ mode: TransportSearch.Mode) -> String {
        switch mode {
        case .flight: "airplane"
        case .train: "train.side.front.car"
        case .bus: "bus.fill"
        }
    }

    private func modeName(_ mode: TransportSearch.Mode) -> String {
        switch mode {
        case .flight: language.text("항공", "Air")
        case .train: language.text("기차", "Train")
        case .bus: language.text("버스", "Bus")
        }
    }

    // MARK: 동작

    private func load() async {
        guard !from.isEmpty, !to.isEmpty, from != to, !day.isEmpty else { rows = []; missing = []; return }
        loadToken += 1
        let token = loadToken
        isLoading = true
        defer { if token == loadToken { isLoading = false } }
        let (origin, destination, dayKey) = (from, to, day)
        let airports = TransportSearch.flightAirports(from: origin, to: destination)
        async let trains = TrainLookup.fetch(from: origin, to: destination, day: dayKey)
        async let buses = BusLookup.fetch(from: origin, to: destination, day: dayKey, kind: .express)
        async let departures = Self.flights(airports?.from, day: dayKey, direction: .dep)
        async let arrivals = Self.flights(airports?.to, day: dayKey, direction: .arr)
        let (trainOutcome, busOutcome, depOutcome, arrOutcome) = await (trains, buses, departures, arrivals)
        guard token == loadToken else { return }
        var lost: [TransportSearch.Mode] = []
        var flightRows: [FlightSearch.Row] = []
        if let airports {
            var depRows: [FlightListing] = [], arrRows: [FlightListing] = []
            if case .found(let value) = depOutcome { depRows = value.flights }
            if case .found(let value) = arrOutcome { arrRows = value.flights }
            if case .unavailable = depOutcome, case .unavailable = arrOutcome { lost.append(.flight) }
            flightRows = FlightSearch.filtered(FlightSearch.domestic(dep: depRows, arr: arrRows, origin: airports.from, destination: airports.to).rows, directOnly: true)
        }
        var trainRows: [TrainListing] = []
        if case .found(let value) = trainOutcome { trainRows = value.trains } else { lost.append(.train) }
        var busRows: [BusListing] = []
        if case .found(let value) = busOutcome { busRows = value.buses } else { lost.append(.bus) }
        rows = TransportSearch.merged(flights: flightRows, trains: trainRows, buses: busRows)
        missing = lost
    }

    /// 공항이 없으면 묻지 않는다(nil).
    private static func flights(_ airport: String?, day: String, direction: FlightLookup.Direction) async -> FlightLookup.Outcome? {
        guard let airport else { return nil }
        return await FlightLookup.fetch(.schedule, airport: airport, day: day, direction: direction)
    }

    private func add(_ row: TransportSearch.Row) async {
        guard !isSaving else { return }
        isSaving = true
        defer { isSaving = false }
        didFail = false
        let id: String?
        switch row.payload {
        case .flight(let flight):
            guard let draft = FlightPlacement.draft(from: flight, day: day) else { didFail = true; return }
            id = await TripSharePlanEditor.addItem(
                model: model, tripID: trip.id, kind: .flight, title: draft.title, start: draft.start, end: draft.end,
                offsetSeconds: draft.startOffsetSeconds, endOffsetSeconds: draft.endOffsetSeconds, place: draft.arrivalPlace, flight: draft.fields
            )
            if id != nil { await model.syncFlightBriefings() }
        case .train, .bus:
            let kind: TripImportItem.Kind = row.mode == .bus ? .bus : .train
            guard let start = AppModel.koreaDate(day: day, minute: row.departureMinute),
                  let fields = TransportSearch.rideFields(row, from: from, to: to) else { didFail = true; return }
            let end = start.addingTimeInterval(Double(TransportSearch.duration(row)) * 60)
            let place = RidePlaceCatalog.city(for: to).map { TravelItemPlace(name: to, latitude: $0.latitude, longitude: $0.longitude) }
            id = await TripSharePlanEditor.addItem(
                model: model, tripID: trip.id, kind: kind, title: TransportSearch.title(row, from: from, to: to), start: start, end: end,
                offsetSeconds: AppModel.koreaOffset, endOffsetSeconds: AppModel.koreaOffset, place: place
            )
            if let id { await model.attachRideFields(tripID: trip.id, itemID: id, fields: fields, source: "search") }
        }
        guard let id else { didFail = true; return }
        onAdded(id)
        dismiss()
    }
}
