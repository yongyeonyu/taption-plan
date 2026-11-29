// 기차·고속/시외버스 시각표 중계(TRN1120A01 D-2·D-7)가 함께 쓰는 것. 공공데이터포털(TAGO) 응답 봉투 풀기, JSON이 아니면 XML로 읽기,
// 한국 날짜, 시각·소요 계산, 캐시. 키는 Worker 비밀값 TAGO_SERVICE_KEY 하나이고 응답·오류·로그에 넣지 않는다.
import { json } from "./http.js";
import { unwrap } from "./flights.js";

export const USER_AGENT = "Mozilla/5.0 (compatible; TaptionTripRelay/1.0)";
// 앱이 받는 응답 상한(FlightLookup.maximumBytes와 같은 값).
export const MAX_BYTES = 600_000;
export const DEFAULT_DAILY_CALLS = 300;
const DATE = /^(\d{4})-(\d{2})-(\d{2})$/;
const DAY_MS = 86_400_000;

export function validDate(text) {
  const match = DATE.exec(text ?? "");
  if (!match) return false;
  const date = new Date(Date.UTC(Number(match[1]), Number(match[2]) - 1, Number(match[3])));
  return date.getUTCFullYear() === Number(match[1]) && date.getUTCMonth() === Number(match[2]) - 1 && date.getUTCDate() === Number(match[3]);
}

// 한국(Asia/Seoul, 서머타임 없음) 오늘 `YYYY-MM-DD`. 기기 시간대와 무관하다(D-7-4-3).
export function kstToday(now) {
  return new Date(Math.floor((now + 9 * 3_600_000) / DAY_MS) * DAY_MS).toISOString().slice(0, 10);
}

// `202611210700`·`20261121070000`·`0700`·`07:00` → `07:00`. 읽지 못하면 "".
export function clockOf(value) {
  const digits = String(value ?? "").replace(/\D/g, "");
  const hm = digits.length >= 12 ? digits.slice(8, 12) : digits.length === 4 || digits.length === 3 ? digits.padStart(4, "0") : "";
  if (!hm) return "";
  const hour = Number(hm.slice(0, 2)), minute = Number(hm.slice(2, 4));
  return hour <= 23 && minute <= 59 ? `${hm.slice(0, 2)}:${hm.slice(2, 4)}` : "";
}

// 도착−출발(분, 자정을 넘기면 +1440)과 다음 날 표시.
export function duration(departure, arrival) {
  if (!departure || !arrival) return { durationMinutes: null, dayOffset: 0 };
  const toMinutes = (text) => Number(text.slice(0, 2)) * 60 + Number(text.slice(3, 5));
  let minutes = toMinutes(arrival) - toMinutes(departure);
  const dayOffset = minutes < 0 ? 1 : 0;
  if (minutes < 0) minutes += 1440;
  return { durationMinutes: minutes, dayOffset };
}

// 숫자 요금만. 숫자가 아니면 null(문자열을 그대로 넣지 않는다).
export function fareOf(value) {
  const text = String(value ?? "").replace(/[,\s원]/g, "");
  if (!/^\d{1,7}$/.test(text)) return null;
  const number = Number(text);
  return number > 0 ? number : null;
}

export function pick(row, names) {
  if (!row || typeof row !== "object") return "";
  const lower = Object.fromEntries(Object.entries(row).map(([k, v]) => [k.toLowerCase(), v]));
  for (const name of names) {
    const value = lower[name];
    if (value !== undefined && value !== null && String(value).trim() !== "") return String(value).trim();
  }
  return "";
}

// 아주 작은 XML 읽기: <item>…</item> 안의 <칸>값</칸>만. 상류가 `_type=json`을 무시하고 XML을 줄 때(D-7-7-10).
export function parseXml(text) {
  const code = /<resultCode>\s*([^<]*)<\/resultCode>/.exec(text)?.[1]?.trim();
  if (code && code !== "00" && code !== "0000") return null;
  const rows = [];
  for (const [, inner] of text.matchAll(/<item>([\s\S]*?)<\/item>/g)) {
    const row = {};
    for (const [, name, value] of inner.matchAll(/<([A-Za-z0-9_]+)>([^<]*)<\/\1>/g)) row[name] = decode(value);
    rows.push(row);
  }
  const total = Number(/<totalCount>\s*(\d+)\s*<\/totalCount>/.exec(text)?.[1] ?? rows.length);
  return { rows, total };
}

function decode(value) {
  return value.replace(/&lt;/g, "<").replace(/&gt;/g, ">").replace(/&quot;/g, "\"").replace(/&#39;/g, "'").replace(/&amp;/g, "&").trim();
}

// TAGO 한 번 부르기. 부르기 전에 하루 예산을 센다. 실패·예외의 원문은 돌려주거나 던지지 않는다.
export async function fetchTago(fetcher, base, operation, params, key, charge) {
  const spent = await charge();
  if (!spent.ok) return { limited: spent };
  const target = new URL(base + operation);
  for (const [name, value] of Object.entries(params)) target.searchParams.set(name, value);
  target.searchParams.set("_type", "json");
  target.searchParams.set("serviceKey", key);
  let upstream, body;
  try { upstream = await fetcher(target, { headers: { "user-agent": USER_AGENT, accept: "application/json" } }); } catch { return null; }
  if (!upstream.ok) return null;
  try { body = await upstream.text(); } catch { return null; }
  const trimmed = body.trim();
  if (trimmed.startsWith("<")) return parseXml(trimmed);
  try { return unwrap(JSON.parse(trimmed)); } catch { return null; }
}

export async function cached(cache, key) {
  if (!cache) return null;
  try {
    const hit = await cache.match(key);
    return hit ? await hit.json() : null;
  } catch { return null; }
}

export async function keep(cache, key, body, ttl) {
  if (!cache) return;
  const copy = new Response(JSON.stringify(body), { headers: { "content-type": "application/json; charset=utf-8", "cache-control": `max-age=${ttl}` } });
  try { await cache.put(key, copy); } catch { /* 캐시가 없어도 응답은 준다 */ }
}

export function budget(env, name) {
  const configured = Number(env[name]);
  return Number.isInteger(configured) && configured > 0 ? configured : DEFAULT_DAILY_CALLS;
}

export const upstreamFailed = () => json({ error: "upstream_failed" }, 502);
export const methodOnlyGet = (request) => (request.method === "GET" ? null : json({ error: "method_not_allowed" }, 405));
export const tooMany = (error, limited) => json({ error, retryAfter: limited.retryAfter ?? 3600 }, 429, { "retry-after": String(limited.retryAfter ?? 3600) });

// 상한을 넘기면 행을 줄여 600KB 안으로.
export function respond(body, listName) {
  const size = (value) => new TextEncoder().encode(value).length;
  let text = JSON.stringify(body);
  while (size(text) > MAX_BYTES && body[listName].length > 0) {
    body[listName] = body[listName].slice(0, Math.floor(body[listName].length * 0.8));
    text = JSON.stringify(body);
  }
  return new Response(text, { status: 200, headers: { "content-type": "application/json; charset=utf-8", "cache-control": "private, max-age=60" } });
}

// 이름을 비교하기 좋게: 공백·「역」「터미널」「버스」「종합」 제거.
export function normalizeName(text) {
  return String(text ?? "").replace(/\s+/g, "").replace(/(종합)?(고속|시외)?(버스)?터미널$/, "").replace(/역$/, "").replace(/\(.*?\)/g, "").toLowerCase();
}
