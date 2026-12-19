import CoreMotion
import Foundation
import TaptionPlanCore

extension AppModel {
    /// 달력 지표용: 그 달 날짜별 걸음 수. 건강 앱(HealthKit) 일별 합계를 우선하고, 센서 기록의 누적 걸음 수
    /// (그날 최댓값)는 건강 앱 합계가 없는 날만 사용한다.
    func calendarDailyStepCounts(month: Date) async -> [Date: Double] {
        let calendar = Calendar.autoupdatingCurrent
        guard let first = calendar.date(from: calendar.dateComponents([.year, .month], from: month)),
              let end = calendar.date(byAdding: .month, value: 1, to: first) else { return [:] }
        let generation = dataDeletionGeneration
        guard first < Date.now else { return [:] }
        let health = (try? await healthService.dailyStepCounts(from: first, to: min(end, .now), calendar: calendar)) ?? [:]
        // 달력이 열려 있으면 15~30초마다 불린다. 지난 날의 센서 걸음은 10분 동안 그대로 쓰고 오늘 것만 다시 읽는다
        // (예전에는 매번 한 달 원본을 다 읽어 본 스레드에서 훑었다, PRF1211A02).
        let todayStart = calendar.startOfDay(for: .now)
        var sensor: [Date: Double] = [:]
        var readFrom = first
        if let cached = calendarSensorStepCache, cached.month == first, cached.timeZone == calendar.timeZone,
           (0..<600).contains(Date().timeIntervalSince(cached.at)), cached.today == todayStart {
            sensor = cached.pastDays
            readFrom = max(first, todayStart)
        }
        if let sensorService, readFrom < end,
           let maxima = try? await sensorService.calendarSteps(in: TimeSpan(start: readFrom, end: end), calendar: calendar) {
            guard generation == dataDeletionGeneration else { return [:] }
            for (day, steps) in maxima { sensor[day] = Double(steps) }
            if readFrom == first {
                calendarSensorStepCache = .init(
                    month: first, timeZone: calendar.timeZone, today: todayStart, at: Date(),
                    pastDays: sensor.filter { $0.key < todayStart }
                )
            }
        }
        // 걸음 수가 0으로 보일 때 원인(건강 앱 값 없음/센서 값 없음)을 로그로 구분할 수 있게 남긴다.
        TaptionDiagnosticsLog.record(
            "calendar_steps",
            metrics: ["health_days": Double(health.count), "sensor_days": Double(sensor.count)]
        )
        var merged = MapHomeCalendarTimeTotalsPolicy.mergedStepCounts(health: health, sensor: sensor)
        // 오늘 걸음은 센서 기록(활동이 끝나야 저장됨)이 늦어 CMPedometer로 바로 읽는다. 워치 우선이라
        // 건강 앱 합계(워치·아이폰 겹침 정리됨)가 있으면 그것을, 없을 때만 아이폰 실시간 값을 쓴다.
        let today = calendar.startOfDay(for: .now)
        if calendar.isDate(first, equalTo: today, toGranularity: .month),
           (health[today] ?? 0) <= 0,
           let live = await Self.todayPedometerSteps(from: today), live > 0 {
            merged[today] = ClassifierAdapter.todaySteps(health: health[today], liveIPhone: live)
        }
        return generation == dataDeletionGeneration ? merged : [:]
    }

    private static let bodyMassAccessRequestedKey = "calendarBodyMassAccessRequested"

    /// 달력 활동 칼로리. 몸무게는 칼로리를 켠 뒤 한 번만 묻는다. 이미 허용한 건강 항목은 다시 묻지 않는다.
    func calendarDailyCalories(
        month: Date, steps: [Date: Double], strideMeters: Double
    ) async -> [Date: (kilocalories: Double, isEstimated: Bool)] {
        let calendar = Calendar.autoupdatingCurrent
        guard let first = calendar.date(from: calendar.dateComponents([.year, .month], from: month)),
              let end = calendar.date(byAdding: .month, value: 1, to: first) else { return [:] }
        let defaults = self.userDefaults
        if !defaults.bool(forKey: Self.bodyMassAccessRequestedKey), !FirstRunTutorialStore().defersPermissionPrompts {
            defaults.set(true, forKey: Self.bodyMassAccessRequestedKey)
            _ = try? await healthService.requestReadAccess()
        }
        let health = (try? await healthService.dailyActiveEnergy(from: first, to: min(end, .now), calendar: calendar)) ?? [:]
        let weight = await healthService.latestBodyMassKilograms()
        return MapHomeCalendarTimeTotalsPolicy.dailyCalories(
            health: health, steps: steps, strideMeters: strideMeters, weightKilograms: weight
        )
    }

    private nonisolated(unsafe) static let todayPedometer = CMPedometer()

    /// 자정부터 지금까지의 걸음 수(CMPedometer). 지원되지 않거나 실패하거나 3초 안에 응답이 없으면 nil.
    /// 측정기를 계속 들고 있어야 응답이 오고, 시간 제한이 없으면 달력 계산이 영원히 멈출 수 있다.
    private nonisolated static func todayPedometerSteps(from start: Date) async -> Double? {
        // 권한이 정해지기 전의 조회는 시스템 팝업을 띄운다. 묻는 곳은 권한 안내 한 곳이다.
        guard CMPedometer.isStepCountingAvailable(), !FirstRunTutorialStore().defersPermissionPrompts,
              CMPedometer.authorizationStatus() == .authorized else { return nil }
        return await withCheckedContinuation { continuation in
            let once = OneShotReply(continuation)
            todayPedometer.queryPedometerData(from: start, to: .now) { data, _ in
                once.finish(data.map { Double($0.numberOfSteps.intValue) })
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + 3) { once.finish(nil) }
        }
    }
}

/// 달력 걸음 수 가운데 센서 기록에서 센 지난 날 값(달 하나, 10분).
@MainActor
enum CalendarSensorStepCache {
    struct Entry {
        let month: Date
        let timeZone: TimeZone
        let today: Date
        let at: Date
        let pastDays: [Date: Double]
    }
}
