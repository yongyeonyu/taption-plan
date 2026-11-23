// SRCH1121A01: 도시 팩 Algolia 색인·Secured Key 발급. 값은 모두 가짜다(진짜 앱 ID·키 없음).
import assert from "node:assert/strict";
import test from "node:test";
import { readFileSync, readdirSync, statSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { INDEX_NAME, PUBLIC_INDEX, PUBLIC_SETTINGS, SETTINGS, SYNONYMS, indexPack, indexPublic, publicRecords, record, records, searchPublic, securedKey } from "../src/algolia.js";
import { handle } from "../src/index.js";
import { MemoryBucket, makeEnv } from "./fakes.mjs";

const ORIGIN = "https://relay.example.com";
const randomKey = () => Buffer.from(crypto.getRandomValues(new Uint8Array(32))).toString("base64url");
const req = (path, method = "GET", body, key) => new Request(`${ORIGIN}${path}`, {
  method,
  headers: { ...(key ? { authorization: `Bearer ${key}` } : {}), "content-type": "application/json" },
  body: body === undefined ? undefined : JSON.stringify(body),
});
const send = (env, ...args) => handle(req(...args), env);

const pack = (version = 2) => ({
  format: "bokki-trip-pack", schema: 1, city: "fixture-city", version,
  items: [
    { id: "r-001", category: "restaurant", name: "Example Diner A", nameKo: "예시 식당 A", area: "예시구", address: "비밀 주소 1", phone: "000-0000", lat: 10, lng: 20,
      tags: ["예시", "라멘"], hours: "09:00-18:00", priceHint: "₩", note: "내부 메모", source: "seed", sourceURL: "https://example.com", checkedAt: "2026-11-01", checkedBy: "대표" },
    { id: "s-001", category: "sight", name: "Example Park", nameKo: "예시 공원", area: "예시구", lat: 10.01, lng: 20.01, note: "x", source: "seed", checkedAt: "2026-11-02", checkedBy: "비야" },
    { id: "bad", category: "sight", name: "No Coordinates", nameKo: "좌표 없음", area: "예시구", note: "x", source: "seed", checkedAt: "2026-11-02", checkedBy: "비야" },
  ],
});

test("records keep only the search fields and drop address, phone, notes and items without coordinates", () => {
  const list = records(pack());
  assert.equal(list.length, 2);
  const first = list[0];
  assert.equal(first.objectID, "fixture-city:2:r-001");
  assert.deepEqual(Object.keys(first).sort(), ["area", "category", "checkedAt", "city", "hours", "lat", "lng", "name", "nameKo", "objectID", "priceHint", "source", "tags", "version"].sort());
  assert.equal(JSON.stringify(list).includes("비밀 주소"), false);
  assert.equal(JSON.stringify(list).includes("000-0000"), false);
  assert.equal(JSON.stringify(list).includes("내부 메모"), false);
  assert.equal(record("c", 1, { id: "x", name: "N", lat: "1", lng: 2 }), undefined);
});

test("records reject a pack with the wrong shape or an unsafe city", () => {
  assert.equal(records({ ...pack(), format: "other" }), undefined);
  assert.equal(records({ ...pack(), city: "Bad City!" }), undefined);
  assert.equal(records({ ...pack(), version: 0 }), undefined);
});

test("indexPack upserts in batches, then deletes only older versions of the same city", async () => {
  const calls = [];
  const fetcher = async (url, init) => { calls.push({ url, init, body: init.body ? JSON.parse(init.body) : undefined }); return new Response("{}", { status: 200 }); };
  const result = await indexPack({ appId: "TESTAPP123", key: "write-secret" }, fetcher, pack(3));
  assert.deepEqual(result, { ok: true, indexed: 2, city: "fixture-city", version: 3 });
  assert.equal(calls.length, 2);
  assert.match(calls[0].url, new RegExp(`^https://TESTAPP123\\.algolia\\.net/1/indexes/${INDEX_NAME}/batch$`));
  assert.equal(calls[0].init.headers["x-algolia-api-key"], "write-secret");
  assert.equal(calls[0].body.requests.length, 2);
  assert.equal(calls[0].body.requests[0].action, "updateObject");
  assert.match(calls[1].url, /deleteByQuery$/);
  assert.deepEqual(calls[1].body, { facetFilters: ["city:fixture-city"], numericFilters: ["version<3"] });
});

test("an Algolia failure never echoes the upstream body or the key", async () => {
  const fetcher = async () => new Response("secret-write-key leaked here", { status: 403 });
  const result = await indexPack({ appId: "TESTAPP123", key: "secret-write-key" }, fetcher, pack());
  assert.deepEqual(result, { ok: false, error: "algolia_failed", status: 403 });
  assert.equal(JSON.stringify(result).includes("secret-write-key"), false);
});

test("securedKey locks the city, version, expiry and index, and signs with the parent key", async () => {
  const key = await securedKey("parent-search-key", { city: "fixture-city", version: 2, validUntil: 1_800_000_000 });
  const decoded = Buffer.from(key, "base64").toString();
  const params = decoded.slice(64);
  assert.match(decoded.slice(0, 64), /^[0-9a-f]{64}$/);
  const parsed = new URLSearchParams(params);
  assert.equal(parsed.get("filters"), 'city:"fixture-city" AND version:2');
  assert.equal(parsed.get("validUntil"), "1800000000");
  assert.equal(parsed.get("restrictIndices"), INDEX_NAME);
  const expected = Buffer.from(await crypto.subtle.sign("HMAC", await crypto.subtle.importKey("raw", new TextEncoder().encode("parent-search-key"), { name: "HMAC", hash: "SHA-256" }, false, ["sign"]), new TextEncoder().encode(params))).toString("hex");
  assert.equal(decoded.slice(0, 64), expected);
  assert.equal(decoded.includes("parent-search-key"), false);
});

test("settings carry the synonyms and filters, and never geo or personal fields", () => {
  assert.ok(SYNONYMS.some((entry) => entry.synonyms.includes("ラーメン") && entry.synonyms.includes("라멘") && entry.synonyms.includes("ramen")));
  assert.ok(SETTINGS.attributesForFaceting.includes("filterOnly(city)"));
  assert.equal(JSON.stringify(SETTINGS).includes("geo"), false);
  assert.equal(SETTINGS.attributesToRetrieve.includes("address"), false);
  assert.equal(SETTINGS.attributesToRetrieve.includes("phone"), false);
});

test("the key route needs a search key, 503s without the search key, and never falls back to the write key", async () => {
  const { env } = makeEnv({ ALGOLIA_APP_ID: "TESTAPP123", ALGOLIA_WRITE_KEY: "write-secret", NOW: () => Date.UTC(2027, 0, 1, 0, 0) });
  const key = randomKey();
  assert.equal((await send(env, "/search/packs/key?city=fixture-city&version=2")).status, 401);
  await send(env, "/register", "POST", { purpose: "search" }, key);
  const response = await send(env, "/search/packs/key?city=fixture-city&version=2", "GET", undefined, key);
  assert.equal(response.status, 503);
  assert.equal((await response.json()).error, "algolia_key_missing");
});

test("the key route gives a short-lived Secured Key, validates input, and stops at the daily budget", async () => {
  const now = Date.UTC(2027, 0, 1, 0, 0);
  const { env } = makeEnv({ ALGOLIA_APP_ID: "TESTAPP123", ALGOLIA_SEARCH_KEY: "parent-search-key", ALGOLIA_WRITE_KEY: "write-secret", ALGOLIA_KEY_DAILY: "2", NOW: () => now });
  const key = randomKey();
  await send(env, "/register", "POST", { purpose: "search" }, key);
  const ok = await send(env, "/search/packs/key?city=fixture-city&version=2", "GET", undefined, key);
  assert.equal(ok.status, 200);
  const body = await ok.json();
  assert.equal(body.appId, "TESTAPP123");
  assert.equal(body.index, INDEX_NAME);
  assert.equal(body.validUntil, Math.floor(now / 1000) + 3600);
  const raw = JSON.stringify(body);
  assert.equal(raw.includes("parent-search-key"), false);
  assert.equal(raw.includes("write-secret"), false);
  assert.equal((await send(env, "/search/packs/key?city=Bad%20City&version=2", "GET", undefined, key)).status, 400);
  assert.equal((await send(env, "/search/packs/key?city=fixture-city&version=abc", "GET", undefined, key)).status, 400);
  assert.equal((await send(env, "/search/packs/key?city=fixture-city&version=2", "GET", undefined, key)).status, 200);
  const capped = await send(env, "/search/packs/key?city=fixture-city&version=2", "GET", undefined, key);
  assert.equal(capped.status, 429);
  assert.equal((await capped.json()).error, "algolia_key_daily_limit");
});

test("index and settings run only through the operator-token route, never with an install key", async () => {
  const calls = [];
  const fetcher = async (url, init) => { calls.push({ url, body: init.body ? JSON.parse(init.body) : undefined }); return new Response("{}", { status: 200 }); };
  const bucket = new MemoryBucket();
  await bucket.put("packs/trip/fixture-city/2/items.json", JSON.stringify(pack(2)));
  const admin = "a".repeat(40);
  const { env } = makeEnv({ ALGOLIA_APP_ID: "TESTAPP123", ALGOLIA_WRITE_KEY: "write-secret", PUBLIC_BUCKET: bucket, FETCH: fetcher, CLASSIFIER_ADMIN_TOKEN: admin });
  const search = randomKey();
  const owner = randomKey();
  await send(env, "/register", "POST", { purpose: "search" }, search);
  await send(env, "/register", "POST", {}, owner);
  // 설치 키(주인 키 포함)로는 색인·설정 길이 없다(SEC1124A01).
  for (const key of [search, owner]) {
    assert.equal((await send(env, "/search/packs/index", "POST", { city: "fixture-city", version: 2 }, key)).status, 404);
    assert.equal((await send(env, "/search/packs/settings", "POST", undefined, key)).status, 404);
    assert.equal((await send(env, "/search/admin/index", "POST", { city: "fixture-city", version: 2 }, key)).status, 401);
  }
  assert.equal(calls.length, 0);
  const response = await send(env, "/search/admin/index", "POST", { city: "fixture-city", version: 2 }, admin);
  assert.equal(response.status, 200);
  assert.equal((await response.json()).indexed, 2);
  assert.equal(calls.length, 2);
  assert.equal((await send(env, "/search/admin/index", "POST", { city: "fixture-city", version: 9 }, admin)).status, 404);
  const settings = await send(env, "/search/admin/settings", "POST", undefined, admin);
  assert.equal(settings.status, 200);
  assert.ok(calls.some((call) => /settings$/.test(call.url)));
  const bare = makeEnv({ FETCH: fetcher }).env;
  assert.equal((await send(bare, "/search/admin/settings", "POST", undefined, admin)).status, 503, "운영자 토큰이 없는 서버에서는 닫혀 있다");
});

test("the admin routes index and apply settings with the operator token only", async () => {
  const calls = [];
  const fetcher = async (url, init) => { calls.push({ url }); return new Response("{}", { status: 200 }); };
  const bucket = new MemoryBucket();
  await bucket.put("packs/trip/fixture-city/2/items.json", JSON.stringify(pack(2)));
  const admin = "a".repeat(40);
  const { env } = makeEnv({ ALGOLIA_APP_ID: "TESTAPP123", ALGOLIA_WRITE_KEY: "write-secret", PUBLIC_BUCKET: bucket, FETCH: fetcher, CLASSIFIER_ADMIN_TOKEN: admin });
  assert.equal((await send(env, "/search/admin/settings", "POST")).status, 401);
  assert.equal((await send(env, "/search/admin/settings", "POST", undefined, "b".repeat(40))).status, 401);
  const owner = randomKey();
  await send(env, "/register", "POST", {}, owner);
  assert.equal((await send(env, "/search/admin/index", "POST", { city: "fixture-city", version: 2 }, owner)).status, 401, "앱 주인 키로는 운영자 길을 못 연다");
  assert.equal((await send(env, "/search/admin/settings", "GET", undefined, admin)).status, 405);
  assert.equal((await send(env, "/search/admin/settings", "POST", undefined, admin)).status, 200);
  const indexed = await send(env, "/search/admin/index", "POST", { city: "fixture-city", version: 2 }, admin);
  assert.equal(indexed.status, 200);
  assert.equal((await indexed.json()).indexed, 2);
  assert.equal((await send(env, "/search/admin/index", "POST", { city: "fixture-city", version: 9 }, admin)).status, 404);
  assert.equal((await send(env, "/search/admin/nope", "POST", undefined, admin)).status, 404);
  const closed = makeEnv({ FETCH: fetcher }).env;
  assert.equal((await send(closed, "/search/admin/settings", "POST", undefined, admin)).status, 503, "운영자 토큰이 없으면 닫힌다");
});

test("query segmentation starts with Japanese so Korean compounds like 전망대 still match", () => {
  assert.equal(SETTINGS.queryLanguages[0], "ja");
  assert.ok(SETTINGS.queryLanguages.includes("ko"));
});

// MARK: ALG1124A01 — 공용 검색 프록시(`GET /search/public`)와 도시 요약 색인(`trip_public_v1`)

const packIndex = (version = 2) => ({
  format: "bokki-trip-pack", schema: 1, city: "fixture-city", version, nameKo: "예시 도시", country: "예시국",
  categories: { restaurant: 1, sight: 1 }, count: 2, bytes: 1234, sha256: "0".repeat(64), generatedAt: "2026-11-02",
  sources: ["seed"], archive: { key: "packs/trip/fixture-city/2/items.json", bytes: 1234, sha256: "0".repeat(64) },
});

/** 가짜 Algolia 다중 질의. 상류가 주소·전화·메모·식별자를 섞어 줘도 응답에서 떨어지는지 보려고 일부러 넣는다. */
function searchUpstream({ status = 200, hang = false } = {}) {
  const calls = [];
  const fetcher = async (url, init) => {
    calls.push({ url: String(url), headers: init.headers, body: init.body ? JSON.parse(init.body) : undefined });
    if (hang) return new Promise(() => {});
    if (status !== 200) return new Response("parent-search-key echoed by upstream", { status });
    const results = JSON.parse(init.body).requests.map((request) => request.indexName === INDEX_NAME
      ? { nbHits: 7, hits: [
        { objectID: "fixture-city:2:r-001", city: "fixture-city", version: 2, name: "Example Diner A", nameKo: "예시 식당 A", category: "restaurant", area: "예시구", tags: ["라멘"],
          hours: "09:00-18:00", priceHint: "₩", photo: "https://example.com/p.jpg", lat: 10, lng: 20, source: "seed", checkedAt: "2026-11-01",
          address: "비밀 주소 1", phone: "000-0000", note: "내부 메모", sourceURL: "https://example.com/src", checkedBy: "대표", owner: "owner-hash", deviceId: "device-1", _highlightResult: { name: { value: "x" } } },
        { objectID: "broken", name: "도시 없는 줄" },
      ] }
      : { nbHits: 1, hits: [{ objectID: "city:fixture-city:2", kind: "city", city: "fixture-city", version: 2, name: "fixture-city", nameKo: "예시 도시", country: "예시국", categories: ["restaurant", "sight"], count: 2, generatedAt: "2026-11-02", sha256: "0".repeat(64) }] });
    return new Response(JSON.stringify({ results }), { status: 200 });
  };
  return { calls, fetcher };
}

async function searchEnv(extra = {}, up = searchUpstream()) {
  const made = makeEnv({ ALGOLIA_APP_ID: "TESTAPP123", ALGOLIA_SEARCH_KEY: "parent-search-key", ALGOLIA_WRITE_KEY: "write-secret", FETCH: up.fetcher, ...extra });
  const key = randomKey();
  await send(made.env, "/register", "POST", { purpose: "search" }, key);
  return { ...made, key, up };
}
const searchCount = async (env) => (await env.USER_STATE.instance("global:algolia-search").storage.get("count:algolia-search"))?.count ?? 0;

// 7절 1
test("public search rejects a missing or long query, a bad city, an unknown kind and a bad limit without calling upstream", async () => {
  const { env, key, up } = await searchEnv();
  for (const query of ["", "?q=", "?q=%20%20", `?q=${"a".repeat(61)}`, "?q=ramen&city=Bad%20City", "?q=ramen&kind=guide", "?q=ramen&limit=0", "?q=ramen&limit=21", "?q=ramen&limit=abc"]) {
    assert.equal((await send(env, `/search/public${query}`, "GET", undefined, key)).status, 422, query);
  }
  assert.equal(up.calls.length, 0);
  assert.equal(await searchCount(env), 0, "거절한 요청은 하루 수도 쓰지 않는다");
  assert.equal((await send(env, `/search/public?q=${"a".repeat(60)}`, "GET", undefined, key)).status, 200);
  assert.equal((await send(env, "/search/public?q=ramen", "POST", {}, key)).status, 405);
});

// 7절 2
test("public search needs a registered key, and degrades with 200 when the search key is missing", async () => {
  const up = searchUpstream();
  const { env, key } = await searchEnv({ ALGOLIA_SEARCH_KEY: undefined }, up);
  assert.equal((await send(env, "/search/public?q=ramen")).status, 401);
  assert.equal((await send(env, "/search/public?q=ramen", "GET", undefined, randomKey())).status, 401);
  const response = await send(env, "/search/public?q=ramen", "GET", undefined, key);
  assert.equal(response.status, 200);
  assert.deepEqual(await response.json(), { format: "bokki-search", version: 1, hits: [], total: 0, source: "local", degraded: true, notice: "algolia_not_configured" });
  assert.equal(up.calls.length, 0, "쓰기 키로 대신 찾지 않는다");
  assert.equal(await searchCount(env), 0);
});

// 7절 3
test("an upstream 500, 429, network error or timeout becomes 200 degraded, never a 5xx", async () => {
  for (const status of [500, 429, 403]) {
    const { env, key, up } = await searchEnv({}, searchUpstream({ status }));
    const response = await send(env, "/search/public?q=ramen", "GET", undefined, key);
    assert.equal(response.status, 200, String(status));
    const text = await response.text();
    assert.deepEqual(JSON.parse(text), { format: "bokki-search", version: 1, hits: [], total: 0, source: "local", degraded: true, notice: "algolia_failed" });
    assert.equal(text.includes("parent-search-key"), false);
    assert.equal(up.calls.length, 1);
  }
  const thrown = await searchEnv({}, { calls: [], fetcher: async () => { throw new Error("network down parent-search-key"); } });
  const failed = await send(thrown.env, "/search/public?q=ramen", "GET", undefined, thrown.key);
  assert.deepEqual([failed.status, (await failed.json()).notice], [200, "algolia_failed"]);
  const hung = searchUpstream({ hang: true });
  assert.deepEqual(await searchPublic({ appId: "TESTAPP123", key: "parent-search-key" }, hung.fetcher, { q: "ramen", limit: 10 }, 20), { ok: false });
  assert.equal(hung.calls.length, 1);
});

// 7절 4·6
test("public search returns only the public fields, packs before cities, and never a key, address, phone, note or owner", async () => {
  const logged = [];
  const original = { log: console.log, warn: console.warn, error: console.error };
  for (const name of Object.keys(original)) console[name] = (...args) => logged.push(args.map(String).join(" "));
  try {
    const { env, key, up } = await searchEnv();
    const response = await send(env, "/search/public?q=%EB%9D%BC%EB%A9%98&city=fixture-city&limit=5", "GET", undefined, key);
    assert.equal(response.status, 200);
    assert.equal(response.headers.get("cache-control"), "no-store");
    const raw = await response.text();
    const body = JSON.parse(raw);
    assert.deepEqual([body.format, body.version, body.source, body.degraded, body.total], ["bokki-search", 1, "algolia", false, 8]);
    assert.deepEqual(body.hits.map((hit) => [hit.index, hit.kind, hit.objectID]), [[INDEX_NAME, "place", "fixture-city:2:r-001"], [PUBLIC_INDEX, "city", "city:fixture-city:2"]]);
    assert.deepEqual(Object.keys(body.hits[0]).sort(), ["area", "category", "checkedAt", "city", "hours", "index", "kind", "lat", "lng", "name", "nameKo", "objectID", "photo", "priceHint", "source", "tags", "version"].sort());
    assert.deepEqual(Object.keys(body.hits[1]).sort(), ["categories", "city", "count", "country", "generatedAt", "index", "kind", "name", "nameKo", "objectID", "version"].sort());
    for (const secret of ["비밀 주소", "000-0000", "내부 메모", "sourceURL", "example.com/src", "checkedBy", "owner-hash", "device-1", "parent-search-key", "write-secret", key, "_highlightResult", "sha256"]) {
      assert.equal(raw.includes(secret), false, secret);
      assert.equal(logged.join("\n").includes(secret), false, secret);
    }
    // 상류에는 검색어·도시·개수만 간다. 검색 키는 헤더에만, 쓰기 키는 어디에도 없다. 좌표로 찾는 조건은 없다.
    assert.equal(up.calls.length, 1);
    assert.equal(up.calls[0].url, "https://TESTAPP123.algolia.net/1/indexes/*/queries");
    assert.equal(up.calls[0].headers["x-algolia-api-key"], "parent-search-key");
    assert.deepEqual(up.calls[0].body.requests.map((r) => [r.indexName, r.query, r.hitsPerPage, r.facetFilters]), [
      [INDEX_NAME, "라멘", 5, ["city:fixture-city"]], [PUBLIC_INDEX, "라멘", 5, ["city:fixture-city", "kind:city"]],
    ]);
    const sent = JSON.stringify(up.calls[0].body);
    for (const banned of ["aroundLatLng", "insideBoundingBox", "geo", "write-secret", key]) assert.equal(sent.includes(banned), false, banned);
    assert.deepEqual(up.calls[0].body.requests[0].attributesToRetrieve, SETTINGS.attributesToRetrieve);
    // kind로 한 색인만 찾는다.
    await send(env, "/search/public?q=ramen&kind=place", "GET", undefined, key);
    await send(env, "/search/public?q=ramen&kind=city", "GET", undefined, key);
    assert.deepEqual(up.calls.slice(1).map((call) => call.body.requests.map((r) => r.indexName)), [[INDEX_NAME], [PUBLIC_INDEX]]);
    assert.deepEqual(up.calls[1].body.requests[0].facetFilters, []);
  } finally {
    Object.assign(console, original);
  }
});

// 7절 5
test("the server-wide search count is charged before the upstream call and stops at the daily budget", async () => {
  const order = [];
  const up = searchUpstream();
  const { env, key } = await searchEnv({ ALGOLIA_SEARCH_DAILY: "2" }, { calls: up.calls, fetcher: async (...args) => { order.push(`upstream:${await searchCount(env)}`); return up.fetcher(...args); } });
  assert.equal((await send(env, "/search/public?q=ramen", "GET", undefined, key)).status, 200);
  assert.deepEqual(order, ["upstream:1"], "상류를 부를 때 이미 1이 차감돼 있다");
  assert.equal((await send(env, "/search/public?q=sushi", "GET", undefined, key)).status, 200);
  const capped = await send(env, "/search/public?q=udon", "GET", undefined, key);
  assert.equal(capped.status, 429);
  const body = await capped.json();
  assert.equal(body.error, "algolia_search_daily_limit");
  assert.ok(body.retryAfter > 0);
  assert.equal(capped.headers.get("retry-after"), String(body.retryAfter));
  assert.equal(up.calls.length, 2, "한도가 다 되면 상류를 부르지 않는다");
  assert.equal(await searchCount(env), 2);
  // 발급 수(`global:algolia-key`)와는 따로 센다.
  assert.equal(await env.USER_STATE.instance("global:algolia-key").storage.get("count:algolia-key"), undefined);
});

// 7절 7
test("index.json becomes one city document, and old editions are deleted by city and version only", async () => {
  const list = publicRecords(packIndex(3));
  assert.deepEqual(list, [{ objectID: "city:fixture-city:3", kind: "city", city: "fixture-city", version: 3, name: "fixture-city", nameKo: "예시 도시", country: "예시국", categories: ["restaurant", "sight"], count: 2, generatedAt: "2026-11-02" }]);
  assert.equal(publicRecords({ ...packIndex(), format: "other" }), undefined);
  assert.equal(publicRecords({ ...packIndex(), city: "Bad City!" }), undefined);
  assert.equal(JSON.stringify(PUBLIC_SETTINGS).includes("geo"), false);
  assert.deepEqual(PUBLIC_SETTINGS.queryLanguages, SETTINGS.queryLanguages);
  assert.equal(PUBLIC_SETTINGS.typoTolerance, true);

  const calls = [];
  const fetcher = async (url, init) => { calls.push({ url: String(url), method: init.method, key: init.headers["x-algolia-api-key"], body: init.body ? JSON.parse(init.body) : undefined }); return new Response("{}", { status: 200 }); };
  const result = await indexPublic({ appId: "TESTAPP123", key: "write-secret" }, fetcher, { city: "fixture-city", version: 3, index: packIndex(3) });
  assert.deepEqual(result, { ok: true, indexed: 1, city: "fixture-city", version: 3 });
  assert.deepEqual(calls.map((call) => call.url.replace("https://TESTAPP123.algolia.net/1/indexes/", "")), [`${PUBLIC_INDEX}/batch`, `${PUBLIC_INDEX}/deleteByQuery`]);
  assert.deepEqual(calls[0].body.requests, [{ action: "updateObject", body: list[0] }]);
  assert.deepEqual(calls[1].body, { facetFilters: ["city:fixture-city"], numericFilters: ["version<3"] });
  assert.deepEqual(await indexPublic({ appId: "TESTAPP123", key: "write-secret" }, fetcher, { city: "other-city", version: 3, index: packIndex(3) }), { ok: false, error: "bad_pack" });

  // 운영자 토큰 길로만 돈다. 설치 키(주인 키 포함)로는 길이 없다.
  calls.length = 0;
  const bucket = new MemoryBucket();
  await bucket.put("packs/trip/fixture-city/2/index.json", JSON.stringify(packIndex(2)));
  const admin = "a".repeat(40);
  const { env } = makeEnv({ ALGOLIA_APP_ID: "TESTAPP123", ALGOLIA_WRITE_KEY: "write-secret", PUBLIC_BUCKET: bucket, FETCH: fetcher, CLASSIFIER_ADMIN_TOKEN: admin });
  const owner = randomKey();
  await send(env, "/register", "POST", {}, owner);
  assert.equal((await send(env, "/search/admin/public", "POST", { city: "fixture-city", version: 2 }, owner)).status, 401);
  assert.equal((await send(env, "/search/public/index", "POST", { city: "fixture-city", version: 2 }, owner)).status, 404);
  assert.equal(calls.length, 0);
  const response = await send(env, "/search/admin/public", "POST", { city: "fixture-city", version: 2 }, admin);
  assert.deepEqual([response.status, await response.json()], [200, { ok: true, indexed: 1, city: "fixture-city", version: 2 }]);
  assert.deepEqual(calls.map((call) => [call.method, call.url.split("/").at(-1)]), [["PUT", "settings"], ["POST", "batch"], ["POST", "deleteByQuery"]]);
  assert.ok(calls.every((call) => call.url.includes(`/indexes/${PUBLIC_INDEX}/`) && call.key === "write-secret"), "기존 trip_packs_v1 설정은 건드리지 않는다");
  assert.equal((await send(env, "/search/admin/public", "POST", { city: "fixture-city", version: 9 }, admin)).status, 404);
  assert.equal((await send(env, "/search/admin/public", "POST", { city: "Bad City", version: 2 }, admin)).status, 400);
});

// 7절 8
test("the app sources never name the Algolia server keys", () => {
  const root = fileURLToPath(new URL("../../../TaptionPlan", import.meta.url));
  const names = ["ALGOLIA_WRITE" + "_KEY", "ALGOLIA_SEARCH" + "_KEY", "ALGOLIA_ADMIN" + "_KEY"];
  const hits = [];
  let scanned = 0;
  const walk = (dir) => {
    for (const name of readdirSync(dir)) {
      const path = `${dir}/${name}`;
      const info = statSync(path, { throwIfNoEntry: false });
      if (!info) continue;
      if (info.isDirectory()) walk(path);
      else if (/\.(swift|plist|xcconfig|json|strings|entitlements)$/.test(name) && info.size < 4_000_000) {
        scanned++;
        const body = readFileSync(path, "utf8");
        if (names.some((key) => body.includes(key))) hits.push(path);
      }
    }
  };
  if (statSync(root, { throwIfNoEntry: false })) walk(root);
  assert.deepEqual(hits, []);
  assert.ok(scanned > 0 || !statSync(root, { throwIfNoEntry: false }));
  // 새 시크릿 이름(ALGOLIA_ADMIN_KEY)은 서버에도 없다. 관리 키는 ALGOLIA_WRITE_KEY 하나다.
  assert.equal(readFileSync(new URL("../src/algolia.js", import.meta.url), "utf8").includes(names[2]), false);
});
