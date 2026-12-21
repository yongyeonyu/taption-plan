import Foundation
import TaptionRouteEngine
import TaptionPlanStore

/// 기차·고속/시외버스·여객선 예약 알림을 읽는다(TRN1120A01 D-3~D-5). 항공과 같은 통로(단축어·공유·붙여넣기)로 들어오고
/// `FlightIngest.looksLikeFlightAlert`가 이쪽도 본다. 읽기만 하고 예약·결제·취소는 하지 않는다.
/// 이름·예약번호·좌석은 기기 안(`rideLog`)에만 두고 서버·AI·로그로 보내지 않는다.
enum RideParser {
    enum Vehicle: String, Equatable, Sendable {
        case train, expressBus, intercityBus, ferry

        /// 일정 칸 종류(`TripImportItem.Kind` 글).
        var kind: String {
            switch self {
            case .train: "train"
            case .expressBus, .intercityBus: "bus"
            case .ferry: "ferry"
            }
        }
    }

    struct Ride: Equatable, Sendable {
        var vehicle: Vehicle
        var serviceNumber: String?
        var serviceName: String?
        var origin: String
        var destination: String
        var date: FlightAlertDate
        var departure: FlightAlertTime?
        var arrival: FlightAlertTime?
        var boarding: FlightAlertTime?
        var car: String?
        var seat: String?
        var reservation: String?
        var fare: Int?
        /// `booked`·`cancelled`·`changed`
        var status: String
    }

    /// 열차 이름과 번호(「KTX 101」「ITX-새마을 1001」「무궁화호 1201」).
    static let trainPattern = #"(KTX(?:-산천|-이음|-청룡)?|SRT|ITX-새마을|ITX-청춘|ITX-마음|새마을호?|무궁화호?|누리로)\s?(\d{1,4})\s?(?:열차|편)?"#
    static let trainWords = ["코레일", "korail", "레츠코레일", "코레일톡", "[sr]", "승차권"]
    static let busWords = ["고속버스", "시외버스", "코버스", "티머니고속", "티머니go", "버스타고", "버스 예매", "버스예매"]
    static let ferryWords = ["여객선", "승선권", "쾌속선", "카페리", "선표", "가보고싶은섬", "출항"]
    static let busGrades = ["심야우등", "심야", "프리미엄", "우등", "일반"]
    static let ferryGrades = ["쾌속선", "카페리", "우등실", "일반실", "특실"]

    /// 승차·승선·예약 단서가 있는 이동 알림은 필드가 빠져도 일반 공유 글이나 AI로 넘기지 않는다.
    static func looksLikeNotice(_ raw: String) -> Bool {
        guard !FlightAlertText.isMarketing(raw) else { return false }
        let lower = raw.lowercased()
        let railway = firstMatch(trainPattern, in: raw) != nil || trainWords.contains(where: lower.contains)
        let other = busWords.contains(where: lower.contains) || ferryWords.contains(where: lower.contains)
        guard railway || other else { return false }
        if !other, lower.contains("항공") || lower.contains("공항") { return false }
        return ["예약", "예매", "승차권", "승선권", "결항", "운항통제", "운항 통제", "운휴", "반환", "취소", "변경", "탑승 안내", "승선 안내"].contains(where: raw.contains)
    }

    /// 예약·변경·취소 결과가 아직 확정되지 않은 글은 검토 대상으로 둔다.
    static func isPending(_ raw: String) -> Bool {
        let exclusions = ["예약대기", "예약 대기", "예매대기", "예매 대기", "대기자", "대기접수", "대기 접수",
                          "예약요청", "예약 요청", "예매요청", "예매 요청", "예약가능", "예약 가능", "예매가능", "예매 가능",
                          "예약안내", "예약 안내", "예매안내", "예매 안내", "예약이 필요", "예매가 필요", "미확정", "미결제", "결제 대기",
                          "취소 요청", "취소요청", "변경 요청", "변경요청", "취소 가능", "변경 가능", "취소 안내", "변경 안내"]
        return exclusions.contains(where: raw.contains)
    }

    static func confirmsBooking(_ raw: String) -> Bool {
        guard !isPending(raw), status(of: raw) == "booked" else { return false }
        return ["예약", "예매", "승차권", "승선권", "결제완료", "결제 완료", "발권"].contains(where: raw.contains)
    }

    /// 예약 알림이면 읽은 값, 아니면 nil. 구간(출발·도착)과 날짜가 있어야 한다 — 결제 문자의 승인 날짜를 탑승일로 잡지 않게.
    static func parse(_ raw: String) -> Ride? {
        let text = raw.replacingOccurrences(of: "[Web발신]", with: " ")
        guard !FlightAlertText.isMarketing(text) else { return nil }
        let lower = text.lowercased()
        let train = firstMatch(trainPattern, in: text)
        let vehicle: Vehicle
        if train != nil {
            vehicle = .train
        } else if ferryWords.contains(where: lower.contains) || lower.contains("승선") {
            vehicle = .ferry
        } else if busWords.contains(where: lower.contains) {
            vehicle = lower.contains("시외") ? .intercityBus : .expressBus
        } else if trainWords.contains(where: lower.contains) {
            vehicle = .train
        } else {
            return nil
        }
        // 항공 알림(공항·항공사)은 열차 번호가 없으면 항공 쪽에 둔다.
        if train == nil, text.contains("공항") || text.contains("항공") { return nil }

        // 열차 이름의 「-」를 구간 화살표로 읽지 않게 지운 글에서 구간을 찾는다.
        var body = text
        if let train { body.replaceSubrange(train.range, with: " ") }
        // 예약번호에 포함된 하이픈이나 「번호」를 구간·선박명으로 읽지 않는다.
        let reservationMatch = firstMatch(#"(?:예약|예매|승차권|승선권)\s*번호\s*[:：]?\s*([A-Za-z0-9-]{4,24})"#, in: body)
        let reservation = reservationMatch.map { String(body[$0.groups[0]]) }
        if let reservationMatch { body.replaceSubrange(reservationMatch.range, with: " ") }
        guard let route = route(in: body), let (date, _) = FlightFare.firstDate(in: body) else { return nil }

        var departure = route.departure ?? labeled(["출발", "출항"], in: body)
        let boarding = labeled(["승선"], in: body)
        var arrival = route.arrival ?? labeled(vehicle == .ferry ? ["입항", "도착"] : ["도착"], in: body)
        if departure == nil, let (_, after) = FlightFare.firstDate(in: body) {
            // 날짜 바로 뒤 첫 시각을 출발로 본다. 승선 시각이면 쓰지 않는다.
            if let first = FlightFare.firstTime(in: after), first != boarding, first != arrival { departure = first }
        }
        if arrival == departure { arrival = nil }

        var ride = Ride(vehicle: vehicle, origin: route.origin, destination: route.destination, date: date,
                        departure: departure, arrival: arrival, boarding: boarding, status: status(of: text))
        switch vehicle {
        case .train:
            if let train {
                let name = String(text[train.groups[0]])
                ride.serviceName = name.hasSuffix("호") ? String(name.dropLast()) : name
                ride.serviceNumber = "\(ride.serviceName ?? name) \(text[train.groups[1]])"
            }
        case .expressBus, .intercityBus:
            ride.serviceName = busGrades.first(where: text.contains) ?? (vehicle == .intercityBus ? "시외" : nil)
            if let departure { ride.serviceNumber = String(format: "%02d:%02d ", departure.hour, departure.minute) + "\(route.origin)→\(route.destination)" }
        case .ferry:
            ride.serviceName = ferryGrades.first(where: text.contains)
            let declaredVessel = firstMatch(#"(?:선박명|선명)\s*[:：]\s*([가-힣A-Za-z0-9]{2,16})(?![가-힣A-Za-z0-9])"#, in: body)
            let namedVessel = declaredVessel ?? firstMatch(#"(?<![가-힣A-Za-z0-9])([가-힣A-Za-z0-9]{2,12}(?<!번)호)(?![가-힣A-Za-z0-9])"#, in: body)
            ride.serviceNumber = namedVessel.map { String(body[$0.groups[0]]) }
        }
        ride.car = firstMatch(#"(\d{1,2})\s?호차"#, in: text).map { String(text[$0.groups[0]]) }
        ride.seat = firstMatch(#"(?:호차|좌석(?:번호)?\s*[:：]?)\s*(\d{1,2}[A-Da-d]?)(?![\d])"#, in: text).map { String(text[$0.groups[0]]).uppercased() }
        ride.reservation = reservation
        ride.fare = firstMatch(#"(\d{1,3}(?:,\d{3})+|\d{4,7})\s?원"#, in: text).flatMap { Int(text[$0.groups[0]].replacingOccurrences(of: ",", with: "")) }
        return ride
    }

    /// 열차번호로 받은 시간표라도 역 후보가 남았거나 편이 둘 이상이면 시각을 임의 선택하지 않는다.
    static func applyingTrainSchedule(_ result: TrainLookup.Result, to ride: Ride) -> Ride? {
        guard ride.vehicle == .train, result.resolved, let number = ride.serviceNumber,
              let digits = Int(number.filter(\.isNumber)) else { return nil }
        let matches = result.trains.filter { row in
            guard Int(row.trainNumber) == digits else { return false }
            if let expected = ride.serviceName {
                guard let actual = row.trainType, normalizedTrainType(expected) == normalizedTrainType(actual) else { return false }
            }
            if let origin = row.origin, cleanName(origin) != cleanName(ride.origin) { return false }
            if let destination = row.destination, cleanName(destination) != cleanName(ride.destination) { return false }
            return true
        }
        guard matches.count == 1, let row = matches.first, let departure = time(row.departureTime) else { return nil }
        var confirmed = ride
        confirmed.departure = departure
        confirmed.arrival = row.arrivalTime.flatMap(time) ?? ride.arrival
        return confirmed
    }

    private static func normalizedTrainType(_ raw: String) -> String {
        let name = raw.uppercased().filter { !$0.isWhitespace && $0 != "-" }
        return name.hasSuffix("호") ? String(name.dropLast()) : name
    }

    // MARK: 글 읽기

    struct Route: Equatable {
        var origin: String
        var destination: String
        var departure: FlightAlertTime?
        var arrival: FlightAlertTime?
    }

    /// 「서울(08:00)→부산(10:39)」「서울경부→부산」「인천항 - 백령도」, 아니면 「출발 서울 … 도착 부산」.
    static func route(in text: String) -> Route? {
        let name = #"([가-힣A-Za-z]{1,15})"#
        let clock = #"(?:\s*\(\s*(\d{1,2}:\d{2})\s*\))?"#
        func arrowRoute(_ separators: String) -> Route? {
            guard let match = firstMatch(name + clock + #"\s*"# + separators + #"\s*"# + name + clock, in: text) else { return nil }
            // 시각 칸은 비어 있을 수 있어 `all`(빈 칸은 nil)로 자리를 맞춘다.
            let origin = match.optional(0).map { cleanName(String(text[$0])) } ?? ""
            let destination = match.optional(2).map { cleanName(String(text[$0])) } ?? ""
            if !origin.isEmpty, !destination.isEmpty, origin != destination {
                return Route(origin: origin, destination: destination,
                             departure: match.optional(1).flatMap { time(String(text[$0])) }, arrival: match.optional(3).flatMap { time(String(text[$0])) })
            }
            return nil
        }
        if let route = arrowRoute(#"(?:→|->|➝|▶|>)"#) { return route }
        if let from = firstMatch(#"(?:출발(?:역|지|터미널|항)?|출항(?:지|항))\s*[:：]?\s*([가-힣]{2,15})"#, in: text),
           let to = firstMatch(#"(?:도착(?:역|지|터미널|항)?|입항(?:지|항))\s*[:：]?\s*([가-힣]{2,15})"#, in: text) {
            let origin = cleanName(String(text[from.groups[0]])), destination = cleanName(String(text[to.groups[0]]))
            if !origin.isEmpty, !destination.isEmpty, origin != destination {
                return Route(origin: origin, destination: destination)
            }
        }
        return arrowRoute(#"(?:~|-)"#)
    }

    /// 「역」「터미널」「버스터미널」은 떼고, 항구(「인천항」)는 그대로 둔다.
    static func cleanName(_ raw: String) -> String {
        var name = raw.trimmingCharacters(in: .whitespaces)
        for suffix in ["종합버스터미널", "버스터미널", "고속터미널", "터미널", "역"] where name.hasSuffix(suffix) && name.count > suffix.count + 1 {
            name = String(name.dropLast(suffix.count))
            break
        }
        let noise = ["시각", "시간", "예약", "예매", "완료", "결제", "출발", "도착", "승선", "출항"]
        return noise.contains(name) ? "" : name
    }

    /// 「출발 08:00」「08:00 출발」처럼 이름 붙은 시각.
    static func labeled(_ labels: [String], in text: String) -> FlightAlertTime? {
        for label in labels {
            if let match = firstMatch(label + #"\s*(?:시각|시간)?\s*[:：]?\s*(\d{1,2}:\d{2})"#, in: text) ?? firstMatch(#"(\d{1,2}:\d{2})\s*"# + label, in: text),
               let value = time(String(text[match.groups[0]])) { return value }
        }
        return nil
    }

    static func time(_ text: String) -> FlightAlertTime? {
        let parts = text.split(separator: ":").compactMap { Int($0) }
        guard parts.count == 2, (0...23).contains(parts[0]), (0...59).contains(parts[1]) else { return nil }
        return FlightAlertTime(hour: parts[0], minute: parts[1])
    }

    static func status(of text: String) -> String {
        if ["결항", "운항통제", "운항 통제", "운휴", "예약취소", "예약 취소", "예매취소", "예매 취소", "반환", "취소되었"].contains(where: text.contains) { return "cancelled" }
        if ["변경되었", "예약변경", "예약 변경", "시간 변경", "시각 변경", "출항 변경"].contains(where: text.contains) { return "changed" }
        return "booked"
    }

    struct Match {
        var range: Range<String.Index>
        var groups: [Range<String.Index>]
        var all: [Range<String.Index>?]
        func optional(_ index: Int) -> Range<String.Index>? { index < all.count ? all[index] : nil }
    }

    static func firstMatch(_ pattern: String, in text: String) -> Match? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let whole = Range(match.range, in: text) else { return nil }
        let all = (1..<max(1, match.numberOfRanges)).map { Range(match.range(at: $0), in: text) }
        return Match(range: whole, groups: all.compactMap { $0 }, all: all)
    }
}

/// 역·터미널·항구 이름 → 도시(자동 여행 이름·지도 위치). 공개 지명만 둔다. 대표님이 직접 늘리고 고친다(D-4-3·D-7-3-6).
enum RidePlaceCatalog {
    struct City: Equatable, Sendable {
        var nameKo: String
        var nameEn: String
        var latitude: Double
        var longitude: Double
    }

    static let cities: [String: City] = [
        "서울": .init(nameKo: "서울", nameEn: "Seoul", latitude: 37.5547, longitude: 126.9707),
        "부산": .init(nameKo: "부산", nameEn: "Busan", latitude: 35.1151, longitude: 129.0415),
        "대구": .init(nameKo: "대구", nameEn: "Daegu", latitude: 35.8796, longitude: 128.6286),
        "대전": .init(nameKo: "대전", nameEn: "Daejeon", latitude: 36.3324, longitude: 127.4342),
        "광주": .init(nameKo: "광주", nameEn: "Gwangju", latitude: 35.1379, longitude: 126.7934),
        "울산": .init(nameKo: "울산", nameEn: "Ulsan", latitude: 35.5513, longitude: 129.1385),
        "인천": .init(nameKo: "인천", nameEn: "Incheon", latitude: 37.4563, longitude: 126.7052),
        "수원": .init(nameKo: "수원", nameEn: "Suwon", latitude: 37.2659, longitude: 127.0000),
        "강릉": .init(nameKo: "강릉", nameEn: "Gangneung", latitude: 37.7641, longitude: 128.8996),
        "전주": .init(nameKo: "전주", nameEn: "Jeonju", latitude: 35.8499, longitude: 127.1616),
        "목포": .init(nameKo: "목포", nameEn: "Mokpo", latitude: 34.7915, longitude: 126.3866),
        "여수": .init(nameKo: "여수", nameEn: "Yeosu", latitude: 34.7533, longitude: 127.7487),
        "순천": .init(nameKo: "순천", nameEn: "Suncheon", latitude: 34.9454, longitude: 127.5035),
        "포항": .init(nameKo: "포항", nameEn: "Pohang", latitude: 36.0716, longitude: 129.3420),
        "경주": .init(nameKo: "경주", nameEn: "Gyeongju", latitude: 35.7984, longitude: 129.1390),
        "천안": .init(nameKo: "천안", nameEn: "Cheonan", latitude: 36.7945, longitude: 127.1046),
        "청주": .init(nameKo: "청주", nameEn: "Cheongju", latitude: 36.6202, longitude: 127.3271),
        "춘천": .init(nameKo: "춘천", nameEn: "Chuncheon", latitude: 37.8847, longitude: 127.7168),
        "속초": .init(nameKo: "속초", nameEn: "Sokcho", latitude: 38.2048, longitude: 128.5912),
        "진주": .init(nameKo: "진주", nameEn: "Jinju", latitude: 35.1797, longitude: 128.1076),
        "창원": .init(nameKo: "창원", nameEn: "Changwon", latitude: 35.2280, longitude: 128.6811),
        "안동": .init(nameKo: "안동", nameEn: "Andong", latitude: 36.5684, longitude: 128.7294),
        "통영": .init(nameKo: "통영", nameEn: "Tongyeong", latitude: 34.8544, longitude: 128.4332),
        "거제": .init(nameKo: "거제", nameEn: "Geoje", latitude: 34.8806, longitude: 128.6211),
        "완도": .init(nameKo: "완도", nameEn: "Wando", latitude: 34.3110, longitude: 126.7550),
        "제주": .init(nameKo: "제주", nameEn: "Jeju", latitude: 33.5175, longitude: 126.5219),
        "울릉": .init(nameKo: "울릉", nameEn: "Ulleung", latitude: 37.4844, longitude: 130.9058),
        "백령도": .init(nameKo: "백령도", nameEn: "Baengnyeongdo", latitude: 37.9670, longitude: 124.7170),
    ]

    /// 역·터미널·항구 이름(별칭) → 도시 이름.
    static let aliases: [String: String] = [
        "용산": "서울", "수서": "서울", "영등포": "서울", "청량리": "서울", "서울경부": "서울", "센트럴시티": "서울", "동서울": "서울",
        "강남": "서울", "상봉": "서울", "남부": "서울", "서울남부": "서울", "광명": "서울",
        "부산사상": "부산", "사상": "부산", "부산종합": "부산", "노포": "부산", "부전": "부산", "해운대": "부산",
        "동대구": "대구", "서대구": "대구", "대구": "대구",
        "서대전": "대전", "대전복합": "대전", "대전청사": "대전",
        "광주송정": "광주", "광주유스퀘어": "광주", "유스퀘어": "광주",
        "태화강": "울산", "울산통도사": "울산",
        "인천항": "인천", "인천연안": "인천", "연안부두": "인천",
        "강릉": "강릉", "정동진": "강릉",
        "목포항": "목포", "여수엑스포": "여수", "여수항": "여수",
        "신경주": "경주", "천안아산": "천안", "오송": "청주", "남춘천": "춘천",
        "포항항": "포항", "통영항": "통영", "고현": "거제", "완도항": "완도", "제주항": "제주", "도동": "울릉", "울릉도": "울릉",
    ]

    static func city(for place: String) -> City? {
        let name = RideParser.cleanName(place)
        if let city = cities[name] { return city }
        if let key = aliases[name], let city = cities[key] { return city }
        // 「인천항」「강릉역」처럼 붙은 글자를 떼고 한 번 더.
        for suffix in ["항", "역", "터미널"] where name.hasSuffix(suffix) {
            let base = String(name.dropLast(suffix.count))
            if let city = cities[base] ?? aliases[base].flatMap({ cities[$0] }) { return city }
        }
        return nil
    }
}

extension AppModel {
    /// 기차·버스·배 예약 알림을 그 날의 여행 일정에 넣는다(D-6). 같은 열차·편이면 새로 만들지 않고 시각·상태만 고친다.
    /// 결항·취소 알림은 카드를 지우지 않고 상태만 `cancelled`로 바꾼다. 그 날 여행이 없으면 여행을 자동으로 만들고(설정에서 끌 수 있음),
    /// 만들 수 없으면 항공과 같은 보관함에 두었다가 여행이 생기면 다시 시도한다.
    @MainActor
    func ingestRide(_ ride: RideParser.Ride, raw: String, onlyCards: [String]? = nil, stashesWithoutTrip: Bool = true, now: Date = .now,
                    calendar: Calendar = .autoupdatingCurrent,
                    trainLookup: @MainActor (String, String, String, String) async -> TrainLookup.Outcome = {
                        await TrainLookup.fetch(from: $0, to: $1, day: $2, train: $3)
                    }, reviewing: Bool = false) async -> FlightIngest.Reply {
        guard acceptsDataMutation() else { return .deferred }
        func review() -> FlightIngest.Reply {
            if stashesWithoutTrip { FlightInbox.stash(raw, now: now, needsRideReview: true) }
            return .rideNeedsReview
        }
        guard !RideParser.isPending(raw), let day = ride.date.resolved(reference: now, calendar: calendar) else { return review() }
        let dayKey = String(format: "%04d-%02d-%02d", day.year, day.month, day.day)
        var items = snapshot.settings.travelTripItems ?? []
        let matches = Self.rideMatches(for: ride, dayKey: dayKey, in: items)
        let selected = onlyCards.map { ids in
            matches.indices.filter { ids.contains(FlightCardMapping.cardID(tripID: items[$0].tripID, itemID: items[$0].itemID)) }
        }
        if let onlyCards, !onlyCards.isEmpty, selected?.count != 1 { return review() }
        if onlyCards == nil, !matches.indices.isEmpty, reviewing || matches.indices.count > 1 || !matches.certain {
            if stashesWithoutTrip { FlightInbox.stash(raw, now: now, needsRideReview: true) }
            let candidates = matches.indices.map { index in
                let item = items[index]
                return FlightIngest.Candidate(cardID: FlightCardMapping.cardID(tripID: item.tripID, itemID: item.itemID),
                                              title: item.title, dateText: dayKey)
            }
            return .needsConfirmation(.init(text: raw, candidates: candidates,
                                            allowsNew: RideParser.confirmsBooking(raw) && ride.departure != nil, receivedAt: now))
        }
        if let index = (selected ?? matches.indices).first {
            var fields = items[index].ride ?? Self.rideFields(ride)
            let merged = Self.rideFields(ride)
            // 상태 안내일 뿐인 글로 예약·취소 상태를 되돌리지 않는다.
            if ride.status != "booked" || RideParser.confirmsBooking(raw) { fields.status = ride.status }
            // 예전 알림에서 번호 꼬리표를 선박명으로 읽은 경우, 다음 확인된 알림에서 바로잡는다.
            let savedService = Self.rideServiceNumber(fields)
            if let old = fields.serviceNumber, savedService == nil, items[index].source == "alert",
               items[index].title == "\(old) \(ride.origin)→\(ride.destination)" {
                items[index].title = Self.rideTitle(ride)
            }
            fields.serviceNumber = savedService ?? merged.serviceNumber
            fields.serviceName = fields.serviceName ?? merged.serviceName
            if fields.fareAmount == nil {
                fields.fareAmount = merged.fareAmount
                fields.fareCurrency = merged.fareCurrency
                fields.fareSource = merged.fareSource
            }
            fields.departureTime = merged.departureTime ?? fields.departureTime
            fields.arrivalTime = merged.arrivalTime ?? fields.arrivalTime
            fields.boardingTime = merged.boardingTime ?? fields.boardingTime
            fields.carNumber = merged.carNumber ?? fields.carNumber
            fields.seatNumber = merged.seatNumber ?? fields.seatNumber
            fields.reservationLocal = merged.reservationLocal ?? fields.reservationLocal
            items[index].ride = fields
            if ride.status == "changed", let start = Self.rideStart(ride, day: dayKey) {
                let length = items[index].end.timeIntervalSince(items[index].start)
                items[index].start = start
                items[index].end = Self.rideEnd(ride, start: start, day: dayKey) ?? start.addingTimeInterval(max(60, length))
            }
            snapshot.settings.travelTripItems = items
            let item = items[index]
            let kind = TripImportItem.Kind(rawValue: item.kind) ?? .transfer
            guard await updateTripItem(tripID: item.tripID, itemID: item.itemID, kind: kind, title: item.title, start: item.start, end: item.end) else { return .deferred }
            FlightInbox.remove(raw)
            return .rideAttached(kind: ride.vehicle.kind, created: false)
        }
        guard RideParser.confirmsBooking(raw) else { return review() }
        // 시각이 없는 열차 예약은 열차번호로 시간표를 찾아 채운다(D-8-4). 조회가 안 되면 임의 시각을 만들지 않는다.
        var ride = ride
        if ride.departure == nil, ride.vehicle == .train, ride.status != "cancelled", let number = ride.serviceNumber,
           case .found(let result) = await trainLookup(ride.origin, ride.destination, dayKey, number),
           let confirmed = RideParser.applyingTrainSchedule(result, to: ride) {
            ride = confirmed
        }
        // 출항을 모르는 승선 시각은 출발 시각으로 쓰지 않는다.
        guard ride.departure != nil, let start = Self.rideStart(ride, day: dayKey) else { return review() }
        // 네트워크 조회가 끝나는 동안 먼저 반영한 카드가 생겼으면 재확인한다.
        if onlyCards == nil, (snapshot.settings.travelTripItems ?? []) != items {
            return await ingestRide(ride, raw: raw, stashesWithoutTrip: stashesWithoutTrip, now: now, calendar: calendar, trainLookup: trainLookup, reviewing: reviewing)
        }
        if reviewing, onlyCards == nil {
            return .needsConfirmation(.init(text: raw, candidates: [], allowsNew: true, receivedAt: now))
        }
        let leaving = RidePlaceCatalog.city(for: ride.origin).map { [$0.nameKo, $0.nameEn] } ?? []
        if FlightIngest.trip(on: dayKey, in: snapshot.settings.travelTrips ?? []) == nil,
           await !extendAutomaticTrip(toDay: dayKey, leavingFrom: leaving) {
            guard FlightAutoCard.autoTripEnabled(), let city = RidePlaceCatalog.city(for: ride.destination),
                  await createAutomaticRideTrip(day: dayKey, city: city) else {
                if stashesWithoutTrip { FlightInbox.stash(raw, now: now) }
                return .noTrip
            }
        }
        guard let trip = FlightIngest.trip(on: dayKey, in: snapshot.settings.travelTrips ?? []),
              let kind = TripImportItem.Kind(rawValue: ride.vehicle.kind) else { return .noTrip }
        let end = Self.rideEnd(ride, start: start, day: dayKey) ?? start.addingTimeInterval(Double(Self.defaultMinutes(ride.vehicle)) * 60)
        let place = RidePlaceCatalog.city(for: ride.destination).map {
            TravelItemPlace(name: ride.destination, latitude: $0.latitude, longitude: $0.longitude)
        }
        guard let itemID = await addTripItem(tripID: trip.id, kind: kind, title: Self.rideTitle(ride), start: start, end: end,
                                             offsetSeconds: Self.koreaOffset, endOffsetSeconds: Self.koreaOffset, place: place) else { return .deferred }
        items = snapshot.settings.travelTripItems ?? []
        if let index = items.firstIndex(where: { $0.tripID == trip.id && $0.itemID == itemID }) {
            items[index].ride = Self.rideFields(ride)
            items[index].source = "alert"
            items[index].status = "booked"
            snapshot.settings.travelTripItems = items
            guard await persist() else { return review() }
        } else { return review() }
        FlightInbox.remove(raw)
        TaptionDiagnosticsLog.record("ride_card", fields: ["kind": ride.vehicle.rawValue])
        return .rideAttached(kind: ride.vehicle.kind, created: true)
    }

    /// 이동편 찾기에서 고른 기차·버스 카드에 편 정보를 붙인다(TRN1120A01 D 조회 화면). 일정은 이미 넣은 뒤다.
    @MainActor
    @discardableResult
    func attachRideFields(tripID: String, itemID: String, fields: TravelRideFields, source: String) async -> Bool {
        guard acceptsDataMutation() else { return false }
        var items = snapshot.settings.travelTripItems ?? []
        guard let index = items.firstIndex(where: { $0.tripID == tripID && $0.itemID == itemID }) else { return false }
        items[index].ride = fields
        items[index].source = source
        snapshot.settings.travelTripItems = items
        return await persist()
    }

    /// 예약으로 국내 여행을 만든다(I절, 항공과 같은 이름 규칙). 기간은 탑승일 하루.
    @MainActor
    func createAutomaticRideTrip(day: String, city: RidePlaceCatalog.City) async -> Bool {
        let language = MapHomeLanguage.current
        let name = language == .korean ? city.nameKo : city.nameEn
        let trips = snapshot.settings.travelTrips ?? []
        var trip = TravelTrip(
            id: UUID().uuidString, title: FlightAutoCard.tripTitle(city: name, nights: 0, existing: trips.map(\.title), language: language),
            startDay: day, endDay: day, countryCode: "KR", regionName: name,
            latitude: city.latitude, longitude: city.longitude, timeZoneID: "Asia/Seoul"
        )
        trip.nameIsAutomatic = true
        let saved = await saveTravelTrip(trip)
        if saved { TaptionDiagnosticsLog.record("ride_auto_trip", fields: ["country": "KR"]) }
        return saved
    }

    static let koreaOffset = 9 * 3_600

    private static func rideServiceNumber(_ fields: TravelRideFields) -> String? {
        if fields.vehicleKind == "ferry", fields.serviceNumber?.hasSuffix("번호") == true { return nil }
        return fields.serviceNumber
    }

    /// 서로 다른 예약번호나 구간은 같은 편이라는 이유로 합치지 않는다. 약한 후보는 직접 고른다.
    static func rideMatches(for ride: RideParser.Ride, dayKey: String, in items: [TravelTripItem]) -> (indices: [Int], certain: Bool) {
        var reservations: [Int] = [], exact: [Int] = [], similar: [Int] = []
        for index in items.indices {
            let item = items[index]
            guard item.kind == ride.vehicle.kind, let fields = item.ride, fields.vehicleKind == ride.vehicle.rawValue,
                  TravelTripDay.string(for: item.start, offsetSeconds: item.startOffsetSeconds) == dayKey,
                  fields.originName == ride.origin, fields.destinationName == ride.destination else { continue }
            if let reservation = ride.reservation, let saved = fields.reservationLocal {
                if saved == reservation { reservations.append(index) }
                continue
            }
            if let number = ride.serviceNumber, let saved = rideServiceNumber(fields) {
                if saved == number {
                    if ride.departure == nil || fields.departureTime == nil || fields.departureTime == ride.departure?.text || ride.vehicle == .train {
                        exact.append(index)
                    }
                } else if ride.vehicle != .train, ride.status == "changed" { similar.append(index) }
                continue
            }
            if let time = ride.departure, let saved = fields.departureTime, time.text != saved, ride.status != "changed" { continue }
            similar.append(index)
        }
        if !reservations.isEmpty { return (reservations, true) }
        return exact.isEmpty ? (similar, false) : (exact, true)
    }

    static func rideFields(_ ride: RideParser.Ride) -> TravelRideFields {
        func clock(_ time: FlightAlertTime?) -> String? { time.map { String(format: "%02d:%02d", $0.hour, $0.minute) } }
        return TravelRideFields(
            vehicleKind: ride.vehicle.rawValue, serviceNumber: ride.serviceNumber, serviceName: ride.serviceName,
            originName: ride.origin, destinationName: ride.destination, carNumber: ride.car, seatNumber: ride.seat, reservationLocal: ride.reservation,
            fareAmount: ride.fare, fareCurrency: ride.fare == nil ? nil : "KRW", fareSource: ride.fare == nil ? nil : "alert",
            boardingTime: clock(ride.boarding), departureTime: clock(ride.departure), arrivalTime: clock(ride.arrival), status: ride.status
        )
    }

    /// 「KTX 101 서울→부산」「우등 서울경부→부산」「코리아킹호 인천항→백령도」
    static func rideTitle(_ ride: RideParser.Ride) -> String {
        let route = "\(ride.origin)→\(ride.destination)"
        switch ride.vehicle {
        case .train: return [ride.serviceNumber, route].compactMap { $0 }.joined(separator: " ")
        case .expressBus, .intercityBus: return [ride.serviceName, route].compactMap { $0 }.joined(separator: " ")
        case .ferry: return [ride.serviceNumber ?? ride.serviceName, route].compactMap { $0 }.joined(separator: " ")
        }
    }

    static func defaultMinutes(_ vehicle: RideParser.Vehicle) -> Int {
        switch vehicle {
        case .train: 150
        case .expressBus, .intercityBus: 180
        case .ferry: 120
        }
    }

    /// 출발(배는 출항) 시각만 일정의 시작으로 삼는다.
    static func rideStart(_ ride: RideParser.Ride, day: String) -> Date? {
        guard let time = ride.departure else { return nil }
        return koreaDate(day: day, time: time)
    }

    /// 도착. 출발보다 이르면 다음 날(자정 넘김).
    static func rideEnd(_ ride: RideParser.Ride, start: Date, day: String) -> Date? {
        guard let arrival = ride.arrival, var end = koreaDate(day: day, time: arrival) else { return nil }
        if end <= start { end = end.addingTimeInterval(86_400) }
        return end
    }

    /// 그날 분(0~1439) → 한국 시각. 화면 쪽은 엔진 타입을 쓰지 않으므로 분으로 받는다.
    static func koreaDate(day: String, minute: Int) -> Date? {
        koreaDate(day: day, time: FlightAlertTime(hour: minute / 60, minute: minute % 60))
    }

    static func koreaDate(day: String, time: FlightAlertTime) -> Date? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: koreaOffset) ?? .current
        let parts = day.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: time.hour, minute: time.minute))
    }
}
