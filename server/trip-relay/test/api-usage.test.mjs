// API1124A01: 외부 API 사용량 — 읽기 전용 `readDaily`, 상류 호출마다 세는 서버 전체 카운터, `GET /admin/api-usage`, `POST /usage/report`.
// 값은 모두 가짜다(진짜 키·좌표·이름 없음).
import assert from "node:assert/strict";
import test from "node:test";
import { API_LIMITS, COUNTERS, DEVICE_APIS, VOYAGE_CAPS, counterDefault, counterFor, counterLimit } from "../src/api-limits.js";
import { COMMAND_LIMITS } from "../src/ai-gateway.js";
import { handle } from "../src/index.js";
import { LIMITS, userState } from "../src/state.js";
import { VOYAGE_DEFAULTS } from "../src/voyage.js";
import { FakeD1 } from "./fake-d1.mjs";
import { makeEnv } from "./fakes.mjs";

const ORIGIN = "https://relay.example.com";
const ADMIN = "c".repeat(40);
const DAY = 86_400_000;
const randomKey = () => Buffer.from(crypto.getRandomValues(new Uint8Array(32))).toString("base64url");
const req = (path, method = "GET", body, key) => new Request(`${ORIGIN}${path}`, {
  method,
  headers: { ...(key ? { authorization: `Bearer ${key}` } : {}), "content-type": "application/json" },
  body: body === undefined ? undefined : JSON.stringify(body),
});
const send = (env, ...args) => handle(req(...args), env);
const usage = async (env) => (await send(env, "/admin/api-usage", "GET", undefined, ADMIN)).json();
const stored = async (env, name) => env.USER_STATE.instance("global:" + name).storage.get("count:" + name);
const count = async (env, name) => (await stored(env, name))?.count ?? 0;
const charge = (env, clock, name, amount) => userState(env, "global:" + name).call("countDaily", { name, limit: Number.MAX_SAFE_INTEGER, amount, now: clock.now });
const TEN = ["voyage", "algolia", "google_places", "google_maps_ios", "tour", "kakao", "ex", "tago", "cloudflare", "posthog"];

async function registered(extra = {}) {
  const made = makeEnv({ CLASSIFIER_ADMIN_TOKEN: ADMIN, ...extra });
  const owner = randomKey(), search = randomKey();
  await send(made.env, "/register", "POST", {}, owner);
  await send(made.env, "/register", "POST", { purpose: "search" }, search);
  return { ...made, owner, search };
}

// 8절 1
test("운영자 토큰이 없으면 401, 서버 토큰이 32자 미만이면 503이고 그때 Durable Object를 부르지 않는다", async () => {
  const { env, owner } = await registered();
  const known = new Set(env.USER_STATE.instances.keys());
  const counters = JSON.stringify([...env.USER_STATE.instances].filter(([name]) => name.startsWith("global:")).map(([name, o]) => [name, [...o.storage.map]]));
  assert.equal((await send(env, "/admin/api-usage")).status, 401);
  assert.equal((await send(env, "/admin/api-usage", "GET", undefined, "d".repeat(40))).status, 401);
  assert.equal((await send(env, "/admin/api-usage", "GET", undefined, owner)).status, 401, "앱 주인 키로는 못 연다");
  for (const token of [undefined, "short", "e".repeat(31)]) {
    const closed = makeEnv({ CLASSIFIER_ADMIN_TOKEN: token }).env;
    assert.equal((await send(closed, "/admin/api-usage", "GET", undefined, token ?? ADMIN)).status, 503);
    assert.equal(closed.USER_STATE.requests, 0);
  }
  // SEC1124A01: 틀린 토큰은 그 IP의 실패 잠금(`ip:` DO)에만 센다. 카운터(global:)·주인 DO는 건드리지 않는다.
  assert.deepEqual([...env.USER_STATE.instances.keys()].filter((name) => !known.has(name)).every((name) => name.startsWith("ip:")), true);
  assert.equal(JSON.stringify([...env.USER_STATE.instances].filter(([name]) => name.startsWith("global:")).map(([name, o]) => [name, [...o.storage.map]])), counters);
  assert.equal((await send(env, "/admin/api-usage", "POST", {}, ADMIN)).status, 405);
  assert.equal((await send(env, "/admin/api-usage", "GET", undefined, ADMIN)).status, 200);
});

// 8절 2
test("readDaily는 쓰지 않고 오늘 수를 돌려주며, 어제 값은 0이고, 모양 틀린 이름은 거절한다", async () => {
  const { env, clock } = makeEnv();
  const state = userState(env, "global:flights");
  await state.call("countDaily", { name: "flights", limit: 400, amount: 7, now: clock.now });
  const storage = env.USER_STATE.instance("global:flights").storage;
  const snapshot = JSON.stringify([...storage.map.entries()]);
  const day = Math.floor(clock.now / DAY);
  assert.deepEqual(await state.call("readDaily", { names: ["flights", "never-used"], now: clock.now }), { ok: true, day, counts: { flights: 7, "never-used": 0 } });
  assert.equal(JSON.stringify([...storage.map.entries()]), snapshot, "읽기는 아무것도 쓰지 않는다");
  assert.equal(storage.alarm, null);
  assert.deepEqual(await state.call("readDaily", { names: ["flights"], now: clock.now + DAY }), { ok: true, day: day + 1, counts: { flights: 0 } });
  assert.equal(JSON.stringify([...storage.map.entries()]), snapshot, "날짜가 넘어가도 지우지 않는다");
  for (const names of [["Flights"], ["a b"], ["../x"], ["count:flights"], [""], ["a".repeat(41)], [7], [], Array.from({ length: 21 }, (_, i) => `n${i}`), "flights", undefined]) {
    assert.deepEqual(await state.call("readDaily", { names, now: clock.now }), { ok: false, error: "bad_names" }, JSON.stringify(names));
  }
  // 읽은 뒤에도 한도는 그대로 센다.
  assert.equal((await state.call("countDaily", { name: "flights", limit: 8, now: clock.now })).ok, true);
  assert.equal((await state.call("countDaily", { name: "flights", limit: 8, now: clock.now })).ok, false);
});

// 8절 3·5·8
test("/admin/api-usage는 표의 모든 줄을 돌려주고, 값이 없는 줄은 unknown·unconnected·absent이며 where가 있다", async () => {
  const secrets = { KAKAO_REST_API_KEY: "kakao-secret-value", GOOGLE_PLACES_KEY: "google-secret-value", ALGOLIA_APP_ID: "TESTAPP123", ALGOLIA_SEARCH_KEY: "algolia-search-secret" };
  const { env, clock, owner } = await registered(secrets);
  await charge(env, clock, "algolia-search", 3);
  await charge(env, clock, "algolia-key", 2);
  await charge(env, clock, "flights", 12);
  const response = await send(env, "/admin/api-usage", "GET", undefined, ADMIN);
  assert.equal(response.status, 200);
  assert.equal(response.headers.get("cache-control"), "no-store");
  const raw = await response.text();
  const body = JSON.parse(raw);
  assert.deepEqual([body.format, body.version, body.day, body.fetchedAt], ["bokki-api-usage", 1, "2026-11-10", new Date(clock.now).toISOString()]);
  const ids = body.rows.map((row) => row.id);
  assert.deepEqual(ids, API_LIMITS.map((entry) => entry.id));
  for (const id of TEN) assert.ok(ids.includes(id), id);
  assert.ok(ids.includes("hotpepper"), "미연결 API도 줄이 있다");
  assert.equal(new Set(ids).size, ids.length);
  const by = Object.fromEntries(body.rows.map((row) => [row.id, row]));
  for (const row of body.rows) {
    assert.ok(typeof row.where === "string" && row.where.trim().length > 0, `${row.id} where`);
    assert.ok(["server", "device", "provider", "unconnected", "absent"].includes(row.source), row.id);
    assert.ok(["ok", "warn", "full", "unknown", "unconnected", "absent"].includes(row.status), row.id);
    assert.ok(row.configured === null || typeof row.configured === "boolean", `${row.id} configured`);
    if (row.used.today === null) assert.ok(["unknown", "unconnected", "absent"].includes(row.status), `${row.id} ${row.status}`);
    if (row.limit.today === null) assert.equal(row.percent, null, row.id);
  }
  assert.deepEqual([by.algolia.used.today, by.algolia.limit.today, by.algolia.remaining.today, by.algolia.percent, by.algolia.status, by.algolia.configured], [3, 5000, 4997, 0.0006, "ok", true]);
  assert.deepEqual(by.algolia.parts.map((part) => [part.label, part.used, part.limit]), [["Secured Key 발급", 2, 3000], ["검색(서버 프록시)", 3, 5000], ["기기 보고", null, null], ["월 검색·레코드·크레딧", null, null]]);
  assert.deepEqual([by.voyage.source, by.voyage.status, by.voyage.configured], ["absent", "absent", false], "D1이 없으면 아직 없음");
  assert.deepEqual([by.voyage.limit.today, by.voyage.limit.total], [VOYAGE_CAPS.dailyTokens, VOYAGE_CAPS.totalTokens]);
  assert.deepEqual([by.kakao.used.today, by.kakao.status, by.kakao.configured], [0, "ok", true]);
  assert.deepEqual([by.google_places.limit.today, by.google_places.configured], [30, true]);
  assert.deepEqual([by.tour.status, by.tour.configured, by.ex.status, by.tago.status], ["unconnected", false, "unconnected", "unconnected"], "키가 없는 API는 미연결");
  assert.deepEqual([by.hotpepper.source, by.hotpepper.status, by.hotpepper.used.today], ["unconnected", "unconnected", null]);
  assert.deepEqual([by.google_maps_ios.source, by.google_maps_ios.status, by.google_maps_ios.limit.today, by.google_maps_ios.configured], ["device", "unknown", null, null]);
  assert.deepEqual([by.posthog.source, by.posthog.status, by.posthog.badge, by.posthog.used.today], ["provider", "unknown", "잠금됨", null]);
  assert.deepEqual([by.cloudflare.limit.today, by.cloudflare.status], [80000, "ok"]);
  assert.deepEqual(by.cloudflare.parts.map((part) => part.label), ["D1 행 쓰기", "Workers 요청", "D1 읽기", "R2"]);
  // AI 공급자(Bedrock·Azure)는 이 표에 넣지 않는다(「AI 현황」 탭).
  assert.equal(ids.some((id) => /bedrock|azure|ai_/.test(id)), false);
  // 카운터 목록: 이름·날짜·수·한도.
  const flights = body.counters.find((counter) => counter.name === "flights");
  assert.deepEqual(flights, { name: "flights", day: Math.floor(clock.now / DAY), count: 12, limit: 400 });
  assert.deepEqual(body.counters.map((counter) => counter.name), COUNTERS.map((counter) => counter.name));
  assert.deepEqual(body.device, { day: null, reportedAt: null, devices: 0 });
  // 키 값·토큰·소유자 식별자가 없다.
  for (const secret of [...Object.values(secrets).filter((value) => value !== "TESTAPP123"), ADMIN, owner, "owner_hash", "PIN_PEPPER", env.PIN_PEPPER]) assert.equal(raw.includes(secret), false, secret);
});

// 8절 4
test("한도가 있는 줄만 percent가 계산되고 0.8에서 warn, 1.0에서 full이다", async () => {
  const { env, clock } = await registered({ KAKAO_REST_API_KEY: "k", EX_API_KEY: "e", KAKAO_DAILY: "10", GOOGLE_PLACES_KEY: "g" });
  const kakao = async () => (await usage(env)).rows.find((row) => row.id === "kakao");
  await charge(env, clock, "kakao", 7);
  assert.deepEqual((({ percent, status, remaining }) => [percent, status, remaining.today])(await kakao()), [0.7, "ok", 3]);
  await charge(env, clock, "kakao", 1);
  assert.deepEqual((({ percent, status }) => [percent, status])(await kakao()), [0.8, "warn"]);
  await charge(env, clock, "ai-places-kakao", 1); // 서버 AI 장소 검색도 같은 공급자 한도를 쓴다
  assert.deepEqual((({ used, status }) => [used.today, status])(await kakao()), [9, "warn"]);
  await charge(env, clock, "kakao", 1);
  assert.deepEqual((({ percent, status, remaining }) => [percent, status, remaining.today])(await kakao()), [1, "full", 0]);
  await charge(env, clock, "ex", 41);
  const body = await usage(env);
  const ex = body.rows.find((row) => row.id === "ex");
  assert.deepEqual([ex.used.today, ex.limit.today, ex.percent, ex.status, ex.remaining.today], [41, null, null, "unknown", null], "한도를 모르면 세기만 하고 비율은 없다");
  assert.equal(body.rows.find((row) => row.id === "google_places").percent, 0);
  // 다음 날에는 0부터.
  clock.now += DAY;
  assert.deepEqual((({ used, status }) => [used.today, status])(await kakao()), [0, "ok"]);
});

// 8절 6
test("POST /usage/report: 모르는 api·11개·음수·10억 초과·3일 전은 422, 같은 날 두 번은 행 하나에 마지막 값", async () => {
  const db = new FakeD1();
  const { env, clock, owner, search } = await registered({ RELAY_DB: db });
  const day = new Date(clock.now).toISOString().slice(0, 10);
  const yesterday = new Date(clock.now - DAY).toISOString().slice(0, 10);
  const report = (patch = {}, key = owner) => send(env, "/usage/report", "POST", { format: "bokki-usage-report", version: 1, day, items: [{ api: "algolia_search", count: 12 }, { api: "google_map_load", count: 3 }], ...patch }, key);
  const rows = () => db.db.prepare("SELECT day, api, count FROM device_usage_daily ORDER BY day, api").all().map((row) => ({ ...row }));
  for (const patch of [
    { items: [{ api: "kakao_search", count: 1 }] },
    { items: Array.from({ length: 11 }, () => ({ api: "algolia_search", count: 1 })) },
    { items: [] }, { items: "x" },
    { items: [{ api: "algolia_search", count: -1 }] }, { items: [{ api: "algolia_search", count: 1_000_000_001 }] },
    { items: [{ api: "algolia_search", count: 1.5 }] }, { items: [{ api: "algolia_search", count: "3" }] },
    { day: new Date(clock.now - 3 * DAY).toISOString().slice(0, 10) }, { day: new Date(clock.now + 2 * DAY).toISOString().slice(0, 10) }, { day: "2026-11-1" }, { day: 20261110 },
    { format: "other" }, { version: 2 },
  ]) assert.equal((await report(patch)).status, 422, JSON.stringify(patch).slice(0, 70));
  assert.deepEqual(rows(), []);
  assert.equal((await send(env, "/usage/report", "POST", { format: "bokki-usage-report", version: 1, day, items: [] })).status, 401);
  assert.equal((await report({}, search)).status, 403, "검색 키로는 못 올린다");

  const first = await report();
  assert.deepEqual([first.status, await first.text()], [204, ""]);
  assert.equal((await report({ items: [{ api: "algolia_search", count: 20 }] })).status, 204);
  assert.equal((await report({ day: yesterday, items: [{ api: "google_map_load", count: 1_000_000_000 }, { api: "google_map_load", count: 5 }] })).status, 204);
  assert.deepEqual(rows(), [{ day: yesterday, api: "google_map_load", count: 5 }, { day, api: "algolia_search", count: 20 }, { day, api: "google_map_load", count: 3 }]);
  // 표에는 숫자와 해시뿐이다. 주인 키 원문은 없다.
  const all = JSON.stringify(db.db.prepare("SELECT * FROM device_usage_daily").all());
  assert.equal(all.includes(owner), false);
  assert.match(db.db.prepare("SELECT owner_hash FROM device_usage_daily LIMIT 1").get().owner_hash, /^[0-9a-f]{64}$/);
  assert.deepEqual(db.db.prepare("PRAGMA table_info(device_usage_daily)").all().map((column) => column.name), ["owner_hash", "day", "api", "count", "updated_at"]);
  assert.deepEqual(DEVICE_APIS, ["algolia_search", "google_map_load"]);

  // 다른 기기도 보고하면 대시보드가 합계와 기기 수를 보인다.
  const other = randomKey();
  await send(env, "/register", "POST", {}, other);
  assert.equal((await report({ items: [{ api: "algolia_search", count: 5 }, { api: "google_map_load", count: 4 }] }, other)).status, 204);
  const body = await usage(env);
  assert.deepEqual(body.device, { day, reportedAt: new Date(clock.now).toISOString(), devices: 2 });
  const by = Object.fromEntries(body.rows.map((row) => [row.id, row]));
  assert.deepEqual([by.google_maps_ios.used.today, by.google_maps_ios.status, by.google_maps_ios.percent], [7, "unknown", null], "기기 보고 수는 보이지만 한도를 모르면 비율은 없다");
  assert.deepEqual(by.algolia.parts.find((part) => part.label === "기기 보고"), { label: "기기 보고", source: "device", used: 25, limit: null, devices: 2, reportedAt: new Date(clock.now).toISOString() });
  assert.equal(JSON.stringify(body).includes("owner_hash"), false);
  // 35일이 지난 내 줄은 다음 보고 때 치운다.
  clock.now += 40 * DAY;
  const later = new Date(clock.now).toISOString().slice(0, 10);
  assert.equal((await send(env, "/usage/report", "POST", { format: "bokki-usage-report", version: 1, day: later, items: [{ api: "algolia_search", count: 1 }] }, owner)).status, 204);
  assert.deepEqual(db.db.prepare("SELECT COUNT(*) AS n FROM device_usage_daily WHERE day < ?").get(later).n, 2, "남의 옛 줄은 그 사람이 보고할 때 치운다");
});

// 8절 7
test("D1이 없거나 표가 없어도 200으로 서버 카운터만 돌려준다", async () => {
  const bare = await registered({ KAKAO_REST_API_KEY: "k" });
  await charge(bare.env, bare.clock, "kakao", 4);
  const none = await send(bare.env, "/admin/api-usage", "GET", undefined, ADMIN);
  assert.equal(none.status, 200);
  const body = await none.json();
  assert.equal(body.rows.find((row) => row.id === "kakao").used.today, 4);
  assert.deepEqual(body.device, { day: null, reportedAt: null, devices: 0 });
  assert.equal((await send(bare.env, "/usage/report", "POST", { format: "bokki-usage-report", version: 1, day: body.day, items: [{ api: "algolia_search", count: 1 }] }, bare.owner)).status, 503);

  const db = new FakeD1();
  db.db.exec("DROP TABLE voyage_usage; DROP TABLE device_usage_daily;");
  const broken = await registered({ RELAY_DB: db, VOYAGE_API_KEY: "fake-voyage-key" });
  await charge(broken.env, broken.clock, "writes", 9);
  const response = await send(broken.env, "/admin/api-usage", "GET", undefined, ADMIN);
  assert.equal(response.status, 200);
  const partial = await response.json();
  const by = Object.fromEntries(partial.rows.map((row) => [row.id, row]));
  assert.deepEqual([by.voyage.status, by.voyage.used.today, by.voyage.configured], ["absent", null, true]);
  assert.ok(by.cloudflare.used.today >= 9);
  assert.equal(partial.rows.length, API_LIMITS.length);

  // 표가 있으면 Voyage 줄은 D1 합계를 보인다. 키가 없으면 미연결.
  const full = new FakeD1();
  full.db.prepare("INSERT INTO voyage_usage(day, model, kind, tokens, requests) VALUES(?,?,?,?,?)").run("2026-11-10", "voyage-4-lite", "embed", 900_000, 4);
  full.db.prepare("INSERT INTO voyage_usage(day, model, kind, tokens, requests) VALUES(?,?,?,?,?)").run("2026-11-01", "voyage-4-lite", "embed", 100_000, 2);
  const live = await registered({ RELAY_DB: full, VOYAGE_API_KEY: "fake-voyage-key" });
  const voyage = (await usage(live.env)).rows.find((row) => row.id === "voyage");
  assert.deepEqual([voyage.source, voyage.used.today, voyage.used.total, voyage.percent, voyage.status, voyage.remaining.today, voyage.remaining.total], ["server", 900_000, 1_000_000, 0.9, "warn", 100_000, 149_000_000]);
  const off = await registered({ RELAY_DB: new FakeD1() });
  assert.equal((await usage(off.env)).rows.find((row) => row.id === "voyage").status, "unconnected");
});

// 8절 9
test("새 카운터는 상류를 부르기 전에 차감되고, 검증에서 걸린 요청·키 없는 요청·캐시 적중은 세지 않는다", async () => {
  const seen = [];
  let env;
  const fetcher = async (target, init) => {
    const url = new URL(String(target));
    const name = counterFor(url);
    seen.push(`${name}:${await count(env, name)}`);
    if (url.hostname === "places.googleapis.com" && init?.method === "POST") return new Response(JSON.stringify({ places: [{ photos: [{ name: "places/fake-place/photos/fake-photo" }] }] }), { status: 200 });
    if (url.hostname === "places.googleapis.com") return new Response(JSON.stringify({ photoUri: "https://example.com/photo.jpg" }), { status: 200 });
    if (url.hostname === "data.ex.co.kr") return new Response(JSON.stringify({ code: "SUCCESS", count: 1, list: [{ unitCode: "901", unitName: "가짜북", routeName: "가짜선", routeNo: "999", xValue: "20.1", yValue: "10.1" }] }), { status: 200 });
    if (url.pathname.startsWith("/B551011/")) return new Response(JSON.stringify({ response: { body: { items: { item: [{ firstimage: "https://example.com/tour.jpg" }] } } } }), { status: 200 });
    return new Response(JSON.stringify({ documents: [], response: { body: { items: { item: [] } } } }), { status: 200 });
  };
  const made = await registered({ KAKAO_REST_API_KEY: "k", GOOGLE_PLACES_KEY: "g", TOUR_API_KEY: "t", TAGO_SERVICE_KEY: "s", EX_API_KEY: "e", EX_PREFIX_UNITS: [], GOOGLE_PLACES_DAILY: "3" });
  env = made.env;
  env.FETCH = fetcher;
  const key = made.search;
  const get = (path) => send(env, path, "GET", undefined, key);

  assert.equal((await get("/kakao/keyword?query=cafe")).status, 200);
  assert.deepEqual(seen, ["kakao:1"], "상류가 불릴 때 이미 1이 차감돼 있다");
  assert.equal((await get("/kakao/keyword?query=")).status, 400);
  assert.equal(await count(env, "kakao"), 1, "검증에서 걸린 요청은 세지 않는다");
  assert.equal((await get("/kakao/image?query=cafe")).status, 200);
  await send(env, "/kakao/directions", "POST", { origin: { lat: 10, lng: 20 }, destination: { lat: 10.1, lng: 20.1 } }, key); // 가짜 상류는 길을 주지 않지만 호출은 센다
  assert.equal(await count(env, "kakao"), 3);

  // 구글 Places: 장소 하나에 호출 두 번, 호출마다 1.
  seen.length = 0;
  assert.equal((await get("/photo/search?source=google&query=cafe")).status, 200);
  assert.deepEqual(seen, ["google-places:1", "google-places:2"]);
  // 하루 수(여기서는 3)가 다 되면 상류를 더 부르지 않고 429.
  const capped = await get("/photo/search?source=google&query=cafe");
  assert.equal(capped.status, 429);
  assert.equal((await capped.json()).error, "google_places_daily_limit");
  assert.deepEqual(seen, ["google-places:1", "google-places:2", "google-places:3"], "세 번째 호출까지만 상류에 간다");
  assert.equal(await count(env, "google-places"), 3);

  // TourAPI·TAGO: 세기만 하는 TAGO도 호출마다 1.
  seen.length = 0;
  assert.equal((await get("/photo/search?source=tour&query=cafe")).status, 200);
  assert.equal((await get("/tago/routes?cityCode=1&nodeId=ABC1")).status, 200);
  assert.equal((await get("/seoul/routes?arsId=00001")).status, 200);
  assert.equal((await get("/tago/routes?cityCode=x&nodeId=ABC1")).status, 400);
  assert.deepEqual(seen, ["tour:1", "tago:1", "tago:2"]);
  // 세지 않는 출처(Unsplash 등)는 카운터를 만들지 않는다.
  assert.equal((await get("/photo/search?source=unsplash&query=cafe")).status, 503);
  assert.equal(counterFor("https://api.unsplash.com/search/photos"), null);

  // 고속도로: 캐시가 맞으면 상류를 부르지 않아 세지 않는다.
  const cache = new Map();
  const original = globalThis.caches;
  globalThis.caches = { default: { async match(k) { const body = cache.get(String(k)); return body === undefined ? undefined : new Response(body); }, async put(k, response) { cache.set(String(k), await response.text()); } } };
  try {
    assert.equal((await get("/ex/units")).status, 200);
    const afterFirst = await count(env, "ex");
    assert.ok(afterFirst >= 1);
    assert.equal((await get("/ex/units")).status, 200);
    assert.equal(await count(env, "ex"), afterFirst, "캐시 적중은 늘지 않는다");
  } finally {
    globalThis.caches = original;
  }
  // 키가 없는 서버에서는 상류를 부르지 않으므로 세지 않는다.
  const bare = await registered();
  bare.env.FETCH = fetcher;
  assert.equal((await send(bare.env, "/kakao/keyword?query=cafe", "GET", undefined, bare.search)).status, 503);
  assert.equal(await stored(bare.env, "kakao"), undefined);
});

test("한도 표는 한 곳: 코드의 기본값과 같은 숫자이고, env로만 바뀐다", () => {
  assert.equal(counterDefault("writes"), LIMITS.globalKvWritesPerDay);
  assert.equal(counterDefault("ai-places-kakao"), COMMAND_LIMITS.kakaoGlobalDaily);
  assert.deepEqual([VOYAGE_DEFAULTS.dailyTokenCap, VOYAGE_DEFAULTS.totalTokenCap, VOYAGE_DEFAULTS.rpm, VOYAGE_DEFAULTS.tpm], [VOYAGE_CAPS.dailyTokens, VOYAGE_CAPS.totalTokens, VOYAGE_CAPS.rpm, VOYAGE_CAPS.tpm]);
  assert.deepEqual([counterLimit({}, "google-places"), counterLimit({ GOOGLE_PLACES_DAILY: "60" }, "google-places"), counterLimit({ GOOGLE_PLACES_DAILY: "-1" }, "google-places")], [30, 60, 30]);
  assert.deepEqual([counterLimit({}, "ex"), counterLimit({ EX_DAILY: "900" }, "ex"), counterLimit({}, "tago"), counterLimit({}, "nope")], [null, 900, null, null]);
  assert.deepEqual([counterFor("https://dapi.kakao.com/v2/local/search/keyword.json"), counterFor("https://apis-navi.kakaomobility.com/v1/directions"), counterFor("https://apis.data.go.kr/1613000/x"), counterFor("https://apis.data.go.kr/B551011/y"), counterFor("https://apis.data.go.kr/B551177/z"), counterFor("not a url")],
    ["kakao", "kakao", "tago", "tour", null, null]);
  // 모르는 한도는 null이고, 줄마다 확인하는 곳이 있다. 키 값 같은 것은 표에 없다.
  for (const entry of API_LIMITS) {
    assert.ok(entry.where && entry.note && entry.label && entry.provider && entry.unit, entry.id);
    for (const field of ["today", "month", "total"]) assert.ok(entry[field] === null || (Number.isInteger(entry[field]) && entry[field] > 0), `${entry.id}.${field}`);
  }
  assert.deepEqual(API_LIMITS.filter((entry) => entry.today === null).map((entry) => entry.id), ["mongodb_atlas", "google_maps_ios", "ex", "tago", "posthog"], "Atlas M0는 요청/일 쿼터가 없다(API1124B01)");
});

// CRD1128A02(G2): Voyage 줄은 모델마다 누적과 상한을 보이고, 상태는 가장 찬 모델을 따른다.
test("Voyage 모델별 누적: 줄의 누적은 임베딩 모델, 리랭크만 80%를 넘어도 warn", async () => {
  const db = new FakeD1();
  const insert = db.db.prepare("INSERT INTO voyage_usage(day, model, kind, tokens, requests) VALUES(?,?,?,?,?)");
  insert.run("2026-11-01", "voyage-4-lite", "embed", 1_000_000, 2);
  insert.run("2026-11-01", "rerank-3-lite", "rerank", 130_000_000, 3);
  const { env } = await registered({ RELAY_DB: db, VOYAGE_API_KEY: "fake-voyage-key" });
  const voyage = (await usage(env)).rows.find((row) => row.id === "voyage");
  assert.deepEqual([voyage.used.total, voyage.status], [1_000_000, "warn"]);
  assert.deepEqual(voyage.parts.map((part) => [part.label, part.used, part.limit]), [["voyage-4-lite 누적", 1_000_000, 150_000_000], ["rerank-3-lite 누적", 130_000_000, 150_000_000]]);
});

// CRD1128A02(G5): 구글 Places는 하드 캡이라 수를 세지 못하면 상류를 부르지 않는다. 다른 카운터는 전처럼 부른다.
test("카운터 저장이 실패하면 구글 Places는 503으로 막고 상류를 부르지 않는다. 카카오는 그대로 부른다", async () => {
  const { env, search } = await registered({ KAKAO_REST_API_KEY: "k", GOOGLE_PLACES_KEY: "g" });
  const hosts = [];
  env.FETCH = async (target) => { hosts.push(new URL(String(target)).hostname); return new Response(JSON.stringify({ documents: [] }), { status: 200 }); };
  const real = env.USER_STATE;
  env.USER_STATE = {
    idFromName: (name) => (name === "global:google-places" || name === "global:kakao" ? { broken: true } : real.idFromName(name)),
    get: (id) => (id?.broken ? { fetch: async () => { throw new Error("storage down"); }, call: async () => { throw new Error("storage down"); } } : real.get(id)),
  };
  const google = await send(env, "/photo/search?source=google&query=cafe", "GET", undefined, search);
  assert.equal(google.status, 503);
  assert.deepEqual(await google.json(), { error: "google_places_counter_unavailable" });
  assert.deepEqual(hosts, []);
  assert.equal((await send(env, "/kakao/keyword?query=cafe", "GET", undefined, search)).status, 200);
  assert.deepEqual(hosts, ["dapi.kakao.com"]);
});
