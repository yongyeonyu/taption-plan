import CoreLocation
import MapKit
import Observation
import OSLog
import SwiftUI
import UIKit
import TaptionPlanCore

struct MapHomeCategoryAddSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var model: AppModel
    let language: MapHomeLanguage
    /// 값이 있으면 그 분류를 수정·삭제한다(CAT1105A02).
    private let editing: MapUserActivityCategory?
    @State private var title: String
    @State private var systemImage: String
    @State private var color: Color
    @State private var animation: MapUserActivityAnimation?
    @State private var isDeleteConfirmationPresented = false
    @FocusState private var isFocused: Bool

    init(model: AppModel, language: MapHomeLanguage, editing: MapUserActivityCategory? = nil) {
        self.model = model
        self.language = language
        self.editing = editing
        _title = State(initialValue: editing?.title ?? "")
        _systemImage = State(initialValue: editing?.systemImage ?? "tag.fill")
        _color = State(initialValue: editing.map { Color(hex: $0.hex) } ?? Color.tpReferenceMint)
        _animation = State(initialValue: editing?.animation)
    }

    private var iconNames: [String] {
        let available = MapUserActivityIconCatalog.available(
            for: model.settings.mapUserActivityCategories.filter { $0.id != editing?.id }
        )
        guard let current = editing?.systemImage, !available.contains(current) else { return available }
        return [current] + available
    }

    private var trimmedTitle: String {
        title.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text(editing == nil
                    ? language.text("행동분류 추가", "Add activity category")
                    : language.text("행동분류 수정", "Edit activity category"))
                    .font(.taptionFixed(size: TaptionType.scaled(TaptionType.snapped(21)), weight: .bold))
                Spacer()
                Button(language.text("닫기", "Close")) { dismiss() }
            }

            TextField(
                language.text("행동분류 이름", "Category name"),
                text: $title
            )
            .focused($isFocused)
            .textInputAutocapitalization(.words)
            .submitLabel(.done)
            .onSubmit(save)
            .padding(.horizontal, 14)
            .frame(height: 48)
            .background(Color.tpSurface, in: RoundedRectangle(cornerRadius: TaptionCorner.medium))
            .overlay {
                RoundedRectangle(cornerRadius: TaptionCorner.medium)
                    .stroke(Color.tpBorder, lineWidth: TaptionBorder.width)
            }

            // 분류 메뉴에 나올 고양이 그림을 그대로 보여 주고 고른다. 기호 아이콘은 겹치지 않게 알아서 붙인다.
            HStack(spacing: 12) {
                Menu {
                    catChoice(nil)
                    ForEach(MapUserActivityAnimation.allCases) { catChoice($0) }
                } label: {
                    HStack(spacing: 8) {
                        catImage(animation)
                        Text(catTitle(animation)).lineLimit(1).minimumScaleFactor(0.75)
                    }
                    .foregroundStyle(Color.tpInk)
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
                    .background(Color.tpSurface, in: Capsule())
                }

                ColorPicker(
                    language.text("색상", "Color"),
                    selection: $color,
                    supportsOpacity: false
                )
                .padding(.horizontal, 14)
                .frame(maxWidth: .infinity)
                .frame(height: 44)
                .background(Color.tpSurface, in: Capsule())
            }

            Button(action: save) {
                Text(editing == nil ? language.text("추가", "Add") : language.text("저장", "Save"))
                    .font(.taptionFixed(size: TaptionType.scaled(TaptionType.snapped(16)), weight: .bold))
                    .frame(maxWidth: .infinity)
                    .frame(height: 48)
            }
            .buttonStyle(.borderedProminent)
            .disabled(trimmedTitle.isEmpty || systemImage.isEmpty)

            if editing != nil {
                Button(role: .destructive) {
                    isDeleteConfirmationPresented = true
                } label: {
                    Text(language.text("삭제", "Delete"))
                        .font(.taptionFixed(size: TaptionType.scaled(TaptionType.snapped(14)), weight: .medium))
                        .frame(maxWidth: .infinity)
                        .frame(height: 40)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.red)
            }

            if iconNames.isEmpty {
                Text(
                    language.text(
                        "더 추가할 수 없습니다. 쓰지 않는 행동분류를 지운 뒤 추가하세요.",
                        "No more categories can be added. Delete one you don't use first."
                    )
                )
                .font(.taptionFixed(size: TaptionType.scaled(TaptionType.snapped(12)), weight: .medium))
                .foregroundStyle(Color.tpSecondary)
            }
        }
        .padding(20)
        .background(Color.tpBackground)
        .task {
            if !iconNames.contains(systemImage) {
                systemImage = iconNames.first ?? ""
            }
            isFocused = editing == nil
        }
        .confirmationDialog(
            language.text("행동분류를 삭제할까요?", "Delete this activity category?"),
            isPresented: $isDeleteConfirmationPresented,
            titleVisibility: .visible
        ) {
            Button(language.text("삭제", "Delete"), role: .destructive) {
                if let editing { model.deleteMapUserActivityCategory(id: editing.id) }
                dismiss()
            }
        } message: {
            Text(language.text("이미 남긴 기록의 이름은 그대로 남습니다.", "Existing records keep this name."))
        }
    }

    private func catTitle(_ value: MapUserActivityAnimation?) -> String {
        value?.title ?? language.text("이름에 맞는 동작", "Match the name")
    }

    @ViewBuilder
    private func catImage(_ value: MapUserActivityAnimation?) -> some View {
        let action = MapHomeCustomAnimations.action(title: trimmedTitle, animation: value)
        if let image = NLECategoryIcon.image(action, coat: model.selectedCatCoat) {
            Image(uiImage: image)
        }
    }

    private func catChoice(_ value: MapUserActivityAnimation?) -> some View {
        Button { animation = value } label: {
            Label { Text(catTitle(value)) } icon: { catImage(value) }
        }
    }

    private func save() {
        guard !trimmedTitle.isEmpty, !systemImage.isEmpty else { return }
        if let editing {
            guard model.updateMapUserActivityCategory(
                id: editing.id,
                title: trimmedTitle,
                systemImage: systemImage,
                hex: color.hexRGBString ?? editing.hex,
                animation: animation
            ) else { return }
            dismiss()
            return
        }
        guard model.addMapUserActivityCategory(
            title: trimmedTitle,
            systemImage: systemImage,
            hex: color.hexRGBString ?? "#29A383",
            animation: animation
        ) else { return }
        dismiss()
    }
}

struct MapHomeSecuritySheet: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var model: AppModel
    let language: MapHomeLanguage
    @State private var pin = ""
    @State private var confirmation = ""
    @State private var backupPassword = ""
    /// 복원 카드에서 넣는 비밀번호. 앱 비밀번호가 없는 기기나 다른 비밀번호로 만든 백업을 열 때 쓴다.
    @State private var restorePassword = ""
    @State private var remembered: String?
    @State private var message: String?
    @State private var restoreTarget: PlanBackupListingRow?
    @State private var isOffloadConfirmationPresented = false
    @State private var isRawConsentPresented = false
    @State private var rawConsentRemember = false
    @State private var hasRawConsent = PostHogUploadModel.shared.hasRawConsent
    @FocusState private var focusedField: PINField?

    private enum PINField { case pin, confirmation, backup, restore }
    /// 등록된 비밀번호는 다시 보여줄 수 없으므로, 등록돼 있으면 빈 칸 대신 점 6개로 표시한다.
    private var registeredPINDots: String { String(repeating: "●", count: securityPINDigits) }

    private var security: PlanSecurityStatus { model.securityStatus }
    private var hasPIN: Bool { security.hasPIN }
    private var securityPINDigits: Int { security.pinDigits }
    private var appLockEnabled: Bool {
        security.settings.lockOnLaunch && security.settings.lockOnForeground
    }
    private var activity: PlanBackupActivity { model.backupActivity }
    private var isBusy: Bool { activity.isBusy }
    /// 기기에 보관된 비밀번호가 있으면 그것을, 없으면(기존 사용자 첫 1회) 입력한 값을 쓴다.
    private var password: String { remembered ?? backupPassword }
    private var needsPasswordEntry: Bool { hasPIN && remembered == nil }
    /// 목록·복원에 쓸 비밀번호. 복원 카드에 넣은 값이 먼저다.
    private var listingPassword: String? {
        [restorePassword, password].first { $0.count == securityPINDigits }
    }
    private var showsRestorePasswordField: Bool {
        !needsPasswordEntry && (remembered == nil || model.backupListings.contains(where: \.needsAnotherPassword))
    }
    private var hasDownloadingBackups: Bool { model.backupListings.contains(where: \.isDownloading) }
    private var canUseBackupPassword: Bool {
        hasPIN && password.count == securityPINDigits && !isBusy
    }

    private func refreshRemembered() {
        let value = model.rememberedBackupPassword
        guard value != remembered else { return }
        remembered = value
        if let value { Task { await model.refreshBackupListings(password: value) } }
    }

    /// 백업 버튼이 꺼져 있을 때 이유를 알려 준다. 켜져 있으면 nil.
    private var backupDisabledReason: String? {
        if !model.backupDestinationAvailable {
            return language.text("백업 저장소를 열지 못했습니다. 앱을 다시 실행해 주세요.", "The backup store could not be opened. Relaunch the app.")
        }
        if !hasPIN {
            return language.text("먼저 위에서 앱 비밀번호(6자리)를 등록해야 백업할 수 있습니다.", "Register an app password (6 digits) above first to back up.")
        }
        if isBusy { return nil }
        if password.count != securityPINDigits {
            return language.text("비밀번호 \(securityPINDigits)자리를 입력하면 버튼이 켜집니다.", "Enter your \(securityPINDigits)-digit password to enable the button.")
        }
        return nil
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 12) {
                    Image(systemName: "lock.shield.fill")
                        .font(.system(size: TaptionType.scaled(TaptionType.snapped(22)), weight: .bold))
                        .foregroundStyle(Color.tpReferenceRose)
                        .frame(width: 46, height: 46)
                        .background(
                            Color.tpReferenceRose.opacity(0.12),
                            in: RoundedRectangle(cornerRadius: TaptionCorner.medium)
                        )
                    VStack(alignment: .leading, spacing: 3) {
                        Text(language.text("데이터 보호", "Data Protection"))
                            .font(.taptionFixed(size: TaptionType.scaled(TaptionType.snapped(21)), weight: .bold))
                        Text(hasPIN
                            ? language.text("\(securityPINDigits)자리 비밀번호 등록됨", "\(securityPINDigits)-digit password registered")
                            : language.text("백업 전 비밀번호 등록 필요", "Set a password before backup")
                        )
                        .font(.taptionFixed(size: TaptionType.scaled(TaptionType.snapped(11.5)), weight: .medium))
                        .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button(language.text("닫기", "Close")) { dismiss() }
                        .font(.taptionFixed(size: TaptionType.scaled(TaptionType.snapped(14)), weight: .medium))
                }

                card(language.text("포스트호그 로그 업로드", "PostHog Log Upload")) { postHogUploadCard }

                card(language.text("\(PlanPINVerifier.currentDigits)자리 비밀번호", "\(PlanPINVerifier.currentDigits)-digit password")) {
                    SecureField(hasPIN ? registeredPINDots : language.text("비밀번호", "Password"), text: $pin)
                        .keyboardType(.numberPad)
                        .textContentType(.newPassword)
                        .focused($focusedField, equals: .pin)
                        .onChange(of: pin) { _, value in pin = numericPIN(value) }
                    SecureField(hasPIN ? registeredPINDots : language.text("비밀번호 확인", "Confirm password"), text: $confirmation)
                        .keyboardType(.numberPad)
                        .textContentType(.newPassword)
                        .focused($focusedField, equals: .confirmation)
                        .onChange(of: confirmation) { _, value in confirmation = numericPIN(value) }
                    Button(language.text("비밀번호 저장", "Save password")) {
                        savePIN()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Color.tpReferenceRose)
                    .disabled(pin.count != PlanPINVerifier.currentDigits
                        || confirmation.count != PlanPINVerifier.currentDigits)
                    if hasPIN { BackupPasswordForgotView(model: model, language: language) }
                    // 잊으면 못 연다는 말은 정하는 자리에서 먼저 보인다(PLN1111A01 제안 7-6).
                    Text(language.text("이 비밀번호를 잊으면 백업을 열 수 없어요. 꼭 기억해 두세요.", "If you forget this password, your backups can't be opened. Keep it safe."))
                        .font(.taptionFixed(size: TaptionType.scaled(TaptionType.snapped(11)), weight: .medium))
                        .foregroundStyle(Color.tpHoliday)
                    Text(language.text(
                        "비밀번호를 바꾸면 그 뒤에 만드는 백업부터 새 비밀번호를 씁니다. 바꾸기 전에 만든 백업 파일은 그때의 비밀번호로 열립니다.",
                        "After you change the password, new backups use it. Backup files made earlier still open with the password used at that time."
                    ))
                    .font(.taptionFixed(size: TaptionType.scaled(TaptionType.snapped(11)), weight: .medium))
                    .foregroundStyle(.secondary)
                }

                card(language.text("앱 잠금", "App lock")) {
                    Toggle(
                        language.text("앱을 열 때마다 잠금", "Lock whenever the app opens"),
                        isOn: Binding(
                            get: { appLockEnabled },
                            set: { setAppLock($0) }
                        )
                    )
                    .tint(Color.tpReferenceRose)
                    Toggle(
                        language.text("Face ID / Touch ID 사용", "Use Face ID / Touch ID"),
                        isOn: Binding(
                            get: { security.settings.biometricUnlockEnabled },
                            set: { setBiometricUnlock($0) }
                        )
                    )
                    .tint(Color.tpReferenceMint)
                    Text(language.text(
                        "생체 인증은 빠른 잠금 해제용이며, 생체 정보는 앱이나 백업에 저장되지 않습니다.",
                        "Biometrics are only a fast local unlock; biometric data is never stored."
                    ))
                    .font(.taptionFixed(size: TaptionType.scaled(TaptionType.snapped(11)), weight: .medium))
                    .foregroundStyle(.secondary)
                }

                backupCard
                offloadCard
                restoreCard
                card(language.text("AI 서버 기록", "AI server records")) { AssistantServerEraseRow(model: model, language: language) }
                card(language.text("내 데이터", "My data")) {
                    MapHomeDataControlsRow(model: model, language: language)
                    MapHomeClassificationDataRow(model: model, language: language)
                    LedgerMerchantShareRow(language: language)
                    SeasonPackUpdateRow(language: language)
                    SeasonPackCreditsRow(language: language)
                }

                if let message {
                    Text(message)
                        .font(.taptionFixed(size: TaptionType.scaled(TaptionType.snapped(12)), weight: .medium))
                        .foregroundStyle(Color.tpReferenceBlue)
                }
            }
            .padding(22)
            // 비밀번호 칸 밖의 빈 곳을 누르면 숫자 키패드를 내린다.
            .background(
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture { focusedField = nil }
            )
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Color.tpSurface)
        .task { await model.refreshBackupListings(password: listingPassword) }
        .task(id: hasDownloadingBackups) {
            guard hasDownloadingBackups else { return }
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 10_000_000_000)
                guard !Task.isCancelled, !isBusy else { continue }
                await model.refreshBackupListings(password: listingPassword)
            }
        }
        .onAppear { refreshRemembered() }
        .onChange(of: isBusy) { _, _ in refreshRemembered() }
        .onChange(of: hasPIN) { _, _ in refreshRemembered() }
        .alert(
            language.text("이 달을 불러올까요?", "Restore this month?"),
            isPresented: Binding(
                get: { restoreTarget != nil },
                set: { if !$0 { restoreTarget = nil } }
            )
        ) {
            Button(language.text("취소", "Cancel"), role: .cancel) { restoreTarget = nil }
            Button(language.text("불러오기", "Restore")) { restoreConfirmed() }
        } message: {
            Text(language.text(
                "\(restoreTarget.map(title(of:)) ?? "")의 백업을 이 기기로 가져옵니다. 이 기기에 더 새로운 기록이 있으면 그대로 유지됩니다. 위 입력란의 비밀번호는 그 백업을 만들 때 쓴 비밀번호여야 합니다.",
                "Brings the backup for \(restoreTarget.map(title(of:)) ?? "") onto this device. Newer records already on this device are kept. The password above must be the one used when that backup was made."
            ))
        }
        .alert(
            language.text("로컬 정리", "Clear from this device"),
            isPresented: $isOffloadConfirmationPresented
        ) {
            Button(language.text("취소", "Cancel"), role: .cancel) {}
            Button(language.text("정리", "Clear"), role: .destructive) { offload() }
        } message: {
            Text(language.text(
                "최근 \(security.localMonthsToKeep)개 달을 뺀 지난 달 중 백업을 다시 읽어 확인된 달만 이 기기에서 지웁니다. 지운 달은 백업 목록에서 다시 불러올 수 있습니다.",
                "Past months older than the latest \(security.localMonthsToKeep) are removed from this device only after their backup is read back and verified. You can restore them from the backup list."
            ))
        }
    }

    // MARK: 카드

    private var backupCard: some View {
        card(language.text("iCloud 백업", "iCloud Backup")) {
            Text(language.text(
                "iCloud Drive/TaptionBackup에 달마다 파일 하나로 압축·암호화해 저장합니다. 자동으로 올리지 않으며, ‘지금 백업’을 누를 때만 올립니다.",
                "Saved to iCloud Drive/TaptionBackup as one compressed, encrypted file per month. Nothing is uploaded automatically; it runs only when you tap Back up now."
            ))
            .font(.taptionFixed(size: TaptionType.scaled(TaptionType.snapped(11)), weight: .medium))
            .foregroundStyle(.secondary)
            if needsPasswordEntry {
                SecureField(language.text("비밀번호", "Password"), text: $backupPassword)
                    .keyboardType(.numberPad)
                    .focused($focusedField, equals: .backup)
                    .textContentType(.password)
                    .onChange(of: backupPassword) { _, value in
                        backupPassword = numericPIN(value)
                        let shown = backupPassword.count == securityPINDigits ? backupPassword : nil
                        Task { await model.refreshBackupListings(password: shown) }
                    }
                BackupPasswordForgotView(model: model, language: language) { backupPassword = $0 }
            }
            if let latestBackupText {
                Text(language.text(
                    "마지막 백업: \(latestBackupText)",
                    "Last backup: \(latestBackupText)"
                ))
                .font(.taptionFixed(size: TaptionType.scaled(TaptionType.snapped(11)), weight: .medium))
                .foregroundStyle(Color.tpReferenceBlue)
            }
            if case .backingUp(let completed, let total) = activity {
                ProgressView(value: Double(completed), total: Double(max(total, 1)))
                Text(language.text("백업 중 \(completed)/\(total)", "Backing up \(completed)/\(total)"))
                    .font(.taptionFixed(size: TaptionType.scaled(TaptionType.snapped(11)), weight: .medium))
                    .foregroundStyle(.secondary)
            }
            Button(language.text(isBusy ? "작업 중입니다" : "지금 백업", isBusy ? "Working" : "Back up now")) {
                let password = self.password
                Task { await model.backUpNow(password: password) }
            }
            .buttonStyle(.borderedProminent)
            .tint(Color.tpReferenceBlue)
            .disabled(!canUseBackupPassword || !model.backupDestinationAvailable)
            if let reason = backupDisabledReason {
                Text(reason)
                    .font(.taptionFixed(size: TaptionType.scaled(TaptionType.snapped(11)), weight: .medium))
                    .foregroundStyle(.secondary)
            }
            if let report = model.lastBackupReport, report.operation == .backup {
                reportView(report)
            }
        }
    }

    private var offloadCard: some View {
        card(language.text("백업 후 로컬 정리", "Clear from device after backup")) {
            Stepper(
                value: Binding(
                    get: { security.localMonthsToKeep },
                    set: { model.setLocalMonthsToKeep($0) }
                ),
                in: PlanSecurityService.localMonthsToKeepRange
            ) {
                Text(language.text(
                    "이 기기에 남길 최근 \(security.localMonthsToKeep)개 달(이번 달 포함)",
                    "Keep the latest \(security.localMonthsToKeep) months on this device (this month included)"
                ))
                .font(.taptionFixed(size: TaptionType.scaled(TaptionType.snapped(13)), weight: .medium))
            }
            Text(language.text(
                "백업을 다시 읽어 확인된 지난 달만 이 기기에서 지웁니다. 먼저 ‘지금 백업’을 해야 하며, 설정은 지우지 않습니다.",
                "Only past months whose backup was read back and verified are removed from this device. Run ‘Back up now’ first; settings are never removed."
            ))
            .font(.taptionFixed(size: TaptionType.scaled(TaptionType.snapped(11)), weight: .medium))
            .foregroundStyle(.secondary)
            if case .offloading = activity {
                ProgressView().controlSize(.small)
            }
            Button(language.text("백업 후 로컬 정리", "Clear after backup")) {
                isOffloadConfirmationPresented = true
            }
            .buttonStyle(.bordered)
            .disabled(!canUseBackupPassword || !model.backupDestinationAvailable)
            if let report = model.lastBackupReport, report.operation == .offload {
                reportView(report)
            }
        }
    }

    private var restoreCard: some View {
        card(language.text("백업 목록과 복원", "Backups and restore")) {
            Text(language.text(
                "비밀번호를 넣으면 같은 iCloud의 다른 기기에서 만든 백업까지 보입니다. 백업을 만들 때 쓴 비밀번호로 열립니다.",
                "Enter the password to see backups from every device on this iCloud account. They open with the password used when they were made."
            ))
            .font(.taptionFixed(size: TaptionType.scaled(TaptionType.snapped(11)), weight: .medium))
            .foregroundStyle(.secondary)
            if showsRestorePasswordField {
                SecureField(language.text("백업 비밀번호", "Backup password"), text: $restorePassword)
                    .keyboardType(.numberPad)
                    .focused($focusedField, equals: .restore)
                    .textContentType(.password)
                    .onChange(of: restorePassword) { _, value in
                        let digits = numericPIN(value)
                        if digits != value { restorePassword = digits }
                        guard digits.count == securityPINDigits || digits.isEmpty else { return }
                        Task { await model.refreshBackupListings(password: listingPassword) }
                    }
                BackupPasswordForgotView(model: model, language: language) { restorePassword = $0 }
            }
            if case .restoring(let name) = activity {
                ProgressView(language.text("\(name) 불러오는 중", "Restoring \(name)"))
                    .controlSize(.small)
            }
            if model.backupListings.isEmpty {
                if model.isRefreshingBackupListings {
                    ProgressView(language.text("iCloud에서 목록을 읽는 중", "Reading the list from iCloud"))
                        .controlSize(.small)
                } else {
                    Text(emptyListingText)
                        .font(.taptionFixed(size: TaptionType.scaled(TaptionType.snapped(12)), weight: .medium))
                        .foregroundStyle(.secondary)
                }
            }
            ForEach(model.backupListings) { row in
                listingRow(row)
            }
            if model.backupUnsupportedFileCount > 0 {
                Text(language.text(
                    "이전 버전에서 만든 백업 \(model.backupUnsupportedFileCount)개는 이 버전에서 열 수 없어 목록에서 뺐습니다. 파일은 그대로 있습니다.",
                    "\(model.backupUnsupportedFileCount) backups from an earlier version cannot be opened here and are not listed. The files are untouched."
                ))
                .font(.taptionFixed(size: TaptionType.scaled(TaptionType.snapped(11)), weight: .medium))
                .foregroundStyle(.secondary)
            }
            Button {
                Task { await model.refreshBackupListings(password: listingPassword) }
            } label: {
                Label(language.text("목록 새로고침", "Refresh list"), systemImage: "arrow.clockwise")
            }
            .buttonStyle(.bordered)
            .disabled(isBusy)
            if let report = model.lastBackupReport, report.operation == .restore {
                reportView(report)
            }
        }
    }

    private func listingRow(_ row: PlanBackupListingRow) -> some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title(of: row))
                    .font(.taptionFixed(size: TaptionType.scaled(TaptionType.snapped(13)), weight: .semibold))
                Text(listingDetail(row))
                    .font(.taptionFixed(size: TaptionType.scaled(TaptionType.snapped(11)), weight: .medium))
                    .foregroundStyle(.secondary)
                if row.isOffloaded {
                    Text(language.text("이 기기에서는 정리됨 · 불러올 수 있음", "Cleared from this device · can be restored"))
                        .font(.taptionFixed(size: TaptionType.scaled(TaptionType.snapped(11)), weight: .medium))
                        .foregroundStyle(Color.tpReferenceBlue)
                }
            }
            Spacer(minLength: 8)
            Button(language.text("불러오기", "Restore")) {
                guard listingPassword != nil else {
                    message = language.text(
                        "비밀번호를 먼저 입력해 주세요.",
                        "Enter your password first."
                    )
                    return
                }
                restoreTarget = row
            }
            .buttonStyle(.bordered)
            .disabled(isBusy || !row.isReadable)
        }
    }

    private func reportView(_ report: PlanBackupReport) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(report.summary)
                .font(.taptionFixed(size: TaptionType.scaled(TaptionType.snapped(12)), weight: .semibold))
                .foregroundStyle(report.succeeded ? Color.tpReferenceBlue : Color.tpReferenceRose)
            ForEach(report.items) { item in
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: icon(for: item.kind))
                        .font(.system(size: TaptionType.scaled(TaptionType.snapped(11)), weight: .semibold))
                        .foregroundStyle(item.kind == .rejected ? Color.tpReferenceRose : Color.tpReferenceBlue)
                    Text("\(item.name == "settings" ? language.text("설정", "Settings") : item.name) · \(item.detail)")
                        .font(.taptionFixed(size: TaptionType.scaled(TaptionType.snapped(11)), weight: .medium))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func icon(for kind: PlanBackupItem.Kind) -> String {
        switch kind {
        case .done: "checkmark.circle.fill"
        case .unchanged: "equal.circle.fill"
        case .rejected: "exclamationmark.triangle.fill"
        case .skipped: "minus.circle.fill"
        }
    }

    @ViewBuilder
    private func card<Content: View>(
        _ title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.taptionFixed(size: TaptionType.scaled(TaptionType.snapped(15)), weight: .semibold))
            content()
        }
        .padding(13)
        .background(
            Color.tpSurfaceBlue.opacity(0.72),
            in: RoundedRectangle(cornerRadius: TaptionCorner.medium)
        )
    }

    // MARK: 동작

    private func numericPIN(_ value: String) -> String {
        String(value.filter(\.isNumber).prefix(PlanPINVerifier.currentDigits))
    }

    private func savePIN() {
        guard pin == confirmation else {
            message = language.text("비밀번호 확인이 일치하지 않습니다.", "Passwords do not match.")
            return
        }
        perform {
            try model.configureBackupPIN(pin)
            refreshRemembered()
            focusedField = nil
            message = language.text("비밀번호를 저장했습니다.", "Password saved.")
        }
    }

    private func setAppLock(_ enabled: Bool) {
        var value = security.settings
        value.lockOnLaunch = enabled
        value.lockOnForeground = enabled
        configure(value)
    }

    private func setBiometricUnlock(_ enabled: Bool) {
        var value = security.settings
        value.biometricUnlockEnabled = enabled
        configure(value)
    }

    private func configure(_ value: PlanAppLockSettings) {
        perform {
            try model.configureAppLock(value)
            message = language.text("보안 설정을 저장했습니다.", "Security settings saved.")
        }
    }

    private func offload() {
        let password = self.password
        Task { await model.offloadLocalMonths(password: password) }
    }

    private func restoreConfirmed() {
        guard let target = restoreTarget else { return }
        restoreTarget = nil
        guard let password = listingPassword else { return }
        Task { await model.restoreBackup(target.scope, password: password) }
    }

    private func perform(_ action: () throws -> Void) {
        do {
            try action()
        } catch {
            message = error.localizedDescription
        }
    }

    // MARK: 표시 문구

    private func title(of row: PlanBackupListingRow) -> String {
        switch row.scope {
        case .settings:
            return language.text("설정", "Settings")
        case .month(let month):
            return language.text("\(month.year)년 \(month.month)월", "\(month.month)/\(month.year)")
        }
    }

    private var emptyListingText: String {
        if let error = model.backupListingError { return error }
        if listingPassword == nil {
            return language.text("비밀번호 \(securityPINDigits)자리를 넣으면 iCloud 백업이 보입니다.", "Enter your \(securityPINDigits)-digit password to see iCloud backups.")
        }
        return language.text("iCloud에 백업 파일이 없습니다.", "No backup files in iCloud.")
    }

    private func listingDetail(_ row: PlanBackupListingRow) -> String {
        let size = ByteCountFormatter.string(fromByteCount: Int64(row.size), countStyle: .file)
        switch row.state {
        case .notDownloaded:
            let status = language.text("iCloud에서 내려받는 중 · 불러오기를 눌러도 됩니다", "Downloading from iCloud · you can tap Restore")
            return row.size > 0 ? "\(size) · \(status)" : status
        case .wrongPassword:
            return language.text("\(size) · 다른 비밀번호로 만든 백업입니다. 위에 그 비밀번호를 넣어 주세요", "\(size) · made with another password. Enter that password above")
        case .locked, .unreadable:
            return language.text("\(size) · 열 수 없음(손상되었거나 충돌 버전이 있음)", "\(size) · unreadable (damaged or has conflicting versions)")
        case .ok:
            break
        }
        guard let rows = row.rowCount else { return size }
        var parts = [size, language.text("\(rows)행", "\(rows) rows")]
        if let last = row.lastDataAt {
            parts.append(language.text("마지막 기록 \(formatted(last))", "last record \(formatted(last))"))
        }
        if let created = row.createdAt {
            parts.append(language.text("백업 \(formatted(created))", "backed up \(formatted(created))"))
        }
        return parts.joined(separator: " · ")
    }

    private func formatted(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = language.locale
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }

    private var latestBackupText: String? {
        security.latestSuccessfulBackupDate.map(formatted)
    }
}

extension MapHomeSecuritySheet {
    /// 진단 로그와 어제·오늘 원본을 PostHog로 보낸다(PHG1120A01). 누를 때만, 앱이 전면일 때만 보낸다.
    @ViewBuilder
    var postHogUploadCard: some View {
        let upload = PostHogUploadModel.shared
        Text(language.text(
            "iPhone·Apple Watch 진단 로그와 직전 비정상 종료 상태를 개발자 분석 서비스(PostHog)로 보냅니다. 로그에는 좌표와 원본 센서 값이 들어가지 않습니다.",
            "Sends iPhone and Apple Watch diagnostics plus the previous unfinished session to the developer's analytics service (PostHog). Logs carry no coordinates or raw sensor values."
        ))
        .font(.taptionFixed(size: TaptionType.scaled(TaptionType.snapped(11)), weight: .medium))
        .foregroundStyle(.secondary)

        if !upload.isConfigured {
            Text(upload.notConfiguredText)
                .font(.taptionFixed(size: TaptionType.scaled(TaptionType.snapped(11)), weight: .medium))
                .foregroundStyle(.orange)
        }

        HStack(spacing: 10) {
            Button {
                Task { await upload.uploadLog(model: model) }
            } label: {
                Label(language.text("로그 업로드", "Upload logs"), systemImage: "arrow.up.doc")
                    .font(.taptionFixed(size: TaptionType.scaled(TaptionType.snapped(13)), weight: .medium))
                    .lineLimit(1)
            }
            .fixedSize()
            .buttonStyle(.bordered)
            .tint(Color.tpReferenceBlue)
            .disabled(upload.isUploading || !upload.isConfigured)
            Text(upload.logStatus)
                .font(.taptionFixed(size: TaptionType.scaled(TaptionType.snapped(11)), weight: .medium))
                .foregroundStyle(Color.tpReferenceBlue)
                .lineLimit(3)
            if upload.canRetryLog {
                Button(language.text("재시도", "Retry")) { Task { await upload.retryLog() } }
                    .buttonStyle(.bordered)
                    .disabled(upload.isUploading)
            }
        }

        Text(model.diagnosticsLatestLogSummary)
            .font(.taptionFixed(size: TaptionType.scaled(TaptionType.snapped(10.5)), weight: .medium))
            .foregroundStyle(.secondary)

        Text(language.text(
            "위치 원본(GPS·모션·기압)이 개발자 분석 서비스 PostHog로 전송됩니다.",
            "Raw location data (GPS, motion, pressure) is sent to the developer's analytics service, PostHog."
        ))
        .font(.taptionFixed(size: TaptionType.scaled(TaptionType.snapped(10.5)), weight: .medium))
        .foregroundStyle(.secondary)

        HStack(spacing: 10) {
            Button {
                if hasRawConsent { Task { await upload.uploadRaw(model: model) } } else { isRawConsentPresented = true }
            } label: {
                Label(language.text("어제·오늘 원본 업로드", "Upload raw (2 days)"), systemImage: "location.square")
                    .font(.taptionFixed(size: TaptionType.scaled(TaptionType.snapped(13)), weight: .medium))
                    .lineLimit(1)
            }
            .fixedSize()
            .buttonStyle(.bordered)
            .tint(Color.tpReferenceBlue)
            .disabled(upload.isUploading || !upload.isConfigured)
            Text(upload.rawStatus)
                .font(.taptionFixed(size: TaptionType.scaled(TaptionType.snapped(10.5)), weight: .medium))
                .foregroundStyle(Color.tpReferenceBlue)
                .lineLimit(3)
            if upload.canRetryRaw {
                Button(language.text("재시도", "Retry")) { Task { await upload.retryRaw() } }
                    .buttonStyle(.bordered)
                    .disabled(upload.isUploading)
            }
        }
        if hasRawConsent {
            Button(language.text("위치 원본 전송에 동의함 · 다시 묻기", "Raw location upload allowed · Ask again")) {
                PostHogUploadModel.shared.setRawConsent(false)
                hasRawConsent = false
            }
            .font(.taptionFixed(size: TaptionType.scaled(TaptionType.snapped(10.5)), weight: .medium))
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
        }
        Color.clear.frame(height: 0)
            .confirmationDialog(language.text("위치 원본을 보낼까요?", "Send raw location data?"), isPresented: $isRawConsentPresented, titleVisibility: .visible) {
                Button(language.text("전송", "Send")) {
                    PostHogUploadModel.shared.setRawConsent(rawConsentRemember)
                    hasRawConsent = rawConsentRemember
                    Task { await PostHogUploadModel.shared.uploadRaw(model: model) }
                }
                Button(language.text("전송 · 다시 묻지 않기", "Send · Don't ask again")) {
                    rawConsentRemember = true
                    PostHogUploadModel.shared.setRawConsent(true)
                    hasRawConsent = true
                    Task { await PostHogUploadModel.shared.uploadRaw(model: model) }
                }
                Button(language.text("취소", "Cancel"), role: .cancel) {}
            } message: {
                Text(language.text(
                    "어제·오늘 기록한 GPS 좌표와 센서 원본이 개발자 분석 서비스(PostHog)로 전송됩니다. 집·회사 주변이 드러날 수 있습니다.",
                    "Yesterday's and today's GPS coordinates and raw sensor samples go to the developer's analytics service (PostHog). They can reveal where home and work are."
                ))
            }
    }
}

/// 전체 기록 내보내기와 모든 데이터 삭제. 옛 설정 화면에만 있던 것을 데이터 보호로 옮겼다(LGC1117A01).
struct MapHomeDataControlsRow: View {
    let model: AppModel
    let language: MapHomeLanguage
    @State private var exportURL: MapHomeExportFile?
    @State private var isDeleteConfirmationPresented = false
    @State private var isDeleteBackupsConfirmationPresented = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                do {
                    exportURL = MapHomeExportFile(url: try model.exportSnapshotURL())
                } catch {
                    model.userFacingError = language.text("데이터 파일을 만들지 못했습니다.", "Couldn't create the data file.")
                }
            } label: {
                Label(language.text("내 데이터 내보내기", "Export my data"), systemImage: "square.and.arrow.up")
                    .font(.taptionFixed(size: TaptionType.scaled(TaptionType.snapped(13)), weight: .medium))
            }
            .buttonStyle(.bordered)
            .tint(Color.tpReferenceBlue)
            Text(language.text(
                "계획·실제·메모·위치 등 전체 기록을 JSON 파일 하나로 공유합니다.",
                "Shares every record, including plans, actual records, memos and locations, as one JSON file."
            ))
            .font(.taptionFixed(size: TaptionType.scaled(TaptionType.snapped(11)), weight: .medium))
            .foregroundStyle(.secondary)
            Button(language.text("모든 데이터 삭제", "Delete all data"), role: .destructive) {
                isDeleteConfirmationPresented = true
            }
            .font(.taptionFixed(size: TaptionType.scaled(TaptionType.snapped(13)), weight: .semibold))
        }
        .sheet(item: $exportURL) { file in
            MapHomeActivityShareSheet(items: [file.url])
                .onDisappear { try? FileManager.default.removeItem(at: file.url) }
        }
        .confirmationDialog(
            language.text("모든 BOKKI Plan 데이터를 삭제할까요?", "Delete all BOKKI Plan data?"),
            isPresented: $isDeleteConfirmationPresented,
            titleVisibility: .visible
        ) {
            Button(language.text("모든 데이터 삭제", "Delete all data"), role: .destructive) {
                Task { await model.deleteAllUserData() }
            }
            Button(language.text("iCloud 백업까지 모두 삭제", "Delete iCloud backups too"), role: .destructive) {
                // 첫 확인창이 닫힌 뒤에 두 번째 확인창을 띄운다.
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(400))
                    isDeleteBackupsConfirmationPresented = true
                }
            }
            Button(language.text("취소", "Cancel"), role: .cancel) {}
        } message: {
            Text(language.text(
                "계획, 실제 기록, 메모, 자동 이동 기록이 삭제됩니다. 구매 내역과 체험 사용 여부는 유지되며, 이 작업은 되돌릴 수 없습니다.",
                "Plans, actual records, memos and automatic movement records are deleted. Purchases and trial status are kept. This cannot be undone."
            )) + Text(" ") + Text(language.text(
                // 대표 결정 2026-11-24(ASR1124A02): 내가 만든 공유 방은 지우고 들어간 방은 나간다.
                "내가 만든 공유 여행 방은 동행에게서도 사라지고, 들어간 방에서는 나갑니다.",
                "Shared trip rooms you created end for everyone, and you leave rooms you joined."
            ))
        }
        .confirmationDialog(
            language.text("iCloud 백업도 영구 삭제할까요?", "Permanently delete the iCloud backups too?"),
            isPresented: $isDeleteBackupsConfirmationPresented,
            titleVisibility: .visible
        ) {
            Button(language.text("기기 데이터와 iCloud 백업 영구 삭제", "Permanently delete device data and backups"), role: .destructive) {
                Task { await model.deleteAllUserData(includingBackups: true) }
            }
            Button(language.text("취소", "Cancel"), role: .cancel) {}
        } message: {
            Text(language.text(
                "이 기기의 모든 기록과 iCloud Drive의 BOKKI Plan 백업 파일이 모두 삭제됩니다. 백업을 지우면 복원할 방법이 없으며, 이 작업은 되돌릴 수 없습니다.",
                "All records on this device and every BOKKI Plan backup file in iCloud Drive will be deleted. Once the backups are gone they cannot be restored, and this cannot be undone."
            ))
        }
    }
}

private struct MapHomeExportFile: Identifiable {
    let id = UUID()
    let url: URL
}

private struct MapHomeActivityShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

struct MapHomeLocationSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var model: AppModel
    let destination: MapHomeLocationDestination
    let language: MapHomeLanguage
    let onSaved: () -> Void
    @State private var showsDeleteConfirmation = false
    @State private var floor = 1

    private var place: FrequentPlace? {
        guard let kind = destination.placeKind else { return nil }
        return model.settings.frequentPlaces.first { $0.kind == kind }
    }

    private var hasCurrentLocation: Bool {
        model.latestSensorReading?.point != nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                MapHomeLocationThumbnail(destination: destination)
                VStack(alignment: .leading, spacing: 3) {
                    Text(
                        language.runtimeText(destination.koreanName, destination.englishName)
                            + language.text(" 위치 설정", " location")
                    )
                        .font(.taptionFixed(size: TaptionType.scaled(TaptionType.snapped(20)), weight: .bold))
                    if let place, place.point != nil {
                        Text(
                            language.text("현재 저장 상태", "Saved")
                                + " · "
                                + language.runtimeText(FloorLabel.korean(place.floor ?? 1), FloorLabel.english(place.floor ?? 1))
                        )
                            .font(.taptionFixed(size: TaptionType.scaled(TaptionType.snapped(12)), weight: .medium))
                            .foregroundStyle(.secondary)
                    } else {
                        Text(
                            language.text(
                                "현재 위치를 기준으로 저장할 수 있습니다",
                                "Save this place from your current location"
                            )
                        )
                            .font(.taptionFixed(size: TaptionType.scaled(TaptionType.snapped(12)), weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
            }

            MapHomePlacePinPicker(
                point: place?.point,
                fallback: model.latestSensorReading?.point,
                tint: destination.tint,
                language: language,
                height: nil
            ) { coordinate in
                guard let place else { return }
                model.setFrequentPlaceLocation(place.id, latitude: coordinate.latitude, longitude: coordinate.longitude, floor: floor)
                onSaved()
                dismiss()
            }

            Text(
                hasCurrentLocation
                    ? language.text(
                        "현재 위치를 이 장소의 기준 위치로 저장합니다. 좌표는 화면에 표시하지 않습니다.",
                        "Save the current location as this place. Coordinates are not shown."
                    )
                    : language.text(
                        "현재 위치를 받는 중입니다. 위치 기록이 잡히면 저장할 수 있습니다.",
                        "Waiting for location. Save becomes available when a location is recorded."
                    )
            )
                .font(.taptionFixed(size: TaptionType.scaled(TaptionType.snapped(13)), weight: .medium))
                .foregroundStyle(.secondary)

            Stepper(value: $floor, in: FloorCalibrationPrompt.range) {
                HStack {
                    Text(language.text("저장할 층수", "Floor to save"))
                    Spacer()
                    Text(language.runtimeText(FloorLabel.korean(floor), FloorLabel.english(floor)))
                        .fontWeight(.bold)
                        .foregroundStyle(destination.tint)
                }
            }
            .tint(destination.tint)

            // 위치는 그대로 두고 층수만 저장한다. 시트 밖을 누르면 바꾼 층수는 저장되지 않는다.
            Button {
                guard let place else { return }
                model.saveFrequentPlaceFloorAndHeight(place.id, floor: floor)
                onSaved()
                dismiss()
            } label: {
                Text(language.text("층수 저장", "Save floor"))
                    .font(.taptionFixed(size: TaptionType.scaled(TaptionType.snapped(15)), weight: .semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 11)
                    .foregroundStyle(destination.tint)
                    .background(destination.tint.opacity(0.12), in: RoundedRectangle(cornerRadius: TaptionCorner.medium))
            }
            .buttonStyle(.plain)
            // 같은 층이어도 그 자리에 있으면 높이를 다시 잴 수 있다.
            .disabled(place?.point == nil || (floor == place?.floor && !(place.map { PlaceHeightCapture.isInside($0, reading: model.latestSensorReading) } ?? false)))
            .opacity(place?.point == nil || (floor == place?.floor && !(place.map { PlaceHeightCapture.isInside($0, reading: model.latestSensorReading) } ?? false)) ? 0.46 : 1)

            Button {
                guard let place else { return }
                model.setFrequentPlaceToCurrentLocation(place.id, floor: floor)
                onSaved()
                dismiss()
            } label: {
                Label(
                    place?.point == nil
                        ? language.text("현재 위치로 저장", "Save current location")
                        : language.text("현재 위치로 다시 저장", "Update current location"),
                    systemImage: "location.fill"
                )
                .font(.taptionFixed(size: TaptionType.scaled(TaptionType.snapped(15)), weight: .semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .foregroundStyle(.white)
                .background(destination.tint, in: RoundedRectangle(cornerRadius: TaptionCorner.medium))
            }
            .buttonStyle(.plain)
            .disabled(place == nil || !hasCurrentLocation)
            .opacity(place == nil || !hasCurrentLocation ? 0.46 : 1)

            Button(role: .destructive) {
                showsDeleteConfirmation = true
            } label: {
                Label(
                    language.text("저장된 위치 삭제", "Delete saved location"),
                    systemImage: "trash"
                )
                .font(.taptionFixed(size: TaptionType.scaled(TaptionType.snapped(14)), weight: .medium))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 11)
                .foregroundStyle(Color.red)
                .background(
                    Color.red.opacity(0.08),
                    in: RoundedRectangle(cornerRadius: TaptionCorner.medium)
                )
            }
            .buttonStyle(.plain)
            .disabled(place?.point == nil)
            .opacity(place?.point == nil ? 0.38 : 1)
        }
        .padding(22)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .presentationBackground(Color.tpSurface)
        .onAppear {
            floor = place?.floor ?? 1
        }
        .confirmationDialog(
            language.text(
                "저장된 위치를 삭제할까요?",
                "Delete the saved location?"
            ),
            isPresented: $showsDeleteConfirmation,
            titleVisibility: .visible
        ) {
            Button(
                language.text("저장된 위치 삭제", "Delete saved location"),
                role: .destructive
            ) {
                guard let place else { return }
                model.clearFrequentPlaceLocation(place.id)
                onSaved()
                dismiss()
            }
            Button(language.text("취소", "Cancel"), role: .cancel) {}
        }
    }
}
