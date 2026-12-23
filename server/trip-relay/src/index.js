// Taption Plan trip relay (TRP1110A04). An AI assistant POSTs a trip JSON with the user's key;
// the app GETs it on launch, shows a preview, and DELETEs it once the user applies it. Only a SHA-256 hash of the key is
// stored, plans expire after 3 days, and nothing else about the user is kept or logged.
// AIR1110A01/TRP1110A07 add an activity history the app uploads for the AI and a command queue the AI fills for the app.
// AIR1110A02/SEC1110A01 add scoped AI keys, per-user DEK encryption (v2), summaries, a remote MCP endpoint and OpenAPI.
// SEC1110A02 requires registration (/register), adds a PIN, a per-master Durable Object (keys, queue, budgets, PIN tries),
// per-route limits and encrypted metadata. AIR1110A03 adds OAuth 2.1 for MCP connectors and more AI actions.
import { miniSession, miniSessionOwner } from "./mini-session.js";
import { runCleanup } from "./cleanup.js";
import { withD1 } from "./d1kv.js";
import * as apns from "./apns.js";
import * as rules from "./rules.js";
import { deleteDeviceQueries, readPendingDeviceQueries, saveDeviceQueryResult } from "./device-query.js";
import * as share from "./share.js";
import { createInvite, exchange } from "./invites.js";
import { changes, signalAgents, realtimeRoute } from "./realtime.js";
import * as shared from "./shared.js";
import { createSetup, readSetup } from "./setup.js";
import { exFare, exUnits } from "./expressway.js";
import { dailyBudget, flightsSchedule, flightsStatus } from "./flights.js";
import { trainDailyBudget, trainsSchedule } from "./trains.js";
import { busDailyBudget, busesSchedule } from "./buses.js";
import * as algolia from "./algolia.js";
import { embedRoute, rerankRoute } from "./voyage.js";
import { batchRoute, catalogRoute, deleteIndexRoute, indexRoute, queryRoute } from "./search-store.js";
import { adminUsageRoute, meteredFetch, meteredResponse, reportRoute } from "./api-usage.js";
import { SNAPSHOT_CRON, creditsRoute, runCreditSnapshot } from "./credits.js";
import { converseRoute } from "./assist.js";
import { kakaoDirections } from "./directions.js";
import { fxRoute } from "./fx.js";
import { publicRoute as publicAssets } from "./public.js";
import * as classifier from "./classifier.js";
import * as aiCore from "./ai-core.js";
import { commandRoute } from "./ai-gateway.js";
import { fallbackRoute } from "./ai-fallback.js";
import { feedbackRoute, publicRules } from "./ai-learning.js";
import * as merchants from "./merchants.js";
import { eraseAccountData } from "./account.js";
import { open, seal, sha256Hex, storageCryptoKey, vault } from "./crypto.js";
import { bearer, json, limited, readBody, tooMany, writeAllowed } from "./http.js";
import { allows, buryLegacyWrap, importLegacyKeys, keyring, keysRoute, pinResetRoute, pinRoute, registerRoute, resealLegacyWrap, resolveKey, sealInfo } from "./keys.js";
import { mcpRoute, actionList } from "./mcp.js";
import { authorizeRoute, authorizationServer, createConnectCode, protectedResource, registerClient, resourceMetadataUrl, tokenRoute } from "./oauth.js";
import { openapi } from "./openapi.js";
import { LIMITS, ipState, userState } from "./state.js";
import * as store from "./store.js";

export { open, seal, storageCryptoKey, vault };
export { UserState } from "./state.js";
export { ShareRoom } from "./share.js";
export { RealtimeRoom } from "./realtime.js";
export { isActivityUpload, isCommand, isCommandResults, isTripPlan } from "./validate.js";

export async function storageKey(token) {
  return "plan:" + (await sha256Hex(token));
}

// Kakao Local keyword search proxy (REV1110A03). The REST key is a server key; shipping it inside the app
// let anyone pull it from the IPA. The app calls this route instead and the key stays a Worker secret.
// SEC1110A02: only registered keys (the install's search key or the master) may call it; 500 a day per key (DO).
// REV1110A06: the per-IP minute limit runs before auth (route), and each IP gets 2,000 searches a day across all its keys.
const KAKAO_URL = "https://dapi.kakao.com/v2/local/search/keyword.json";
const KAKAO_PARAMS = ["query", "x", "y", "radius", "sort", "size", "page"];
// TAU1110A01: 머문 곳 이름 후보. 좌표 주변 카테고리(음식점 FD6·카페 CE7 등) 검색.
const KAKAO_CATEGORY_URL = "https://dapi.kakao.com/v2/local/search/category.json";
const KAKAO_CATEGORY_PARAMS = ["category_group_code", "x", "y", "radius", "sort", "size", "page"];
const CATEGORY_CODE = /^[A-Z]{2}\d$/;

export async function kakaoKeyword(request, env, fetcher = fetch, category = false) {
  if (request.method !== "GET") return json({ error: "method_not_allowed" }, 405);
  if (!env.KAKAO_REST_API_KEY) return json({ error: "unavailable" }, 503);
  const incoming = new URL(request.url).searchParams;
  if (category) {
    const code = incoming.get("category_group_code") ?? "";
    const x = Number(incoming.get("x") ?? NaN), y = Number(incoming.get("y") ?? NaN), radius = Number(incoming.get("radius") ?? 50);
    if (!CATEGORY_CODE.test(code) || !(Math.abs(x) <= 180) || !(Math.abs(y) <= 90) || !(radius >= 1 && radius <= 500)) return json({ error: "bad_query" }, 400);
  } else {
    const query = incoming.get("query") ?? "";
    if (!query.trim() || query.length > 100) return json({ error: "bad_query" }, 400);
  }
  const target = new URL(category ? KAKAO_CATEGORY_URL : KAKAO_URL);
  for (const name of category ? KAKAO_CATEGORY_PARAMS : KAKAO_PARAMS) {
    const value = incoming.get(name);
    if (value !== null) target.searchParams.set(name, value.slice(0, 100));
  }
  // S2: 상류 네트워크 오류·DNS 실패로 fetch가 던져도 처리되지 않은 500이 아니라 502로 돌려준다.
  let upstream, text;
  try {
    upstream = await fetcher(target, { headers: { authorization: `KakaoAK ${env.KAKAO_REST_API_KEY}` } });
    if (!upstream.ok) return json({ error: "upstream", status: upstream.status }, 502);
    text = await upstream.text();
  } catch { return json({ error: "upstream_failed" }, 502); }
  return new Response(text, {
    status: upstream.status,
    headers: { "content-type": "application/json; charset=utf-8", "cache-control": "no-store" },
  });
}

// 장소 사진 찾기(PHX1114A01, 대표 지시 「카드에 사진을 최대한 받아오고 싶다」). 카카오(다음) 이미지 검색을 같은 키로 대신 부른다.
// 앱에는 사진 주소·크기·출처 사이트·출처 글 주소만 돌려준다(5건). 사진 자체는 서버를 거치지 않고 서버에 남기지도 않는다.
const KAKAO_IMAGE_URL = "https://dapi.kakao.com/v2/search/image";
export async function kakaoImage(request, env, fetcher = fetch) {
  if (request.method !== "GET") return json({ error: "method_not_allowed" }, 405);
  if (!env.KAKAO_REST_API_KEY) return json({ error: "unavailable" }, 503);
  const query = new URL(request.url).searchParams.get("query") ?? "";
  if (!query.trim() || query.length > 100) return json({ error: "bad_query" }, 400);
  const target = new URL(KAKAO_IMAGE_URL);
  target.searchParams.set("query", query);
  target.searchParams.set("size", "5");
  let upstream;
  try { upstream = await fetcher(target, { headers: { authorization: `KakaoAK ${env.KAKAO_REST_API_KEY}` } }); } catch { return json({ error: "upstream_failed" }, 502); }
  if (!upstream.ok) return json({ error: "upstream", status: upstream.status }, 502);
  let found;
  try { found = await upstream.json(); } catch { return json({ error: "upstream" }, 502); }
  const https = (v) => typeof v === "string" && v.startsWith("https://") && v.length <= 600;
  const documents = (Array.isArray(found?.documents) ? found.documents : []).filter((d) => https(d?.image_url) || https(d?.thumbnail_url)).slice(0, 5).map((d) => ({
    ...(https(d.image_url) ? { image: d.image_url } : {}), ...(https(d.thumbnail_url) ? { thumbnail: d.thumbnail_url } : {}),
    width: Number(d.width) || 0, height: Number(d.height) || 0,
    site: typeof d.display_sitename === "string" ? d.display_sitename.slice(0, 40) : "", ...(https(d.doc_url) ? { page: d.doc_url } : {}),
  }));
  return json({ documents }, 200);
}

// 장소 사진의 다른 출처(PHS1114A01, 대표 선택: Mapillary 거리 사진·관광공사 TourAPI·Unsplash·Pexels). 키는 모두 Worker 비밀값이고
// 없는 출처는 503으로 꺼져 있다. 앱에는 사진 주소·출처 표시·출처 주소만 돌려준다(3건). 사진은 서버를 거치지 않고 서버에 남기지 않는다.
// /photo/search?source=google&query&lat&lng · source=mapillary&lat&lng · source=tour&query&lat&lng · source=unsplash|pexels&query
const PHOTO_SOURCES = ["google", "mapillary", "tour", "unsplash", "pexels"];
const httpsLink = (v) => typeof v === "string" && v.startsWith("https://") && v.length <= 900;
export async function photoSearch(request, env, fetcher = fetch) {
  if (request.method !== "GET") return json({ error: "method_not_allowed" }, 405);
  const incoming = new URL(request.url).searchParams;
  const source = incoming.get("source") ?? "", query = (incoming.get("query") ?? "").trim();
  const lat = Number(incoming.get("lat") ?? NaN), lng = Number(incoming.get("lng") ?? NaN);
  const located = Math.abs(lat) <= 90 && Math.abs(lng) <= 180;
  if (!PHOTO_SOURCES.includes(source) || query.length > 100) return json({ error: "bad_query" }, 400);
  if (source === "google") return googlePhoto(env, fetcher, query, located ? { lat, lng } : null);
  let target, headers = {}, read;
  if (source === "mapillary") {
    if (!env.MAPILLARY_TOKEN) return json({ error: "unavailable" }, 503);
    if (!located) return json({ error: "bad_query" }, 400);
    // 좌표 둘레 약 60m 상자 안의 거리 사진.
    const d = 0.0006;
    target = new URL("https://graph.mapillary.com/images");
    target.searchParams.set("fields", "id,thumb_1024_url,creator");
    target.searchParams.set("bbox", [lng - d, lat - d, lng + d, lat + d].map((v) => v.toFixed(6)).join(","));
    target.searchParams.set("limit", "5");
    headers = { authorization: `OAuth ${env.MAPILLARY_TOKEN}` };
    read = (body) => (Array.isArray(body?.data) ? body.data : []).map((item) => ({
      image: item?.thumb_1024_url, site: "Mapillary" + (typeof item?.creator?.username === "string" ? " · " + item.creator.username.slice(0, 40) : ""),
      ...(typeof item?.id === "string" ? { page: "https://www.mapillary.com/app/?pKey=" + encodeURIComponent(item.id) } : {}),
    }));
  } else if (source === "tour") {
    const key = env.TOUR_API_KEY ?? env.TAGO_SERVICE_KEY;
    if (!key) return json({ error: "unavailable" }, 503);
    if (!query) return json({ error: "bad_query" }, 400);
    target = new URL("https://apis.data.go.kr/B551011/KorService2/searchKeyword2");
    for (const [name, value] of [["serviceKey", key], ["MobileOS", "IOS"], ["MobileApp", "BOKKIPlan"], ["_type", "json"], ["numOfRows", "5"], ["pageNo", "1"], ["keyword", query]]) target.searchParams.set(name, value);
    read = (body) => {
      const items = body?.response?.body?.items?.item;
      return (Array.isArray(items) ? items : []).filter((item) => {
        // 이름이 같은 먼 곳을 피하려고 좌표가 있으면 약 3km 안만 쓴다.
        const x = Number(item?.mapx), y = Number(item?.mapy);
        return !located || !(Math.abs(x) <= 180) || (Math.abs(y - lat) <= 0.03 && Math.abs(x - lng) <= 0.04);
      }).map((item) => ({ image: typeof item?.firstimage === "string" ? item.firstimage.replace(/^http:/, "https:") : undefined, site: "한국관광공사" }));
    };
  } else if (source === "unsplash") {
    if (!env.UNSPLASH_ACCESS_KEY) return json({ error: "unavailable" }, 503);
    if (!query) return json({ error: "bad_query" }, 400);
    target = new URL("https://api.unsplash.com/search/photos");
    target.searchParams.set("query", query);
    target.searchParams.set("per_page", "3");
    target.searchParams.set("orientation", "landscape");
    headers = { authorization: `Client-ID ${env.UNSPLASH_ACCESS_KEY}`, "accept-version": "v1" };
    read = (body) => (Array.isArray(body?.results) ? body.results : []).map((item) => ({
      image: item?.urls?.small, site: (typeof item?.user?.name === "string" ? item.user.name.slice(0, 40) + " · " : "") + "Unsplash", page: item?.links?.html,
    }));
  } else {
    if (!env.PEXELS_API_KEY) return json({ error: "unavailable" }, 503);
    if (!query) return json({ error: "bad_query" }, 400);
    target = new URL("https://api.pexels.com/v1/search");
    target.searchParams.set("query", query);
    target.searchParams.set("per_page", "3");
    target.searchParams.set("orientation", "landscape");
    headers = { authorization: env.PEXELS_API_KEY };
    read = (body) => (Array.isArray(body?.photos) ? body.photos : []).map((item) => ({
      image: item?.src?.medium, site: (typeof item?.photographer === "string" ? item.photographer.slice(0, 40) + " · " : "") + "Pexels", page: item?.url,
    }));
  }
  let upstream;
  try { upstream = await fetcher(target, { headers }); } catch { return json({ error: "upstream_failed" }, 502); }
  if (!upstream.ok) return json({ error: "upstream", status: upstream.status }, 502);
  let body;
  try { body = await upstream.json(); } catch { return json({ error: "upstream" }, 502); }
  const documents = read(body).filter((d) => httpsLink(d.image)).slice(0, 3).map((d) => ({ image: d.image, site: d.site, ...(httpsLink(d.page) ? { page: d.page } : {}) }));
  return json({ documents }, 200);
}

// 구글 Places(New) 공식 API(GPH1114A11, 대표가 콘솔에서 하루 30건 상한을 걸어 둠). 이름(+좌표 둘레 2km)으로 장소 하나를 찾고
// 그 첫 사진의 주소를 받는다: 장소 하나에 호출 두 번(SearchText, GetPhotoMedia). 상한을 넘으면 구글이 거절하고 앱은 다음 출처로 넘어간다.
async function googlePhoto(env, fetcher, query, spot) {
  const key = env.GOOGLE_PLACES_KEY;
  if (!key) return json({ error: "unavailable" }, 503);
  if (!query) return json({ error: "bad_query" }, 400);
  let search;
  try {
    search = await fetcher("https://places.googleapis.com/v1/places:searchText", {
      method: "POST",
      headers: { "content-type": "application/json", "x-goog-api-key": key, "x-goog-fieldmask": "places.photos" },
      body: JSON.stringify({
        textQuery: query, pageSize: 1,
        ...(spot ? { locationBias: { circle: { center: { latitude: spot.lat, longitude: spot.lng }, radius: 2000 } } } : {}),
      }),
    });
  } catch { return json({ error: "upstream_failed" }, 502); }
  if (!search.ok) return json({ error: "upstream", status: search.status }, 502);
  let found;
  try { found = await search.json(); } catch { return json({ error: "upstream" }, 502); }
  const photo = found?.places?.[0]?.photos?.[0];
  if (typeof photo?.name !== "string" || !/^places\/[\w-]+\/photos\/[\w-]+$/.test(photo.name)) return json({ documents: [] }, 200);
  let media;
  try { media = await fetcher(`https://places.googleapis.com/v1/${photo.name}/media?maxWidthPx=640&skipHttpRedirect=true`, { headers: { "x-goog-api-key": key } }); } catch { return json({ error: "upstream_failed" }, 502); }
  if (!media.ok) return json({ error: "upstream", status: media.status }, 502);
  let picture;
  try { picture = await media.json(); } catch { return json({ error: "upstream" }, 502); }
  if (!httpsLink(picture?.photoUri)) return json({ documents: [] }, 200);
  const author = photo.authorAttributions?.[0]?.displayName;
  return json({ documents: [{ image: picture.photoUri, site: (typeof author === "string" && author.trim() ? author.trim().slice(0, 40) + " · " : "") + "Google" }] }, 200);
}

async function chargeSearchIP(ctx, request) {
  const state = await ipState(ctx.env, request);
  const result = await state.call("countDaily", { name: "kakao", limit: LIMITS.kakaoPerIpDay, now: ctx.now, expire: true });
  if (result.ok) ctx.chargedSearchIP = state;
  else ctx.searchIPDenied = true;
  return result;
}

async function photoRoute(request, ctx) {
  if (request.method === "GET") {
    const perIp = await chargeSearchIP(ctx, request);
    if (!perIp.ok) return tooMany("kakao_daily_limit", perIp.retryAfter);
  }
  // API1124A01: 구글 Places·TourAPI는 상류를 부를 때마다 서버 전체 하루 수를 센다(다른 출처는 세지 않는다).
  const meter = meteredFetch(ctx);
  return meteredResponse(meter, await photoSearch(request, ctx.env, meter.fetch));
}

// 버스 노선 중계(BRT1113A01, 대표 지시 「버스노선 api 추가하자」). 국토교통부 TAGO(공공데이터포털) 버스정류소 정보.
// 키는 Worker 비밀값 TAGO_SERVICE_KEY(공공데이터포털 「일반 인증키 Decoding」 값)이고 앱에 넣지 않는다. 카카오와 같은 검색 한도를 쓴다.
// /tago/stops?lat&lng: 좌표 근처 정류소(도시 코드·정류소 ID·이름·좌표). /tago/routes?cityCode&nodeId: 그 정류소를 지나는 노선(번호·종류).
const TAGO_BASE = "https://apis.data.go.kr/1613000/BusSttnInfoInqireService/";
const CITY_CODE = /^\d{1,6}$/;
const NODE_ID = /^[A-Z]{3}\d{1,12}$/;

// 정류장 조회 좌표(대표 결정 2026-11-17, REV1117A03)는 저장·기록하지 않는다. 주소가 요청 로그에 남지 않게 POST 본문으로도 받고
// (예전 앱의 GET 쿼리도 받는다), 상류 실패·예외 원문은 좌표·서버 키가 섞일 수 있어 돌려주거나 던지지 않는다.
const STOP_PATHS = new Set(["/tago/stops", "/seoul/stops"]);

async function stopPoint(request, incoming) {
  let lat = incoming.get("lat"), lng = incoming.get("lng");
  if (request.method === "POST") {
    const body = await readBody(request);
    if (body.error) return { error: body.error };
    ({ lat, lng } = body.value ?? {});
  }
  lat = Number(lat ?? NaN); lng = Number(lng ?? NaN);
  if (!(Math.abs(lat) <= 90) || !(Math.abs(lng) <= 180)) return { error: json({ error: "bad_query" }, 400) };
  return { lat, lng };
}

async function relayBus(target, fetcher) {
  let upstream;
  try { upstream = await fetcher(target); } catch { return json({ error: "upstream_failed" }, 502); }
  if (!upstream.ok) return json({ error: "upstream_failed" }, 502);
  return new Response(await upstream.text(), {
    status: upstream.status,
    headers: { "content-type": "application/json; charset=utf-8", "cache-control": "no-store" },
  });
}

const busMethodAllowed = (request, url) => request.method === "GET" || (request.method === "POST" && STOP_PATHS.has(url.pathname));

export async function tagoProxy(request, env, fetcher = fetch) {
  const url = new URL(request.url), incoming = url.searchParams;
  if (!busMethodAllowed(request, url)) return json({ error: "method_not_allowed" }, 405);
  if (!env.TAGO_SERVICE_KEY) return json({ error: "unavailable" }, 503);
  let target;
  if (url.pathname === "/tago/stops") {
    const point = await stopPoint(request, incoming);
    if (point.error) return point.error;
    const { lat, lng } = point;
    target = new URL(TAGO_BASE + "getCrdntPrxmtSttnList");
    target.searchParams.set("gpsLati", String(lat));
    target.searchParams.set("gpsLong", String(lng));
    target.searchParams.set("numOfRows", "10");
  } else {
    const cityCode = incoming.get("cityCode") ?? "", nodeId = incoming.get("nodeId") ?? "";
    if (!CITY_CODE.test(cityCode) || !NODE_ID.test(nodeId)) return json({ error: "bad_query" }, 400);
    target = new URL(TAGO_BASE + "getSttnThrghRouteList");
    target.searchParams.set("cityCode", cityCode);
    target.searchParams.set("nodeid", nodeId);
    target.searchParams.set("numOfRows", "100");
  }
  target.searchParams.set("pageNo", "1");
  target.searchParams.set("_type", "json");
  target.searchParams.set("serviceKey", env.TAGO_SERVICE_KEY);
  return relayBus(target, fetcher);
}

// 서울 시내버스(BRT1113B01): TAGO에서 빠지는 서울은 서울특별시_정류소정보조회로 찾는다. 공공데이터포털 공통 키라 같은 비밀값을 쓴다.
// /seoul/stops?lat&lng: 좌표 근처 정류소(getStationByPos, 반경 100m). /seoul/routes?arsId: 정류소별 경유노선(getRouteByStation).
// SEC1124A01: https로 바꾸지 않는다. ws.bus.go.kr는 443을 열지 않아(2026-11-24 확인: https는 연결 시간 초과, http는 응답) 바꾸면 서울 조회가 끊긴다.
// 그래서 이 구간(중계 서버 → 서울시)은 serviceKey가 주소에 든 평문이다. 앱은 TAGO(https)를 먼저 쓰고 서울은 남은 경우에만 부른다(AGENTS.md 4절 좌표 예외 3).
// 상류가 https를 열면 이 줄만 바꾸고 test/sec1124.test.mjs의 http 확인을 고친다.
const SEOUL_BASE = "http://ws.bus.go.kr/api/rest/stationinfo/";
const ARS_ID = /^\d{5}$/;

export async function seoulBusProxy(request, env, fetcher = fetch) {
  const url = new URL(request.url), incoming = url.searchParams;
  if (!busMethodAllowed(request, url)) return json({ error: "method_not_allowed" }, 405);
  if (!env.TAGO_SERVICE_KEY) return json({ error: "unavailable" }, 503);
  let target;
  if (url.pathname === "/seoul/stops") {
    const point = await stopPoint(request, incoming);
    if (point.error) return point.error;
    const { lat, lng } = point;
    target = new URL(SEOUL_BASE + "getStationByPos");
    target.searchParams.set("tmX", String(lng));
    target.searchParams.set("tmY", String(lat));
    target.searchParams.set("radius", "100");
  } else {
    const arsId = incoming.get("arsId") ?? "";
    if (!ARS_ID.test(arsId)) return json({ error: "bad_query" }, 400);
    target = new URL(SEOUL_BASE + "getRouteByStation");
    target.searchParams.set("arsId", arsId);
  }
  target.searchParams.set("resultType", "json");
  target.searchParams.set("serviceKey", env.TAGO_SERVICE_KEY);
  return relayBus(target, fetcher);
}

async function tagoRoute(request, ctx) {
  if (busMethodAllowed(request, new URL(request.url)) && ctx.env.TAGO_SERVICE_KEY) {
    const perIp = await chargeSearchIP(ctx, request);
    if (!perIp.ok) return tooMany("kakao_daily_limit", perIp.retryAfter);
  }
  const meter = meteredFetch(ctx); // API1124A01: `global:tago`(한도 없으면 세기만)
  return meteredResponse(meter, await (new URL(request.url).pathname.startsWith("/seoul/")
    ? seoulBusProxy(request, ctx.env, meter.fetch)
    : tagoProxy(request, ctx.env, meter.fetch)));
}

// 고속도로 영업소·통행료(TGT1118A01). 버스 중계와 같은 검색 범위·하루 한도를 쓴다. 좌표는 받지 않는다.
async function expresswayRoute(request, ctx) {
  if (request.method === "GET" && ctx.env.EX_API_KEY) {
    const perIp = await chargeSearchIP(ctx, request);
    if (!perIp.ok) return tooMany("kakao_daily_limit", perIp.retryAfter);
  }
  const meter = meteredFetch(ctx); // API1124A01: `global:ex`(캐시가 맞으면 상류를 안 불러 세지 않는다). 좌표 보정의 카카오 호출은 `global:kakao`.
  return meteredResponse(meter, await (new URL(request.url).pathname === "/ex/units"
    ? exUnits(request, ctx.env, meter.fetch)
    : exFare(request, ctx.env, meter.fetch)));
}

// 기차·고속/시외버스 시각표(TRN1120A01 D-2·D-7). 항공과 같은 자리·같은 IP 한도이고, 상류 호출은 종류마다 서버 전체 하루 예산으로 센다.
async function ridesRoute(request, ctx) {
  if (request.method === "GET") {
    const perIp = await chargeSearchIP(ctx, request);
    if (!perIp.ok) return tooMany("kakao_daily_limit", perIp.retryAfter);
  }
  const isTrain = new URL(request.url).pathname.startsWith("/trains/");
  const name = isTrain ? "trains" : "buses";
  const limit = isTrain ? trainDailyBudget(ctx.env) : busDailyBudget(ctx.env);
  const charge = () => userState(ctx.env, `global:${name}`).call("countDaily", { name, limit, now: ctx.now });
  return isTrain ? trainsSchedule(request, ctx.env, ctx.env.FETCH, undefined, charge) : busesSchedule(request, ctx.env, ctx.env.FETCH, undefined, charge);
}

// 국내 공항 무료 항공편 조회(FLT1119A01). 공공데이터 하루 호출 한도(개발계정 500회) 안에 머물도록, 상류를 부를 때마다
// 서버 전체 하루 예산(`FLIGHT_DAILY_CALLS`, 기본 400)을 센다. 캐시가 맞으면 세지 않는다. 사용자 값은 받지 않는다.
async function flightsRoute(request, ctx) {
  if (request.method === "GET") {
    const perIp = await chargeSearchIP(ctx, request);
    if (!perIp.ok) return tooMany("kakao_daily_limit", perIp.retryAfter);
  }
  const charge = () => userState(ctx.env, "global:flights").call("countDaily", { name: "flights", limit: dailyBudget(ctx.env), now: ctx.now });
  return new URL(request.url).pathname === "/flights/status"
    ? flightsStatus(request, ctx.env, ctx.env.FETCH, undefined, charge)
    : flightsSchedule(request, ctx.env, ctx.env.FETCH, undefined, charge);
}

// 경로마다 메서드별로 필요한 범위(AIR1110A02). master > write > read. search는 카카오 중계만.
// read: AI가 읽기만. write: 읽기 + 계획·명령 보내기. 앱 전용(올리기·지우기·큐 가져오기·키·PIN·연결 코드)은 master만.
// 본문이 있는 쓰기는 IP마다 POST_LIMIT을 더 받는다(withBody). legacy: 이 요청 전에 마칠 예전 자료 옮기기.
const withBody = (op) => async (request, ctx) => {
  if (!(await writeAllowed(request, ctx.env))) return tooMany();
  const body = await readBody(request);
  return body.error ?? op(ctx, body.value);
};
// SEC1124A01: 본문이 없거나 스스로 본문을 읽는 POST도 같은 IP당 POST_LIMIT을 받는다(/tasks/claim·/setup·/session/end·표본 올리기).
// /pin·/oauth/code·/keys·/pin/reset은 함수 안에서 이미 센다.
const postLimited = (op) => async (request, ctx) => ((await writeAllowed(request, ctx.env)) ? op(request, ctx) : tooMany());
const query = (request, name) => new URL(request.url).searchParams.get(name);
// QTA1124A01 18-6: 서버 의미 검색 라우트는 Pro·베타(hasProAccess)만. 본문을 읽기 전에 막는다.
const proSearch = (op) => async (request, ctx) => (await aiCore.serverSearchDenied(ctx)) ?? op(request, ctx);

// 검색 키는 누구나 등록할 수 있으므로 IP마다 하루 수도 센다(finding 4).
async function kakaoRoute(request, ctx) {
  const path = new URL(request.url).pathname;
  // 길찾기(KDR1118A01)는 좌표를 본문으로 받으려고 POST다. 하루 한도는 같은 칸을 센다.
  const counted = request.method === "GET" || (request.method === "POST" && path === "/kakao/directions");
  if (counted && ctx.env.KAKAO_REST_API_KEY) {
    const perIp = await chargeSearchIP(ctx, request);
    if (!perIp.ok) return tooMany("kakao_daily_limit", perIp.retryAfter);
  }
  // API1124A01: IP·키 한도 옆에, 상류를 실제로 부를 때 서버 전체 하루 수(`global:kakao`)도 센다.
  const meter = meteredFetch(ctx); // env.FETCH: 시험용 바꿔치기
  if (path === "/kakao/directions") return meteredResponse(meter, await kakaoDirections(request, ctx.env, meter.fetch));
  if (path === "/kakao/image") return meteredResponse(meter, await kakaoImage(request, ctx.env, meter.fetch));
  return meteredResponse(meter, await kakaoKeyword(request, ctx.env, meter.fetch, path === "/kakao/category"));
}

const ROUTES = {
  // CLS1119A01: 오분류 교정 표본. 앱이 사용자가 「보내기」를 눌렀을 때만 올린다.
  // MER1121A01: 아이콘을 정하지 못한 가맹점 이름 모으기(앱 동의 뒤에만). 운영자 읽기는 `/merchants/admin`.
  "/merchants/unknown": {
    POST: ["master", postLimited((request, ctx) => merchants.upload(request, ctx))],
    DELETE: ["master", (request, ctx) => merchants.erase(ctx)],
  },
  "/classifier-samples": {
    POST: ["master", postLimited((request, ctx) => classifier.upload(request, ctx))],
    DELETE: ["master", (request, ctx) => classifier.erase(ctx)],
  },
  // ASR1124A01: 앱의 「모든 데이터 삭제」. 이 주인 키로 쌓인 서버 자료를 한 번에 지운다(account.js). "keys": 예전 키 목록을 먼저 옮겨 함께 폐기한다.
  "/account/data": {
    DELETE: ["master", (request, ctx) => eraseAccountData(ctx), "keys"],
  },
  // RTA1120A02: 앱 전면 실시간 반영 소켓(주인 키만).
  "/invites": { POST: ["master", postLimited(createInvite)] },
  "/actions": { GET: ["read", (_, ctx) => json({ scope: ctx.auth.scope, keyId: ctx.auth.keyId, actions: actionList() }, 200)] },
  "/events": { GET: ["read", (request, ctx) => changes(ctx, Object.fromEntries(new URL(request.url).searchParams), request.headers.get("if-none-match") ?? "")] },
  "/rt/ws": { GET: ["master", (request, ctx) => realtimeRoute(request, ctx)] },
  "/plan": {
    GET: ["read", (request, ctx) => store.readPlan(ctx)],
    POST: ["write", withBody(store.savePlan)],
    DELETE: ["master", (request, ctx) => store.deletePlan(ctx)],
  },
  "/activity": {
    GET: ["read", (request, ctx) => store.readActivity(ctx, query(request, "date"))],
    POST: ["master", withBody(store.saveActivity)],
    DELETE: ["master", (request, ctx) => store.deleteActivity(ctx)],
  },
  "/activity/search": { POST: ["read", withBody(store.searchRecords)] },
  "/activity/summary": {
    GET: ["read", (request, ctx) => store.readSummary(ctx, query(request, "range"), query(request, "end"))],
  },
  "/command": {
    POST: ["write", withBody((ctx, value) => store.queueCommand(ctx, value, "rest"))],
    GET: ["master", (request, ctx) => store.readCommands(ctx)],
    DELETE: ["master", (request, ctx) => store.deleteCommands(ctx, query(request, "ids"))],
  },
  "/session/end": {
    POST: ["read", postLimited((request, ctx) => store.endConversation(ctx))],
  },
  "/polish": {
    GET: ["read", (request, ctx) => store.readPolish(ctx)],
    POST: ["master", withBody(store.savePolish)],
    DELETE: ["master", (request, ctx) => store.deletePolish(ctx)],
  },
  // ASK1112A01: AI가 물은 질문과 사용자의 답. 앱이 올리고 AI가 읽는다.
  "/answers": {
    GET: ["read", (request, ctx) => store.readAnswers(ctx)],
    POST: ["master", withBody(store.saveAnswers)],
    DELETE: ["master", (request, ctx) => store.deleteAnswers(ctx)],
  },
  // ACX1112A01: 앱 상태(설정·가계부·확인 필요·받은 문자·규칙). 앱이 올리고 AI가 읽는다.
  "/app": {
    GET: ["read", (request, ctx) => store.readAppState(ctx)],
    POST: ["master", withBody(store.saveAppState)],
    DELETE: ["master", (request, ctx) => store.deleteAppState(ctx)],
  },
  // TAR1215A02: 맞춤 GPT용 OpenAPI 여행 읽기 경로(좌표 없음).
  "/trips": {
    GET: ["read", (request, ctx) => store.readTrips(ctx)],
  },
  "/trips/detail": {
    GET: ["read", (request, ctx) => {
      const id = query(request, "tripId");
      return id ? store.readTrip(ctx, id) : json({ error: "trip_id_required" }, 400);
    }],
  },
  "/trips/compare": {
    GET: ["read", (request, ctx) => {
      const id = query(request, "tripId");
      return id ? store.readTripCompare(ctx, id, query(request, "date")) : json({ error: "trip_id_required" }, 400);
    }],
  },
  "/tasks": {
    GET: ["read", (request, ctx) => store.readTasks(ctx, request)],
    POST: ["master", withBody(store.saveTasks)],
    DELETE: ["master", (request, ctx) => store.deleteFinishedTasks(ctx, query(request, "all") === "1")],
  },
  // 규칙 저장소(AIX1114A01 P3). AI는 읽고 더하고 자기 것을 지운다. 사용자가 고친 것은 앱이 주인 키로 올린다.
  "/rules": {
    GET: ["read", (request, ctx) => rules.readRules(ctx, query(request, "since"))],
    POST: ["write", withBody(rules.putRules)],
    DELETE: ["write", (request, ctx) => rules.deleteRules(ctx, query(request, "ids"))],
  },
  "/rules/ops": {
    POST: ["master", withBody(rules.applyRuleOps)],
  },
  "/rules/ack": {
    POST: ["master", withBody(rules.ackRules)],
  },
  // 공통 규칙(SRL1116A01). 받기는 등록한 앱이면 누구나(AI 연결이 없어도), 후보 올리기는 동의한 사용자의 앱만.
  "/shared/rules": {
    GET: ["search", (request, ctx) => shared.readShared(ctx, query(request, "since"))],
  },
  "/shared/candidates": {
    POST: ["master", withBody(shared.submitCandidates)],
  },
  // 앱에서 학습 동의를 거두면 이미 올라온 일의 학습 표시를 지운다(REV1126A02). 앱(주인 키)만.
  "/tasks/learning-off": {
    POST: ["master", postLimited((request, ctx) => store.forgetTaskLearning(ctx))],
  },
  // 맡기·끝내기는 쓰기 연결만(AIP1114A05). 읽기 연결은 `GET /tasks`로 보기만 한다.
  "/tasks/claim": {
    POST: ["write", postLimited((request, ctx) => store.claimTasks(ctx))],
  },
  "/tasks/result": {
    POST: ["write", withBody(store.finishTask)],
  },
  // 푸시 기기 토큰(PSH1114A06). 앱만 올리고 지운다.
  "/push/token": {
    POST: ["master", withBody(apns.saveToken)],
    DELETE: ["master", (request, ctx) => apns.deleteToken(ctx)],
  },
  // BYO1224A01: 기기 깨우기 SQLite 조회 요청·결과(앱 주인 키 전용).
  "/device-queries": {
    GET: ["master", (request, ctx) => readPendingDeviceQueries(ctx)],
    DELETE: ["master", (request, ctx) => deleteDeviceQueries(ctx)],
  },
  "/device-queries/result": {
    POST: ["master", withBody(saveDeviceQueryResult)],
  },
  // AIG1122A01 Step 1: 복희 AI 쿼터·에이전트(설계서 3·10절). 앱(주인 키)만.
  "/ai/quota": {
    GET: ["master", (request, ctx) => aiCore.quotaRoute(request, ctx)],
  },
  // AIG1122A01 Step 2: 서버 AI 단일 관문. 위치는 장소 이름만(대표 결정 2026-11-22).
  "/ai/command": {
    POST: ["master", withBody(commandRoute)],
  },
  // Step 5: 오답 노트(학습 동의한 앱만)와 승인된 가맹점 규칙(앱 1단 사전).
  // AIG1126A01: 외부 AI가 기다림 안에 맡지 않은 일을 내장 AI가 맡는다(서버 AI 동의한 Pro만, 앱이 켜질 때 부른다).
  "/ai/tasks/fallback": {
    POST: ["master", withBody(fallbackRoute)],
  },
  "/ai/feedback": {
    POST: ["master", withBody(feedbackRoute)],
  },
  "/ai/rules": {
    GET: ["search", (request, ctx) => publicRules(ctx.env)],
  },
  // PRO1123A01: Pro 원타임 구매 확인(StoreKit 2 서명 거래, 서버가 Apple 사슬을 직접 검증).
  "/ai/plan/app-store": {
    POST: ["master", async (request, ctx) => ((await writeAllowed(request, ctx.env)) ? aiCore.appStorePlanRoute(request, ctx) : tooMany())],
  },
  "/ai/agents": {
    GET: ["master", (request, ctx) => aiCore.agentsRoute(request, ctx)],
    POST: ["master", async (request, ctx) => ((await writeAllowed(request, ctx.env)) ? aiCore.agentsRoute(request, ctx) : tooMany())],
    DELETE: ["master", (request, ctx) => aiCore.agentsRoute(request, ctx)],
  },
  "/command/result": {
    POST: ["master", withBody(store.saveResults)],
    GET: ["read", (request, ctx) => store.readResults(ctx)],
  },
  "/keys": {
    POST: ["master", keysRoute, "keys"],
    GET: ["master", keysRoute, "keys"],
    DELETE: ["master", keysRoute, "keys"],
  },
  "/pin": {
    POST: ["master", pinRoute],
    GET: ["master", pinRoute],
  },
  "/setup": {
    POST: ["master", postLimited(createSetup)],
  },
  "/pin/reset": {
    POST: ["master", pinResetRoute],
  },
  "/oauth/code": {
    POST: ["master", createConnectCode],
  },
  "/mcp": {
    POST: ["read", mcpRoute], // 도구마다 범위를 다시 본다.
  },
  "/kakao/keyword": {
    GET: ["search", kakaoRoute],
  },
  "/kakao/category": {
    GET: ["search", kakaoRoute],
  },
  "/kakao/directions": {
    POST: ["search", kakaoRoute],
  },
  "/kakao/image": {
    GET: ["search", kakaoRoute],
  },
  "/photo/search": {
    GET: ["search", photoRoute],
  },
  "/tago/stops": {
    GET: ["search", tagoRoute],
    POST: ["search", tagoRoute],
  },
  "/tago/routes": {
    GET: ["search", tagoRoute],
  },
  "/seoul/stops": {
    GET: ["search", tagoRoute],
    POST: ["search", tagoRoute],
  },
  "/seoul/routes": {
    GET: ["search", tagoRoute],
  },
  "/ex/units": {
    GET: ["search", expresswayRoute],
  },
  "/ex/fare": {
    GET: ["search", expresswayRoute],
  },
  "/flights/schedule": {
    GET: ["search", flightsRoute],
  },
  "/trains/schedule": {
    GET: ["search", ridesRoute],
  },
  "/buses/schedule": {
    GET: ["search", ridesRoute],
  },
  "/flights/status": {
    GET: ["search", flightsRoute],
  },
  // SRCH1121A01: 도시 팩 검색(Algolia). 앱은 검색 키로 Secured Key만 받는다.
  "/search/packs/key": {
    GET: ["search", (request, ctx) => algolia.keyRoute(request, ctx.env, ctx.now, () => userState(ctx.env, "global:algolia-key").call("countDaily", { name: "algolia-key", limit: algolia.keyDailyBudget(ctx.env), now: ctx.now }))],
  },
  // ALG1124A01: 공용 검색 프록시. 서버가 검색 키로 대신 찾고, 상류를 부르기 전에 서버 전체 하루 검색 수를 센다.
  "/search/public": {
    GET: ["search", (request, ctx) => algolia.publicSearchRoute(request, ctx.env, ctx.env.FETCH ?? fetch, () => userState(ctx.env, "global:algolia-search").call("countDaily", { name: "algolia-search", limit: algolia.searchDailyBudget(ctx.env), now: ctx.now }))],
  },
  // 색인·설정은 운영자 토큰 길(`/search/admin/*`)만 한다. 설치 키는 누구나 만들 수 있어 서버의 쓰기 키를 쓰게 두지 않는다(SEC1124A01).
  // VYG1124A01: 의미 검색(Voyage AI 임베딩·리랭크). `/ai/*`처럼 주인 키만. 글·벡터는 서버에 남기지 않는다.
  "/search/embed": {
    POST: ["master", withBody(embedRoute)],
  },
  "/search/rerank": {
    POST: ["master", withBody(rerankRoute)],
  },
  // QTA1124A01 18절: 서버 의미 검색 저장(Atlas M0, 어댑터 search-store.js). 유료·베타만, 무료는 403 pro_required. 끄기 = DELETE(그 소유자 문서 전부).
  "/search/catalog": { POST: ["master", proSearch(withBody(catalogRoute))] },
  "/search/batch": { POST: ["master", proSearch(withBody((ctx, body) => batchRoute(ctx, body, embedRoute)))] },
  // 플랜 만료 뒤에도 소유자가 색인을 지울 수 있어야 한다.
  "/search/erase": { DELETE: ["master", (request, ctx) => deleteIndexRoute(ctx)] },
  "/search/index": {
    POST: ["master", proSearch(withBody(indexRoute))],
    DELETE: ["master", proSearch((request, ctx) => deleteIndexRoute(ctx))],
  },
  "/search/query": {
    POST: ["master", proSearch(withBody(queryRoute))],
  },
  // API1124A01: 기기에서만 일어나는 API 사용 수(Algolia 검색·구글 지도 로드)를 숫자만 하루치로 보고한다.
  "/usage/report": {
    POST: ["master", withBody(reportRoute)],
  },
  // AI1121A01: 앱 안 AI 대화(Bedrock). 주인 키만, 답과 확인할 명령 후보를 돌려주고 큐에는 넣지 않는다.
  "/ai/converse": {
    POST: ["master", withBody(converseRoute)],
  },
  "/fx": {
    GET: ["search", fxRoute],
  },
  // 여행 공유(TSH1114A26): 방 만들기만 앱 등록 키로. 방 안의 요청은 방의 참여 토큰으로 `share.roomRoute`가 받는다.
  "/share/rooms": {
    POST: ["master", withBody(share.createRoom)],
  },
};

// 인증 없이 받는 경로. OAuth 메타데이터·등록·토큰은 브라우저 클라이언트도 부를 수 있게 CORS를 연다.
const PUBLIC = {
  "/openapi.json": (request, env, url) => json(openapi(url.origin), 200),
  "/.well-known/oauth-protected-resource": (request, env, url) => json(protectedResource(url.origin), 200),
  "/.well-known/oauth-protected-resource/mcp": (request, env, url) => json(protectedResource(url.origin), 200),
  "/.well-known/oauth-authorization-server": (request, env, url) => json(authorizationServer(url.origin), 200),
};
const CORS = { "access-control-allow-origin": "*", "access-control-allow-headers": "authorization, content-type, mcp-protocol-version", "access-control-allow-methods": "GET, POST, OPTIONS" };
const CORS_PATHS = new Set([...Object.keys(PUBLIC), "/oauth/register", "/oauth/token", "/mcp"]);

const miniMethods = new Map([["/mini/session", "POST"], ["/plan", "GET"], ["/ai/command", "POST"]]);
function miniCors(request, path, env) {
  const origin = request.headers.get("origin");
  const miniOrigins = (env.TOSS_MINI_ORIGINS ?? "").split(",").map(value => value.trim()).filter(value => value.startsWith("https://"));
  const method = miniMethods.get(path);
  if (!method || !miniOrigins.includes(origin)) return null;
  const preflight = request.method === "OPTIONS";
  if ((preflight ? request.headers.get("access-control-request-method") : request.method) !== method) return null;
  return { "access-control-allow-origin": origin, "access-control-allow-headers": "authorization, content-type",
    "access-control-allow-methods": method };
}

function withCors(response, headers = CORS) {
  const out = new Response(response.body, response);
  for (const [name, value] of Object.entries(headers)) out.headers.set(name, value);
  return out;
}

// /mcp의 401은 보호 자원 메타데이터를 가리켜 OAuth를 시작하게 한다(RFC 9728). 토큰이 있었는데 틀렸을 때만 invalid_token.
const unauthorized = (url, error, hadToken) => json({ error }, 401, url.pathname === "/mcp"
  ? { "www-authenticate": `Bearer resource_metadata="${resourceMetadataUrl(url.origin)}"${hadToken && error !== "unregistered" ? ", error=\"invalid_token\"" : ""}` }
  : {});

// 예전 v2 감싼 기록으로 들어온 키는 DO가 목록에 넣도록(adopt) 잠근 정보를 같이 보낸다.
async function adoptInfo(auth) {
  if (!auth.legacyWrap) return undefined;
  const ring = keyring({ scope: auth.scope, dekBytes: auth.dekBytes });
  return { keyId: auth.keyId, info: await sealInfo(ring, auth.master, auth.hash, { scope: auth.scope, expiresAt: auth.expiresAt, source: "rest" }) };
}

// 앱이 보내는 `x-bokki-client: <기기 종류 식별자>;<빌드>;<공유 수준>[;debug][;locked]`(AIC1112A01·AIL1112A01). 모양이 다르면 버린다.
// locked: 사생활 잠금 중이라 앱이 하루 기록 올리기를 쉬고 있다.
const CLIENT_FLAGS = ["debug", "locked"];
export function clientInfo(header) {
  const [device, appBuild, shareLevel, ...flags] = (header ?? "").split(";");
  if (!/^[A-Za-z][A-Za-z0-9,]{0,23}$/.test(device) || !/^\d{1,8}$/.test(appBuild ?? "") || !["off", "summary", "visits"].includes(shareLevel)
    || flags.some((flag) => !CLIENT_FLAGS.includes(flag)) || new Set(flags).size !== flags.length) return undefined;
  return { device, appBuild, shareLevel, ...(flags.includes("debug") ? { debugBuild: true } : {}), ...(flags.includes("locked") ? { uploadsPaused: "privacyLock" } : {}) };
}

async function authorized(request, env, url, route, exec, pathKey = null) {
  const now = env.NOW?.() ?? Date.now(); // 시험에서 시계를 바꿀 수 있게 한다.
  let token = pathKey ?? bearer(request);
  let mini = false;
  if (!token && !pathKey && url.pathname !== "/mini/session" && miniMethods.get(url.pathname) === request.method) {
    token = await miniSessionOwner(request, env, now);
    mini = !!token;
  }
  const auth = token ? await resolveKey(env.PLANS, token, now) : null;
  if (!auth) return unauthorized(url, "unauthorized", !!request.headers.get("authorization") || !!pathKey);
  if (mini) auth.source = "mini";
  // 주소에 넣는 키는 AI 연결 키만 된다. 주 키(앱·검색)는 주소에 두지 않는다(CLD1110A01).
  if (pathKey && auth.kind !== "key") return json({ error: "forbidden" }, 403);
  const entry = route[request.method];
  if (!entry) return json({ error: "method_not_allowed" }, 405);
  const [need, run, part] = entry;
  const state = userState(env, auth.master);
  const search = url.pathname.startsWith("/kakao/") || url.pathname.startsWith("/tago/") || url.pathname.startsWith("/seoul/") || url.pathname.startsWith("/ex/") || url.pathname.startsWith("/flights/") || url.pathname.startsWith("/trains/") || url.pathname.startsWith("/buses/") || url.pathname.startsWith("/search/");
  const admission = await state.call("admit", {
    now, registration: auth.kind === "master", entry: auth.entry, adopt: await adoptInfo(auth), kakao: search,
    client: auth.kind === "master" ? clientInfo(request.headers.get("x-bokki-client")) : undefined,
  });
  if (!admission.ok) {
    if (admission.tomb) await buryLegacyWrap(env.PLANS, auth.hash);
    if (admission.retryAfter) return tooMany(admission.error, admission.retryAfter);
    return unauthorized(url, admission.error === "unregistered" ? "unregistered" : "unauthorized", true);
  }
  if (admission.purpose === "search") auth.scope = "search";
  if (!allows(auth.scope, need)) {
    if (search) await state.call("refundKakao", { now });
    return json({ error: "forbidden", scope: auth.scope }, 403);
  }
  const ring = keyring(auth);
  const ctx = { env, kv: env.PLANS, store: vault(env.PLANS, ring, now), state, auth, ring, master: auth.master, now, legacy: admission.legacy };
  // QTA1124A01 4-1: 외부 AI 연결(AI 연결 키·OAuth 토큰 — /mcp·/mcp/<연결 키>·REST 모두)은 Pro·베타만. 키 검증(401) 뒤, 도구·라우트 실행 앞.
  if (auth.kind !== "master") {
    const access = await aiCore.externalAiAccess(ctx);
    if (!access.ok) {
      if (search) await state.call("refundKakao", { now });
      return access.response();
    }
  }
  if (auth.legacyWrap) await resealLegacyWrap(ctx);
  if (part === "keys" && !ctx.legacy.keys) await importLegacyKeys(ctx);
  // 푸시처럼 응답 뒤에 해도 되는 일. 실행 문맥이 없으면(시험) 응답 전에 기다린다.
  const pending = [];
  ctx.defer = (work) => { if (exec?.waitUntil) exec.waitUntil(work); else pending.push(work); };
  const response = await run(request, ctx);
  // S11: 잘못된 입력 또는 설정 키 부재로 상류를 부르지 못한 검색은 검색 예산에서 돌려준다.
  if ([400, 413, 422, 503].includes(response.status)) {
    if (search) await state.call("refundKakao", { now });
    if (ctx.chargedSearchIP) await ctx.chargedSearchIP.call("refundDaily", { name: "kakao", now });
  } else if (search && ctx.searchIPDenied) {
    // IP 한도에서 막혔으면 키별 검색 몫은 소비하지 않는다.
    await state.call("refundKakao", { now });
  }
  if (auth.kind === "master" && response.ok && ["POST", "DELETE"].includes(request.method)) {
    const entity = { "/activity": "day", "/app": "app", "/tasks": "tasks", "/answers": "answers",
      "/command/result": "results", "/polish": "polish", "/plan": "plan", "/memo": "memo" }[url.pathname];
    if (entity) signalAgents(ctx, entity);
  }
  await Promise.all(pending);
  return response;
}

export async function handle(request, rawEnv, exec) {
  const env = withD1(rawEnv); // D1R1119A01: RELAY_DB가 있으면 env.PLANS는 D1 어댑터(옛 KV는 읽기 이관용)
  const url = new URL(request.url);
  const mini = miniCors(request, url.pathname, env);
  if (mini && request.method === "OPTIONS") {
    return new Response(null, { status: 204, headers: { ...mini, vary: "Origin, Access-Control-Request-Method" } });
  }
  const cors = CORS_PATHS.has(url.pathname);
  if (request.method === "OPTIONS" && cors) return new Response(null, { status: 204, headers: CORS });
  const response = await route(request, env, url, exec);
  if (miniMethods.has(url.pathname)) {
    const out = withCors(response, mini ?? {});
    out.headers.append("vary", "Origin");
    return out;
  }
  return cors ? withCors(response) : response;
}

// 운영자 토큰 길(CLASSIFIER_ADMIN_TOKEN, 공통 규칙은 SHARED_RULES_ADMIN_TOKEN). 토큰 비교(sameText)는 각 함수가 그대로 한다.
function adminHandler(path) {
  if (path.startsWith("/shared/admin/")) return (request, env, url, now) => shared.adminRoute(request, env, url, now);
  if (path === "/classifier-samples/admin") return (request, env, url) => classifier.adminRoute(request, env, url);
  if (path === "/merchants/admin") return (request, env, url) => merchants.adminRoute(request, env, url);
  if (path.startsWith("/ai/admin/")) return (request, env, url, now) => aiCore.adminRoute(request, env, url, now);
  if (path.startsWith("/search/admin/")) return (request, env, url) => algolia.adminRoute(request, env, url, env.FETCH ?? fetch);
  if (path === "/admin/api-usage") return (request, env, url, now) => adminUsageRoute(request, env, now);
  if (path === "/admin/credits-status" || path.startsWith("/admin/credits/")) return creditsRoute; // CRD1128A01 1-3
  return null;
}

// SEC1124A01: 운영자 토큰을 IP마다 15분 안에 5번 틀리면 15분 동안 429(admin_locked). 잠긴 동안은 토큰을 비교하지도 않는다.
// 실패는 그 IP의 `ip:` DO에 센다(새 비밀값·새 바인딩 없음). 맞는 토큰은 잠금 확인 한 번만 더한다.
// 서버에 토큰이 없거나 짧으면(각 함수가 503) 잠금을 보지 않는다 — 꺼진 길에는 DO를 부르지 않는다.
async function adminGuard(request, env, url, now, run) {
  const token = url.pathname.startsWith("/shared/admin/") ? env.SHARED_RULES_ADMIN_TOKEN : env.CLASSIFIER_ADMIN_TOKEN;
  if (typeof token !== "string" || token.length < 32) return run(request, env, url, now);
  const ip = await ipState(env, request);
  const lock = await ip.call("failCheck", { name: "admin", now });
  if (lock.locked) return tooMany("admin_locked", lock.retryAfter);
  const response = await run(request, env, url, now);
  if (response.status === 401) {
    const failed = await ip.call("failAdd", { name: "admin", limit: LIMITS.adminFailures, windowMs: LIMITS.adminWindowMs, lockMs: LIMITS.adminLockMs, now });
    if (failed.locked) return tooMany("admin_locked", failed.retryAfter);
  }
  return response;
}

const MCP_KEY_PATH = /^\/mcp\/([A-Za-z0-9_-]{43})$/;
const SETUP_PATH = /^\/s\/([A-Za-z0-9]{1,20})$/;

async function route(request, env, url, exec) {
  const now = env.NOW?.() ?? Date.now();
  const publicRoute = PUBLIC[url.pathname];
  if (publicRoute) return request.method === "GET" ? publicRoute(request, env, url) : json({ error: "method_not_allowed" }, 405);
  // R2PUB1119A01: 공용 공지·정적 데이터는 키·DO·속도 제한보다 앞에서 읽기 전용으로 답한다.
  const common = await publicAssets(request, env, exec);
  if (common) return common;
  if (!env.USER_STATE) return json({ error: "unavailable" }, 503);
  // 인증 전에 IP마다 요청 수를 제한한다(finding 3). 카카오는 자기 제한(KAKAO_LIMIT)을 쓴다(N2: 이것도 인증 전).
  if (await limited(url.pathname.startsWith("/kakao/") || url.pathname.startsWith("/tago/") || url.pathname.startsWith("/seoul/") || url.pathname.startsWith("/ex/") || url.pathname.startsWith("/flights/") || url.pathname.startsWith("/trains/") || url.pathname.startsWith("/buses/") || url.pathname.startsWith("/search/") ? env.KAKAO_LIMIT : env.REQUEST_LIMIT, request)) return tooMany();
  switch (url.pathname) {
    case "/mini/session": return miniSession(request, env, now);
    case "/register": return registerRoute(request, env, now);
    case "/oauth/register": return registerClient(request, env, now);
    case "/oauth/authorize": return authorizeRoute(request, env, now);
    case "/oauth/token": return tokenRoute(request, env, now);
    default: {
      // Claude 맞춤 커넥터 「로그인 없음」용: `/mcp/<연결 키>`(CLD1110A01). 모바일에서 주소 하나만 붙여 넣는다.
      const invite = /^\/invite\/([A-Za-z0-9_-]{43})$/.exec(url.pathname);
      if (invite) return exchange(request, env, now, invite[1]);
      const setup = SETUP_PATH.exec(url.pathname);
      if (setup) return request.method === "GET" ? readSetup(env, setup[1], now, request) : json({ error: "method_not_allowed" }, 405);
      const admin = adminHandler(url.pathname);
      if (admin) return adminGuard(request, env, url, now, admin);
      const room = share.ROOM_PATH.exec(url.pathname);
      if (room) return share.roomRoute(request, env, room, now);
      const keyed = MCP_KEY_PATH.exec(url.pathname);
      if (keyed) return authorized(request, env, url, ROUTES["/mcp"], exec, keyed[1]);
      const entry = ROUTES[url.pathname];
      return entry ? authorized(request, env, url, entry, exec) : json({ error: "not_found" }, 404);
    }
  }
}

export default {
  fetch(request, env, exec) {
    return handle(request, env, exec);
  },
  // CLN1124A01(17 18 * * *): D1 만료·보관 기간 정리. CRD1128A01 2-2(55 23 * * *): 서버 카운터 스냅샷·경고 기록.
  scheduled(controller, env, exec) {
    const now = env.NOW?.() ?? controller?.scheduledTime ?? Date.now();
    const run = controller?.cron === SNAPSHOT_CRON ? runCreditSnapshot(env, now) : runCleanup(env, now);
    exec?.waitUntil?.(run);
    return run;
  },
};
