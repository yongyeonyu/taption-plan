// API1124A01: 외부 API의 한도 표 하나. 서버(`GET /admin/api-usage`)·운영 콘솔(`tools/admin-console`)이 모두 이 파일만 본다.
// 숫자를 두 곳에 적지 않으려는 파일이라 다른 모듈을 import하지 않는다(콘솔이 Node에서 그대로 읽는다).
// - 모르는 한도는 null이다. 추측해서 채우지 않고 `where`(확인하는 곳)만 적는다.
// - 키 값·계정·메일은 여기에 두지 않는다.

/** 서버 전체 하루 카운터(Durable Object `global:<name>`의 `count:<name>`). limit이 null이면 막지 않고 세기만 한다. */
export const COUNTERS = Object.freeze([
  { name: "flights", env: "FLIGHT_DAILY_CALLS", limit: 400 },
  { name: "algolia-key", env: "ALGOLIA_KEY_DAILY", limit: 3_000 },
  { name: "algolia-search", env: "ALGOLIA_SEARCH_DAILY", limit: 5_000 },
  { name: "google-places", env: "GOOGLE_PLACES_DAILY", limit: 30 },
  { name: "tour", env: "TOUR_DAILY", limit: 1_000 },
  { name: "kakao", env: "KAKAO_DAILY", limit: 10_000 },
  { name: "ai-places-kakao", env: null, limit: 30 },
  { name: "ex", env: "EX_DAILY", limit: null },
  { name: "tago", env: "TAGO_DAILY", limit: null },
  { name: "writes", env: "KV_DAILY_WRITE_BUDGET", limit: 80_000 },
]);

const BY_NAME = new Map(COUNTERS.map((counter) => [counter.name, counter]));

/** 코드에 적힌 기본 한도. 없는 이름·한도 없는 카운터는 null. */
export const counterDefault = (name) => BY_NAME.get(name)?.limit ?? null;

/** 지금 적용되는 한도: env에 양의 정수가 있으면 그 값, 아니면 기본값(null이면 한도 없음). */
export function counterLimit(env, name) {
  const counter = BY_NAME.get(name);
  if (!counter) return null;
  const value = counter.env ? Number(env?.[counter.env]) : NaN;
  return Number.isInteger(value) && value > 0 ? value : counter.limit;
}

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

/** Voyage AI 상한 기본값(VYG1124A01). env `VOYAGE_DAILY_TOKEN_CAP`·`VOYAGE_TOTAL_TOKEN_CAP`·`VOYAGE_RPM`·`VOYAGE_TPM`으로만 바꾼다. */
export const VOYAGE_CAPS = Object.freeze({ dailyTokens: 1_000_000, totalTokens: 150_000_000, rpm: 3, tpm: 10_000 });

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
    note: `의미 검색(임베딩·리랭크). 우리가 건 상한이고 무료 토큰은 다시 차지 않습니다. 현재 ${VOYAGE_CAPS.rpm} RPM / ${VOYAGE_CAPS.tpm.toLocaleString("en-US")} TPM(카드 등록 전)` },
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
