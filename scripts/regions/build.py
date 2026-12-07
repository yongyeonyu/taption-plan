#!/usr/bin/env python3
"""행정동 경계(GeoJSON)를 앱에 넣을 작은 이진 파일로 줄인다(RGN1206A01).

원자료: 통계청 SGIS 행정동 경계(공공누리 제1유형)를 가공한 vuski/admdongkor(CC BY 4.0).
    https://github.com/vuski/admdongkor  →  ver*/HangJeongDong_ver*.geojson
쓰는 법: python3 scripts/regions/build.py <내려받은.geojson> <자료 판, 예: 20261001>
결과: Packages/TaptionRouteEngine/Sources/TaptionRouteEngine/Travel/Resources/korea-regions.bin

형식(작은 끝 먼저): "KRRG" u8 판(1) u32 자료 판
  u16 이름 수, 이름마다 u8 길이 + UTF-8
  u16 지역 수, 지역마다 u16 시도·시군·구·동 이름 번호(없으면 0xFFFF), i32 서·남·동·북(1e-5도), u16 고리 수,
    고리마다 u16 점 수, i32 x0·y0, 이어서 (점 수 - 1) × i16 dx·dy
"""
import json, re, struct, sys
from pathlib import Path

Q = 1e-5            # 좌표 한 칸(약 1 m)
TOLERANCE = 35      # 단순화 허용 오차(칸, 약 35 m)
MIN_AREA = 150 * 150  # 이보다 작은 고리(작은 섬·구멍)는 뺀다(칸²)
NONE = 0xFFFF

def simplify(points, tolerance):
    """Douglas-Peucker(되부름 없이). points는 닫힌 고리(처음 = 끝)."""
    keep = [False] * len(points)
    keep[0] = keep[-1] = True
    # 닫힌 고리는 가장 먼 점을 하나 더 잡아 둘로 나눈다.
    far = max(range(len(points)), key=lambda i: (points[i][0] - points[0][0]) ** 2 + (points[i][1] - points[0][1]) ** 2)
    keep[far] = True
    stack = [(0, far), (far, len(points) - 1)]
    while stack:
        a, b = stack.pop()
        if b - a < 2: continue
        ax, ay = points[a]; bx, by = points[b]
        dx, dy = bx - ax, by - ay
        length = dx * dx + dy * dy
        worst, index = -1.0, a
        for i in range(a + 1, b):
            px, py = points[i]
            if length == 0:
                d = (px - ax) ** 2 + (py - ay) ** 2
            else:
                t = max(0.0, min(1.0, ((px - ax) * dx + (py - ay) * dy) / length))
                d = (px - ax - t * dx) ** 2 + (py - ay - t * dy) ** 2
            if d > worst: worst, index = d, i
        if worst > tolerance * tolerance:
            keep[index] = True
            stack += [(a, index), (index, b)]
    return [p for p, k in zip(points, keep) if k]

def area(ring):
    return abs(sum(ring[i][0] * ring[i + 1][1] - ring[i + 1][0] * ring[i][1] for i in range(len(ring) - 1))) / 2

def split_long(ring):
    """i16에 담기지 않는 긴 변은 사이 점을 넣는다."""
    out = [ring[0]]
    for x, y in ring[1:]:
        px, py = out[-1]
        steps = max(1, -(-max(abs(x - px), abs(y - py)) // 30_000))
        for s in range(1, steps + 1):
            out.append((px + (x - px) * s // steps, py + (y - py) * s // steps))
    return out

def main():
    source, version = Path(sys.argv[1]), int(sys.argv[2])
    features = json.loads(source.read_text(encoding="utf-8"))["features"]
    names, index = [], {}
    def name(text):
        if not text: return NONE
        if text not in index:
            index[text] = len(names); names.append(text)
        return index[text]
    regions, points = [], 0
    for feature in features:
        p = feature["properties"]
        sido, sgg = p["sidonm"], p["sggnm"]
        dong = p["adm_nm"].split(" ")[-1]
        # 「천안시서북구」 → 시 + 구. 구가 없는 시·군과 광역시의 구·군은 그대로.
        m = re.fullmatch(r"(.+시)(.+구)", sgg)
        city, district = (m.group(1), m.group(2)) if m else (sgg, None)
        if sgg == sido: city = None   # 세종특별자치시
        g = feature["geometry"]
        polygons = g["coordinates"] if g["type"] == "MultiPolygon" else [g["coordinates"]]
        rings = []
        for polygon in polygons:
            for ring in polygon:
                q = [(round(x / Q), round(y / Q)) for x, y in ring]
                if q[0] != q[-1]: q.append(q[0])
                if len(q) < 4: continue
                s = simplify(q, TOLERANCE)
                if len(s) < 4 or area(s) < MIN_AREA: continue
                rings.append(split_long(s))
        if not rings:  # 아주 작은 동은 단순화 전 가장 큰 고리를 그대로 둔다.
            biggest = max((r for polygon in polygons for r in polygon), key=len)
            q = [(round(x / Q), round(y / Q)) for x, y in biggest]
            rings.append(split_long(simplify(q, TOLERANCE / 4)))
        xs = [x for r in rings for x, _ in r]; ys = [y for r in rings for _, y in r]
        regions.append((name(sido), name(city), name(district), name(dong), min(xs), min(ys), max(xs), max(ys), rings))
        points += sum(len(r) for r in rings)
    out = bytearray(b"KRRG") + struct.pack("<BI", 1, version) + struct.pack("<H", len(names))
    for text in names:
        raw = text.encode("utf-8"); out += struct.pack("<B", len(raw)) + raw
    out += struct.pack("<H", len(regions))
    for sido, city, district, dong, west, south, east, north, rings in regions:
        out += struct.pack("<4H4iH", sido, city, district, dong, west, south, east, north, len(rings))
        for ring in rings:
            out += struct.pack("<H2i", len(ring), *ring[0])
            for (ax, ay), (bx, by) in zip(ring, ring[1:]):
                out += struct.pack("<2h", bx - ax, by - ay)
    target = Path(__file__).resolve().parents[2] / "Packages/TaptionRouteEngine/Sources/TaptionRouteEngine/Travel/Resources/korea-regions.bin"
    target.write_bytes(out)
    print(f"지역 {len(regions)} · 이름 {len(names)} · 점 {points} · {len(out)} 바이트 → {target}")

if __name__ == "__main__":
    main()
