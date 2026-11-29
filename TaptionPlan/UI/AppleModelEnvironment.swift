import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Apple 모델 3단계 길(PCC1118A01)에 넣을 지금 조건을 iOS에서 읽는다. 판단은 `AppleModelRouter`가 한다.
/// `PrivateCloudComputeLanguageModel`은 iOS 27 SDK(Swift 6.4)에만 있어 CI의 Xcode 26에서는 빠진다.
enum AppleModelEnvironment {
    /// PCC entitlement 승인 전에는 PCC를 부르지 않는다(대표 결정 2026-11-18). 승인 뒤 entitlement를 넣는 커밋에서 켠다.
    static let isPrivateCloudComputeEnabled = false

    @MainActor
    static func conditions(_ task: AppleModelTask, text: String, cloudEnabled: Bool = isPrivateCloudComputeEnabled) -> AppleModelConditions {
        AppleModelConditions(
            task: task,
            cloud: cloudState(enabled: cloudEnabled),
            device: deviceState(),
            isOnline: OfflineVectorNetworkStatus.shared.current.isOnline,
            inputLength: text.count,
            allowsCloud: allowsCloud(for: text)
        )
    }

    /// 글에 좌표가 있으면 기기 밖(Apple 서버)으로 보내지 않는다. AI 공유 수준과는 상관없다(대표 결정 2026-11-18).
    static func allowsCloud(for text: String) -> Bool {
        !AppleModelRouter.containsCoordinates(text)
    }

    /// 스위치가 꺼져 있으면 PCC를 묻지도 않고 「쓸 수 없음」으로 둔다.
    static func cloudState(enabled: Bool = isPrivateCloudComputeEnabled) -> AppleCloudModelState {
        guard enabled else { return .unavailable }
        #if canImport(FoundationModels) && compiler(>=6.4)
        if #available(iOS 27.0, *) { return AppleCloudModel.state(AppleCloudModel.Shared.model) }
        #endif
        return .unsupported
    }

    static func deviceState() -> AppleDeviceModelState {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) { return mapped(SystemLanguageModel.default.availability) }
        #endif
        return .unsupported
    }

    #if canImport(FoundationModels)
    @available(iOS 26.0, *)
    static func mapped(_ availability: SystemLanguageModel.Availability) -> AppleDeviceModelState {
        switch availability {
        case .available: .available
        case .unavailable(.appleIntelligenceNotEnabled), .unavailable(.modelNotReady): .unavailable
        case .unavailable: .unsupported
        }
    }
    #endif
}

/// Private Cloud Compute 모델 호출. 한도·네트워크·서비스 거절은 `Failure`로 던져 다음 길로 넘긴다.
enum AppleCloudModel {
    struct Failure: Error, Equatable {
        var reason: AppleCloudFailure
    }

    static func polishMemo(_ text: String) async throws -> String {
        #if canImport(FoundationModels) && compiler(>=6.4)
        if #available(iOS 27.0, *) {
            let session = LanguageModelSession(model: Shared.model, instructions: MemoPolishFormat.instructions(for: text))
            do {
                return try await FoundationMemoPolisher.draft(text, in: session)
            } catch {
                throw classified(error)
            }
        }
        #endif
        throw Failure(reason: .service)
    }
}

#if canImport(FoundationModels) && compiler(>=6.4)
@available(iOS 27.0, *)
extension AppleCloudModel {
    /// 상태를 읽을 때마다 새로 만들지 않고 하나를 쓴다.
    enum Shared {
        static let model = PrivateCloudComputeLanguageModel()
    }

    static func state(_ model: PrivateCloudComputeLanguageModel) -> AppleCloudModelState {
        switch model.availability {
        case .available: .available(quota(model.quotaUsage))
        case .unavailable: .unavailable
        }
    }

    static func quota(_ usage: PrivateCloudComputeLanguageModel.QuotaUsage) -> AppleCloudQuota {
        switch usage.status {
        case .belowLimit(let below): below.isApproachingLimit ? .approachingLimit : .belowLimit
        case .limitReached: .limitReached(resetDate: usage.resetDate)
        @unknown default: usage.isLimitReached ? .limitReached(resetDate: usage.resetDate) : .belowLimit
        }
    }

    /// 글 내용 때문의 거절(가드레일)만 안내로 두고, 그 밖(길이·언어·entitlement 없음 등)은 다음 길(기기 모델·중계)로 넘긴다.
    static func classified(_ error: Error) -> Error {
        if error is CancellationError { return error }
        if let error = error as? PrivateCloudComputeLanguageModel.Error {
            switch error {
            case .quotaLimitReached(let reached): return Failure(reason: .quotaReached(resetDate: reached.resetDate))
            case .networkFailure: return Failure(reason: .network)
            case .serviceUnavailable: return Failure(reason: .service)
            @unknown default: return Failure(reason: .service)
            }
        }
        if let notice = FoundationMemoPolisher.notice(for: error) as? MemoPolishNotice, notice == .blockedContent { return notice }
        return Failure(reason: .service)
    }
}
#endif

/// 지출·일정 초안을 Apple 모델로 먼저 뽑는다(PCC1118A01, 대표 결정 2026-11-29 「기기 모델로 지금 연결」).
/// 규칙 파서가 못 읽은 글만 온다. 라우터가 PCC·기기 모델을 고르면 부르고, 중계 큐가 나오면 nil을 돌려 예전 길로 보낸다.
/// 모델 답은 `AppleDraftCheck`가 원문과 맞춰 본 것만 쓴다. PCC는 스위치가 꺼져 있어 지금은 기기 모델만 쓴다.
enum AppleDraftExtractor {
    static func payment(_ text: String, now: Date) async -> AppleDraftCheck.Payment? {
        guard await route(for: text) else { return nil }
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            guard let reply = try? await FoundationDraftExtractor.payment(text, now: now) else { return nil }
            let checked = AppleDraftCheck.payment(isPayment: reply.isPayment, amount: reply.amount, merchant: reply.merchant, isCancel: reply.isCancel, text: text)
            TaptionDiagnosticsLog.record("apple_draft", fields: ["kind": "payment", "accepted": checked == nil ? "0" : "1"])
            return checked
        }
        #endif
        return nil
    }

    static func schedule(_ text: String, now: Date, calendar: Calendar) async -> AppleDraftCheck.Schedule? {
        guard await route(for: text) else { return nil }
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            guard let reply = try? await FoundationDraftExtractor.schedule(text, now: now, calendar: calendar) else { return nil }
            let checked = AppleDraftCheck.schedule(isSchedule: reply.isSchedule, title: reply.title, date: reply.date, time: reply.time,
                                                   minutes: reply.minutes, text: text, now: now, calendar: calendar)
            TaptionDiagnosticsLog.record("apple_draft", fields: ["kind": "schedule", "accepted": checked == nil ? "0" : "1"])
            return checked
        }
        #endif
        return nil
    }

    /// 기기 모델로 갈 글인지. PCC가 켜지면(승인 뒤) 같은 지시문을 PCC 세션에도 쓰도록 이 자리를 넓힌다.
    @MainActor
    private static func route(for text: String) -> Bool {
        AppleModelRouter.decide(AppleModelEnvironment.conditions(.draftExtraction, text: text)).route == .onDevice
    }
}

#if canImport(FoundationModels)
@available(iOS 26.0, *)
@Generable
struct PaymentDraftReply {
    @Guide(description: "카드·은행 결제나 결제 취소 문자면 true / true only for a card or bank payment or its cancellation")
    var isPayment: Bool
    @Guide(description: "결제 금액(원 단위 정수, 글에 적힌 숫자 그대로) / the paid amount as written, integer")
    var amount: Int
    @Guide(description: "가게 이름(글에 적힌 그대로, 없으면 빈 글) / merchant exactly as written, or empty")
    var merchant: String
    @Guide(description: "결제 취소면 true / true if this cancels a payment")
    var isCancel: Bool
}

@available(iOS 26.0, *)
@Generable
struct ScheduleDraftReply {
    @Guide(description: "날짜와 시각이 정해진 약속·예약이면 true / true only for an appointment with a date and time")
    var isSchedule: Bool
    @Guide(description: "짧은 일정 이름(40자 안) / short plan title, at most 40 characters")
    var title: String
    @Guide(description: "yyyy-MM-dd")
    var date: String
    @Guide(description: "HH:mm, 24시간 / 24-hour")
    var time: String
    @Guide(description: "걸리는 분, 모르면 0 / duration in minutes, 0 if unknown")
    var minutes: Int
}

@available(iOS 26.0, *)
enum FoundationDraftExtractor {
    static func payment(_ text: String, now: Date) async throws -> PaymentDraftReply {
        let session = LanguageModelSession(instructions: """
        You read one Korean or foreign payment notification and fill the fields. Copy numbers and names exactly as they appear. \
        Never guess a value that is not in the text. If it is not a payment, set isPayment to false.
        """)
        return try await session.respond(to: text, generating: PaymentDraftReply.self, options: GenerationOptions(temperature: 0)).content
    }

    static func schedule(_ text: String, now: Date, calendar: Calendar) async throws -> ScheduleDraftReply {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd EEEE HH:mm"
        let session = LanguageModelSession(instructions: """
        You read one shared message and find a single appointment or reservation with a date and a time. \
        Today is \(formatter.string(from: now)). Resolve words like tomorrow or next Tuesday from today. \
        Never guess a date or time that the text does not give. If there is none, set isSchedule to false.
        """)
        return try await session.respond(to: text, generating: ScheduleDraftReply.self, options: GenerationOptions(temperature: 0)).content
    }
}
#endif
