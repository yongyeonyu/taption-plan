#!/usr/bin/env python3
"""국내 장소 도감 자료를 만든다(PLB1109A01).

places.tsv(시·도, id, 한글, 영어, 종류, 대략 위도·경도)의 이름을 Wikidata(CC0)에서 찾아
대략 좌표에서 가장 가까운 항목의 좌표를 쓴다. 대조에 실패한 곳은 빼고 보고한다.

그림만 갱신: uv run --with fonttools==4.69.1 python scripts/place-book/build.py --art-only
그림만 검사: 위 명령에서 --art-only 대신 --check-art 사용.
사용: build.py [--check-only]   결과: TaptionPlan/UI/MapHomeKoreaPlaceBookData.swift
"""
import json
import math
import pathlib
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

HERE = pathlib.Path(__file__).resolve().parent
OUTPUT = HERE.parents[1] / "TaptionPlan/UI/MapHomeKoreaPlaceBookData.swift"
CACHE = HERE / "wikidata-cache.json"
ICONS = HERE.parents[1] / "TaptionPlan/Assets.xcassets/PlaceBook"
API = "https://www.wikidata.org/w/api.php"
OSM = "https://nominatim.openstreetmap.org/search"
MAX_DISTANCE_M = {"building": 1_500, "area": 3_000, "nature": 12_000, "city": 40_000, "largeIsland": 20_000, "airport": 4_000}
REGIONS = [
    ("seoul", "서울", "Seoul"), ("busan", "부산", "Busan"), ("daegu", "대구", "Daegu"),
    ("incheon", "인천", "Incheon"), ("gwangju", "광주", "Gwangju"), ("daejeon", "대전", "Daejeon"),
    ("ulsan", "울산", "Ulsan"), ("sejong", "세종", "Sejong"), ("gyeonggi", "경기", "Gyeonggi"),
    ("gangwon", "강원", "Gangwon"), ("chungbuk", "충북", "Chungbuk"), ("chungnam", "충남", "Chungnam"),
    ("jeonbuk", "전북", "Jeonbuk"), ("jeonnam", "전남", "Jeonnam"), ("gyeongbuk", "경북", "Gyeongbuk"),
    ("gyeongnam", "경남", "Gyeongnam"), ("jeju", "제주", "Jeju"),
]
THEMES = [
    ("landmark", "명소", "Landmarks"), ("mountain", "산", "Mountains"), ("temple", "사찰", "Temples"),
    ("island", "섬", "Islands"), ("sea", "바다", "Sea"), ("tree", "나무·숲", "Trees & forests"),
    ("drive", "드라이브", "Scenic drives"), ("airport", "공항", "Airports"),
]


def get(params):
    query = urllib.parse.urlencode({**params, "format": "json"})
    request = urllib.request.Request(f"{API}?{query}", headers={"User-Agent": "taption-place-book-build/1.0"})
    for attempt in range(6):
        try:
            time.sleep(1.2)  # 공개 API 부담을 줄인다.
            with urllib.request.urlopen(request, timeout=30) as response:
                return json.load(response)
        except urllib.error.HTTPError as error:
            if attempt == 5 or error.code not in (429, 500, 502, 503, 504):
                raise
            time.sleep(float(error.headers.get("Retry-After") or 30 * (attempt + 1)))
        except urllib.error.URLError:
            if attempt == 5:
                raise
            time.sleep(10 * (attempt + 1))


def distance(a, b):
    p1, p2 = math.radians(a[0]), math.radians(b[0])
    dp, dl = p2 - p1, math.radians(b[1] - a[1])
    h = math.sin(dp / 2) ** 2 + math.cos(p1) * math.cos(p2) * math.sin(dl / 2) ** 2
    return 2 * 6_371_000 * math.asin(math.sqrt(h))


def candidates(name, cache):
    if name in cache:
        return cache[name]
    ids = [hit["id"] for hit in get({
        "action": "wbsearchentities", "search": name, "language": "ko", "uselang": "ko", "type": "item", "limit": 20,
    }).get("search", [])]
    found = []
    if ids:
        entities = get({"action": "wbgetentities", "ids": "|".join(ids), "props": "claims"}).get("entities", {})
        for qid in ids:
            for claim in entities.get(qid, {}).get("claims", {}).get("P625", []):
                value = claim["mainsnak"].get("datavalue", {}).get("value")
                if value:
                    found.append([qid, value["latitude"], value["longitude"]])
                    break
    cache[name] = found
    CACHE.write_text(json.dumps(cache, ensure_ascii=False, indent=0), encoding="utf-8")
    return found


def osm_candidates(name, cache):
    """Wikidata에 없는 곳의 2차 대조. Nominatim 사용 기준(초당 1건 이하)을 지킨다."""
    key = f"osm:{name}"
    if key in cache:
        return cache[key]
    query = urllib.parse.urlencode({"q": name, "format": "jsonv2", "countrycodes": "kr", "limit": 10})
    request = urllib.request.Request(f"{OSM}?{query}", headers={"User-Agent": "taption-place-book-build/1.0"})
    time.sleep(1.5)
    with urllib.request.urlopen(request, timeout=30) as response:
        found = [[f"osm:{hit['osm_type']}/{hit['osm_id']}", float(hit["lat"]), float(hit["lon"])] for hit in json.load(response)]
    cache[key] = found
    CACHE.write_text(json.dumps(cache, ensure_ascii=False, indent=0), encoding="utf-8")
    return found


def main():
    rows = [line.split("\t") for line in (HERE / "places.tsv").read_text(encoding="utf-8").splitlines() if line.strip()]
    if len({row[1] for row in rows}) != len(rows):
        raise SystemExit("id 중복")
    cache = json.loads(CACHE.read_text(encoding="utf-8")) if CACHE.exists() else {}
    kept, missed = [], []
    for row in rows:
        region, place_id, korean, english, kind, lat, lon = row[:7]
        approx = (float(lat), float(lon))
        search = [korean, korean.replace(" ", "")] + (row[7].split(",") if len(row) > 7 else [])
        hits = []
        for name in dict.fromkeys(search):
            hits += candidates(name, cache)
        ranked = sorted(((distance(approx, (h[1], h[2])), h) for h in hits), key=lambda item: item[0])
        if not ranked or ranked[0][0] > MAX_DISTANCE_M[kind]:
            for name in dict.fromkeys(search):
                hits += osm_candidates(name, cache)
            ranked = sorted(((distance(approx, (h[1], h[2])), h) for h in hits), key=lambda item: item[0])
        # 이름이 일치한 항목이 20km 안이면 대략 좌표의 오차로 본다(국내만).
        limit = max(MAX_DISTANCE_M[kind], 20_000) if place_id.startswith("kr.") else MAX_DISTANCE_M[kind]
        if ranked and ranked[0][0] <= limit:
            meters, hit = ranked[0]
            kept.append((region, place_id, korean, english, kind, hit[1], hit[2], hit[0], meters))
        else:
            missed.append((region, place_id, korean, int(ranked[0][0]) if ranked else None))
    CACHE.write_text(json.dumps(cache, ensure_ascii=False, indent=0), encoding="utf-8")
    print(f"대조 성공 {len(kept)} / 실패 {len(missed)}")
    for item in missed:
        print("MISS", *item)
    for item in sorted(kept, key=lambda k: -k[8])[:25]:
        print(f"FAR {int(item[8])}m {item[1]} {item[2]} {item[7]}")
    if "--check-only" in sys.argv:
        return
    themes = json.loads((HERE / "themes.json").read_text(encoding="utf-8"))
    airports = dict(line.split() for line in (HERE / "airports.tsv").read_text(encoding="utf-8").splitlines() if line.strip())
    lines = [
        "// scripts/place-book/build.py가 만든 파일입니다. 손으로 고치지 않습니다.",
        "// 좌표 출처: Wikidata(CC0), 일부 OpenStreetMap(ODbL).",
        "",
        "enum MapHomeKoreaPlaceBookData {",
        "    static let regions: [MapHomeKoreaRegion] = [",
    ]
    lines += [f'        .init(id: "{i}", name: "{k}", englishName: "{e}"),' for i, k, e in REGIONS]
    lines += ["    ]", "", "    static let themes: [MapHomeKoreaRegion] = ["]
    lines += [f'        .init(id: "{i}", name: "{k}", englishName: "{e}"),' for i, k, e in THEMES]
    lines += ["    ]", "", "    static let places: [MapHomeKoreaPlace] = ["]
    for region, place_id, korean, english, kind, lat, lon, _, _ in kept:
        safe = english.replace('"', '\\"')
        theme = theme_of(place_id, korean, kind, themes)
        theme_text = f'"{theme}"' if theme else "nil"
        airport_text = ""
        if place_id.startswith("intl."):
            items = []
            for spec in airports[place_id[5:]].split(","):
                iata, name, name_en = (spec.split(":") + ["", ""])[:3]
                found = airport_position(iata, (lat, lon), cache)
                if found:
                    items.append(f'.init(name: "{name}", englishName: "{name_en}", latitude: {found[0]:.5f}, longitude: {found[1]:.5f})')
                else:
                    print("NO AIRPORT", place_id, iata)
            airport_text = f", airports: [{', '.join(items)}]"
        lines.append(
            f'        .init(id: "{place_id}", region: "{region}", name: "{korean}", englishName: "{safe}", '
            f"theme: {theme_text}, kind: .{kind}, latitude: {lat:.5f}, longitude: {lon:.5f}{airport_text}),"
        )
    lines += ["    ]", "}", ""]
    OUTPUT.write_text("\n".join(lines), encoding="utf-8")
    print("wrote", OUTPUT.name)
    write_icons([item[1] for item in kept])
    (HERE / "qids.json").write_text(json.dumps({item[1]: item[7] for item in kept}, ensure_ascii=False, indent=0), encoding="utf-8")


def airport_position(iata, city, cache):
    """IATA 코드(Wikidata P238)로 공항 좌표를 찾아 도시 120km 안일 때만 쓴다."""
    key = f"iata:{iata}"
    if key not in cache:
        hits = get({"action": "query", "list": "search", "srsearch": f"haswbstatement:P238={iata}", "srlimit": 5})
        found = []
        ids = [hit["title"] for hit in hits.get("query", {}).get("search", [])]
        if ids:
            entities = get({"action": "wbgetentities", "ids": "|".join(ids), "props": "claims"}).get("entities", {})
            for qid in ids:
                for claim in entities.get(qid, {}).get("claims", {}).get("P625", []):
                    value = claim["mainsnak"].get("datavalue", {}).get("value")
                    if value:
                        found.append([value["latitude"], value["longitude"]])
                        break
        cache[key] = found
        CACHE.write_text(json.dumps(cache, ensure_ascii=False, indent=0), encoding="utf-8")
    near = [h for h in cache[key] if distance(city, (h[0], h[1])) <= 120_000]
    return near[0] if near else None


def theme_of(place_id, korean, kind, themes):
    for theme, ids in themes.items():
        if place_id in ids:
            return theme
    if not place_id.startswith("kr."):
        return None
    if kind == "nature" and korean.endswith("산"):
        return "mountain"
    if any(word in korean for word in ("해수욕장", "해변", "해안", "곶", "포구")):
        return "sea"
    if any(word in korean for word in ("나무", "숲", "관방제림", "비자림", "죽녹원", "정이품송")):
        return "tree"
    return "landmark"


def write_icons(ids, *, check=False):
    """icons/*.json의 조각을 공통 틀로 감싸 앱 그림 자산으로 쓴다."""
    bodies = {}
    for path in sorted((HERE / "icons").glob("*.json")):
        bodies.update(json.loads(path.read_text(encoding="utf-8")))
    missing = [place_id for place_id in ids if place_id not in bodies]
    if missing:
        raise SystemExit(f"아이콘 없음: {missing}")
    root = ICONS
    if not check:
        root.mkdir(parents=True, exist_ok=True)
    themes = json.loads((HERE / "themes.json").read_text(encoding="utf-8"))
    rows = [line.split("\t") for line in (HERE / "places.tsv").read_text().splitlines()]
    places = {row[1]: row[:5] for row in rows}
    areas = {key: ko for key, ko, _ in REGIONS}
    import badges
    import landmarks
    pictures = {}
    for place_id in ids:
        region, _, ko, en, kind = places[place_id]
        theme = theme_of(place_id, ko, kind, themes)
        name, area = ((en, badges.COUNTRY[place_id.split(".")[1]]) if region=="abroad"
                      else (ko, areas[region]))
        scene, back, art, front = landmarks.illustrate(place_id, bodies[place_id], theme, ko, kind)
        pictures[place_id] = svg(back, art, front, theme, badges.plate(name, area), scene)

    if check:
        mismatches = []
        for key, picture in pictures.items():
            name = "PlaceBook_" + key.replace(".", "_")
            folder = root / f"{name}.imageset"
            image = folder / f"{name}.svg"
            metadata = json.loads((folder / "Contents.json").read_text(encoding="utf-8"))
            if (not image.is_file() or image.read_bytes() != picture.encode("utf-8")
                    or metadata.get("images") != [{"filename": image.name, "idiom": "universal"}]
                    or metadata.get("properties", {}).get("preserves-vector-representation") is not None):
                mismatches.append(key)
        if mismatches:
            raise SystemExit(f"원본과 다른 그림 {len(mismatches)}개: {', '.join(mismatches[:10])}")
        print(f"원본과 일치하는 벡터 그림 {len(pictures)}개")
        return

    (root / "Contents.json").write_text('{\n  "info" : {\n    "author" : "xcode",\n    "version" : 1\n  }\n}\n')
    for place_id in ids:
        name = "PlaceBook_" + place_id.replace(".", "_")
        folder = root / f"{name}.imageset"
        folder.mkdir(exist_ok=True)
        (folder / f"{name}.svg").write_text(pictures[place_id], encoding="utf-8")
        (folder / "Contents.json").write_text(json.dumps({
            "images": [{"filename": f"{name}.svg", "idiom": "universal"}],
            "info": {"author": "xcode", "version": 1},
        }, indent=2) + "\n", encoding="utf-8")
    print("icons", len(ids))


# Warm paper rim separates the line art from video, dark maps and passport pages.
PALETTE = {
    "landmark": ("#FFE4BA", "#E6744D"), "temple": ("#FFD8CB", "#C55139"),
    "tree": ("#DCF1BD", "#48845D"), "mountain": ("#D3EAD8", "#328372"),
    "island": ("#BDEDE8", "#138E93"), "sea": ("#C9EDFF", "#3979AC"),
    "drive": ("#FFEAB9", "#CD762C"), "airport": ("#D1E3FF", "#476AAF"),
    None: ("#E6DEFF", "#795DAD"),
}


def svg(back, art, front, theme, plate, scene):
    sky, accent = PALETTE[theme]
    # 작은 크기에서도 배경과 본체가 분리되도록 장면별로 하늘을 바꾼다.
    if scene in ("island", "shore"):
        light = '<path d="M33 28q4-2 7 2q2-5 7-5M48 19q3-1 5 2q2-4 5-4" fill="none" stroke="#38556A" stroke-width="1.6"/>'
    elif scene in ("city", "runway"):
        light = '<path d="M26 34q0-5 6-5q4-9 11 0q5 0 6 5ZM47 20h10l-3-3h-5Z" fill="#FFFCF2"/>'
    else:
        light = '<path d="M25 33q0-5 6-5q4-8 10 0q5 0 5 5ZM31 37h13v1H31Z" fill="#FFFEF8"/>'
    return ('<svg xmlns="http://www.w3.org/2000/svg" width="54" height="54" viewBox="0 0 120 120">'
            '<g stroke-linecap="round" stroke-linejoin="round">'
            '<circle cx="60" cy="51" r="49" fill="#FFFCF2" stroke="#41383D" stroke-width="1.5"/>'
            f'<circle cx="60" cy="51" r="45" fill="{sky}"/>'
            '<path d="M24 31Q33 16 50 11M55 10l3-.3" fill="none" stroke="#FFFEF8" stroke-width="2.4"/>'
            f'<path d="M79 14Q80 21 87 22Q80 23 79 30Q78 23 71 22Q78 21 79 14ZM68 14h2v2h-2Z" fill="{accent}"/>'
            f'{light}'
            f'<g transform="translate(17.28 7) scale(.89)">{back}'
            f'<ellipse cx="48" cy="79" rx="34" ry="4" fill="{accent}" opacity=".3"/>'
            f'{art}{front}</g>{plate}</g></svg>')


if __name__ == "__main__":
    if sys.argv[1:] in (["--art-only"], ["--check-art"]):
        # Offline. Only redraw the assets already named in the shipped catalog.
        ids = [line.split("\t")[1] for line in (HERE / "places.tsv").read_text().splitlines()]
        expected = {"PlaceBook_" + key.replace(".", "_") for key in ids}
        if len(expected) != len(ids) or expected != {p.stem for p in ICONS.glob("*.imageset")}:
            raise SystemExit("Place catalog and asset IDs differ")
        write_icons(ids, check=sys.argv[1] == "--check-art")
    else:
        main()
