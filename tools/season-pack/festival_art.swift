// winter_art.swift의 공통 그리기 도구를 사용한다. festival.py에서 함께 실행한다.

// 명절 그림은 제작할 때만 그린다. 앱은 1판부터 지원하는 집·전구·의상·비행 칸을 그대로 쓴다.
extension Art {
    func local(_ x: N, _ y: N, _ scale: N, mirror: Bool = false, draw: () -> Void) {
        c.saveGState()
        c.translateBy(x: x, y: y)
        c.scaleBy(x: mirror ? -scale : scale, y: scale)
        draw()
        c.restoreGState()
    }

    func blossom(_ x: N, _ y: N, _ r: N) {
        for i in 0..<5 {
            let a = N(i) * .pi * 0.4
            oval(x + sin(a) * r, y - cos(a) * r, r * 0.83, r * 0.83, 0xFFF2D8, 0xFF8690, 0xDF3754)
        }
        oval(x, y, 0.6*r, 0.6*r, ivory, gold)
    }

    // 각 손의 엄지가 안을 향하도록 왼손과 오른손을 마주 놓는다.
    func bronzeHand(night: Bool) {
        let edge = 0x132E40, bronze = night ? 0x39717B : 0x46998E
        let shine = night ? 0x60B8AE : 0xA5E2BE
        let fingers: [(N,N,N,N)] = [(-36,-8,-57,-80),(-16,-23,-31,-120),(6,-26,3,-141),(28,-21,38,-120),(35,32,77,-18)]
        for (x,y,u,v) in fingers {
            let m = (x+u)/2
            line([x,y,m,(y+v)/2,u,v],edge,25)
        }
        line([-37,-21,35,-33,52,16,32,72,34,121,-32,121,-30,76,-51,30,-51,-12],edge,0)
        for (x,y,u,v) in fingers {
            line([x,y,u,v],bronze,16)
            line([x+3,y,u+3,v],shine,5)
            line([u+2,v-3,u+4,v+5],gold,3)
        }
        line([-44,-8,32,-28,46,19,26,73,29,117,-27,117,-24,68,-44,28],bronze,0)
        line([-44,-8,-27,19,-14,66,-9,117,-27,117,-24,68,-44,28],0x245060,0)
        line([30,-21,41,12,16,60,22,115],shine,6)
        line([24,0,-14,10,-23,27],0x23636B,5)
        line([33,21,14,31,8,51],0x23636B,6)
        line([34,21,15,31],0x94D9BC,3)
        line([-16,76,21,72],0x27616B,5)
        line([-6,82,17,80],shine,3)
    }

    func shore(_ night: Bool) {
        oval(256,246,213,218,ink)
        oval(256,246,207,212,ivory,gold,0xBF6F39)
        c.saveGState()
        c.addEllipse(in: CGRect(x:55,y:40,width:402,height:412))
        c.clip()
        box(45,32,422,430,0,night ? 0x101441 : 0x56C4DF,night ? 0x742C77 : 0xFFF1B1,0xFF813D)
        glow(256,157,133,0xFFB44C,0.9)
        oval(256,160,83,83,ivory,0xFFBA25,0xFF6139)
        for i in 0..<3 { box(130,164+N(i)*18,252,5,2,0xFFE6AB) }
        for left in [false,true] {
            local(256,0,1,mirror:left) {
                line([0,228,108,152,225,197,225,258,0,258],night ? 0x3C346E : 0x418DA3,0)
                line([0,247,145,186,206,230,220,262,0,262],0x214666,0)
                for i in 0..<5 {
                    let a = N(i) * 0.62
                    line([110+sin(a)*15,103+cos(a)*15,110+sin(a)*36,103+cos(a)*36],ivory,5)
                }
            }
        }
        box(22,235,472,240,0,night ? 0x355184 : 0x54DCD0,night ? 0x101A4E : 0x135583)
        for i in 0..<13 {
            let w = N(90-i*4), x = N(i.isMultiple(of:2) ? 247 : 265)
            box(x-w,240+N(i)*16,2*w,6,3,i.isMultiple(of:2) ? ivory : gold)
        }
        c.restoreGState()
        // 일출을 등진 작은 집과 연도 칸
        box(180,200,152,130,12,ink)
        box(186,205,140,116,8,0xFFEDB1,0xFFB560)
        box(297,148,26,44,5,ink)
        box(302,153,16,36,2,0xE05A43)
        line([147,212,256,120,365,212,344,232,256,164,168,232],ink,0)
        line([156,211,256,128,356,211,344,222,256,155,168,222],0xD43B45,0)
        line([158,207,256,126,352,206],ivory,9)
        for x: N in [220,292] {
            box(x-22,215,44,46,6,ink)
            box(x-17,220,34,36,3,night ? gold : 0x96CFDC,ivory)
            line([x,220,x,256],ink,4)
            line([x-17,238,x+17,238],ink,4)
        }
        box(144,265,224,91,23,ink)
        box(149,267,214,83,20,ivory,gold)
        box(155,273,202,71,15,0x3B294D,0x122342)
        for x: N in [88,424] {
            local(x,230,0.93,mirror:x>256) { bronzeHand(night:night) }
            oval(x,341,52,12,0x1F5567)
            line([x-55,335,x-36,343,x-16,340,x+5,347,x+49,339],ivory,7)
            line([x-28,358,x+17,360,x+29,355],0x91EBE2,6)
            star(x+14,118,9,ivory)
        }
        for x: N in [144,368] { blossom(x,399,18) }
        star(226,390,12,ivory)
        star(308,408,10,gold)
    }

    func hanbok(_ coat: Int) {
        let skirt = [0x11518C,0xCA2456,0x682F9B][coat]
        let silk = [0x16C4AD,0xFFC83A,0xFF8A98][coat]
        let hem = [0x349EE4,0xFF6680,0xAD79EB][coat]
        if coat == 0 {
            for x: N in [-62,62] {
                box(x-62,63,124,117,30,ink)
                box(x-53,71,106,100,24,hem,skirt)
                box(x-41,145,82,14,7,ivory)
            }
        } else {
            oval(0,136,153,52,ink)
            line([-90,27,90,27,152,136,-152,136],ink,0)
            oval(0,131,143,47,hem,skirt)
            line([-85,32,85,32,142,134,-142,134],hem,0)
            for i in -2...2 { line([N(i)*25,55,N(i)*54,142],skirt,7) }
            for x: N in [-103,0,103] { blossom(x,136,9) }
        }
        for left in [false,true] {
            local(0,0,1,mirror:left) {
                c.rotate(by: 0.51)
                box(45,-111,191,117,28,ink)
                for (i,col) in [0xF34C58,0xFFCC39,0x30BEA9,0x416BC6,0xFF83A7,ivory].enumerated() {
                    box(59+N(i)*28,-101,29,95,3,col)
                }
            }
        }
        box(-107,-101,214,183,31,ink)
        box(-97,-91,194,164,23,ivory,silk,silk)
        line([-80,-86,21,7,80,-86],ink,34)
        line([-80,-86,19,6,80,-86],ivory,20)
        box(-98,42,196,23,7,skirt)
        line([17,20,45,107,71,92,30,17],0xAC1540,0)
        line([22,17,83,-10,80,37],0xD9204D,0)
        oval(21,18,18,18,ivory,gold,0xD87620)
        star(-58,12,17,ivory)
    }

    func headdress(_ coat: Int) {
        if coat == 0 {
            oval(0,23,232,49,ink)
            oval(0,16,222,42,0x576277,0x12172F)
            line([-121,10,-99,-145,99,-145,121,10],ink,0)
            box(-98,-156,196,48,22,ink)
            line([-110,7,-90,-135,90,-135,111,7],0x1C243B,0)
            line([-77,-122,-34,-122,-44,-21,-92,-21],0x36415D,0)
            oval(0,-133,92,17,0x52617A,0x20283B)
            box(-108,-29,216,27,9,0x79332B,0xD76C3F)
            oval(0,-15,16,16,ivory,gold)
            line([-183,18,-116,29,-37,34],0x97ABBC,6)
        } else {
            let gem = coat == 1 ? 0xE9536F : 0x12ABAA
            line([-133,31,-163,-62,-86,-122,87,-122,163,-62,133,31],ink,0)
            line([-120,16,-143,-57,-80,-106,80,-106,143,-57,120,16],0x233756,0)
            box(-140,-25,280,43,14,gold,0xDE8835)
            box(-80,-125,160,31,13,gold)
            oval(0,-150,32,32,ink)
            oval(0,-151,23,23,ivory,gem)
            for x: N in [-99,99] {
                oval(x,-53,20,20,ivory,0xE9B96C)
                for i in 0...2 { oval(1.43*x,N(10+i*26),14,15,ivory,i==2 ? gem : gold) }
            }
            blossom(0,-45,37)
            oval(0,-45,20,20,ivory,gem)
        }
    }

    func cat(_ coat: Int) {
        let fur = coat == 2 ? 0xA89989 : 0xFFFDF4
        local(0,65,0.46) { hanbok(coat) }
        for x: N in [-1,1] {
            local(0,0,1,mirror:x<0) {
                line([29,-78,102,-151,97,-34,32,-38],ink,0)
                line([45,-81,92,-128,86,-42,41,-42],0xFFACA6,0)
            }
        }
        oval(0,-32,110,83,ink)
        oval(0,-32,101,74,fur)
        if coat == 1 {
            oval(-43,-74,37,23,0xEA8942)
            oval(42,-75,33,23,0x4D3640)
        }
        if coat == 2 {
            for x: N in [-32,0,32] { line([x,-96,x*0.89,-71],0x554342,12) }
            oval(0,-1,46,30,ivory)
        }
        for x: N in [-47,47] {
            oval(x,-32,11,14,ink)
            oval(x-3,-37,4,5,ivory)
            oval(1.32*x,-4,15,8,0xFF9A8C)
        }
        line([-20,-1,-11,5,0,-3,11,5,20,-1],ink,6)
        oval(0,-10,8,5,0xE36868)
        local(0,-118,0.5) { headdress(coat) }
    }

    func courtyard(_ night: Bool) {
        oval(256,258,240,240,ink)
        oval(256,258,233,233,ivory,gold,0xD78047)
        oval(256,258,223,223,night ? 0x101946 : 0x89DBD9,night ? 0x533967 : 0xFFDFAC)
        c.saveGState()
        c.addEllipse(in: CGRect(x:33,y:35,width:446,height:446))
        c.clip()
        glow(256,102,90,0xFFDD9E,0.7)
        c.restoreGState()
        oval(256,102,54,54,ivory,night ? 0xFFDF93 : 0xFF6539)
        for x: N in [144,368] {
            box(x-45,118,90,8,4,ivory)
            box(x-27,104,54,8,4,ivory)
            star(x,83,10,ivory)
        }
        box(88,214,336,181,10,ink)
        box(96,216,320,172,9,0xB9323D,0xF38642)
        for x: N in [152,256,360] {
            box(x-44,235,88,128,5,ink)
            box(x-38,240,76,119,4,night ? 0xFF9A3F : 0xF6D395,ivory)
            for dx: N in [-16,16] { line([x+dx,240,x+dx,344],0xAA4F30,5) }
            line([x-37,267,x+37,267],0xAA4F30,5)
        }
        box(65,191,382,45,12,ink)
        box(71,204,370,24,7,0x228C83,0x18615C)
        for i in 0...12 { oval(94+N(i)*27,217,6,6,ivory,gold) }
        line([24,135,141,151,256,90,371,151,488,135,437,211,75,211],ink,0)
        line([39,144,141,160,256,100,371,160,473,144,430,200,82,200],0x344F71,0)
        for i in -8...8 {
            let dx = N(i)*25
            line([256+dx,165-max(0,52-abs(dx)*0.47),256+dx*0.85,196],0x6685A2,8)
        }
        line([31,134,141,150,256,89,371,150,481,134],ivory,11)
        for x: N in [69,443] {
            line([x,198,x,321],gold,8)
            glow(x,267,46,0xFFCB50,night ? 0.7 : 0.3)
            oval(x,259,32,46,ink)
            oval(x,259,26,40,0xFFAB5D,0xD31E34)
            oval(x,259,13,39,0xFFF0A3,0xFF6D35)
            box(x-19,214,38,11,4,gold)
            box(x-19,292,38,11,4,gold)
        }
        oval(256,394,190,77,ink)
        oval(256,390,185,71,0xFCDFC2,0xDB6454)
        local(120,346,0.52) { cat(1) }
        local(392,346,0.52) { cat(2) }
        local(256,334,0.71) { cat(0) }
        for x: N in [63,449] { blossom(x,389,14) }
        for x: N in [171,341] { blossom(x,441,14) }
    }

    func magpie() {
        // 검푸른 긴 꼬리, 흰 어깨와 배, 부리에 문 매화 한 송이.
        for (x,y) in [(N(27),N(396)),(46,438),(68,464)] {
            line([x,y,230,280],ink,28)
            line([x,y,230,280],0x146D88,15)
        }
        oval(246,279,115,82,ink)
        oval(256,291,96,61,ivory,0xC2E3EF)
        for i in 0...4 {
            let x = N(55+i*40), y = N(161-i*28)
            line([x,y,227,251],ink,49)
            line([x,y,227,251],i<2 ? 0x247A9A : 0x29446D,34)
            line([x+8,y+7,229,237],0x54C5C9,8)
        }
        oval(227,221,61,47,ivory,0xC9F4ED)
        oval(330,213,93,93,ink)
        oval(330,211,84,82,0x285376,0x10182F)
        line([398,195,493,232,402,245],ink,0)
        line([410,208,472,230,410,228],0x669297,0)
        oval(355,198,27,29,ivory)
        oval(361,199,19,21,ink)
        oval(367,192,7,7,ivory)
        oval(318,232,19,10,0xFF9082)
        line([431,233,459,331],0x64432D,9)
        line([444,282,474,256,457,284],0x1C997C,0)
        blossom(450,320,28)
        star(87,265,25,gold)
        star(308,75,20,gold)
    }

    func templeBell() {
        oval(256,84,69,72,ink)
        oval(256,84,50,54,0x60C8B3,0x125960)
        oval(256,84,29,32,ink)
        box(103,78,306,385,101,ink)
        box(117,94,278,352,88,0x87DEA9,0x186D70,0x18344C)
        for y: N in [149,346] {
            box(94,y,324,42,19,ink)
            box(107,y+9,298,22,10,ivory,gold,0xAC641F)
        }
        for x: N in [156,356] {
            for i in 0...2 { oval(x,N(217+i*47),11,11,ivory,gold) }
        }
        oval(256,267,70,70,ink)
        oval(256,267,60,60,ivory,gold,0xBA772C)
        oval(256,267,40,40,0x42A193,0x125360)
        star(256,267,32,ivory)
        box(60,393,392,84,38,ink)
        box(74,404,364,52,25,0x78C2A1,0x20515B)
        for x: N in [48,464] { star(x,225,45,gold) }
    }

    func lantern() {
        line([256,327,256,469],0xC32B40,20)
        for x: N in [228,244,260,276] { line([256,400,x,485],0xF7553F,11) }
        oval(256,221,170,176,ink)
        oval(256,221,158,165,0xB32744,0xFF8756,0xBC1737)
        oval(256,221,116,165,0xEB513F,0xFFCF67,0xEF413B)
        oval(256,221,60,165,0xFFA733,ivory,0xFF8036)
        for y: N in [38,362] {
            box(166,y,180,53,14,ink)
            box(175,y+8,162,34,10,ivory,gold,0xB35E2C)
        }
        star(256,222,63,0xD1353E, tips:5)
        star(256,222,33,ivory,tips:5)
        for x: N in [58,454] { star(x,118,32,gold) }
    }
}

let lunar = seed.appendingPathComponent("seollal/2")
let solar = seed.appendingPathComponent("newyear/3")
for folder in [lunar,solar] {
    let isLunar = folder == lunar
    try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
    func export(_ name: String, _ size: Int, draw: (Art) -> Void) throws {
        let art = Art(size)
        draw(art)
        try art.save(folder.appendingPathComponent(name + ".png"))
    }
    for night in [false,true] {
        try export(night ? "night" : "day",512) { art in
            if isLunar { art.courtyard(night) } else { art.shore(night) }
        }
    }
    try export("blossom",96) { $0.blossom(256,256,133) }
    try export("spark",96) { $0.star(256,256,238,gold,tips:5); $0.star(256,256,145,ivory,tips:5) }
    if isLunar {
        try export("magpie",384) { $0.magpie() }
        try export("icon",144) { art in art.local(256,287,1.24) { art.cat(1) } }
        for (i,name) in ["white","calico","mackerel"].enumerated() {
            try export("hanbok-" + name,192) { art in art.local(256,216,1) { art.hanbok(i) } }
            try export("hat-" + name,192) { art in art.local(256,306,1) { art.headdress(i) } }
        }
    } else {
        try export("sunrise",192) { art in
            for i in -3...3 {
                let a = N(i) * 0.47
                art.line([256+148*sin(a),405-148*cos(a),256+204*sin(a),405-204*cos(a)],ink,41)
                art.line([256+148*sin(a),405-148*cos(a),256+204*sin(a),405-204*cos(a)],gold,22)
            }
            art.oval(256,405,138,138,ink)
            art.oval(256,405,123,123,0xFFBD34,0xF44831)
            art.c.clear(CGRect(x:0,y:410,width:512,height:102))
            art.box(48,392,416,104,47,ink)
            art.box(62,406,388,76,35,0x3CC9C4,0x185090)
            art.star(256,439,42,ivory)
        }
        try export("lantern",256) { $0.lantern() }
        try export("icon",144) { $0.templeBell() }
    }
}
