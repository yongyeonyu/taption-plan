import SwiftUI
import UIKit

extension View {
    /// 반투명 면 + 홈 화면 공통 테두리(BRD1111A01). 리퀴드 글래스는 가장자리 굴절 띠가 두꺼워 보여 쓰지 않는다(UIX1101B01, 대표).
    func mapHomeGlass<S: Shape>(in shape: S) -> some View {
        background(Color.tpGlassTint, in: shape)
            .background(.ultraThinMaterial, in: shape)
            .overlay(shape.stroke(Color.tpBorder, lineWidth: TaptionBorder.width))
    }

    @ViewBuilder func flattened(_ isOn: Bool) -> some View {
        if isOn { drawingGroup() } else { self }
    }
}

private struct MapHomeUnconfirmedChecker: View {
    var body: some View {
        Canvas { context, size in
            let cell: CGFloat = 6
            let columns = Int(ceil(size.width / cell))
            let rows = Int(ceil(size.height / cell))
            for row in 0..<rows {
                for column in 0..<columns where (row + column).isMultiple(of: 2) {
                    context.fill(
                        Path(
                            CGRect(
                                x: CGFloat(column) * cell,
                                y: CGFloat(row) * cell,
                                width: cell,
                                height: cell
                            )
                        ),
                        with: .color(.white.opacity(0.20))
                    )
                }
            }
        }
        .allowsHitTesting(false)
    }
}

/// A narrow, playhead-centered time rail for the map home screen.
struct MapHomeTimeSidebar: View {
    let date: Date
    @Binding var selectedMinute: Int
    let activity: MapHomeTimeSidebarActivity?
    let segments: [MapHomeTimeRailSegment]
    let planBand: [MapHomeRailPlanSpan] // 여행 계획 띠(TVC1112A01). 있으면 왼쪽 반에 계획, 오른쪽 반에 실제 기록.
    /// 업무 구간 위에 무늬로 표시할 상세 활동(회의) 구간.
    let detailSpans: [MapHomeRailDetailSpan]
    let categoryColors: [String: String]
    let zoomResetToken: Int
    let zoomStepToken: Int
    let maximumSelectableMinute: Int?
    var onInteractionChanged: ((Bool) -> Void)?
    var onSectionEdit: ((Int) -> Void)?
    /// 있으면 알약 맨 위 여백에 사이드바 접기 원형 버튼을 둔다(연필과 같은 모양).
    var onCollapse: (() -> Void)?
    var onUnconfirmedReview: ((MapHomeTimeRailSegment) -> Void)?
    var onUnconfirmedBatch: (([MapHomeTimeRailSegment], MapHomeSidebarMajorCategory) async -> Bool)?
    /// 미확인 구간에 앞뒤 근거로 추정한 수단 아이콘을 얹는다(PLB1103A01).
    var unconfirmedMode: ((MapHomeTimeRailSegment) -> TravelMode?)?
    /// 묶인 미확인 아이콘을 누르면 여기 담긴 구간들을 작은 메뉴로 고른다.
    @State private var reviewChoices: [MapHomeTimeRailSegment]?
    @State private var isPatternLegendPresented = false

    /// 보이는 시간 창. 지도 홈이 들고 있는 값 하나를 시간 레일·날씨 띠·선택 캡슐이
    /// 함께 쓴다. 예전에는 이 화면이 `@State`로 따로 들고 `onViewportChanged`로
    /// 알렸는데, 메뉴를 열어 이 화면이 사라졌다 돌아오면 레일만 하루 전체로 돌아가고
    /// 부모가 든 창은 확대 상태로 남아 캡슐·날씨 띠가 다른 창을 썼다(2026-10-27).
    @Binding var visibleStartMinute: Int
    @Binding var visibleDurationMinutes: Int
    @State private var dragStartMinute: Int?
    @State private var viewportDragStartMinute: Int?
    @State private var gestureBaseState: MapHomeTimeSidebarNLEState?
    @State private var isHandleDragging = false
    @State private var handleDoubleTapDetector = MapHomeSidebarDoubleTapDetector()
    @State private var nleProjection = TimelineNLEProjection<MapHomeTimeSidebarNLEState>()
    @State private var handleDrag = MapHomeTimeSidebarHandleDrag()
    @State private var railSnapshot: MapHomeTimeSidebarRailSnapshot
    @State private var pendingRailSegments: [MapHomeTimeRailSegment]?
    @State private var pinchStepOffset = 0
    @AppStorage(MapHomeSidebarTimeFormat.storageKey) private var timeFormatRaw = MapHomeSidebarTimeFormat.twentyFourHour.rawValue
    @State private var pinchGate = TimelineTrailingInputGate<Int>()

    private let railWidth: CGFloat
    private let trailingInteractionWidth: CGFloat
    // Keep the numeric rail visibly separated from both the map header and
    // the bottom ad boundary while preserving the same minute-to-pixel scale.
    private let verticalInset = MapHomeTimeSidebarMath.verticalInset
    private let activeRailWidth = MapHomeTimeSidebarMath.activeRailWidth
    // Reserve the leading tick length inside the numeric gutter so labels do
    // not sit on top of ruler marks at the tighter zoom steps.
    private let numericColumnWidth = MapHomeTimeSidebarMath.rulerNumericColumnWidth
    private let rulerTickWidth = MapHomeTimeSidebarMath.rulerTickWidth

    private var totalWidth: CGFloat {
        MapHomeTimeSidebarMath.totalWidth(railWidth: railWidth)
    }

    private var interactionWidth: CGFloat {
        MapHomeTimeSidebarMath.interactionWidth(
            railWidth: railWidth,
            trailingInteractionWidth: trailingInteractionWidth
        )
    }

    /// 구동기 재생 중이면 4Hz로 오는 분 변화를 선형 애니메이션으로 이어, 손잡이·눈금이 끊기지 않고 내려간다(ARC1030A02).
    private let smoothsPlayback: Bool

    init(
        smoothsPlayback: Bool = false,
        date: Date,
        selectedMinute: Binding<Int>,
        visibleStartMinute: Binding<Int>,
        visibleDurationMinutes: Binding<Int>,
        activity: MapHomeTimeSidebarActivity? = nil,
        segments: [MapHomeTimeRailSegment] = [],
        planBand: [MapHomeRailPlanSpan] = [],
        detailSpans: [MapHomeRailDetailSpan] = [],
        categoryColors: [String: String] = [:],
        zoomResetToken: Int = 0,
        zoomStepToken: Int = 0,
        railWidth: CGFloat = 44,
        maximumSelectableMinute: Int? = nil,
        trailingInteractionWidth: CGFloat = 0,
        onInteractionChanged: ((Bool) -> Void)? = nil,
        onSectionEdit: ((Int) -> Void)? = nil,
        onCollapse: (() -> Void)? = nil,
        onUnconfirmedReview: ((MapHomeTimeRailSegment) -> Void)? = nil,
        onUnconfirmedBatch: (([MapHomeTimeRailSegment], MapHomeSidebarMajorCategory) async -> Bool)? = nil,
        unconfirmedMode: ((MapHomeTimeRailSegment) -> TravelMode?)? = nil
    ) {
        self.smoothsPlayback = smoothsPlayback
        self.date = date
        self._selectedMinute = selectedMinute
        self._visibleStartMinute = visibleStartMinute
        self._visibleDurationMinutes = visibleDurationMinutes
        self.activity = activity
        self.segments = segments
        self.planBand = planBand
        self.detailSpans = detailSpans
        self.categoryColors = categoryColors
        self.zoomResetToken = zoomResetToken
        self.zoomStepToken = zoomStepToken
        self.railWidth = max(44, railWidth)
        self.maximumSelectableMinute = maximumSelectableMinute
        self.trailingInteractionWidth = max(0, trailingInteractionWidth)
        self.onInteractionChanged = onInteractionChanged
        self.onSectionEdit = onSectionEdit
        self.onCollapse = onCollapse
        self.onUnconfirmedReview = onUnconfirmedReview
        self.onUnconfirmedBatch = onUnconfirmedBatch
        self.unconfirmedMode = unconfirmedMode
        self._railSnapshot = State(
            initialValue: MapHomeTimeSidebarRailSnapshot(segments)
        )
    }

    /// 미확인 아이콘 묶음 층. 본문 식이 길어 따로 뺐다.
    @ViewBuilder
    private func reviewMarkerLayer(
        railOriginX: CGFloat,
        verticalInset: CGFloat,
        centers: [String: CGFloat],
        segments: [MapHomeTimeRailSegment]
    ) -> some View {
                // 아이콘 크기(26pt)만큼 가까운 미확인 구간은 아이콘 하나로 묶는다.
                ForEach(MapHomeTimeSidebarMath.reviewMarkerGroups(segments: segments, centers: centers), id: \.first?.id) { group in
                    let y = centers[group.first?.id ?? ""] ?? verticalInset
                    Button {
                        if group.count == 1, let only = group.first {
                            onUnconfirmedReview?(only)
                        } else {
                            reviewChoices = group
                        }
                    } label: {
                        ZStack(alignment: .topTrailing) {
                            Image(systemName: group.count == 1 ? group.first.flatMap { unconfirmedMode?($0)?.outlineSymbolName } ?? "questionmark" : "questionmark")
                                .font(.taptionFixed(size: TaptionType.scaled(TaptionType.snapped(12)), weight: .bold))
                                .foregroundStyle(Color.tpInk)
                                .frame(width: 26, height: 26)
                                .taptionRaised(.circle, fill: .tpSurface)
                            if group.count > 1 {
                                Text("\(group.count)")
                                    .font(.taptionFixed(size: TaptionType.scaled(TaptionType.snapped(9)), weight: .bold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 4)
                                    .background(Color.tpReferenceBlue, in: Capsule())
                                    .offset(x: 4, y: -4)
                            }
                        }
                        .frame(
                            width: MapHomeTimeSidebarMath.reviewMarkerHitHeight,
                            height: MapHomeTimeSidebarMath.reviewMarkerHitHeight
                        )
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(
                        unconfirmedGroupLabel(start: timeLabel(for: group[0].startMinute), end: timeLabel(for: group[0].endMinute), count: group.count)
                    )
                    .position(x: railOriginX - 16, y: y)
                    .zIndex(4)
                }
    }

    /// 측정용: `-benchHide=glass,segments,labels`(ARC1030A01).
    static func benchHidden(_ name: String) -> Bool {
        ProcessInfo.processInfo.arguments.contains { $0.hasPrefix("-benchHide=") && $0.contains(name) }
    }

    /// 전후 비교용: `-benchHide=flat`이면 막대 장식 층을 합치지 않는다(PRF1116A02).
    private static let keepsRailLayersSeparate = benchHidden("flat")

    /// 사이드바 패널 모양.
    private var panelShape: RoundedRectangle {
        RoundedRectangle(cornerRadius: TaptionCorner.sheet, style: .continuous)
    }

    var body: some View {
        sidebarBody
    }

    private var sidebarBody: some View {
        GeometryReader { proxy in
            let railHeight = max(220, proxy.size.height)
            let trackHeight = max(1, railHeight - verticalInset * 2)
            let maxMinute = maximumSelectableMinute
                ?? MapHomeTimeSidebarMath.maximumSelectableMinute(
                    for: date,
                    now: Date()
                )
            let minute = min(max(selectedMinute, 0), maxMinute)
            let visibleWindow = MapHomeTimeSidebarMath.visibleWindow(
                startMinute: visibleStartMinute,
                durationMinutes: visibleDurationMinutes,
                centerMinute: minute
            )
            let visibleSegments = railSnapshot.visibleSegments(in: visibleWindow)
            let reviewableVisibleSegments =
                MapHomeUnconfirmedReviewPolicy.visibleReviewTargets(
                    from: segments,
                    in: visibleWindow,
                    for: date
                )
            let reviewMarkerCenters =
                MapHomeTimeSidebarMath.unconfirmedReviewMarkerCenters(
                    segments: reviewableVisibleSegments,
                    window: visibleWindow,
                    trackHeight: trackHeight,
                    verticalInset: verticalInset
                )
            let selectedY = MapHomeTimeSidebarHandleMath.y(
                minute: minute,
                window: visibleWindow,
                trackHeight: trackHeight,
                verticalInset: verticalInset,
                isViewportDragging: viewportDragStartMinute != nil
            )
            let railOriginX = MapHomeTimeSidebarMath.handleLaneWidth
            let trackX = MapHomeTimeSidebarMath.trackCenterX(
                railOriginX: railOriginX,
                railWidth: railWidth,
                numericColumnWidth: numericColumnWidth,
                activeRailWidth: activeRailWidth
            )

            ZStack(alignment: .topLeading) {
                ZStack(alignment: .topLeading) {
                    if !Self.benchHidden("glass") {
                    TaptionRaisedFace(shape: .rounded(22), gloss: false)
                        .frame(width: railWidth, height: railHeight)
                        .position(
                            x: railOriginX + railWidth / 2,
                            y: railHeight / 2
                        )
                        .allowsHitTesting(false)
                    }

                    Rectangle()
                        .fill(.clear)
                        .frame(width: railWidth, height: railHeight)
                        .contentShape(Rectangle())
                        .position(
                            x: railOriginX + railWidth / 2,
                            y: railHeight / 2
                        )
                        .gesture(
                            timeTapGesture(
                                trackHeight: trackHeight,
                                maxMinute: maxMinute,
                                visibleWindow: visibleWindow
                            )
                        )
                        // 손잡이뿐 아니라 줄 어디를 두 번 눌러도 그 시각의 클립 편집으로 들어간다(대표 지시, NLE1029A01).
                        .simultaneousGesture(
                            SpatialTapGesture(count: 2).onEnded { value in
                                let minute = MapHomeTimeSidebarMath.minuteByLocation(
                                    y: value.location.y, trackHeight: trackHeight, verticalInset: verticalInset,
                                    maxMinute: maxMinute, visibleStartMinute: visibleWindow.lowerBound,
                                    visibleDurationMinutes: visibleWindow.upperBound - visibleWindow.lowerBound
                                )
                                TaptionPlanDiagnosticsLogger.shared.record(
                                    "sidebar_double_tap", fields: ["where": "rail"], metrics: ["minute": Double(minute)]
                                )
                                onSectionEdit?(minute)
                            }
                        )
                        .simultaneousGesture(viewportDragGesture(trackHeight: trackHeight))
                        .simultaneousGesture(timelineMagnificationGesture)
                        // 길게 누르면 상세 무늬 범례(DTP1111A01).
                        .simultaneousGesture(LongPressGesture(minimumDuration: 0.6, maximumDistance: 8).onEnded { _ in isPatternLegendPresented = true })

                    ZStack(alignment: .topLeading) {
                    Rectangle()
                    .fill(MapHomeTimeSidebarStyle.numericColumnBackground)
                    // Keep the existing white numeric gutter continuous past
                    // both ends of the coloured rail.
                    .frame(width: numericColumnWidth + 3, height: railHeight)
                    .position(
                        x: railOriginX
                            + railWidth
                            - (numericColumnWidth + 3) / 2,
                        y: railHeight / 2
                    )
                    .allowsHitTesting(false)

                    ZStack {
                    Rectangle()
                        .fill(MapHomeTimeSidebarStyle.trackBackground)

                    let actualWidth = planBand.isEmpty ? activeRailWidth : activeRailWidth / 2
                    let actualX = planBand.isEmpty ? activeRailWidth / 2 : activeRailWidth * 0.75
                    MapHomeRailPlanBandView(spans: planBand, window: visibleWindow, width: activeRailWidth / 2, height: trackHeight)

                    ForEach(Self.benchHidden("segments") ? [] : visibleSegments) { segment in
                        let start = max(min(segment.startMinute, visibleWindow.upperBound), visibleWindow.lowerBound)
                        let end = min(max(segment.endMinute, visibleWindow.lowerBound), visibleWindow.upperBound)
                        if start < end {
                            Rectangle()
                                .fill(Color(hex: categoryColorHex(segment.categoryID)).opacity(segment.railFillOpacity))
                                .overlay {
                                    MapHomeTripStatusRailMark(status: segment.tripStatus, height: trackHeight * MapHomeTimeSidebarMath.spanFraction(start: start, end: end, window: visibleWindow), title: segment.title)
                                    if segment.categoryID == "unconfirmed" {
                                        MapHomeUnconfirmedChecker()
                                        if trackHeight * MapHomeTimeSidebarMath.spanFraction(start: start, end: end, window: visibleWindow) >= 12,
                                           let mode = unconfirmedMode?(segment) {
                                            Image(systemName: mode.outlineSymbolName)
                                                .font(.system(size: 9, weight: .bold))
                                                .foregroundStyle(Color.tpInk)
                                        }
                                    }
                                }
                                .frame(width: actualWidth, height: max(1, trackHeight * MapHomeTimeSidebarMath.spanFraction(start: start, end: end, window: visibleWindow)))
                                .position(x: actualX, y: trackHeight * MapHomeTimeSidebarMath.segmentCenterPosition(start: start, end: end, window: visibleWindow))
                        }
                    }

                    ForEach(MapHomeTimeSidebarMath.detailPatternSpans(detailSpans, segments: visibleSegments, window: visibleWindow), id: \.self) { span in
                        MapHomeDetailPatternView(pattern: span.pattern)
                            .frame(
                                width: activeRailWidth,
                                height: max(1, trackHeight * MapHomeTimeSidebarMath.spanFraction(start: span.range.lowerBound, end: span.range.upperBound, window: visibleWindow))
                            )
                            .clipped()
                            .position(
                                x: activeRailWidth / 2,
                                y: trackHeight * MapHomeTimeSidebarMath.segmentCenterPosition(start: span.range.lowerBound, end: span.range.upperBound, window: visibleWindow)
                            )
                    }
                }
                .frame(width: activeRailWidth, height: trackHeight)
                .clipShape(RoundedRectangle(cornerRadius: 2, style: .continuous))
                // 왼쪽 위에서 빛을 받는 둥근 막대처럼 보이게 한 겹만 덧칠한다.
                .overlay {
                    LinearGradient(
                        colors: [.white.opacity(0.32), .clear, .black.opacity(0.16)],
                        startPoint: .leading, endPoint: .trailing
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 2, style: .continuous))
                    .allowsHitTesting(false)
                }
                .position(
                    x: trackX,
                    y: verticalInset + trackHeight / 2
                )
                .allowsHitTesting(false)

                    if MapHomeTimeSidebarMath.showsTenMinuteRuler(
                    durationMinutes: visibleDurationMinutes
                ) {
                    let showsMinuteTicks = MapHomeTimeSidebarMath.showsMinuteTicks(
                        durationMinutes: visibleDurationMinutes
                    )
                    let minuteMarks = MapHomeTimeSidebarMath.visibleMinuteMarks(window: visibleWindow)
                    let rulerRows = MapHomeTimeSidebarMath.visibleRulerRows(
                        window: visibleWindow,
                        durationMinutes: visibleDurationMinutes,
                        trackHeight: trackHeight
                    )
                    let rulerFontSize = MapHomeTimeSidebarMath.rulerFontSize(
                        durationMinutes: visibleDurationMinutes
                    )
                    if smoothsPlayback {
                        ForEach(minuteMarks.filter { showsMinuteTicks || $0.isMultiple(of: 10) }, id: \.self) { mark in
                            let isTenMinute = mark.isMultiple(of: 10)
                            let width = isTenMinute ? rulerTickWidth : rulerTickWidth / 2
                            Rectangle()
                                .fill(Color.tpSecondary.opacity(isTenMinute ? 0.54 : 0.22))
                                .frame(width: width, height: 1)
                                .position(
                                    x: railOriginX + railWidth - numericColumnWidth + width / 2,
                                    y: verticalInset + trackHeight * MapHomeTimeSidebarMath.position(minute: mark, window: visibleWindow)
                                )
                                .allowsHitTesting(false)
                        }
                    } else {
                    Canvas { context, size in
                        for minuteMark in minuteMarks {
                            guard showsMinuteTicks || minuteMark.isMultiple(of: 10) else {
                                continue
                            }
                            let isTenMinute = minuteMark.isMultiple(of: 10)
                            let y = verticalInset + trackHeight * MapHomeTimeSidebarMath.position(
                                minute: minuteMark,
                                window: visibleWindow
                            )
                            var path = Path()
                            path.move(to: CGPoint(x: 0, y: y))
                            path.addLine(to: CGPoint(
                                x: isTenMinute ? rulerTickWidth : rulerTickWidth / 2,
                                y: y
                            ))
                            context.stroke(
                                path,
                                with: .color(Color.tpSecondary.opacity(isTenMinute ? 0.54 : 0.22)),
                                lineWidth: 1
                            )
                        }
                    }
                    .frame(width: numericColumnWidth, height: railHeight)
                    .position(
                        x: railOriginX + railWidth - numericColumnWidth / 2,
                        y: railHeight / 2
                    )
                    .allowsHitTesting(false)
                    }

                    ForEach(Self.benchHidden("labels") ? [] : rulerRows) { row in
                        let minuteMark = row.minute
                        let y = verticalInset + trackHeight * MapHomeTimeSidebarMath.position(
                            minute: minuteMark,
                            window: visibleWindow
                        )
                        Text(rulerLabel(minuteMark))
                        .font(.taptionFixed(size: rulerFontSize, weight: .semibold))
                        .monospacedDigit()
                        .minimumScaleFactor(0.55)
                        .allowsTightening(true)
                        .foregroundStyle(Color.tpSidebarTime(0.78))
                        .taptionTextOutline()
                        .lineLimit(1)
                        .frame(width: numericColumnWidth, alignment: .trailing)
                        .position(
                            x: MapHomeTimeSidebarMath.rulerLabelCenterX(
                                railOriginX: railOriginX,
                                railWidth: railWidth,
                                numericColumnWidth: numericColumnWidth
                            ),
                            y: y
                        )
                        .allowsHitTesting(false)
                    }
                } else {
                    let rulerFontSize = MapHomeTimeSidebarMath.rulerFontSize(
                        durationMinutes: visibleDurationMinutes
                    )
                    ForEach(
                        MapHomeTimeSidebarMath.visibleHourLabels(
                            window: visibleWindow,
                            durationMinutes: visibleDurationMinutes,
                            trackHeight: trackHeight
                        ),
                        id: \.self
                    ) { hour in
                        let y = verticalInset + trackHeight * MapHomeTimeSidebarMath.position(
                            minute: hour * 60,
                            window: visibleWindow
                        )
                        HStack(spacing: 3) {
                            Capsule()
                                .fill(Color.tpSecondary.opacity(hour.isMultiple(of: 6) ? 0.38 : 0.18))
                                .frame(width: hour.isMultiple(of: 6) ? 8 : 5, height: 1.5).frame(width: 8, alignment: .leading)
                            Text(timeFormat.hourLabel(hour))
                                .minimumScaleFactor(0.6)
                                .font(.taptionFixed(size: rulerFontSize, weight: .semibold))
                                .monospacedDigit()
                                .foregroundStyle(Color.tpSidebarTime(hour.isMultiple(of: 6) ? 0.82 : 0.52))
                                .taptionTextOutline()
                                .frame(width: 20, alignment: .trailing)
                                .offset(x: -MapHomeTimeSidebarMath.rulerLabelTrailingInset)
                        }
                        .frame(width: numericColumnWidth, alignment: .leading)
                        .position(
                            x: railOriginX + railWidth - numericColumnWidth / 2,
                            y: y
                        )
                        .allowsHitTesting(false)
                    }
                }
                    }
                    .frame(width: totalWidth, height: railHeight, alignment: .topLeading)
                    // 숫자 칸·구간·눈금·시각 글자를 한 장으로 합쳐 지도 위에서 조각마다 따로 합성되지 않게 한다.
                    // 유리 바탕은 지도를 비춰야 해서 밖에 둔다(대표 결정 「유리는 두고 위만 합침」, PRF1116A02).
                    .flattened(!Self.keepsRailLayersSeparate)
                    .allowsHitTesting(false)

                    selectionHandle(
                        minute: minute,
                        y: selectedY,
                        trackX: trackX,
                        trackHeight: trackHeight,
                        railHeight: railHeight,
                        maxMinute: maxMinute,
                        visibleWindow: visibleWindow
                    )
                }
                .frame(
                    width: totalWidth,
                    height: railHeight,
                    alignment: .topLeading
                )
                .mask(alignment: .leading) {
                    HStack(spacing: 0) {
                        Rectangle().frame(width: railOriginX)
                        panelShape
                        .frame(width: railWidth)
                        Rectangle().frame(width: trailingInteractionWidth)
                    }
                    .frame(height: railHeight)
                }

                if trailingInteractionWidth > 0 {
                    Rectangle()
                        .fill(Color.white.opacity(0.001))
                        .frame(
                            width: trailingInteractionWidth,
                            height: railHeight
                        )
                        .contentShape(Rectangle())
                        .position(
                            x: totalWidth + trailingInteractionWidth / 2,
                            y: railHeight / 2
                        )
                        .highPriorityGesture(
                            dragGesture(
                                trackHeight: trackHeight,
                                maxMinute: maxMinute,
                                visibleWindow: visibleWindow
                            )
                        )
                        .zIndex(3)
                        .accessibilityLabel(AppLanguagePreference.text("시간 선택", "Pick a time"))
                        .accessibilityHint(AppLanguagePreference.text("화면 오른쪽 끝까지 끌어 시간을 선택합니다", "Drag along the right edge to pick a time"))
                }

                reviewMarkerLayer(
                    railOriginX: railOriginX,
                    verticalInset: verticalInset,
                    centers: reviewMarkerCenters,
                    segments: reviewableVisibleSegments
                )

                // 알약 맨 아래 여백 안의 연필: 누르면 지금 시각의 클립 편집을 연다(대표 지시, ARC1030A05).
                if onSectionEdit != nil {
                    Button {
                        onSectionEdit?(minute)
                    } label: {
                        Image(systemName: "pencil")
                            .font(.system(size: TaptionType.scaled(TaptionType.snapped(12)), weight: .bold))
                            .foregroundStyle(Color.tpInk.opacity(0.85))
                            .frame(width: 26, height: 26)
                            .taptionRaised(.circle, fill: .tpSurface)
                            .frame(width: railWidth, height: verticalInset)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(AppLanguagePreference.text("클립 편집", "Clip editor"))
                    .accessibilityIdentifier("mapHomeTimelineEditButton")
                    .position(x: railOriginX + railWidth / 2, y: railHeight - verticalInset / 2)
                    .zIndex(5)
                }

                // 알약 맨 위 여백 안의 접기 버튼: 사이드바 전체를 닫는다(대표 지시).
                if let onCollapse {
                    Button(action: onCollapse) {
                        Image(systemName: "chevron.up")
                            .font(.system(size: TaptionType.scaled(TaptionType.snapped(12)), weight: .bold))
                            .foregroundStyle(Color.tpInk.opacity(0.85))
                            .frame(width: 26, height: 26)
                            .taptionRaised(.circle, fill: .tpSurface)
                            .frame(width: railWidth, height: verticalInset)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(AppLanguagePreference.text("사이드바 닫기", "Close sidebar"))
                    .accessibilityIdentifier("mapHomeSidebarCollapseButton")
                    .position(x: railOriginX + railWidth / 2, y: verticalInset / 2)
                    .zIndex(5)
                }

            }
            .frame(
                width: interactionWidth,
                height: railHeight,
                alignment: .topLeading
            )
            .animation(smoothsPlayback ? .linear(duration: 0.26) : nil, value: minute)
            .coordinateSpace(name: "mapHomeTimeSidebarRail")
            // 바깥 틀에 contentShape를 주면 레일 왼쪽 빈 띠에 닿은 손가락이 지도 핀치에서 빠진다(PNC1105A02). 손잡이·레일이 각자 터치를 받는다.
            // 여러 구간을 골라 한 번에 정한다(UNC1111A01).
            .sheet(isPresented: Binding(get: { reviewChoices != nil }, set: { if !$0 { reviewChoices = nil } })) {
                MapHomeUnconfirmedBatchSheet(
                    segments: reviewChoices ?? [], timeLabel: { timeLabel(for: $0) },
                    onOpenOne: { onUnconfirmedReview?($0) }, onConfirm: { await onUnconfirmedBatch?($0, $1) ?? false }
                )
            }
            .sheet(isPresented: $isPatternLegendPresented) {
                MapHomeDetailPatternLegend(language: .current, categoryColorHex: categoryColorHex)
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(AppLanguagePreference.text("시간 선택", "Pick a time"))
            .accessibilityValue(timeLabel(for: minute))
        }
        .frame(width: interactionWidth)
        .onDisappear {
            if isHandleDragging || viewportDragStartMinute != nil {
                onInteractionChanged?(false)
            }
            dragStartMinute = nil
            viewportDragStartMinute = nil
            gestureBaseState = nil
            isHandleDragging = false
            nleProjection.reset()
            handleDrag.reset()
            pendingRailSegments = nil
            pinchStepOffset = 0
            pinchGate.reset()
        }
        .onChange(of: segments) { _, newSegments in
            if isTimelineInteractionActive {
                pendingRailSegments = newSegments
            } else {
                let snapshot = MapHomeTimeSidebarRailSnapshot(newSegments)
                guard railSnapshot != snapshot else { return }
                railSnapshot = snapshot
            }
        }
        .onChange(of: zoomResetToken) { _, _ in
            let reset = MapHomeTimeSidebarMath.resetState(
                selectedMinute: selectedMinute
            )
            if visibleDurationMinutes != reset.visibleDurationMinutes {
                visibleDurationMinutes = reset.visibleDurationMinutes
            }
            if visibleStartMinute != reset.visibleStartMinute {
                visibleStartMinute = reset.visibleStartMinute
            }
            nleProjection.synchronize(with: nleState)
        }
        .onChange(of: zoomStepToken) { oldValue, newValue in
            let delta = newValue - oldValue
            guard delta != 0 else { return }
            let direction = delta > 0 ? 1 : -1
            for _ in 0..<abs(delta) {
                zoomTimeline(direction: direction)
            }
        }
        .onChange(of: selectedMinute) { _, _ in
            guard !isHandleDragging, viewportDragStartMinute == nil else { return }
            let start = MapHomeTimeSidebarMath.startMinuteRevealingSelection(
                selectedMinute: selectedMinute,
                visibleStartMinute: visibleStartMinute,
                durationMinutes: visibleDurationMinutes
            )
            if start != visibleStartMinute {
                visibleStartMinute = start
            }
            nleProjection.synchronize(with: nleState)
        }
    }

    private func selectionHandle(
        minute: Int,
        y: CGFloat,
        trackX: CGFloat,
        trackHeight: CGFloat,
        railHeight: CGFloat,
        maxMinute: Int,
        visibleWindow: ClosedRange<Int>
    ) -> some View {
        let handleSize = MapHomeTimeSidebarMath.handleVisualSize
        let doubleTapHitSize = MapHomeTimeSidebarMath.handleDoubleTapHitSize(
            railWidth: railWidth,
            handleHeight: handleSize.height
        )
        let handleCenterX = MapHomeTimeSidebarMath.handleCenterX(
            trackX: trackX,
            activeRailWidth: activeRailWidth
        )
        let timeBlockCenterX = MapHomeTimeSidebarMath.selectionTimeBlockCenterX(
            railWidth: railWidth,
            railOriginX: MapHomeTimeSidebarMath.handleLaneWidth,
            trackX: trackX,
            activeRailWidth: activeRailWidth
        )
        let leadingInteractionFrame = MapHomeTimeSidebarMath.selectionHandleTouchFrame(
            side: .leading,
            leadingCenterX: handleCenterX,
            trailingCenterX: timeBlockCenterX,
            leadingHitWidth: doubleTapHitSize.width,
            trailingHitWidth: MapHomeTimeSidebarMath.selectionTimeBlockHitWidth,
            totalWidth: totalWidth
        )
        let trailingInteractionFrame = MapHomeTimeSidebarMath.selectionHandleTouchFrame(
            side: .trailing,
            leadingCenterX: handleCenterX,
            trailingCenterX: timeBlockCenterX,
            leadingHitWidth: doubleTapHitSize.width,
            trailingHitWidth: MapHomeTimeSidebarMath.selectionTimeBlockHitWidth,
            totalWidth: totalWidth
        )
        let leadingHitCenterY = MapHomeTimeSidebarMath.handleHitCenterY(
            handleCenterY: y,
            railHeight: railHeight,
            hitHeight: MapHomeTimeSidebarMath.handleDragHitHeight
        )
        let trailingHitCenterY = MapHomeTimeSidebarMath.handleHitCenterY(
            handleCenterY: y,
            railHeight: railHeight,
            hitHeight: MapHomeTimeSidebarMath.trailingHandleDragHitHeight
        )
        let fallbackActivity = MapHomeTimeSidebarActivity.majorCategory(
            "unconfirmed",
            categoryColors: categoryColors
        )
        return ZStack(alignment: .topLeading) {
            handleTimeText(minute)
            .font(.system(
                size: MapHomeTimeSidebarStyle.handleFontSize,
                weight: MapHomeTimeSidebarStyle.handleFontWeight,
                design: MapHomeTimeSidebarStyle.handleFontDesign
            ))
            .monospacedDigit()
            .foregroundStyle(MapHomeTimeSidebarStyle.handleForeground)
            .frame(
                width: MapHomeTimeSidebarMath.selectionTimeBlockWidth,
                height: 36
            )
            .taptionRaised(
                .rounded(MapHomeTimeSidebarStyle.handleCornerRadius),
                fill: MapHomeTimeSidebarStyle.handleBackground,
                line: MapHomeTimeSidebarStyle.handleBorder
            )
            .accessibilityHidden(true)
            .zIndex(2)
            .position(
                x: timeBlockCenterX,
                y: y
            )

            Rectangle()
                .fill(Color.white.opacity(0.001))
                .frame(
                    width: leadingInteractionFrame.width,
                    height: MapHomeTimeSidebarMath.handleDragHitHeight
                )
                .contentShape(Rectangle())
                .position(x: leadingInteractionFrame.midX, y: leadingHitCenterY)
                .highPriorityGesture(
                    dragGesture(
                        trackHeight: trackHeight,
                        maxMinute: maxMinute,
                        visibleWindow: visibleWindow
                    )
                )
                .zIndex(3)
                .simultaneousGesture(handleTapGesture(minute: minute, maxMinute: maxMinute))
                .accessibilityLabel(
                    activity?.accessibilityLabel ?? fallbackActivity.accessibilityLabel
                )
                .accessibilityHint(AppLanguagePreference.text("드래그하면 시간을 이동하고 두 번 탭하면 섹션 편집을 엽니다", "Drag to move the time, double tap to open the clip editor"))

            Rectangle()
                .fill(Color.white.opacity(0.001))
                .frame(
                    width: trailingInteractionFrame.width,
                    height: MapHomeTimeSidebarMath.trailingHandleDragHitHeight
                )
                .contentShape(Rectangle())
                .position(x: trailingInteractionFrame.midX, y: trailingHitCenterY)
                .highPriorityGesture(
                    dragGesture(
                        trackHeight: trackHeight,
                        maxMinute: maxMinute,
                        visibleWindow: visibleWindow
                    )
                )
                .zIndex(3)
                .simultaneousGesture(handleTapGesture(minute: minute, maxMinute: maxMinute))
                .accessibilityLabel(
                    activity?.accessibilityLabel ?? fallbackActivity.accessibilityLabel
                )
                .accessibilityHint(AppLanguagePreference.text("드래그하면 시간을 이동하고 두 번 탭하면 섹션 편집을 엽니다", "Drag to move the time, double tap to open the clip editor"))
        }
        .frame(width: totalWidth, height: railHeight)
        .zIndex(3)
    }

    private func categoryColorHex(_ id: String) -> String {
        categoryColors[id] ?? MapHomePastelPalette.hex(id)
    }

    private func timeTapGesture(
        trackHeight: CGFloat,
        maxMinute: Int,
        visibleWindow: ClosedRange<Int>
    ) -> some Gesture {
        SpatialTapGesture()
            .onEnded { value in
                let minute = MapHomeTimeSidebarMath.minuteByLocation(
                    y: value.location.y,
                    trackHeight: trackHeight,
                    verticalInset: verticalInset,
                    maxMinute: maxMinute,
                    visibleStartMinute: visibleWindow.lowerBound,
                    visibleDurationMinutes: visibleWindow.upperBound - visibleWindow.lowerBound
                )
                publish(minute)
            }
    }

    private func dragGesture(
        trackHeight: CGFloat,
        maxMinute: Int,
        visibleWindow: ClosedRange<Int>
    ) -> some Gesture {
        DragGesture(
            minimumDistance: MapHomeTimeSidebarMath.handleDragMinimumDistance,
            coordinateSpace: .named("mapHomeTimeSidebarRail")
        )
            .onChanged { value in
                if !isHandleDragging {
                    isHandleDragging = true
                    onInteractionChanged?(true)
                }
                if dragStartMinute == nil {
                    dragStartMinute = min(max(selectedMinute, 0), maxMinute)
                    let base = nleState
                    gestureBaseState = base
                    nleProjection.begin(with: base)
                    handleDrag.begin(
                        with: base,
                        nowUptime: ProcessInfo.processInfo.systemUptime
                    )
                }
                let nowUptime = ProcessInfo.processInfo.systemUptime
                guard let projected = handleDrag.projectedState(
                    locationY: value.location.y,
                    trackHeight: trackHeight,
                    verticalInset: verticalInset,
                    maxMinute: maxMinute,
                    nowUptime: nowUptime
                ) else { return }
                render(projected, nowUptime: nowUptime)
            }
            .onEnded { value in
                let nowUptime = ProcessInfo.processInfo.systemUptime
                if let handleProjected = handleDrag.projectedState(
                    locationY: value.location.y,
                    trackHeight: trackHeight,
                    verticalInset: verticalInset,
                    maxMinute: maxMinute,
                    nowUptime: nowUptime
                ) {
                    let projected: MapHomeTimeSidebarNLEState
                    if visibleDurationMinutes < MapHomeTimeSidebarMath.fullDayMinutes {
                        projected = MapHomeTimeSidebarNLEState(
                            selectedMinute: handleProjected.selectedMinute,
                            visibleStartMinute: MapHomeTimeSidebarMath.startMinute(
                                centerMinute: handleProjected.selectedMinute,
                                durationMinutes: handleProjected.visibleDurationMinutes
                            ),
                            visibleDurationMinutes: handleProjected.visibleDurationMinutes
                        )
                    } else {
                        projected = handleProjected
                    }
                    render(projected, nowUptime: nowUptime, force: true)
                }
                dragStartMinute = nil
                isHandleDragging = false
                gestureBaseState = nil
                handleDrag.reset()
                commitPendingRailSnapshot()
                onInteractionChanged?(false)
            }
    }

    /// 손잡이 탭 한 경로: 한 번이면 그 시각을 한 번만 알리고, 가까이 연달아 두 번이면 섹션 편집을 연다.
    /// 드래그는 4pt 움직여야 시작하므로 탭이 드래그 종료로 한 번 더 알려지지 않는다(PRF1101A01).
    private func handleTapGesture(minute: Int, maxMinute: Int) -> some Gesture {
        SpatialTapGesture().onEnded { value in
            let now = ProcessInfo.processInfo.systemUptime
            let tappedMinute = min(max(minute, 0), maxMinute)
            guard handleDoubleTapDetector.registerEnd(
                startUptime: now, endUptime: now, translation: .zero, location: value.location
            ) else { return publish(tappedMinute) }
            TaptionPlanDiagnosticsLogger.shared.record("sidebar_double_tap", metrics: ["minute": Double(tappedMinute)])
            onSectionEdit?(tappedMinute)
        }
    }

    private func viewportDragGesture(trackHeight: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 4)
            .onChanged { value in
                guard visibleDurationMinutes < MapHomeTimeSidebarMath.fullDayMinutes,
                      !isHandleDragging else { return }
                if viewportDragStartMinute == nil {
                    viewportDragStartMinute = visibleStartMinute
                    onInteractionChanged?(true)
                    let base = nleState
                    gestureBaseState = base
                    nleProjection.begin(with: base)
                }
                let nowUptime = ProcessInfo.processInfo.systemUptime
                let base = gestureBaseState ?? nleState
                render(
                    MapHomeTimeSidebarViewportProjection.state(
                        from: base,
                        translation: value.translation.height,
                        trackHeight: trackHeight,
                        verticalInset: verticalInset,
                        maxMinute: MapHomeTimeSidebarMath.maximumSelectableMinute(for: date, now: Date()),
                        sensitivity: MapHomeTimeSidebarMath.standardDragSensitivity
                    ),
                    nowUptime: nowUptime
                )
            }
            .onEnded { value in
                let base = gestureBaseState ?? nleState
                render(
                    MapHomeTimeSidebarViewportProjection.state(
                        from: base,
                        translation: value.translation.height,
                        trackHeight: trackHeight,
                        verticalInset: verticalInset,
                        maxMinute: MapHomeTimeSidebarMath.maximumSelectableMinute(for: date, now: Date()),
                        sensitivity: MapHomeTimeSidebarMath.standardDragSensitivity
                    ),
                    nowUptime: ProcessInfo.processInfo.systemUptime,
                    force: true
                )
                viewportDragStartMinute = nil
                gestureBaseState = nil
                commitPendingRailSnapshot()
                onInteractionChanged?(false)
            }
    }

    private func zoomTimeline(direction: Int) {
        let duration = MapHomeTimeSidebarMath.duration(
            afterZoomStep: direction,
            from: visibleDurationMinutes
        )
        guard duration != visibleDurationMinutes else { return }
        let maxMinute = MapHomeTimeSidebarMath.maximumSelectableMinute(for: date, now: Date())
        let selected = min(max(selectedMinute, 0), maxMinute)
        visibleDurationMinutes = duration
        visibleStartMinute = MapHomeTimeSidebarMath.startMinute(
            centerMinute: selected,
            durationMinutes: duration
        )
        viewportDragStartMinute = nil
        nleProjection.synchronize(with: nleState)
    }

    private var timelineMagnificationGesture: some Gesture {
        MagnificationGesture()
            .onChanged { scale in
                let offset = MapHomeTimeSidebarPinchMath.stepOffset(
                    magnification: scale
                )
                guard offset != pinchStepOffset else { return }
                // 걸러진 마지막 단계는 창 끝에 한 번 반영한다(손가락이 멈춰도 다음 입력을 기다리지 않음, PRF1101A01).
                pinchGate.deliver = { applyPinchStepOffset($0) }
                pinchGate.submit(offset)
            }
            .onEnded { scale in
                pinchGate.reset()
                applyPinchStepOffset(MapHomeTimeSidebarPinchMath.stepOffset(magnification: scale))
                pinchStepOffset = 0
            }
    }

    private func applyPinchStepOffset(_ offset: Int) {
        let delta = offset - pinchStepOffset
        for _ in 0..<abs(delta) {
            zoomTimeline(direction: delta > 0 ? 1 : -1)
        }
        pinchStepOffset = offset
    }

    private func publish(_ minute: Int) {
        let state = MapHomeTimeSidebarNLEState(
            selectedMinute: min(
                max(minute, 0),
                MapHomeTimeSidebarMath.maximumSelectableMinute(for: date, now: Date())
            ),
            visibleStartMinute: visibleStartMinute,
            visibleDurationMinutes: visibleDurationMinutes
        )
        apply(state)
    }

    private func render(
        _ state: MapHomeTimeSidebarNLEState,
        nowUptime: TimeInterval,
        force: Bool = false
    ) {
        let rendered = force
            ? nleProjection.finish(with: state, nowUptime: nowUptime)
            : nleProjection.submit(state, nowUptime: nowUptime)
        guard let rendered else { return }
        apply(rendered)
    }

    private func apply(_ state: MapHomeTimeSidebarNLEState) {
        let viewportChanged = visibleStartMinute != state.visibleStartMinute
            || visibleDurationMinutes != state.visibleDurationMinutes
        let selectionChanged = selectedMinute != state.selectedMinute
        if viewportChanged {
            if visibleStartMinute != state.visibleStartMinute {
                visibleStartMinute = state.visibleStartMinute
            }
            if visibleDurationMinutes != state.visibleDurationMinutes {
                visibleDurationMinutes = state.visibleDurationMinutes
            }
        }
        if selectionChanged {
            selectedMinute = state.selectedMinute
        }
    }

    private var isTimelineInteractionActive: Bool {
        isHandleDragging || viewportDragStartMinute != nil
    }

    private func commitPendingRailSnapshot() {
        guard !isTimelineInteractionActive,
              let pendingRailSegments else { return }
        railSnapshot = MapHomeTimeSidebarRailSnapshot(pendingRailSegments)
        self.pendingRailSegments = nil
    }

    private func draggedState(
        base: MapHomeTimeSidebarNLEState,
        translation: CGFloat,
        trackHeight: CGFloat,
        maxMinute: Int,
        sensitivity: CGFloat
    ) -> MapHomeTimeSidebarNLEState {
        MapHomeTimeSidebarDragProjection.state(
            from: base,
            translation: translation,
            trackHeight: trackHeight,
            maxMinute: maxMinute,
            sensitivity: sensitivity
        )
    }

    private var nleState: MapHomeTimeSidebarNLEState {
        MapHomeTimeSidebarNLEState(
            selectedMinute: selectedMinute,
            visibleStartMinute: visibleStartMinute,
            visibleDurationMinutes: visibleDurationMinutes
        )
    }

    private var timeFormat: MapHomeSidebarTimeFormat {
        MapHomeSidebarTimeFormat(rawValue: timeFormatRaw) ?? .twentyFourHour
    }

    private func timeLabel(for minute: Int) -> String {
        timeFormat.timeLabel(minute)
    }

    /// 손잡이 시각. 12시간이면 칸(44pt)이 좁아 오전·오후를 위에 작게 적는다.
    @ViewBuilder
    private func handleTimeText(_ minute: Int) -> some View {
        if timeFormat == .twelveHour {
            VStack(spacing: -1) {
                Text(minute / 60 % 24 < 12 ? MapHomeLanguage.current.text("오전", "AM") : MapHomeLanguage.current.text("오후", "PM"))
                    .font(.taptionFixed(size: TaptionType.scaled(TaptionType.snapped(8)), weight: .bold))
                Text(timeFormat.timeLabel(minute, includesPeriod: false))
            }
        } else {
            Text(timeLabel(for: minute))
        }
    }

    /// 눈금 글자. 정시는 시 글자, 그 사이는 시:분. 12시간이면 칸이 좁아 오전·오후는 정시 글자에만 적는다.
    private func rulerLabel(_ minute: Int) -> String {
        minute.isMultiple(of: 60) && timeFormat == .twelveHour
            ? timeFormat.hourLabel(minute / 60)
            : timeFormat.timeLabel(minute, includesPeriod: false)
    }

}

struct MapHomeTimeRulerLabels: Equatable, Sendable {
    let hours: [Int]
    let minutes: [Int]
}

struct MapHomeTimeRulerRow: Identifiable, Equatable, Sendable {
    let minute: Int
    let hour: Int?
    let minuteComponent: Int?

    var id: Int { minute }
}

private func unconfirmedGroupLabel(start: String, end: String, count: Int) -> String {
    count == 1
        ? AppLanguagePreference.text("미확인 구간 \(start)–\(end) 입력", "Enter unconfirmed interval \(start)–\(end)")
        : AppLanguagePreference.text("미확인 구간 \(count)개 선택", "Choose from \(count) unconfirmed intervals")
}
