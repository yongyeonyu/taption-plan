import assert from "node:assert/strict";
import test from "node:test";
import { normalizeTrain, resolveStation, trainsSchedule } from "../src/trains.js";
import { clockOf, duration, kstToday, parseXml } from "../src/ride-common.js";

// TRN1120A01 D-2·D-8: 기차 시각표 중계. 상류 응답은 전부 가짜 값(익명 열차번호·역 ID)이다.
const NOW = Date.UTC(2026, 10, 20, 3, 0); // 2026-11-20 12:00 KST
const env = { TAGO_SERVICE_KEY: "tago-secret", NOW: () => NOW };
const get = (path) => new Request(`https://relay.example.com${path}`);
const envelope = (items) => ({ response: { header: { resultCode: "00" }, body: { items: { item: items }, totalCount: items.length } } });
const ok = (body) => new Response(typeof body === "string" ? body : JSON.stringify(body), { status: 200 });

function memoryCache() {
  const map = new Map();
  return {
    map,
    async match(key) { const body = map.get(key); return body === undefined ? undefined : new Response(body); },
    async put(key, response) { map.set(key, await response.text()); },
  };
}

const STATIONS = {
  "11": [{ nodeid: "NAT010000", nodename: "서울" }, { nodeid: "NAT010032", nodename: "용산" }],
  "21": [{ nodeid: "NAT014445", nodename: "부산" }],
};
const TRAINS = [
  { trainno: "101", traingradename: "KTX", depplacename: "서울", arrplacename: "부산", depplandtime: 20261121080000, arrplandtime: 20261121103900, adultcharge: 59800 },
  { trainno: "0105", traingradename: "KTX", depplacename: "서울", arrplacename: "부산", depplandtime: 20261121070000, arrplandtime: 20261121093500, adultcharge: "59,800" },
  { trainno: "1201", traingradename: "무궁화호", depplacename: "서울", arrplacename: "부산", depplandtime: 20261121235000, arrplandtime: 20261122002000, adultcharge: "-" },
];

// 상류 가짜: 역 목록·열차 목록을 돌려주고 부른 횟수를 센다.
function upstream({ schedule = () => ok(envelope(TRAINS)), korail } = {}) {
  const calls = [];
  const fetcher = async (url) => {
    calls.push(url);
    assert.equal(url.searchParams.get("serviceKey"), "tago-secret");
    if (url.pathname.endsWith("/getCtyCodeList")) return ok(envelope([{ citycode: "11", cityname: "서울" }, { citycode: "21", cityname: "부산" }]));
    if (url.pathname.endsWith("/getCtyAcctoTrainSttnList")) return ok(envelope(STATIONS[url.searchParams.get("cityCode")] ?? []));
    if (url.pathname.endsWith("/getStrtpntAlocFndTrainInfo")) return schedule(url);
    if (url.pathname.endsWith("/plans")) return korail ? korail(url) : new Response("", { status: 500 });
    throw new Error(`unexpected ${url}`);
  };
  return { fetcher, calls };
}

test("helpers: clock, duration across midnight, KST today and XML", () => {
  assert.equal(clockOf(20261121235000), "23:50");
  assert.equal(clockOf("0700"), "07:00");
  assert.equal(clockOf("2460"), "");
  assert.deepEqual(duration("23:50", "00:20"), { durationMinutes: 30, dayOffset: 1 });
  assert.deepEqual(duration("08:00", "10:39"), { durationMinutes: 159, dayOffset: 0 });
  assert.equal(kstToday(Date.UTC(2026, 10, 20, 15, 30)), "2026-11-21", "00:30 KST is already the next day");
  const xml = parseXml("<response><header><resultCode>00</resultCode></header><body><items><item><trainno>101</trainno><depplacename>서울</depplacename></item></items><totalCount>1</totalCount></body></response>");
  assert.deepEqual(xml, { rows: [{ trainno: "101", depplacename: "서울" }], total: 1 });
});

test("Seoul to Busan returns trains with number, times and minutes", async () => {
  const { fetcher, calls } = upstream();
  const response = await trainsSchedule(get("/trains/schedule?from=서울&to=부산&date=2026-11-21"), env, fetcher, memoryCache());
  assert.equal(response.status, 200);
  const body = await response.json();
  assert.equal(body.source, "tago");
  assert.equal(body.resolved, true);
  assert.deepEqual(body.stations, { from: { id: "NAT010000", name: "서울" }, to: { id: "NAT014445", name: "부산" } });
  assert.deepEqual(body.trains.map((t) => t.trainNumber), ["105", "101", "1201"], "sorted by departure");
  assert.deepEqual(body.trains[1], {
    trainNumber: "101", trainType: "KTX", serviceNumber: "KTX 101", origin: "서울", destination: "부산",
    departureTime: "08:00", arrivalTime: "10:39", durationMinutes: 159, dayOffset: 0, fare: 59800, fareCurrency: "KRW",
  });
  assert.equal(body.trains[2].durationMinutes, 30, "23:50→00:20 is 30 minutes");
  assert.equal(body.trains[2].dayOffset, 1);
  assert.equal(body.trains[2].fare, null, "a non-number fare is null");
  const schedule = calls.find((u) => u.pathname.endsWith("/getStrtpntAlocFndTrainInfo"));
  assert.equal(schedule.searchParams.get("depPlaceId"), "NAT010000");
  assert.equal(schedule.searchParams.get("arrPlaceId"), "NAT014445");
  assert.equal(schedule.searchParams.get("depPlandTime"), "20261121");
  assert.equal(response.headers.get("cache-control"), "private, max-age=60");
});

test("a train number from the notice filters one train", async () => {
  const { fetcher } = upstream();
  const body = await (await trainsSchedule(get("/trains/schedule?from=서울역&to=부산&date=2026-11-21&train=101"), env, fetcher, memoryCache())).json();
  assert.deepEqual(body.trains.map((t) => t.serviceNumber), ["KTX 101"]);
  assert.equal((await trainsSchedule(get("/trains/schedule?from=서울&to=부산&date=2026-11-21&train=KTX"), env, fetcher, memoryCache())).status, 400);
});

test("TAGO failing falls back to Korail by station names", async () => {
  const { fetcher } = upstream({
    schedule: () => new Response("", { status: 500 }),
    korail: () => ok(envelope([
      { trn_no: "00101", trn_clsf_nm: "KTX", dptre_stn_nm: "서울", arvl_stn_nm: "부산", trn_plan_dptre_dt: "202611210800", trn_plan_arvl_dt: "202611211039" },
      { trn_no: "00301", trn_clsf_nm: "KTX", dptre_stn_nm: "용산", arvl_stn_nm: "목포", trn_plan_dptre_dt: "202611210900", trn_plan_arvl_dt: "202611211200" },
    ])),
  });
  const body = await (await trainsSchedule(get("/trains/schedule?from=서울&to=부산&date=2026-11-21"), env, fetcher, memoryCache())).json();
  assert.equal(body.source, "korail");
  assert.deepEqual(body.trains.map((t) => [t.trainNumber, t.departureTime]), [["101", "08:00"]]);
  const both = upstream({ schedule: () => new Response("", { status: 500 }) });
  const failed = await trainsSchedule(get("/trains/schedule?from=서울&to=부산&date=2026-11-21"), env, both.fetcher, memoryCache());
  assert.equal(failed.status, 502);
  assert.deepEqual(await failed.json(), { error: "upstream_failed" }, "no upstream text or key");
});

test("no key, bad query, daily limit", async () => {
  const { fetcher, calls } = upstream();
  const missing = await trainsSchedule(get("/trains/schedule?from=서울&to=부산&date=2026-11-21"), { NOW: env.NOW }, fetcher, memoryCache());
  assert.equal(missing.status, 503);
  assert.equal((await missing.json()).error, "train_key_missing");
  assert.equal((await trainsSchedule(get("/trains/schedule?from=서울&to=부산&date=2026-11-31"), env, fetcher, memoryCache())).status, 400);
  assert.equal((await trainsSchedule(new Request("https://relay.example.com/trains/schedule?from=a&to=b&date=2026-11-21", { method: "POST" }), env, fetcher)).status, 405);
  const limited = await trainsSchedule(get("/trains/schedule?from=서울&to=부산&date=2026-11-21"), env, fetcher, memoryCache(), async () => ({ ok: false, retryAfter: 120 }));
  assert.equal(limited.status, 429);
  assert.equal((await limited.json()).error, "train_daily_limit");
  assert.equal(limited.headers.get("retry-after"), "120");
  assert.equal(calls.length, 0, "the limit is counted before calling upstream");
});

test("a 30 minute cache hit does not call upstream again", async () => {
  const cache = memoryCache();
  const { fetcher, calls } = upstream();
  await trainsSchedule(get("/trains/schedule?from=서울&to=부산&date=2026-11-21"), env, fetcher, cache);
  const before = calls.length;
  const again = await (await trainsSchedule(get("/trains/schedule?from=서울&to=부산&date=2026-11-21"), env, fetcher, cache)).json();
  assert.equal(calls.length, before);
  assert.equal(again.trains.length, 3);
  const key = [...cache.map.keys()].find((k) => k.includes("/schedule?"));
  assert.ok(key.includes("from=NAT010000&to=NAT014445&date=2026-11-21"));
});

test("ambiguous or unknown station names come back as candidates, not errors", () => {
  const list = [{ id: "NAT1", name: "광주" }, { id: "NAT2", name: "광주송정" }, { id: "NAT3", name: "서광주" }, { id: "NAT4", name: "부산" }];
  assert.equal(resolveStation("부산역", list).station.id, "NAT4");
  assert.equal(resolveStation("광주", list).station.id, "NAT1", "an exact name wins");
  assert.equal(resolveStation("NAT9", list).candidates?.length, 0);
  assert.deepEqual(resolveStation("없는이름", list).candidates, []);
  const many = resolveStation("광", list);
  assert.equal(many.candidates.length, 3);
});

test("the response stays under 600KB on a big route", async () => {
  const rows = Array.from({ length: 400 }, (_, i) => ({ trainno: String(1000 + i), traingradename: "무궁화호".repeat(60), depplacename: "서울".repeat(60), arrplacename: "부산".repeat(60),
    depplandtime: 20261121000000 + i * 100, arrplandtime: 20261121230000, adultcharge: 10000 }));
  const { fetcher } = upstream({ schedule: () => ok(envelope(rows)) });
  const response = await trainsSchedule(get("/trains/schedule?from=서울&to=부산&date=2026-11-21"), env, fetcher, memoryCache());
  const text = await response.text();
  const bytes = new TextEncoder().encode(text).length;
  assert.ok(bytes <= 600_000, `${bytes}`);
  assert.ok(JSON.parse(text).trains.length > 0);
});

test("normalizeTrain drops rows without a number or departure", () => {
  assert.equal(normalizeTrain({ trainno: "", depplandtime: 20261121080000 }), null);
  assert.equal(normalizeTrain({ trainno: "101" }), null);
});
