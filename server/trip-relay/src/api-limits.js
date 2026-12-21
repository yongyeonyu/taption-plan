import { DAY_MS } from "./time-units.js";
// API1124A01: 외부 API의 한도 표 하나. 서버(`GET /admin/api-usage`)·운영 콘솔(`tools/admin-console`)이 모두 이 파일만 본다.
// 숫자를 두 곳에 적지 않으려는 파일이라 다른 모듈을 import하지 않는다(콘솔이 Node에서 그대로 읽는다).
// - 모르는 한도는 null이다. 추측해서 채우지 않고 `where`(확인하는 곳)만 적는다.
// - 키 값·계정·메일은 여기에 두지 않는다.
// - 크레딧(금액·만료)은 이 표가 아니라 D1 `credit_grants`·`credit_snapshots`(0008)에 있다. 판정은 `credits.js`, 화면은 콘솔 「크레딧·사용량」 탭(CRD1128A01).
//   서버 AI 왕복은 `ai_usage_daily`에 날·공급자·모델·길별로 쌓인다(`ai-usage.js`).

/** 서버 전체 하루 카운터(Durable Object `global:<name>`의 `count:<name>`). limit이 null이면 막지 않고 세기만 한다.
 * resetZone(CRD1128A01 2-2, G4): 공급자 리셋 시간대(기본 UTC). Google Places는 태평양 자정(서머타임 반영), 국내 API는 KST 자정. */
export const COUNTERS = Object.freeze([
  { name: "flights", env: "FLIGHT_DAILY_CALLS", limit: 400, resetZone: "Asia/Seoul" },
  { name: "algolia-key", env: "ALGOLIA_KEY_DAILY", limit: 3_000 },
  { name: "algolia-search", env: "ALGOLIA_SEARCH_DAILY", limit: 5_000 },
  // CRD1128A02(G5): failClosed 카운터는 세지 못하면 상류를 부르지 않는다(하드 캡).
  { name: "google-places", env: "GOOGLE_PLACES_DAILY", limit: 30, failClosed: true, resetZone: "America/Los_Angeles" },
  { name: "tour", env: "TOUR_DAILY", limit: 1_000, resetZone: "Asia/Seoul" },
  { name: "kakao", env: "KAKAO_DAILY", limit: 10_000, resetZone: "Asia/Seoul" },
  { name: "ai-places-kakao", env: null, limit: 30, resetZone: "Asia/Seoul" },
  { name: "ex", env: "EX_DAILY", limit: null, resetZone: "Asia/Seoul" },
  { name: "tago", env: "TAGO_DAILY", limit: null, resetZone: "Asia/Seoul" },
  // API1124B01: MongoDB Atlas(M0) 호출 시도 수. 요청/일 쿼터가 없어 막지 않고 세기만 한다(대표가 조절할 한도가 없어 env도 없다).
  { name: "atlas-index", env: null, limit: null },
  { name: "atlas-query", env: null, limit: null },
  { name: "atlas-delete", env: null, limit: null },
  { name: "writes", env: "KV_DAILY_WRITE_BUDGET", limit: 80_000 },
]);

const BY_NAME = new Map(COUNTERS.map((counter) => [counter.name, counter]));
const KST_OFFSET_MS = 9 * 3_600_000;
const ZONE_FORMATTERS = new Map();

/** 카운터의 공급자 리셋 시간대(IANA 이름). 목록에 없는 이름은 UTC. */
export const counterResetZone = (name) => BY_NAME.get(name)?.resetZone ?? "UTC";

/** 주어진 시각(now)이 해당 시간대(zone)에서 어떤 날짜(`YYYY-MM-DD`)인가. 서머타임(America/Los_Angeles 등)을 자동 반영한다. */
export function zoneDayString(now, zone = "UTC") {
  if (!zone || zone === "UTC") return new Date(now).toISOString().slice(0, 10);
  if (zone === "Asia/Seoul") return new Date(now + KST_OFFSET_MS).toISOString().slice(0, 10);
  let fmt = ZONE_FORMATTERS.get(zone);
  if (!fmt) {
    try {
      fmt = new Intl.DateTimeFormat("en-CA", { timeZone: zone, year: "numeric", month: "2-digit", day: "2-digit" });
      ZONE_FORMATTERS.set(zone, fmt);
    } catch { return new Date(now).toISOString().slice(0, 10); }
  }
  return fmt.format(new Date(now));
}

/** 시간대 날짜를 정수 일수(epoch day)로. UTC일 때 `Math.floor(now / DAY_MS)`와 같다. */
export function zoneDayNumber(now, zone = "UTC") {
  if (!zone || zone === "UTC") return Math.floor(now / DAY_MS);
  if (zone === "Asia/Seoul") return Math.floor((now + KST_OFFSET_MS) / DAY_MS);
  return Math.floor(Date.parse(`${zoneDayString(now, zone)}T00:00:00Z`) / DAY_MS);
}

/** 해당 시간대의 다음 자정(리셋 시각)까지 남은 밀리초. DST 23h/25h 날도 정확히 찾는다. */
export function msUntilZoneMidnight(now, zone = "UTC") {
  if (!zone || zone === "UTC") return (Math.floor(now / DAY_MS) + 1) * DAY_MS - now;
  if (zone === "Asia/Seoul") {
    const shifted = now + KST_OFFSET_MS;
    return (Math.floor(shifted / DAY_MS) + 1) * DAY_MS - shifted;
  }
  const today = zoneDayString(now, zone);
  let lo = now, hi = now + 26 * 3_600_000;
  while (hi - lo > 1_000) {
    const mid = Math.floor((lo + hi) / 2);
    if (zoneDayString(mid, zone) === today) lo = mid;
    else hi = mid;
  }
  return Math.max(1_000, hi - now);
}

/** 코드에 적힌 기본 한도. 없는 이름·한도 없는 카운터는 null. */
export const counterDefault = (name) => BY_NAME.get(name)?.limit ?? null;

/** 지금 적용되는 한도: env에 양의 정수가 있으면 그 값, 아니면 기본값(null이면 한도 없음). */
export function counterLimit(env, name) {
  const counter = BY_NAME.get(name);
  if (!counter) return null;
  const value = counter.env ? Number(env?.[counter.env]) : NaN;
  return Number.isInteger(value) && value > 0 ? value : counter.limit;
}

/** 수를 세지 못하면 상류를 막아야 하는 카운터인가. */
export const counterFailsClosed = (name) => BY_NAME.get(name)?.failClosed === true;

/** 상류 주소가 어느 카운터에 드는가. 세지 않는 상류는 null. */
export function counterFor(target) {
  let url;
  try { url = new URL(String(target)); } catch { return null; }
  const { hostname, pathname } = url;
  if (hostname === "dapi.kakao.com" || hostname === "apis-navi.kakaomobility.com") return "kakao";
  if (hostname === "places.googleapis.com") return "google-places";
  if (hostname === "data.ex.co.kr") return "ex";
  if (hostname === "ws.bus.go.kr") return "tago";
  if (hostname === "apis.data.go.kr") {
    if (pathname.startsWith("/1613000/")) return "tago";
    if (pathname.startsWith("/B551011/")) return "tour";
  }
  return null;
}

/** Voyage AI 상한 기본값(VYG1124A01). 누적 상한은 모델마다다(totalTokens 임베딩, rerankTotalTokens 리랭크, CRD1128A02).
 * env `VOYAGE_DAILY_TOKEN_CAP`·`VOYAGE_TOTAL_TOKEN_CAP`·`VOYAGE_RERANK_TOTAL_TOKEN_CAP`·`VOYAGE_RPM`·`VOYAGE_TPM`으로만 바꾼다. */
export const VOYAGE_CAPS = Object.freeze({ dailyTokens: 1_000_000, totalTokens: 150_000_000, rerankTotalTokens: 150_000_000, rpm: 3, tpm: 10_000 });

/** 카드 등록(2026-11-24) 뒤 조직 상한 — Usage Tier 1(API1124B01). 화면 문구용. 서버가 스스로 조절하는 값은 VOYAGE_CAPS·env 쪽이다. */
export const VOYAGE_TIER1 = Object.freeze({
  tier: 1, at: "2026-11-24", rpm: 2_000,
  tpm: Object.freeze({ "voyage-4-lite": 16_000_000, "voyage-3.5-lite": 16_000_000, "voyage-4": 8_000_000,
    "voyage-3.5": 8_000_000, "voyage-code-4": 8_000_000, "voyage-4-large": 3_000_000, rerank: 4_000_000 }),
});

const en = (n) => n.toLocaleString("en-US");
/** Voyage 조직 상한 한 줄(서버 note·콘솔 키 문구가 함께 쓴다). */
export const voyageTier1Text = () => `조직 상한(${VOYAGE_TIER1.at} 결제수단 등록 → Usage Tier ${VOYAGE_TIER1.tier}): ${en(VOYAGE_TIER1.rpm)} RPM / voyage-4-lite ${en(VOYAGE_TIER1.tpm["voyage-4-lite"])} TPM`
  + `(voyage-4 ${en(VOYAGE_TIER1.tpm["voyage-4"])} · rerank ${en(VOYAGE_TIER1.tpm.rerank)})`;
/** 서버가 스스로 조절하는 Voyage 속도(env가 없을 때의 기본값). */
export const voyageSelfCapText = () => `서버가 스스로 조절하는 값은 VOYAGE_RPM·VOYAGE_TPM env입니다(기본 ${VOYAGE_CAPS.rpm} / ${en(VOYAGE_CAPS.tpm)} — 대표가 올리면 그 값으로 동작)`;

/** 기기가 숫자만 보고하는 API 이름(`POST /usage/report`). */
export const DEVICE_APIS = Object.freeze(["algolia_search", "google_map_load"]);

const DATA_GO_KR = "공공데이터포털(data.go.kr) › 마이페이지 › 데이터활용 › 활용신청 현황";

/**
 * 표에 올리는 API. today·month·total은 표시할 한도(모르면 null), source는 오늘 수의 출처:
 * server(중계 서버가 센 수) · device(기기가 숫자만 보고) · provider(공급자 화면에만 있음) · unconnected(키·연동이 아직 없음).
 * counter는 오늘 수를 읽을 서버 카운터, also는 같은 공급자 한도를 쓰는 다른 카운터(합쳐 보인다), deviceApi는 기기 보고 이름,
 * configured는 서버에 있어야 하는 env 이름들(값은 읽지 않고 있는지만 본다. 묶음 안은 「하나라도」).
 */
export const API_LIMITS = Object.freeze([
  { id: "voyage", label: "Voyage AI", provider: "Voyage AI(MongoDB Atlas)", unit: "tokens",
    today: VOYAGE_CAPS.dailyTokens, month: null, total: VOYAGE_CAPS.totalTokens, source: "server", configured: [["VOYAGE_API_KEY"]],
    where: "MongoDB Atlas › AI Model APIs › 사용량",
    note: `의미 검색(임베딩·리랭크). 우리가 건 상한(누적은 모델마다)이고 무료 토큰은 다시 차지 않습니다. ${voyageTier1Text()}. ${voyageSelfCapText()}` },
  // API1124B01: Voyage와 같은 회사(MongoDB)라 바로 뒤에 둔다. M0에는 요청/일 쿼터가 없어 한도는 모두 null이다(추측하지 않는다).
  { id: "mongodb_atlas", label: "MongoDB Atlas (벡터 색인)", provider: "MongoDB Atlas", unit: "requests",
    today: null, month: null, total: null, source: "server",
    counter: "atlas-query", also: ["atlas-index", "atlas-delete"],
    configured: [["ATLAS_URI"]],
    where: "MongoDB Atlas 대시보드 › Metrics(Logical Size=저장 용량·Connections·Opscounter) · Database › Collections(문서 수)",
    note: "무료 M0: 저장 0.5GB(문서+인덱스) · Search·Vector 인덱스 합계 3개(우리는 1,024차원 1개) · 100 ops/sec · 연결 500 · 7일간 10GB in/out. 요청/일 쿼터는 없습니다. 1건 약 4KB 계산으로 약 10만 건대 — 계산값이고 실제 Logical Size·문서 수는 Atlas 화면 값만 적습니다. 보유 크레딧 $500은 유료 클러스터 전환 때만 씁니다(만료 2027-11-20)" },
  { id: "algolia", label: "Algolia", provider: "Algolia", unit: "requests",
    today: counterDefault("algolia-search"), month: null, total: null, source: "server", counter: "algolia-search", deviceApi: "algolia_search",
    configured: [["ALGOLIA_APP_ID"], ["ALGOLIA_SEARCH_KEY"]],
    where: "Algolia 대시보드 › Usage",
    note: "검색은 앱이 서버를 거쳐 부릅니다. 월 검색·레코드·크레딧(Grow $10,000, 대표 제시) 사용률은 공급자 화면에서 봅니다" },
  { id: "google_places", label: "Google Places API (New)", provider: "Google Cloud", unit: "requests",
    today: counterDefault("google-places"), month: null, total: null, source: "server", counter: "google-places", configured: [["GOOGLE_PLACES_KEY"]],
    where: "Google Cloud 콘솔 › API 및 서비스 › Places API (New) › 할당량·측정항목",
    note: "장소 사진. 장소 하나에 호출 두 번(SearchText·사진)이고 호출마다 1씩 셉니다. 한도는 구글 콘솔에 건 값(GPH1114A11)" },
  { id: "google_maps_ios", label: "Google Maps SDK for iOS", provider: "Google Cloud", unit: "map loads",
    today: null, month: null, total: null, source: "device", deviceApi: "google_map_load",
    where: "Google Cloud 콘솔 › Google Maps Platform › 할당량",
    note: "지도는 기기에서 바로 그립니다. 서버는 못 세고, 앱이 지도 로드 수만 하루 한 번 보고합니다. 무료 크레딧·할당량은 콘솔에서 확인한 값만 넣습니다" },
  { id: "tour", label: "한국관광공사 TourAPI", provider: "한국관광공사(공공데이터포털)", unit: "requests",
    today: counterDefault("tour"), month: null, total: null, source: "server", counter: "tour", configured: [["TOUR_API_KEY", "TAGO_SERVICE_KEY"]],
    where: DATA_GO_KR,
    note: "한도는 대표 제시 값입니다 — 활용신청 화면에서 확인이 필요합니다" },
  { id: "kakao", label: "카카오 길찾기·로컬·이미지", provider: "카카오 디벨로퍼스", unit: "requests",
    today: counterDefault("kakao"), month: null, total: null, source: "server", counter: "kakao", also: ["ai-places-kakao"], configured: [["KAKAO_REST_API_KEY"]],
    where: "카카오 디벨로퍼스 › 내 애플리케이션 › 쿼터",
    note: "한도는 공급자 무료 한도(대표 제시). 우리가 건 값은 따로 있습니다: 키마다 500/일 · IP 2,000/일 · 분당 60, 서버 AI 장소 검색 30/일" },
  { id: "ex", label: "한국도로공사 통행료", provider: "한국도로공사(data.ex.co.kr)", unit: "requests",
    today: counterDefault("ex"), month: null, total: null, source: "server", counter: "ex", configured: [["EX_API_KEY"]],
    where: "data.ex.co.kr › OpenAPI 활용 › 인증키 화면",
    note: "영업소 목록·영업소간 통행료(/ex/units·/ex/fare). 한도는 코드에 적힌 값이 없어 세기만 합니다" },
  { id: "tago", label: "버스 정류장·노선(TAGO·서울)", provider: "국토교통부 TAGO·서울특별시(공공데이터포털)", unit: "requests",
    today: counterDefault("tago"), month: null, total: null, source: "server", counter: "tago", configured: [["TAGO_SERVICE_KEY"]],
    where: DATA_GO_KR,
    note: "코드가 부르는 것: /tago/stops·/tago/routes·/seoul/stops·/seoul/routes. 한도는 코드에 적힌 값이 없어 세기만 합니다" },
  { id: "hotpepper", label: "핫페퍼 구루메", provider: "리크루트(HOT PEPPER)", unit: "requests",
    today: 1_000, month: null, total: null, source: "unconnected",
    where: "핫페퍼 웹 서비스 › API 키 발급 화면",
    note: "키 발급 전입니다(RQY1123A01 5-1). 한도는 대표 제시 값이고, 키와 서버 연동이 있어야 켜집니다" },
  { id: "cloudflare", label: "Cloudflare Workers · D1 · R2", provider: "Cloudflare", unit: "D1 row writes",
    today: counterDefault("writes"), month: null, total: null, source: "server", counter: "writes",
    where: "Cloudflare 대시보드 › Workers & Pages · D1 · R2 › Metrics",
    note: "D1 행 쓰기만 서버가 셉니다(우리가 건 하루 예산). Workers 요청·D1 읽기·R2는 세지 않습니다" },
  { id: "posthog", label: "PostHog", provider: "PostHog", unit: "events",
    today: null, month: null, total: null, source: "provider", badge: "잠금됨",
    where: "PostHog › Settings › Billing · Usage",
    note: "결제 한도 $0.00 잠금(대표 설정 2026-11-16). 이벤트 수는 공급자 화면에서만 봅니다" },
]);
