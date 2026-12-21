// CRD1128A01 1-3: 크레딧·사용량 한 화면(docs/AI_SERVER_PLAN.md 5·7절). 운영자 토큰 길에서만 돈다.
// 크레딧 금액·만료일은 코드가 아니라 D1 행(`credit_grants`)이다. 이 파일은 판정(evaluate)과 응답만 만든다.
// 모르는 값은 0으로 채우지 않고 null로 둔다. 표가 아직 없으면(0008 전) 그 부분만 null로 주고 200.
// 자동 조절(절약 모드·`server_ai_mode`)은 2단계다. 여기서는 보여 주기만 하고 관문 동작은 바꾸지 않는다.
import { DAY_MS } from "./time-units.js";
import { budgetState, readSystem } from "./ai-core.js";
import { MICROS_PER_USD } from "./ai-pricing.js";
import { counterResetZone, zoneDayString } from "./api-limits.js";
import { readAllCounters } from "./api-usage.js";
import { sameText } from "./crypto.js";
import { json, readBody } from "./http.js";
import { readUsage } from "./voyage.js";

export const SNAPSHOT_CRON = "55 23 * * *";
export const SNAPSHOT_REF = "23:55 UTC 기준";
export const CREDIT_LIMITS = Object.freeze({
  grants: 50, snapshots: 200, historyDays: 400, defaultHistoryDays: 90,
  expiringDays: 30, staleDays: 7, providerStaleHours: 48, warnRatio: 0.8, saverRatio: 0.95,
});
const KINDS = ["credit", "free_quota", "hard_cap"];
const PERIODS = ["total", "month", "day"];
const VERIFIED = ["console", "docs", "code", "stated", "unknown"];
const ZERO_LOCK = ["locked", "open", "unknown"];
const LEVELS = ["warn", "saver", "blocked", "expiring"];
const SOURCES = ["provider", "manual"]; // 서버 출처(server)는 cron이 쓴다. 바깥에서는 받지 않는다.
const STATUS_ORDER = ["blocked", "expiring", "saver", "warn", "ok", "unknown"];
const GRANT_ID = /^[a-z0-9_:.-]{1,64}$/;
const SERVICE = /^[a-z0-9_]{1,32}$/;
const UNIT = /^[a-z_]{1,16}$/;
const METRIC = /^[a-z_]{1,24}$/;
const ZONE = /^[A-Za-z_/+-]{1,40}$/;
const DAY_TEXT = /^\d{4}-\d{2}-\d{2}$/;
const NO_STORE = { "cache-control": "no-store" };

const isDay = (text) => typeof text === "string" && DAY_TEXT.test(text) && new Date(`${text}T00:00:00Z`).toISOString().startsWith(text);
const utcDay = (now) => new Date(now).toISOString().slice(0, 10);
const kstDay = (now) => utcDay(now + 9 * 3_600_000);
const round = (value, digits = 4) => (Number.isFinite(value) ? Number(value.toFixed(digits)) : null);
const usd = (micros) => round(micros / MICROS_PER_USD, 6);

/** 만료까지 남은 날(KST 날짜 차). 만료일이 없거나 틀리면 null. 오늘이 만료일이면 0, 지났으면 음수. */
export function dDay(expiresOn, now) {
  if (!isDay(expiresOn)) return null;
  return Math.round((Date.parse(`${expiresOn}T00:00:00Z`) - Date.parse(`${kstDay(now)}T00:00:00Z`)) / DAY_MS);
}

/** 이 기간의 열쇠: 달이면 `YYYY-MM`, 날이면 해당 시간대(기본 UTC) `YYYY-MM-DD`, 전체면 `total`. 경고 행과 실측 기간 비교가 같이 쓴다. */
export function periodKey(period, now, resetZone = null) {
  const day = resetZone ? zoneDayString(now, resetZone) : utcDay(now);
  if (period === "month") return day.slice(0, 7);
  if (period === "day") return day;
  return "total";
}

/**
 * 한 크레딧의 상태. 우선순위 blocked(다 씀) > expiring(D-30 이하·지남) > saver(95%) > warn(80%) > ok.
 * 금액이나 사용량을 모르면 unknown(만료 임박은 그래도 알린다). percent는 쓴 비율(0~), 모르면 null.
 */
export function evaluate(grant, actual = {}, now, ratios = CREDIT_LIMITS) {
  const days = dDay(grant?.expiresOn ?? null, now);
  const expiring = days !== null && days <= CREDIT_LIMITS.expiringDays;
  const amount = grant?.amount;
  let used = null;
  if (Number.isFinite(amount) && amount > 0) {
    if (Number.isFinite(actual.used)) used = actual.used / amount;
    else if (Number.isFinite(actual.remaining)) used = 1 - actual.remaining / amount;
  }
  let status;
  if (used !== null && used >= 1) status = "blocked";
  else if (expiring) status = "expiring";
  else if (used === null) status = "unknown";
  else if (used >= ratios.saverRatio) status = "saver";
  else if (used >= ratios.warnRatio) status = "warn";
  else status = "ok";
  return { status, percent: used === null ? null : round(Math.max(0, used)), dDay: days };
}

const worst = (statuses) => statuses.reduce((a, b) => (STATUS_ORDER.indexOf(b) < STATUS_ORDER.indexOf(a) ? b : a), "unknown");

// MARK: 입력 검사

/** PUT 본문 한 줄 → 표 행. 틀리면 { error: 칸 이름 }. */
export function readGrant(raw, now) {
  if (!raw || typeof raw !== "object" || Array.isArray(raw)) return { error: "grant" };
  const nullable = (value, check) => value === undefined || value === null || check(value);
  if (typeof raw.id !== "string" || !GRANT_ID.test(raw.id)) return { error: "id" };
  if (typeof raw.service !== "string" || !SERVICE.test(raw.service)) return { error: "service" };
  if (typeof raw.label !== "string" || !raw.label.trim() || raw.label.length > 80) return { error: "label" };
  if (!KINDS.includes(raw.kind)) return { error: "kind" };
  if (!nullable(raw.amount, (v) => Number.isFinite(v) && v >= 0 && v <= 1e15)) return { error: "amount" };
  if (typeof raw.unit !== "string" || !UNIT.test(raw.unit)) return { error: "unit" };
  if (!PERIODS.includes(raw.period)) return { error: "period" };
  if (!nullable(raw.resetZone, (v) => typeof v === "string" && ZONE.test(v))) return { error: "resetZone" };
  if (!nullable(raw.expiresOn, isDay)) return { error: "expiresOn" };
  if (!VERIFIED.includes(raw.verified)) return { error: "verified" };
  if (!nullable(raw.zeroLock, (v) => ZERO_LOCK.includes(v))) return { error: "zeroLock" };
  if (!nullable(raw.zeroLockCheckedOn, isDay)) return { error: "zeroLockCheckedOn" };
  if (!nullable(raw.note, (v) => typeof v === "string" && v.length <= 300)) return { error: "note" };
  return {
    value: {
      id: raw.id, service: raw.service, label: raw.label.trim(), kind: raw.kind, amount: raw.amount ?? null, unit: raw.unit,
      period: raw.period, reset_zone: raw.resetZone ?? null, expires_on: raw.expiresOn ?? null, verified: raw.verified,
      zero_lock: raw.zeroLock ?? "unknown", zero_lock_checked_on: raw.zeroLockCheckedOn ?? null, note: raw.note ?? null, updated_at: now,
    },
  };
}

/** POST 본문 한 줄 → 표 행. 서버 출처·미래 시각·모르는 크레딧은 받지 않는다. */
export function readSnapshot(raw, now, known) {
  if (!raw || typeof raw !== "object" || Array.isArray(raw)) return { error: "item" };
  if (typeof raw.grantId !== "string" || !known.has(raw.grantId)) return { error: "grantId" };
  if (typeof raw.metric !== "string" || !METRIC.test(raw.metric)) return { error: "metric" };
  if (!isDay(raw.day)) return { error: "day" };
  if (!SOURCES.includes(raw.source)) return { error: "source" };
  if (!Number.isFinite(raw.value) || Math.abs(raw.value) > 1e15) return { error: "value" };
  if (typeof raw.unit !== "string" || !UNIT.test(raw.unit)) return { error: "unit" };
  if (!Number.isInteger(raw.observedAt) || raw.observedAt < 0 || raw.observedAt > now + DAY_MS) return { error: "observedAt" };
  return { value: { grant_id: raw.grantId, metric: raw.metric, day: raw.day, source: raw.source, value: raw.value, unit: raw.unit, observed_at: raw.observedAt } };
}

const toGrant = (row) => ({
  id: row.id, service: row.service, label: row.label, kind: row.kind, amount: row.amount ?? null, unit: row.unit, period: row.period,
  resetZone: row.reset_zone ?? null, expiresOn: row.expires_on ?? null, verified: row.verified, zeroLock: row.zero_lock,
  zeroLockCheckedOn: row.zero_lock_checked_on ?? null, note: row.note ?? null, updatedAt: row.updated_at,
});

// MARK: 읽기

async function rows(db, sql, ...args) {
  try { return (await db.prepare(sql).bind(...args).all()).results ?? []; } catch { return null; } // 표 없음(0008 전)
}

const HOUR_MS = 3_600_000;
const isStaleSnapshot = (snap, now) => {
  if (!snap) return false;
  const maxAge = snap.source === "provider" ? CREDIT_LIMITS.providerStaleHours * HOUR_MS : CREDIT_LIMITS.staleDays * DAY_MS;
  return now - snap.observed_at > maxAge;
};

/** 크레딧마다 가장 새로운 실측(공급자·수동 우선, 없으면 서버 23:55 UTC 스냅샷). 기간이 있는 크레딧은 이번 기간 날짜만 본다. */
function actualFor(grant, snapshots, now) {
  const key = periodKey(grant.period, now, grant.resetZone);
  const inPeriod = (day) => grant.period === "total" || day.startsWith(key);
  const pick = (metric, sources) => snapshots
    .filter((s) => s.grant_id === grant.id && s.metric === metric && sources.includes(s.source) && inPeriod(s.day))
    .sort((a, b) => (a.day === b.day ? b.observed_at - a.observed_at : (a.day < b.day ? 1 : -1)))[0] ?? null;
  const latest = (metric) => pick(metric, SOURCES) ?? pick(metric, ["server"]);
  const remaining = latest("remaining"), used = latest("used");
  const newest = [remaining, used].filter(Boolean).sort((a, b) => b.observed_at - a.observed_at)[0] ?? null;
  return {
    remaining: remaining?.value ?? null, used: used?.value ?? null, source: newest?.source ?? null,
    asOf: newest ? new Date(newest.observed_at).toISOString() : null,
    stale: isStaleSnapshot(newest, now),
    snapshotRef: newest?.source === "server" ? SNAPSHOT_REF : null,
  };
}

/** 서버 AI 몫: 관문 지출(정본)과 오늘 사용량 합. D1을 못 읽으면 null. */
async function aiBlock(db, now) {
  let system;
  try { system = await readSystem(db); } catch { return null; }
  const budget = budgetState(system, system.config, now);
  const spendUsd = usd(budget.micros);
  const today = await rows(db, "SELECT SUM(calls) AS calls, SUM(failed) AS failed, SUM(input_tokens) AS input, SUM(output_tokens) AS output, SUM(micros) AS micros, SUM(unpriced_calls) AS unpriced FROM ai_usage_daily WHERE day = ?", utcDay(now));
  const t = today?.[0];
  return {
    // 2-1: mode는 레버 값, effective는 지금 실제로 도는 모양(정지면 on_device, 절약이면 saver).
    mode: budget.mode, effective: budget.paused ? "on_device" : budget.saver ? "saver" : "normal", level: budget.level, pauseReason: budget.pauseReason,
    dayUsd: usd(budget.dayMicros), dayCapUsd: budget.dayCapUsd, month: budget.month,
    spendUsd, capUsd: budget.capUsd, percent: budget.capUsd > 0 ? round(spendUsd / budget.capUsd) : null, capSource: budget.capSource,
    creditRemainingUsd: system.config.credit_remaining_usd ?? null,
    unknownCalls: budget.unknownCalls,
    today: today ? {
      calls: t?.calls ?? 0, failed: t?.failed ?? 0, inputTokens: t?.input ?? 0, outputTokens: t?.output ?? 0,
      usd: usd(t?.micros ?? 0), unpricedCalls: t?.unpriced ?? 0,
    } : null,
  };
}

/** 같은 (크레딧, 기간, 수준)에는 처음 본 때 한 줄만. 기록 실패는 응답을 막지 않는다. */
async function noteAlerts(db, cards, now) {
  for (const card of cards) {
    for (const grant of card.grants) {
      if (!LEVELS.includes(grant.status)) continue;
      const key = grant.status === "expiring" ? "d30" : periodKey(grant.period, now);
      try {
        await db.prepare("INSERT OR IGNORE INTO credit_alerts (grant_id, period_key, level, first_at) VALUES (?, ?, ?, ?)").bind(grant.id, key, grant.status, now).run();
      } catch { return; }
    }
  }
}

/** GET /admin/credits-status의 본문. 시험이 바로 부른다. */
export async function creditsStatus(db, now) {
  const fetchedAt = new Date(now).toISOString();
  if (!db) return { format: "bokki-credits-status", version: 1, fetchedAt, ai: null, cards: null, timeline: null, alerts: null };
  const ai = await aiBlock(db, now);
  const grantRows = await rows(db, "SELECT * FROM credit_grants ORDER BY service, id");
  const snapshots = grantRows ? (await rows(db, "SELECT grant_id, metric, day, source, value, unit, observed_at FROM credit_snapshots WHERE source IN ('provider', 'manual', 'server') AND day >= ?", utcDay(now - CREDIT_LIMITS.historyDays * DAY_MS))) ?? [] : [];
  let cards = null, timeline = null, suggestion = null;
  if (grantRows) {
    const grants = grantRows.map(toGrant);
    const byService = new Map();
    for (const grant of grants) {
      const actual = actualFor(grant, snapshots, now);
      const judged = evaluate(grant, actual, now);
      const entry = { id: grant.id, label: grant.label, kind: grant.kind, amount: grant.amount, unit: grant.unit, period: grant.period, verified: grant.verified,
        resetZone: grant.resetZone, expiresOn: grant.expiresOn, dDay: judged.dDay, zeroLock: grant.zeroLock, zeroLockCheckedOn: grant.zeroLockCheckedOn,
        status: judged.status, percent: judged.percent, actual };
      if (!byService.has(grant.service)) byService.set(grant.service, []);
      byService.get(grant.service).push(entry);
    }
    cards = [...byService].map(([service, list]) => {
      const flags = [];
      if (list.some((g) => g.actual.stale)) flags.push("stale");
      if (list.some((g) => g.actual.source === "manual")) flags.push("manual");
      if (list.some((g) => g.actual.source === "server")) flags.push("server");
      const remainingPercent = list.map((g) => (g.percent === null ? null : round(Math.max(0, 1 - g.percent))))
        .filter((v) => v !== null).sort((a, b) => a - b)[0] ?? null;
      // 서버가 스스로 아는 사용량은 서버 AI 지출(UTC 달)뿐이다. AWS 카드에만 붙인다.
      const estimate = service === "aws" && ai ? { used: ai.spendUsd, unit: "usd", period: "month", source: "server", asOf: fetchedAt } : null;
      const monthActual = list.find((g) => g.period === "month" && g.unit === "usd" && Number.isFinite(g.actual.used));
      const drift = estimate && monthActual ? round(monthActual.actual.used - estimate.used) : null;
      return { service, title: list[0].label, status: worst(list.map((g) => g.status)), flags, grants: list, estimate, remainingPercent, drift,
        forecast: forecast(list, estimate, now) };
    });
    timeline = grants.filter((g) => g.expiresOn).map((g) => ({ grantId: g.id, expiresOn: g.expiresOn, dDay: dDay(g.expiresOn, now), zeroLock: g.zeroLock }))
      .sort((a, b) => a.dDay - b.dDay);
    suggestion = awsSuggestion(cards, ai);
    await noteAlerts(db, cards, now);
  }
  const alertRows = await rows(db, "SELECT grant_id, period_key, level, first_at FROM credit_alerts WHERE ack_at IS NULL ORDER BY first_at DESC LIMIT 50");
  const alerts = alertRows?.map((a) => ({ grantId: a.grant_id, periodKey: a.period_key, level: a.level, firstAt: new Date(a.first_at).toISOString() })) ?? null;
  return { format: "bokki-credits-status", version: 1, fetchedAt, snapshotRef: SNAPSHOT_REF, ai, cards, timeline, alerts, suggestion };
}

/** 2-4: 신선한(48시간 안) AWS 공급자 실측으로 `credit_remaining_usd` 제안값을 만든다. 낡은 실측은 정지를 풀지 않으므로 제안하지 않는다. */
export function awsSuggestion(cards, ai) {
  const aws = cards?.find((c) => c.service === "aws");
  if (!aws) return { creditRemainingUsd: null, currentCreditRemainingUsd: ai?.creditRemainingUsd ?? null, asOf: null, grantIds: [], blockedByStale: false };
  const activeCredits = aws.grants.filter((g) => g.kind === "credit" && g.unit === "usd" && g.period === "total" && (g.dDay === null || g.dDay >= 0));
  const providerOnes = activeCredits.filter((g) => g.actual?.source === "provider");
  if (!providerOnes.length) return { creditRemainingUsd: null, currentCreditRemainingUsd: ai?.creditRemainingUsd ?? null, asOf: null, grantIds: [], blockedByStale: false };
  if (providerOnes.some((g) => g.actual.stale)) {
    return { creditRemainingUsd: null, currentCreditRemainingUsd: ai?.creditRemainingUsd ?? null, asOf: null, grantIds: [], blockedByStale: true };
  }
  const fresh = providerOnes.filter((g) => Number.isFinite(g.actual.remaining));
  if (!fresh.length) return { creditRemainingUsd: null, currentCreditRemainingUsd: ai?.creditRemainingUsd ?? null, asOf: null, grantIds: [], blockedByStale: false };
  const sum = round(fresh.reduce((acc, g) => acc + g.actual.remaining, 0), 2);
  const asOf = fresh.map((g) => g.actual.asOf).filter(Boolean).sort().at(-1) ?? null;
  return { creditRemainingUsd: sum, currentCreditRemainingUsd: ai?.creditRemainingUsd ?? null, asOf, grantIds: fresh.map((g) => g.id), blockedByStale: false };
}

/** 달러 크레딧의 소진 예상일과 만료 때 남을 돈. 이번 달 서버 지출 속도로만 어림한다. 근거가 없으면 null.
 * 2-4: USD 전체 크레딧이 여러 개면 만료가 빠른 것부터 순서대로 쓴다고 보고 합산 소진일·만료 시 남을 합계를 계산한다. */
function forecast(list, estimate, now) {
  const out = { exhaustsOn: null, unusedAtExpiry: null };
  const credits = list.filter((g) => g.unit === "usd" && g.period === "total" && Number.isFinite(g.actual.remaining));
  if (!credits.length || !estimate) return out;
  const dayOfMonth = new Date(now).getUTCDate();
  const perDay = estimate.used / dayOfMonth;
  if (credits.length === 1) {
    const credit = credits[0];
    if (perDay > 0) out.exhaustsOn = utcDay(now + Math.ceil(credit.actual.remaining / perDay) * DAY_MS);
    if (credit.dDay !== null && credit.dDay >= 0) out.unusedAtExpiry = round(Math.max(0, credit.actual.remaining - perDay * credit.dDay), 2);
    return out;
  }
  // 복수 크레딧: 만료일 오름차순(만료 없는 크레딧은 마지막)으로 소비 시뮬레이션.
  const sorted = [...credits].filter((c) => c.dDay === null || c.dDay >= 0).sort((a, b) => (a.dDay ?? Infinity) - (b.dDay ?? Infinity));
  if (!sorted.length) return out;
  let elapsedDays = 0, unusedTotal = 0, hasExpiry = false;
  for (const c of sorted) {
    const rem = Math.max(0, c.actual.remaining);
    if (c.dDay !== null) hasExpiry = true;
    const windowDays = c.dDay === null ? Infinity : Math.max(0, c.dDay - elapsedDays);
    if (perDay <= 0) {
      if (c.dDay !== null) unusedTotal += rem;
      continue;
    }
    const maxSpendable = windowDays === Infinity ? rem : perDay * windowDays;
    if (rem <= maxSpendable) {
      elapsedDays += rem / perDay;
    } else {
      elapsedDays = c.dDay;
      unusedTotal += rem - maxSpendable;
    }
  }
  if (perDay > 0 && elapsedDays > 0) out.exhaustsOn = utcDay(now + Math.ceil(elapsedDays) * DAY_MS);
  if (hasExpiry) out.unusedAtExpiry = round(unusedTotal, 2);
  return out;
}

/**
 * CRD1128A01 2-2: 하루 1회 cron(`55 23 * * *`)이 DO 카운터·Voyage·AI 지출을 `credit_snapshots(source='server')`에 남기고
 * `creditsStatus`를 한 번 돌려 경고를 1회(`INSERT OR IGNORE`) 기록한다.
 */
export async function runCreditSnapshot(env, now = Date.now()) {
  const db = env?.RELAY_DB ?? null;
  if (!db) return { ok: false, day: utcDay(now), written: 0, alerts: 0 };
  const grantRows = await rows(db, "SELECT * FROM credit_grants ORDER BY service, id");
  if (!grantRows) return { ok: false, day: utcDay(now), written: 0, alerts: 0 };
  const grants = grantRows.map(toGrant);
  const [counts, voyage, ai] = await Promise.all([
    readAllCounters(env, now),
    readUsage(db, now).catch(() => null),
    aiBlock(db, now),
  ]);
  const counterForGrant = (g) => {
    if (g.period === "day") {
      if (g.service === "google_places") return { value: counts["google-places"], day: zoneDayString(now, g.resetZone ?? counterResetZone("google-places")) };
      if (g.service === "kakao") return { value: (counts.kakao ?? 0) + (counts["ai-places-kakao"] ?? 0), day: zoneDayString(now, g.resetZone ?? counterResetZone("kakao")) };
      if (g.service === "tour") return { value: counts.tour, day: zoneDayString(now, g.resetZone ?? counterResetZone("tour")) };
      if (g.service === "ex") return { value: counts.ex, day: zoneDayString(now, g.resetZone ?? counterResetZone("ex")) };
      if (g.service === "tago") return { value: counts.tago, day: zoneDayString(now, g.resetZone ?? counterResetZone("tago")) };
      if (g.service === "flights") return { value: counts.flights, day: zoneDayString(now, g.resetZone ?? counterResetZone("flights")) };
      if (g.service === "algolia") return { value: counts["algolia-search"], day: zoneDayString(now, g.resetZone ?? counterResetZone("algolia-search")) };
      if (g.service === "cloudflare") return { value: counts.writes, day: zoneDayString(now, g.resetZone ?? counterResetZone("writes")) };
      if (g.service === "voyage" && g.unit === "tokens" && voyage) return { value: voyage.today, day: utcDay(now) };
      if (g.service === "aws" && g.unit === "usd" && ai?.today) return { value: ai.today.usd, day: utcDay(now) };
    }
    if (g.period === "month" && g.service === "aws" && g.unit === "usd" && ai) return { value: ai.spendUsd, day: utcDay(now) };
    if (g.period === "total" && g.service === "voyage" && g.unit === "tokens" && voyage) return { value: voyage.total, day: utcDay(now) };
    return null;
  };
  const sql = "INSERT INTO credit_snapshots (grant_id, metric, day, source, value, unit, observed_at) VALUES (?, 'used', ?, 'server', ?, ?, ?) "
    + "ON CONFLICT(grant_id, metric, day, source) DO UPDATE SET value = excluded.value, unit = excluded.unit, observed_at = excluded.observed_at";
  const stmts = [];
  for (const g of grants) {
    const measured = counterForGrant(g);
    if (!measured || !Number.isFinite(measured.value)) continue;
    stmts.push(db.prepare(sql).bind(g.id, measured.day, measured.value, g.unit, now));
  }
  if (stmts.length) {
    try { await db.batch(stmts); } catch { return { ok: false, day: utcDay(now), written: 0, alerts: 0 }; }
  }
  const status = await creditsStatus(db, now);
  return { ok: true, day: utcDay(now), written: stmts.length, alerts: status.alerts?.length ?? 0 };
}

// MARK: 길

function authorize(request, env) {
  const token = env.CLASSIFIER_ADMIN_TOKEN;
  if (typeof token !== "string" || token.length < 32) return json({ error: "unavailable" }, 503);
  const given = /^Bearer (.+)$/.exec(request.headers.get("authorization") ?? "")?.[1];
  return sameText(given, token) ? null : json({ error: "unauthorized" }, 401);
}

const notAllowed = (allow) => json({ error: "method_not_allowed" }, 405, { allow });

/** `/admin/credits-status`와 `/admin/credits/*`. 토큰 검사는 다른 운영자 길과 같고, 실패 잠금은 index.js adminGuard가 한다. */
export async function creditsRoute(request, env, url, now) {
  const denied = authorize(request, env);
  if (denied) return denied;
  const db = env.RELAY_DB ?? null;
  const path = url.pathname;
  if (path === "/admin/credits-status") {
    if (request.method !== "GET") return notAllowed("GET");
    return json(await creditsStatus(db, now), 200, NO_STORE);
  }
  if (!db) return json({ error: "unavailable" }, 503, NO_STORE);
  if (path === "/admin/credits/grants") return request.method === "PUT" ? putGrants(request, db, now) : notAllowed("PUT");
  if (path === "/admin/credits/snapshots") return request.method === "POST" ? postSnapshots(request, db, now) : notAllowed("POST");
  if (path === "/admin/credits/history") return request.method === "GET" ? history(url, db, now) : notAllowed("GET");
  if (path === "/admin/credits/alerts/ack") return request.method === "POST" ? ackAlert(request, db, now) : notAllowed("POST");
  return json({ error: "not_found" }, 404, NO_STORE);
}

async function putGrants(request, db, now) {
  const body = await readBody(request);
  if (body.error) return body.error;
  const list = body.value?.grants;
  if (!Array.isArray(list) || !list.length || list.length > CREDIT_LIMITS.grants) return json({ errors: [{ field: "grants" }] }, 422, NO_STORE);
  const errors = [], values = [];
  list.forEach((raw, index) => { const read = readGrant(raw, now); if (read.error) errors.push({ index, field: read.error }); else values.push(read.value); });
  if (new Set(values.map((v) => v.id)).size !== values.length) errors.push({ field: "duplicate_id" });
  if (errors.length) return json({ errors }, 422, NO_STORE);
  const cols = ["id", "service", "label", "kind", "amount", "unit", "period", "reset_zone", "expires_on", "verified", "zero_lock", "zero_lock_checked_on", "note", "updated_at"];
  const sql = `INSERT INTO credit_grants (${cols.join(", ")}) VALUES (${cols.map(() => "?").join(", ")}) `
    + `ON CONFLICT(id) DO UPDATE SET ${cols.slice(1).map((c) => `${c} = excluded.${c}`).join(", ")}`;
  try {
    await db.batch(values.map((v) => db.prepare(sql).bind(...cols.map((c) => v[c]))));
  } catch { return json({ error: "unavailable" }, 503, NO_STORE); }
  const saved = await rows(db, "SELECT * FROM credit_grants ORDER BY service, id");
  return json({ ok: true, grants: saved?.map(toGrant) ?? [] }, 200, NO_STORE);
}

async function postSnapshots(request, db, now) {
  const body = await readBody(request);
  if (body.error) return body.error;
  const { format, version, items } = body.value ?? {};
  if (format !== "bokki-credit-snapshots" || version !== 1) return json({ errors: [{ field: "format" }] }, 422, NO_STORE);
  if (!Array.isArray(items) || !items.length || items.length > CREDIT_LIMITS.snapshots) return json({ errors: [{ field: "items" }] }, 422, NO_STORE);
  const known = new Set(((await rows(db, "SELECT id FROM credit_grants")) ?? []).map((r) => r.id));
  const errors = [], values = [];
  items.forEach((raw, index) => { const read = readSnapshot(raw, now, known); if (read.error) errors.push({ index, field: read.error }); else values.push(read.value); });
  if (errors.length) return json({ errors }, 422, NO_STORE);
  const sql = "INSERT INTO credit_snapshots (grant_id, metric, day, source, value, unit, observed_at) VALUES (?, ?, ?, ?, ?, ?, ?) "
    + "ON CONFLICT(grant_id, metric, day, source) DO UPDATE SET value = excluded.value, unit = excluded.unit, observed_at = excluded.observed_at";
  try {
    await db.batch(values.map((v) => db.prepare(sql).bind(v.grant_id, v.metric, v.day, v.source, v.value, v.unit, v.observed_at)));
  } catch { return json({ error: "unavailable" }, 503, NO_STORE); }
  return new Response(null, { status: 204, headers: NO_STORE });
}

async function history(url, db, now) {
  const grantId = url.searchParams.get("grantId");
  if (!grantId || !GRANT_ID.test(grantId)) return json({ error: "bad_grant" }, 400, NO_STORE);
  const asked = Number(url.searchParams.get("days") ?? CREDIT_LIMITS.defaultHistoryDays);
  const days = Number.isInteger(asked) && asked >= 1 ? Math.min(asked, CREDIT_LIMITS.historyDays) : CREDIT_LIMITS.defaultHistoryDays;
  const from = utcDay(now - (days - 1) * DAY_MS);
  const snapshots = await rows(db, "SELECT day, metric, source, value, unit FROM credit_snapshots WHERE grant_id = ? AND day >= ? ORDER BY day, metric, source", grantId, from);
  if (snapshots === null) return json({ error: "unavailable" }, 503, NO_STORE);
  const ai = await rows(db, "SELECT day, SUM(calls) AS calls, SUM(failed) AS failed, SUM(micros) AS micros FROM ai_usage_daily WHERE day >= ? GROUP BY day ORDER BY day", from);
  return json({
    format: "bokki-credit-history", version: 1, grantId, days, from,
    rows: snapshots.map((r) => ({ day: r.day, metric: r.metric, source: r.source, value: r.value, unit: r.unit })),
    aiUsage: ai?.map((r) => ({ day: r.day, calls: r.calls, failed: r.failed, usd: usd(r.micros) })) ?? null,
  }, 200, NO_STORE);
}

async function ackAlert(request, db, now) {
  const body = await readBody(request);
  if (body.error) return body.error;
  const { grantId, periodKey: key, level } = body.value ?? {};
  if (typeof grantId !== "string" || !GRANT_ID.test(grantId) || typeof key !== "string" || key.length > 16 || !LEVELS.includes(level)) {
    return json({ error: "bad_alert" }, 422, NO_STORE);
  }
  let changed = 0;
  try {
    const result = await db.prepare("UPDATE credit_alerts SET ack_at = ? WHERE grant_id = ? AND period_key = ? AND level = ? AND ack_at IS NULL").bind(now, grantId, key, level).run();
    changed = Number(result?.meta?.changes ?? 0);
  } catch { return json({ error: "unavailable" }, 503, NO_STORE); }
  return changed ? new Response(null, { status: 204, headers: NO_STORE }) : json({ error: "not_found" }, 404, NO_STORE);
}
