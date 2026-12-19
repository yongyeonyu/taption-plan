import SwiftUI

// `MapHomeTimeSidebar`가 쓰는 작은 조각들. 본문 파일이 1,200줄을 넘지 않게 옮겼다(REF1130A03).

extension View {
    /// 반투명 면 + 홈 화면 공통 테두리(BRD1111A01). 리퀴드 글래스는 가장자리 굴절 띠가 두꺼워 보여 쓰지 않는다(UIX1101B01, 대표).
    func mapHomeGlass<S: Shape>(in shape: S) -> some View {
        background(Color.tpGlassTint, in: shape)
            .background(.ultraThinMaterial, in: shape)
            .overlay(shape.stroke(Color.tpLine, lineWidth: TaptionBorder.width))
    }

    @ViewBuilder func flattened(_ isOn: Bool) -> some View {
        #if DEBUG || BENCH
        if isOn && ProcessInfo.processInfo.arguments.contains("-benchRasterRail") {
            drawingGroup()
        } else if isOn {
            compositingGroup()
        } else {
            self
        }
        #else
        if isOn { compositingGroup() } else { self }
        #endif
    }
}

struct MapHomeUnconfirmedChecker: View {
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

func unconfirmedGroupLabel(start: String, end: String, count: Int) -> String {
    count == 1
        ? AppLanguagePreference.text("미확인 구간 \(start)–\(end) 입력", "Enter unconfirmed interval \(start)–\(end)")
        : AppLanguagePreference.text("미확인 구간 \(count)개 선택", "Choose from \(count) unconfirmed intervals")
}
