// 도시 팩 검색 색인(SRCH1121A01, ARCH1120A01 10절 1순위). Algolia는 검색용 파생 색인일 뿐이고 정본은 R2 팩이다.
// - 쓰기 키(ALGOLIA_WRITE_KEY)는 Worker 비밀값에만 둔다. 앱에는 주지 않는다. 이 파일은 키 원문을 로그·오류·응답에 쓰지 않는다.
// - 앱에는 ALGOLIA_SEARCH_KEY(검색 전용 키)에서 만든 Secured API Key만 준다: `filters=city:… AND version:…`과 validUntil이 걸려 있다.
//   검색 키가 없으면 쓰기 키로 대신하지 않고 503을 준다.
// - 색인에는 팩 항목의 검색용 필드만 보낸다(address·phone·note·좌표 외 개인 값 없음). 사용자 현재 좌표는 받지도 보내지도 않는다(geo-search 금지).
import { counterDefault, counterLimit } from "./api-limits.js";
import { json } from "./http.js";
import { sameText } from "./crypto.js";

export const INDEX_NAME = "trip_packs_v1";
const BATCH_SIZE = 500;
const KEY_TTL_SECONDS = 3_600;
const MAX_KEY_TTL_SECONDS = 86_400;
export const DEFAULT_KEY_DAILY = counterDefault("algolia-key"); // 숫자는 한도 표(api-limits.js) 한 곳에만 적는다
const APP_ID = /^[A-Za-z0-9]{6,24}$/;
const CITY = /^[a-z0-9][a-z0-9-]{0,39}$/;
const MAX_ITEMS = 5_000;

export const keyDailyBudget = (env) => counterLimit(env, "algolia-key");

/** 앱 ID가 모양에 맞고 쓰기 키가 있어야 색인할 수 있다. */
export function writeConfig(env) {
  const appId = String(env.ALGOLIA_APP_ID ?? "").trim();
  const key = String(env.ALGOLIA_WRITE_KEY ?? "").trim();
  return APP_ID.test(appId) && key ? { appId, key } : null;
}

/** 앱에 내려줄 검색 전용 키(부모). */
export function searchConfig(env) {
  const appId = String(env.ALGOLIA_APP_ID ?? "").trim();
  const key = String(env.ALGOLIA_SEARCH_KEY ?? "").trim();
  return APP_ID.test(appId) && key ? { appId, key } : null;
}

export const validCity = (city) => typeof city === "string" && CITY.test(city);
export const validVersion = (version) => Number.isInteger(version) && version >= 1 && version <= 1_000_000;

const text = (value, max) => (typeof value === "string" && value.trim() ? value.trim().slice(0, max) : undefined);

/** 팩 항목 하나를 색인 레코드로. address·phone·note·checkedBy·sourceURL은 넣지 않는다. */
export function record(city, version, item) {
  if (!item || typeof item.id !== "string" || !item.id) return undefined;
  if (!Number.isFinite(item.lat) || !Number.isFinite(item.lng)) return undefined;
  const out = {
    objectID: `${city}:${version}:${item.id}`,
    city, version,
    name: text(item.name, 200) ?? "",
    nameKo: text(item.nameKo, 200) ?? "",
    category: text(item.category, 40) ?? "",
    area: text(item.area, 100) ?? "",
    tags: Array.isArray(item.tags) ? item.tags.filter((tag) => typeof tag === "string" && tag).slice(0, 12).map((tag) => tag.slice(0, 40)) : [],
    lat: item.lat, lng: item.lng,
    source: text(item.source, 40) ?? "",
    checkedAt: text(item.checkedAt, 10) ?? "",
  };
  for (const key of ["hours", "priceHint", "photo"]) {
    const value = text(item[key], key === "photo" ? 500 : 200);
    if (value) out[key] = value;
  }
  return out.name || out.nameKo ? out : undefined;
}

export function records(pack) {
  if (!pack || pack.format !== "bokki-trip-pack" || !validCity(pack.city) || !validVersion(pack.version) || !Array.isArray(pack.items)) return undefined;
  if (pack.items.length > MAX_ITEMS) return undefined;
  return pack.items.map((item) => record(pack.city, pack.version, item)).filter(Boolean);
}

/** 인덱스 설정: 다국어 동의어·오타 보정은 여기(서버)에만 둔다. 앱 코드에 사전을 박지 않는다. */
export const SETTINGS = {
  searchableAttributes: ["unordered(nameKo)", "unordered(name)", "tags", "area", "category"],
  attributesForFaceting: ["filterOnly(city)", "filterOnly(version)", "category", "tags"],
  attributesToRetrieve: ["objectID", "name", "nameKo", "category", "area", "tags", "hours", "priceHint", "lat", "lng", "source", "checkedAt", "photo", "city", "version"],
  // 첫 언어가 검색어 분절을 정한다. ko가 앞이면 「전망대」·「전망」이 색인 토큰과 어긋나 0건이었다(2026-11-23 실측). ja를 앞에 둔다.
  queryLanguages: ["ja", "ko", "en"],
  indexLanguages: ["ko", "ja", "en"],
  typoTolerance: true,
  ignorePlurals: true,
  removeStopWords: false,
  hitsPerPage: 20,
  paginationLimitedTo: 100,
};

export const SYNONYMS = [
  { objectID: "ramen", type: "synonym", synonyms: ["ラーメン", "라멘", "라면집", "ramen"] },
  { objectID: "sushi", type: "synonym", synonyms: ["寿司", "스시", "초밥", "sushi"] },
  { objectID: "udon", type: "synonym", synonyms: ["うどん", "우동", "udon"] },
  { objectID: "izakaya", type: "synonym", synonyms: ["居酒屋", "이자카야", "izakaya"] },
  { objectID: "cafe", type: "synonym", synonyms: ["カフェ", "喫茶", "카페", "커피", "cafe", "coffee"] },
  { objectID: "onsen", type: "synonym", synonyms: ["温泉", "온천", "onsen", "hot spring"] },
  { objectID: "shrine", type: "synonym", synonyms: ["神社", "신사", "shrine"] },
  { objectID: "temple", type: "synonym", synonyms: ["寺", "절", "사찰", "temple"] },
  { objectID: "park", type: "synonym", synonyms: ["公園", "공원", "park"] },
  { objectID: "pharmacy", type: "synonym", synonyms: ["薬局", "약국", "pharmacy", "drugstore"] },
  { objectID: "hospital", type: "synonym", synonyms: ["病院", "병원", "hospital", "clinic"] },
  { objectID: "hotel", type: "synonym", synonyms: ["ホテル", "호텔", "숙소", "hotel", "inn"] },
  { objectID: "restaurant", type: "synonym", synonyms: ["レストラン", "食堂", "식당", "맛집", "restaurant"] },
  { objectID: "station", type: "synonym", synonyms: ["駅", "역", "station"] },
];

class AlgoliaError extends Error {
  constructor(status) { super(`algolia_${status}`); this.status = status; }
}

async function call(config, fetcher, method, path, body, signal) {
  const response = await fetcher(`https://${config.appId}.algolia.net${path}`, {
    method,
    headers: { "x-algolia-application-id": config.appId, "x-algolia-api-key": config.key, "content-type": "application/json" },
    body: body === undefined ? undefined : JSON.stringify(body),
    ...(signal ? { signal } : {}),
  });
  if (!response.ok) throw new AlgoliaError(response.status); // 응답 본문(키가 섞일 수 있음)은 읽지도 돌려주지도 않는다
  return response.json().catch(() => ({}));
}

const chunks = (list, size) => Array.from({ length: Math.ceil(list.length / size) }, (_, i) => list.slice(i * size, (i + 1) * size));

/** 새 버전을 색인한 뒤 같은 도시의 이전 버전만 지운다(`version < N`). 다른 도시는 건드리지 않는다. */
export async function indexPack(config, fetcher, pack) {
  const list = records(pack);
  if (!list) return { ok: false, error: "bad_pack" };
  const index = encodeURIComponent(INDEX_NAME);
  try {
    for (const part of chunks(list, BATCH_SIZE)) {
      await call(config, fetcher, "POST", `/1/indexes/${index}/batch`, { requests: part.map((body) => ({ action: "updateObject", body })) });
    }
    await call(config, fetcher, "POST", `/1/indexes/${index}/deleteByQuery`, {
      facetFilters: [`city:${pack.city}`], numericFilters: [`version<${pack.version}`],
    });
  } catch (error) {
    return { ok: false, error: "algolia_failed", status: error instanceof AlgoliaError ? error.status : 502 };
  }
  return { ok: true, indexed: list.length, city: pack.city, version: pack.version };
}

/** 팩이 없어진 도시의 레코드를 전부 지운다. */
export async function removeCity(config, fetcher, city) {
  if (!validCity(city)) return { ok: false, error: "bad_city" };
  try {
    await call(config, fetcher, "POST", `/1/indexes/${encodeURIComponent(INDEX_NAME)}/deleteByQuery`, { facetFilters: [`city:${city}`] });
  } catch (error) {
    return { ok: false, error: "algolia_failed", status: error instanceof AlgoliaError ? error.status : 502 };
  }
  return { ok: true, city };
}

export async function applySettings(config, fetcher) {
  const index = encodeURIComponent(INDEX_NAME);
  try {
    await call(config, fetcher, "PUT", `/1/indexes/${index}/settings`, SETTINGS);
    await call(config, fetcher, "POST", `/1/indexes/${index}/synonyms/batch?replaceExistingSynonyms=true`, SYNONYMS);
  } catch (error) {
    return { ok: false, error: "algolia_failed", status: error instanceof AlgoliaError ? error.status : 502 };
  }
  return { ok: true, synonyms: SYNONYMS.length };
}

const toHex = (buffer) => [...new Uint8Array(buffer)].map((byte) => byte.toString(16).padStart(2, "0")).join("");

/** Secured API Key: base64(HMAC-SHA256(부모 키, 조건) 16진수 + 조건). 조건에 도시·버전·만료·색인 제한을 건다. */
export async function securedKey(parentKey, { city, version, validUntil }) {
  const params = new URLSearchParams({
    filters: `city:"${city}" AND version:${version}`,
    validUntil: String(validUntil),
    restrictIndices: INDEX_NAME,
    hitsPerPage: "20",
  }).toString();
  const key = await crypto.subtle.importKey("raw", new TextEncoder().encode(parentKey), { name: "HMAC", hash: "SHA-256" }, false, ["sign"]);
  const mac = toHex(await crypto.subtle.sign("HMAC", key, new TextEncoder().encode(params)));
  return btoa(mac + params);
}

/** GET /search/packs/key?city=&version= — 앱에 검색용 Secured Key를 준다. 호출 수는 서버 전체 하루 예산(charge)으로 센다. */
export async function keyRoute(request, env, now, charge) {
  const config = searchConfig(env);
  if (!config) return json({ error: "algolia_key_missing" }, 503);
  const url = new URL(request.url);
  const city = url.searchParams.get("city") ?? "";
  const version = Number(url.searchParams.get("version"));
  if (!validCity(city) || !validVersion(version)) return json({ error: "bad_request" }, 400);
  const counted = await charge();
  if (!counted.ok) {
    const retryAfter = counted.retryAfter ?? 3_600;
    return json({ error: "algolia_key_daily_limit", retryAfter }, 429, { "retry-after": String(retryAfter) });
  }
  const ttl = Math.min(KEY_TTL_SECONDS, MAX_KEY_TTL_SECONDS);
  const validUntil = Math.floor(now / 1000) + ttl;
  return json({ appId: config.appId, index: INDEX_NAME, key: await securedKey(config.key, { city, version, validUntil }), validUntil, ttl }, 200);
}

/** POST /search/packs/index {city, version} — R2의 팩(packs/trip/<city>/<version>/items.json)을 읽어 색인한다. 운영자 토큰 길(`adminRoute`)만 부른다. */
export async function indexRoute(request, env, fetcher) {
  const config = writeConfig(env);
  if (!config) return json({ error: "algolia_not_configured" }, 503);
  if (!env.PUBLIC_BUCKET) return json({ error: "r2_missing" }, 503);
  const body = await request.json().catch(() => null);
  if (!body || !validCity(body.city) || !validVersion(body.version)) return json({ error: "bad_request" }, 400);
  const object = await env.PUBLIC_BUCKET.get(`packs/trip/${body.city}/${body.version}/items.json`);
  if (!object) return json({ error: "pack_not_found" }, 404);
  let pack;
  try { pack = JSON.parse(await object.text()); } catch { return json({ error: "bad_pack" }, 422); }
  if (pack?.city !== body.city || pack?.version !== body.version) return json({ error: "bad_pack" }, 422);
  const result = await indexPack(config, fetcher, pack);
  return result.ok ? json(result, 200) : json({ error: result.error, status: result.status }, result.error === "bad_pack" ? 422 : 502);
}

/** POST /search/packs/settings — 색인 설정과 동의어를 적용한다. 운영자 토큰 길(`adminRoute`)만 부른다. */
export async function settingsRoute(env, fetcher) {
  const config = writeConfig(env);
  if (!config) return json({ error: "algolia_not_configured" }, 503);
  const result = await applySettings(config, fetcher);
  return result.ok ? json(result, 200) : json({ error: result.error, status: result.status }, 502);
}

// MARK: 공용 검색(ALG1124A01) — 도시 요약 색인 `trip_public_v1`과 서버 프록시 `GET /search/public`
// 앱은 Algolia 키 없이 중계 서버에만 묻고, 서버가 검색 키로 대신 찾으며 검색 1회를 센다(`global:algolia-search`).
// 색인에는 공용 팩의 도시 요약만 넣는다. 사용자의 기록·일정·가계부·메모·좌표·연락처·주소·식별자는 넣지 않는다.
// 가이드 문서(`guide:…`)는 원고 형식이 정해지면 더한다. 지금은 도시 문서만 만든다.

export const PUBLIC_INDEX = "trip_public_v1";
export const DEFAULT_SEARCH_DAILY = counterDefault("algolia-search");
export const PUBLIC_LIMITS = Object.freeze({ cityRecords: 1_000, guideRecords: 2_000, queryChars: 60, hits: 20, defaultHits: 10, timeoutMs: 8_000 });
const KINDS = ["place", "city"];

export const searchDailyBudget = (env) => counterLimit(env, "algolia-search");

/** `trip_public_v1` 전용 설정. 언어 순서·오타 보정은 `trip_packs_v1`과 같고, 찾는 칸은 도시 이름·별칭·나라 순이다. */
export const PUBLIC_SETTINGS = {
  searchableAttributes: ["unordered(nameKo)", "unordered(name)", "aliases", "country"],
  attributesForFaceting: ["filterOnly(city)", "filterOnly(version)", "filterOnly(kind)"],
  attributesToRetrieve: ["objectID", "kind", "city", "version", "name", "nameKo", "country", "categories", "count", "generatedAt"],
  queryLanguages: SETTINGS.queryLanguages,
  indexLanguages: SETTINGS.indexLanguages,
  typoTolerance: true,
  ignorePlurals: true,
  removeStopWords: false,
  hitsPerPage: 20,
  paginationLimitedTo: 100,
};

/** 팩의 `index.json` 하나를 도시 문서로. 크기·해시·출처 목록 같은 나머지 칸은 넣지 않는다. */
export function publicRecords(packIndex) {
  if (!packIndex || packIndex.format !== "bokki-trip-pack" || !validCity(packIndex.city) || !validVersion(packIndex.version)) return undefined;
  const names = (list) => (Array.isArray(list) ? list : []).filter((value) => typeof value === "string" && value.trim()).slice(0, 40).map((value) => value.trim().slice(0, 40));
  const categories = packIndex.categories && typeof packIndex.categories === "object" && !Array.isArray(packIndex.categories) ? names(Object.keys(packIndex.categories)) : names(packIndex.categories);
  const aliases = names(packIndex.aliases);
  return [{
    objectID: `city:${packIndex.city}:${packIndex.version}`,
    kind: "city",
    city: packIndex.city, version: packIndex.version,
    name: text(packIndex.name, 200) ?? packIndex.city,
    nameKo: text(packIndex.nameKo, 200) ?? "",
    country: text(packIndex.country, 60) ?? "",
    categories,
    count: Number.isInteger(packIndex.count) && packIndex.count >= 0 ? packIndex.count : 0,
    generatedAt: text(packIndex.generatedAt, 30) ?? "",
    ...(aliases.length ? { aliases } : {}),
  }];
}

export async function applyPublicSettings(config, fetcher) {
  try {
    await call(config, fetcher, "PUT", `/1/indexes/${encodeURIComponent(PUBLIC_INDEX)}/settings`, PUBLIC_SETTINGS);
  } catch (error) {
    return { ok: false, error: "algolia_failed", status: error instanceof AlgoliaError ? error.status : 502 };
  }
  return { ok: true };
}

/** 도시 문서를 색인한 뒤 같은 도시의 옛 판만 지운다(`city` + `version < N`). 다른 도시·가이드 문서는 건드리지 않는다. */
export async function indexPublic(config, fetcher, { city, version, index: packIndex }) {
  const list = publicRecords(packIndex);
  if (!list || packIndex.city !== city || packIndex.version !== version) return { ok: false, error: "bad_pack" };
  if (list.length > PUBLIC_LIMITS.cityRecords) return { ok: false, error: "too_many_records" };
  const index = encodeURIComponent(PUBLIC_INDEX);
  try {
    for (const part of chunks(list, BATCH_SIZE)) {
      await call(config, fetcher, "POST", `/1/indexes/${index}/batch`, { requests: part.map((body) => ({ action: "updateObject", body })) });
    }
    await call(config, fetcher, "POST", `/1/indexes/${index}/deleteByQuery`, { facetFilters: [`city:${city}`], numericFilters: [`version<${version}`] });
  } catch (error) {
    return { ok: false, error: "algolia_failed", status: error instanceof AlgoliaError ? error.status : 502 };
  }
  return { ok: true, indexed: list.length, city, version };
}

// 앱에 돌려주는 칸은 이 목록뿐이다. 상류가 다른 칸(주소·전화·메모·출처 주소)을 섞어 줘도 여기서 떨어진다.
const HIT_TEXT = { name: 200, nameKo: 200, category: 40, area: 100, hours: 200, priceHint: 200, photo: 500, source: 40, checkedAt: 10, country: 60, generatedAt: 30 };
const tagList = (value) => (Array.isArray(value) ? value.filter((tag) => typeof tag === "string" && tag).slice(0, 40).map((tag) => tag.slice(0, 40)) : undefined);

function publicHit(index, kind, raw) {
  if (!raw || typeof raw.objectID !== "string" || !validCity(raw.city) || !validVersion(raw.version)) return undefined;
  const out = { index, objectID: raw.objectID.slice(0, 200), kind, city: raw.city, version: raw.version };
  for (const [key, max] of Object.entries(HIT_TEXT)) {
    const value = text(raw[key], max);
    if (value) out[key] = value;
  }
  if (kind === "place") {
    const tags = tagList(raw.tags);
    if (tags) out.tags = tags;
    // 팩 항목의 좌표는 공개 장소 좌표다(앱이 핀을 찍는다). 사용자 좌표는 받지도 보내지도 않는다.
    if (Number.isFinite(raw.lat) && Number.isFinite(raw.lng)) { out.lat = raw.lat; out.lng = raw.lng; }
  } else {
    const categories = tagList(raw.categories);
    if (categories) out.categories = categories;
    if (Number.isInteger(raw.count) && raw.count >= 0) out.count = raw.count;
  }
  return out.name || out.nameKo ? out : undefined;
}

/**
 * 두 색인을 한 번의 상류 호출로 함께 찾는다. 결과는 팩 항목이 도시 문서보다 앞이고, 그 안에서는 Algolia 순위 그대로다.
 * 실패(429·5xx·타임아웃·네트워크)는 { ok: false }. 좌표로 찾는 조건(geo)은 보내지 않는다.
 */
export async function searchPublic(config, fetcher, { q, city, kind, limit = PUBLIC_LIMITS.defaultHits }, timeoutMs = PUBLIC_LIMITS.timeoutMs) {
  const cityFilter = city ? [`city:${city}`] : [];
  const requests = [];
  if (kind !== "city") requests.push({ kind: "place", body: { indexName: INDEX_NAME, query: q, hitsPerPage: limit, attributesToRetrieve: SETTINGS.attributesToRetrieve, facetFilters: cityFilter } });
  if (kind !== "place") requests.push({ kind: "city", body: { indexName: PUBLIC_INDEX, query: q, hitsPerPage: limit, attributesToRetrieve: PUBLIC_SETTINGS.attributesToRetrieve, facetFilters: [...cityFilter, "kind:city"] } });
  let timer;
  const timeout = new Promise((resolve) => { timer = setTimeout(() => resolve(null), timeoutMs); });
  try {
    const found = await Promise.race([
      call(config, fetcher, "POST", "/1/indexes/*/queries", { requests: requests.map((request) => request.body) }, AbortSignal.timeout(timeoutMs)),
      timeout,
    ]);
    if (!found || !Array.isArray(found.results) || found.results.length !== requests.length) return { ok: false };
    const hits = [];
    let total = 0;
    for (const [i, result] of found.results.entries()) {
      const mapped = (Array.isArray(result?.hits) ? result.hits : []).map((raw) => publicHit(requests[i].body.indexName, requests[i].kind, raw)).filter(Boolean);
      hits.push(...mapped);
      total += Number.isInteger(result?.nbHits) && result.nbHits >= 0 ? result.nbHits : mapped.length;
    }
    return { ok: true, hits: hits.slice(0, limit), total };
  } catch {
    return { ok: false };
  } finally {
    clearTimeout(timer);
  }
}

const degradedSearch = (notice) => json({ format: "bokki-search", version: 1, hits: [], total: 0, source: "local", degraded: true, notice }, 200);

/**
 * GET /search/public?q=&city=&kind=place|city&limit= — 검색 키(scope search)면 된다.
 * 키 없음·상류 실패는 4xx·5xx가 아니라 `200 degraded`로 끝낸다. `keyRoute`의 503 관례와 다른 까닭: 앱의 통합 검색이
 * 오류 문구 없이 조용히 기기 검색만 보이게 하려면, 이 길의 실패가 「결과 없음」과 같은 모양이어야 한다.
 * 하루 검색 수(charge)는 상류를 부르기 전에 뺀다. 429면 상류를 부르지 않는다.
 */
export async function publicSearchRoute(request, env, fetcher, charge) {
  const params = new URL(request.url).searchParams;
  const q = (params.get("q") ?? "").trim();
  const city = params.get("city"), kind = params.get("kind"), rawLimit = params.get("limit");
  const limit = rawLimit === null ? PUBLIC_LIMITS.defaultHits : Number(rawLimit);
  if (!q || [...q].length > PUBLIC_LIMITS.queryChars) return json({ error: "bad_query" }, 422);
  if (city !== null && !validCity(city)) return json({ error: "bad_city" }, 422);
  if (kind !== null && !KINDS.includes(kind)) return json({ error: "bad_kind" }, 422);
  if (!Number.isInteger(limit) || limit < 1 || limit > PUBLIC_LIMITS.hits) return json({ error: "bad_limit" }, 422);
  const config = searchConfig(env);
  if (!config) return degradedSearch("algolia_not_configured");
  const counted = await charge();
  if (!counted.ok) {
    const retryAfter = counted.retryAfter ?? 3_600;
    return json({ error: "algolia_search_daily_limit", retryAfter }, 429, { "retry-after": String(retryAfter) });
  }
  const found = await searchPublic(config, fetcher, { q, city: city ?? undefined, kind: kind ?? undefined, limit });
  if (!found.ok) return degradedSearch("algolia_failed");
  return json({ format: "bokki-search", version: 1, hits: found.hits, total: found.total, source: "algolia", degraded: false }, 200);
}

/** POST /search/admin/public {city, version} — R2의 `packs/trip/<city>/<version>/index.json`을 읽어 도시 문서를 색인하고 설정을 적용한다. */
export async function publicIndexRoute(request, env, fetcher) {
  const config = writeConfig(env);
  if (!config) return json({ error: "algolia_not_configured" }, 503);
  if (!env.PUBLIC_BUCKET) return json({ error: "r2_missing" }, 503);
  const body = await request.json().catch(() => null);
  if (!body || !validCity(body.city) || !validVersion(body.version)) return json({ error: "bad_request" }, 400);
  const object = await env.PUBLIC_BUCKET.get(`packs/trip/${body.city}/${body.version}/index.json`);
  if (!object) return json({ error: "pack_not_found" }, 404);
  let packIndex;
  try { packIndex = JSON.parse(await object.text()); } catch { return json({ error: "bad_pack" }, 422); }
  if (packIndex?.city !== body.city || packIndex?.version !== body.version || !publicRecords(packIndex)) return json({ error: "bad_pack" }, 422);
  const settings = await applyPublicSettings(config, fetcher);
  if (!settings.ok) return json({ error: settings.error, status: settings.status }, 502);
  const result = await indexPublic(config, fetcher, { city: body.city, version: body.version, index: packIndex });
  return result.ok ? json(result, 200) : json({ error: result.error, status: result.status }, result.error === "algolia_failed" ? 502 : 422);
}

/** 운영자 토큰 길(CLASSIFIER_ADMIN_TOKEN, 운영 콘솔이 부른다): 앱 주인 키 없이 색인·설정을 돌린다.
 *  POST /search/admin/settings, POST /search/admin/index {city, version}, POST /search/admin/public {city, version}(ALG1124A01). */
export async function adminRoute(request, env, url, fetcher) {
  const token = env.CLASSIFIER_ADMIN_TOKEN;
  if (typeof token !== "string" || token.length < 32) return json({ error: "unavailable" }, 503);
  const given = /^Bearer (.+)$/.exec(request.headers.get("authorization") ?? "")?.[1];
  if (!sameText(given, token)) return json({ error: "unauthorized" }, 401);
  if (request.method !== "POST") return json({ error: "method_not_allowed" }, 405, { allow: "POST" });
  if (url.pathname === "/search/admin/settings") return settingsRoute(env, fetcher);
  if (url.pathname === "/search/admin/index") return indexRoute(request, env, fetcher);
  if (url.pathname === "/search/admin/public") return publicIndexRoute(request, env, fetcher);
  return json({ error: "not_found" }, 404);
}
