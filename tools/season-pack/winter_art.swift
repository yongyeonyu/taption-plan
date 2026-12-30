// 2판의 집 그림. 앱은 완성된 PNG만 읽고 전구와 연도만 기존대로 그린다.
// winter_pack.mjs에서 실행한다. 그림을 만든 뒤 매니페스트 해시를 함께 갱신한다.
import AppKit

typealias N = CGFloat
typealias P = CGPoint
let space = CGColorSpace(name: CGColorSpace.sRGB)!
let seed = URL(fileURLWithPath: CommandLine.arguments[1])
let christmas = seed.appendingPathComponent("christmas/2")
let newYear = seed.appendingPathComponent("newyear/2")
let ivory = 0xFFFAE2
let gold = 0xFFC950
let ink = 0x352135
func color(_ hex: Int, _ alpha: N = 1) -> CGColor {
    CGColor(srgbRed: N(hex >> 16) / 255, green: N(hex >> 8 & 255) / 255, blue: N(hex & 255) / 255, alpha: alpha)
}

struct Art {
    let c: CGContext
    init(_ size: Int = 512) {
        c = CGContext(
            data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
            space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.translateBy(x: 0, y: N(size))
        c.scaleBy(x: N(size) / 512, y: -N(size) / 512)
        c.setLineJoin(.round)
        c.setLineCap(.round)
    }

    func save(_ url: URL) throws {
        let bitmap = NSBitmapImageRep(cgImage: c.makeImage()!)
        try bitmap.representation(using: .png, properties: [:])!.write(to: url, options: .atomic)
    }

    func paint(_ path: CGPath, _ colors: [Int]) {
        c.saveGState()
        c.addPath(path)
        if colors.count == 1 {
            c.setFillColor(color(colors[0]))
            c.fillPath()
        } else {
            let b = path.boundingBoxOfPath
            c.clip()
            let gradient = CGGradient(colorsSpace: space, colors: colors.map { color($0) } as CFArray, locations: nil)!
            c.drawLinearGradient(gradient, start: P(x: b.midX, y: b.minY), end: P(x: b.midX, y: b.maxY), options: [])
        }
        c.restoreGState()
    }

    func glow(_ x: N, _ y: N, _ r: N, _ tint: Int, _ alpha: N) {
        let g = CGGradient(
            colorsSpace: space, colors: [color(tint, alpha), color(tint, 0)] as CFArray, locations: nil)!
        let p = P(x: x, y: y)
        c.drawRadialGradient(g, startCenter: p, startRadius: 0, endCenter: p, endRadius: r, options: [])
    }

    func oval(_ x: N, _ y: N, _ w: N, _ h: N, _ colors: Int...) {
        paint(CGPath(ellipseIn: CGRect(x: x - w, y: y - h, width: 2 * w, height: 2 * h), transform: nil), colors)
    }

    func box(_ x: N, _ y: N, _ w: N, _ h: N, _ r: N, _ colors: Int...) {
        paint(
            CGPath(
                roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerWidth: r, cornerHeight: r, transform: nil),
            colors)
    }

    func line(_ points: [N], _ tint: Int, _ width: N) {
        let path = CGMutablePath()
        for i in stride(from: 0, to: points.count, by: 2) {
            let pt = P(x: points[i], y: points[i + 1])
            if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
        }
        if width == 0 {
            path.closeSubpath()
            paint(path, [tint])
            return
        }
        c.addPath(path)
        c.setStrokeColor(color(tint))
        c.setLineWidth(width)
        c.strokePath()
    }

    func star(_ x: N, _ y: N, _ r: N, _ tint: Int, tips: Int = 4) {
        var points = [N]()
        for i in 0..<(2 * tips) {
            let a = N(i) * .pi / N(tips)
            let d = i.isMultiple(of: 2) ? r : r * (tips == 5 ? 0.52 : 0.32)
            points += [x + sin(a) * d, y - cos(a) * d]
        }
        line(points, tint, 0)
    }

    func parcel(_ x: N, _ y: N, _ w: N, _ light: Int, _ dark: Int) {
        let h = w * 0.77
        box(x - w / 2, y, w, h, 7, light, dark)
        box(x - w / 2 - 3, y, w + 6, h / 3, 5, light, dark)
        box(x - w / 10, y, w / 5, h, 2, ivory, gold, 0xE79018)
        for sign: N in [-1, 1] {
            oval(x + sign * w / 7, y - 4, w / 6, w / 10, ivory, gold, 0xD67C19)
            oval(x + sign * w / 7, y - 3, w / 12, w / 25, 0xD6741D)
        }
        oval(x, y - 3, w / 12, w / 12, ivory, gold)
    }

    func kitten() {
        // 중앙 연도 칸을 비우고 오른쪽에 화랑이를 둔다.
        c.saveGState()
        defer { c.restoreGState() }
        c.translateBy(x: 146, y: -9)
        for sign: N in [-1, 1] {
            let x: N = 256 + 34 * sign
            line([x - 18, 432, x + 10 * sign, 385, x + 18, 432], 0xFFF0C9, 0)
            line([x - 10, 420, x + 8 * sign, 396, x + 9, 420], 0xFF9C91, 0)
        }
        oval(256, 445, 55, 43, 0xFFFEF4, 0xFFEAC2, 0xEEAD73)
        for sign: N in [-1, 1] {
            let x: N = 256 + 19 * sign
            oval(x, 440, 5.5, 8, ink)
            oval(x - 1, 437, 2, 2, ivory)
            oval(256 + sign * 35, 450, 8, 4, 0xFF9B85)
            line([256, 451, 256 + 5 * sign, 455, 256 + 10 * sign, 453], ink, 2.5)
            line([256 + 41 * sign, 446, 256 + 59 * sign, 442], ink, 2)
        }
        oval(256, 449, 4, 3, 0xAE5445)
        box(211, 467, 90, 22, 11, 0xFF6957, 0xB91745)
        for x: N in [222, 243, 264, 285] { line([x, 471, x + 4, 484], gold, 4) }
        for x: N in [218, 294] { oval(x, 483, 15, 10, ivory, 0xFFDBAF) }
    }

    func tree(night: Bool, bulbs: [Bulb]) {
        let snow = night ? 0xCAE8FF : 0xFFFEF7
        let ice = night ? 0x668AC4 : 0xA9CFE5
        oval(256, 460, 222, 44, ice, 0x567199)
        oval(256, 454, 222, 42, snow, ice)
        oval(256, 446, 181, 27, night ? 0x51689D : 0x95BFD6)
        box(228, 363, 56, 95, 8, 0x4D2740, 0xA95132)
        // 네 줄의 전구는 매니페스트와 같은 좌표에 둔다.
        for i in 0..<4 {
            let y = N(433 - i * 81)
            let w = N(205 - i * 36)
            let top = y - 141
            let path = CGMutablePath()
            path.move(to: P(x: 256, y: top))
            path.addQuadCurve(to: P(x: 256 + w, y: y - 14), control: P(x: 256 + w * 0.60, y: y - 49))
            path.addQuadCurve(to: P(x: 256 - w, y: y - 14), control: P(x: 256, y: y + 36))
            path.addQuadCurve(to: P(x: 256, y: top), control: P(x: 256 - w * 0.60, y: y - 49))
            paint(path, night ? [0x287886, 0x0B495C, 0x122D4F] : [0x70D798, 0x139571, 0x065754])
            // 눈과 잎 사이에 짧은 그림자를 넣는다.
            for j in -4...4 {
                let x = 256 + N(j) * w * 0.13
                let h = y - 51 - N(abs(j)) * 2
                line([x, h, x - N(j) * 2, h + 14], night ? 0x245F71 : 0x45B98A, 4)
            }
            for j in -4...4 {
                let f = N(j) / 4
                let x = 256 + f * w * 0.9
                let b = y - 19 * f * f
                let r = w * 0.128
                oval(x, b + 3, r + 1, 13, night ? 0x1C4E68 : 0x06716A)
                oval(x, b, r + 1, 12, snow, snow, ice)
                oval(x - 2, b - 5, r * 0.8, j.isMultiple(of: 2) ? 11 : 8, snow)
            }
            let row = bulbs[(i * 10)..<(i * 10 + 10)].map { b in
                P(x: b.x * 512, y: b.y * 512)
            }
            line(row.flatMap { [$0.x, $0.y] }, gold, 3)
            for (j, p) in row.enumerated() {
                oval(p.x, p.y, 5, 5, ivory, gold)
                if (1...8).contains(j) && (j == 2 || j == 7 || (j == 5 && i > 0)) {
                    let tints = [(0xFF8E72, 0xB5123B), (0xFFE496, 0xDF750D), (0xA1F7FF, 0x196DB1)]
                    let tint = tints[((j - 1) / 3 + i) % 3]
                    oval(p.x, p.y - 17, 12, 13, tint.0, tint.1)
                    oval(p.x - 4, p.y - 22, 3.5, 3.5, ivory)
                }
            }
        }
        for (x, y, r): (N, N, N) in [(113, 177, 15), (361, 97, 13), (428, 274, 20), (82, 298, 10), (159, 81, 8)] {
            star(x, y, r, night ? ivory : 0xFFAD25)
        }
        star(256, 61, 55, 0xB65B1B, tips: 5)
        star(256, 58, 51, gold, tips: 5)
        star(256, 56, 35, ivory, tips: 5)
        parcel(89, 411, 72, 0xFF6155, 0xB71C3F)
        parcel(139, 438, 47, 0x32C6A4, 0x06677D)
        box(163, 431, 186, 71, 20, 0xFFE697, 0xBA632A)
        box(169, 437, 174, 58, 15, 0xFFFFFF, ivory)
        kitten()
    }

    func starLight() {
        glow(256, 61, 61, 0xFFB22E, 0.96)
        star(256, 58, 49, 0xFFDD68, tips: 5)
        star(256, 54, 36, 0xFFFEDC, tips: 5)
        for (x, y): (N, N) in [(203, 29), (319, 54), (192, 82), (311, 90)] { star(x, y, 9, ivory) }
    }

    func bell() {
        oval(256, 414, 54, 57, 0xCE6121, gold)
        let dome = CGMutablePath()
        dome.move(to: P(x: 68, y: 387))
        dome.addCurve(to: P(x: 256, y: 93), control1: P(x: 164, y: 321), control2: P(x: 65, y: 94))
        dome.addCurve(to: P(x: 444, y: 387), control1: P(x: 447, y: 94), control2: P(x: 348, y: 321))
        paint(dome, [0xD97623, gold, 0xFFDE72, 0xDB7423])
        box(58, 355, 396, 65, 31, ivory, gold, 0xB55019)
        for sign: N in [-1, 1] {
            oval(256 + sign * 82, 97, 76, 60, 0xFF7659, 0xB31449)
            oval(256 + sign * 86, 108, 43, 24, 0xA6143C, 0xE9434B)
        }
        oval(256, 112, 48, 45, 0xFF9676, 0xCA1A46)
        star(256, 256, 75, ivory, tips: 5)
    }

    func sunrise(night: Bool) {
        oval(256, 260, 240, 240, 0x593146, 0x232446)
        oval(256, 256, 235, 235, ivory, gold, 0xC47B3A, gold)
        oval(256, 256, 223, 223, 0x573445, ivory)
        c.saveGState()
        c.addEllipse(in: CGRect(x: 39, y: 39, width: 434, height: 434))
        c.clip()
        let sky = night ? [0x101C4F, 0x64458F, 0xF58089] : [0x39C5DF, 0xFFF3BD, 0xFF9C5D]
        paint(CGPath(rect: CGRect(x: 0, y: 38, width: 512, height: 266), transform: nil), sky)
        glow(256, 208, 134, 0xFFE290, 0.9)
        oval(256, 208, 80, 80, night ? ivory : 0xFFB42C, night ? gold : 0xFF503D)
        for (x, y, r): (N, N, N) in [(138, 147, 51), (335, 115, 44), (410, 204, 29)] {
            for i in 0..<12 {
                let a = N(i) * .pi / 6
                let dx = r * cos(a)
                let dy = r * sin(a)
                let tint = i.isMultiple(of: 2) ? ivory : (night ? gold : 0xFF9956)
                line([x + dx * 0.28, y + dy * 0.28, x + dx * 0.78, y + dy * 0.78], tint, 5)
                oval(x + dx, y + dy, 3, 3, tint)
            }
            star(x, y, 10, ivory)
        }
        for (x, y): (N, N) in [(218, 89), (273, 111), (395, 158), (77, 217)] { star(x, y, 9, ivory) }
        let dark = night ? 0x232957 : 0x155878
        line([0, 274, 128, 190, 227, 248, 337, 174, 512, 263, 512, 342, 0, 342], night ? 0x685594 : 0x59A3B6, 0)
        line([337, 174, 406, 209, 338, 280, 286, 221], night ? 0x403978 : 0x267495, 0)
        line([252, 232, 337, 174, 405, 209, 360, 204, 342, 221, 325, 205, 310, 217, 304, 211], 0xF4FBFE, 0)
        line([82, 220, 128, 190, 185, 223, 141, 213, 121, 226, 113, 214], ivory, 0)
        line([0, 225, 128, 248, 256, 299, 398, 232, 512, 260, 512, 350, 0, 350], dark, 0)
        box(0, 307, 512, 193, 0, night ? 0x30427E : 0x4CD7CA, night ? 0x0F1C46 : 0x076D9B)
        for i in 0..<10 {
            let w = N(72 - i * 6)
            let x = N(i % 2 == 0 ? 247 : 267)
            box(x - w, 350 + N(i) * 12, w * 2, 6, 3, i % 2 == 0 ? ivory : gold)
        }
        for (x, y): (N, N) in [(105, 355), (355, 389), (179, 418), (319, 430)] { star(x, y, 8, ivory) }
        c.restoreGState()
        // 연도 표시용 빈 자리. 글자는 자정에 앱이 교체한다.
        box(141, 259, 230, 100, 28, 0x642F38)
        box(141, 254, 230, 100, 28, ivory, gold, 0xCE7936)
        box(148, 262, 216, 84, 22, 0x47213C, 0x142547)
        for x: N in [158, 354] { oval(x, 306, 4, 4, gold) }
        for sign: N in [-1, 1] {
            let x = 256 + sign * 145
            for j in -1...1 {
                let a = N(j) * 0.63
                line([x, 412, x + sign * 66 * cos(a - 0.7), 412 + 66 * sin(a - 0.7)], 0x194E51, 15)
                line([x, 412, x + sign * 64 * cos(a - 0.7), 412 + 64 * sin(a - 0.7)], 0x41A78E, 7)
            }
            for j in 0..<5 {
                let a = N(j) * 2 * .pi / 5
                oval(x + 21 * sin(a), 410 - 21 * cos(a), 17, 17, ivory, 0xFF7972, 0xC93150)
            }
            oval(x, 410, 11, 11, ivory, gold)
        }
    }
}

struct Bulb: Decodable { let x, y: N }
#if !FESTIVAL
let manifest = try Data(contentsOf: christmas.appendingPathComponent("manifest.json"))
let treeInfo = try JSONSerialization.jsonObject(with: manifest) as! NSDictionary
let points = treeInfo.value(forKeyPath: "slots.house.bulbs.points")!
let locations = try JSONDecoder().decode([Bulb].self, from: JSONSerialization.data(withJSONObject: points))
precondition(locations.count == 40)
for night in [false, true] {
    let tree = Art()
    tree.tree(night: night, bulbs: locations)
    try tree.save(christmas.appendingPathComponent(night ? "house-tree-lit.png" : "house-tree.png"))
    let sun = Art()
    sun.sunrise(night: night)
    try sun.save(newYear.appendingPathComponent(night ? "night.png" : "day.png"))
}
let star = Art()
star.starLight()
try star.save(christmas.appendingPathComponent("house-tree-star.png"))
let bell = Art(96)
bell.bell()
try bell.save(christmas.appendingPathComponent("icon-bell.png"))
for (name, light, dark) in [("a", 0xFF6957, 0xBB163D), ("b", 0x4ADBC2, 0x097E76), ("c", 0x7DBDF8, 0x4841B4)] {
    let gift = Art(96)
    gift.parcel(256, 135, 437, light, dark)
    try gift.save(christmas.appendingPathComponent("gift-\(name).png"))
}
#endif
