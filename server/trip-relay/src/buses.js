// 고속·시외버스 시각표 중계(TRN1120A01 D-7). `/trains/schedule`과 같은 모양(최상위 source·updatedAt·available, 행 departureTime·arrivalTime·durationMinutes).
// - 고속: 국토교통부(TAGO) 고속버스정보(data.go.kr 15098522)
// - 시외: 국토교통부(TAGO) 시외버스정보(data.go.kr 15098541) — 공식 설명대로 **당일 배차만** 준다. 다른 날은 상류를 부르지 않고
//   `available:false`·`note:"intercity_today_only"`(실패가 아니라 정상 상태, D-7-4).
// - 시외 터미널 목록에는 부천·김포·광명·안산·동서울이 없다(2026-11-20 실측). 그 출발 시외는 다른 소스가 필요하고 이번에는 붙이지 않는다 —
//   상류에 터미널이 없으면 200 + `resolved:false` + 빈 후보로 답한다(앱은 예약 알림의 시각으로 카드를 만든다).
// 키는 Worker 비밀값 TAGO_SERVICE_KEY 하나이고 새 시크릿을 만들지 않는다. 오퍼레이션·칸 이름은 추정이라 `SOURCES`·`FIELD`에만 둔다
// (`scripts/rides-probe.mjs`로 확인한 뒤 고친다).
import { json } from "./http.js";
import { budget, cached, clockOf, duration, fareOf, fetchTago, keep, kstToday, methodOnlyGet, normalizeName, pick, respond, tooMany, upstreamFailed, validDate } from "./ride-common.js";

const CACHE_ORIGIN = "https://buses-cache.invalid";
const TERMINAL_TTL = 86_400;
const TTL = { express: 1_800, intercity: 600 };
const MAX_BUSES = 400;
const MAX_CANDIDATES = 8;
const TERMINAL_ID = /^NA[A-Z0-9]{4,10}$/;

export const SOURCES = {
  express: { base: "https://apis.data.go.kr/1613000/ExpBusInfoService/", schedule: "getStrtpntAlocFndExpbusInfo", terminals: "getExpBusTrminlList" },
  intercity: { base: "https://apis.data.go.kr/1613000/SuburbsBusInfoService/", schedule: "getStrtpntAlocFndSuberbsBusInfo", terminals: "getSuberbsBusTrminlList" },
};

export const FIELD = {
  terminalId: ["terminalid", "trminlid"],
  terminalName: ["terminalnm", "trminlnm", "terminalname"],
  cityCode: ["citycode"],
  cityName: ["cityname"],
  origin: ["depplacenm", "depplacename"],
  destination: ["arrplacenm", "arrplacename"],
  departure: ["depplandtime", "deptime"],
  arrival: ["arrplandtime", "arrtime"],
  fare: ["charge", "fare", "adultcharge"],
  grade: ["gradenm", "busgradenm", "gradename"],
  routeId: ["routeid"],
};

// 여행 장소명(도시 이름) → 터미널 검색어. 공개 상호·지명만 둔다 — 대표님이 직접 추가·수정한다.
// 「부천」 같은 별칭은 고속버스·앱 검색용으로만 의미가 있다(시외 목록에는 부천이 없다).
export const TERMINAL_ALIASES = {
  서울: "서울경부", 센트럴시티: "센트럴", 서울경부: "서울경부", 부산: "부산", 사상: "사상", 광주: "광주", 유스퀘어: "광주",
  대구: "동대구", 동대구: "동대구", 인천: "인천", 부천: "부천", 대전: "대전복합", 청주: "청주", 수원: "수원", 전주: "전주", 포항: "포항",
};

function query(request) {
  const q = new URL(request.url).searchParams;
  const from = (q.get("from") ?? "").trim();
  const to = (q.get("to") ?? "").trim();
  const date = (q.get("date") ?? "").trim();
  const type = (q.get("type") ?? "express").trim();
  if (!from || !to || from.length > 30 || to.length > 30 || !validDate(date) || (type !== "express" && type !== "intercity")) return null;
  return { from, to, date, type };
}

// 이름으로 터미널 목록(하루 캐시).
async function terminals(env, type, name, fetcher, cache, charge) {
  const term = TERMINAL_ALIASES[normalizeName(name)] ?? TERMINAL_ALIASES[name] ?? name;
  const cacheKey = `${CACHE_ORIGIN}/terminals?type=${type}&q=${encodeURIComponent(term)}`;
  const hit = await cached(cache, cacheKey);
  if (hit) return { list: hit.list };
  const source = SOURCES[type];
  const got = await fetchTago(fetcher, source.base, source.terminals, { terminalNm: term, numOfRows: "100", pageNo: "1" }, env.TAGO_SERVICE_KEY, charge);
  if (got?.limited || !got) return got;
  const list = got.rows
    .map((row) => ({ id: pick(row, FIELD.terminalId), name: pick(row, FIELD.terminalName), cityCode: pick(row, FIELD.cityCode) || null, cityName: pick(row, FIELD.cityName) || null }))
    .filter((t) => t.id && t.name);
  await keep(cache, cacheKey, { list }, TERMINAL_TTL);
  return { list, term };
}

// ① 정확 ② 정규화 ③ 별칭 ④ 부분 포함. 여럿이면 고르지 않고 후보(최대 8)로 돌려준다(D-7-3-4).
export function resolveTerminal(name, list, type) {
  const exact = list.filter((t) => t.name === name);
  if (exact.length === 1) return { terminal: exact[0] };
  const key = normalizeName(name);
  const normal = list.filter((t) => normalizeName(t.name) === key);
  if (normal.length === 1) return { terminal: normal[0] };
  const alias = TERMINAL_ALIASES[key];
  if (alias) {
    const hit = list.filter((t) => normalizeName(t.name) === normalizeName(alias));
    if (hit.length === 1) return { terminal: hit[0] };
  }
  const partial = list.filter((t) => normalizeName(t.name).includes(key) || (alias && normalizeName(t.name).includes(normalizeName(alias))));
  if (partial.length === 1) return { terminal: partial[0] };
  const pool = normal.length > 1 ? normal : partial.length ? partial : list;
  return { candidates: pool.slice(0, MAX_CANDIDATES).map((t) => ({ id: t.id, name: t.name, type, cityCode: t.cityCode, cityName: t.cityName })) };
}

export function normalizeBus(row, type, from, to) {
  const departureTime = clockOf(pick(row, FIELD.departure));
  if (!departureTime) return null;
  const arrivalTime = clockOf(pick(row, FIELD.arrival)) || null;
  const origin = pick(row, FIELD.origin) || from.name, destination = pick(row, FIELD.destination) || to.name;
  const grade = pick(row, FIELD.grade) || null;
  return {
    type, serviceNumber: `${departureTime} ${origin}→${destination}`, serviceName: grade,
    origin, destination, originId: from.id, destinationId: to.id,
    departureTime, arrivalTime, ...duration(departureTime, arrivalTime),
    fare: fareOf(pick(row, FIELD.fare)), fareCurrency: "KRW", grade, routeId: pick(row, FIELD.routeId) || null,
  };
}

export const missingKey = () => json({ error: "bus_key_missing", message: "bus API key is not set on the relay" }, 503);

// `charge()`는 상류를 한 번 부를 때마다 하루 예산(`BUS_DAILY_CALLS`, 기본 300)에서 1을 센다.
export async function busesSchedule(request, env, fetcher = fetch, cache = globalThis.caches?.default, charge = async () => ({ ok: true })) {
  const refused = methodOnlyGet(request);
  if (refused) return refused;
  const q = query(request);
  if (!q) return json({ error: "bad_query" }, 400);
  if (!env.TAGO_SERVICE_KEY) return missingKey();
  const now = env.NOW?.() ?? Date.now();
  const updatedAt = new Date(now).toISOString();
  const shape = { source: "tago", updatedAt, type: q.type, viewDate: q.date };
  // 시외는 당일만: 다른 날은 상류를 부르지 않는다.
  if (q.type === "intercity" && q.date !== kstToday(now)) {
    return respond({ ...shape, available: false, resolved: true, note: "intercity_today_only", buses: [] }, "buses");
  }
  const resolve = async (name) => {
    if (TERMINAL_ID.test(name)) return { terminal: { id: name, name } };
    const got = await terminals(env, q.type, name, fetcher, cache, charge);
    if (got?.limited || !got) return got ?? null;
    return resolveTerminal(name, got.list, q.type);
  };
  const from = await resolve(q.from);
  if (from?.limited) return tooMany("bus_daily_limit", from.limited);
  if (!from) return upstreamFailed();
  const to = await resolve(q.to);
  if (to?.limited) return tooMany("bus_daily_limit", to.limited);
  if (!to) return upstreamFailed();
  if (!from.terminal || !to.terminal) {
    return respond({ ...shape, available: true, resolved: false, candidates: { from: from.candidates ?? [], to: to.candidates ?? [] }, buses: [] }, "buses");
  }
  const terminalsShape = { from: { id: from.terminal.id, name: from.terminal.name }, to: { id: to.terminal.id, name: to.terminal.name } };
  const cacheKey = `${CACHE_ORIGIN}/schedule?type=${q.type}&from=${from.terminal.id}&to=${to.terminal.id}&date=${q.date}`;
  const hit = await cached(cache, cacheKey);
  if (hit) return respond({ ...shape, updatedAt: hit.updatedAt, available: true, resolved: true, terminals: terminalsShape, buses: hit.buses }, "buses");
  const source = SOURCES[q.type];
  const got = await fetchTago(fetcher, source.base, source.schedule,
    { depTerminalId: from.terminal.id, arrTerminalId: to.terminal.id, depPlandTime: q.date.replace(/-/g, ""), numOfRows: "300", pageNo: "1" }, env.TAGO_SERVICE_KEY, charge);
  if (got?.limited) return tooMany("bus_daily_limit", got.limited);
  if (!got) return upstreamFailed();
  const seen = new Set(), buses = [];
  for (const row of got.rows) {
    const item = normalizeBus(row, q.type, from.terminal, to.terminal);
    if (!item || seen.has(`${item.departureTime}|${item.grade}`)) continue;
    seen.add(`${item.departureTime}|${item.grade}`);
    buses.push(item);
  }
  buses.sort((a, b) => (a.departureTime < b.departureTime ? -1 : a.departureTime > b.departureTime ? 1 : 0));
  const kept = buses.slice(0, MAX_BUSES);
  await keep(cache, cacheKey, { updatedAt, buses: kept }, TTL[q.type]);
  return respond({ ...shape, available: true, resolved: true, terminals: terminalsShape, buses: kept }, "buses");
}

export const busDailyBudget = (env) => budget(env, "BUS_DAILY_CALLS");
