import ActivityKit
import AppIntents
import OSLog
import SwiftUI
import TaptionPlanCore
import WidgetKit

struct TaptionWidgetActionIntent: AppIntent {
    static let title: LocalizedStringResource = "BOKKI 계획 처리"
    static let description = IntentDescription("위젯에서 계획을 완료하거나 이동합니다.")
    static let openAppWhenRun = false

    @Parameter(title: "계획 ID")
    var planID: String

    @Parameter(title: "동작")
    var actionRawValue: String

    init() {
        planID = ""
        actionRawValue = TaptionWidgetCommandKind.complete.rawValue
    }

    init(planID: String, action: TaptionWidgetCommandKind) {
        self.planID = planID
        actionRawValue = action.rawValue
    }

    func perform() async throws -> some IntentResult {
        guard let id = UUID(uuidString: planID),
              let action = TaptionWidgetCommandKind(rawValue: actionRawValue) else {
            return .result()
        }

        try await TaptionWidgetCommandRunner.run(
            TaptionWidgetCommand(planID: id, kind: action)
        )
        return .result()
    }
}

struct TaptionWidgetLocationTrackingIntent: AppIntent {
    static let title: LocalizedStringResource = "이동 위치 트래킹"
    static let description = IntentDescription("아이폰의 이동 위치 기록을 켜거나 끕니다.")
    static let openAppWhenRun = true

    @Parameter(title: "켜기")
    var enabled: Bool

    init() {
        enabled = false
    }

    init(enabled: Bool) {
        self.enabled = enabled
    }

    /// 위젯 프로세스는 요청 표시만 남기고 앱이 열리면서 반영한다(`applyPendingLocationTrackingRequest`).
    /// 전체 스냅샷을 위젯 메모리로 읽고 쓰지 않는다(REV1124 A7). 위젯 단추는 받아 둔 payload의 표시만 바꿔 바로 따라온다.
    func perform() async throws -> some IntentResult {
        TaptionLocationTrackingRequestStore.write(enabled)
        let url = TaptionWidgetSharedStore.fileURL(TaptionWidgetSharedStore.payloadFileName)
        if var payload = TaptionWidgetSharedStore.decodePayload(try? Data(contentsOf: url)).value,
           payload.locationTrackingEnabled != enabled {
            payload.locationTrackingEnabled = enabled
            try? TaptionWidgetSharedStore.writePayload(payload)
        }
        WidgetCenter.shared.reloadTimelines(ofKind: TaptionWidgetKind.schedule)
        return .result()
    }
}

struct TaptionWidgetLocationGuidanceIntent: AppIntent {
    static let title: LocalizedStringResource = "GPS 트래킹 권한 안내"
    static let description = IntentDescription("아이폰에서 위치 권한 안내를 다시 엽니다.")
    static let openAppWhenRun = true

    func perform() async throws -> some IntentResult {
        TaptionLocationTrackingRequestStore.requestGuidance()
        return .result()
    }
}
