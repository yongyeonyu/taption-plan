"""Draw architectural and landscape details within each place's original vector shapes."""
from math import cos, sin, pi
from xml.etree import ElementTree as ET
from fontTools.svgLib.path import parse_path
from fontTools.pens.basePen import BasePen


class Contours(BasePen):
    def __init__(self):
        super().__init__(None)
        self.parts = []

    def _moveTo(self, p):
        self.parts.append([p])

    def _lineTo(self, p):
        self.parts[-1].append(p)

    def _curveToOne(self, b, c, d):
        a = self.parts[-1][-1]
        for i in range(1, 13):
            t = i / 12
            u = 1-t
            self._lineTo(tuple(u**3*a[j]+3*u*u*t*b[j]+3*u*t*t*c[j]+t**3*d[j] for j in (0, 1)))


def contours(node):
    a = node.attrib
    if node.tag == "path":
        pen = Contours()
        parse_path(a["d"], pen)
        return pen.parts
    if node.tag == "polygon":
        coords = list(map(float, a["points"].replace(",", " ").split()))
        return [list(zip(coords[::2], coords[1::2]))]
    if node.tag == "rect":
        x, y = float(a.get("x", 0)), float(a.get("y", 0))
        w, h = float(a["width"]), float(a["height"])
        return [[(x,y), (x+w,y), (x+w,y+h), (x,y+h)]]
    if node.tag in ("ellipse", "circle"):
        x, y = float(a["cx"]), float(a["cy"])
        rx, ry = float(a.get("rx", a.get("r"))), float(a.get("ry", a.get("r")))
        return [[(x+rx*cos(i*pi/16), y+ry*sin(i*pi/16)) for i in range(32)]]
    return []


def spans(poly, y):
    crossings = sorted(x1 + (x2-x1)*(y-y1)/(y2-y1)
                       for (x1,y1),(x2,y2) in zip(poly,poly[1:]+poly[:1])
                       if min(y1,y2) <= y < max(y1,y2))
    return list(zip(crossings[::2], crossings[1::2]))


def facets(poly, material):
    """Intersect the silhouette with diagonal bands on the light and shadow sides."""
    if len(poly)<3:
        return ""
    xs, ys = zip(*poly)
    w, h = max(xs)-min(xs), max(ys)-min(ys)
    if min(w,h)<8 or w*h<115:
        return ""
    # Treat a closed glyph as its own plane; do not bridge disjoint contours.
    def band(slope, threshold, sign, color, opacity):
        points = []
        def dist(x,y):
            return sign*((x-min(xs))/w + slope*((y-min(ys))/h-.5) - threshold)
        for a,b in zip(poly,poly[1:]+poly[:1]):
            da, db = dist(*a), dist(*b)
            if da >= 0:
                points.append(a)
            if (da>=0) != (db>=0):
                points.append(tuple(x+(y-x)*da/(da-db) for x,y in zip(a,b)))
        if len(points)<3:
            return ""
        coords = " ".join(f"{x:.1f},{y:.1f}" for x,y in points)
        return f'<polygon points="{coords}" fill="{color}" opacity="{opacity}" stroke="none"/>'
    slope = {"rock":-.32, "leaves":.47, "water":.82, "stone":.22}[material]
    return (band(slope,.32,-1,"#FFF5C3",.32)+band(slope,.66,1,"#132C51",.24)
            +band(slope,.88,1,"#192B41",.15))


def accent(poly, material, solid):
    # Trace the exact silhouette at multiple depths. Keep ink clear of the perimeter.
    if len(poly) < 3:
        return ""
    xs, ys = zip(*poly)
    top, bottom = min(ys), max(ys)
    w, h = max(xs)-min(xs), bottom-top
    if min(w,h) < 4:
        return ""
    light, dark = [], []
    count = max(2, min(12, round(h/4)))
    for i in range(count):
        y = top + (i+.5)*h/count
        for a,b in spans(poly, y):
            if b-a < 5:
                continue
            left, right = a+1.6, b-1.6
            length = right-left
            if i == 0:
                light.append(f'M{left:.1f} {y:.1f}h{length*.75:.1f}')
            if i == count-1:
                dark.append(f'M{left:.1f} {y:.1f}h{length:.1f}')
            if length < 6 or h < 8:
                continue
            if material == "water":
                start = left + (.1 if i%2 else .42)*length
                light.append(f'M{start:.1f} {y:.1f}h{min(11,length*.43):.1f}')
            elif material == "rock":
                light.append(f'M{left:.1f} {y:.1f}l{length*.23:.1f} -1')
                dark.append(f'M{right:.1f} {y:.1f}l{-length*.28:.1f} -1')
            elif material == "leaves":
                light.append(f'M{left+1:.1f} {y:.1f}q1 -1 2 0')
                dark.append(f'M{right-3:.1f} {y:.1f}q1 1 2 0')
            elif solid:
                if i % 2 and length > 13:
                    for j in range(3, int(length)-2, 6):
                        dark.append(f'M{left+j:.1f} {y-.7:.1f}v1.4')
                light.append(f'M{left:.1f} {y:.1f}h{min(3,length*.2):.1f}')
                dark.append(f'M{right:.1f} {y:.1f}h{-min(4,length*.21):.1f}')
            else:
                dark.append(f'M{right:.1f} {y:.1f}h{-length*.26:.1f}')
    return facets(poly,material) + ''.join(f'<path d="{"".join(parts)}" stroke="{color}" opacity="{alpha}" fill="none" stroke-width="1.15"/>'
                   for parts,color,alpha in [(light,"#FFFFEF",.76),(dark,"#20354E",.33)] if parts)


def finish(node, kind):
    if node.tag == "g":
        return '<g '+ ' '.join(f'{k}="{v}"' for k,v in node.attrib.items())+'>'+''.join(finish(n,kind) for n in node)+'</g>'
    fill = node.get("fill","none").upper()
    palette = {"#6E5637":"#40333A","#C96F55":"#D95338","#90AA83":"#599A65",
               "#86B9B0":"#46ADBA","#A9BA8D":"#93BF69","#E8C76B":"#FFBD48",
               "#7E8F8A":"#496479","#E9C98D":"#F3B865","#F8EFD9":"#FFF2D0"}
    for attr in ("stroke","fill"):
        if node.get(attr,"").upper() in palette:
            node.set(attr,palette[node.get(attr).upper()])
    base = ET.tostring(node,encoding="unicode")
    if fill == "NONE" or node.tag in ("line","polyline"):
        if node.get("stroke") and float(node.get("stroke-width",1)) >= 2.5:
            node.set("stroke","#FFD89A")
            node.set("stroke-width",".85")
            return base+ET.tostring(node,encoding="unicode")
        return base
    if fill == "#86B9B0":
        mat = "water"
    elif fill in ("#90AA83","#A9BA8D"):
        mat = "leaves" if kind != "mountain" else "rock"
    elif kind in ("mountain","island","sea"):
        mat = "rock"
    else:
        mat = "stone"
    details = ''.join(accent(p,mat,node.tag=="rect") for p in contours(node))
    if details and "transform" in node.attrib:
        details = f'<g transform="{node.get("transform")}">{details}</g>'
    return base + details


def hall(width, y, bays):
    x = 48-width/2
    top = y-12
    roof = (f'<path d="M{x-7} {top-3}q{width/2+7} 9 {width+14} 0l-3 5q{-width/2-4} 7 {-width-8} 0Z" fill="#138172"/>'
            f'<path d="M{x-8} {top-4}Q{x+3} {top-2} {x+9} {top-10}h{width-18}Q{x+width-3} {top-2} {x+width+8} {top-4}Q48 {top+7} {x-8} {top-4}Z" fill="#34485B"/>'
            f'<path d="M{x+7} {top-11}q{width/2-7} 3 {width-14} 0" stroke="#192A3A" stroke-width="2" fill="none"/>')
    ribs = ''.join(f'<path d="M{48+i*(width-20)/16} {top-8}L{48+i*width/16} {top-1.6-2*(i/8)**2}" stroke="#9BB6B9" stroke-width=".85"/>' for i in range(-8,9))
    wall = f'<rect x="{x}" y="{top}" width="{width}" height="12" fill="#9D3029"/>'
    for i in range(bays):
        a = x+i*width/bays
        wall += (f'<rect x="{a+1}" y="{top+3}" width="{width/bays-2}" height="8" fill="#205548"/>'
                 f'<path d="M{a+width/bays/2} {top+4}v6" stroke="#F7C976" stroke-width=".85"/>'
                 f'<circle cx="{a+1}" cy="{top+3}" r="1.2" fill="#FFD069" stroke="none"/>')
    return wall+roof+ribs


def gate(arches):
    wall = '<rect x="9" y="56" width="78" height="23" fill="#D7C5A6"/>'
    for i in range(4):
        wall += f'<path d="M10 {60+i*5}h76" stroke="#A4947F" stroke-width=".8"/>'
        wall += ''.join(f'<path d="M{j} {56+i*5}v4" stroke="#A4947F" stroke-width=".8"/>' for j in range(14+i%2*5,87,10))
    for x in ([26,48,70] if arches==3 else [48]):
        r=8 if x==48 else 6
        wall += (f'<path d="M{x-r} 79V70a{r} {r} 0 0 1 {2*r} 0V79" fill="#492A27" stroke="#FFF1CC" stroke-width="2"/>'
                 f'<path d="M{x} 66V78" stroke="#AC5241"/>')
    return ('<g stroke="#392E32" stroke-width="1.3">'+wall+hall(66,55,7)+hall(49,39,5)+
            '<rect x="41" y="43" width="14" height="6" fill="#233035" stroke="#EBC16C"/>'
            '<path d="M44 45v2m4 -2v2m4 -2v2" stroke="#FFDA85"/></g>')


def observatory():
    return ('<g stroke="#544337" stroke-width="1.6"><path d="M20 79V73H76V79Z" fill="#D6B88B"/>'
            '<path d="M27 72Q37 54 36 23H60Q59 54 69 72Z" fill="#E5C99B"/>'
            + ''.join(f'<path d="M{36-9*t*t:.1f} {23+t*49:.1f}h{24+18*t*t:.1f}m{-12-9*t*t+(-1)**i*4:.1f} 0v4" stroke="#947A58" stroke-width="1.1"/>' for i in range(12) for t in [i/12])
            + '<rect x="42" y="42" width="12" height="13" fill="#392F2B"/>'
            '<path d="M31 22V17H65V22ZM34 17V12H62V17Z" fill="#F4DCB3"/></g>')


def skyline():
    return ('<g fill="#8399AA" stroke="#56697B" stroke-width=".8">'
            + ''.join(f'<rect x="{x}" y="{y}" width="8" height="{76-y}"/>'+
                      ''.join(f'<path d="M{x+2} {j}h4" stroke="#FEEDAF"/>' for j in range(y+3,74,5))
                      for x,y in [(8,56),(16,45),(24,52),(66,55),(74,39),(82,51)])+'</g>')


def pine(x, y, size):
    return (f'<g transform="translate({x} {y}) scale({size})"><path d="M0 0V-14" stroke="#703D27" stroke-width="2"/>'
            '<path d="M-7 -3L-3 -10H-5L0 -21L5 -10H3L7 -3Z" fill="#24685A" stroke="#193F3D" stroke-width="1"/>'
            '<path d="M0 -18L0 -5H5Z" fill="#47996A"/></g>')


def landscape(style, name, kind):
    if style=="airport":
        return "runway", skyline(), '<path d="M12 79H84" stroke="#314059" stroke-width="4"/><path d="M16 79H80" stroke="#FFF" stroke-dasharray="6 4"/>'
    if style in ("sea","island") or name.endswith(("대교","해변","해수욕장","해안도로","포구","섬")):
        return "shore", '<path d="M5 59Q26 55 48 59T91 59L86 80H10Z" fill="#64BCC7"/>', ''.join(
            f'<path d="M{x} {y}q4 -3 8 0t8 0" stroke="#ECFFFF" stroke-width="1.65" fill="none"/>' for x,y in ((9,72),(16,78),(62,76),(71,69)))
    if style in ("mountain","temple","tree") or name.endswith(("궁","문","서원","한옥마을","산성")):
        back = '<path d="M4 60L21 33L34 49L62 25L88 52L92 73H5Z" fill="#89B5AA"/><path d="M4 60L21 33L16 49L26 46L37 65ZM42 45L62 25L55 41L61 39L56 48Z" fill="#AFD1AB"/>'
        fore = pine(10,78,.86)+pine(18,79,.55)+pine(85,78,1)
        if style=="temple":
            fore += '<path d="M9 37Q21 47 29 42" fill="none" stroke="#813F3C"/><circle cx="15" cy="44" r="3.5" fill="#F25543"/><circle cx="24" cy="46" r="3.5" fill="#FFC14C"/>'
        return "foothills",back,fore
    if style=="drive":
        return "road", '<path d="M6 69Q16 31 43 54T90 61V75H6Z" fill="#72AE73"/>',pine(12,77,.86)+pine(85,78,.68)
    if kind=="city" or name.endswith(("타워","빌딩","시청","경기장","공항","역","거리")):
        return "city",skyline(),''
    if name.endswith(("시장","장터","약령시","5일장")):
        return "market",'','<path d="M7 39Q48 54 89 39" fill="none" stroke="#554538"/>'+''.join(
            f'<path d="M{x} {y}l4 7 4 -6Z" fill="{c}"/>' for x,y,c in [(12,41,"#DC4242"),(28,45,"#E89828"),(48,46,"#198F7C"),(69,43,"#DC4242")])
    if kind=="nature" or name.endswith(("공원","숲","정원","마을","원")):
        return "park",'<path d="M4 72Q19 46 50 60T91 58V79H5Z" fill="#9AC276"/>',pine(12,77,.72)+pine(85,78,.86)
    return "plaza",'<path d="M4 68H92V71H4ZM4 72H26L22 78H4ZM28 72H68L72 78H24ZM70 72H92V78H74Z" fill="#CABDA4"/>',pine(10,78,.54)+pine(85,78,.72)


def illustrate(place, source, theme, name, kind):
    scene, back, front = landscape(theme,name,kind)
    if theme=="airport":
        from badges import outline
        code = "ICN" if place=="kr.airport" else place.split("_")[-1].upper()
        if code in ("PUS","CJU","TAE","CJJ"):
            back = '<path d="M6 66L22 39L32 50L50 26L57 26L82 55L90 70Z" fill="#669883"/><path d="M39 42L50 26H57L68 40L56 35L53 39L49 35Z" fill="#E4EDE1"/>'
        front += '<rect x="32" y="60" width="32" height="16" rx="3" fill="#173C54" stroke="#FFFCF2"/>' + outline(code, 68, 9, 25, "white", center=48)
    if place in ("kr.gyeongbokgung","kr.gwanghwamun_square"):
        source = gate(3)
        if place=="kr.gwanghwamun_square":
            source = '<g transform="translate(15 1) scale(.68)">'+source+'</g><path d="M38 79L43 55H53L58 79Z" fill="#CEAC73"/><circle cx="48" cy="49" r="6" fill="#B88139"/>'
    elif place in ("kr.sungnyemun","kr.heunginjimun","kr.paldalmun"):
        # Preserve each gate's own form, adding a tiled roof line and gilded brackets.
        front += '<path d="M14 76H82" stroke="#E5D3B4" stroke-width="2"/>'
    elif place=="kr.cheomseongdae":
        source=observatory()
    if theme=="island" or kind=="city" and place.split(".")[-1] in {
        "naha","ishigaki","miyakojima","sanya","boracay","cebu","phuket","danang","phuquoc",
        "nhatrang","honolulu","hongkong","saipan","guam","penghu","bali","kotakinabalu","batam",
        "sydney","vancouver","sanfrancisco","kobe","singapore","auckland","seattle","doha"}:
        scene = "island"
        back = '<path d="M4 61Q24 56 43 61T92 61L87 79H10Z" fill="#38A9B7"/><path d="M8 67h17m41 6h17M16 76h8m53-10h10" stroke="white" stroke-width="1.5"/>'
    elif kind=="city" and place.split(".")[-1] in {
        "shizuoka","kagoshima","yonago","hakodate","sapporo","aomori","kathmandu","zurich","almaty",
        "guilin","zhangjiajie","bohol","lijiang","ulaanbaatar","saltlake","kota","chiangmai","kumamoto"}:
        scene = "ridge"
        back = '<path d="M4 59L24 23L45 53L65 33L92 67V77H6Z" fill="#75A6A0"/><path d="M17 36L24 23L35 39L24 33Z" fill="white"/>'
    if theme=="drive" and name.endswith(("대교","다리","교")):
        front += '<path d="M8 78H88" stroke="#2C97AD" stroke-width="3"/><path d="M11 77h13m7 2h15m18-2h9" stroke="#FFF9DC"/>'
    if "벚꽃" in name or "매화" in name:
        front += ''.join(f'<circle cx="{x}" cy="{y}" r="2.5" fill="#FFB2CA" stroke="#F66C89" stroke-width=".6"/>' for x,y in ((15,32),(21,40),(75,26),(65,34),(82,52)))
    root=ET.fromstring("<g>"+source+"</g>")
    art=''.join(finish(n,theme) for n in root)
    if place == "kr.gyeongbokgung":
        front += '<path d="M25 24Q48 28 71 24M23 40Q48 44 73 40" fill="none" stroke="#F4CA76" stroke-width="1.4"/>'
    elif place == "intl.fr.paris":
        front += '<path d="M43 48L55 57M53 48L41 57M42 53H54" fill="none" stroke="#845532" stroke-width="1.4"/>'
    elif place == "kr.seongsan":
        front += '<path d="M25 62L32 39L38 46L32 44ZM54 43L63 37L71 62L63 55Z" fill="#42755D"/>'
    return scene,back,art,front
