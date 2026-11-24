import SwiftUI

/// 행동 구간 편집의 경계 손잡이·자르기·스크롤·확대 제스처.
extension MapHomeSectionEditSheet {
    func boundaryHandle(
        isStart: Bool,
        x: CGFloat,
        width: CGFloat,
        height: CGFloat
    ) -> some View {
        Capsule()
            .fill(Color.white)
            .overlay(Capsule().stroke(Color.tpInk.opacity(0.25), lineWidth: 1))
            .frame(
                width: width - 20,
                height: MapHomeSectionEditLayout.boundaryHandleHeight
            )
            .contentShape(Rectangle().inset(by: -12))
            .position(
                x: x + width / 2,
                y: MapHomeSectionEditLayout.handleCenterY(
                    boundaryY: yPosition(
                        isStart ? startMinute : endMinute,
                        height: height
                    ),
                    frameHeight: height
                )
            )
            .highPriorityGesture(
                boundaryDragGesture(isStart: isStart, trackHeight: height)
            )
    }

    func cutDragGesture(trackHeight: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                updateCutMinute(
                    translation: value.translation.height,
                    trackHeight: trackHeight,
                    isFinal: false
                )
            }
            .onEnded { value in
                updateCutMinute(
                    translation: value.translation.height,
                    trackHeight: trackHeight,
                    isFinal: true
                )
                cutDragBaseMinute = nil
                lastDragPublishUptime = 0
            }
    }

    private func updateCutMinute(
        translation: CGFloat,
        trackHeight: CGFloat,
        isFinal: Bool
    ) {
        if cutDragBaseMinute == nil {
            cutDragBaseMinute = cutMinute
        }
        guard let cutDragBaseMinute else { return }
        let uptime = ProcessInfo.processInfo.systemUptime
        guard MapHomeSectionBoundaryMath.shouldPublish(
            lastUptime: lastDragPublishUptime,
            currentUptime: uptime,
            isFinal: isFinal
        ) else { return }
        lastDragPublishUptime = uptime
        let delta = Int(
            (translation / max(trackHeight, 1)
                * CGFloat(viewport.durationMinutes)).rounded()
        )
        cutMinute = min(
            max(cutDragBaseMinute + delta, selection.segment.startMinute + 1),
            selection.segment.endMinute - 1
        )
    }

    private func boundaryDragGesture(
        isStart: Bool,
        trackHeight: CGFloat
    ) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                isHandleDragging = true
                updateBoundary(
                    translation: value.translation.height,
                    isStart: isStart,
                    trackHeight: trackHeight,
                    isFinal: false
                )
            }
            .onEnded { value in
                updateBoundary(
                    translation: value.translation.height,
                    isStart: isStart,
                    trackHeight: trackHeight,
                    isFinal: true
                )
                isHandleDragging = false
                dragBaseMinute = nil
                lastDragPublishUptime = 0
            }
    }

    private func updateBoundary(
        translation: CGFloat,
        isStart: Bool,
        trackHeight: CGFloat,
        isFinal: Bool
    ) {
        if dragBaseMinute == nil {
            dragBaseMinute = isStart ? startMinute : endMinute
        }
        guard let dragBaseMinute else { return }
        let uptime = ProcessInfo.processInfo.systemUptime
        guard MapHomeSectionBoundaryMath.shouldPublish(
            lastUptime: lastDragPublishUptime,
            currentUptime: uptime,
            isFinal: isFinal
        ) else { return }
        lastDragPublishUptime = uptime
        let projectedMinute = MapHomeSectionBoundaryMath.minute(
            baseMinute: dragBaseMinute,
            translation: translation,
            trackHeight: trackHeight,
            visibleRange: visibleRange,
            limit: isStart ? endMinute : startMinute,
            isStart: isStart
        )
        let minute = isStart
            ? max(projectedMinute, selection.segment.startMinute)
            : min(projectedMinute, selection.segment.endMinute)
        if isStart {
            if startMinute != minute { startMinute = minute }
        } else if endMinute != minute {
            endMinute = minute
        }
    }

    /// 세로로 끌면 보이는 시간 범위를 옮긴다(확대된 상태에서 위아래로 스크롤).
    func sectionPanGesture(height: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 12)
            .onChanged { value in
                guard !isHandleDragging,
                      abs(value.translation.height) > abs(value.translation.width) else { return }
                if panOrigin == nil { panOrigin = viewport }
                guard let panOrigin else { return }
                let minutesPerPoint = CGFloat(panOrigin.durationMinutes) / max(height, 1)
                let shift = Int((-value.translation.height * minutesPerPoint).rounded())
                let maxStart = 1_440 - panOrigin.durationMinutes
                let next = MapHomeSectionViewportState(
                    startMinute: min(max(panOrigin.startMinute + shift, 0), maxStart),
                    durationMinutes: panOrigin.durationMinutes
                )
                if viewport != next { viewport = next }
            }
            .onEnded { _ in
                panOrigin = nil
            }
    }

    func sectionMagnifyGesture(
        height: CGFloat
    ) -> some Gesture {
        MagnifyGesture(minimumScaleDelta: 0.005)
            .onChanged { value in
                if magnifyOrigin == nil {
                    magnifyOrigin = viewport
                }
                guard let magnifyOrigin else { return }
                let uptime = ProcessInfo.processInfo.systemUptime
                guard MapHomeSectionBoundaryMath.shouldPublish(
                    lastUptime: lastMagnifyPublishUptime,
                    currentUptime: uptime,
                    isFinal: false
                ) else { return }
                lastMagnifyPublishUptime = uptime
                viewport = MapHomeSectionViewportMath.zoomed(
                    from: magnifyOrigin,
                    magnification: value.magnification,
                    anchorY: value.startLocation.y,
                    height: height
                )
            }
            .onEnded { value in
                if let magnifyOrigin {
                    viewport = MapHomeSectionViewportMath.zoomed(
                        from: magnifyOrigin,
                        magnification: value.magnification,
                        anchorY: value.startLocation.y,
                        height: height
                    )
                }
                self.magnifyOrigin = nil
                lastMagnifyPublishUptime = 0
            }
    }
}
