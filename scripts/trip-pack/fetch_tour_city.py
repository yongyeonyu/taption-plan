#!/usr/bin/env python3
"""한국관광공사 TourAPI(공공데이터포털 KorService2)로 도시 시드를 만든다.

  TOUR_API_KEY=... python3 scripts/trip-pack/fetch_tour_city.py seoul --out build/trip-seed

시드는 `scripts/trip-pack/build_trip_pack.py`의 입력이다. 원본은 TourAPI 응답 그대로가 아니라 팩 칸에 맞춰 옮긴
값만 담는다(API 응답을 시드에 통째로 두지 않는다는 규칙은 그대로). 값은 전부 응답에서 온 것이고, 없는 칸은 넣지 않는다.
- `source`: `tour_api`(출처 표시), `checkedBy`: `tour-api`(역할 표기), `checkedAt`: 조회일.
- `sourceURL`: 관광공사 상세 페이지(출처 표시).
- `note`: 설명이 아니라 출처·확인일 한 줄이다. 상세 소개문(`overview`)은 `detailCommon2`를 건별로 불러야 해서
  이 스크립트에서 채우지 않는다(호출 한도·건수 때문에 다음 단계로 미룬다).
- 사진(`firstimage`)은 http 주소만 와서 넣지 않는다(https만 허용).
- 저작권 유형(`cpyrhtDivCd`)이 상업적 이용 가능인 항목만 넣는다(공공누리 1유형 등). 그 밖의 유형은 건너뛴다.

호출 수는 `--report`(기본 `<out>/<city>-fetch-report.json`)에 적는다. 하루 상세기능별 1,000건을 넘기지 않도록
`--max-pages`로 상한을 둘 수 있다.
"""
import argparse
import datetime
import json
import os
import re
import sys
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path

HOST = "https://apis.data.go.kr/B551011/KorService2"
FORMAT_SEED = "bokki-trip-seed"
SCHEMA = 1
CHECKED_BY = "tour-api"
NOTE = "한국관광공사 TourAPI 등록 정보 · {date} 확인"

# 지역 코드는 공공데이터포털 TourAPI `lDongRegnCd`(법정동 시도 코드)다. 도시를 더할 때 여기에만 적는다.
CITIES = {
    "seoul": {"region": "11", "nameKo": "서울", "name": "Seoul", "country": "KR"},
    "busan": {"region": "26", "nameKo": "부산", "name": "Busan", "country": "KR"},
    "jeju": {"region": "50", "nameKo": "제주", "name": "Jeju", "country": "KR"},
}

# contentTypeId → 팩 카테고리. 앱이 아는 카테고리만 쓴다(TripPackCategory).
# `lclsSystm2`가 있으면 그 값으로 한 번 더 가른다: 음식점 안의 카페, 쇼핑 안의 시장·백화점·쇼핑몰·대형마트만.
CONTENT_TYPES = {
    "12": {"category": "sight"},                       # 관광지
    "14": {"category": "sight"},                       # 문화시설
    "28": {"category": "themepark"},                   # 레포츠
    "32": {"category": "stay"},                        # 숙박
    "38": {"category": "shop", "only": {"SH01", "SH02", "SH03", "SH06"}},  # 쇼핑: 면세점·전문매장은 등록 잡음이 많아 뺀다
    "39": {"category": "restaurant", "cafe": "FD05"},  # 음식점, 카페/찻집은 cafe
}

# 상업적 이용이 가능한 저작권 유형. Type1(출처표시)·Type3(출처표시+변경금지)은 값 가공 없이 옮기므로 함께 둔다.
# (설명문을 요약·변경해 넣게 되면 Type3는 뺀다.)
ALLOWED_COPYRIGHT = {"Type1", "Type3", ""}

PHONE = re.compile(r"^[0-9+\-\s()]{5,20}$")
PLACEHOLDER_AREA = "서울특별시"


class FetchError(Exception):
    pass


class Tour:
    """TourAPI 호출기. 응답 본문·키를 로그에 남기지 않고, 호출 수만 센다."""

    def __init__(self, key, page_size=100, timeout=30):
        self.key = key
        self.page_size = page_size
        self.timeout = timeout
        self.calls = {}

    def get(self, operation, **params):
        query = {
            "serviceKey": self.key, "MobileOS": "IOS", "MobileApp": "BOKKIPlan", "_type": "json",
            "numOfRows": str(self.page_size), "pageNo": "1",
        }
        query.update({k: str(v) for k, v in params.items() if v is not None})
        url = f"{HOST}/{operation}?" + urllib.parse.urlencode(query, safe="")
        self.calls[operation] = self.calls.get(operation, 0) + 1
        try:
            with urllib.request.urlopen(url, timeout=self.timeout) as response:
                payload = json.loads(response.read().decode("utf-8", "replace"))
        except urllib.error.HTTPError as error:
            raise FetchError(f"{operation}: HTTP {error.code}") from None
        except (urllib.error.URLError, TimeoutError, json.JSONDecodeError) as error:
            raise FetchError(f"{operation}: {type(error).__name__}") from None
        header = (payload.get("response") or {}).get("header") or {}
        if header.get("resultCode") != "0000":
            raise FetchError(f"{operation}: {header.get('resultCode')} {header.get('resultMsg')}")
        return (payload.get("response") or {}).get("body") or {}

    def rows(self, operation, **params):
        body = self.get(operation, **params)
        items = (body.get("items") or {}).get("item") if isinstance(body.get("items"), dict) else None
        if isinstance(items, dict):
            items = [items]
        return items or [], body.get("totalCount") or 0

    def all(self, operation, **params):
        """쪽을 끝까지 넘긴다. totalCount가 잘못 와도 빈 쪽을 만나면 멈춘다."""
        out, page = [], 1
        while True:
            rows, total = self.rows(operation, pageNo=page, numOfRows=self.page_size, **params)
            out.extend(rows)
            if not rows or len(out) >= total or page >= 100:
                return out
            page += 1


def fetch_names(tour):
    """분류 코드 → 이름. lclsSystm1·2만 쓴다(태그 두 개)."""
    level1 = {row["code"]: row["name"] for row in tour.all("lclsSystmCode2")}
    level2 = {}
    for code in level1:
        for row in tour.all("lclsSystmCode2", lclsSystm1=code):
            level2[row["code"]] = row["name"]
    return level1, level2


def fetch_districts(tour, region):
    """법정동 시군구 코드 → 이름(예: 620 → 양천구). 없으면 주소에서 뽑는다."""
    districts = {}
    try:
        for row in tour.all("ldongCode2", lDongRegnCd=region):
            if row.get("code") and row.get("name"):
                districts[row["code"]] = row["name"]
    except FetchError:
        pass  # 이름을 못 받아도 주소에서 구 이름을 뽑아 쓴다
    return districts


def area_of(raw, districts):
    name = districts.get(raw.get("lDongSignguCd"))
    if name:
        return name
    address = raw.get("addr1") or ""
    parts = address.split()
    if len(parts) >= 2:
        return parts[1]
    return address or PLACEHOLDER_AREA


def text(value, limit=None):
    if not isinstance(value, str):
        return None
    value = value.strip()
    if not value:
        return None
    return value[:limit] if limit else value


def to_item(raw, spec, districts, level1, level2, checked_at):
    """응답 한 건 → 시드 항목. 좌표·이름이 없으면 None."""
    content_id = text(raw.get("contentid"))
    title = text(raw.get("title"), 120)
    try:
        lat = float(raw.get("mapy"))
        lng = float(raw.get("mapx"))
    except (TypeError, ValueError):
        return None
    if not content_id or not title or not (-90 <= lat <= 90 and -180 <= lng <= 180) or (lat == 0 and lng == 0):
        return None
    if raw.get("cpyrhtDivCd") not in ALLOWED_COPYRIGHT:
        return None
    systm2 = raw.get("lclsSystm2") or ""
    if spec.get("only") and systm2 not in spec["only"]:
        return None
    category = "cafe" if spec.get("cafe") and systm2 == spec["cafe"] else spec["category"]
    tags = [name for name in (level1.get(raw.get("lclsSystm1")), level2.get(systm2)) if name]
    address = text(raw.get("addr1"))
    extra = text(raw.get("addr2"))
    if address and extra and extra not in address:
        address = f"{address} {extra}"
    item = {
        "id": f"tour-{content_id}",
        "category": category,
        "name": title,
        "nameKo": title,
        "area": area_of(raw, districts),
        "lat": round(lat, 6),
        "lng": round(lng, 6),
        "note": NOTE.format(date=checked_at),
        "source": "tour_api",
        "sourceURL": f"https://korean.visitkorea.or.kr/detail/ms_detail.do?cotid={content_id}",
        "checkedAt": checked_at,
        "checkedBy": CHECKED_BY,
    }
    if address:
        item["address"] = address
    phone = text(raw.get("tel"), 20)
    if phone and PHONE.match(phone):
        item["phone"] = phone
    if tags:
        item["tags"] = tags[:12]
    return item


def build_seed(city, tour, checked_at, max_pages=None):
    info = CITIES[city]
    level1, level2 = fetch_names(tour)
    districts = fetch_districts(tour, info["region"])
    items, seen, skipped, by_type = [], set(), {}, {}
    for content_type, spec in CONTENT_TYPES.items():
        kept = skipped_type = fetched = 0
        page = 1
        while True:
            rows, total = tour.rows("areaBasedList2", lDongRegnCd=info["region"], contentTypeId=content_type,
                                    pageNo=page, numOfRows=tour.page_size, arrange="C")
            for raw in rows:
                item = to_item(raw, spec, districts, level1, level2, checked_at)
                if not item:
                    skipped_type += 1
                    continue
                if item["id"] in seen:
                    skipped_type += 1
                    continue
                seen.add(item["id"])
                items.append(item)
                kept += 1
            fetched += len(rows)
            page += 1
            if not rows or fetched >= total or (max_pages and page > max_pages):
                break
        by_type[content_type] = {"kept": kept, "skipped": skipped_type}
    items.sort(key=lambda item: (item["category"], item["id"]))
    categories = sorted({item["category"] for item in items})
    seed = {
        "format": FORMAT_SEED, "schema": SCHEMA, "city": city, "version": 1,
        "nameKo": info["nameKo"], "country": info["country"], "categories": categories, "items": items,
    }
    return seed, {"city": city, "region": info["region"], "checkedAt": checked_at,
                  "byContentType": by_type, "categories": categories,
                  "calls": tour.calls, "callsTotal": sum(tour.calls.values())}


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("city", choices=sorted(CITIES))
    parser.add_argument("--out", default=None, help="기본 build/trip-seed/<city>/seed.json")
    parser.add_argument("--report", default=None, help="기본 <out>/<city>-fetch-report.json")
    parser.add_argument("--checked-at", default=None, help="YYYY-MM-DD (기본: 오늘, Asia/Seoul)")
    parser.add_argument("--page-size", type=int, default=100)
    parser.add_argument("--max-pages", type=int, default=None)
    parser.add_argument("--key-file", default=None, help="인증키가 적힌 파일(값은 출력하지 않는다)")
    args = parser.parse_args(argv)

    key = (os.environ.get("TOUR_API_KEY") or "").strip()
    if not key and args.key_file:
        key = Path(args.key_file).read_text(encoding="utf-8").strip()
    if not key:
        print("인증키가 없습니다: 환경변수 TOUR_API_KEY 또는 --key-file", file=sys.stderr)
        return 2

    seoul = datetime.timezone(datetime.timedelta(hours=9))
    checked_at = args.checked_at or datetime.datetime.now(seoul).strftime("%Y-%m-%d")
    target = Path(args.out) if args.out else Path("build") / "trip-seed" / args.city
    target.mkdir(parents=True, exist_ok=True)
    tour = Tour(key, page_size=args.page_size)
    try:
        seed, report = build_seed(args.city, tour, checked_at, args.max_pages)
    except FetchError as error:
        print(f"수집 실패: {error} (호출 {tour.calls})", file=sys.stderr)
        return 3
    if not seed["items"]:
        print("항목이 없습니다(빈 시드는 만들지 않습니다)", file=sys.stderr)
        return 4
    (target / "seed.json").write_text(json.dumps(seed, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    report_path = Path(args.report) if args.report else target / f"{args.city}-fetch-report.json"
    report_path.write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    counts = ", ".join(f"{category}:{sum(1 for i in seed['items'] if i['category'] == category)}"
                       for category in seed["categories"])
    print(f"{args.city}: 항목 {len(seed['items'])}개({counts}) · 호출 {report['callsTotal']}회 · {target / 'seed.json'}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
