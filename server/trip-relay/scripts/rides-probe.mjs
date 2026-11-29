// TRN1120A01 D-7-1: TAGO 기차·고속/시외버스 오퍼레이션 경로와 응답 칸 이름을 확인한다. 대표가 한 번 돌린다(배포 전 확인용).
//
//   TAGO_SERVICE_KEY=<키> node scripts/rides-probe.mjs train cities
//   TAGO_SERVICE_KEY=<키> node scripts/rides-probe.mjs express terminals 서울경부
//   TAGO_SERVICE_KEY=<키> node scripts/rides-probe.mjs intercity terminals 원주
//
// - 결과 코드로 경로를 가린다: 12(NO_OPENAPI_SERVICE_ERROR)면 오퍼레이션 이름이 틀렸고, 30·20은 경로는 맞고 키·승인 문제다.
// - 키는 환경 변수로만 받고 출력하지 않는다. 값은 보이지 않고 칸 이름·줄 수·바이트만 적는다. 다르면 `SOURCES`·`FIELD`만 고친다.
import { FIELD as TRAIN_FIELD, SOURCES as TRAIN } from "../src/trains.js";
import { FIELD as BUS_FIELD, SOURCES as BUS } from "../src/buses.js";

const [kind, what = "terminals", term = ""] = process.argv.slice(2);
const table = { train: { source: TRAIN.tago, field: TRAIN_FIELD, ops: { cities: TRAIN.tago.cities, stations: TRAIN.tago.stations, schedule: TRAIN.tago.schedule } },
  express: { source: BUS.express, field: BUS_FIELD, ops: { terminals: BUS.express.terminals, schedule: BUS.express.schedule } },
  intercity: { source: BUS.intercity, field: BUS_FIELD, ops: { terminals: BUS.intercity.terminals, schedule: BUS.intercity.schedule } } }[kind];
if (!table || !table.ops[what]) {
  console.error("사용: node scripts/rides-probe.mjs <train|express|intercity> <cities|stations|terminals|schedule> [검색어]");
  process.exit(2);
}
const key = process.env.TAGO_SERVICE_KEY;
if (!key) {
  console.error("환경 변수 TAGO_SERVICE_KEY가 없습니다.");
  process.exit(2);
}
const target = new URL(table.source.base + table.ops[what]);
const params = { pageNo: "1", numOfRows: "3", _type: "json" };
if (what === "terminals" && term) params.terminalNm = term;
if (what === "stations") params.cityCode = term || "11";
for (const [k, v] of Object.entries(params)) target.searchParams.set(k, v);
console.log(`요청: ${target.origin}${target.pathname}?${[...target.searchParams.keys()].join("&")}  (serviceKey는 붙이되 출력하지 않음)`);
target.searchParams.set("serviceKey", key);
let response;
try {
  response = await fetch(target, { headers: { "user-agent": "Mozilla/5.0 (compatible; TaptionTripRelay/1.0)", accept: "application/json" } });
} catch {
  console.error("연결 실패");
  process.exit(1);
}
const text = await response.text();
console.log(`HTTP ${response.status} · ${new TextEncoder().encode(text).length} bytes`);
const code = /<returnReasonCode>(\d+)<\/returnReasonCode>/.exec(text)?.[1] ?? /"resultCode"\s*:\s*"(\d+)"/.exec(text)?.[1];
console.log(`결과 코드: ${code ?? "없음"}${code === "12" ? " — 오퍼레이션 이름이 틀렸습니다" : ""}`);
let rows = [];
try {
  const items = JSON.parse(text)?.response?.body?.items;
  rows = Array.isArray(items?.item) ? items.item : items?.item ? [items.item] : [];
} catch { /* XML이거나 오류 글 */ }
const names = new Set(rows.flatMap((row) => Object.keys(row).map((k) => k.toLowerCase())));
console.log(`줄 수: ${rows.length} · 칸: ${[...names].sort().join(", ") || "(없음)"}`);
for (const [field, candidates] of Object.entries(table.field)) {
  const hit = candidates.find((c) => names.has(c));
  if (rows.length) console.log(`  ${field}: ${hit ?? "없음 — FIELD 후보를 고칠 것"}`);
}
