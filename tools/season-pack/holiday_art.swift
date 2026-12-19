// 새해와 설날 지도용 집. 투명 배경 위에 낮과 밤을 같은 좌표로 그린다.
import AppKit

func color(_ rgb: Int) -> CGColor {
    CGColor(red: CGFloat(rgb >> 16) / 255, green: CGFloat(rgb >> 8 & 255) / 255,
            blue: CGFloat(rgb & 255) / 255, alpha: 1)
}

func draw(_ lunar: Bool, night: Bool, to file: URL) throws {
    let c = CGContext(data: nil, width: 512, height: 512, bitsPerComponent: 8, bytesPerRow: 0,
                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.translateBy(x: 0, y: 512)
    c.scaleBy(x: 1, y: -1)
    c.setLineJoin(.round)
    c.setLineCap(.round)
    let gold = 0xFFCA62, ink = 0x202749, light = 0xFFF4CD
    func disk(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ fill: Int) {
        c.setFillColor(color(fill))
        c.fillEllipse(in: CGRect(x: x-r, y: y-r, width: 2*r, height: 2*r))
    }
    func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ fill: Int, _ radius: CGFloat = 4) {
        c.addPath(CGPath(roundedRect: CGRect(x:x,y:y,width:w,height:h), cornerWidth:radius, cornerHeight:radius, transform:nil))
        c.setFillColor(color(fill))
        c.fillPath()
    }
    func path(_ points: [CGFloat], _ fill: Int, _ width: CGFloat = 0) {
        c.move(to: CGPoint(x:points[0],y:points[1]))
        for i in stride(from:2,to:points.count,by:2) {
            c.addLine(to: CGPoint(x:points[i],y:points[i+1]))
        }
        if width > 0 {
            c.setStrokeColor(color(fill))
            c.setLineWidth(width)
            c.strokePath()
        } else {
            c.setFillColor(color(fill))
            c.fillPath()
        }
    }
    disk(256,256,231,ink)
    disk(256,256,224,gold)
    disk(256,256,218,light)
    c.saveGState()
    c.addEllipse(in: CGRect(x:44,y:44,width:424,height:424))
    c.clip()
    let sky = night ? [0x111637,0x4A4188,0xFA7C76] : [0x48BED3,0xFFF2BF,0xFFA064]
    let gradient = CGGradient(colorsSpace:nil,colors:sky.map(color) as CFArray,locations:nil)!
    c.drawLinearGradient(gradient,start:CGPoint(x:256,y:44),end:CGPoint(x:256,y:404),options:.drawsAfterEndLocation)
    let x: CGFloat = lunar ? 312 : 256
    let y: CGFloat = lunar ? 151 : 239
    c.setShadow(offset:.zero,blur:40,color:color(gold))
    disk(x,y,lunar ? 59 : 93,night ? light : 0xF95E43)
    c.setShadow(offset:.zero,blur:0,color:nil)
    if !lunar {
        for (cx,cy,r): (CGFloat,CGFloat,CGFloat) in [(134,163,54),(342,122,42),(397,224,32)] {
            for i in 0..<12 {
                let angle = CGFloat(i) * .pi / 6
                let a = cos(angle)*r, b = sin(angle)*r
                path([cx+a*0.36,cy+b*0.36,cx+a*0.86,cy+b*0.86], i%2 == 0 ? light : gold,5)
                disk(cx+a,cy+b,2.5,light)
            }
        }
    }
    path([0,321,139,222,214,287,339,209,512,312,512,512,0,512],night ? 0x48467F : 0x6598B4)
    path([274,250,339,209,399,245,351,236,332,250,326,236],0xDBF5FF)
    path([0,295,128,271,278,364,415,272,512,295,512,512,0,512],0x214061)
    box(0,343,512,180,night ? 0x233358 : 0x13899F)
    for i in 0..<7 {
        let w = CGFloat(76 - i*9), dx = CGFloat(i%2)*15
        box(256-w+dx,354+CGFloat(i*16),w*2,8,i%2 == 0 ? gold : light)
    }
    if lunar {
        box(96,244,320,156,ink)
        box(111,252,290,128,0xBA4139)
        for col in 0..<4 {
            let xx = CGFloat(126 + col*67)
            box(xx,273,59,93,ink)
            box(xx+5,278,49,83,night ? gold : light)
            box(xx+27,278,5,83,0x973E35)
            for row in 0..<3 { box(xx+5,CGFloat(290+row*25),49,5,0x973E35) }
        }
        box(79,380,354,17,0xEC9153)
        box(100,397,312,13,light)
        path([41,189,125,201,200,179,256,139,312,179,387,201,471,189,404,264,108,264],ink)
        for i in -9...9 {
            let dx = CGFloat(i)*19
            path([256+dx,156+min(60,abs(dx)*0.56),256+dx*0.82,247],0x445783,9)
        }
        path([41,189,125,201,200,179,256,139,312,179,387,201,471,189],light,10)
        path([55,215,113,256,399,256,457,215],gold,7)
        for xx: CGFloat in [86,426] {
            box(xx-3,228,6,118,gold)
            box(xx-24,264,48,61,0xE53E36,20)
            box(xx-10,264,20,61,0xFF9064,10)
            for yy: CGFloat in [260,321] { box(xx-15,yy,30,8,gold) }
        }
    }
    c.restoreGState()
    for side: CGFloat in [-1,1] {
        for i in 0..<3 {
            let xx = 256+side*CGFloat(174-i*28), yy = CGFloat(390+i*22)
            if lunar {
                for k in 0..<5 {
                    let a = CGFloat(k)*2 * .pi/5
                    disk(xx+cos(a)*12,yy+sin(a)*12,11,i%2 == 0 ? 0xE44162 : 0xFFA6B9)
                }
                disk(xx,yy,7,light)
            } else {
                disk(xx,yy,23,0xC0E6F8)
                disk(xx,yy-6,22,0xFFFFFF)
            }
        }
    }
    let png = NSBitmapImageRep(cgImage:c.makeImage()!).representation(using:.png,properties:[:])!
    try png.write(to:file)
}

for id in ["newyear","seollal"] {
    let folder = URL(fileURLWithPath:CommandLine.arguments[1]).appendingPathComponent(id+"/1")
    try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
    for night in [false,true] {
        try draw(id == "seollal",night:night,to:folder.appendingPathComponent(night ? "night.png" : "day.png"))
    }
}
