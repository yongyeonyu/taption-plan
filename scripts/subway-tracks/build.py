#!/usr/bin/env python3
"""지하철 역과 다음 역 사이의 실제 선로 모양을 OpenStreetMap에서 만든다(SUB1106A02).

1. `Packages/TaptionTransit/Sources/TaptionTransit/SubwayCatalog.swift`의 역 목록에서 같은 노선의 이웃 역 쌍을 고른다.
2. Overpass API로 그 둘레의 철도 선로(railway=subway·light_rail·rail·monorail·narrow_gauge)를 받는다.
   받은 원본은 `--cache` 폴더에 두고 다시 받지 않는다.
3. 선로를 그래프로 이어 역 쌍마다 가장 짧은 선로 길을 찾고, 6m 오차로 줄여
   `Packages/TaptionTransit/Sources/TaptionTransit/SubwayTrackData.swift`를 쓴다. 길이 직선의 2.2배+500m를 넘으면 버린다(앱은 직선으로 그린다).

선로 모양은 © OpenStreetMap contributors, ODbL 1.0이다. 생성 파일도 같은 조건으로 공개한다.
사용: python3 -I scripts/subway-tracks/build.py --cache build/validation/SUB1106A02/osm
"""
import argparse
import base64
import hashlib
import heapq
import json
import math
import os
import re
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
CATALOG = os.path.join(ROOT, "Packages/TaptionTransit/Sources/TaptionTransit/SubwayCatalog.swift")
OUTPUT = os.path.join(ROOT, "Packages/TaptionTransit/Sources/TaptionTransit/SubwayTrackData.swift")
OVERPASS = "https://overpass-api.de/api/interpreter"
AGENT = "BOKKI-Plan-subway-track-build/1.0"
MAX_PAIR_METERS = 8_000
SNAP_METERS = 500
SIMPLIFY_METERS = 6
PENALTY = {"yard": 4.0, "siding": 3.0, "spur": 2.5}


def meters(a, b):
    lat = math.radians((a[0] + b[0]) / 2)
    dy = (a[0] - b[0]) * 111_320
    dx = (a[1] - b[1]) * 111_320 * math.cos(lat)
    return math.hypot(dx, dy)


def stations():
    text = open(CATALOG, encoding="utf-8").read()
    packed = re.search(r'packedRoutes[^"]*"""?\s*([A-Za-z0-9+/=\s]+?)\s*"""?', text) or re.search(r'packedRoutes[^"]*"([A-Za-z0-9+/=]+)"', text)
    rows = base64.b64decode(re.sub(r"\s", "", packed.group(1))).decode("utf-8").split("\n")
    result = []
    for row in rows:
        fields = row.split("\t")
        if len(fields) == 5 and fields[3] and fields[4]:
            result.append((fields[0], int(fields[1]), fields[2], float(fields[3]), float(fields[4])))
    return result


def all_stations():
    """좌표가 없는 역까지 (노선, 순서, 이름, 위도|None, 경도|None)."""
    text = open(CATALOG, encoding="utf-8").read()
    packed = re.search(r'packedRoutes[^"]*"""?\s*([A-Za-z0-9+/=\s]+?)\s*"""?', text) or re.search(r'packedRoutes[^"]*"([A-Za-z0-9+/=]+)"', text)
    result = []
    for row in base64.b64decode(re.sub(r"\s", "", packed.group(1))).decode("utf-8").split("\n"):
        f = row.split("\t")
        if len(f) == 5:
            result.append((f[0], int(f[1]), f[2], float(f[3]) if f[3] else None, float(f[4]) if f[4] else None))
    return result


def station_key(name):
    """'하단(부산본병원)'·'동대구역' → '하단'·'동대구'. OSM 역 이름과 맞춰 보는 열쇠."""
    base = re.sub(r"\(.*?\)", "", name).replace(" ", "")
    return base[:-1] if base.endswith("역") and len(base) > 2 else base


def fill_coordinates(rows, nodes):
    """좌표 없는 역을 같은 노선·같은 도시 무리 근처 OSM 역 노드 이름으로 채운다.
    무리 하나에서만, 그리고 앞뒤 순서(±1) 역이 6km 안에 있을 때만 쓴다(REV1107A02)."""
    by_name = {}
    for node in nodes:
        tags = node.get("tags", {})
        for key in {station_key(tags.get("name", "")), station_key(tags.get("name:ko", ""))} - {""}:
            by_name.setdefault(key, []).append((node["lat"], node["lon"]))
    filled = []
    by_line = {}
    for row in rows:
        by_line.setdefault(row[0], []).append(row)
    for line, line_rows in sorted(by_line.items()):
        located = [r for r in line_rows if r[3] is not None]
        groups = cities(located) if located else []
        for row in line_rows:
            if row[3] is not None:
                continue
            choices = []
            for group in groups:
                neighbors = [(g[3], g[4]) for g in group if abs(g[1] - row[1]) == 1]
                points = [p for p in by_name.get(station_key(row[2]), [])
                          if any(meters(p, n) <= 6_000 for n in neighbors)]
                if points and all(meters(p, points[0]) <= 1_500 for p in points):
                    lat = sum(p[0] for p in points) / len(points)
                    lon = sum(p[1] for p in points) / len(points)
                    choices.append((lat, lon))
            if len(choices) == 1:
                filled.append((line, row[1], row[2], round(choices[0][0], 6), round(choices[0][1], 6)))
    return filled


def pairs(rows):
    by_line = {}
    for row in rows:
        by_line.setdefault(row[0], []).append(row)
    result = {}
    for line_name, line_rows in sorted(by_line.items()):
        # '1호선'·'2호선'처럼 여러 도시가 같은 노선 이름과 순서 번호를 쓴다. 도시별로 먼저 나눈다.
        for city in cities(line_rows):
            city.sort(key=lambda r: r[1])
            for a, b in zip(city, city[1:]):
                pa, pb = (a[3], a[4]), (b[3], b[4])
                if 0 < meters(pa, pb) <= MAX_PAIR_METERS:
                    result.setdefault((pa, pb) if pa <= pb else (pb, pa), line_name)
    return dict(sorted(result.items()))


def cities(rows, link_meters=20_000):
    """역끼리 20km 안으로 이어진 무리. 수도권 1호선처럼 길게 뻗어도 역 간격이 짧아 한 무리다."""
    parent = list(range(len(rows)))
    def root(i):
        while parent[i] != i:
            parent[i] = parent[parent[i]]
            i = parent[i]
        return i
    for i in range(len(rows)):
        for j in range(i + 1, len(rows)):
            if meters((rows[i][3], rows[i][4]), (rows[j][3], rows[j][4])) <= link_meters:
                parent[root(i)] = root(j)
    groups = {}
    for i, row in enumerate(rows):
        groups.setdefault(root(i), []).append(row)
    return list(groups.values())


def cells(pair_list, size=0.1):
    touched = set()
    for a, b in pair_list:
        for lat in (min(a[0], b[0]) - 0.01, max(a[0], b[0]) + 0.01):
            for lon in (min(a[1], b[1]) - 0.01, max(a[1], b[1]) + 0.01):
                touched.add((math.floor(lat / size), math.floor(lon / size)))
        lo = (math.floor(min(a[0], b[0]) / size), math.floor(min(a[1], b[1]) / size))
        hi = (math.floor(max(a[0], b[0]) / size), math.floor(max(a[1], b[1]) / size))
        for i in range(lo[0], hi[0] + 1):
            for j in range(lo[1], hi[1] + 1):
                touched.add((i, j))
    return sorted((i * size, j * size, (i + 1) * size, (j + 1) * size) for i, j in touched)


RAIL_SELECTOR = 'way["railway"~"^(subway|light_rail|rail|monorail|narrow_gauge)$"]'
STATION_SELECTOR = 'node["railway"~"^(station|halt)$"]'


def fetch(boxes, cache, selector=RAIL_SELECTOR, tail="out body;>;out skel qt;"):
    os.makedirs(cache, exist_ok=True)
    elements = []
    for start in range(0, len(boxes), 25):
        parts = "".join(
            f'{selector}({s:.3f},{w:.3f},{n:.3f},{e:.3f});'
            for s, w, n, e in boxes[start:start + 25]
        )
        query = f"[out:json][timeout:180];({parts});{tail}"
        # 같은 요청이면 받은 원본을 다시 쓴다. 상자가 바뀌면 새로 받는다.
        path = os.path.join(cache, f"rail-{hashlib.sha256(query.encode()).hexdigest()[:16]}.json")
        if not os.path.exists(path):
            data = urllib.parse.urlencode({"data": query}).encode()
            request = urllib.request.Request(OVERPASS, data=data, headers={"User-Agent": AGENT})
            for attempt in range(5):
                try:
                    with urllib.request.urlopen(request, timeout=240) as response:
                        body = response.read()
                    break
                except (urllib.error.HTTPError, urllib.error.URLError, TimeoutError):
                    if attempt == 4:
                        raise
                    time.sleep(30 * (attempt + 1))
            json.loads(body)
            open(path, "wb").write(body)
            time.sleep(5)
        elements += json.load(open(path, encoding="utf-8"))["elements"]
    return elements


def graph(elements):
    nodes = {e["id"]: (e["lat"], e["lon"]) for e in elements if e["type"] == "node"}
    edges = {}
    for way in (e for e in elements if e["type"] == "way"):
        tags = way.get("tags", {})
        penalty = PENALTY.get(tags.get("service"), 1.0)
        label = " ".join(tags.get(k, "") for k in ("name", "name:ko", "ref", "line"))
        ids = [n for n in way["nodes"] if n in nodes]
        for u, v in zip(ids, ids[1:]):
            cost = meters(nodes[u], nodes[v]) * penalty
            edges.setdefault(u, []).append((v, cost, label))
            edges.setdefault(v, []).append((u, cost, label))
    grid = {}
    for node in edges:
        lat, lon = nodes[node]
        grid.setdefault((int(lat / 0.004), int(lon / 0.004)), []).append(node)
    return nodes, edges, grid


def near(point, nodes, grid, limit=60):
    cx, cy = int(point[0] / 0.004), int(point[1] / 0.004)
    found = []
    for i in range(cx - 1, cx + 2):
        for j in range(cy - 1, cy + 2):
            for node in grid.get((i, j), []):
                d = meters(point, nodes[node])
                if d <= SNAP_METERS:
                    found.append((d, node))
    return sorted(found)[:limit]


# 선로 이름에서 찾을 노선 표시. '철도'·'라인'·'중앙'처럼 흔한 말은 넣지 않는다(REV1107A02).
LINE_ALIASES = {
    "수인분당": {"수인", "분당"}, "경의중앙": {"경의"}, "공항철도": {"공항"}, "에버라인": {"에버", "용인경전철"},
    "김포골드라인": {"김포골드", "김포도시철도"}, "우이신설": {"우이"}, "부산김해경전철": {"김해"},
    "GTX-A": {"GTX"}, "자기부상": {"자기부상"}, "신분당": {"신분당"}, "의정부": {"의정부경전철"},
}


def tokens(line):
    return {line} | LINE_ALIASES.get(line, set())


OTHER_LINE_PENALTY = 1.5


def shortest(a, b, nodes, edges, grid, line=""):
    """같은 노선 이름이 붙은 선로를 우선한다. 나란히 달리는 다른 노선(공항철도 옆 9호선 등)으로 새지 않게 한다."""
    wanted = tokens(line)
    starts, ends = near(a, nodes, grid), dict((n, d) for d, n in near(b, nodes, grid))
    if not starts or not ends:
        return None
    straight = meters(a, b)
    cutoff = straight * 3 + 1_000
    best = {n: d for d, n in starts}
    parent = {}
    heap = [(d, n) for d, n in starts]
    heapq.heapify(heap)
    goal, goal_cost = None, math.inf
    while heap:
        cost, node = heapq.heappop(heap)
        if cost > best.get(node, math.inf) or cost > cutoff or cost >= goal_cost:
            continue
        if node in ends and cost + ends[node] < goal_cost:
            goal, goal_cost = node, cost + ends[node]
        for nxt, base, label in edges.get(node, []):
            step = base if not wanted or any(t in label for t in wanted) else base * OTHER_LINE_PENALTY
            value = cost + step
            if value < best.get(nxt, math.inf):
                best[nxt] = value
                parent[nxt] = node
                heapq.heappush(heap, (value, nxt))
    if goal is None:
        return None
    chain = [goal]
    while chain[-1] in parent:
        chain.append(parent[chain[-1]])
    points = [a] + [nodes[n] for n in reversed(chain)] + [b]
    length = sum(meters(p, q) for p, q in zip(points, points[1:]))
    return points if length <= straight * 2.2 + 500 else None


def simplify(points, tolerance=SIMPLIFY_METERS):
    if len(points) < 3:
        return points
    def offset(p, a, b):
        ax, ay = 0.0, 0.0
        bx, by = (b[1] - a[1]) * 111_320 * math.cos(math.radians(a[0])), (b[0] - a[0]) * 111_320
        px, py = (p[1] - a[1]) * 111_320 * math.cos(math.radians(a[0])), (p[0] - a[0]) * 111_320
        length = math.hypot(bx, by)
        if length == 0:
            return math.hypot(px, py)
        return abs(bx * py - by * px) / length
    keep = [False] * len(points)
    keep[0] = keep[-1] = True
    stack = [(0, len(points) - 1)]
    while stack:
        i, j = stack.pop()
        far, index = 0.0, None
        for k in range(i + 1, j):
            d = offset(points[k], points[i], points[j])
            if d > far:
                far, index = d, k
        if index is not None and far > tolerance:
            keep[index] = True
            stack += [(i, index), (index, j)]
    return [p for p, k in zip(points, keep) if k]


def quantize(value):
    return int(math.floor(value * 100_000 + 0.5))


def encode(points):
    out, last = [], (0, 0)
    for lat, lon in points:
        q = (quantize(lat), quantize(lon))
        for delta in (q[0] - last[0], q[1] - last[1]):
            value = ~(delta << 1) if delta < 0 else delta << 1
            while value >= 0x20:
                out.append(chr((0x20 | (value & 0x1F)) + 63))
                value >>= 5
            out.append(chr(value + 63))
        last = q
    return "".join(out)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--cache", required=True)
    args = parser.parse_args()
    every = all_stations()
    located = [r for r in every if r[3] is not None]
    station_boxes = cells([((r[3], r[4]), (r[3], r[4])) for r in located], size=0.2)
    station_nodes = [e for e in fetch(station_boxes, args.cache, STATION_SELECTOR, "out body;") if e["type"] == "node"]
    filled = fill_coordinates(every, station_nodes)
    rows = located + [f for f in filled]
    pair_list = pairs(rows)
    nodes, edges, grid = graph(fetch(cells(pair_list), args.cache))
    lines, missing = [], 0
    for (a, b), line in pair_list.items():
        path = shortest(a, b, nodes, edges, grid, line)
        if path is None:
            missing += 1
            continue
        key = f"{quantize(a[0])},{quantize(a[1])},{quantize(b[0])},{quantize(b[1])}"
        lines.append(f"{key}\t{encode(simplify(path))}")
    body = "\n".join(lines)
    header = (
        "// 생성 파일: scripts/subway-tracks/build.py. 손으로 고치지 않는다.\n"
        "// 지하철 선로 모양 © OpenStreetMap contributors, ODbL 1.0 (https://www.openstreetmap.org/copyright).\n"
        "// 한 줄은 '앞 역 위도,경도,뒤 역 위도,경도(1e-5 정수)<TAB>Google polyline(1e-5)'이다.\n"
    )
    fill_body = "\n".join(f"{l}\t{o}\t{n}\t{la}\t{lo}" for l, o, n, la, lo in filled)
    swift = (header + "enum SubwayTrackData {\n    static let packed = #\"\"\"\n" + body + "\n\"\"\"#\n\n"
             + "    /// 역 목록에 좌표가 없는 역을 OSM 역 노드 이름으로 채운 것. '노선<TAB>순서<TAB>이름<TAB>위도<TAB>경도'.\n"
             + "    static let stationFill = #\"\"\"\n" + fill_body + "\n\"\"\"#\n}\n")
    open(OUTPUT, "w", encoding="utf-8").write(swift)
    missing_coords = sum(1 for r in every if r[3] is None) - len(filled)
    print(f"좌표 채움 {len(filled)}, 남은 좌표 없는 역 {missing_coords}, 역 쌍 {len(pair_list)}, 선로 {len(lines)}, 못 찾음 {missing}, 크기 {len(swift.encode()) // 1024}KB", file=sys.stderr)


if __name__ == "__main__":
    main()
