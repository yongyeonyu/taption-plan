import SwiftUI

/// 설명 단계의 줄. 그림의 번호와 맞춘다.
struct FirstRunGuideRow: Equatable {
    let icon: String
    let title: String
    let detail: String
}

/// 튜토리얼 설명 문구. 앱에서 실제로 누르는 곳의 이름을 그대로 쓴다(FRT1104A01).
enum FirstRunGuideCatalog {
    static func isGuide(_ step: FirstRunTutorialStep) -> Bool {
        switch step {
        case .map, .playback, .sidebarCalendar, .clipEditor, .memos, .summary: true
        default: false
        }
    }

    static func rows(for step: FirstRunTutorialStep, language: MapHomeLanguage) -> [FirstRunGuideRow] {
        func row(_ icon: String, _ koTitle: String, _ enTitle: String, _ ko: String, _ en: String) -> FirstRunGuideRow {
            FirstRunGuideRow(icon: icon, title: language.runtimeText(koTitle, enTitle), detail: language.runtimeText(ko, en))
        }
        switch step {
        case .map:
            return [
                row("hand.draw", "움직이기", "Move", "한 손가락으로 끌어 옮기고, 두 손가락을 벌려 확대합니다.", "Drag with one finger. Spread two fingers to zoom."),
                row("location.fill", "현재 위치", "Location", "아래 막대의 현재 위치를 누르면 오늘, 지금 있는 곳으로 돌아옵니다.", "Tap Location in the bottom bar to return to today and where you are."),
                row("calendar.day.timeline.right", "다른 날", "Other days", "오른쪽 위 날짜를 누르면 날짜 줄이 펼쳐집니다. 밀어서 날을 옮깁니다.", "Tap the date at the top right to open the date strip, then swipe."),
                row("pawprint.fill", "기록 읽기", "Reading it", "선과 발자국은 지나온 길, 아이콘은 등록한 곳입니다.", "Lines and footprints show where you went. Icons mark saved places."),
                row("square.3.layers.3d", "표시 바꾸기", "Display", "지도 스타일과 보이는 항목은 메뉴 > 표시에서 고릅니다.", "Choose map style and what's shown in Menu > Display."),
            ]
        case .playback:
            return [
                row("play.fill", "재생", "Play", "고양이가 그날의 길을 따라갑니다. 같은 자리의 멈춤으로 세웁니다.", "The cat follows your day. Tap Pause in the same spot to stop."),
                row("record.circle", "녹화", "Record", "영상에 넣을 항목을 고르고 ‘녹화하며 재생’을 누릅니다.", "Choose what to include, then tap ‘Record and play’."),
                row("film", "영상 만들기", "Render", "‘끊김 없는 영상 만들기’는 몇 분 걸리지만 끊기지 않습니다.", "‘Render smooth video’ takes a few minutes but never stutters."),
                row("photo.on.rectangle", "저장", "Save", "사진 권한을 허용하면 사진 앱에 저장됩니다.", "With Photos access, videos are saved to Photos."),
            ]
        case .sidebarCalendar:
            return [
                row("chevron.down", "펼치고 접기", "Show and hide", "오른쪽 위 날짜 아래 화살표로 펼치고, 막대 맨 위 화살표로 접습니다.", "Use the arrow under the date to show it and the arrow on top to hide it."),
                row("hand.draw", "시각 고르기", "Pick a time", "막대 오른쪽 가장자리를 위아래로 끌면 그 시각의 하루가 보입니다.", "Drag along the bar's right edge to see that moment."),
                row("paintpalette", "색 읽기", "Colors", "색은 업무·공부·이동처럼 그 시간에 한 일입니다.", "Colors show what you did, like work, study, or travel."),
                row("calendar", "달력", "Calendar", "아래 막대의 달력에서 지난 날을 찾아 고릅니다.", "Find and pick past days with Calendar in the bottom bar."),
            ]
        case .clipEditor:
            return [
                row("pencil", "여는 법", "Open", "시간 막대 아래 연필을 누르거나 막대를 두 번 누릅니다.", "Tap the pencil under the time bar, or double-tap the bar."),
                row("arrow.up.and.down", "옮기고 자르기", "Move and trim", "클립을 끌어 옮기고, 양 끝을 잡아 길이를 줄입니다.", "Drag a clip to move it. Drag its ends to trim."),
                row("scissors", "가르기", "Split", "재생 헤드 자리에서 클립을 둘로 나눕니다.", "Split a clip at the playhead."),
                row("rectangle.stack", "전체 덮기", "Overwrite all", "나뉜 클립을 한 번에 같은 분류로 바꿉니다.", "Change split clips to one category at once."),
            ]
        case .memos:
            return [
                row("sparkles", "메모", "Memo", "아래 막대의 AI를 길게 누르면 지금 시각과 위치로 메모가 생깁니다.", "Long-press AI in the bottom bar to add one at this time and place."),
                row("hand.tap", "지도 메모", "Map memo", "지도를 길게 누르고 ‘위치 메모 추가’를 고르면 그 자리에 붙습니다.", "Long-press the map and choose ‘Add location memo’ to pin it there."),
                row("note.text", "모아 보기", "Browse", "왼쪽 위 메모 단추와 사이드바에서 봅니다.", "Find them with the memo button at the top left and in the sidebar."),
                row("eye", "표시 고르기", "Show or hide", "메뉴 > 표시 > 메모 표시에서 고릅니다.", "Choose in Menu > Display > Show memos."),
            ]
        case .summary:
            return [
                row("house.fill", "하루 요약", "Day summary", "아래 막대의 집이나 지도의 집 그림을 누르면 열립니다.", "Tap Home in the bottom bar or the home on the map."),
                row("checkmark.seal", "연속 달성", "Streak", "‘미확인’ 없이 기록을 채운 날이 달성입니다.", "A day counts when its records have no ‘unconfirmed’ time left."),
                row("gift", "주간 보상", "Weekly reward", "7일 연속이면 진화를 하나 고르고, 모자·목도리·리본을 모읍니다.", "Every 7 days in a row, choose an evolution and collect hats, scarves, and ribbons."),
            ]
        default:
            return []
        }
    }
}

// MARK: - 첫 화면

/// Studio 첫 화면처럼 이름, 한 줄 설명, 두 갈래로 끝낸다. 두 갈래 단추는 튜토리얼 아래쪽에 있다.
struct FirstRunWelcomePage: View {
    let language: MapHomeLanguage

    private var chapters: [(icon: String, title: String, detail: String)] {
        [
            ("checklist", language.text("먼저 설정", "Set up first"), language.text("권한, 하루 카드, 집과 회사, 연봉, 고양이, AI 연결", "Permissions, day card, home and work, salary, your cat, AI connection")),
            ("map", language.text("화면 익히기", "Learn the screen"), language.text("지도, 재생, 사이드바, 편집, 메모, 집 성장", "Map, playback, sidebar, editing, memos, home growth")),
            ("lock.shield", language.text("연결과 보호", "Connect and protect"), language.text("캘린더, 백업 비밀번호", "Calendars, backup password")),
        ]
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                FirstRunMascot(scene: .groom, size: 120)
                    .frame(maxWidth: .infinity)
                Text("BOKKI Plan")
                    .font(.tp(30, TaptionWeight.heading))
                    .foregroundStyle(Color.tpInk)
                    .accessibilityAddTraits(.isHeader)
                Text(language.text("하루가 지도 위에 저절로 기록됩니다. 무엇부터 하면 되는지 차례로 알려 드릴게요.", "Your day records itself on a map. Here's what to do first, one step at a time."))
                    .font(.taptionFixed(size: TaptionType.scaled(TaptionType.body), weight: .medium))
                    .foregroundStyle(Color.tpSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(chapters, id: \.title) { chapter in
                        FirstRunRowView(badge: .icon(chapter.icon), title: chapter.title, detail: chapter.detail)
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.tpSurface, in: RoundedRectangle(cornerRadius: TaptionCorner.medium, style: .continuous))
                Text(language.text("언제든 건너뛸 수 있습니다. 메뉴 > 설정에서 다시 볼 수 있습니다.", "Skip anytime. Watch it again in Menu > Settings."))
                    .font(.taptionFixed(size: TaptionType.scaled(TaptionType.label), weight: .medium))
                    .foregroundStyle(Color.tpSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(18)
        }
    }
}

// MARK: - 공통 줄

struct FirstRunRowView: View {
    enum Badge {
        case icon(String)
        case number(Int)
    }

    let badge: Badge
    let title: String
    let detail: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Group {
                switch badge {
                case .icon(let name):
                    Image(systemName: name)
                        .font(.system(size: TaptionType.scaled(TaptionType.bodyStrong), weight: .semibold))
                        .foregroundStyle(Color.tpAccent)
                case .number(let number):
                    FirstRunNumberBadge(number: number)
                }
            }
            .frame(width: 28, height: 28)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.taptionFixed(size: TaptionType.scaled(TaptionType.bodyStrong), weight: .bold))
                    .foregroundStyle(Color.tpInk)
                Text(detail)
                    .font(.taptionFixed(size: TaptionType.scaled(TaptionType.body), weight: .medium))
                    .foregroundStyle(Color.tpSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct FirstRunNumberBadge: View {
    let number: Int

    var body: some View {
        Text("\(number)")
            .font(.taptionFixed(size: TaptionType.scaled(TaptionType.caption), weight: .bold))
            .foregroundStyle(.white)
            .frame(width: 22, height: 22)
            .background(Color.tpAccent, in: Circle())
    }
}

// MARK: - 설명 단계

struct FirstRunGuidePage: View {
    let step: FirstRunTutorialStep
    let date: Date
    let language: MapHomeLanguage

    @State private var activeIndex = 0
    @State private var cycleRevision = 0

    private var cues: [FirstRunGuideCue] { FirstRunGuideCue.cues(for: step) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                if cues.indices.contains(activeIndex) {
                    let cue = cues[activeIndex]
                    FirstRunGuideStage(step: step, cue: cue, date: date, language: language)
                        .frame(maxWidth: .infinity)
                        .padding(14)
                        .background(Color.tpSurface, in: RoundedRectangle(cornerRadius: TaptionCorner.medium, style: .continuous))
                        .padding(.bottom, 8)
                        .accessibilityHidden(true)
                }
                ForEach(Array(FirstRunGuideCatalog.rows(for: step, language: language).enumerated()), id: \.offset) { offset, row in
                    Button {
                        activeIndex = offset
                        cycleRevision += 1
                    } label: {
                        FirstRunRowView(badge: .number(offset + 1), title: row.title, detail: row.detail)
                            .padding(8)
                            .background(
                                offset == activeIndex ? Color.tpAccent.opacity(0.14) : .clear,
                                in: RoundedRectangle(cornerRadius: TaptionCorner.medium, style: .continuous)
                            )
                            .opacity(offset == activeIndex ? 1 : 0.55)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("firstRunGuideRow.\(offset)")
                    .accessibilityAddTraits(offset == activeIndex ? .isSelected : [])
                }
            }
            .padding(18)
        }
        .task(id: cycleRevision) { await runCycle() }
    }

    /// 번호 순서대로 한 줄씩 밝히고, 끝나면 처음으로 돌아간다. 줄을 누르면 거기서 이어 간다.
    private func runCycle() async {
        let cues = cues
        guard !cues.isEmpty else { return }
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(cues[activeIndex].seconds))
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 0.25)) {
                activeIndex = (activeIndex + 1) % cues.count
            }
        }
    }
}

// MARK: - 하루 카드 시각

/// 메뉴 > 알림의 하루 카드 알림 시각과 같은 값을 고른다(FRT1105A02).
struct FirstRunDayCardTimePage: View {
    @Bindable var model: AppModel
    let language: MapHomeLanguage

    @AppStorage(MapHomeAlarmSettings.dailyCardHourKey) private var cardHour = 8
    @AppStorage(MapHomeAlarmSettings.dailyCardMinuteKey) private var cardMinute = 0

    private var time: Binding<Date> {
        Binding(
            get: { Calendar.current.date(bySettingHour: cardHour, minute: cardMinute, second: 0, of: .now) ?? .now },
            set: { date in
                let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
                cardHour = parts.hour ?? 8
                cardMinute = parts.minute ?? 0
                Task { await MapHomeAlarmCenter.shared.syncDailyCardSchedule(language: language) }
            }
        )
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                DatePicker(language.text("하루 카드 알림 시각", "Day card time"), selection: time, displayedComponents: .hourAndMinute)
                    .datePickerStyle(.wheel)
                    .labelsHidden()
                    .frame(maxWidth: .infinity)
                    .background(Color.tpSurface, in: RoundedRectangle(cornerRadius: TaptionCorner.medium, style: .continuous))
                    .accessibilityIdentifier("firstRunDayCardTime")
                if model.permissionState(for: .notifications) == .denied {
                    Button {
                        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                    } label: {
                        Label(language.text("알림 권한이 꺼져 있어요 · 설정 열기", "Notifications are off · Open Settings"), systemImage: "bell.slash")
                            .font(.taptionFixed(size: TaptionType.scaled(TaptionType.label), weight: .semibold))
                            .foregroundStyle(Color.tpHoliday)
                    }
                    .buttonStyle(.plain)
                }
                FirstRunRowView(
                    badge: .icon("slider.horizontal.3"),
                    title: language.text("나중에 바꾸기", "Change later"),
                    detail: language.text("메뉴 > 알림에서 바꿉니다.", "Change it in Menu > Alerts.")
                )
            }
            .padding(18)
        }
    }
}

// MARK: - 고양이

/// Watch 앱은 iPhone 앱에 함께 들어 있어, iPhone의 Watch 앱에서 설치한다. 앱이 대신 설치할 수는 없다.
struct FirstRunAppleWatchPage: View {
    @Bindable var model: AppModel
    let language: MapHomeLanguage

    @Environment(\.scenePhase) private var scenePhase
    @State private var hasWatchAnswer: Bool?
    @State private var wantsInstall = false
    @State private var couldNotOpenWatchApp = false

    /// 메뉴·업데이트 안내에서 열면 이미 Watch가 있는 것이므로 묻지 않는다.
    init(model: AppModel, language: MapHomeLanguage, startsAnswered: Bool = false) {
        self.model = model
        self.language = language
        _hasWatchAnswer = State(initialValue: startsAnswered ? true : nil)
    }

    private var stage: FirstRunWatchStage {
        FirstRunWatchStage.make(state: model.appleWatchConnectionState, hasWatchAnswer: hasWatchAnswer, wantsInstall: wantsInstall)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                switch stage {
                case .ask: askContent
                case .skipped: note("applewatch.slash", language.text("Apple Watch 없이 진행합니다", "Continuing without Apple Watch"), language.text("iPhone만으로도 하루는 기록됩니다. 나중에 Watch가 생기면 메뉴 > Apple Watch 데이터에서 확인할 수 있습니다.", "Your day is still recorded with just iPhone. If you get a Watch later, check Menu > Apple Watch data."))
                case .unavailable: note("applewatch.slash", language.text("이 기기에서는 쓸 수 없습니다", "Not available on this device"), language.text("Apple Watch는 iPhone과 페어링해야 합니다. 다음으로 넘어가세요.", "Apple Watch needs to be paired with iPhone. Continue to the next step."))
                case .notPaired: notPairedContent
                case .explain: explainContent
                case .installing: installingContent
                case .installed: installedContent
                }
            }
            .padding(18)
        }
        .onAppear { model.refreshAppleWatchConnectionState() }
        // 한 번 안내했으면 업데이트 안내를 다시 띄우지 않는다.
        .onDisappear { model.dismissAppleWatchPrompt(.installInvitation) }
        // Watch 앱에서 돌아오면 설치 여부를 다시 읽는다. 앞에 있는 동안의 변화는 WCSession이 알려 준다.
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { model.refreshAppleWatchConnectionState() }
        }
    }

    private var askContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(language.text("Apple Watch가 있나요?", "Do you have an Apple Watch?"))
                .font(.tp(17, TaptionWeight.heading))
                .foregroundStyle(Color.tpInk)
            actionButton(language.text("있어요", "Yes"), identifier: "firstRunWatchYes") { hasWatchAnswer = true }
            actionButton(language.text("없어요", "No"), identifier: "firstRunWatchNo", isPrimary: false) { hasWatchAnswer = false }
        }
    }

    @ViewBuilder
    private var dataRows: some View {
        FirstRunRowView(
            badge: .icon("figure.walk"),
            title: language.text("받는 정보", "What it receives"),
            detail: language.text("Watch의 움직임 기록을 받고, 건강 앱의 심박·걸음·운동·수면 기록을 함께 읽습니다.", "Motion from your Watch, plus heart rate, steps, workouts, and sleep from the Health app.")
        )
        FirstRunRowView(
            badge: .icon("sparkles"),
            title: language.text("하는 일", "What it does"),
            detail: language.text("걷기·이동·운동·수면을 더 정확히 구분합니다.", "Tells walking, travel, workouts, and sleep apart more accurately.")
        )
        FirstRunRowView(
            badge: .icon("applewatch"),
            title: language.text("손목에서 보기", "On your wrist"),
            detail: language.text("지금 활동, 오늘 요약, 다음 일정을 보고 활동을 확인·수정합니다. 시계 페이스에도 놓을 수 있습니다.", "See your current activity, today's summary, and next plan, confirm or fix activities, and add it to your watch face.")
        )
        FirstRunRowView(
            badge: .icon("battery.100percent"),
            title: language.text("배터리", "Battery"),
            detail: language.text("평소에는 저전력으로 모으고, 운동을 측정할 때만 더 자주 확인합니다.", "Collects in low-power mode, and checks more often only while measuring a workout.")
        )
    }

    @ViewBuilder
    private var explainContent: some View {
        dataRows
        actionButton(language.text("설치하기", "Install"), identifier: "firstRunWatchInstall") {
            wantsInstall = true
            openWatchApp()
        }
        actionButton(language.text("나중에", "Later"), identifier: "firstRunWatchLater", isPrimary: false) { hasWatchAnswer = false }
    }

    @ViewBuilder
    private var installingContent: some View {
        HStack(spacing: 10) {
            ProgressView()
            Text(language.text("설치를 기다리는 중입니다", "Waiting for installation"))
                .font(.tp(15, .semibold))
                .foregroundStyle(Color.tpInk)
        }
        FirstRunRowView(
            badge: .icon("applewatch"),
            title: language.text("iPhone의 Watch 앱에서", "In iPhone's Watch app"),
            detail: language.text("나의 시계 > 사용 가능한 앱에서 BOKKI Plan 옆의 설치를 누르세요. 설치되면 여기에 바로 표시됩니다.", "Go to My Watch > Available Apps and tap Install next to BOKKI Plan. It shows here as soon as it's installed.")
        )
        if couldNotOpenWatchApp {
            Text(language.text("Watch 앱을 열지 못했습니다. iPhone에서 Watch 앱을 직접 열어 주세요.", "Couldn't open the Watch app. Open it on your iPhone."))
                .font(.tp(13, .medium))
                .foregroundStyle(Color.tpSecondary)
        }
        actionButton(language.text("Watch 앱 다시 열기", "Open Watch app again"), identifier: "firstRunWatchOpen", isPrimary: false, action: openWatchApp)
    }

    @ViewBuilder
    private var installedContent: some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(Color.tpAccent)
                .accessibilityHidden(true)
            Text(language.text("설치가 확인됐습니다", "Installation confirmed"))
                .font(.tp(15, .semibold))
                .foregroundStyle(Color.tpInk)
        }
        .accessibilityIdentifier("firstRunWatchInstalled")
        dataRows
    }

    @ViewBuilder
    private var notPairedContent: some View {
        note("applewatch", language.text("페어링된 Watch를 찾지 못했습니다", "No paired Watch found"), language.text("iPhone의 Watch 앱에서 먼저 페어링하세요. 지금 하지 않아도 앱은 그대로 쓸 수 있습니다.", "Pair it in iPhone's Watch app first. You can keep using the app without it."))
        actionButton(language.text("Watch 앱 열기", "Open Watch app"), identifier: "firstRunWatchOpen", action: openWatchApp)
        actionButton(language.text("나중에", "Later"), identifier: "firstRunWatchLater", isPrimary: false) { hasWatchAnswer = false }
    }

    private func note(_ icon: String, _ title: String, _ detail: String) -> some View {
        FirstRunRowView(badge: .icon(icon), title: title, detail: detail)
    }

    private func actionButton(_ title: String, identifier: String, isPrimary: Bool = true, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.tp(15, .semibold))
                .frame(maxWidth: .infinity, minHeight: 46)
                .foregroundStyle(isPrimary ? Color.white : Color.tpInk)
                .background(isPrimary ? Color.tpAccent : Color.tpSurface, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(identifier)
    }

    private func openWatchApp() {
        guard let url = AppleWatchLink.watchAppURL else { return }
        UIApplication.shared.open(url) { opened in
            couldNotOpenWatchApp = !opened
        }
    }
}

/// 튜토리얼을 지난 사용자에게 같은 설치 안내를 보여 준다.
struct AppleWatchInstallSheet: View {
    @Bindable var model: AppModel
    let language: MapHomeLanguage
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            FirstRunAppleWatchPage(model: model, language: language, startsAnswered: true)
                .navigationTitle("Apple Watch")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(language.text("닫기", "Close")) { dismiss() }
                    }
                }
                .background(Color.tpBackground)
        }
    }
}

struct FirstRunCatPage: View {
    @Bindable var model: AppModel
    let language: MapHomeLanguage

    private var cats: [(coat: CatCoat, name: String, caption: String)] {
        [
            (.white, language.text("화랑이", "Hwarang"), language.text("수컷 · 흰 털 · 파란 눈", "Male · white · blue eyes")),
            (.calico, language.text("춘향이", "Chunhyang"), language.text("암컷 · 삼색 털 · 호박색 눈", "Female · calico · amber eyes")),
            (.mackerel, language.text("윤복이", "Yunbok"), language.text("암컷 · 줄무늬 · 흰 가슴과 양말", "Female · tabby · white chest and socks")),
        ]
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(cats, id: \.coat) { cat in
                    Button { model.selectCatCoat(cat.coat) } label: {
                        HStack(spacing: 12) {
                            CatFaceView(coat: cat.coat)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(cat.name)
                                    .font(.taptionFixed(size: TaptionType.scaled(TaptionType.bodyStrong), weight: .bold))
                                    .foregroundStyle(Color.tpInk)
                                Text(cat.caption)
                                    .font(.taptionFixed(size: TaptionType.scaled(TaptionType.label), weight: .medium))
                                    .foregroundStyle(Color.tpSecondary)
                            }
                            Spacer(minLength: 0)
                            if model.selectedCatCoat == cat.coat {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(Color.tpAccent)
                                    .accessibilityHidden(true)
                            }
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.tpSurface, in: RoundedRectangle(cornerRadius: TaptionCorner.medium, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: TaptionCorner.medium, style: .continuous)
                                .stroke(model.selectedCatCoat == cat.coat ? Color.tpAccent : Color.clear, lineWidth: 1.5)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(model.selectedCatCoat == cat.coat ? .isSelected : [])
                    .accessibilityIdentifier("firstRunCat.\(cat.name)")
                }
                FirstRunRowView(
                    badge: .icon("line.3.horizontal"),
                    title: language.text("나중에 바꾸기", "Change later"),
                    detail: language.text("메뉴를 열고 ‘오늘 하루’ 옆 고양이를 누릅니다.", "Open Menu and tap the cat next to ‘Today’.")
                )
                .padding(.top, 4)
            }
            .padding(18)
        }
    }
}

// MARK: - 캘린더 연결

struct FirstRunCalendarPage: View {
    @Bindable var model: AppModel
    let language: MapHomeLanguage

    @State private var isGoogleConnected = GoogleCalendarAccount.shared.isConnected
    @State private var isConnecting = false
    @State private var googleMessage: String?

    private var deviceState: PermissionState { model.permissionState(for: .calendar) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                card(
                    icon: "calendar",
                    title: language.text("아이폰 캘린더", "iPhone Calendar"),
                    detail: language.text("캘린더 앱에 추가한 Apple·Google·Naver 일정을 봅니다.", "See Apple, Google, and Naver events added to the Calendar app."),
                    state: FirstRunTutorialPolicy.permissionLabel(.calendar, state: deviceState, isLocationAlways: false, language: language)
                ) {
                    if deviceState == .notDetermined {
                        Button(language.text("허용하기", "Allow")) {
                            Task {
                                _ = await model.requestCalendar()
                                model.clearError()
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(Color.tpPrimaryFill)
                        .disabled(model.isRequestingPermission)
                        .accessibilityIdentifier("firstRunCalendarAllow")
                    } else if deviceState == .denied {
                        Button(language.text("iOS 설정에서 바꾸기", "Change in iOS Settings")) {
                            if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                        }
                    }
                }

                card(
                    icon: "globe",
                    title: language.text("구글 계정 직접 연결", "Connect Google directly"),
                    detail: language.text("구글 로그인으로 Google Calendar를 바로 읽습니다. 캘린더 앱에 넣지 않아도 됩니다.", "Sign in to read Google Calendar directly, without adding it to the Calendar app."),
                    state: isGoogleConnected ? language.text("연결됨", "Connected") : language.text("연결 안 함", "Not connected")
                ) {
                    if !isGoogleConnected {
                        Button(language.text("구글 연결", "Connect Google")) { connectGoogle() }
                            .buttonStyle(.bordered)
                            .tint(Color.tpAccent)
                            .disabled(isConnecting)
                            .accessibilityIdentifier("firstRunGoogleConnect")
                    }
                    if let googleMessage {
                        Text(googleMessage)
                            .font(.taptionFixed(size: TaptionType.scaled(TaptionType.label), weight: .semibold))
                            .foregroundStyle(Color.tpReferenceRose)
                    }
                }

                FirstRunRowView(
                    badge: .icon("arrow.up.left"),
                    title: language.text("일정 보는 곳", "Where to see events"),
                    detail: language.text("지도 왼쪽 위 구글 단추와 시간 막대에 나타납니다.", "Events appear under the Google button at the top left and on the time bar.")
                )
                .padding(.top, 4)
            }
            .padding(18)
        }
    }

    private func card<Content: View>(
        icon: String,
        title: String,
        detail: String,
        state: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Label(title, systemImage: icon)
                    .font(.taptionFixed(size: TaptionType.scaled(TaptionType.bodyStrong), weight: .bold))
                    .foregroundStyle(Color.tpInk)
                Spacer(minLength: 0)
                Text(state)
                    .font(.taptionFixed(size: TaptionType.scaled(TaptionType.label), weight: .semibold))
                    .foregroundStyle(Color.tpSecondary)
            }
            Text(detail)
                .font(.taptionFixed(size: TaptionType.scaled(TaptionType.body), weight: .medium))
                .foregroundStyle(Color.tpSecondary)
                .fixedSize(horizontal: false, vertical: true)
            content()
                .font(.taptionFixed(size: TaptionType.scaled(TaptionType.body), weight: .semibold))
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.tpSurface, in: RoundedRectangle(cornerRadius: TaptionCorner.medium, style: .continuous))
    }

    private func connectGoogle() {
        isConnecting = true
        googleMessage = nil
        Task { @MainActor in
            defer { isConnecting = false }
            do {
                try await GoogleCalendarAccount.shared.connect()
            } catch GoogleCalendarError.cancelled {
                // 사용자가 로그인 창을 닫은 경우는 알리지 않는다.
            } catch {
                googleMessage = error.localizedDescription
            }
            isGoogleConnected = GoogleCalendarAccount.shared.isConnected
        }
    }
}

// MARK: - 마무리

/// 지금 실제 상태와, 나중에 바꾸는 곳을 보여 준다. 설정하지 않은 것을 끝난 것처럼 말하지 않는다.
struct FirstRunFinishPage: View {
    @Bindable var model: AppModel
    let language: MapHomeLanguage

    @AppStorage(MapHomeSalaryPolicy.annualKey) private var annualPay = 0.0
    @AppStorage(MapHomeSalaryPolicy.monthlyPayKey) private var monthlyPay = 0.0
    @AppStorage(MapHomeSalaryPolicy.isHourlyKey) private var isHourly = false
    @AppStorage(MapHomeSalaryPolicy.hourlyKey) private var hourlyPay = 0.0

    private struct Status: Identifiable {
        let title: String
        let state: String
        let isDone: Bool
        let place: String
        var id: String { title }
    }

    private func hasPlace(_ kind: FrequentPlaceKind) -> Bool {
        model.settings.frequentPlaces.contains { $0.kind == kind && $0.point != nil }
    }

    private func placeStatus(_ title: String, _ kind: FrequentPlaceKind) -> Status {
        let isDone = hasPlace(kind)
        return Status(
            title: title,
            state: isDone ? language.text("저장됨", "Saved") : language.text("아직 없음", "Not yet"),
            isDone: isDone,
            place: language.text("메뉴 > 위치", "Menu > Location")
        )
    }

    private var statuses: [Status] {
        let locationState = model.permissionState(for: .location)
        let calendarState = model.permissionState(for: .calendar)
        let hasSalary = isHourly ? hourlyPay > 0 : annualPay > 0 || monthlyPay > 0
        let isDefaultPIN = model.securityStatus.hasPIN && model.rememberedBackupPassword == FirstRunTutorialPolicy.defaultPIN
        let isCalendarLinked = calendarState.isGranted || GoogleCalendarAccount.shared.isConnected
        return [
            Status(
                title: language.text("위치 권한", "Location access"),
                state: FirstRunTutorialPolicy.permissionLabel(
                    .location,
                    state: locationState,
                    isLocationAlways: model.sensorService?.hasAlwaysLocationAuthorization() == true,
                    language: language
                ),
                isDone: locationState.isGranted,
                place: language.text("iOS 설정 > BOKKI Plan", "iOS Settings > BOKKI Plan")
            ),
            placeStatus(language.text("집", "Home"), .home),
            placeStatus(language.text("회사", "Work"), .company),
            Status(
                title: language.text("연봉", "Salary"),
                state: hasSalary ? language.text("입력함", "Entered") : language.text("아직 없음", "Not yet"),
                isDone: hasSalary,
                place: language.text("메뉴 > 카운터", "Menu > Counters")
            ),
            Status(
                title: language.text("캘린더", "Calendar"),
                state: isCalendarLinked ? language.text("연결됨", "Connected") : language.text("연결 안 함", "Not connected"),
                isDone: isCalendarLinked,
                place: language.text("지도 왼쪽 위 구글 단추", "Google button, top left of the map")
            ),
            Status(
                title: language.text("백업 비밀번호", "Backup password"),
                state: isDefaultPIN
                    ? language.text("초기값 \(FirstRunTutorialPolicy.defaultPIN)", "Default \(FirstRunTutorialPolicy.defaultPIN)")
                    : model.securityStatus.hasPIN ? language.text("등록됨", "Set") : language.text("아직 없음", "Not yet"),
                isDone: model.securityStatus.hasPIN && !isDefaultPIN,
                place: language.text("메뉴 > 설정 > 데이터 보호", "Menu > Settings > Data Protection")
            ),
        ]
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                VStack(spacing: 12) {
                    ForEach(statuses) { status in
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: status.isDone ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(status.isDone ? Color.tpAccent : Color.tpSecondary)
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(status.title)
                                    .font(.taptionFixed(size: TaptionType.scaled(TaptionType.bodyStrong), weight: .bold))
                                    .foregroundStyle(Color.tpInk)
                                Text(status.place)
                                    .font(.taptionFixed(size: TaptionType.scaled(TaptionType.label), weight: .medium))
                                    .foregroundStyle(Color.tpSecondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer(minLength: 0)
                            Text(status.state)
                                .font(.taptionFixed(size: TaptionType.scaled(TaptionType.label), weight: .semibold))
                                .foregroundStyle(Color.tpSecondary)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                .padding(14)
                .background(Color.tpSurface, in: RoundedRectangle(cornerRadius: TaptionCorner.medium, style: .continuous))
                FirstRunRowView(
                    badge: .icon("lightbulb"),
                    title: language.text("오늘 할 일은 없습니다", "Nothing else to do today"),
                    detail: language.text("평소처럼 지내면 하루가 쌓입니다. 저녁에 지도를 열고 재생해 보세요.", "Go about your day and it builds up. Open the map tonight and tap Play.")
                )
                FirstRunRowView(
                    badge: .icon("arrow.counterclockwise"),
                    title: language.text("다시 보기", "Watch again"),
                    detail: language.text("메뉴 > 설정 > 튜토리얼 다시 보기", "Menu > Settings > Replay tutorial")
                )
            }
            .padding(18)
        }
    }
}

// MARK: - 다시 보기

/// 메뉴 > 설정의 권한 줄. 튜토리얼과 같은 권한 목록을 시트로 연다(FRT1105A02).
struct FirstRunPermissionSettingsRow: View {
    @Bindable var model: AppModel
    let language: MapHomeLanguage

    @State private var isPresented = false

    var body: some View {
        Button { isPresented = true } label: {
            HStack(spacing: 10) {
                Image(systemName: "checkmark.shield.fill")
                    .font(.system(size: TaptionType.scaled(TaptionType.snapped(16)), weight: .medium))
                    .foregroundStyle(Color.tpAccent)
                    .frame(width: 24)
                VStack(alignment: .leading, spacing: 2) {
                    Text(language.text("권한 설정", "Permission settings"))
                        .font(.tp(14, .medium))
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: TaptionType.scaled(TaptionType.snapped(10)), weight: .semibold))
                    .foregroundStyle(Color.tpSecondary)
            }
            .foregroundStyle(Color.primary)
            .padding(.vertical, 8)
            .padding(.horizontal, 8)
            .background(Color.tpAccent.opacity(0.055), in: RoundedRectangle(cornerRadius: TaptionCorner.medium, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("permissionSettingsRow")
        .sheet(isPresented: $isPresented) {
            VStack(alignment: .leading, spacing: 0) {
                Text(language.text("권한 설정", "Permission settings"))
                    .font(.tp(18, TaptionWeight.heading))
                    .foregroundStyle(Color.tpInk)
                    .padding(.horizontal, 18)
                    .padding(.top, 22)
                PermissionOnboardingSheet(model: model, isEmbedded: true)
            }
            .background(Color.tpBackground)
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
            .task { await model.refreshPermissions() }
        }
    }
}

/// 메뉴 > 설정의 줄. 튜토리얼 표시까지 여기서 맡아 지도 화면을 늘리지 않는다.
struct FirstRunTutorialReplayRow: View {
    @Bindable var model: AppModel
    let language: MapHomeLanguage

    @State private var isPresented = false

    var body: some View {
        Button { isPresented = true } label: {
            HStack(spacing: 10) {
                Image(systemName: "graduationcap.fill")
                    .font(.system(size: TaptionType.scaled(TaptionType.snapped(16)), weight: .medium))
                    .foregroundStyle(Color.tpAccent)
                    .frame(width: 24)
                VStack(alignment: .leading, spacing: 2) {
                    Text(language.text("튜토리얼 다시 보기", "Replay tutorial"))
                        .font(.tp(14, .medium))
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: TaptionType.scaled(TaptionType.snapped(10)), weight: .semibold))
                    .foregroundStyle(Color.tpSecondary)
            }
            .foregroundStyle(Color.primary)
            .padding(.vertical, 8)
            .padding(.horizontal, 8)
            .background(Color.tpAccent.opacity(0.055), in: RoundedRectangle(cornerRadius: TaptionCorner.medium, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("firstRunTutorialReplay")
        .fullScreenCover(isPresented: $isPresented) {
            FirstRunTutorialView(model: model, mode: .replay) { isPresented = false }
        }
    }
}

// MARK: - 처음 열 때 안내(DRL1213A03)

/// 처음 실행에서 뺀 「화면 익히기」 한 단계를 그 화면 위에 띄운다. 처음 실행 화면과 같은 그림·설명을 쓴다.
struct FirstOpenTipCard: View {
    let step: FirstRunTutorialStep
    let onClose: () -> Void

    private let language = MapHomeLanguage.current

    var body: some View {
        ZStack {
            Color.tpInk.opacity(0.32)
                .ignoresSafeArea()
                .onTapGesture(perform: onClose)
                .accessibilityHidden(true)
            VStack(spacing: 0) {
                HStack(alignment: .top, spacing: 10) {
                    FirstRunMascot(scene: step.scene, size: 34)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(step.title(language))
                            .font(.taptionFixed(size: TaptionType.scaled(TaptionType.bodyStrong), weight: .bold))
                            .foregroundStyle(Color.tpInk)
                        Text(step.detail(language))
                            .font(.taptionFixed(size: TaptionType.scaled(TaptionType.label), weight: .medium))
                            .foregroundStyle(Color.tpSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 20)
                .padding(.top, 18)
                Group {
                    if step == .counters {
                        FirstRunCountersPage(language: language)
                    } else {
                        FirstRunGuidePage(step: step, date: .now, language: language)
                    }
                }
                .frame(maxHeight: 430)
                Button(action: onClose) {
                    Text(language.text("알겠어요", "Got it"))
                        .font(.taptionFixed(size: TaptionType.scaled(TaptionType.bodyStrong), weight: .bold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .background(Color.tpAccent, in: RoundedRectangle(cornerRadius: TaptionCorner.medium, style: .continuous))
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 18)
                .padding(.bottom, 18)
                .accessibilityIdentifier("firstOpenTipClose")
            }
            .background(Color.tpCard, in: RoundedRectangle(cornerRadius: TaptionCorner.sheet, style: .continuous))
            .shadow(color: Color.tpInk.opacity(0.18), radius: 20, y: 8)
            .frame(maxWidth: 520)
            .padding(20)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("firstOpenTip.\(step.rawValue)")
        }
    }
}

/// `isOpen`이 처음 참이 될 때 한 번만 안내를 띄운다. 시트 안쪽에 붙이면 시트가 열릴 때다.
private struct FirstOpenTipModifier: ViewModifier {
    let step: FirstRunTutorialStep
    let isOpen: Bool

    @State private var isPresented = false

    func body(content: Content) -> some View {
        content
            .overlay {
                if isPresented {
                    // 닫을 때는 바로 없앤다. 사라지는 동안 뒤 화면을 누른 손이 막히지 않게 한다(아이폰 11에서 확인).
                    FirstOpenTipCard(step: step) { isPresented = false }
                        .transition(.asymmetric(insertion: .opacity, removal: .identity))
                }
            }
            .onChange(of: isOpen, initial: true) { _, open in
                guard open, !isPresented else { return }
                let store = FirstOpenTipStore()
                guard store.shouldShow(step) else { return }
                store.markSeen(step)
                withAnimation(.snappy) { isPresented = true }
            }
    }
}

extension View {
    /// 「화면 익히기」 단계를 이 화면을 처음 열 때 한 번 보여 준다(DRL1213A03).
    func firstOpenTip(_ step: FirstRunTutorialStep, isOpen: Bool = true) -> some View {
        modifier(FirstOpenTipModifier(step: step, isOpen: isOpen))
    }
}
