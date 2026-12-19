import Foundation
import TaptionPlanCore

extension AppModel {
    func selectScale(_ scale: TimeScale) {
        let scheduleScale = scale.scheduleEquivalent
        guard selectedScale != scheduleScale else { return }
        selectedScale = scheduleScale
        scheduleCalendarStoreRefresh()
        if settings.rememberLastScale {
            snapshot.settings.startScale = scheduleScale.timelineLevel
        }
        // Only the visible EventKit window changes with scale. Sensor and
        // app-usage sources remain untouched.
        if settings.rememberLastScale {
            Task { await persist() }
        }
    }

    func shiftSelectedDate(by direction: Int) {
        guard canShiftSelectedDate(by: direction),
              let targetDate = TimelinePeriodNavigationEngine()
                .adjacentDate(
                    from: selectedDate,
                    level: selectedScale.timelineLevel,
                    direction: direction
                ) else {
            return
        }
        selectedDate = targetDate
    }

    func canShiftSelectedDate(by direction: Int) -> Bool {
        TimelinePeriodNavigationEngine().canNavigate(
            from: selectedDate,
            level: selectedScale.timelineLevel,
            direction: direction,
            snapshot: snapshot
        )
    }

    func returnToNow() {
        let wasToday = Calendar.autoupdatingCurrent.isDateInToday(selectedDate)
        selectedDate = .now
        if wasToday { scheduleSelectedDateRefresh() }
    }

    func scheduleSelectedDateRefresh() {
        guard isSceneActive else { return }
        selectedDateRefreshGeneration &+= 1
        let generation = selectedDateRefreshGeneration
        selectedDateRefreshTask?.cancel()
        selectedDateRefreshTask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                if self.selectedDateRefreshGeneration == generation {
                    self.selectedDateRefreshTask = nil
                }
            }
            do {
                // 과거 날짜에서는 로컬 경로가 먼저 표시되도록 외부 연동을 늦춘다.
                let history = self.selectedDate < Calendar.autoupdatingCurrent.startOfDay(for: .now)
                try await Task.sleep(for: .milliseconds(history ? 350 : 100))
                while self.isRefreshingIntegrations {
                    try await Task.sleep(for: .milliseconds(100))
                }
            } catch {
                return
            }
            guard self.selectedDateRefreshGeneration == generation,
                  self.isSceneActive else { return }
            let selectedDate = self.selectedDate
            await self.refreshEnabledData(
                dataSpan: self.daySpan(containing: selectedDate),
                healthSpan: SleepAnalysisEngine.overnightSpan(
                    containing: selectedDate
                ),
                force: false
            )
        }
    }

    /// 위젯·알림·URL에서 들어온 링크를 지도 홈의 상태로 번역한다.
    ///
    /// 예전에는 `selectedTab`을 바꿨지만 지도 우선 화면에는 탭이 없다. 지금은
    /// 날짜를 옮기고 `pendingMapHomeRoute`에 "무엇을 열지"를 남긴다.
    func openDeepLink(_ url: URL) async {
        // 여행 공유 초대(TSH1114A26)는 받은함에 두고 끝낸다. 여행 화면이 꺼내 입장 시트를 연다.
        if url.host == TripShareEnvironment.inviteHost {
            _ = TripShareInbox.shared.receive(url)
            return
        }
        guard let link = TaptionDeepLink(url: url) else { return }
        let planStart: Date?
        if case .plan(let planID) = link {
            planStart = await planForDeepLink(planID)?.span.start
        } else {
            planStart = nil
        }
        let destination = link.mapHomeDestination(
            planStart: planStart,
            now: .now
        )
        selectedScale = .day
        selectedDate = destination.date
        pendingMapHomeRoute = destination.route
        publishWidgetPayload()
        // 위젯·알림 딥링크는 화면이 실제로 움직였는지 확인할 방법이 없었다.
        // 라우팅 결과를 남겨 두면 다음에 "링크가 안 먹는다"는 말이 나올 때
        // 파싱 실패인지 화면 이동 실패인지 로그만 보고 가를 수 있다.
        TaptionDiagnosticsLog.record(
            "deep_link_routed",
            fields: [
                "host": url.host ?? "",
                "route": destination.route.diagnosticName,
                "plan_found": String(planStart != nil),
            ]
        )
    }

    private func planForDeepLink(_ planID: UUID) async -> PlanRecord? {
        if let plan = snapshot.plans.first(where: { $0.id == planID }) {
            return plan
        }
        await applyPendingWidgetCommands(repositoryAlreadyLoaded: false)
        if let plan = snapshot.plans.first(where: { $0.id == planID }) {
            return plan
        }
        let revisionBeforeLoad = snapshotRevision
        guard var loaded = try? await repository.load() else {
            return nil
        }
        guard let prepared = try? await Self.preparedLoadedSnapshotInBackground(
            loaded
        ) else { return nil }
        loaded = prepared
        // 로드·준비 사이 메모리 스냅샷이 바뀌었으면 통째로 덮지 않고 딥링크 대상 일정만 병합한다(REV1117A03).
        if snapshotRevision != revisionBeforeLoad {
            if let existing = snapshot.plans.first(where: { $0.id == planID }) {
                return existing
            }
            guard loaded.plans.contains(where: { $0.id == planID }) else { return nil }
            snapshot = TaptionWidgetCommandMerge.merging(planIDs: [planID], from: loaded, into: snapshot)
            publishWidgetPayload()
            return snapshot.plans.first { $0.id == planID }
        }
        snapshot = loaded
        publishWidgetPayload()
        return snapshot.plans.first { $0.id == planID }
    }
}
