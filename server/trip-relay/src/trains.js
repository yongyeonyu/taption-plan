// 기차 시각표 중계(TRN1120A01 D-2). 출발역·도착역·날짜 → 편 목록. `/flights/schedule`과 같은 계약 모양이다.
// - 주: 국토교통부(TAGO) 열차정보(data.go.kr 15098552) — 출/도착지 기반 열차 목록·도시코드·도시별 역 목록
// - 보조: 한국철도공사 열차운행정보(data.go.kr 15125762) — 2026-11-20~12-16 제공기관 쪽 데이터 공백이라 TAGO가 실패할 때만 부른다
// 키는 둘 다 Worker 비밀값 TAGO_SERVICE_KEY(공공데이터포털 공통 인증키)이고 새 시크릿을 만들지 않는다.
// 받는 것은 역 이름·역 ID·날짜·열차번호 같은 공개 값뿐이고, 예약번호·이름·좌석은 받지도 저장하지도 않는다.
//
// 오퍼레이션 이름과 응답 칸 이름은 포털 상세 화면 기준의 추정이라 `SOURCES`·`FIELD`에만 둔다. 키로 `scripts/rides-probe.mjs`를
// 돌려 실제 이름이 다르면 이 두 표만 고친다(항공 `flights.js`와 같은 방식).
import { json } from "./http.js";
import { budget, cached, clockOf, duration, fareOf, fetchTago, keep, kstToday, methodOnlyGet, normalizeName, pick, respond, tooMany, upstreamFailed, validDate } from "./ride-common.js";

const CACHE_ORIGIN = "https://trains-cache.invalid";
const SCHEDULE_TTL = 1_800;
const STATION_TTL = 86_400;
const MAX_TRAINS = 400;
const MAX_CANDIDATES = 8;
const STATION_ID = /^NAT[0-9A-Z]{6}$/;
const TRAIN_NUMBER = /^\d{1,5}$/;

export const SOURCES = {
  tago: { base: "https://apis.data.go.kr/1613000/TrainInfoService/", schedule: "getStrtpntAlocFndTrainInfo", cities: "getCtyCodeList", stations: "getCtyAcctoTrainSttnList" },
  korail: { base: "https://apis.data.go.kr/B551457/run/v2/", schedule: "plans" },
};

export const FIELD = {
  trainNumber: ["trainno", "trn_no", "trainnumber"],
  trainType: ["traingradename", "trn_clsf_nm", "traintype"],
  origin: ["depplacename", "dptre_stn_nm", "depstationname"],
  destination: ["arrplacename", "arvl_stn_nm", "arrstationname"],
  departure: ["depplandtime", "trn_plan_dptre_dt", "deptime"],
  arrival: ["arrplandtime", "trn_plan_arvl_dt", "arrtime"],
  fare: ["adultcharge", "charge", "fare"],
  stationId: ["nodeid", "stn_cd"],
  stationName: ["nodename", "stn_nm"],
  cityCode: ["citycode"],
  cityName: ["cityname"],
};

// 앱 장소명(「서울역」「부산」)과 역 목록 이름이 다를 때. 공개 역 이름만 둔다 — 대표님이 직접 늘리고 고친다.
export const STATION_ALIASES = { 광주: "광주송정", 여수: "여수엑스포", 경주: "신경주", 천안: "천안아산", 울산: "울산(통도사)", 대구: "동대구" };

function query(request) {
  const q = new URL(request.url).searchParams;
  const from = (q.get("from") ?? "").trim();
  const to = (q.get("to") ?? "").trim();
  const date = (q.get("date") ?? "").trim();
  const train = (q.get("train") ?? "").replace(/\D/g, "");
  if (!from || !to || from.length > 30 || to.length > 30 || !validDate(date)) return null;
  if (q.get("train") && !TRAIN_NUMBER.test(train)) return null;
  return { from, to, date, train };
}

// 역 목록(도시마다 한 번씩, 하루 캐시). 실패하면 null.
async function stations(env, fetcher, cache, charge) {
  const cacheKey = `${CACHE_ORIGIN}/stations`;
  const hit = await cached(cache, cacheKey);
  if (hit) return { list: hit.list };
  const source = SOURCES.tago;
  const cities = await fetchTago(fetcher, source.base, source.cities, { numOfRows: "100", pageNo: "1" }, env.TAGO_SERVICE_KEY, charge);
  if (cities?.limited) return cities;
  if (!cities) return null;
  const list = [];
  for (const city of cities.rows) {
    const cityCode = pick(city, FIELD.cityCode);
    if (!cityCode) continue;
    const got = await fetchTago(fetcher, source.base, source.stations, { cityCode, numOfRows: "200", pageNo: "1" }, env.TAGO_SERVICE_KEY, charge);
    if (got?.limited) return got;
    if (!got) return null;
    for (const row of got.rows) {
      const id = pick(row, FIELD.stationId), name = pick(row, FIELD.stationName);
      if (id && name) list.push({ id, name, cityCode, cityName: pick(city, FIELD.cityName) || null });
    }
  }
  await keep(cache, cacheKey, { list }, STATION_TTL);
  return { list };
}

// 이름 → 역. ① ID 꼴 ② 정확 ③ 정규화 ④ 별칭 ⑤ 부분 포함. 하나면 그 역, 여럿이면 후보, 없으면 빈 후보.
export function resolveStation(name, list) {
  if (STATION_ID.test(name)) return { station: list.find((s) => s.id === name) ?? { id: name, name } };
  const exact = list.filter((s) => s.name === name);
  if (exact.length === 1) return { station: exact[0] };
  const key = normalizeName(name);
  const normal = list.filter((s) => normalizeName(s.name) === key);
  if (normal.length === 1) return { station: normal[0] };
  const alias = STATION_ALIASES[key];
  if (alias) {
    const hit = list.filter((s) => s.name === alias || normalizeName(s.name) === normalizeName(alias));
    if (hit.length === 1) return { station: hit[0] };
  }
  const partial = list.filter((s) => normalizeName(s.name).includes(key));
  if (partial.length === 1) return { station: partial[0] };
  const pool = normal.length > 1 ? normal : partial;
  return { candidates: pool.slice(0, MAX_CANDIDATES).map(({ id, name: n, cityCode, cityName }) => ({ id, name: n, type: "train", cityCode, cityName })) };
}

export function normalizeTrain(row) {
  const number = pick(row, FIELD.trainNumber).replace(/\D/g, "").replace(/^0+(?=\d)/, "");
  const departureTime = clockOf(pick(row, FIELD.departure));
  if (!number || !departureTime) return null;
  const arrivalTime = clockOf(pick(row, FIELD.arrival)) || null;
  const trainType = pick(row, FIELD.trainType) || null;
  return {
    trainNumber: number, trainType, serviceNumber: trainType ? `${trainType} ${number}` : number,
    origin: pick(row, FIELD.origin) || null, destination: pick(row, FIELD.destination) || null,
    departureTime, arrivalTime, ...duration(departureTime, arrivalTime), fare: fareOf(pick(row, FIELD.fare)), fareCurrency: "KRW",
  };
}

export const missingKey = () => json({ error: "train_key_missing", message: "train API key is not set on the relay" }, 503);

// `charge()`는 상류를 한 번 부를 때마다 하루 예산(`TRAIN_DAILY_CALLS`, 기본 300)에서 1을 센다. 캐시가 맞으면 부르지 않는다.
export async function trainsSchedule(request, env, fetcher = fetch, cache = globalThis.caches?.default, charge = async () => ({ ok: true })) {
  const refused = methodOnlyGet(request);
  if (refused) return refused;
  const q = query(request);
  if (!q) return json({ error: "bad_query" }, 400);
  if (!env.TAGO_SERVICE_KEY) return missingKey();
  const now = env.NOW?.() ?? Date.now();
  const updatedAt = new Date(now).toISOString();
  const known = await stations(env, fetcher, cache, charge);
  if (known?.limited) return tooMany("train_daily_limit", known.limited);
  if (!known) return upstreamFailed();
  const from = resolveStation(q.from, known.list), to = resolveStation(q.to, known.list);
  const shape = { source: "tago", updatedAt, viewDate: q.date, today: kstToday(now) };
  if (!from.station || !to.station) {
    return respond({ ...shape, available: true, resolved: false, candidates: { from: from.candidates ?? [], to: to.candidates ?? [] }, trains: [] }, "trains");
  }
  const stationsShape = { from: { id: from.station.id, name: from.station.name }, to: { id: to.station.id, name: to.station.name } };
  const cacheKey = `${CACHE_ORIGIN}/schedule?from=${from.station.id}&to=${to.station.id}&date=${q.date}`;
  const filter = (list) => list.filter((t) => !q.train || t.trainNumber === q.train.replace(/^0+(?=\d)/, "")).slice(0, MAX_TRAINS);
  const hit = await cached(cache, cacheKey);
  if (hit) return respond({ ...shape, source: hit.source, updatedAt: hit.updatedAt, available: true, resolved: true, stations: stationsShape, trains: filter(hit.trains) }, "trains");

  let source = "tago";
  let got = await fetchTago(fetcher, SOURCES.tago.base, SOURCES.tago.schedule,
    { depPlaceId: from.station.id, arrPlaceId: to.station.id, depPlandTime: q.date.replace(/-/g, ""), numOfRows: "300", pageNo: "1" }, env.TAGO_SERVICE_KEY, charge);
  if (got?.limited) return tooMany("train_daily_limit", got.limited);
  if (!got) {
    // 보조 소스. 역 이름으로 골라낸다(코레일은 역 코드 체계가 다르다).
    source = "korail";
    got = await fetchTago(fetcher, SOURCES.korail.base, SOURCES.korail.schedule, { run_ymd: q.date.replace(/-/g, ""), numOfRows: "1000", pageNo: "1" }, env.TAGO_SERVICE_KEY, charge);
    if (got?.limited) return tooMany("train_daily_limit", got.limited);
    if (!got) return upstreamFailed();
    const want = [normalizeName(from.station.name), normalizeName(to.station.name)];
    got = { rows: got.rows.filter((r) => normalizeName(pick(r, FIELD.origin)) === want[0] && normalizeName(pick(r, FIELD.destination)) === want[1]) };
  }
  const seen = new Set(), trains = [];
  for (const row of got.rows) {
    const item = normalizeTrain(row);
    if (!item || seen.has(`${item.trainNumber}|${item.departureTime}`)) continue;
    seen.add(`${item.trainNumber}|${item.departureTime}`);
    trains.push(item);
  }
  trains.sort((a, b) => (a.departureTime < b.departureTime ? -1 : a.departureTime > b.departureTime ? 1 : 0));
  await keep(cache, cacheKey, { source, updatedAt, trains }, SCHEDULE_TTL);
  return respond({ ...shape, source, available: true, resolved: true, stations: stationsShape, trains: filter(trains) }, "trains");
}

export const trainDailyBudget = (env) => budget(env, "TRAIN_DAILY_CALLS");
