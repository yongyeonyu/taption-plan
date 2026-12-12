import Foundation
import UserNotifications
import TaptionPlanCore

actor PlanNotificationScheduler {
    static let identifierPrefix = "plan-start-"

    private let center = UNUserNotificationCenter.current()

    func authorizationState() async -> PermissionState {
        let settings = await center.notificationSettings()
        switch settings.authorizationStatus {
        case .notDetermined:
            return .notDetermined
        case .denied:
            return .denied
        case .authorized, .provisional, .ephemeral:
            return .authorized
        @unknown default:
            return .unavailable
        }
    }

    func requestPermission() async throws -> PermissionState {
        _ = try await center.requestAuthorization(
            options: [.alert, .badge, .sound]
        )
        return await authorizationState()
    }

    func scheduleStartReminder(for plan: PlanRecord) async throws {
        guard plan.span.start > .now, plan.status == .planned else { return }
        let content = UNMutableNotificationContent()
        content.title = plan.title
        content.body = AppLanguagePreference.text(
            korean: "계획 시작 시간입니다.",
            english: "It's time for your plan to start."
        )
        content.sound = .default
        content.userInfo = ["planID": plan.id.uuidString]
        let components = Self.triggerComponents(for: plan.span.start)
        let trigger = UNCalendarNotificationTrigger(
            dateMatching: components,
            repeats: false
        )
        try await center.add(
            UNNotificationRequest(
                identifier: Self.identifier(for: plan.id),
                content: content,
                trigger: trigger
            )
        )
    }

    func synchronize(
        plans: [PlanRecord],
        now: Date = .now
    ) async throws {
        guard await authorizationState().isGranted else { return }

        let desired = PlanNotificationPolicy.reminderPlans(
            from: plans,
            now: now
        )
        let desiredIDs = Set(desired.map { Self.identifier(for: $0.id) })
        let current = await center.pendingNotificationRequests()
        let managed = current.filter {
            $0.identifier.hasPrefix(Self.identifierPrefix)
        }
        let obsolete = managed
            .map(\.identifier)
            .filter { !desiredIDs.contains($0) }
        if !obsolete.isEmpty {
            center.removePendingNotificationRequests(
                withIdentifiers: obsolete
            )
        }

        let existingByID = Dictionary(
            uniqueKeysWithValues: managed.map { ($0.identifier, $0) }
        )
        for plan in desired {
            let identifier = Self.identifier(for: plan.id)
            let existingTrigger = existingByID[identifier]?.trigger as? UNCalendarNotificationTrigger
            let existingDate = existingTrigger?.nextTriggerDate()
            // 예전에 시간대 없이 잡은 알림은 한 번 다시 잡는다(DBG1212A02).
            if let existingDate, existingTrigger?.dateComponents.timeZone != nil,
               abs(existingDate.timeIntervalSince(plan.span.start)) < 1 {
                continue
            }
            if existingByID[identifier] != nil {
                center.removePendingNotificationRequests(
                    withIdentifiers: [identifier]
                )
            }
            try await scheduleStartReminder(for: plan)
        }
    }

    func cancel(for planID: UUID) {
        center.removePendingNotificationRequests(
            withIdentifiers: [Self.identifier(for: planID)]
        )
    }

    func cancelAllPlanReminders() async {
        let requests = await center.pendingNotificationRequests()
        let identifiers = requests
            .map(\.identifier)
            .filter { $0.hasPrefix(Self.identifierPrefix) }
        center.removePendingNotificationRequests(withIdentifiers: identifiers)
    }

    /// 알림 시각. 시간대를 박아 같은 순간에 울리게 한다. 시간대가 없으면 「그 나라 벽시계 시각」으로 떠서,
    /// 서울 14:00 계획이 파리에서는 파리 14:00에 울렸다(대표 선택 「같은 순간」, DBG1212A02).
    nonisolated static func triggerComponents(
        for date: Date, calendar: Calendar = .autoupdatingCurrent
    ) -> DateComponents {
        var components = calendar.dateComponents(
            [.year, .month, .day, .hour, .minute, .second], from: date
        )
        components.timeZone = calendar.timeZone
        return components
    }

    nonisolated static func identifier(for planID: UUID) -> String {
        "\(identifierPrefix)\(planID.uuidString)"
    }
}

enum PlanNotificationPolicy {
    /// 근처 메모 알림(`NearbyMemoPolicy.maximumPlaces`)과 예약 알림 자리를 나눠 쓴다.
    static let maximumPendingPlanReminders = 50

    static func reminderPlans(
        from plans: [PlanRecord],
        now: Date,
        limit: Int = maximumPendingPlanReminders
    ) -> [PlanRecord] {
        plans
            .filter {
                $0.status == .planned
                    && $0.span.start > now
            }
            .sorted { lhs, rhs in
                if lhs.span.start == rhs.span.start {
                    return lhs.createdAt < rhs.createdAt
                }
                return lhs.span.start < rhs.span.start
            }
            .prefix(max(0, limit))
            .map { $0 }
    }
}
