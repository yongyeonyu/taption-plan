// API1124A01: 외부 API 사용량을 세고(상류를 부를 때마다) 운영 콘솔에 읽어 준다.
//   GET  /admin/api-usage  운영자 토큰(CLASSIFIER_ADMIN_TOKEN). 읽기만 한다. 한도 표(api-limits.js) + 오늘 수 + 상태.
//   POST /usage/report     주인 키. 기기에서만 일어나는 수(Algolia 검색·구글 지도 로드)와 AI 라우팅 수(QTA1124A01)를 숫자만 하루치로 보고한다.
// - 응답에 키·토큰·사용자 식별자는 넣지 않는다. 키가 서버에 있는지는 `configured` 불리언뿐이다.
// - 모르는 한도는 null로 둔다(추측 없음). D1이 없거나 표가 없으면 그 값만 null이고 나머지는 그대로 준다.
// - Durable Object 읽기는 이 운영자 길에서만 한다. 요청 경로에는 「상류를 실제로 부를 때 1씩」만 더한다(캐시 적중은 세지 않는다).
import { DAY_MS } from "./time-units.js";
import { ROUTE_CODES } from "./ai-core.js";
import { API_LIMITS, COUNTERS, DEVICE_APIS, counterFailsClosed, counterFor, counterLimit, counterResetZone } from "./api-limits.js";
import { sameText, sha256Hex } from "./crypto.js";
import { json, tooMany } from "./http.js";
import { chargeWrites, userState } from "./state.js";
import { openSearchStore } from "./search-store.js";
import { VOYAGE_DEFAULTS, readUsage, usageDay, voyageConfig } from "./voyage.js";

const NO_LIMIT = Number.MAX_SAFE_INTEGER; // 한도를 모르는 카운터는 막지 않고 세기만 한다

// MARK: 세기

/**
 * 상류 주소를 보고 맞는 서버 전체 카운터(`global:<이름>`)에서 1을 뺀 뒤 부르는 fetch.
 * 한도가 다 되면 상류를 부르지 않고 던지며 `meter.over`에 남긴다. 세는 일 자체가 실패하면 세지 않고 그냥 부르되,
 * `failClosed` 카운터(구글 Places)는 부르지 않고 `meter.blocked`에 남긴다.
 */
export function meteredFetch(ctx) {
  const base = ctx.env.FETCH ?? fetch;
  const meter = { over: null, blocked: null };
  meter.fetch = async (target, init) => {
    const name = counterFor(target instanceof Request ? target.url : target);
    if (name) {
      let counted = { ok: true };
      try {
        counted = await userState(ctx.env, "global:" + name).call("countDaily", { name, limit: counterLimit(ctx.env, name) ?? NO_LIMIT, now: ctx.now });
      } catch {
        if (counterFailsClosed(name)) {
          meter.blocked = name;
          throw new Error("counter_unavailable");
        }
      }
      if (!counted.ok) {
        meter.over = { name, retryAfter: counted.retryAfter ?? 3_600 };
        throw new Error("daily_limit");
      }
    }
    return base(target, init);
  };
  return meter;
}

/** 서버 전체 하루 한도로 상류를 못 불러 실패한 응답이면 429로, 세지 못해 막았으면 503으로 바꾼다. 다른 답(캐시·부분 성공)은 그대로 둔다. */
export function meteredResponse(meter, response) {
  if (response.status < 400) return response;
  if (meter.over) return tooMany(`${meter.over.name.replace(/-/g, "_")}_daily_limit`, meter.over.retryAfter);
  if (meter.blocked) return json({ error: `${meter.blocked.replace(/-/g, "_")}_counter_unavailable` }, 503);
  return response;
}

// MARK: 읽기(운영자)

async function readCounter(env, name, now) {
  try {
    const found = await userState(env, "global:" + name).call("readDaily", { names: [name], now });
    return found.ok ? found.counts[name] : null;
  } catch { return null; }
}

const isConfigured = (env, groups) => (groups ? groups.every((names) => names.some((name) => typeof env[name] === "string" && env[name].trim() !== "")) : null);

async function deviceUsage(db, now) {
  if (!db) return null;
  // 기기 현지 날짜라 서버(UTC) 오늘과 하루까지 어긋난다. 어제부터 온 것 가운데 가장 최근 날짜의 합을 보인다.
  try {
    const since = usageDay(now - DAY_MS);
    const latest = await db.prepare("SELECT MAX(day) AS day, MAX(updated_at) AS at FROM device_usage_daily WHERE day >= ?").bind(since).first();
    if (!latest?.day) return { day: null, reportedAt: null, devices: 0, counts: {} };
    const rows = (await db.prepare("SELECT api, SUM(count) AS n, COUNT(DISTINCT owner_hash) AS devices FROM device_usage_daily WHERE day = ? GROUP BY api").bind(latest.day).all()).results ?? [];
    const devices = await db.prepare("SELECT COUNT(DISTINCT owner_hash) AS n FROM device_usage_daily WHERE day = ?").bind(latest.day).first();
    return { day: latest.day, reportedAt: new Date(Number(latest.at)).toISOString(), devices: Number(devices?.n ?? 0), counts: Object.fromEntries(rows.map((row) => [row.api, Number(row.n)])) };
  } catch { return null; }
}

const percentOf = (used, limit) => (Number.isFinite(used) && Number.isFinite(limit) && limit > 0 ? Math.round((used / limit) * 10_000) / 10_000 : null);
const statusOf = (percent) => (percent === null ? "unknown" : percent >= 1 ? "full" : percent >= 0.8 ? "warn" : "ok");
const remainingOf = (used, limit) => (Number.isFinite(used) && Number.isFinite(limit) ? Math.max(0, limit - used) : null);

/** 한 줄: 한도 표의 항목 + 읽은 수. */
function row(entry, { env, counts, voyage, device, atlasDocs }) {
  const configured = isConfigured(env, entry.configured);
  const limit = { today: entry.counter ? counterLimit(env, entry.counter) : entry.today, month: entry.month, total: entry.total };
  const used = { today: null, month: null, total: null };
  let source = entry.source, status;
  const parts = [];
  let worstModel = null; // Voyage: 누적 상한에 가장 가까운 모델의 비율
  if (entry.id === "voyage") {
    const config = voyageConfig(env);
    limit.today = config?.dailyTokenCap ?? entry.today;
    limit.total = config?.totalTokenCap ?? entry.total;
    if (!voyage) source = "absent"; // D1이 없거나 voyage_usage 표가 아직 없다
    else {
      // 줄의 누적은 임베딩 모델(임베딩 상한이 보는 값), 모델마다의 누적과 상한은 parts에 둔다(CRD1128A02).
      const embedModel = config?.embedModel ?? VOYAGE_DEFAULTS.embedModel;
      const rerankModel = config?.rerankModel ?? VOYAGE_DEFAULTS.rerankModel;
      const caps = new Map([[rerankModel, config?.rerankTotalTokenCap ?? VOYAGE_DEFAULTS.rerankTotalTokenCap], [embedModel, limit.total]]);
      used.today = voyage.today;
      used.total = voyage.byModel[embedModel] ?? 0;
      for (const name of new Set([embedModel, rerankModel, ...Object.keys(voyage.byModel)])) {
        const part = { label: `${name} 누적`, source: "server", used: voyage.byModel[name] ?? 0, limit: caps.get(name) ?? null };
        worstModel = Math.max(worstModel ?? 0, percentOf(part.used, part.limit) ?? 0);
        parts.push(part);
      }
    }
  } else if (entry.counter) {
    const main = counts[entry.counter];
    const extra = (entry.also ?? []).map((name) => counts[name]);
    used.today = main === null || main === undefined ? null : main + extra.reduce((sum, n) => sum + (n ?? 0), 0);
  }
  if (entry.deviceApi) {
    const reported = device?.day ? device.counts[entry.deviceApi] ?? 0 : null;
    if (entry.source === "device") used.today = reported;
    parts.push({ label: "기기 보고", source: "device", used: reported, limit: null, devices: device?.devices ?? 0, reportedAt: device?.reportedAt ?? null });
  }
  if (entry.id === "algolia") {
    parts.unshift(
      { label: "Secured Key 발급", source: "server", used: counts["algolia-key"] ?? null, limit: counterLimit(env, "algolia-key") },
      { label: "검색(서버 프록시)", source: "server", used: counts["algolia-search"] ?? null, limit: counterLimit(env, "algolia-search") },
    );
    parts.push({ label: "월 검색·레코드·크레딧", source: "provider", used: null, limit: null });
  }
  if (entry.id === "mongodb_atlas") {
    parts.push(
      { label: "색인된 벡터 문서 수", source: "server", used: atlasDocs, limit: null },
      { label: "저장 용량·연결", source: "provider", used: null, limit: null },
    );
  }
  if (entry.id === "cloudflare") {
    parts.push(
      { label: "D1 행 쓰기", source: "server", used: counts.writes ?? null, limit: counterLimit(env, "writes") },
      { label: "Workers 요청", source: "provider", used: null, limit: null },
      { label: "D1 읽기", source: "provider", used: null, limit: null },
      { label: "R2", source: "provider", used: null, limit: null },
    );
  }
  const percent = percentOf(used.today, limit.today);
  const totalPercent = percentOf(used.total, limit.total);
  if (source === "absent") status = "absent";
  else if (source === "unconnected" || configured === false) status = "unconnected";
  else status = statusOf(percent === null ? totalPercent : Math.max(percent, totalPercent ?? 0, worstModel ?? 0));
  return {
    id: entry.id, label: entry.label, provider: entry.provider, unit: entry.unit, source,
    used, limit, remaining: { today: remainingOf(used.today, limit.today), ...(limit.total !== null ? { total: remainingOf(used.total, limit.total) } : {}) },
    percent, status, configured,
    ...(entry.badge ? { badge: entry.badge } : {}),
    ...(parts.length ? { parts } : {}),
    ...(entry.counter ? { resetZone: counterResetZone(entry.counter) } : {}),
    note: entry.note, where: entry.where,
  };
}

/** CRD1128A01 2-2: 모든 서버 전체 카운터의 오늘 수를 읽기 전용으로 모은다(운영자 조회·23:55 UTC 스냅샷 cron 공용). */
export async function readAllCounters(env, now) {
  const read = await Promise.all(COUNTERS.map((counter) => readCounter(env, counter.name, now)));
  return Object.fromEntries(COUNTERS.map((counter, i) => [counter.name, read[i]]));
}

/** API1124B01: 색인된 벡터 문서 수. 저장소가 없거나 count가 없거나 실패하면 null(오류로 만들지 않는다). 이 운영자 길에서만 부른다. */
async function atlasDocCount(env, open) {
  let store = null;
  try {
    store = await open(env);
    if (!store || typeof store.count !== "function") return null;
    const n = await store.count();
    return Number.isFinite(n) && n >= 0 ? n : null;
  } catch { return null; } finally { try { await store?.close?.(); } catch { /* 닫기 실패는 표를 막지 않는다 */ } }
}

/** GET /admin/api-usage — `ai-core.adminRoute`와 같은 운영자 토큰 검사(32자 이상, sameText). D1은 없어도 된다. open은 시험에서만 바꾼다. */
export async function adminUsageRoute(request, env, now, open = openSearchStore) {
  const token = env.CLASSIFIER_ADMIN_TOKEN;
  if (typeof token !== "string" || token.length < 32) return json({ error: "unavailable" }, 503);
  const given = /^Bearer (.+)$/.exec(request.headers.get("authorization") ?? "")?.[1];
  if (!sameText(given, token)) return json({ error: "unauthorized" }, 401);
  if (request.method !== "GET") return json({ error: "method_not_allowed" }, 405, { allow: "GET" });
  const db = env.RELAY_DB ?? null;
  const counts = await readAllCounters(env, now);
  const [voyage, device, atlasDocs] = await Promise.all([db ? readUsage(db, now) : null, deviceUsage(db, now), atlasDocCount(env, open)]);
  const day = Math.floor(now / DAY_MS);
  return json({
    format: "bokki-api-usage", version: 1,
    day: usageDay(now), fetchedAt: new Date(now).toISOString(),
    rows: API_LIMITS.map((entry) => row(entry, { env, counts, voyage, device, atlasDocs })),
    counters: COUNTERS.map((counter) => ({ name: counter.name, day, count: counts[counter.name], limit: counterLimit(env, counter.name) })),
    device: { day: device?.day ?? null, reportedAt: device?.reportedAt ?? null, devices: device?.devices ?? 0 },
  }, 200);
}

// MARK: 기기 보고

export const REPORT_LIMITS = Object.freeze({ items: 10, aiRoutes: 20, count: 1_000_000_000, keepDays: 35 });
// QTA1124A01 5-3·7-7: 기기에서 끝난 AI 요청(on_device)과 서버로 못 간 요청(server_blocked)을 사유 코드별 숫자로만 받는다.
export const AI_ROUTES = ["on_device", "server_blocked"];
export const AI_ROUTE_REASONS = ROUTE_CODES; // expense·bubble·plan·classify·short_summary·parse·normalize·freeform·travel·long_context·cross_app·other
const DAY_TEXT = /^\d{4}-\d{2}-\d{2}$/;
export const ownerHash = (master) => sha256Hex(`usage|${master}`);

/** 기기 현지의 「오늘·어제」로 볼 수 있는 날짜들. 시간대가 UTC와 14시간까지 벌어지므로 서버의 어제~내일(UTC)을 받는다. */
const reportDays = (now) => new Set([usageDay(now - DAY_MS), usageDay(now), usageDay(now + 14 * 3_600_000)]);

/** aiRoutes 검사: 없으면 빈 목록, 틀리면 { error }. 같은 (route, reason)이 두 번 오면 뒤의 값. */
function readAiRoutes(raw) {
  if (raw === undefined) return { value: new Map() };
  if (!Array.isArray(raw) || raw.length > REPORT_LIMITS.aiRoutes) return { error: "bad_ai_route_count" };
  const out = new Map();
  for (const entry of raw) {
    if (!entry || typeof entry !== "object" || !AI_ROUTES.includes(entry.route) || !AI_ROUTE_REASONS.includes(entry.reason)) return { error: "bad_ai_route" };
    if (!Number.isInteger(entry.count) || entry.count < 0 || entry.count > REPORT_LIMITS.count) return { error: "bad_count" };
    out.set(`${entry.route}|${entry.reason}`, { route: entry.route, reason: entry.reason, count: entry.count });
  }
  return { value: out };
}

/**
 * POST /usage/report {format, version, day, items:[{api, count}], aiRoutes?:[{route, reason, count}]} → 204.
 * 같은 날 다시 오면 마지막 값으로 덮는다(행은 하나). 문장·내용·좌표 칸은 받지 않는다(숫자와 코드뿐).
 * items와 aiRoutes 가운데 하나는 있어야 한다.
 */
export async function reportRoute(ctx, body) {
  const db = ctx.env.RELAY_DB;
  if (!db) return json({ error: "unavailable" }, 503);
  if (body?.format !== "bokki-usage-report" || body.version !== 1 || !Array.isArray(body.items)) return json({ error: "invalid_payload" }, 422);
  if (typeof body.day !== "string" || !DAY_TEXT.test(body.day) || !reportDays(ctx.now).has(body.day)) return json({ error: "bad_day" }, 422);
  const routes = readAiRoutes(body.aiRoutes);
  if (routes.error) return json({ error: routes.error, ...(routes.error === "bad_ai_route_count" ? { max: REPORT_LIMITS.aiRoutes } : {}) }, 422);
  if (body.items.length > REPORT_LIMITS.items || (body.items.length < 1 && routes.value.size < 1)) return json({ error: "bad_item_count", max: REPORT_LIMITS.items }, 422);
  const counts = new Map();
  for (const item of body.items) {
    if (!item || typeof item !== "object" || !DEVICE_APIS.includes(item.api)) return json({ error: "bad_api" }, 422);
    if (!Number.isInteger(item.count) || item.count < 0 || item.count > REPORT_LIMITS.count) return json({ error: "bad_count" }, 422);
    counts.set(item.api, item.count); // 같은 이름이 두 번 오면 뒤의 값
  }
  const charge = await chargeWrites(ctx.env, ctx.state, counts.size + routes.value.size + (routes.value.size ? 2 : 1), ctx.now);
  if (!charge.ok) return tooMany(charge.error, charge.retryAfter);
  const owner = await ownerHash(ctx.master);
  for (const [api, count] of counts) {
    await db.prepare("INSERT INTO device_usage_daily(owner_hash, day, api, count, updated_at) VALUES(?,?,?,?,?) ON CONFLICT(owner_hash, day, api) DO UPDATE SET count = excluded.count, updated_at = excluded.updated_at")
      .bind(owner, body.day, api, count, ctx.now).run();
  }
  for (const { route, reason, count } of routes.value.values()) {
    await db.prepare("INSERT INTO device_ai_route_daily(owner_hash, day, route, reason, count, updated_at) VALUES(?,?,?,?,?,?) ON CONFLICT(owner_hash, day, route, reason) DO UPDATE SET count = excluded.count, updated_at = excluded.updated_at")
      .bind(owner, body.day, route, reason, count, ctx.now).run();
  }
  // 오래된 내 줄은 치운다(표가 끝없이 자라지 않게).
  const before = usageDay(ctx.now - REPORT_LIMITS.keepDays * DAY_MS);
  await db.prepare("DELETE FROM device_usage_daily WHERE owner_hash = ? AND day < ?").bind(owner, before).run();
  if (routes.value.size) await db.prepare("DELETE FROM device_ai_route_daily WHERE owner_hash = ? AND day < ?").bind(owner, before).run();
  return new Response(null, { status: 204, headers: { "cache-control": "no-store" } });
}
