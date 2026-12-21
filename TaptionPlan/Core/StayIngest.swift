import Foundation
import TaptionRouteEngine
import TaptionPlanStore
import TaptionPlanCore

/// 숙박 예약 알림·결제 문자 → 여행 일정의 숙소 칸(STAY1120A01, 브리지 20261120-1820 H절). 시각 하나가 아니라 체크인~체크아웃 기간이다.
/// 규칙만으로 읽는다(서버·AI 없음). 예약번호·투숙객 이름은 읽지도 저장하지도 않는다. 국내 도시(`RidePlaceCatalog`)만 여행을 새로 만든다.
enum StayParser {
    struct Stay: Equatable, Sendable {
        var name: String?
        var city: String?
        var checkIn: FlightAlertDate
        var checkOut: FlightAlertDate?
        var nights: Int?
        var checkInTime: FlightAlertTime?
        var checkOutTime: FlightAlertTime?
        var channel: String?
        /// `booked`·`tentative`·`cancelled`
        var status: String
    }

    static let clues = ["체크인", "체크아웃", "투숙", "숙박", "객실", "숙소", "호텔", "펜션", "리조트", "게스트하우스"]
    static let channels = ["야놀자", "여기어때", "트립닷컴", "아고다", "에어비앤비", "부킹닷컴", "호텔스닷컴", "익스피디아", "네이버", "Agoda", "Booking", "Expedia", "Airbnb", "Trip.com"]

    /// 숙박 예약으로 읽히면 그 내용, 아니면 nil. 편명이 있으면(항공+호텔 묶음) 항공 쪽 몫이라 nil.
    static func parse(_ text: String) -> Stay? {
        guard text.count <= 2_000, !FlightAlertText.isMarketing(text), clues.contains(where: text.contains), !text.contains("온라인 체크인"),
              FlightFare.flightNumber(in: text) == nil else { return nil }
        let hasNights = text.range(of: #"\d\s?박"#, options: .regularExpression) != nil
        // 숙박이라는 단서가 문구에 있어야 한다(가게 이름 「○○호텔」 결제만으로는 아니다).
        guard text.contains("체크인") || text.contains("체크아웃") || text.contains("투숙") || text.contains("숙박") || hasNights else { return nil }
        var checkIn: FlightAlertDate?, checkOut: FlightAlertDate?, inTime: FlightAlertTime?, outTime: FlightAlertTime?
        // 「체크인 12/20(토) 15:00」: 낱말 바로 뒤(30자 안)의 날짜와 시각.
        func near(_ word: String) -> (FlightAlertDate, FlightAlertTime?)? {
            guard let range = text.range(of: word) else { return nil }
            let window = String(text[range.upperBound...].prefix(30))
            guard let (date, after) = FlightFare.firstDate(in: window) else { return nil }
            return (date, FlightFare.firstTime(in: after.prefix(16)))
        }
        if let found = near("체크인") { checkIn = found.0; inTime = found.1 }
        if let found = near("체크아웃") { checkOut = found.0; outTime = found.1 }
        // 「12/20 ~ 12/23」·「2026-12-20~2026-12-23」: 물결 앞의 마지막 날짜와 바로 뒤의 날짜.
        if checkIn == nil || checkOut == nil, let tilde = text.firstIndex(where: { $0 == "~" || $0 == "～" }) {
            if checkIn == nil { checkIn = lastDate(in: String(text[..<tilde])) }
            let after = String(text[text.index(after: tilde)...].drop { $0 == " " }.prefix(14))
            if checkOut == nil, let (date, _) = FlightFare.firstDate(in: after) { checkOut = date }
        }
        // 「2박 · 12/20」처럼 날짜 하나와 박 수만 있으면, 시각이 붙지 않은 날짜(승인 시각이 아닌 것)를 체크인으로.
        if checkIn == nil, hasNights { checkIn = FlightFare.boardingGuess(in: text) }
        guard let checkIn else { return nil }
        let nights = firstMatch(#"(\d{1,2})\s?박"#, in: text).flatMap(Int.init)
        let status = text.contains("취소") ? "cancelled" : (text.contains("접수") || text.contains("대기") ? "tentative" : "booked")
        return Stay(name: stayName(in: text), city: RidePlaceCatalog.cities.keys.sorted { $0.count > $1.count }.first(where: text.contains),
                    checkIn: checkIn, checkOut: checkOut, nights: nights, checkInTime: inTime, checkOutTime: outTime,
                    channel: channels.first { text.localizedCaseInsensitiveContains($0) }, status: status)
    }

    /// 글에서 마지막 날짜(범위의 앞쪽).
    static func lastDate(in text: String) -> FlightAlertDate? {
        var rest = text, last: FlightAlertDate?
        while let (date, after) = FlightFare.firstDate(in: rest) {
            last = date
            rest = String(after)
        }
        return last
    }

    /// 「숙소명: ○○」 같은 칸, 없으면 숙소 낱말로 끝나는 이름(「제주 바다 호텔」).
    static func stayName(in text: String) -> String? {
        if let labeled = firstMatch(#"(?:숙소명|숙소|호텔명|상품명|숙박\s?시설)\s*[:：]\s*([^\n]{2,40})"#, in: text) {
            return labeled.trimmingCharacters(in: .whitespaces)
        }
        return firstMatch(#"((?:[가-힣A-Za-z0-9]+\s){0,2}[가-힣A-Za-z0-9]*(?:호텔|리조트|펜션|게스트하우스|스테이|모텔|콘도|호스텔))"#, in: text)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .flatMap { name in channels.contains(where: { name.hasPrefix($0) }) ? String(name.drop { !$0.isWhitespace }).trimmingCharacters(in: .whitespaces) : name }
            .flatMap { $0.count >= 2 ? $0 : nil }
    }

    private static func firstMatch(_ pattern: String, in text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(match.range(at: 1), in: text) else { return nil }
        return String(text[range])
    }

    /// 체크인·체크아웃 날(`YYYY-MM-DD`)과 박 수. 체크아웃이 없으면 박 수로, 그것도 없으면 1박.
    static func period(_ stay: Stay, now: Date, calendar: Calendar) -> (checkIn: String, checkOut: String, nights: Int)? {
        guard let start = stay.checkIn.resolved(reference: now, calendar: calendar) else { return nil }
        let inKey = String(format: "%04d-%02d-%02d", start.year, start.month, start.day)
        var outKey: String?
        if let out = stay.checkOut {
            var year = out.year ?? start.year
            if out.year == nil, (out.month, out.day) < (start.month, start.day) { year += 1 }
            outKey = String(format: "%04d-%02d-%02d", year, out.month, out.day)
        }
        if outKey == nil || (TravelTripDay.days(from: inKey, to: outKey ?? inKey) ?? 0) <= 0 {
            var utc = Calendar(identifier: .gregorian)
            utc.timeZone = .gmt
            let nights = max(1, stay.nights ?? 1)
            guard let date = TravelTripDay.components(inKey).flatMap(utc.date(from:)).flatMap({ utc.date(byAdding: .day, value: nights, to: $0) }) else { return nil }
            outKey = TravelTripDay.string(for: date, offsetSeconds: 0)
        }
        guard let outKey, let nights = TravelTripDay.days(from: inKey, to: outKey), (1...60).contains(nights) else { return nil }
        return (inKey, outKey, nights)
    }
}

extension AppModel {
    /// 숙박 예약을 일정에 넣는다. 같은 숙소·같은 체크인이면 한 칸(문자+알림을 합침, H-4-1), 취소는 상태만 바꾼다(H-1-3).
    /// 체크인 날을 덮는 여행이 없으면 I절대로 「도시 n박 n+1일」 여행을 만든다. 앱이 만든 여행이면 체크아웃까지 기간을 늘린다(줄이지 않음).
    @MainActor
    func ingestStay(
        _ stay: StayParser.Stay, raw: String, expense: (id: String, amount: Int, currency: String)? = nil, stashesWithoutTrip: Bool = true,
        now: Date = .now, calendar: Calendar = .autoupdatingCurrent
    ) async -> FlightIngest.Reply {
        guard acceptsDataMutation(), let period = StayParser.period(stay, now: now, calendar: calendar) else { return .unreadable }
        let city = stay.city.flatMap { RidePlaceCatalog.cities[$0] }
        let name = stay.name ?? stay.city.map { MapHomeLanguage.current.text("\($0) 숙소", "Stay in \(RidePlaceCatalog.cities[$0]?.nameEn ?? $0)") }
            ?? MapHomeLanguage.current.text("숙소", "Stay")
        // 이미 있는 숙소 칸: 같은 이름·같은 체크인.
        let items = snapshot.settings.travelTripItems ?? []
        if let index = items.firstIndex(where: { item in
            guard let fields = item.stay else { return false }
            return fields.checkIn == period.checkIn && LedgerMessageParser.normalizedName(fields.stayName) == LedgerMessageParser.normalizedName(name)
        }) {
            var updated = items
            var fields = updated[index].stay ?? TravelStayFields(stayName: name, checkIn: period.checkIn, checkOut: period.checkOut, nights: period.nights)
            if fields.status != "cancelled" { fields.status = stay.status }
            if fields.channel == nil { fields.channel = stay.channel }
            if let expense, fields.fareExpenseID == nil { fields.fareAmount = expense.amount; fields.fareCurrency = expense.currency; fields.fareExpenseID = expense.id }
            guard fields != updated[index].stay else { return .stayAttached(created: false, cancelled: fields.status == "cancelled") }
            updated[index].stay = fields
            updated[index].status = fields.status == "cancelled" ? nil : (fields.status == "tentative" ? "tentative" : "booked")
            snapshot.settings.travelTripItems = updated
            return await persist() ? .stayAttached(created: false, cancelled: fields.status == "cancelled") : .deferred
        }
        // 없던 예약의 취소 알림은 새 칸을 만들지 않는다.
        guard stay.status != "cancelled" else { return .deferred }
        var trip = FlightIngest.trip(on: period.checkIn, in: snapshot.settings.travelTrips ?? [])
        if trip == nil, let city {
            if await extendAutomaticTrip(toDay: period.checkOut, leavingFrom: [city.nameKo, city.nameEn]) {
                trip = FlightIngest.trip(on: period.checkIn, in: snapshot.settings.travelTrips ?? [])
            }
            if trip == nil, FlightAutoCard.autoTripEnabled(), await createAutomaticStayTrip(checkIn: period.checkIn, checkOut: period.checkOut, nights: period.nights, city: city) {
                trip = FlightIngest.trip(on: period.checkIn, in: snapshot.settings.travelTrips ?? [])
            }
        }
        guard let trip else {
            if stashesWithoutTrip { FlightInbox.stash(raw, now: now) }
            return .noTrip
        }
        // 앱이 만든 여행이면 체크아웃까지 늘린다.
        if (TravelTripDay.days(from: trip.endDay, to: period.checkOut) ?? 0) > 0, trip.nameIsAutomatic != nil {
            await stretchAutomaticTrip(trip.id, toDay: period.checkOut)
        }
        let inTime = stay.checkInTime ?? FlightAlertTime(hour: 15, minute: 0)
        let outTime = stay.checkOutTime ?? FlightAlertTime(hour: 11, minute: 0)
        guard let start = AppModel.koreaDate(day: period.checkIn, time: inTime), let end = AppModel.koreaDate(day: period.checkOut, time: outTime), end > start,
              let itemID = await addTripItem(
                tripID: trip.id, kind: .lodging, title: name, start: start, end: end, offsetSeconds: AppModel.koreaOffset, endOffsetSeconds: AppModel.koreaOffset,
                place: city.map { TravelItemPlace(name: name, latitude: $0.latitude, longitude: $0.longitude) }
              ) else { return .deferred }
        var all = snapshot.settings.travelTripItems ?? []
        guard let index = all.firstIndex(where: { $0.tripID == trip.id && $0.itemID == itemID }) else { return .deferred }
        all[index].stay = TravelStayFields(
            stayName: name, stayArea: stay.city, checkIn: period.checkIn, checkOut: period.checkOut, nights: period.nights, channel: stay.channel,
            fareAmount: expense?.amount, fareCurrency: expense?.currency, fareExpenseID: expense?.id, status: stay.status
        )
        all[index].status = stay.status == "tentative" ? "tentative" : "booked"
        all[index].source = "stayAlert"
        snapshot.settings.travelTripItems = all
        return await persist() ? .stayAttached(created: true, cancelled: false) : .deferred
    }

    /// 숙박으로 여행을 만든다(I-2): 체크인~체크아웃, 이름 「도시 n박 n+1일」, 자동 이름 표시.
    @MainActor
    func createAutomaticStayTrip(checkIn: String, checkOut: String, nights: Int, city: RidePlaceCatalog.City) async -> Bool {
        let language = MapHomeLanguage.current
        let name = language == .korean ? city.nameKo : city.nameEn
        var trip = TravelTrip(
            id: UUID().uuidString, title: FlightAutoCard.tripTitle(city: name, nights: nights, existing: (snapshot.settings.travelTrips ?? []).map(\.title), language: language),
            startDay: checkIn, endDay: checkOut, countryCode: "KR", regionName: name, latitude: city.latitude, longitude: city.longitude, timeZoneID: "Asia/Seoul"
        )
        trip.nameIsAutomatic = true
        let saved = await saveTravelTrip(trip)
        if saved { TaptionDiagnosticsLog.record("stay_auto_trip", fields: ["country": "KR"]) }
        return saved
    }

    /// 숙박 결제 문자(H-5-1): 가계부에 넣은 결제가 숙박 예약으로 읽히면 숙소 칸을 만들고 금액을 붙인다. 아니면 아무것도 하지 않는다.
    @MainActor
    @discardableResult
    func linkStayPayment(_ entry: LedgerEntry, text: String, now: Date = .now) async -> Bool {
        guard entry.kind == .expense, entry.canceledAt == nil, let stay = StayParser.parse(text), stay.status != "cancelled" else { return false }
        let reply = await ingestStay(stay, raw: text, expense: (entry.id.uuidString, Int(saturating: entry.amount.rounded()), entry.currency), stashesWithoutTrip: false, now: now)
        if case .stayAttached = reply { return true }
        return false
    }
}
