// BYO1224A01: 업로드 범위 밖 전체 기간 조회(대표 결정 2026-12-24, 2-3 ①안).
// 서버 장기 저장을 늘리지 않고 10분 단기 암호화 티켓(dq:<master>)만 두고,
// 전면 WebSocket + APNs 무음 배경 푸시(k: "query")로 기기를 깨워 온디바이스 SQLite 결과를 받아 반환한다.
// 좌표·주소는 저장·반환 모두 차단한다.
import { DAY_MS } from "./time-units.js";
import { notify, pushForQuery } from "./apns.js";
import { json } from "./http.js";
import { publish } from "./realtime.js";
import { readSync } from "./store.js";
import { isDate } from "./validate.js";

export const DEVICE_QUERY_TTL_SECONDS = 600;
const MAX_QUERIES = 10;
const MAX_RANGE_DAYS = 1850;
const MAX_ITEMS = 100;
const QUERY_ID = /^dq-[0-9a-f]{16}$/;
const KINDS = new Set(["ledger", "activity", "memos", "schedule", "trips"]);
const AGGREGATIONS = new Set(["list", "sum", "count", "max", "min", "avg"]);
const METRICS = new Set(["minutes", "steps", "distance", "sleepMinutes", "driveDistance", "amount", "count"]);
const UNITS = new Set(["KRW", "count", "minutes", "steps", "meters", "days"]);
const STATUSES = new Set(["completed", "locked", "failed"]);
const FORBIDDEN_KEYS = new Set(["latitude", "longitude", "lat", "lng", "coordinate", "coordinates", "address"]);
const CATEGORY_ID = /^[A-Za-z0-9_.-]{1,60}$/;
const REASON = /^[a-z][a-z_]{1,39}$/;
const MONTH_KEY = /^\d{4}-\d{2}$/;
const TIME_VALUE = /^([01]\d|2[0-3]):[0-5]\d$/;

const storeKey = (ctx) => "dq:" + ctx.master;
const iso = (ms) => new Date(ms).toISOString();
const parse = (text, fallback) => {
  try { return JSON.parse(text) ?? fallback; } catch { return fallback; }
};
const randomID = () => {
  const bytes = crypto.getRandomValues(new Uint8Array(8));
  return "dq-" + [...bytes].map((b) => b.toString(16).padStart(2, "0")).join("");
};
const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

async function withQueryLock(ctx, work) {
  if (!ctx.state?.call) return { ok: true, value: await work() };
  for (let i = 0; i < 15; i++) {
    if ((await ctx.state.call("claim", { name: "dq", now: Date.now() })).ok) {
      try { return { ok: true, value: await work() }; }
      finally { await ctx.state.call("release", { name: "dq" }); }
    }
    await sleep(30);
  }
  return { ok: false };
}

async function loadList(ctx) {
  const raw = await ctx.store.get(storeKey(ctx));
  const data = parse(raw ?? "[]", []);
  if (!Array.isArray(data)) return [];
  const cutoff = ctx.now - DEVICE_QUERY_TTL_SECONDS * 1000;
  return data.filter((entry) => entry && typeof entry === "object" && QUERY_ID.test(entry.id ?? "") && (entry.at ?? 0) >= cutoff);
}

async function saveList(ctx, items) {
  const trimmed = items.slice(-MAX_QUERIES);
  await ctx.store.put(storeKey(ctx), JSON.stringify(trimmed), { expirationTtl: DEVICE_QUERY_TTL_SECONDS });
}

function validateQuery(args) {
  const kind = args?.kind ?? "ledger";
  const aggregation = args?.aggregation ?? "list";
  const from = args?.from;
  const to = args?.to;
  if (!KINDS.has(kind) || !AGGREGATIONS.has(aggregation) || !isDate(from) || !isDate(to) || from > to) return null;
  if (Date.parse(to) - Date.parse(from) > MAX_RANGE_DAYS * DAY_MS) return null;
  const metric = args?.metric ?? null;
  if (metric !== null && !METRICS.has(metric)) return null;
  const query = typeof args?.query === "string" ? args.query.trim().slice(0, 80) : "";
  const categoryId = args?.categoryId ?? null;
  if (categoryId !== null && (typeof categoryId !== "string" || !CATEGORY_ID.test(categoryId))) return null;
  const income = args?.income === true;
  const limit = args?.limit ?? 50;
  const offset = args?.offset ?? 0;
  if (!Number.isInteger(limit) || limit < 1 || limit > MAX_ITEMS) return null;
  if (!Number.isInteger(offset) || offset < 0 || offset > 10000) return null;
  return {
    kind, aggregation, from, to,
    ...(metric ? { metric } : {}),
    ...(query ? { query } : {}),
    ...(categoryId ? { categoryId } : {}),
    income, limit, offset,
  };
}

function hasForbiddenKey(value, depth = 0) {
  if (depth > 4 || !value || typeof value !== "object") return false;
  if (Array.isArray(value)) return value.some((item) => hasForbiddenKey(item, depth + 1));
  for (const [key, nested] of Object.entries(value)) {
    if (FORBIDDEN_KEYS.has(key)) return true;
    if (hasForbiddenKey(nested, depth + 1)) return true;
  }
  return false;
}

function cleanNumberMap(input, keyPattern, maxEntries) {
  if (input === undefined || input === null) return undefined;
  if (typeof input !== "object" || Array.isArray(input)) return null;
  const out = {};
  let count = 0;
  for (const [key, value] of Object.entries(input)) {
    if (++count > maxEntries) break;
    if (!keyPattern.test(key) || typeof value !== "number" || !Number.isFinite(value)) return null;
    out[key] = Math.round(value * 10) / 10;
  }
  return out;
}

function cleanResult(result) {
  if (result === undefined || result === null) return undefined;
  if (typeof result !== "object" || Array.isArray(result)) return null;
  if (hasForbiddenKey(result)) return "coordinates_forbidden";
  if (!KINDS.has(result.kind) || !AGGREGATIONS.has(result.aggregation)) return null;
  if (!Number.isInteger(result.total) || result.total < 0) return null;
  const out = { kind: result.kind, aggregation: result.aggregation, total: result.total };
  if (result.from !== undefined && result.from !== null) {
    if (!isDate(result.from)) return null;
    out.from = result.from;
  }
  if (result.to !== undefined && result.to !== null) {
    if (!isDate(result.to)) return null;
    out.to = result.to;
  }
  if (result.value !== undefined && result.value !== null) {
    if (typeof result.value !== "number" || !Number.isFinite(result.value)) return null;
    out.value = Math.round(result.value * 10) / 10;
  }
  if (result.unit !== undefined && result.unit !== null) {
    if (!UNITS.has(result.unit)) return null;
    out.unit = result.unit;
  }
  if (result.nextOffset !== undefined && result.nextOffset !== null) {
    if (!Number.isInteger(result.nextOffset) || result.nextOffset < 0) return null;
    out.nextOffset = result.nextOffset;
  }
  if (result.note !== undefined && result.note !== null) {
    if (typeof result.note !== "string" || result.note.length > 60) return null;
    out.note = result.note;
  }
  const byMonth = cleanNumberMap(result.byMonth, MONTH_KEY, 120);
  if (byMonth === null) return null;
  if (byMonth) out.byMonth = byMonth;
  const byCategory = cleanNumberMap(result.byCategory, CATEGORY_ID, 40);
  if (byCategory === null) return null;
  if (byCategory) out.byCategory = byCategory;
  if (result.items !== undefined) {
    if (!Array.isArray(result.items) || result.items.length > MAX_ITEMS) return null;
    const items = [];
    for (const item of result.items) {
      if (!item || typeof item !== "object" || !isDate(item.date) || typeof item.title !== "string") return null;
      const row = { date: item.date, title: item.title.slice(0, 120) };
      if (item.time !== undefined && item.time !== null) {
        if (typeof item.time !== "string" || !TIME_VALUE.test(item.time)) return null;
        row.time = item.time;
      }
      if (typeof item.place === "string" && item.place.trim()) row.place = item.place.slice(0, 80);
      if (typeof item.amountKRW === "number" && Number.isFinite(item.amountKRW)) row.amountKRW = Math.round(item.amountKRW);
      if (typeof item.value === "number" && Number.isFinite(item.value)) row.value = Math.round(item.value * 10) / 10;
      items.push(row);
    }
    out.items = items;
  } else {
    out.items = [];
  }
  return out;
}

function present(entry) {
  if (entry.status === "pending") {
    return { queryId: entry.id, status: "pending", wokeDevice: true, expiresInSeconds: DEVICE_QUERY_TTL_SECONDS };
  }
  return {
    queryId: entry.id,
    status: entry.status,
    ...(entry.reason ? { reason: entry.reason } : {}),
    ...(entry.result ?? {}),
  };
}

async function waitForEntry(ctx, id, maxWaitMs) {
  const stepMs = 250;
  const deadline = Date.now() + Math.min(5000, Math.max(0, Number.isFinite(maxWaitMs) ? maxWaitMs : 0));
  while (true) {
    const entry = (await loadList(ctx)).find((item) => item.id === id);
    if (!entry) return null;
    if (entry.status !== "pending") return entry;
    const remaining = deadline - Date.now();
    if (remaining <= 0) return entry;
    await sleep(Math.min(stepMs, remaining));
  }
}

export async function startDeviceQuery(ctx, args) {
  const query = validateQuery(args);
  if (!query) return json({ error: "bad_query" }, 400);
  const sync = await readSync(ctx);
  if (sync?.shareLevel === "off") return json({ error: "sharing_off" }, 403);
  if (query.kind === "activity" && !query.metric && sync?.shareLevel !== "visits") {
    return json({ error: "visits_sharing_required" }, 403);
  }
  const id = randomID();
  const entry = { id, status: "pending", at: ctx.now, createdAt: iso(ctx.now), query };
  const saved = await withQueryLock(ctx, async () => {
    const list = await loadList(ctx);
    list.push(entry);
    await saveList(ctx, list);
  });
  if (!saved.ok) return json({ error: "busy" }, 503, { "retry-after": "2" });
  notify(ctx, pushForQuery());
  publish(ctx, { type: "cmd", id, kind: "deviceQuery" });
  const waitMs = Number(ctx.env?.QUERY_WAIT_MS ?? 4500);
  const resolved = (await waitForEntry(ctx, id, waitMs)) ?? entry;
  return json(present(resolved), 200);
}

export async function getDeviceQueryResult(ctx, args) {
  const id = args?.queryId;
  if (typeof id !== "string" || !QUERY_ID.test(id)) return json({ error: "bad_query_id" }, 400);
  const waitMs = Number(ctx.env?.QUERY_POLL_WAIT_MS ?? 2000);
  const entry = await waitForEntry(ctx, id, waitMs);
  if (!entry) return json({ error: "no_query" }, 404);
  return json(present(entry), 200);
}

export async function readPendingDeviceQueries(ctx) {
  const pending = (await loadList(ctx)).filter((entry) => entry.status === "pending");
  if (!pending.length) return json(null, 204);
  return json({
    queries: pending.map((entry) => ({ id: entry.id, createdAt: entry.createdAt, query: entry.query })),
  }, 200);
}

export async function saveDeviceQueryResult(ctx, value) {
  const id = value?.id;
  const status = value?.status;
  if (typeof id !== "string" || !QUERY_ID.test(id) || !STATUSES.has(status)) return json({ error: "bad_query_result" }, 422);
  const reason = value?.reason ?? null;
  if (reason !== null && (typeof reason !== "string" || !REASON.test(reason))) return json({ error: "bad_query_result" }, 422);
  const result = status === "completed" ? cleanResult(value?.result) : undefined;
  if (result === "coordinates_forbidden") return json({ error: "coordinates_forbidden" }, 422);
  if (status === "completed" && !result) return json({ error: "bad_query_result" }, 422);
  const outcome = await withQueryLock(ctx, async () => {
    const list = await loadList(ctx);
    const index = list.findIndex((entry) => entry.id === id);
    if (index === -1) return "missing";
    list[index] = {
      ...list[index],
      status,
      at: ctx.now,
      ...(reason ? { reason } : {}),
      ...(result ? { result } : {}),
    };
    await saveList(ctx, list);
    return "saved";
  });
  if (!outcome.ok) return json({ error: "busy" }, 503, { "retry-after": "2" });
  if (outcome.value === "missing") return json({ error: "no_query" }, 404);
  return json({ ok: true }, 201);
}

export async function deleteDeviceQueries(ctx) {
  if ((await ctx.kv.get(storeKey(ctx))) != null) await ctx.kv.delete(storeKey(ctx));
  return json(null, 204);
}
