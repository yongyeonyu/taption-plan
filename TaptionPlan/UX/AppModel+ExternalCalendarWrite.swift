import Foundation
import Observation
import TaptionPlanCore

/// 외부 캘린더에 일정을 넣은 횟수. 오늘 일정 목록이 이 값을 키로 지켜보다 바뀌면 바로 다시 읽는다(CAL1123A01).
@MainActor
@Observable
final class ExternalCalendarWrites {
    static let shared = ExternalCalendarWrites()
    private(set) var version = 0
    func bump() { version &+= 1 }
}

/// 외부 캘린더에 넣은 결과. 문구는 미니 채팅과 「AI가 한 일」 알림에 그대로 보인다. 앱 일정은 어느 경우든 이미 만들어져 있다.
enum ExternalCalendarWriteOutcome: Equatable, Sendable {
    case google
    case apple
    case googleNotConnected
    case googleNeedsReconnect
    case googleFailed
    case appleNotAllowed
    case appleNoWritableCalendar
    case appleFailed
    /// 「캘린더에 넣어 줘」인데 구글도 연결 안 됐고 기기 캘린더 권한도 없다.
    case noCalendar

    var isSuccess: Bool { self == .google || self == .apple }

    var notice: String {
        switch self {
        case .google:
            AppLanguagePreference.text(korean: "구글 캘린더에 넣었어요.", english: "Added to Google Calendar.")
        case .apple:
            AppLanguagePreference.text(korean: "애플 캘린더에 넣었어요.", english: "Added to Apple Calendar.")
        case .googleNotConnected:
            AppLanguagePreference.text(
                korean: "구글 캘린더가 연결되어 있지 않아 앱 일정에만 넣었어요. 오늘 일정에서 구글 캘린더를 연결해 주세요.",
                english: "Google Calendar isn't connected, so it was added to the app's schedule only. Connect Google Calendar from Today's schedule.")
        case .googleNeedsReconnect:
            AppLanguagePreference.text(
                korean: "구글 캘린더에 쓸 권한이 없어 앱 일정에만 넣었어요. 구글 캘린더 연결을 해제한 뒤 다시 연결해 쓰기를 허락해 주세요.",
                english: "No permission to write to Google Calendar, so it was added to the app only. Disconnect and reconnect Google Calendar to allow writing.")
        case .googleFailed:
            AppLanguagePreference.text(
                korean: "구글 캘린더에 넣지 못해 앱 일정에만 넣었어요. 잠시 뒤 다시 해 주세요.",
                english: "Couldn't add to Google Calendar, so it was added to the app only. Try again shortly.")
        case .appleNotAllowed:
            AppLanguagePreference.text(
                korean: "캘린더 권한이 없어 앱 일정에만 넣었어요. 설정 › 개인정보 보호 › 캘린더에서 허용해 주세요.",
                english: "No Calendar access, so it was added to the app only. Allow it in Settings › Privacy › Calendars.")
        case .appleNoWritableCalendar:
            AppLanguagePreference.text(
                korean: "쓸 수 있는 기기 캘린더가 없어 앱 일정에만 넣었어요.",
                english: "No writable calendar on this device, so it was added to the app only.")
        case .appleFailed:
            AppLanguagePreference.text(
                korean: "애플 캘린더에 넣지 못해 앱 일정에만 넣었어요.",
                english: "Couldn't add to Apple Calendar, so it was added to the app only.")
        case .noCalendar:
            AppLanguagePreference.text(
                korean: "연결된 캘린더가 없어 앱 일정에만 넣었어요. 구글 캘린더를 연결하거나 캘린더 권한을 허용해 주세요.",
                english: "No calendar is connected, so it was added to the app only. Connect Google Calendar or allow Calendar access.")
        }
    }

    /// 「캘린더」만 말했을 때 갈 곳: 구글이 연결돼 있으면 구글, 아니면 기기 캘린더.
    static func resolve(_ target: AssistantCalendarTarget, googleConnected: Bool) -> AssistantCalendarTarget {
        target == .calendar ? (googleConnected ? .googleCalendar : .appleCalendar) : target
    }
}

extension AppModel {
    /// 이미 만든 앱 일정을 외부 캘린더에도 넣고, 일정에 그 외부 일정을 묶는다(같은 일정이 두 번 보이지 않게).
    /// `plan`이거나 일정을 못 찾으면 nil. 넣은 뒤에는 오늘 일정 목록을 바로 다시 읽게 한다.
    func exportPlanToExternalCalendar(
        _ planID: UUID, target: AssistantCalendarTarget, notes: String?
    ) async -> ExternalCalendarWriteOutcome? {
        guard target != .plan, let plan = snapshot.plans.first(where: { $0.id == planID }), plan.externalEventID == nil else { return nil }
        let google = GoogleCalendarAccount.shared
        switch ExternalCalendarWriteOutcome.resolve(target, googleConnected: google.isConnected) {
        case .googleCalendar:
            guard google.isConnected else { return .googleNotConnected }
            do {
                let record = try await google.createEvent(title: plan.title, start: plan.span.start, end: plan.span.end, notes: notes)
                await linkExternalEvent(planID, calendarID: CalendarRecord.googleAccountCalendarID, eventID: record.id)
                return .google
            } catch GoogleCalendarError.writeScopeMissing {
                return .googleNeedsReconnect
            } catch GoogleCalendarError.authExpired {
                return .googleNeedsReconnect
            } catch {
                return .googleFailed
            }
        case .appleCalendar:
            if calendarService.permissionState() == .notDetermined { _ = await requestCalendar() }
            guard calendarService.canWriteEvents() else { return target == .calendar ? .noCalendar : .appleNotAllowed }
            do {
                let saved = try calendarService.createEvent(
                    title: plan.title, start: plan.span.start, end: plan.span.end, notes: notes,
                    calendarID: snapshot.settings.selectedCalendarIDs.first
                )
                await linkExternalEvent(planID, calendarID: saved.calendarID, eventID: saved.eventID)
                return .apple
            } catch AppleCalendarWriteError.notAllowed {
                return .appleNotAllowed
            } catch AppleCalendarWriteError.noWritableCalendar {
                return .appleNoWritableCalendar
            } catch {
                return .appleFailed
            }
        case .plan, .calendar:
            return nil
        }
    }

    private func linkExternalEvent(_ planID: UUID, calendarID: String, eventID: String) async {
        if let index = snapshot.plans.firstIndex(where: { $0.id == planID }) {
            snapshot.plans[index].externalCalendarID = calendarID
            snapshot.plans[index].externalEventID = eventID
            snapshot.plans[index].updatedAt = .now
        }
        await refreshCalendarEvents()
        await persist()
        ExternalCalendarWrites.shared.bump()
    }
}
