import StoreKit
import SwiftUI
import UIKit

/// Pro 이용 안내·구매 화면(RFT1128A06, `AppShellView.swift`에서 옮김, 동작 불변).
struct TaptionProAccessView: View {
    @Bindable var controller: TaptionProAccessController
    let allowsDismiss: Bool

    @Environment(\.dismiss) private var dismiss
    @AppStorage(
        AppLanguagePreference.sharedDefaultsKey,
        store: AppLanguageStorage.shared
    ) private var languageRawValue = AppLanguagePreference.current.rawValue

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 20) {
                if allowsDismiss {
                    HStack {
                        Spacer()
                        Button {
                            dismiss()
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: TaptionType.scaled(TaptionType.snapped(15)), weight: .bold))
                                .frame(width: 40, height: 40)
                                .background(
                                    Color.black.opacity(0.06),
                                    in: Circle()
                                )
                                .taptionTouchTarget(visualWidth: 40, visualHeight: 40)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(language.text("닫기", "Close"))
                    }
                }

                Image(systemName: "sparkles")
                    .font(.system(size: TaptionType.scaled(TaptionType.snapped(34)), weight: .bold))
                    .foregroundStyle(Color.tpReferenceBlue)
                    .frame(width: 72, height: 72)
                    .background(
                        Color.tpReferenceBlue.opacity(0.12),
                        in: RoundedRectangle(
                            cornerRadius: 22,
                            style: .continuous
                        )
                    )

                VStack(spacing: TaptionSpacing.cozy) {
                    Text(title)
                        .font(.taptionFixed(size: TaptionType.scaled(TaptionType.snapped(25)),
                            weight: .bold
                        ))
                        .foregroundStyle(Color.tpInk)
                    Text(detail)
                        .font(.tp(14, .medium))
                        .foregroundStyle(Color.tpSecondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }

                VStack(alignment: .leading, spacing: 11) {
                    if TaptionCommercePolicy.gatesAppAccess {
                        featureRow(
                            "cloud.sun.fill",
                            language.text("시간대별 날씨 기록", "Hourly weather records")
                        )
                        featureRow(
                            "location.fill",
                            language.text("실시간 GPS와 이동 경로", "Live GPS and travel routes")
                        )
                        featureRow(
                            "tram.fill",
                            language.text("지하철·버스 자동 판정", "Automatic subway and bus detection")
                        )
                        featureRow(
                            "icloud.fill",
                            language.text("iCloud 백업과 기기 연동", "iCloud backup and device sync")
                        )
                    } else {
                        // A안에서는 Pro가 더하는 것만 보인다(DRL1213A01). 한도는 대표 결정 QTA1124A01(주 100회·구매 1건당 평생 5,200회).
                        featureRow(
                            "sparkles",
                            language.text("서버 AI 주 100회", "100 server AI requests a week")
                        )
                        featureRow(
                            "link",
                            language.text("쓰던 AI 에이전트 연결", "Connect your own AI agents")
                        )
                        featureRow(
                            "hourglass",
                            language.text("한 번 구매로 총 5,200회", "5,200 requests in total per purchase")
                        )
                        featureRow(
                            "gift.fill",
                            language.text("기록과 백업은 계속 무료", "Records and backups stay free")
                        )
                    }
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    Color.white,
                    in: RoundedRectangle(
                        cornerRadius: 20,
                        style: .continuous
                    )
                )

                if controller.state == .loading {
                    ProgressView(language.text("Pro 상태 확인 중", "Checking Pro status"))
                        .padding(.vertical, 18)
                } else {
                    actionButtons
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, allowsDismiss ? 12 : 72)
            .padding(.bottom, 28)
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.tpBackground.ignoresSafeArea())
        .task {
            await controller.refresh()
        }
        .alert(
            "BOKKI Plan Pro",
            isPresented: Binding(
                get: { controller.message != nil },
                set: { if !$0 { controller.message = nil } }
            )
        ) {
            Button(language.text("확인", "OK")) { controller.message = nil }
        } message: {
            proMessage
        }
    }

    private var title: String {
        // A안(PRO1123A01): 앱은 무료로 계속 쓰고 Pro는 한 번 구매로 서버 AI를 넓힌다. 체험 화면은 보이지 않는다.
        if !TaptionCommercePolicy.gatesAppAccess, controller.state != .purchased, controller.state != .loading {
            return language.text("BOKKI Plan Pro · 한 번 구매", "BOKKI Plan Pro · one-time purchase")
        }
        return trialTitle
    }

    private var trialTitle: String {
        switch controller.state {
        case .loading:
            "BOKKI Plan Pro"
        case .trialNotStarted:
            language.text("14일 무료 체험", "14-day free trial")
        case .trial(_, let remainingDays):
            language.text(
                "14일 무료 체험 · \(remainingDays)일 남음",
                "14-day free trial · \(remainingDays) days left"
            )
        case .purchased:
            language.text("Pro를 이용 중입니다", "You own Pro")
        case .expired:
            language.text("14일 무료 체험이 종료되었습니다", "Your 14-day free trial has ended")
        }
    }

    private var detail: String {
        if controller.serverSyncPending {
            return language.text("구매를 확인했어요. 서버 AI와 외부 AI 연결 권한을 확인하고 있어요. 연결되지 않으면 다시 시도해 주세요.",
                                 "Your purchase is verified. We're checking access to server AI and external agents. Retry if access is still pending.")
        }
        if !TaptionCommercePolicy.gatesAppAccess, controller.state != .loading {
            return controller.state == .purchased
                ? language.text("서버 AI를 주 100회, 구매 한 번에 모두 5,200회까지 쓰고 외부 AI 에이전트를 연결할 수 있어요.",
                                "Use up to 100 server AI requests a week, 5,200 in total per purchase, and connect external AI agents.")
                : language.text("일상 기록, 가계부, 메모와 백업은 무료예요. Pro를 한 번 구매하면 외부 AI를 연결하고 서버 AI를 주 100회, 총 5,200회까지 쓸 수 있어요. 자동 갱신은 없어요.",
                                "Daily records, expenses, notes and backups are free. Buy Pro once to connect external AI and use up to 100 server AI requests a week, 5,200 in total. No auto-renewal.")
        }
        return trialDetail
    }

    private var trialDetail: String {
        switch controller.state {
        case .loading:
            language.text(
                "구매 및 체험 상태를 확인하고 있습니다.",
                "Checking your purchase and trial status."
            )
        case .trialNotStarted:
            language.text(
                "버튼을 누르면 14일 무료 체험이 시작됩니다. 자동 결제는 없습니다.",
                "Tap the button to start a 14-day free trial. You will not be charged automatically."
            )
        case .trial:
            language.text(
                "14일 무료 체험이 끝나도 자동 결제되지 않으며, 한 번 구매하면 계속 사용할 수 있습니다.",
                "The trial does not renew automatically. A single purchase unlocks Pro permanently."
            )
        case .purchased:
            language.text(
                "추가 결제나 자동 갱신 없이 모든 기능을 계속 사용할 수 있습니다.",
                "Keep using every feature with no additional payment or renewal."
            )
        case .expired:
            language.text(
                "계속 사용하려면 Pro를 한 번 구매하거나 기존 구매 내역을 복원해 주세요.",
                "Purchase Pro once or restore an existing purchase to continue."
            )
        }
    }

    private var language: AppLanguagePreference.ResolvedLanguage {
        AppLanguagePreference.resolve(rawValue: languageRawValue)
    }

    @ViewBuilder
    private var actionButtons: some View {
        VStack(spacing: 12) {
            if TaptionCommercePolicy.gatesAppAccess, controller.state == .trialNotStarted {
                Button {
                    controller.startTrial()
                } label: {
                    Text(language.text("14일 무료 체험 시작", "Start 14-day free trial"))
                        .font(.tp(17, TaptionWeight.heading))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 15)
                }
                .buttonStyle(.borderedProminent)
                .tint(Color.tpPrimaryFill)
            }

#if DEBUG
            if TaptionCommercePolicy.gatesAppAccess, case .expired = controller.state {
                Button {
                    controller.resetTrialForTesting()
                } label: {
                    Text(language.text(
                        "개발자 체험 14일 초기화",
                        "Reset developer trial for 14 days"
                    ))
                        .font(.tp(17, TaptionWeight.heading))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 15)
                }
                .buttonStyle(.borderedProminent)
                .tint(Color.tpPrimaryFill)
            }
#endif

            if TaptionCommercePolicy.supportsPaidPurchase,
               !controller.hasPermanentAccess {
                if let price = controller.product?.displayPrice, !price.isEmpty {
                    purchaseButton(price: price)
                } else if controller.isLoadingProduct {
                    ProgressView(language.text("가격 확인 중", "Checking price"))
                } else {
                    Button(language.text("가격 다시 불러오기", "Reload price")) {
                        Task { await controller.loadProductIfNeeded() }
                    }
                    .buttonStyle(.borderedProminent)
                }

                Button(language.text("구매 복원", "Restore purchase")) {
                    Task { await controller.restore() }
                }
                .font(.tp(14, .semibold))
                .buttonStyle(.plain)
                .foregroundStyle(Color.tpReferenceBlue)
            } else if controller.serverSyncPending {
                Button(language.text("서버 연결 다시 시도", "Retry server connection")) {
                    Task { await controller.restore() }
                }
                .buttonStyle(.borderedProminent)
            } else if allowsDismiss {
                Button(language.text("계속 사용", "Continue")) { dismiss() }
                    .font(.tp(17, TaptionWeight.heading))
                    .buttonStyle(.borderedProminent)
                    .tint(Color.tpPrimaryFill)
            }
        }
        .disabled(controller.isActionInFlight)
        .overlay {
            if controller.isActionInFlight {
                ProgressView()
            }
        }
    }

    /// 체험 시작 단추가 없으면 구매가 이 화면의 결정이라 채운 주 단추로 둔다(한 화면 결정 색 하나, DSR1201A01·DRL1213A01).
    private var purchaseIsPrimary: Bool {
        !(TaptionCommercePolicy.gatesAppAccess && controller.state == .trialNotStarted)
    }

    @ViewBuilder
    private func purchaseButton(price: String) -> some View {
        let button = Button {
            Task { await controller.purchase() }
        } label: {
            VStack(spacing: 3) {
                Text(language.text("\(price)로 Pro 구매", "Buy Pro for \(price)"))
                    .font(.tp(16, TaptionWeight.heading))
                Text(
                    language.text(
                        "한 번 결제 · 자동 갱신 없음",
                        "One-time purchase · No auto-renewal"
                    )
                )
                    .font(.tp(11, .medium))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
        }
        if purchaseIsPrimary {
            button
                .buttonStyle(.borderedProminent)
                .tint(Color.tpPrimaryFill)
        } else {
            button.buttonStyle(.bordered)
        }
    }

    @ViewBuilder
    private var proMessage: some View {
        switch controller.message {
        case .trialStarted:
            Text(language.text("14일 무료 체험이 시작되었습니다.", "Your 14-day free trial has started."))
        case .trialAlreadyUsed:
            Text(language.text(
                "이 기기 또는 iCloud에 저장된 기록에서 14일 무료 체험을 이미 사용했습니다.",
                "The 14-day free trial has already been used on this device or in its synced iCloud record."
            ))
#if DEBUG
        case .trialResetFailed:
            Text(language.text(
                "개발자 체험 기록을 초기화하지 못했습니다.",
                "The developer trial record could not be reset."
            ))
#endif
        case .purchaseCompleted:
            Text(language.text("Pro 구매가 완료되었습니다.", "Your Pro purchase is complete."))
        case .purchasePending:
            Text(language.text("구매 승인을 기다리고 있습니다.", "Waiting for purchase approval."))
        case .purchaseUnavailable:
            Text(language.text(
                "App Store에서 구매 항목을 아직 불러오지 못했습니다.",
                "The purchase is not available from the App Store yet."
            ))
        case .receiptVerificationFailed:
            Text(language.text("구매 영수증을 확인하지 못했습니다.", "The purchase receipt could not be verified."))
        case .purchaseFailed:
            Text(language.text(
                "구매를 완료하지 못했습니다. 잠시 후 다시 시도해 주세요.",
                "The purchase could not be completed. Please try again later."
            ))
        case .restoreCompleted:
            Text(language.text("구매 내역을 복원했습니다.", "Your purchase was restored."))
        case .restoreNotFound:
            Text(language.text("복원할 Pro 구매 내역이 없습니다.", "No Pro purchase was found to restore."))
        case .restoreFailed:
            Text(language.text(
                "구매 내역을 복원하지 못했습니다. 잠시 후 다시 시도해 주세요.",
                "Your purchase could not be restored. Please try again later."
            ))
        case nil:
            EmptyView()
        }
    }

    private func featureRow(_ icon: String, _ title: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: TaptionType.scaled(TaptionType.snapped(16)), weight: .semibold))
                .foregroundStyle(Color.tpReferenceBlue)
                .frame(width: 24)
            Text(title)
                .font(.tp(15, .semibold))
                .foregroundStyle(Color.tpInk)
        }
    }
}

#if DEBUG
/// `-proPreview` 실행 인자로 Pro 화면만 띄운다(DRL1213A01). 상태는 실제와 같이 StoreKit에서 읽는다.
struct TaptionProAccessPreviewHost: View {
    @State private var controller = TaptionProAccessController(readsTrialRecordNow: TaptionCommercePolicy.gatesAppAccess)

    var body: some View {
        TaptionProAccessView(controller: controller, allowsDismiss: true)
            .task { await controller.refreshAccess() }
    }
}
#endif

#Preview {
    AppShellView()
}
