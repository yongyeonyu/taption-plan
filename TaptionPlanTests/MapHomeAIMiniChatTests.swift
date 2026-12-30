import XCTest
import AVFoundation
import Speech
import TaptionAssistantKit
import TaptionPlanCore
@testable import TaptionPlan

/// AIG1122A01 Step 3: 미니 채팅이 `/ai/command`로 보낼 문맥. 장소는 이름만, 오늘 0시부터(RQY1123A01), 시각은 현지 HH:mm. 값은 모두 가짜다.
@MainActor
final class MapHomeAIMiniChatTests: XCTestCase {
    func testAutoListenRequiresPriorAuthorization() {
        for microphone in [AVAudioApplication.recordPermission.undetermined, .denied, .granted] {
            for speech in [SFSpeechRecognizerAuthorizationStatus.notDetermined, .denied, .restricted, .authorized] {
                XCTAssertEqual(
                    MapHomeDictation.canAutoListen(microphone: microphone, speech: speech),
                    microphone == .granted && speech == .authorized
                )
            }
        }
    }

    private let seoul = TimeZone(identifier: "Asia/Seoul")!
    private let base = AssistantConverse.Context(today: "2026-11-22", timeZone: "+09:00", language: "ko")

    private func day() -> AssistantActivityDay {
        var day = AssistantActivityDay(
            date: "2026-11-22", timeZone: "Asia/Seoul",
            summary: .init(categories: [], recordedMinutes: 0, steps: nil, plansScheduled: 1, plansCompleted: 0),
            records: [.init(id: "r1", start: "2026-11-22T12:30+09:00", end: "2026-11-22T13:10+09:00", title: "점심", category: .init(id: "meal", title: "식사"), source: "auto")],
            memos: [.init(id: "m1", time: "12:40", text: "우산 챙기기")],
            plans: [.init(id: "p1", title: "가짜 저녁 약속", start: "2026-11-22T18:00+09:00", end: "2026-11-22T19:00+09:00")]
        )
        day.visits = [
            .init(place: "아침 가짜 카페", start: "2026-11-22T07:00+09:00", end: "2026-11-22T08:00+09:00", minutes: 60),
            .init(place: "가짜 주차장", start: "2026-11-22T13:20+09:00", end: "2026-11-22T14:00+09:00", minutes: 40),
        ]
        day.moves = [
            .init(from: "가짜 식당", to: "가짜 주차장", mode: "car", start: "2026-11-22T13:10+09:00", end: "2026-11-22T13:20+09:00", minutes: 10),
            .init(from: "가짜 주차장", to: "가짜 편의점", mode: "walk", start: "2026-11-22T14:00+09:00", end: "2026-11-22T14:03+09:00", minutes: 3),
        ]
        day.summary.steps = 4_321
        day.summary.categories = [.init(id: "meal", title: "식사", minutes: 40), .init(id: "rest", title: "휴식", minutes: 0)]
        day.sleep = [.init(recordId: "s1", start: "2026-11-21T23:30+09:00", end: "2026-11-22T06:30+09:00", minutes: 420, source: "auto")]
        day.expenses = [
            .init(id: "e1", time: "12:40", title: "가짜 점심", category: "food", kind: "expense", amount: 9_000, currency: "KRW", amountKRW: 9_000),
            .init(id: "e2", time: "13:00", title: "가짜 커피", category: "cafe", kind: "expense", amount: 3, currency: "USD", amountKRW: 4_200),
            .init(id: "e3", time: "13:30", title: "가짜 환급", category: "other", kind: "income", amount: 1_000, currency: "KRW", amountKRW: nil),
        ]
        return day
    }

    private var now: Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = seoul
        return calendar.date(from: DateComponents(year: 2026, month: 11, day: 22, hour: 14, minute: 5))!
    }

    /// 브리지 20261123-1805: 오늘 0시부터 전체(최대 30개), 5분 미만 이동은 뺀다. 1810: 오늘 요약도 싣는다.
    func testContextCarriesTheWholeDayWithPlaceNamesOnly() throws {
        let context = MapHomeAICommandContext.make(day: day(), base: base, timeZone: seoul, now: now)
        XCTAssertEqual(context.placeName, "가짜 주차장")
        XCTAssertEqual(context.tz, "Asia/Seoul")
        XCTAssertEqual(context.recent.map(\.kind), ["visit", "activity", "move", "visit"])
        XCTAssertEqual(context.recent.first?.placeName, "아침 가짜 카페", "오전 기록도 빠지지 않아야 한다")
        XCTAssertFalse(context.recent.contains { $0.placeName == "가짜 편의점" }, "5분 미만 이동은 뺀다")
        let summary = try XCTUnwrap(context.todaySummary)
        XCTAssertEqual(summary.steps, 4_321)
        XCTAssertEqual(summary.sleepMinutes, 420)
        XCTAssertEqual(summary.expenseKRW, 13_200)
        XCTAssertEqual(summary.incomeKRW, 1_000)
        XCTAssertEqual(summary.categories.map(\.id), ["meal"], "0분 대분류는 뺀다")
        XCTAssertEqual(context.recent.last?.start, "13:20")
        XCTAssertEqual(context.recent.last?.end, "14:00")
        XCTAssertEqual(context.schedule.first?.title, "가짜 저녁 약속")
        XCTAssertEqual(context.memos.first?.text, "우산 챙기기")

        let body = try XCTUnwrap(AssistantCommandGateway.body(reqID: AssistantCommandGateway.newRequestID(), text: "아까 거기 주차비 2천 원", turns: [], context: context))
        let text = try XCTUnwrap(String(data: body, encoding: .utf8))
        for word in ["latitude", "longitude", "\"lat\"", "\"lng\"", "coordinate"] { XCTAssertFalse(text.contains(word), word) }
    }

    /// 30개를 넘으면 짧은 것부터 빼고 오전 기록은 남긴다(브리지 20261123-1805 오답 재발 방지).
    func testOverflowDropsShortBlocksNotTheMorning() {
        var many = day()
        many.visits = [.init(place: "아침 가짜 카페", start: "2026-11-22T07:00+09:00", end: "2026-11-22T08:00+09:00", minutes: 60)]
            + (0..<40).map { i in
                let minute = String(format: "%02d", i)
                return .init(place: "가짜 짧은 곳 \(i)", start: "2026-11-22T13:\(minute)+09:00", end: "2026-11-22T13:\(minute)+09:00", minutes: 0)
            }
        let context = MapHomeAICommandContext.make(day: many, base: base, timeZone: seoul, now: now)
        XCTAssertEqual(context.recent.count, 30)
        XCTAssertEqual(context.recent.first?.placeName, "아침 가짜 카페")
        XCTAssertTrue(context.recent.contains { $0.kind == "move" && $0.start == "13:10" }, "오전·주요 이동이 남는다")
    }

    /// 길게 누른 자리(창 좌표)는 말풍선을 핀 위에 놓는 데 쓰인다. 두 손가락 이상이면 남기지 않는다.
    func testLongPressRemembersTheWindowPoint() {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 400, height: 800))
        let view = UIView(frame: CGRect(x: 0, y: 100, width: 400, height: 700))
        window.addSubview(view)
        MapHomeMapGestures.lastLongPressWindowPoint = nil
        let converted = view.convert(CGPoint(x: 50, y: 60), to: nil)
        XCTAssertEqual(converted, CGPoint(x: 50, y: 160), "지도 안 좌표는 창 기준으로 100pt 아래다")
    }

    func testPlaceNameIsLeftOutWhenTheLastStayEndedLongAgo() {
        let later = now.addingTimeInterval(40 * 60)
        XCTAssertNil(MapHomeAICommandContext.make(day: day(), base: base, timeZone: seoul, now: later).placeName)
        XCTAssertEqual(MapHomeAICommandContext.make(day: nil, base: base, timeZone: seoul, now: now).recent, [])
    }

    /// 앱이 가진 오늘 날씨를 AI용 요약으로: 지금 값·오늘 최저/최고·지금부터 강수확률 최댓값·앞으로 시간별 6칸. 어제 값과 좌표는 빠진다.
    func testWeatherSummaryUsesTodaysAppWeatherWithoutCoordinates() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = seoul
        func at(_ hour: Int, day: Int = 22) -> Date { calendar.date(from: DateComponents(year: 2026, month: 11, day: day, hour: hour))! }
        var contexts = [WeatherContext(observedAt: at(10, day: 21), condition: "clear", symbolName: "sun.max", temperatureCelsius: 30, precipitationChance: 0)]
        for (offset, hour) in (8...23).enumerated() {
            contexts.append(WeatherContext(observedAt: at(hour), condition: hour < 15 ? "rain" : "cloudy", symbolName: "cloud", temperatureCelsius: Double(2 + offset),
                                           precipitationChance: hour == 18 ? 0.95 : 0.4, point: GeoPoint(latitude: 37.1, longitude: 127.1, altitude: 0, horizontalAccuracy: 5, verticalAccuracy: 5)))
        }
        let weather = try XCTUnwrap(MapHomeAICommandContext.weather(contexts, timeZone: seoul, now: now))
        XCTAssertEqual(weather.tempC, 8, "14:05의 지금 값은 14시 값")
        XCTAssertEqual(weather.condition, "rain")
        XCTAssertEqual(weather.observedAt, "14:00")
        XCTAssertEqual(weather.minC, 2)
        XCTAssertEqual(weather.maxC, 17, "어제 30도는 빠진다")
        XCTAssertEqual(weather.precipChance, 0.95)
        XCTAssertEqual(weather.hourlySummary.map(\.time), ["15:00", "16:00", "17:00", "18:00", "19:00", "20:00"])
        var context = MapHomeAICommandContext.make(day: nil, base: base, timeZone: seoul, now: now)
        context.weather = weather
        let body = String(decoding: try XCTUnwrap(AssistantCommandGateway.body(reqID: AssistantCommandGateway.newRequestID(), text: "우산?", turns: [], context: context)), as: UTF8.self)
        XCTAssertFalse(body.contains("37.1"))
        XCTAssertTrue(body.contains("\"weather\""))
        XCTAssertNil(MapHomeAICommandContext.weather([], timeZone: seoul, now: now))
    }

    /// 연결 AI 작업 큐 문맥: 글자 사전, 칸마다 짧게, 좌표 없음, 서버 상한(2,000자) 안.
    func testTaskContextIsShortTextWithoutCoordinates() throws {
        var context = MapHomeAICommandContext.make(day: day(), base: base, timeZone: seoul, now: now)
        context.weather = AssistantCommandGateway.Weather(tempC: 3.2, condition: "rain", minC: 2, maxC: 13, precipChance: 0.93,
                                                          hourlySummary: [.init(time: "15:00", tempC: 12, condition: "rain", precipChance: 0.9)])
        context.schedule = (0..<30).map { .init(start: "2026-11-22T\(10 + $0 % 10):00+09:00", end: nil, title: String(repeating: "긴 일정 제목", count: 5)) }
        let out = MapHomeAICommandContext.taskContext(context)
        XCTAssertEqual(out["today"], "2026-11-22")
        XCTAssertEqual(out["placeName"], "가짜 주차장")
        XCTAssertEqual(out["weather"], "now 3°C rain; today 2°C~13°C; rain 93%; hourly 15:00 12°C rain 90%")
        XCTAssertLessThanOrEqual(out["schedule"]?.count ?? 0, 400)
        let json = try JSONSerialization.data(withJSONObject: out)
        XCTAssertLessThanOrEqual(json.count, 2_000 * 3)
        XCTAssertLessThanOrEqual(String(decoding: json, as: UTF8.self).count, 2_000)
        XCTAssertFalse(String(decoding: json, as: UTF8.self).contains("lat"))
    }

    /// 고를 수 있는 연결: 수정 가능하고 만료되지 않은 것만, 이름이 없으면 「AI + id 앞 4자」.
    func testConnectionsAreWritableAndUnexpired() {
        let keys = [
            AssistantScopedKey(id: "aaaa1111", scope: .write, expiresAt: nil),
            AssistantScopedKey(id: "bbbb2222", scope: .read, expiresAt: nil),
            AssistantScopedKey(id: "cccc3333", scope: .write, expiresAt: now.addingTimeInterval(-60)),
            AssistantScopedKey(id: "dddd4444", scope: .write, expiresAt: now.addingTimeInterval(3_600)),
        ]
        let list = MapHomeAIMiniChat.connections(from: keys, now: now) { $0.id == "aaaa1111" ? "피클" : nil }
        XCTAssertEqual(list.map(\.id), ["aaaa1111", "dddd4444"])
        XCTAssertEqual(list.map(\.name), ["피클", "AI dddd"])

        let withBYOA = MapHomeAIMiniChat.connections(from: keys, hasBYOA: true, now: now) { _ in nil }
        XCTAssertEqual(withBYOA.first?.id, MapHomeAIMiniChat.byoaConnectionID)
        XCTAssertEqual(withBYOA.first?.name, "BOKKI BYOA")
        XCTAssertEqual(withBYOA.count, 3)
    }

    func testApprovedHandoffContextDropsPersonalDataWithoutConsent() {
        let base = AssistantConverse.Context(today: "2026-12-23", timeZone: "+09:00", language: "ko")
        let denied = MapHomeAIMiniChat.approvedHandoffContext(
            includeContext: false, day: day(), base: base, weather: [], timeZone: seoul, now: now
        )
        XCTAssertTrue(denied.isEmpty, "개인 문맥 포함 승인 없이는 아무 문맥도 나가지 않아야 한다")
        let allowed = MapHomeAIMiniChat.approvedHandoffContext(
            includeContext: true, day: day(), base: base, weather: [], timeZone: seoul, now: now
        )
        XCTAssertFalse(allowed.isEmpty)
        XCTAssertNil(allowed["latitude"])
        XCTAssertNil(allowed["longitude"])
    }

    func testPlacePlanStartsAtTheNextFullHour() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = seoul
        let next = MapHomeAIMiniChat.nextHour(after: now, calendar: calendar)
        XCTAssertEqual(calendar.dateComponents([.hour, .minute], from: next), DateComponents(hour: 15, minute: 0))
    }

    func testDictationHintsAreShortAndUnique() {
        let hints = MapHomeAICommandContext.hints(day: day(), categories: ["식사", "식사", "x"])
        XCTAssertEqual(hints.filter { $0 == "식사" }.count, 1)
        XCTAssertFalse(hints.contains("x"))
        XCTAssertTrue(hints.contains("가짜 주차장"))
        XCTAssertEqual(MapHomeDictation.hints(Array(repeating: "가짜", count: 3) + (0..<200).map { "장소\($0)" }).count, 100)
    }

    /// AIG1126A01 [20]: 앱 고유어가 먼저, 자주 가는 곳·가게는 많이 나온 순서로, 번호 꼴 이름은 뺀다.
    func testDictationHintsAddFrequentPlacesAndMerchants() {
        let hints = MapHomeAICommandContext.hints(day: nil, categories: ["식사"], places: ["가짜회사", "가짜집", "가짜회사"],
                                                  merchants: ["가짜커피", "가짜편의점", "가짜커피", "가짜 1234-5678"])
        XCTAssertEqual(hints.first, "가계부")
        XCTAssertTrue(hints.contains("화랑이"))
        XCTAssertLessThan(hints.firstIndex(of: "가짜회사")!, hints.firstIndex(of: "가짜집")!)
        XCTAssertLessThan(hints.firstIndex(of: "가짜커피")!, hints.firstIndex(of: "가짜편의점")!)
        XCTAssertFalse(hints.contains("가짜 1234-5678"))
        XCTAssertEqual(MapHomeAICommandContext.frequent((0..<80).map { "가게\($0)" }, limit: 50).count, 50)
    }

    // MARK: MCH1123A01·A02 대화 저장과 맡긴 일

    private func defaults() -> (UserDefaults, String) {
        let name = "MiniChatStore-\(UUID().uuidString)"
        return (UserDefaults(suiteName: name)!, name)
    }

    func testStoreKeepsLinesAcrossLoadsAndCapsAtLimit() {
        let (store, name) = defaults()
        defer { store.removePersistentDomain(forName: name) }
        XCTAssertTrue(MapHomeAIMiniChatStore.lines(store).isEmpty)
        let lines = (0..<(MapHomeAIMiniChatStore.lineLimit + 5)).map {
            MapHomeAIMiniChat.Line(role: $0.isMultiple(of: 2) ? .user : .assistant, text: "가짜 말 \($0)")
        }
        MapHomeAIMiniChatStore.saveLines(lines, store)
        let loaded = MapHomeAIMiniChatStore.lines(store)
        XCTAssertEqual(loaded.count, MapHomeAIMiniChatStore.lineLimit)
        XCTAssertEqual(loaded, Array(lines.suffix(MapHomeAIMiniChatStore.lineLimit)), "최근 말이 남고 id·역할·글이 그대로")
        MapHomeAIMiniChatStore.saveLines([], store)
        XCTAssertNil(store.data(forKey: MapHomeAIMiniChatStore.linesKey), "대화 삭제는 저장소도 비운다")
    }

    func testStoreKeepsHandOffs() {
        let (store, name) = defaults()
        defer { store.removePersistentDomain(forName: name) }
        MapHomeAIMiniChatStore.saveHandOffs(["t1": "피클"], store)
        XCTAssertEqual(MapHomeAIMiniChatStore.handOffs(store), ["t1": "피클"])
        MapHomeAIMiniChatStore.saveHandOffs([:], store)
        XCTAssertNil(store.object(forKey: MapHomeAIMiniChatStore.handOffsKey))
    }

    func testResolveShowsFinishedAnswersAndKeepsWaitingOnes() {
        let handOffs = ["done": "피클", "fail": "피클", "ask": "피클", "wait": "피클", "work": "피클", "gone": "피클"]
        let tasks: [AITaskQueue.Task] = [
            .init(id: "done", kind: .miniChat, status: .done, result: "내일 3시 치과를 넣었어요."),
            .init(id: "fail", kind: .miniChat, status: .failed, reason: "권한 없음"),
            .init(id: "ask", kind: .miniChat, status: .asked),
            .init(id: "wait", kind: .miniChat, status: .waiting),
            .init(id: "work", kind: .miniChat, status: .processing),
            .init(id: "other", kind: .miniChat, status: .done, result: "남의 일"),
        ]
        let resolved = MapHomeAIMiniChatStore.resolve(tasks, handOffs: handOffs, language: .korean)
        XCTAssertEqual(resolved.messages, [
            "피클: 내일 3시 치과를 넣었어요.",
            "피클가 처리하지 못했어요. (권한 없음)",
            "피클가 물어볼 게 있어요. AI 탭에서 답해 주세요.",
        ])
        XCTAssertEqual(Set(resolved.remaining.keys), ["wait", "work", "gone"], "기다리는 일과 목록에 아직 없는 일은 남긴다")
    }


    func testReturnAtTheEndSendsButPastedOrMiddleNewlinesStay() {
        // AIC1123A01: 여러 줄 입력칸에서 엔터는 보내기.
        XCTAssertEqual(MapHomeAIMiniChat.returnPressed(old: "어제 지출", new: "어제 지출\n"), "어제 지출")
        XCTAssertNil(MapHomeAIMiniChat.returnPressed(old: "어제", new: "어제 지출\n"), "붙여 넣기는 보내지 않는다")
        XCTAssertNil(MapHomeAIMiniChat.returnPressed(old: "어제지출", new: "어제\n지출"), "중간 줄바꿈")
        XCTAssertNil(MapHomeAIMiniChat.returnPressed(old: "어제 지출", new: "어제 지출!"))
        XCTAssertEqual(MapHomeAIMiniChat.returnPressed(old: "", new: "\n"), "", "빈 글은 send가 걸러 낸다")
    }

    /// AIG1126A01 [16]: 미니 채팅의 여행 가안 미리보기는 날짜별로 앞 몇 개만 보이고 나머지는 센다. 여행 JSON이 아니면 그리지 않는다.
    func testTripDraftPreviewOutlinesDaysAndCountsTheRest() throws {
        let json = #"""
        {"format":"bokki-trip","version":1,"tripId":"t","title":"가짜 여행","is_draft":true,"items":[
         {"id":"a","type":"sight","title":"가짜 사원","start":"2026-12-01T09:00+07:00","end":"2026-12-01T10:00+07:00"},
         {"id":"b","type":"meal","title":"가짜 식당","start":"2026-12-01T12:00+07:00","end":"2026-12-01T13:00+07:00"},
         {"id":"c","type":"cafe","title":"가짜 카페","start":"2026-12-02T10:00+07:00","end":"2026-12-02T11:00+07:00"}]}
        """#
        let outline = try XCTUnwrap(MapHomeAITripDraftPreview.outline(json, limit: 2))
        XCTAssertEqual(outline.title, "가짜 여행")
        XCTAssertTrue(outline.isDraft)
        XCTAssertEqual(outline.days.flatMap(\.items).map(\.id), ["a", "b"])
        XCTAssertEqual(outline.hidden, 1)
        XCTAssertEqual(MapHomeAITripDraftPreview.outline(json)?.hidden, 0)
        XCTAssertNil(MapHomeAITripDraftPreview.outline("그냥 말"))
    }

    func testRecordCardDetailJoinsWhenPlaceAndAmount() {
        let item = AssistantRecordResult.Item(date: "2026-11-20", time: "08:10", title: "가짜 주차", place: "가짜 주차장", amountKRW: 3_000)
        XCTAssertEqual(MapHomeAIRecordCards.detail(item, language: .korean), "2026-11-20 08:10 · 가짜 주차장 · 3,000원")
        XCTAssertEqual(MapHomeAIRecordCards.detail(.init(date: "2026-11-20", title: "x"), language: .korean), "2026-11-20")
    }
}

extension MapHomeAIMiniChatTests {
    func testTravelPlanHandOffShowsOnlyMatchingSyntheticReplyOnce() {
        XCTAssertEqual(AssistantRequestRoute.reason(for: "주말 1박 2일 여행 코스 짜줘"), .travel)
        let pending = MapHomeAIMiniChatStore.resolve([
            .init(id: "trip", kind: .miniChat, status: .processing),
            .init(id: "other", kind: .miniChat, status: .done, result: "다른 계획")
        ], handOffs: ["trip": "시험 AI"], language: .korean)
        XCTAssertTrue(pending.messages.isEmpty)
        let itinerary = "첫날은 전시관과 공원, 둘째 날은 산책로와 시장을 추천해요."
        let reply = AITaskQueue.Task(id: "trip", kind: .miniChat, status: .done, result: itinerary)
        let resolved = MapHomeAIMiniChatStore.resolve([reply], handOffs: pending.remaining, language: .korean)
        XCTAssertEqual(resolved.messages, ["시험 AI: " + itinerary])
        XCTAssertTrue(resolved.remaining.isEmpty)
        XCTAssertTrue(MapHomeAIMiniChatStore.resolve([reply], handOffs: resolved.remaining, language: .korean).messages.isEmpty)
    }
}

extension MapHomeAIMiniChatTests {
    func testActivityAnswersStopServerContextEvenAfterReopening() throws {
        typealias Line = MapHomeAIMiniChat.Line
        var lines = [Line(role: .user, text: "오늘 몇 시간 잤어"),
                     Line(role: .assistant, text: "오늘 수면 기록", endsLocalLookup: true)]
        let restored = try JSONDecoder().decode([Line].self, from: JSONEncoder().encode(lines))
        XCTAssertTrue(Line.serverTurns(restored).isEmpty)
        lines.append(Line(role: .user, text: "다른 질문"))
        XCTAssertEqual(Line.serverTurns(lines).map(\.text), ["다른 질문"])
    }
}
