import Combine
import SwiftUI
import TaptionPlanStore

#if DEBUG && targetEnvironment(simulator)
struct TripPackPreview: View {
    static let enabled = ProcessInfo.processInfo.arguments.contains("-tripPackPreview")
    @State private var model: AppModel?

    var body: some View {
        if let model {
            TravelModeView(model: model, language: .korean)
        } else {
            ProgressView().task {
                var data = TaptionDataSnapshot.empty
                let day = "2035-08-29"
                let offset = TimeZone.autoupdatingCurrent.secondsFromGMT()
                let start = TravelQuickEntrySheet.date(dayKey: day, minute: 600, offsetSeconds: offset)
                data.settings.travelTrips = [TravelTrip(id: "sample", title: "가상 여행", startDay: day, endDay: day)]
                data.settings.travelTripItems = [TravelTripItem(tripID: "sample", itemID: "fixed", kind: "meal",
                    title: "기존 식사", start: start, end: start.addingTimeInterval(3600),
                    startOffsetSeconds: offset, endOffsetSeconds: offset, planID: nil)]
                let app = AppModel(repository: InMemoryPlanRepository(snapshot: data), cloudSyncService: nil,
                                   registersHealthBackgroundHandler: false)
                app.snapshot = data
                app.isBootstrapped = true
                model = app
            }
        }
    }
}
/// 두 날의 일정과 여행 장부를 메모리에 준비하는 실제 여행 화면 시험.
struct TravelBoardPreview: View {
    @State private var model: AppModel?
    @State private var defaults = UserDefaults(suiteName: "travel.board.preview." + UUID().uuidString)
    private let showsLongTitle = ProcessInfo.processInfo.arguments.contains("-travelLongTitlePreview")
    private let showsCourse = TaptionPlanApp.isTravelCoursePreview

    var body: some View {
        if let model, let defaults {
            TravelModeView(model: model, language: .korean)
                .defaultAppStorage(defaults)
        } else {
            ProgressView().task {
                guard let defaults else { return }
                let tripID = "board-sample"
                let first = "2035-08-29", second = "2035-08-30"
                let offset = TimeZone.autoupdatingCurrent.secondsFromGMT()
                func item(_ id: String, _ title: String, _ day: String, _ minute: Int, kind: String = "meal") -> TravelTripItem {
                    let start = TravelQuickEntrySheet.date(dayKey: day, minute: minute, offsetSeconds: offset)
                    return TravelTripItem(tripID: tripID, itemID: id, kind: kind, title: title,
                                          start: start, end: start.addingTimeInterval(3600),
                                          startOffsetSeconds: offset, endOffsetSeconds: offset, planID: nil)
                }
                var data = TaptionDataSnapshot.empty
                data.settings.travelTrips = [TravelTrip(id: tripID,
                    title: showsLongTitle ? "가상의 아주 긴 여름 여행 이야기" : "산책 여행",
                    startDay: first, endDay: second)]
                data.settings.travelTripItems = [
                    item("first", "첫날 식사", first, 600),
                    item("transfer", "시험 이동", first, 660, kind: "transfer"),
                    item("second", "둘째 날 식사", second, 660)
                ]
                if showsCourse {
                    let afternoon = item("afternoon", "오후 산책", first, 840, kind: "sight")
                    var detailOne = item("detail-one", "사진 찍기", first, 850, kind: "activity")
                    var detailTwo = item("detail-two", "간식 먹기", first, 875, kind: "meal")
                    detailOne.parentItemID = afternoon.itemID
                    detailTwo.parentItemID = afternoon.itemID
                    data.settings.travelTripItems?.append(contentsOf: [afternoon, detailOne, detailTwo])
                }
                let app = AppModel(repository: InMemoryPlanRepository(snapshot: data), cloudSyncService: nil,
                                   registersHealthBackgroundHandler: false)
                app.snapshot = data
                app.isBootstrapped = true
                if !showsLongTitle {
                    defaults.set(tripID, forKey: "travelLastOpenedTripID")
                    if !showsCourse { defaults.set(tripID, forKey: "travelPlanTableTrips") }
                }
                model = app
            }
        }
    }
}
#endif
