import CoreLocation
import MapKit
import Observation
import OSLog
import SeasonPackKit
import SwiftUI
import UIKit
import TaptionPlanCore

struct MapHomeTimelineRouteOverlay: Identifiable {
    let id: String
    let categoryID: String
    let opacity: Double
    let speedMetersPerSecond: Double?
    let coordinates: [CLLocationCoordinate2D]
    let geometrySignature: Int
    let coordinateTimestamps: [Date]

    init(
        id: String,
        categoryID: String,
        opacity: Double,
        speedMetersPerSecond: Double?,
        coordinates: [CLLocationCoordinate2D],
        coordinateTimestamps: [Date]
    ) {
        self.id = id
        self.categoryID = categoryID
        self.opacity = opacity
        self.speedMetersPerSecond = speedMetersPerSecond
        self.coordinates = coordinates
        self.coordinateTimestamps = coordinateTimestamps
        geometrySignature = MapHomeRouteGeometrySignature.value(for: coordinates)
    }
}

struct MapHomeTemporaryLocationAnnotation: Identifiable {
    let id: UUID
    let stationName: String
    let timestamp: Date
    let point: GeoPoint
    let reason: String

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: point.latitude, longitude: point.longitude)
    }
}

/// 지도 위 표시 입력. `mapOverlayInputs()`가 화면 갱신마다 한 번 만든다.
struct MapHomeOverlayInputs {
    var places: [MapHomePlaceAnnotation]
    var temporaryLocations: [MapHomeTemporaryLocationAnnotation]
    var transit: [MapHomeTransitAnnotation]
    var boarding: [TransitBoardingCandidate]
    var stickers: [MapSticker]
    var photos: [MapHomePhotoCluster]
    var memos: [ActionMemo]
}

struct MapHomePlaceAnnotation: Identifiable {
    let id: UUID
    let name: String
    let floor: Int?
    let destination: MapHomeLocationDestination
    let growthLevel: Int?
    let isLeapDay: Bool
    let growthStatus: String?
    let isGrowthQualifiedToday: Bool
    let growthStreak: Int
    let pendingWeeklyRewards: Int
    let isCatAtHome: Bool
    let catAction: MapHomeStickmanAction
    let equippedAccessoryID: String?
    let coordinate: CLLocationCoordinate2D
    var customIcon: CustomPlaceIcon? = nil
    /// 집 핀 위에 올리는 현재 날씨(집에만, 데이터가 없으면 nil).
    var weatherBadge: MapHomeHomeWeatherBadge? = nil
    /// 집 하늘의 위치와 시각 출처(집에만).
    var homeSky: MapHomeHomeSkyInput? = nil
    /// 수묵 테마의 도장(INK1108A01). 다른 테마에서는 nil이라 핀이 그대로다.
    var stamp: MapHomePlaceStampMark? = nil
}

struct MapHomeTransitAnnotation: Identifiable {
    let id: UUID
    let name: String
    let kind: UserTransitLocationKind
    let coordinate: CLLocationCoordinate2D
}

struct MapHomePlacePin: View {
    let name: String
    let floor: Int?
    let destination: MapHomeLocationDestination
    var customIcon: CustomPlaceIcon? = nil
    var growthLevel: Int? = nil
    var isLeapDay = false
    var growthStatus: String? = nil
    var isGrowthQualifiedToday = false
    var growthStreak = 0
    var pendingWeeklyRewards = 0
    var showsCatAtHome = false
    var catAction: MapHomeStickmanAction = .activity
    var equippedAccessoryID: String? = nil
    var weatherBadge: MapHomeHomeWeatherBadge? = nil
    var homeSky: MapHomeHomeSkyInput? = nil
    var stamp: MapHomePlaceStampMark? = nil
    var onOpenDaySummary: (() -> Void)? = nil

    var body: some View {
        let language = MapHomeLanguage.current
        if destination == .home, let growthLevel {
            homeMarker(level: growthLevel)
                .accessibilityElement(children: .contain)
                .accessibilityLabel(language.text("집 레벨 \(growthLevel)", "Home level \(growthLevel)") + ", " + (growthStatus ?? language.text("하루 요약 보기", "View daily summary")))
        } else {
            VStack(spacing: 5) {
                MapHomeMarkerLabel(title: name, color: destination.tint)
                Group {
                    if destination == .user, let customIcon {
                        Image(systemName: customIcon.rawValue)
                            .font(.system(size: 26, weight: .semibold))
                            .foregroundStyle(destination.tint)
                    } else {
                        Image(destination.iconAssetName)
                            .resizable()
                            .scaledToFit()
                    }
                }
                    .padding(6)
                    .frame(width: 48, height: 48)
                    .background(
                        Color.tpSurface.opacity(0.98),
                        in: RoundedRectangle(cornerRadius: TaptionCorner.medium, style: .continuous)
                    )
                    .overlay {
                        RoundedRectangle(cornerRadius: TaptionCorner.medium, style: .continuous)
                            .stroke(Color.tpLine, lineWidth: TaptionBorder.width)
                    }
                    .taptionShadow(.floating)
                    .overlay(alignment: .topTrailing) { stampSeal }
                Text(AppLanguagePreference.runtimeText(FloorLabel.korean(floor ?? 1), FloorLabel.english(floor ?? 1)))
                    .font(.tp(11, .bold))
                    .foregroundStyle(Color.tpInk)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 5)
                    .background(Color.tpSurface.opacity(0.98), in: Capsule())
                    .overlay { Capsule().stroke(Color.tpLine, lineWidth: TaptionBorder.width) }
                    .taptionShadow(.floating)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(name), \(AppLanguagePreference.runtimeText(FloorLabel.korean(floor ?? 1), FloorLabel.english(floor ?? 1)))")
        }
    }

    /// 집 마커: 원형 발광 위에 원형 아바타를 얹고, 위에 날씨 배지, 아래에 Lv 필을 둔다.
    /// 보이지 않는 빈 자리를 두지 않고, 아바타 원의 중심이 좌표에 오도록 라벨 높이의 절반만큼 내린다.
    private func homeMarker(level: Int) -> some View {
        VStack(spacing: MapHomePlacePinLayout.levelLabelGap) {
            homeAvatar(level: level)
            homeLevelLabel(level: level)
        }
        .overlay(alignment: .topTrailing) { stampSeal }
        .offset(y: MapHomePlacePinLayout.avatarCenterCompensation)
    }

    @ViewBuilder
    private var stampSeal: some View {
        if let stamp {
            MapHomePlaceSeal(mark: stamp, size: 22)
                .offset(x: 9, y: -9)
                .allowsHitTesting(false)
        }
    }

    /// 원형 아바타. 뒤로 부드러운 발광이 번지고, 안쪽에 레벨 아트를 넣는다. 화랑이는 그 위에 얹는다.
    private func homeAvatar(level: Int) -> some View {
        ZStack {
            Circle()
                .fill(
                    RadialGradient(
                        colors: [
                            Color(hex: "#FFFFFF").opacity(0.95),
                            Color(hex: "#FBF1DA").opacity(0.55),
                            Color(hex: "#FBF1DA").opacity(0),
                        ],
                        center: .center,
                        startRadius: 8,
                        endRadius: MapHomePlacePinLayout.glowSize / 2
                    )
                )
                .frame(
                    width: MapHomePlacePinLayout.glowSize,
                    height: MapHomePlacePinLayout.glowSize
                )
                .allowsHitTesting(false)
                .accessibilityHidden(true)

            ZStack {
                Circle().fill(Color(hex: "#FDF8EC"))
                homeMarkerArtwork(level: level)
                if let weatherBadge {
                    VStack {
                        homeTemperature(weatherBadge)
                        Spacer(minLength: 0)
                    }
                }
            }
            .frame(
                width: MapHomePlacePinLayout.avatarSize,
                height: MapHomePlacePinLayout.avatarSize
            )
            .clipShape(Circle())
            .overlay { Circle().stroke(Color.white.opacity(0.92), lineWidth: 2) }
            .taptionShadow(.floating)
            .overlay { if showsCatAtHome { homeCat } }
            .overlay(alignment: .topTrailing) {
                if isLeapDay {
                    Image(systemName: "star.fill")
                        .font(.system(size: TaptionType.scaled(TaptionType.snapped(11)), weight: .black))
                        .foregroundStyle(Color(hex: "#E3B54A"))
                        .shadow(color: .white, radius: 1.5)
                        .offset(x: 1, y: 1)
                        .allowsHitTesting(false)
                }
            }
        }
        // 발광이 레이아웃을 키우지 않게 아바타 크기로 묶는다(그림은 밖으로 번진다).
        .frame(
            width: MapHomePlacePinLayout.avatarSize,
            height: MapHomePlacePinLayout.avatarSize
        )
        .contentShape(Circle())
        .onTapGesture { onOpenDaySummary?() }
        .accessibilityElement()
        .accessibilityLabel(MapHomeLanguage.current.text("집 성장과 오늘 하루 요약 보기", "View home growth and today's summary"))
        .accessibilityHint(MapHomeLanguage.current.text("집 그림을 눌러 성장 카드와 오늘 하루 요약을 엽니다", "Tap the home image to open growth and today's summary"))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { onOpenDaySummary?() }
    }

    /// 집 아이콘 아래에 늘 보이는 레벨 라벨. 누르면 성장 카드와 오늘 하루 요약을 연다.
    /// 여는 동작이 없는 곳(Apple 지도의 주석 뷰)에서는 버튼으로 감싸지 않아 지도의 주석 선택이 그대로 일어난다.
    @ViewBuilder
    private func homeLevelLabel(level: Int) -> some View {
        // 「318일째」만 보인다(HLV1113A01, 대표 지시 2026-11-14: 레벨 숫자는 같은 값이라 뺌).
        let label = Text(MapHomeGrowthPolicy.dayLabel(level: level, language: .current))
            .font(.tp(11, .bold))
            .monospacedDigit()
            .foregroundStyle(Color.tpInk)
            .padding(.horizontal, 12)
            .frame(height: MapHomePlacePinLayout.levelLabelHeight)
            .background(Color.tpSurface.opacity(0.98), in: Capsule())
            .overlay { Capsule().stroke(Color.tpLine, lineWidth: TaptionBorder.width) }
            .taptionShadow(.floating)
            .contentShape(Capsule())
        if let onOpenDaySummary {
            Button(action: onOpenDaySummary) { label }
                .buttonStyle(.plain)
                .accessibilityLabel(MapHomeLanguage.current.text("집 레벨 \(level) · 성장 카드와 오늘 하루 요약 열기", "Home level \(level) · Open growth and today's summary"))
                .accessibilityHint(MapHomeLanguage.current.text("하단에서 성장 카드와 오늘 하루 요약을 엽니다", "Opens growth and today's summary below"))
        } else {
            label
        }
    }

    /// 원 위쪽 가운데의 현재 기온. 날씨는 원 안 그림으로 보여 준다.
    private func homeTemperature(_ badge: MapHomeHomeWeatherBadge) -> some View {
        Text(badge.temperatureText)
            .font(.tp(11, .heavy))
            .monospacedDigit()
            .foregroundStyle(Color(hex: "#3E2C22"))
            .shadow(color: .white, radius: 1.2)
            .shadow(color: .white, radius: 1.2)
            .padding(.top, MapHomePlacePinLayout.temperatureTopInset)
            .allowsHitTesting(false)
            .accessibilityLabel(
                AppLanguagePreference.text(
                    korean: "현재 날씨 \(badge.condition), \(badge.temperatureText)",
                    english: "Current weather \(badge.condition), \(badge.temperatureText)"
                )
            )
    }

    @ViewBuilder
    private var homeWeatherArt: some View {
        if let weatherBadge {
            MapHomeHomeWeatherArt(
                kind: MapHomeHomeWeatherKind(symbolName: weatherBadge.symbolName),
                windSpeed: weatherBadge.windSpeedMetersPerSecond ?? 0,
                sky: homeSky
            )
        }
    }

    /// 집 뒤의 하늘. 날씨가 없어도 시간대는 보여 준다.
    @ViewBuilder
    private var homeSkyArt: some View {
        if let homeSky {
            MapHomeHomeSkyArt(
                input: homeSky,
                kind: weatherBadge.map { MapHomeHomeWeatherKind(symbolName: $0.symbolName) },
                windSpeed: weatherBadge?.windSpeedMetersPerSecond ?? 0
            )
        }
    }

    @ViewBuilder
    private func homeMarkerArtwork(level: Int) -> some View {
        let art = ZStack {
            homeSkyArt
            if SeasonPackHouseView.replacesHouse() {
                SeasonPackHouseView(size: MapHomePlacePinLayout.artworkSize)
            } else {
                Image(MapHomeGrowthPolicy.artworkName(level: level))
                    .resizable()
                    .scaledToFit()
                    .frame(
                        width: MapHomePlacePinLayout.artworkSize,
                        height: MapHomePlacePinLayout.artworkSize
                    )
            }
            homeWeatherArt
        }
        if !PerfBenchBefore.has("art") {
            // 하늘·날씨는 24Hz로 움직인다. 따로 그려 홈 화면 전체가 그때마다 다시 그려지지 않게 한다(PRF1117A02).
            MapHomeIsolatedArt(side: MapHomePlacePinLayout.avatarSize) {
                art.frame(width: MapHomePlacePinLayout.avatarSize, height: MapHomePlacePinLayout.avatarSize).clipShape(Circle())
            }
        } else {
            art
        }
    }

    /// 집에 있는 화랑이. 원에 잘리지 않게 아바타 위에 얹는다(대표 요청).
    private var homeCat: some View {
        let scale = MapHomeCatTapRouting.homeArtScale
        return homeCatGlyph
        .catSpeechBubble(action: catAction)
        .offset(
            x: MapHomeCatTapRouting.catOffsetInHomeImage.x * scale,
            y: MapHomeCatTapRouting.catOffsetInHomeImage.y * scale
        )
        .allowsHitTesting(false)
    }
}

extension MapHomePlacePin {
    @ViewBuilder
    fileprivate var homeCatGlyph: some View {
        let size = MapHomeStickmanMarker.size.width
        let interval = homeSky?.isPlaybackRunning == true || PerfBenchBefore.has("homeRates") ? 1.0 / 24 : 1.0 / 8
        let glyph = MapHomeStickmanGlyph(
            action: catAction,
            size: size,
            animationInterval: interval,
            equippedAccessoryID: equippedAccessoryID,
            rendersAsynchronously: true,
            usesSeasonPack: true
        )
        if !PerfBenchBefore.has("art") {
            // 그림이 칸 밖(가로 1.6배·모자 자리)으로 나가므로 넉넉한 판에 그리고 가운데를 맞춘다(PRF1117A02).
            MapHomeIsolatedArt(side: size * 3) { glyph }
                .frame(width: size, height: size)
        } else {
            glyph
        }
    }
}

/// 계속 움직이는 작은 그림(집 하늘·날씨·집 화랑이)을 홈 화면과 다른 SwiftUI 그래프에 둔다(PRF1117A02).
/// 같은 그래프에 있으면 24Hz 시계가 넘어갈 때마다 홈 화면 전체가 다시 그려져, 손대지 않아도 메인 스레드를 10초에 약 2.6초 썼다.
/// 모양은 같고(같은 뷰를 그대로 담음) 누르기·접근성은 바깥 뷰가 맡는다. `-benchBefore=art`면 예전처럼 같은 그래프에 둔다.
struct MapHomeIsolatedArt<Content: View>: UIViewRepresentable {
    let side: CGFloat
    @ViewBuilder let content: () -> Content

    func makeUIView(context: Context) -> MapHomeIsolatedArtView<Content> {
        MapHomeIsolatedArtView(rootView: content())
    }

    func updateUIView(_ view: MapHomeIsolatedArtView<Content>, context: Context) {
        view.host.rootView = content()
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: MapHomeIsolatedArtView<Content>, context: Context) -> CGSize? {
        CGSize(width: side, height: side)
    }
}

final class MapHomeIsolatedArtView<Content: View>: UIView {
    let host: UIHostingController<Content>

    init(rootView: Content) {
        host = UIHostingController(rootView: rootView)
        host.safeAreaRegions = []
        host.view.backgroundColor = .clear
        host.view.isUserInteractionEnabled = false
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        backgroundColor = .clear
        accessibilityElementsHidden = true
        addSubview(host.view)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func layoutSubviews() {
        super.layoutSubviews()
        host.view.frame = bounds
    }
}

/// 화랑이 옆 말풍선. 동작마다 좌우가 정해지고, 문구를 받기 전까지 동작 이름을 쓴다(대표 지시).
struct MapHomeCatSpeechBubble: View {
    enum Side { case left, right }

    let text: String
    let side: Side
    /// 3순위 기본 문구를 고르는 대분류(BUB1110A02). 없으면 동작 이름.
    var action: MapHomeStickmanAction?

    /// 15자 이하는 오른쪽, 넘으면 왼쪽(대표 지시 2026-11-11, BBL1111A01).
    static let shortLimit = 15

    static func side(text: String) -> Side {
        text.count <= shortLimit ? .right : .left
    }

    /// 지금 보일 글: AI 말풍선 → 기본 문구 → 동작 이름.
    static func displayText(action: MapHomeStickmanAction?, fallback: String) -> (text: String, isPhrase: Bool) {
        #if DEBUG && targetEnvironment(simulator)
        if SimulatorDay.active != nil, !SimulatorBubble.shared.phrase.isEmpty {
            return (SimulatorBubble.shared.phrase, true)
        }
        #endif
        let board = AssistantBubbleBoard.current
        let ai = board.searchPhrase ?? board.text?.display
            ?? action.flatMap { MapHomeDefaultBubblePool.phrase(for: $0, at: board.viewedTime ?? .now, language: .current) }
        return (ai ?? fallback, ai != nil)
    }

    /// 말풍선이 차지하는 폭(꼬리·여백 포함).
    static func outerWidth(_ text: String, isPhrase: Bool) -> CGFloat {
        if MapHomeCatBubbleState.shared.isCollapsed { return 30 }
        let size = TaptionType.scaled(TaptionType.snapped(11))
        let body = isPhrase ? width(text) : ceil((text as NSString).size(withAttributes: [.font: AssistantBubbleLayout.font(size: size)]).width)
        return body + 16 + 6
    }

    @Environment(\.colorScheme) private var scheme

    private var pawColor: Color {
        scheme == .dark ? Color(red: 1, green: 0.72, blue: 0.67)
                        : Color(red: 0.78, green: 0.36, blue: 0.34)
    }

    // 이모지는 글자색을 따르지 않으므로 어두운 종이에서만 같은 크기의 기호로 표시한다.
    private func phrase(_ value: String) -> Text {
        guard scheme == .dark, value.unicodeScalars.contains("🐾") else { return Text(verbatim: value) }
        let paw = Text(Image(systemName: "pawprint.fill")).foregroundStyle(pawColor)
        var result = Text(verbatim: "")
        var start = value.startIndex
        for index in value.indices where value[index].unicodeScalars.first == "🐾" {
            result = Text("\(result)\(value[start..<index])\(paw)")
            start = value.index(after: index)
        }
        return Text("\(result)\(value[start...])")
    }

    private var paper: Color {
        scheme == .dark ? Color(red: 0.22, green: 0.16, blue: 0.14)
                        : Color(red: 1, green: 0.98, blue: 0.95)
    }

    var body: some View {
        // AI 말풍선이 있으면 그 시간 동안 활동 이름 대신 보인다(BUB1110A01). 10자 안팎에서 접어 아래로 여덟 줄까지(BBL1111A01).
        // 누르면 작은 발바닥만 남는다(BBL1111A02).
        let collapsed = MapHomeCatBubbleState.shared.isCollapsed
        let shown = collapsed ? (text: "", isPhrase: false) : Self.displayText(action: action, fallback: text)
        let ai: String? = shown.isPhrase ? shown.text : nil
        HStack(spacing: -1) {
            if side == .right { tail(pointsLeft: true) }
            Group {
                if collapsed {
                    Image(systemName: "pawprint.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(pawColor)
                        .frame(width: 9, height: 14)
                } else {
                    phrase(shown.text)
                        .font(.tp(11, .semibold))
                        .foregroundStyle(scheme == .dark ? Color(red: 1, green: 0.95, blue: 0.89)
                                                        : Color(red: 0.29, green: 0.18, blue: 0.13))
                        .lineLimit(ai == nil ? 1 : AssistantBubbleLayout.maxLines)
                        .frame(width: ai.map(Self.width))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(paper, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            if side == .left { tail(pointsLeft: false) }
        }
        .taptionShadow(.floating)
        .fixedSize()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private static func width(_ text: String) -> CGFloat {
        AssistantBubbleLayout.width(text, size: TaptionType.scaled(TaptionType.snapped(11)))
    }

    private func tail(pointsLeft: Bool) -> some View {
        Path { path in
            path.move(to: CGPoint(x: pointsLeft ? 0 : 6, y: 4))
            path.addLine(to: CGPoint(x: pointsLeft ? 6 : 0, y: 0))
            path.addLine(to: CGPoint(x: pointsLeft ? 6 : 0, y: 8))
            path.closeSubpath()
        }
        .fill(paper)
        .frame(width: 6, height: 8)
    }
}

extension View {
    /// 화랑이 칸 바로 바깥에 말풍선을 붙인다. 칸 크기와 레이아웃은 그대로다.
    func catSpeechBubble(action: MapHomeStickmanAction, rideLabel: String? = nil, facesLeft: Bool = false) -> some View {
        modifier(MapHomeCatSpeechBubblePlacement(action: action, rideLabelOverhang: MapHomeRideLabel.overhang(rideLabel)))
    }
}

/// 말풍선 좌우: 짧으면 오른쪽, 길면 왼쪽. 오른쪽에 두면 시간 사이드바·화면 끝에 가릴 때도 왼쪽(BBL1111A01).
private struct MapHomeCatSpeechBubblePlacement: ViewModifier {
    let action: MapHomeStickmanAction
    /// 탈것 위 노선 이름표가 칸 밖으로 튀어나온 폭. 말풍선은 이만큼 더 비켜 이름표와 겹치지 않는다.
    var rideLabelOverhang: CGFloat = 0
    @AppStorage("mapHomeSidebarVisible") private var isSidebarVisible = true
    /// 화랑이 칸의 창 기준 자리. 지도가 움직여도 레이아웃이 다시 돌지 않으므로 1초마다 잰다.
    @State private var catFrame: CGRect?

    func body(content: Content) -> some View {
        let shown = MapHomeCatSpeechBubble.displayText(action: action, fallback: action.title)
        let gap = MapHomeStickmanMarker.size.width * 0.3
        let reach = max(gap, rideLabelOverhang > 0 ? rideLabelOverhang + 5 : 0)
        let side = MapHomeCatSpeechBubble.placedSide(
            text: shown.text,
            bubbleWidth: MapHomeCatSpeechBubble.outerWidth(shown.text, isPhrase: shown.isPhrase) + reach,
            catFrame: catFrame,
            windowWidth: AssistantBubbleLayout.windowWidth,
            trailingReserve: isSidebarVisible ? MapHomeCatSpeechBubble.sidebarReserve : 8
        )
        return content
            .background { MapHomeWindowFrameProbe(frame: $catFrame) }
            .overlay(alignment: side == .right ? .trailing : .leading) {
                MapHomeCatSpeechBubble(text: action.title, side: side, action: action)
                    .background { MapHomeWindowFrameProbe(frame: Binding(get: { nil }, set: { MapHomeCatBubbleState.shared.publish(frame: $0) })) }
                    .alignmentGuide(side == .right ? .trailing : .leading) { size in
                        // 이름표는 칸 윗부분에 걸쳐 있어 한 줄 말풍선도 닿는다. 이름표가 있으면 그 폭만큼 더 띄운다.
                        side == .right ? -reach : size.width + reach
                    }
            }
    }
}

extension MapHomeCatSpeechBubble {
    /// 시간 사이드바가 열려 있을 때 오른쪽에서 비워 둘 폭(손잡이 줄·날씨 + 시간선 + 여백).
    static let sidebarReserve: CGFloat = MapHomeTimeSidebarMath.interactionWidth(railWidth: 44, trailingInteractionWidth: 10) + 6

    /// 글 길이로 정한 쪽에 두되, 오른쪽이 가리고 왼쪽이 들어가면 왼쪽, 왼쪽이 화면 밖이고 오른쪽이 들어가면 오른쪽.
    static func placedSide(text: String, bubbleWidth: CGFloat, catFrame: CGRect?, windowWidth: CGFloat, trailingReserve: CGFloat) -> Side {
        let preferred = side(text: text)
        guard let catFrame else { return preferred }
        let rightFits = catFrame.maxX + bubbleWidth <= windowWidth - trailingReserve
        let leftFits = catFrame.minX - bubbleWidth >= 0
        switch preferred {
        case .right: return !rightFits && leftFits ? .left : .right
        case .left: return !leftFits && rightFits ? .right : .left
        }
    }
}

/// 말풍선 접힘과 화면 자리(BBL1111A02). 말풍선은 터치를 받지 않으므로 지도 탭이 이 자리로 판정한다.
@MainActor
@Observable
final class MapHomeCatBubbleState {
    static let shared = MapHomeCatBubbleState()
    var isCollapsed = false
    /// 창 기준 말풍선 자리. 화면 탭 판정에만 쓰므로 지켜보지 않는다.
    @ObservationIgnored private(set) var frame: CGRect?

    func publish(frame next: CGRect?) {
        frame = next.flatMap { $0.width > 0 ? $0 : nil }
    }

    /// 지도 화면(`mapHomeViewport`)의 창 기준 원점. 위쪽 안전 영역만큼 내려와 있다.
    @ObservationIgnored var viewportOrigin: CGPoint = .zero

    /// 말풍선을 눌렀으면 접기·펼치기를 하고 true. 손가락 여유 8pt.
    func toggleIfTapped(viewportPoint: CGPoint) -> Bool {
        let point = CGPoint(x: viewportPoint.x + viewportOrigin.x, y: viewportPoint.y + viewportOrigin.y)
        guard let frame, frame.insetBy(dx: -8, dy: -8).contains(point) else { return false }
        // 켤 때 연출 중이면 이 탭은 접기가 아니라 연출 종료(BUB1120A01).
        PlanAnalytics.feature(.bubble_action, "tap")
        if AssistantBubbleBoard.current.endLaunchReveal() {
            PlanAnalytics.feature(.bubble_action, "dismiss")
            return true
        }
        isCollapsed.toggle()
        if isCollapsed { PlanAnalytics.feature(.bubble_action, "dismiss") }
        return true
    }
}

/// 이 뷰가 창에서 차지하는 자리를 1초마다 알린다. 지도 위 주석은 움직여도 레이아웃이 다시 돌지 않는다.
struct MapHomeWindowFrameProbe: UIViewRepresentable {
    @Binding var frame: CGRect?

    func makeUIView(context: Context) -> ProbeView {
        let view = ProbeView()
        view.isUserInteractionEnabled = false
        view.onChange = { next in if frame != next { frame = next } }
        return view
    }

    func updateUIView(_ uiView: ProbeView, context: Context) {
        uiView.onChange = { next in if frame != next { frame = next } }
    }

    final class ProbeView: UIView {
        var onChange: ((CGRect?) -> Void)?
        private var timer: Timer?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            timer?.invalidate()
            guard window != nil else { timer = nil; onChange?(nil); return }
            report()
            timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.report() }
            }
        }

        private func report() {
            guard let window else { return }
            let rect = convert(bounds, to: window)
            // 반 포인트 떨림으로 다시 그리지 않게 정수로 맞춘다.
            onChange?(CGRect(x: rect.minX.rounded(), y: rect.minY.rounded(), width: rect.width.rounded(), height: rect.height.rounded()))
        }
    }
}

struct MapHomeTransitPlacePin: View {
    let name: String
    let kind: UserTransitLocationKind

    var body: some View {
        VStack(spacing: 4) {
            MapHomeMarkerLabel(title: name, color: Color.tpTransitDark)
            Image(systemName: kind.systemImage)
                .font(.system(size: TaptionType.scaled(TaptionType.snapped(11)), weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 22, height: 22)
                .background(Color.tpTransitDark, in: Circle())
                .overlay { Circle().stroke(.white, lineWidth: 1) }
                .taptionShadow(.floating)
        }
        .accessibilityLabel("\(name), \(kind.title)")
    }
}

struct MapHomeTransitBoardingCandidatePin: View {
    let name: String
    let kind: UserTransitLocationKind

    var body: some View {
        VStack(spacing: 4) {
            MapHomeMarkerLabel(title: name, color: Color.tpTransitDark)
            Image(systemName: kind.systemImage)
                .font(.system(size: TaptionType.scaled(TaptionType.snapped(13)), weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 28, height: 28)
                .background(Color.tpTransitDark, in: Circle())
                .overlay { Circle().stroke(.white, lineWidth: 1.5) }
                .taptionShadow(.floating)
        }
        .accessibilityLabel("\(name), \(kind.title) 탑승 확인")
    }
}

struct MapHomeVectorViewportOverlay<Content: View>: View {
    let store: MapHomeVectorViewportStore
    var isLive = false
    let content: (MapHomeVectorViewport?, CGPoint?) -> Content

    var body: some View {
        // 구동기 재생 중에는 지도 엔진이 투영한 뷰포트로 그려, 아이콘이 지도에 붙어 움직인다.
        // 시계가 아니라 뷰포트가 실제로 바뀔 때(최대 60Hz)만 다시 평가한다. 카메라가 멈춘 구간은 평가하지 않는다(OPT1102A01).
        let _ = store.liveFrameRevision
        content(
            isLive ? store.livePlaybackViewport ?? store.viewport : store.viewport,
            isLive ? store.livePoint ?? store.stickmanPoint : store.stickmanPoint
        )
        .clipped()
    }
}

struct MapHomeProjectedAnnotation<Content: View>: View {
    let point: CGPoint
    let anchor: UnitPoint
    let content: Content

    init(
        point: CGPoint,
        anchor: UnitPoint,
        @ViewBuilder content: () -> Content
    ) {
        self.point = point
        self.anchor = anchor
        self.content = content()
    }

    var body: some View {
        let xOffset = (0.5 - anchor.x)
        let yOffset = (0.5 - anchor.y)
        content
            .visualEffect { content, geometry in
                content.offset(
                    x: xOffset * geometry.size.width,
                    y: yOffset * geometry.size.height
                )
            }
            .position(
                x: point.x,
                y: point.y
            )
    }
}

struct MapHomeVectorPlayerMarker: View {
    let heading: CLLocationDirection
    let backgroundHex: String

    var body: some View {
        MapHomeVectorPlayerTriangle()
            .fill(Color(hex: MapHomeVectorStyle.routeHex))
            .frame(width: 13, height: 17)
            .overlay {
                MapHomeVectorPlayerTriangle()
                    .stroke(Color(hex: backgroundHex), lineWidth: 1.5)
            }
            .shadow(color: Color.tpShadow.opacity(0.32), radius: 2, y: 1)
            .rotationEffect(.degrees(heading))
    }
}

struct MapHomeVectorPlayerTriangle: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.midX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY * 0.78))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

struct MapHomeHistoricalLocationMarker: View {
    var body: some View {
        Canvas { context, size in
            let scaleX = size.width / 22
            let scaleY = size.height / 22
            let point: (CGFloat, CGFloat) -> CGPoint = {
                CGPoint(x: $0 * scaleX, y: $1 * scaleY)
            }
            let lineWidth = min(scaleX, scaleY) * 2.4
            let color = Color.tpPastelRose

            context.fill(
                Path(
                    ellipseIn: CGRect(
                        x: point(7.8, 1.2).x,
                        y: point(7.8, 1.2).y,
                        width: 6.4 * scaleX,
                        height: 6.4 * scaleY
                    )
                ),
                with: .color(color)
            )

            var body = Path()
            body.move(to: point(11, 8.2))
            body.addLine(to: point(11, 14.2))
            body.move(to: point(5.2, 10.7))
            body.addLine(to: point(11, 9.5))
            body.addLine(to: point(16.8, 10.7))
            body.move(to: point(11, 14.2))
            body.addLine(to: point(6.4, 20.2))
            body.move(to: point(11, 14.2))
            body.addLine(to: point(15.6, 20.2))
            context.stroke(
                body,
                with: .color(color),
                style: StrokeStyle(
                    lineWidth: lineWidth,
                    lineCap: .round,
                    lineJoin: .round
                )
            )
        }
        .frame(width: 22, height: 22)
        .padding(4)
        .background(.white, in: Circle())
        .overlay {
            Circle().stroke(Color.tpPastelRose.opacity(0.35), lineWidth: 1)
        }
        .taptionShadow(.floating)
        .accessibilityHidden(true)
    }
}

private struct MapHomePanGestureObserver: UIViewRepresentable {
    let onSingleFingerPanBegan: () -> Void
    let onSingleFingerPanEnded: () -> Void
    let onLongPress: (CLLocationCoordinate2D) -> Void

    func makeUIView(context: Context) -> ObservationView {
        let view = ObservationView()
        view.onSingleFingerPanBegan = onSingleFingerPanBegan
        view.onSingleFingerPanEnded = onSingleFingerPanEnded
        view.onLongPress = onLongPress
        return view
    }

    func updateUIView(_ view: ObservationView, context: Context) {
        view.onSingleFingerPanBegan = onSingleFingerPanBegan
        view.onSingleFingerPanEnded = onSingleFingerPanEnded
        view.onLongPress = onLongPress
    }

    static func dismantleUIView(_ view: ObservationView, coordinator: ()) {
        view.detach()
    }

    final class ObservationView: UIView {
        var onSingleFingerPanBegan: (() -> Void)?
        var onSingleFingerPanEnded: (() -> Void)?
        var onLongPress: ((CLLocationCoordinate2D) -> Void)?
        private weak var attachedMapView: MKMapView?
        private var observedPanGestures: [UIPanGestureRecognizer] = []
        private var longPressGesture: UILongPressGestureRecognizer?
        private var notifiedPanGestureIDs = Set<ObjectIdentifier>()
        private var attachmentRetryWorkItem: DispatchWorkItem?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            scheduleAttachmentRetries()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            attachToVisibleMapIfNeeded()
        }

        func attachToVisibleMapIfNeeded() {
            guard let window else {
                detach()
                return
            }
            if let attachedMapView,
               attachedMapView.window === window,
               !observedPanGestures.isEmpty,
               longPressGesture?.view === attachedMapView {
                return
            }
            let ownFrame = convert(bounds, to: window)
            let mapView = mapViews(in: window).max { lhs, rhs in
                overlapArea(lhs, with: ownFrame, in: window)
                    < overlapArea(rhs, with: ownFrame, in: window)
            }
            guard let mapView else { return }
            let panGestures = panGestures(in: mapView)
            guard !panGestures.isEmpty else { return }

            let currentIDs = Set(observedPanGestures.map(ObjectIdentifier.init))
            let nextIDs = Set(panGestures.map(ObjectIdentifier.init))
            guard currentIDs != nextIDs else { return }

            detachObservedPanGestures()
            attachedMapView = mapView
            observedPanGestures = panGestures
            for panGesture in panGestures {
                panGesture.addTarget(self, action: #selector(handlePan(_:)))
            }
            let longPress = UILongPressGestureRecognizer(
                target: self,
                action: #selector(handleLongPress(_:))
            )
            longPress.minimumPressDuration = 0.55
            longPress.allowableMovement = 12
            longPress.numberOfTouchesRequired = 1
            longPress.cancelsTouchesInView = false
            longPress.delegate = self
            mapView.addGestureRecognizer(longPress)
            longPressGesture = longPress
            attachmentRetryWorkItem?.cancel()
            attachmentRetryWorkItem = nil
        }

        func detach() {
            attachmentRetryWorkItem?.cancel()
            attachmentRetryWorkItem = nil
            detachObservedPanGestures()
        }

        private func detachObservedPanGestures() {
            for panGesture in observedPanGestures {
                panGesture.removeTarget(
                    self,
                    action: #selector(handlePan(_:))
                )
            }
            if let longPressGesture {
                longPressGesture.view?.removeGestureRecognizer(longPressGesture)
            }
            longPressGesture = nil
            observedPanGestures = []
            attachedMapView = nil
            notifiedPanGestureIDs.removeAll()
        }

        private func scheduleAttachmentRetries() {
            attachmentRetryWorkItem?.cancel()
            let workItem = DispatchWorkItem { [weak self] in
                self?.attachToVisibleMapIfNeeded()
            }
            attachmentRetryWorkItem = workItem
            for delay in [0.0, 0.05, 0.2, 0.5, 1.0] {
                DispatchQueue.main.asyncAfter(
                    deadline: .now() + delay,
                    execute: workItem
                )
            }
        }

        @objc private func handlePan(_ gesture: UIPanGestureRecognizer) {
            let gestureID = ObjectIdentifier(gesture)
            if MapHomeUserTrackingPolicy.isSingleFingerPanStart(
                state: gesture.state,
                numberOfTouches: gesture.numberOfTouches
            ) {
                guard notifiedPanGestureIDs.insert(gestureID).inserted else {
                    return
                }
                onSingleFingerPanBegan?()
            } else if gesture.state == .ended
                        || gesture.state == .cancelled
                        || gesture.state == .failed {
                notifiedPanGestureIDs.remove(gestureID)
                onSingleFingerPanEnded?()
            }
        }

        @objc private func handleLongPress(
            _ gesture: UILongPressGestureRecognizer
        ) {
            guard gesture.state == .began,
                  let mapView = attachedMapView else { return }
            MapHomeMapGestures.lastLongPressWindowPoint = mapView.convert(gesture.location(in: mapView), to: nil)
            onLongPress?(
                mapView.convert(
                    gesture.location(in: mapView),
                    toCoordinateFrom: mapView
                )
            )
        }

        private func mapViews(in view: UIView) -> [MKMapView] {
            var result: [MKMapView] = []
            if let mapView = view as? MKMapView {
                result.append(mapView)
            }
            for child in view.subviews {
                result.append(contentsOf: mapViews(in: child))
            }
            return result
        }

        private func panGestures(in view: UIView) -> [UIPanGestureRecognizer] {
            var result = view.gestureRecognizers?.compactMap {
                $0 as? UIPanGestureRecognizer
            } ?? []
            for child in view.subviews {
                result.append(contentsOf: panGestures(in: child))
            }
            var seen = Set<ObjectIdentifier>()
            return result.filter { seen.insert(ObjectIdentifier($0)).inserted }
        }

        private func overlapArea(
            _ view: UIView,
            with frame: CGRect,
            in window: UIWindow
        ) -> CGFloat {
            let intersection = view.convert(view.bounds, to: window)
                .intersection(frame)
            guard !intersection.isNull else { return 0 }
            return intersection.width * intersection.height
        }
    }
}

extension MapHomePanGestureObserver.ObservationView: UIGestureRecognizerDelegate {
    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        true
    }
}

struct MapHomeMarkerLabel: View {
    let title: String
    let color: Color

    var body: some View {
        Text(title)
            .font(.tp(12, .semibold))
            .foregroundStyle(Color.tpInk)
            .padding(.horizontal, 13)
            .padding(.vertical, 7)
            .background(Color.tpSurface.opacity(0.98), in: Capsule())
            .overlay {
                Capsule().stroke(color.opacity(0.42), lineWidth: 1)
            }
            .taptionShadow(.floating)
    }
}

struct MapHomeScrollBounceDisabler: UIViewRepresentable {
    func makeUIView(context: Context) -> UIView {
        UIView(frame: .zero)
    }

    func updateUIView(_ view: UIView, context: Context) {
        DispatchQueue.main.async {
            var ancestor = view.superview
            while let current = ancestor {
                if let scrollView = current as? UIScrollView {
                    scrollView.bounces = false
                    scrollView.alwaysBounceVertical = false
                    return
                }
                ancestor = current.superview
            }
        }
    }
}

/// 날짜 배지 글자와 요일. 본문이 다시 계산될 때마다 ICU 달력을 돌리지 않게 같은 날짜면 재사용한다(SHT1102A01).
struct MapHomeDateBadgeInfo: Equatable {
    let date: Date
    let localeIdentifier: String
    let weekdayText: String
    let weekday: Int
    let day: Int
    let isHoliday: Bool

    @MainActor private static var last: MapHomeDateBadgeInfo?

    init(date: Date, localeIdentifier: String) {
        let calendar = TimelineAxisGrid.normalizedCalendar()
        self.date = date
        self.localeIdentifier = localeIdentifier
        weekdayText = date.formatted(
            Date.FormatStyle().weekday(.abbreviated).locale(Locale(identifier: localeIdentifier))
        )
        weekday = calendar.component(.weekday, from: date)
        day = calendar.component(.day, from: date)
        isHoliday = MapHomeCalendarDayStyle(date: date, calendar: calendar) == .holiday
    }

    @MainActor
    static func resolve(date: Date, localeIdentifier: String) -> MapHomeDateBadgeInfo {
        if let last, last.date == date, last.localeIdentifier == localeIdentifier { return last }
        let info = MapHomeDateBadgeInfo(date: date, localeIdentifier: localeIdentifier)
        last = info
        return info
    }
}

enum MapHomeCalendarDayStyle: Equatable {
    case weekday
    case saturday
    case holiday

    init(date: Date, calendar: Calendar = .autoupdatingCurrent) {
        let calendar = TimelineAxisGrid.normalizedCalendar(calendar)
        let weekday = calendar.component(.weekday, from: date)
        if weekday == 1 {
            self = .holiday
        } else if weekday == 7 {
            self = .saturday
        } else if TimelineAxisGrid.koreanHolidayName(on: date, calendar: calendar) != nil {
            self = .holiday
        } else {
            self = .weekday
        }
    }
}

struct MapHomeCalendarGlyph: View {
    let date: Date
    let language: MapHomeLanguage

    private var calendar: Calendar {
        TimelineAxisGrid.normalizedCalendar()
    }

    private var day: String {
        String(calendar.component(.day, from: date))
    }

    private var style: MapHomeCalendarDayStyle {
        MapHomeCalendarDayStyle(date: date, calendar: calendar)
    }

    private var weekday: Int {
        calendar.component(.weekday, from: date)
    }

    /// 일주일 칸 일곱 개 중 채울 수. 월요일 1칸부터 토요일 6칸, 일요일과 공휴일은 전부다.
    private var filledDays: Int {
        style == .holiday || weekday == 1 ? 7 : weekday - 1
    }

    private var tone: TaptionBarCalendarIcon.Tone {
        if style == .holiday || weekday == 1 { return .sunday }
        return weekday == 7 ? .saturday : .weekday
    }

    var body: some View {
        TaptionBarCalendarIcon(filledDays: filledDays, tone: tone)
            .accessibilityElement()
            .accessibilityLabel(language.text("\(day)일 달력", "Calendar, day \(day)"))
    }
}

struct MapHomeSearchResult: Identifiable, Sendable {
    let id = UUID()
    let title: String
    let subtitle: String
    let coordinate: CLLocationCoordinate2D
    /// 카카오 결과. 좌표를 저장하지 않고 실시간 표시에만 쓴다.
    var isLiveOnly = false
}
