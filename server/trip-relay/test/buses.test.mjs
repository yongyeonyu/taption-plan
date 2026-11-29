import assert from "node:assert/strict";
import test from "node:test";
import { busesSchedule, resolveTerminal } from "../src/buses.js";
import { trainsSchedule } from "../src/trains.js";

// TRN1120A01 D-7-7: 고속·시외버스 시각표 중계. 상류 응답은 전부 가짜 값(익명 터미널 ID)이다.
const NOW = Date.UTC(2026, 10, 20, 3, 0); // 2026-11-20 12:00 KST
const TODAY = "2026-11-20";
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

const TERMINALS = {
  서울경부: [{ terminalId: "NAEK010", terminalNm: "서울경부" }],
  부산: [{ terminalId: "NAEK300", terminalNm: "부산" }, { terminalId: "NAEK301", terminalNm: "부산사상" }, { terminalId: "NAEK302", terminalNm: "부산해운대" }],
  부천: [{ terminalId: "NAI0671801", terminalNm: "부천" }],
  인천: [{ terminalId: "NAI3214401", terminalNm: "인천" }],
};
const EXPRESS = [
  { depPlaceNm: "서울경부", arrPlaceNm: "부산", depPlandTime: 202611210700, arrPlandTime: 202611211110, charge: 23800, gradeNm: "우등", routeId: "NAEK010-NAEK300-01" },
  { depPlaceNm: "서울경부", arrPlaceNm: "부산", depPlandTime: 202611212300, arrPlandTime: 202611220310, charge: "요금문의", gradeNm: "심야우등", routeId: "NAEK010-NAEK300-02" },
];

function upstream({ schedule = () => ok(envelope(EXPRESS)), terminals = (name) => ok(envelope(TERMINALS[name] ?? [])) } = {}) {
  const calls = [];
  const fetcher = async (url) => {
    calls.push(url);
    assert.equal(url.searchParams.get("serviceKey"), "tago-secret");
    if (url.pathname.endsWith("/getExpBusTrminlList") || url.pathname.endsWith("/getSuberbsBusTrminlList")) return terminals(url.searchParams.get("terminalNm"), url);
    if (url.pathname.endsWith("/getStrtpntAlocFndExpbusInfo") || url.pathname.endsWith("/getStrtpntAlocFndSuberbsBusInfo")) return schedule(url);
    throw new Error(`unexpected ${url}`);
  };
  return { fetcher, calls, count: (suffix) => calls.filter((u) => u.pathname.endsWith(suffix)).length };
}

test("1 Seoul Gyeongbu to Busan express: query goes upstream and rows map", async () => {
  const { fetcher, calls } = upstream({ terminals: (name) => ok(envelope(name === "부산" ? [TERMINALS.부산[0]] : TERMINALS[name] ?? [])) });
  const response = await busesSchedule(get("/buses/schedule?from=서울경부&to=부산&date=2026-11-21"), env, fetcher, memoryCache());
  assert.equal(response.status, 200);
  const body = await response.json();
  assert.equal(body.type, "express");
  assert.equal(body.resolved, true);
  assert.deepEqual(body.terminals, { from: { id: "NAEK010", name: "서울경부" }, to: { id: "NAEK300", name: "부산" } });
  assert.deepEqual(body.buses[0], {
    type: "express", serviceNumber: "07:00 서울경부→부산", serviceName: "우등", origin: "서울경부", destination: "부산", originId: "NAEK010", destinationId: "NAEK300",
    departureTime: "07:00", arrivalTime: "11:10", durationMinutes: 250, dayOffset: 0, fare: 23800, fareCurrency: "KRW", grade: "우등", routeId: "NAEK010-NAEK300-01",
  });
  const schedule = calls.find((u) => u.pathname.endsWith("/getStrtpntAlocFndExpbusInfo"));
  assert.ok(schedule.href.startsWith("https://apis.data.go.kr/1613000/ExpBusInfoService/"));
  assert.equal(schedule.searchParams.get("depTerminalId"), "NAEK010");
  assert.equal(schedule.searchParams.get("arrTerminalId"), "NAEK300");
  assert.equal(schedule.searchParams.get("depPlandTime"), "20261121");
});

test("2 Bucheon to Incheon intercity today goes to the intercity service", async () => {
  const { fetcher, calls } = upstream({ schedule: () => ok(envelope([{ depPlaceNm: "부천", arrPlaceNm: "인천", depPlandTime: 202611201330, arrPlandTime: 202611201410, charge: 3000, gradeNm: "일반" }])) });
  const body = await (await busesSchedule(get(`/buses/schedule?from=부천&to=인천&date=${TODAY}&type=intercity`), env, fetcher, memoryCache())).json();
  assert.equal(body.buses[0].type, "intercity");
  assert.equal(body.buses[0].durationMinutes, 40);
  assert.ok(calls.some((u) => u.href.startsWith("https://apis.data.go.kr/1613000/SuburbsBusInfoService/getStrtpntAlocFndSuberbsBusInfo")));
});

test("3 intercity on another day does not call upstream", async () => {
  const { fetcher, calls } = upstream();
  const body = await (await busesSchedule(get("/buses/schedule?from=부천&to=인천&date=2026-11-21&type=intercity"), env, fetcher, memoryCache())).json();
  assert.deepEqual(body, { source: "tago", updatedAt: new Date(NOW).toISOString(), type: "intercity", viewDate: "2026-11-21", available: false, resolved: true, note: "intercity_today_only", buses: [] });
  assert.equal(calls.length, 0);
});

test("4 ambiguous and unknown terminals are 200 with candidates", async () => {
  const { fetcher } = upstream();
  const many = await busesSchedule(get("/buses/schedule?from=서울경부&to=부산&date=2026-11-21"), env, fetcher, memoryCache());
  assert.equal(many.status, 200);
  const body = await many.json();
  // 「부산」은 정확히 맞는 이름이 하나라 고른다 — 후보는 이름이 정말 겹칠 때만.
  assert.equal(body.resolved, true);
  const list = [{ id: "A", name: "부산사상" }, { id: "B", name: "부산해운대" }, { id: "C", name: "서부산" }];
  const pick = resolveTerminal("부산", list, "express");
  assert.equal(pick.candidates.length, 3);
  assert.ok(pick.candidates.length <= 8);
  const none = await (await busesSchedule(get("/buses/schedule?from=없는이름&to=부산&date=2026-11-21"), env, fetcher, memoryCache())).json();
  assert.equal(none.resolved, false);
  assert.deepEqual(none.candidates.from, []);
  assert.deepEqual(none.buses, []);
});

test("5 fare and grade mapping", async () => {
  const { fetcher } = upstream({ terminals: (name) => ok(envelope(name === "부산" ? [TERMINALS.부산[0]] : TERMINALS[name] ?? [])) });
  const body = await (await busesSchedule(get("/buses/schedule?from=서울경부&to=부산&date=2026-11-21"), env, fetcher, memoryCache())).json();
  assert.equal(body.buses[0].fare, 23800);
  assert.equal(body.buses[0].fareCurrency, "KRW");
  assert.equal(body.buses[1].serviceName, "심야우등");
  assert.equal(body.buses[1].grade, "심야우등");
  assert.equal(body.buses[1].fare, null, "a non-number fare is null");
  assert.equal(body.buses[1].dayOffset, 1);
});

test("6 upstream failure, timeout, daily limit, missing key", async () => {
  const failing = upstream({ schedule: () => new Response("SERVICE_KEY tago-secret", { status: 500 }) });
  const failed = await busesSchedule(get("/buses/schedule?from=NAEK010&to=NAEK300&date=2026-11-21"), env, failing.fetcher, memoryCache());
  assert.equal(failed.status, 502);
  assert.deepEqual(await failed.json(), { error: "upstream_failed" });
  const timeout = upstream({ schedule: () => { throw new Error("timeout"); } });
  assert.equal((await busesSchedule(get("/buses/schedule?from=NAEK010&to=NAEK300&date=2026-11-21"), env, timeout.fetcher, memoryCache())).status, 502);
  const limitedUp = upstream();
  const limited = await busesSchedule(get("/buses/schedule?from=NAEK010&to=NAEK300&date=2026-11-21"), env, limitedUp.fetcher, memoryCache(), async () => ({ ok: false, retryAfter: 60 }));
  assert.equal(limited.status, 429);
  assert.equal((await limited.json()).error, "bus_daily_limit");
  assert.equal(limited.headers.get("retry-after"), "60");
  assert.equal(limitedUp.calls.length, 0);
  const missing = await busesSchedule(get("/buses/schedule?from=NAEK010&to=NAEK300&date=2026-11-21"), { NOW: env.NOW }, limitedUp.fetcher, memoryCache());
  assert.equal(missing.status, 503);
  assert.equal((await missing.json()).error, "bus_key_missing");
  assert.equal((await busesSchedule(get("/buses/schedule?from=NAEK010&to=NAEK300&date=2026-11-21&type=train"), env, limitedUp.fetcher)).status, 400);
});

test("7 response shape matches /trains/schedule", async () => {
  const bus = await (await busesSchedule(get("/buses/schedule?from=NAEK010&to=NAEK300&date=2026-11-21"), env, upstream().fetcher, memoryCache())).json();
  const trainFetcher = async (url) => {
    if (url.pathname.endsWith("/getCtyCodeList")) return ok(envelope([{ citycode: "11" }]));
    if (url.pathname.endsWith("/getCtyAcctoTrainSttnList")) return ok(envelope([{ nodeid: "NAT010000", nodename: "서울" }, { nodeid: "NAT014445", nodename: "부산" }]));
    return ok(envelope([{ trainno: "101", traingradename: "KTX", depplandtime: 20261121080000, arrplandtime: 20261121103900 }]));
  };
  const train = await (await trainsSchedule(get("/trains/schedule?from=서울&to=부산&date=2026-11-21"), env, trainFetcher, memoryCache())).json();
  for (const key of ["source", "updatedAt", "available", "viewDate", "resolved"]) {
    assert.ok(key in bus && key in train, key);
  }
  for (const key of ["departureTime", "arrivalTime", "durationMinutes", "dayOffset", "serviceNumber", "fare", "fareCurrency"]) {
    assert.ok(key in bus.buses[0] && key in train.trains[0], key);
  }
});

test("8 only TAGO_SERVICE_KEY is needed", async () => {
  const only = { TAGO_SERVICE_KEY: "tago-secret", NOW: env.NOW };
  assert.equal((await busesSchedule(get("/buses/schedule?from=NAEK010&to=NAEK300&date=2026-11-21"), only, upstream().fetcher, memoryCache())).status, 200);
  assert.equal((await busesSchedule(get("/buses/schedule?from=NAEK010&to=NAEK300&date=2026-11-21"), { BUS_API_KEY: "x", NOW: env.NOW }, upstream().fetcher, memoryCache())).status, 503);
});

test("9 terminal list is cached for a day", async () => {
  const cache = memoryCache();
  const first = upstream({ terminals: (name) => ok(envelope(name === "부산" ? [TERMINALS.부산[0]] : TERMINALS[name] ?? [])) });
  await busesSchedule(get("/buses/schedule?from=서울경부&to=부산&date=2026-11-21"), env, first.fetcher, cache);
  const terminalCalls = first.count("/getExpBusTrminlList");
  assert.equal(terminalCalls, 2);
  await busesSchedule(get("/buses/schedule?from=서울경부&to=부산&date=2026-11-22"), env, first.fetcher, cache);
  assert.equal(first.count("/getExpBusTrminlList"), terminalCalls, "no new terminal calls");
  assert.ok([...cache.map.keys()].some((k) => k.startsWith("https://buses-cache.invalid/terminals?type=express&q=")));
});

test("10 XML from upstream is read the same way", async () => {
  const xml = `<?xml version="1.0"?><response><header><resultCode>00</resultCode></header><body><items>
    <item><depPlaceNm>서울경부</depPlaceNm><arrPlaceNm>부산</arrPlaceNm><depPlandTime>202611210700</depPlandTime><arrPlandTime>202611211110</arrPlandTime><charge>23800</charge><gradeNm>우등</gradeNm></item>
  </items><totalCount>1</totalCount></body></response>`;
  const { fetcher } = upstream({ schedule: () => ok(xml) });
  const response = await busesSchedule(get("/buses/schedule?from=NAEK010&to=NAEK300&date=2026-11-21"), env, fetcher, memoryCache());
  assert.equal(response.status, 200);
  const body = await response.json();
  assert.equal(body.buses[0].departureTime, "07:00");
  assert.equal(body.buses[0].fare, 23800);
});
