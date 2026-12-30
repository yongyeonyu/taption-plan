import CoreGraphics

/// 공통 시즌 장식과 고양이별 의상. 그림은 장면 진입 시 한 번 읽고 자세마다 같은 원본을 쓴다.
struct HwarangSeasonLook: Equatable, Sendable {
    struct Garment: Equatable, Sendable {
        let hat: CGImage
        let body: CGImage
        var neckOnRight = false

        static func == (lhs: Self, rhs: Self) -> Bool {
            lhs.hat === rhs.hat && lhs.body === rhs.body && lhs.neckOnRight == rhs.neckOnRight
        }
    }
    var wardrobe: [String: Garment] = [:]
    var redNose = false
    /// 목도리 자리에 망토를 그린다(`scarf` 색을 망토 천 색으로 쓴다).
    var cape = false
    var scarf: HwarangClothStyle?
    var ribbon: HwarangClothStyle?
    /// 모자가 팩 것인지. 상대 고양이에게는 팩이 준 것만 입힌다(SEA1120A02).
    var hat = false
    /// 여행 날의 관광객 선글라스(TRL1204A01). 눈을 감는 자세에도 쓴 채로 둔다(감을 때마다 사라지면 깜빡여 보인다).
    var sunglasses = false

    var isEmpty: Bool { wardrobe.isEmpty && !hat && !redNose && !sunglasses && scarf == nil && ribbon == nil }
}

/// 여행 날의 관광객 차림(TRL1204A01, 대표 지시 2026-12-04): 선글라스와 화려한 목도리·꼬리 리본.
/// 고른 날이 여행 기간 안이면 지도·재생·영상의 고양이 셋이 모두 입는다. 시즌 팩의 빨간 코와 모자는 그대로 둔다.
@MainActor
enum HwarangTouristLook {
    /// 고른 날이 여행 기간 안인지. `MapHomeView`가 날짜·여행 목록이 바뀔 때 맞춘다.
    static var isOn = false

    static let scarf = HwarangClothStyle(base: 0xFF5FA2, shade: 0xD9417F, accent: 0xFFE14D, trim: 0x19C3B1, pattern: .dots)
    static let ribbon = HwarangClothStyle(base: 0x19C3B1, shade: 0x0F9C8E, accent: 0xFFE14D, trim: 0xFF5FA2, pattern: .zigzag)

    /// 여행 날이면 시즌 복장 위에 관광객 차림을 덮고, 아니면 받은 것을 그대로 돌려준다.
    static func look(over season: HwarangSeasonLook?) -> HwarangSeasonLook? {
        guard isOn else { return season }
        return applied(to: season)
    }

    static func applied(to season: HwarangSeasonLook?) -> HwarangSeasonLook {
        var look = season ?? HwarangSeasonLook()
        look.sunglasses = true
        look.cape = false
        look.scarf = scarf
        look.ribbon = ribbon
        return look
    }
}

extension HwarangPainter {
    var garment: HwarangSeasonLook.Garment? { seasonLook?.wardrobe[coat.wardrobeID] }

    /// 원본의 목깃을 어깨 쪽에 놓는다. 왼쪽을 볼 때는 고양이 전체의 반전을 그대로 따른다.
    private func drawSuit(_ suit: HwarangSeasonLook.Garment, center: CGPoint, size: CGSize, angle: CGFloat) {
        if suit.neckOnRight {
            drawGarment(suit.body, center: center, size: size, angle: angle)
        } else {
            drawGarment(suit.body, center: center, size: CGSize(width: size.height, height: size.width),
                        angle: angle + .pi / 2)
        }
    }

    /// 옷의 중심과 기울기를 몸의 현재 자세에서 얻는다. 고개와 꼬리는 각자 기존 관절을 따른다.
    func drawGarment(_ image: CGImage, center: CGPoint, size: CGSize, angle: CGFloat = 0) {
        c.saveGState()
        c.translateBy(x: center.x, y: center.y)
        c.rotate(by: angle)
        c.scaleBy(x: 1, y: -1)
        c.draw(image, in: CGRect(x: -size.width / 2, y: -size.height / 2, width: size.width, height: size.height))
        c.restoreGState()
    }

    /// 코 자리(`mx`, `my`)에 빨간 코를 얹는다. 작은 크기에서도 보이게 분홍 코보다 크게 그린다.
    func drawRedNose(x: CGFloat, y: CGFloat, lineWidth: CGFloat) {
        fill(0xE5392F); stroke(outline, max(lineWidth * 0.55, 0.9))
        c.beginPath(); circle(x, y - 1.5, 1.75); c.drawPath(using: .fillStroke)
        fill(0xB82A22); c.beginPath(); oval(x + 0.4, y - 0.6, 1.1, 0.5); c.fillPath()
        fill(white, 0.9); c.beginPath(); oval(x - 0.6, y - 2.3, 0.6, 0.4); c.fillPath()
    }

    /// 두 눈 자리를 덮는 선글라스. `left`·`right`는 눈 중심, `rightScale`은 고개를 돌렸을 때 먼 쪽 눈의 가로 비율.
    func drawSunglasses(left: CGFloat, right: CGFloat, y: CGFloat, rightScale: CGFloat, lineWidth: CGFloat) {
        let frame = max(lineWidth * 0.7, 1.1)
        // 고개를 많이 돌리면 먼 쪽 렌즈가 얼굴선을 넘지 않게 더 좁힌다.
        let rightScale = min(rightScale, max(0.45, (18.4 - right) / 6.7))
        let lenses: [(x: CGFloat, s: CGFloat)] = [(left, 1), (right, rightScale)]
        // 다리(귀 쪽)와 코걸이.
        stroke(outline, frame * 1.15); c.beginPath()
        c.move(to: P(left - 6.5, y - 1.4)); c.addLine(to: P(min(left - 9, -19.5), y - 2.6))
        if right + 6.5 * rightScale < 19 { c.move(to: P(right + 6.5 * rightScale, y - 1.4)); c.addLine(to: P(19.5, y - 2.6)) }
        c.move(to: P(left + 6.2, y - 1.8)); c.addQuadCurve(to: P(right - 6.2 * rightScale, y - 1.8), control: P((left + right) / 2, y - 4.2))
        c.strokePath()
        for lens in lenses {
            fill(0x14171F); stroke(outline, frame)
            c.beginPath(); oval(lens.x, y + 0.2, 6.7 * lens.s, 5.9); c.drawPath(using: .fillStroke)
            // 아래쪽 푸른 반사와 위쪽 빛줄기.
            fill(0x3F7FD0, 0.42); c.beginPath(); oval(lens.x, y + 2.5, 4.8 * lens.s, 2.8); c.fillPath()
            stroke(white, 1.3, 0.7); c.beginPath()
            c.move(to: P(lens.x - 3.8 * lens.s, y - 1.2)); c.addLine(to: P(lens.x - 1.2 * lens.s, y - 3.6))
            c.strokePath()
        }
    }
}

/// 망토를 몸 자세에 따라 세 가지로 나눠 그린다(SEA1119A01).
/// - 누운·엎드린·책상 자세(`paintSeasonCape(clip:)`): 몸통이 가로로 길게 놓여 몸통 위쪽 반을 어깨에서 엉덩이까지 덮는다.
/// - 서거나 걷는 자세(`paintSeasonCape(blobs:spine:radius:upright: false)`): 등뼈선을 따라 등과 옆구리 위쪽 절반을 덮는다.
/// - 앉아서 다리를 든(그루밍) 자세(`upright: true`): 몸이 세워져 등 쪽 전체와 옆구리 대부분을 덮는다.
extension HwarangPainter {
    /// 누운 자세: 몸통 모양 안에서 등과 옆구리를 덮는 빨간 망토 천(하얀 털단 포함).
    func paintSeasonCape(clip: () -> Void) {
        if let garment {
            c.saveGState()
            clip()
            let bounds = c.boundingBoxOfPath
            c.clip()
            drawSuit(garment, center: P(bounds.midX, bounds.midY),
                     size: CGSize(width: bounds.width * 1.14, height: bounds.height * 1.65), angle: 0)
            c.restoreGState()
            return
        }
        guard let look = seasonLook, look.cape, let cloth = look.scarf else { return }
        c.saveGState(); clip(); c.clip()
        fill(cloth.base); c.beginPath(); oval(35, 70, 36, 17); c.fillPath()
        fill(cloth.shade, 0.55); c.beginPath(); oval(26, 80, 30, 9); c.fillPath()           // 아래·뒤쪽 그늘
        fill(white, 0.22); c.beginPath(); oval(44, 62, 20, 3.2); c.fillPath()                // 등 위쪽 빛
        stroke(0x1E120A, 0.9, 0.22); c.beginPath()
        for x: CGFloat in [20, 32, 44] { c.move(to: P(x, 62)); c.addQuadCurve(to: P(x - 3, 84), control: P(x + 2, 74)) }
        c.strokePath()
        var spots: [CGPoint] = stride(from: CGFloat(4), through: 62, by: 6.2).map { P($0, 85.5 - 1.2 * sin(($0 - 4) / 58 * .pi)) }
        spots += stride(from: CGFloat(62), through: 85, by: 5.5).map { P(1.5, $0) }
        furTrim(spots)
        c.restoreGState()
    }

    /// 서거나 걷거나(upright false) 앉아서 다리를 든(true) 자세: 등뼈선(`spine`: 엉덩이 → 어깨)과 몸 두께(`radius`)로 망토를 얹는다.
    func paintSeasonCape(blobs: [Blob], spine: [CGPoint], radius: (CGFloat) -> CGFloat, upright: Bool) {
        if let garment, let hip = spine.first, let shoulder = spine.last {
            let dx = shoulder.x - hip.x, dy = shoulder.y - hip.y
            let angle = atan2(dy, dx)
            let width = max(42, min(72, hypot(dx, dy) + radius(0) + radius(1)))
            let height = min(62, (radius(0) + radius(1)) * 1.76) * coat.bodyHeight
            let mid = spine[spine.count / 2]
            if upright {
                // 다리를 들고 등을 말면 어깨와 엉덩이를 잇는 선은 얼굴 밑으로 숨는다.
                // 실제 등 굴곡을 중심으로 몸 안에서만 천을 펼친다.
                c.saveGState()
                c.beginPath()
                addBlobs(blobs)
                c.clip()
                let back = P(lerp(mid.x, shoulder.x, 0.36), mid.y)
                drawSuit(garment, center: back, size: CGSize(width: width * 1.2, height: radius(0.5) * 3.5),
                         angle: angle)
                c.restoreGState()
                return
            }
            let center = P((mid.x + (hip.x + shoulder.x) / 2) / 2, (mid.y + (hip.y + shoulder.y) / 2) / 2)
            drawSuit(garment, center: center, size: CGSize(width: width, height: height), angle: angle)
            return
        }
        guard let look = seasonLook, look.cape, let cloth = look.scarf, spine.count >= 3 else { return }
        let count = spine.count
        // 등 쪽 법선: 왼쪽·위쪽(고양이는 오른쪽을 본다)을 향하는 수직 방향.
        func normal(_ i: Int) -> CGPoint {
            let a = spine[max(i - 1, 0)], b = spine[min(i + 1, count - 1)]
            let len = max(hypot(b.x - a.x, b.y - a.y), 0.01), n = P(-(b.y - a.y) / len, (b.x - a.x) / len)
            return (-n.y - n.x * 0.7) >= (n.y + n.x * 0.7) ? n : P(-n.x, -n.y)
        }
        // 몸이 세워진(앉은·밥 먹는) 자세는 등뼈선이 가파르다: 세워진 자세와 같은 방식(등 쪽 거의 전체)으로 덮는다.
        let steep = abs(spine[count - 1].y - spine[0].y) > abs(spine[count - 1].x - spine[0].x) * 0.55
        let coverage: CGFloat = (upright || steep) ? 0.95 : 0.72     // 몸 두께 중 등에서 아래로 덮는 비율
        var upper: [CGPoint] = [], lower: [CGPoint] = []
        // 엉덩이 끝을 조금 더 뒤로 연장해 엉덩이를 감싼다.
        let first = spine[0], second = spine[1], tail = P(first.x - (second.x - first.x) * 0.9, first.y - (second.y - first.y) * 0.9)
        for (k, q) in ([tail] + spine).enumerated() {
            let i = max(k - 1, 0), u = CGFloat(i) / CGFloat(count - 1), r = radius(u), n = normal(i)
            upper.append(P(q.x + n.x * (r + 1.8), q.y + n.y * (r + 1.8)))
            let drop = r * (1 - 2 * coverage)
            lower.append(P(q.x + n.x * drop, q.y + n.y * drop))
        }
        c.saveGState(); c.beginPath(); addBlobs(blobs); c.clip()
        func polygon(_ points: [CGPoint]) { c.beginPath(); c.move(to: points[0]); for q in points.dropFirst() { c.addLine(to: q) }; c.closePath() }
        fill(cloth.base); polygon(upper + lower.reversed()); c.fillPath()
        fill(cloth.shade, 0.5); polygon(lower + zip(lower, upper).map { P(lerp($0.x, $1.x, 0.55), lerp($0.y, $1.y, 0.55)) }.reversed()); c.fillPath()
        stroke(0x1E120A, 0.9, 0.22); c.beginPath()
        for i in stride(from: 2, to: count, by: 3) { c.move(to: upper[i]); c.addQuadCurve(to: lower[i], control: P(lerp(upper[i].x, lower[i].x, 0.5) + 1.5, lerp(upper[i].y, lower[i].y, 0.5))) }
        c.strokePath()
        // 털단: 아래 가장자리와 엉덩이 쪽 끝.
        var spots = lower.enumerated().filter { $0.offset % 2 == 0 }.map { $0.element }
        let rump = (upper[0], lower[0])
        spots += (0...1).map { P(lerp(rump.0.x, rump.1.x, CGFloat($0) * 0.6), lerp(rump.0.y, rump.1.y, CGFloat($0) * 0.6)) }
        furTrim(spots)
        c.restoreGState()
    }

    /// 하얀 털단: 겹친 동그라미(윤곽 → 털색).
    private func furTrim(_ spots: [CGPoint]) {
        for pass in 0..<2 {
            for p in spots {
                if pass == 0 { fill(outline); c.beginPath(); circle(p.x, p.y, 4.5); c.fillPath() } else { fill(0xFFFDF8); c.beginPath(); circle(p.x, p.y, 3.5); c.fillPath() }
            }
        }
    }
}

extension HwarangPainter {
    /// 엉덩이 그루밍 자세의 작은 X 표시. 어두운 털(윤복이) 위에서도 보이게 진한 윤곽을 두르고 밝은 분홍빨강으로 칠한다.
    func drawRumpMark(at mark: CGPoint) {
        let r: CGFloat = 2.9
        c.setLineCap(.round)
        for (hex, width) in [(outline, CGFloat(3.9)), (0xFF4F78, CGFloat(2.0))] {
            stroke(hex, width); c.beginPath()
            c.move(to: P(mark.x - r, mark.y - r)); c.addLine(to: P(mark.x + r, mark.y + r))
            c.move(to: P(mark.x + r, mark.y - r)); c.addLine(to: P(mark.x - r, mark.y + r)); c.strokePath()
        }
    }
}
