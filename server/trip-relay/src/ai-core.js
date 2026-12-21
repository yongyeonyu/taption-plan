// AIG1122A01 Step 1: 복희 AI 2단 구조의 서버 바탕(설계서 3·5·10·11절). D1(`RELAY_DB`) 위에서 돈다.
//   - 16자리 ID: usr_·agt_·req_ + 혼동 문자(0 O 1 l I)를 뺀 57자 중 16자(약 93비트).
//   - 쿼터(QTA1124A01, 대표 결정 2026-11-24): 무료 = 등록 후 28일 동안 주 5회, 유료(Pro 원타임) = 주 100회 + 구매 1건당 평생 5,200회,
//     베타 기기 = 구매 없이 Pro 동등(주 100회, 평생 상한 없음). 주는 첫 호출 기준 7일 고정 창이다(호출마다 행을 남기지 않으려고 고른 방식).
//     성공한 서버 AI 응답만 센다(조건부 UPDATE 한 번). 무료 사용분은 평생 수에 세지 않는다.
//   - 월 지출 차단: 성공한 호출의 추정 지출(µ$, ai-pricing.js)을 달마다 쌓고, 유효 임계(기본 $50)에 닿으면 서버 AI 전체를 멈춘다.
//   - 작업 선점: `UPDATE … WHERE req_id=? AND status IN (…)` 한 번으로 먼저 온 AI 하나만 맡는다. 끝내기는 맡은 AI + version 일치만.
//   - 외부 우선 대기: 외부 에이전트가 있는 사용자의 작업은 `pending_external`로 시작하고 fallback_at이 지나면 내장 AI가 맡는다(기본 10분, 운영 레버).
//   - 외부 AI 연결(커넥터·/mcp·AI 연결 키·/ai/agents)은 Pro·베타만(`hasProAccess`, 레버 byo_agent_requires_pro).
//   - 운영 레버: `system_ai_config`(없으면 아래 기본값). 운영자 토큰(CLASSIFIER_ADMIN_TOKEN)으로만 읽고 바꾼다.
// 사용자 신원은 주인 키의 해시뿐이다. 좌표·글 원문·거래 ID 원문은 이 모듈에 남지 않는다.
import { DAY_MS } from "./time-units.js";
import { sameText, sha256Hex } from "./crypto.js";
import { json, readBody, tooMany } from "./http.js";
import { learningAdmin } from "./ai-learning.js";
import { pingRoute } from "./ai-ping.js";
import { MICROS_PER_USD } from "./ai-pricing.js";
import { grantsPro, verifySignedTransaction } from "./app-store.js";
import { notifyOwner } from "./apns.js";
import { userState } from "./state.js";

// MARK: 16자리 ID

export const ID_ALPHABET = "23456789ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz"; // 0 O 1 l I 없음
export const ID_LENGTH = 16;
export const ID_PREFIXES = ["usr", "agt", "req"];
const ID_PATTERN = new RegExp(`^(${ID_PREFIXES.join("|")})_[${ID_ALPHABET}]{${ID_LENGTH}}$`);

/** `usr_…`·`agt_…`·`req_…`. 거부 표본추출로 치우침 없이 고른다. */
export function newId(prefix, random = (n) => crypto.getRandomValues(new Uint8Array(n))) {
  if (!ID_PREFIXES.includes(prefix)) throw new Error(`unknown id prefix: ${prefix}`);
  const limit = 256 - (256 % ID_ALPHABET.length); // 228: 이 밑의 바이트만 쓴다
  let out = "";
  while (out.length < ID_LENGTH) {
    for (const byte of random(32)) {
      if (byte >= limit) continue;
      out += ID_ALPHABET[byte % ID_ALPHABET.length];
      if (out.length === ID_LENGTH) break;
    }
  }
  return `${prefix}_${out}`;
}

export const isId = (value, prefix) => typeof value === "string" && ID_PATTERN.test(value) && (!prefix || value.startsWith(`${prefix}_`));

/** 내장 서버 AI의 고정 에이전트 ID. */
export const BUILT_IN_AGENT = "agt_BokkiHouseAgent2";

// MARK: 상수(대표 결정 2026-11-24, QTA1124A01)

export { DAY_MS };
export const WEEK_MS = 7 * DAY_MS;
export const FREE_TRIAL_DAYS = 28;        // 대표 결정 2026-11-24: 등록 후 28일
export const FREE_WEEKLY_LIMIT = 5;       // 대표 결정 2026-11-24: 무료 주 5회(28일 ÷ 7일 × 5회 = 최대 20회). 레버로 두지 않는다
export const PRO_WEEKLY_LIMIT = 100;      // 대표 결정 2026-11-24
export const PRO_LIFETIME_LIMIT = 5200;   // 52주 × 100회 = 1년치, 구매 1건당
export const SPEND_MONTH_CAP_USD = 50;    // 대표 결정 2026-11-24: 월 $50에서 정지

// MARK: 운영 레버

export const AI_CONFIG_DEFAULTS = Object.freeze({
  // QTA1124A01: 대표 결정 2026-11-24로 쓰지 않는다(주 단위로 통일). 지우지 않는 이유: 콘솔에 저장된 값·되돌리기 여지.
  free_welcome_days: 7,
  // QTA1124A01: 대표 결정 2026-11-24로 쓰지 않는다(주 단위로 통일). 지우지 않는 이유: 콘솔에 저장된 값·되돌리기 여지.
  free_welcome_daily: 15,
  // QTA1124A01: 대표 결정 2026-11-24로 쓰지 않는다(주 단위로 통일). 지우지 않는 이유: 콘솔에 저장된 값·되돌리기 여지.
  free_daily: 5,
  // QTA1124A01: 대표 결정 2026-11-24로 쓰지 않는다(주 단위로 통일). 지우지 않는 이유: 콘솔에 저장된 값·되돌리기 여지.
  free_monthly: 30,
  // QTA1124A01: 대표 결정 2026-11-24로 쓰지 않는다(주 단위로 통일). 지우지 않는 이유: 콘솔에 저장된 값·되돌리기 여지.
  pro_monthly: 100,
  // QTA1124A01: 대표 결정 2026-11-24로 쓰지 않는다(주 단위로 통일). 지우지 않는 이유: 콘솔에 저장된 값·되돌리기 여지.
  pro_daily: 0,
  pro_weekly: PRO_WEEKLY_LIMIT,         // 유료·베타 주 한도
  pro_lifetime: PRO_LIFETIME_LIMIT,     // 유료 구매 1건당 평생 상한
  spend_month_cap_usd: SPEND_MONTH_CAP_USD, // 월 지출 정지선(달러, UTC 달). 0이면 서버 AI를 바로 멈춘다
  credit_remaining_usd: null,           // 대표가 콘솔에서 읽어 넣는 크레딧 잔액(모르면 null — 그때는 월 상한만 쓴다)
  credit_floor_usd: 50,                 // 크레딧을 이만큼은 남기고 멈춘다
  beta_end_at: 0,                       // 베타 종료 시각(epoch ms). 0이면 종료 예고 없음
  beta_notice_days: 7,                  // 종료 며칠 전에 베타 기기에 한 번 알릴지
  fallback_minutes: 10, // 0이면 내장 AI 즉시 우선
  external_first: true,
  // CRD1128A02(G1, 대표 결정 2026-11-28): Azure는 단가표에 없어 월 지출 정지선에 잡히지 않는다. 단가를 넣기 전에는 끈다.
  azure_fallback: false,
  byo_agent_requires_pro: true, // 대표 결정 2026-11-24: 외부 AI 연결은 Pro·베타만. 배포 순서는 README 「QTA1124A01 배포」
  pro_max_agents: 5,
  claim_lease_minutes: 30,
  // Step 5: 내장 AI 개입 적극도. 확신도가 이 값 이상이고 한 가지만 바꾸면 바로 반영(auto), 아니면 확인 칩. 낮출수록 적극적.
  auto_confidence: 0.85,
  // CRD1128A01 2-1(설계 5-2절): 개입 강도. auto는 이번 달 지출 비율로 절약을 켠다(저장하지 않는 계산값이라 달이 바뀌면 스스로 풀림).
  // normal은 절약 없음, saver는 늘 절약, on_device는 서버 AI 즉시 정지. 어느 것이든 $50 정지선(spend_month_cap_usd)은 그대로다.
  server_ai_mode: "auto",
  guard_warn_ratio: 0.8,   // 주의(화면 배지만)
  guard_saver_ratio: 0.95, // 절약. 1.0이면 사실상 끔
  spend_day_cap_usd: null, // 하루(UTC) 서버 AI 지출 상한. null이면 없음
});

export const SERVER_AI_MODES = Object.freeze(["auto", "normal", "saver", "on_device"]);
/** 절약 모드(설계 5-1절): 장소 도구 왕복 0, 출력 상한 800, 맡긴 일 대신 처리의 모델 호출 멈춤. 사용자 주 한도는 그대로. */
export const SAVER_LIMITS = Object.freeze({ maxTokens: 800, toolRounds: 0 });

const CONFIG_RULES = {
  free_welcome_days: [0, 60], free_welcome_daily: [0, 1000], free_daily: [0, 1000], free_monthly: [0, 30_000],
  pro_monthly: [0, 100_000], pro_daily: [0, 10_000], pro_max_agents: [1, 50], claim_lease_minutes: [1, 240],
  pro_weekly: [0, 1000], pro_lifetime: [0, 100_000], spend_month_cap_usd: [0, 100_000], credit_floor_usd: [0, 100_000],
  beta_end_at: [0, 4_000_000_000_000], beta_notice_days: [0, 60],
};
export const FALLBACK_CHOICES = [0, 3, 10, 30];

/** 받을 수 있는 설정 조각이면 정리한 객체, 아니면 오류 목록. */
export function checkConfigPatch(patch) {
  if (!patch || typeof patch !== "object" || Array.isArray(patch)) return { errors: ["객체여야 합니다"] };
  const out = {}, errors = [];
  for (const [key, value] of Object.entries(patch)) {
    if (CONFIG_RULES[key]) {
      const [low, high] = CONFIG_RULES[key];
      if (Number.isInteger(value) && value >= low && value <= high) out[key] = value; else errors.push(`${key}: ${low}~${high} 정수`);
    } else if (key === "fallback_minutes") {
      if (FALLBACK_CHOICES.includes(value)) out[key] = value; else errors.push(`fallback_minutes: ${FALLBACK_CHOICES.join("/")} 중 하나(0 = 내장 AI 즉시 우선)`);
    } else if (key === "auto_confidence") {
      if (typeof value === "number" && value >= 0.5 && value <= 0.99) out[key] = Math.round(value * 100) / 100; else errors.push("auto_confidence: 0.5~0.99");
    } else if (key === "credit_remaining_usd") {
      if (value === null || (typeof value === "number" && Number.isFinite(value) && value >= 0 && value <= 10_000_000)) out[key] = value === null ? null : Math.round(value * 100) / 100;
      else errors.push("credit_remaining_usd: 0~10,000,000 또는 null(모름)");
    } else if (key === "external_first" || key === "byo_agent_requires_pro" || key === "azure_fallback") {
      if (typeof value === "boolean") out[key] = value; else errors.push(`${key}: true/false`);
    } else if (key === "server_ai_mode") {
      if (SERVER_AI_MODES.includes(value)) out[key] = value; else errors.push(`server_ai_mode: ${SERVER_AI_MODES.join("/")} 중 하나`);
    } else if (key === "guard_warn_ratio" || key === "guard_saver_ratio") {
      const [low, high] = key === "guard_warn_ratio" ? [0.5, 0.95] : [0.8, 1];
      if (typeof value === "number" && value >= low && value <= high) out[key] = Math.round(value * 100) / 100; else errors.push(`${key}: ${low}~${high}`);
    } else if (key === "spend_day_cap_usd") {
      if (value === null || (typeof value === "number" && Number.isFinite(value) && value >= 0 && value <= 1000)) out[key] = value === null ? null : Math.round(value * 100) / 100;
      else errors.push("spend_day_cap_usd: 0~1,000 또는 null(없음)");
    } else errors.push(`${key}: 모르는 항목`);
  }
  return errors.length ? { errors } : { value: out };
}

// 레버가 아닌 운영 상태(같은 표, 같은 SELECT로 읽는다 — 요청 경로의 D1 왕복을 늘리지 않으려고).
const SPEND_STATE = "spend_month";              // {"month":"YYYY-MM","micros":N,"unknown":N,"day":"YYYY-MM-DD","dayMicros":N} 서버 전체 이번 달·오늘(UTC) 추정 지출
const PAUSE_NOTICE = "spend_paused_notified";    // "YYYY-MM": 그 달 정지 알림을 이미 남겼다

/** 레버와 운영 상태를 한 번에 읽는다. { config, spend: {month, micros, unknown}, pausedNotified } */
export async function readSystem(db) {
  const { results } = await db.prepare("SELECT key, value FROM system_ai_config").bind().all();
  const config = { ...AI_CONFIG_DEFAULTS };
  let spend = { month: "", micros: 0, unknown: 0, day: "", dayMicros: 0 }, pausedNotified = "";
  for (const row of results) {
    let value;
    try { value = JSON.parse(row.value); } catch { continue; } // 깨진 값은 기본값
    if (row.key === SPEND_STATE) {
      if (typeof value?.month === "string") {
        spend = {
          month: value.month, micros: Number.isFinite(value.micros) ? value.micros : 0, unknown: Number.isFinite(value.unknown) ? value.unknown : 0,
          day: typeof value.day === "string" ? value.day : "", dayMicros: Number.isFinite(value.dayMicros) ? value.dayMicros : 0,
        };
      }
    } else if (row.key === PAUSE_NOTICE) {
      if (typeof value === "string") pausedNotified = value;
    } else if (Object.hasOwn(AI_CONFIG_DEFAULTS, row.key) && checkConfigPatch({ [row.key]: value }).value) config[row.key] = value;
  }
  return { config, spend, pausedNotified };
}

export async function readConfig(db) {
  return (await readSystem(db)).config;
}

export async function writeConfig(db, patch, now) {
  const checked = checkConfigPatch(patch);
  if (checked.errors) return checked;
  for (const [key, value] of Object.entries(checked.value)) {
    await db.prepare("INSERT INTO system_ai_config (key, value, updated_at) VALUES (?, ?, ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value, updated_at = excluded.updated_at")
      .bind(key, JSON.stringify(value), now).run();
  }
  return { value: await readConfig(db) };
}

// MARK: 월 지출 서킷 브레이커(10절)

/** 지출을 세는 달(UTC). 사용자 시간대를 따라가면 월 경계가 흔들린다. */
export const spendMonth = (now) => new Date(now).toISOString().slice(0, 7);
/** 하루 상한을 세는 날(UTC). 달과 같은 기준이라 달이 바뀌면 날도 바뀐다. */
export const spendDay = (now) => new Date(now).toISOString().slice(0, 10);

/**
 * 이번 달 지출과 유효 임계, 개입 수준(CRD1128A01 2-1). 임계 = min(월 상한, 크레딧 잔액 − 남길 몫) 가운데 아는 값.
 * level: normal → warn(주의, 배지만) → saver(절약) → paused(정지). pauseReason: month(월 임계) | day(하루 상한) | mode(on_device).
 * 절약은 저장하지 않는 계산값이다: 달이 바뀌어 지출을 0부터 다시 세면 스스로 풀린다.
 */
export function budgetState(system, config, now) {
  const month = spendMonth(now);
  const same = system.spend.month === month;
  const micros = same ? system.spend.micros : 0;
  const day = spendDay(now);
  const dayMicros = system.spend.day === day ? system.spend.dayMicros ?? 0 : 0;
  const caps = [config.spend_month_cap_usd];
  if (typeof config.credit_remaining_usd === "number") caps.push(config.credit_remaining_usd - config.credit_floor_usd);
  const capUsd = Math.min(...caps);
  const capMicros = capUsd * MICROS_PER_USD;
  const ratio = capMicros > 0 ? micros / capMicros : 1;
  const mode = SERVER_AI_MODES.includes(config.server_ai_mode) ? config.server_ai_mode : "auto";
  const dayCapUsd = typeof config.spend_day_cap_usd === "number" ? config.spend_day_cap_usd : null;
  const pauseReason = micros >= capMicros ? "month"
    : dayCapUsd !== null && dayMicros >= dayCapUsd * MICROS_PER_USD ? "day"
    : mode === "on_device" ? "mode" : null;
  const saver = !pauseReason && (mode === "saver" || (mode === "auto" && ratio >= (config.guard_saver_ratio ?? 0.95)));
  const level = pauseReason ? "paused" : saver ? "saver" : ratio >= (config.guard_warn_ratio ?? 0.8) ? "warn" : "normal";
  return {
    month, micros, unknownCalls: same ? system.spend.unknown : 0, capUsd,
    capSource: caps.length > 1 && caps[1] < caps[0] ? "credit" : "month_cap",
    paused: Boolean(pauseReason), pauseReason, saver, level, mode, ratio, day, dayMicros, dayCapUsd,
    notified: system.pausedNotified === month,
  };
}

/** 서버 전체 이번 달 지출에 더한다(한 문장, 달이 바뀌면 0부터). */
export async function addSpend(db, now, { micros = 0, unknown = 0 } = {}) {
  if (micros <= 0 && unknown <= 0) return;
  const month = spendMonth(now);
  // 2-1: 오늘(UTC) 지출도 같은 행에 센다(요청 길의 D1 왕복을 늘리지 않으려고). 날이 바뀌면 오늘 몫만 0부터.
  await db.prepare(
    "INSERT INTO system_ai_config (key, value, updated_at) VALUES (?1, json_object('month', ?2, 'micros', ?3, 'unknown', ?4, 'day', ?6, 'dayMicros', ?3), ?5) "
    + "ON CONFLICT(key) DO UPDATE SET value = CASE WHEN json_extract(system_ai_config.value, '$.month') = ?2 "
    + "THEN json_object('month', ?2, 'micros', COALESCE(json_extract(system_ai_config.value, '$.micros'), 0) + ?3, 'unknown', COALESCE(json_extract(system_ai_config.value, '$.unknown'), 0) + ?4, "
    + "'day', ?6, 'dayMicros', CASE WHEN json_extract(system_ai_config.value, '$.day') = ?6 THEN COALESCE(json_extract(system_ai_config.value, '$.dayMicros'), 0) + ?3 ELSE ?3 END) "
    + "ELSE excluded.value END, updated_at = ?5",
  ).bind(SPEND_STATE, month, micros, unknown, now, spendDay(now)).run();
}

/**
 * 정지에 들어간 달에 한 번만 알린다. 그 달 처음이면 true.
 * 알림은 운영 기록 한 줄(실시간 tail)과 `GET /ai/admin/usage`의 spend 줄이다. 대표 기기로 가는 푸시 길은 서버에 없다(README).
 */
export async function notePause(db, budget, now) {
  const result = await db.prepare(
    "INSERT INTO system_ai_config (key, value, updated_at) VALUES (?1, ?2, ?3) ON CONFLICT(key) DO UPDATE SET value = excluded.value, updated_at = excluded.updated_at WHERE system_ai_config.value <> excluded.value",
  ).bind(PAUSE_NOTICE, JSON.stringify(budget.month), now).run();
  const first = changes(result) === 1;
  if (first) console.warn(JSON.stringify({ ai: "budget_paused", month: budget.month, spentUsd: Math.round(budget.micros / 10_000) / 100, capUsd: budget.capUsd, capSource: budget.capSource }));
  return first;
}

// MARK: 현지 날짜

export function validTimeZone(zone) {
  if (typeof zone !== "string" || zone.length > 64 || !/^[A-Za-z0-9_+\-/]+$/.test(zone)) return false;
  try { new Intl.DateTimeFormat("en-US", { timeZone: zone }); return true; } catch { return false; }
}

function localParts(ms, zone) {
  const parts = Object.fromEntries(new Intl.DateTimeFormat("en-US", {
    timeZone: zone, year: "numeric", month: "2-digit", day: "2-digit", hour: "2-digit", minute: "2-digit", second: "2-digit", hourCycle: "h23",
  }).formatToParts(new Date(ms)).map((part) => [part.type, part.value]));
  return { year: +parts.year, month: +parts.month, day: +parts.day, hour: +parts.hour, minute: +parts.minute, second: +parts.second };
}

/** 그 시각의 현지 날짜 키(YYYY-MM-DD)·달 키(YYYY-MM)·다음 현지 자정. */
export function localClock(ms, zone) {
  const p = localParts(ms, zone);
  const pad = (n) => String(n).padStart(2, "0");
  const offsetAt = (at) => { const q = localParts(at, zone); return Date.UTC(q.year, q.month - 1, q.day, q.hour, q.minute, q.second) - Math.floor(at / 1000) * 1000; };
  const midnight = Date.UTC(p.year, p.month - 1, p.day + 1);
  // 서머타임이 바뀌는 날이 있어 자정 근처의 오프셋으로 한 번 더 맞춘다.
  let next = midnight - offsetAt(ms);
  next = midnight - offsetAt(next);
  return { day: `${p.year}-${pad(p.month)}-${pad(p.day)}`, month: `${p.year}-${pad(p.month)}`, resetAt: next };
}

// MARK: 사용자·쿼터

const NO_CAP = 1_000_000_000;
/** 사용자 줄의 기본 시간대(표의 DEFAULT와 같다). 「모든 데이터 삭제」가 비운 칸(ASR1124A02)도 이것으로 읽는다. */
export const DEFAULT_TIME_ZONE = "Asia/Seoul";
export const userTimeZone = (row) => (validTimeZone(row?.time_zone) ? row.time_zone : DEFAULT_TIME_ZONE);
export const userHash = (master) => sha256Hex(`ai-user|${master}`);
const iso = (ms) => new Date(ms).toISOString();

/** 주인 키로 사용자 줄을 찾고 없으면 만든다(usr_ 발급). 시간대가 오면 갱신한다. */
export async function ensureUser(db, master, now, timeZone) {
  const owner = await userHash(master);
  let row = await db.prepare("SELECT * FROM user_ai_quotas WHERE owner_hash = ?").bind(owner).first();
  if (!row) {
    const zone = validTimeZone(timeZone) ? timeZone : DEFAULT_TIME_ZONE;
    await db.prepare("INSERT OR IGNORE INTO user_ai_quotas (user_id, owner_hash, created_at, time_zone) VALUES (?, ?, ?, ?)").bind(newId("usr"), owner, now, zone).run();
    row = await db.prepare("SELECT * FROM user_ai_quotas WHERE owner_hash = ?").bind(owner).first();
  } else if (validTimeZone(timeZone) && timeZone !== row.time_zone) {
    await db.prepare("UPDATE user_ai_quotas SET time_zone = ? WHERE user_id = ?").bind(timeZone, row.user_id).run();
    row = { ...row, time_zone: timeZone };
  }
  return row;
}

/** Pro 권한(외부 AI 연결·서버 의미 검색·주 100회). 베타 기기는 구매 없이 같은 권한이다(4-4). 판정은 이 함수 하나로만 한다. */
export const hasProAccess = (row) => row?.plan === "pro" || row?.beta_access === 1;

/** 지금 7일 창: 쓴 수와 창 끝. 창이 없거나 지났으면 0이고, 다음 호출이 지금부터 새 창을 연다. */
export function weekWindow(row, now) {
  const started = Number(row.week_started_at) || 0;
  const live = started > 0 && started + WEEK_MS > now;
  return { used: live ? Number(row.week_count) || 0 : 0, endsAt: live ? started + WEEK_MS : now + WEEK_MS };
}

/**
 * 지금 이 사용자에게 걸리는 상한(7-2). 베타 판정은 여기서만 한다: 판매 기록(plan·plan_source·pro_ref)은 그대로 두고
 * 돌려주는 plan만 "pro"다. 평생 축은 구매 1건에 붙어 있으므로 베타·무료에는 없다(lifetime: null).
 */
export function limitsFor(row, config, now) {
  const resetAt = iso(weekWindow(row, now).endsAt);
  if (row.beta_access === 1) return { plan: "pro", beta: true, serverAi: true, scope: "week", weekly: config.pro_weekly, lifetime: null, trial: null, resetAt };
  if (row.plan === "pro") return { plan: "pro", serverAi: true, scope: "week", weekly: config.pro_weekly, lifetime: config.pro_lifetime, trial: null, resetAt };
  const trialEnd = row.created_at + FREE_TRIAL_DAYS * DAY_MS;
  if (now >= trialEnd) {
    return { plan: "free", serverAi: false, reason: "trial_expired", scope: "week", weekly: 0, lifetime: null, trial: { endsAt: iso(trialEnd), daysLeft: 0 }, resetAt: null };
  }
  const daysLeft = Math.max(0, Math.ceil((trialEnd - now) / DAY_MS));
  return { plan: "free", serverAi: true, scope: "week", weekly: FREE_WEEKLY_LIMIT, lifetime: null, trial: { endsAt: iso(trialEnd), daysLeft }, resetAt };
}

/**
 * 사용량 보고(앱 위젯·응답의 quota 블록, 8절). D1 행 하나가 단일 진실이다.
 * scope는 지금 묶는 축이다: 평생 잔여가 주 잔여 이하이면 "lifetime"(리셋 날짜 없음), 아니면 "week".
 * 옛 앱 호환: welcome·daily·monthly를 당분간 같이 낸다(daily = 이번 주, monthly = 평생). 정리는 새 앱 배포 뒤 대표가 정한다.
 */
export function quotaView(row, config, now) {
  const limits = limitsFor(row, config, now);
  const weekUsed = weekWindow(row, now).used;
  const weekLeft = Math.max(0, limits.weekly - weekUsed);
  const lifetimeUsed = limits.lifetime === null ? null : Number(row.lifetime_count) || 0;
  const lifetimeLeft = limits.lifetime === null ? null : Math.max(0, limits.lifetime - lifetimeUsed);
  const lifetimeBinds = lifetimeLeft !== null && lifetimeLeft <= weekLeft;
  const remaining = lifetimeBinds ? lifetimeLeft : weekLeft;
  return {
    format: "bokki-ai-quota", version: 2, userId: row.user_id, plan: limits.plan, ...(limits.beta ? { beta: true } : {}), timeZone: userTimeZone(row),
    serverAi: limits.serverAi, ...(limits.reason ? { reason: limits.reason } : {}),
    scope: lifetimeBinds ? "lifetime" : "week",
    limit: limits.weekly, used: weekUsed, remaining, resetAt: limits.resetAt,
    lifetime: { used: lifetimeUsed, limit: limits.lifetime, remaining: lifetimeLeft },
    trial: limits.trial,
    welcome: null,
    daily: { used: weekUsed, limit: limits.weekly },
    monthly: { used: Number(row.lifetime_count) || 0, limit: limits.lifetime },
    ...(remaining === 0 ? { fallback: "on_device" } : {}),
  };
}

/**
 * 성공한 서버 AI 응답 한 번을 센다(7-2). 한 번의 조건부 UPDATE로 주 수·창 시작·평생 수·이 사용자의 달 지출을 함께 올린다.
 * 창이 지났으면 같은 UPDATE 안에서 지금부터 새 창(0부터). 상한 안이면 바뀐 행, 넘거나 서버 AI가 잠겼으면 null(아무것도 안 바꿈).
 * 창 시각은 epoch 밀리초라 시간대·여행으로 되돌릴 수 없다. 무료·베타는 평생 수를 올리지 않는다.
 */
export async function chargeQuota(db, row, config, now, spend = {}) {
  const limits = limitsFor(row, config, now);
  if (!limits.serverAi) return null;
  const lifetime = limits.lifetime !== null ? 1 : 0;
  return db.prepare(
    "UPDATE user_ai_quotas SET "
    + "week_count = (CASE WHEN week_started_at + ?1 > ?2 THEN week_count ELSE 0 END) + 1, "
    + "week_started_at = (CASE WHEN week_started_at + ?1 > ?2 THEN week_started_at ELSE ?2 END), "
    + "lifetime_count = lifetime_count + ?3, "
    + "spend_micros = (CASE WHEN spend_key = ?4 THEN spend_micros ELSE 0 END) + ?5, "
    + "spend_unknown_calls = (CASE WHEN spend_key = ?4 THEN spend_unknown_calls ELSE 0 END) + ?6, "
    + "spend_key = ?4 "
    + "WHERE user_id = ?7 AND (CASE WHEN week_started_at + ?1 > ?2 THEN week_count ELSE 0 END) < ?8 "
    + "AND lifetime_count + ?3 <= ?9 RETURNING *",
  ).bind(WEEK_MS, now, lifetime, spendMonth(now), spend.micros ?? 0, spend.unknown ?? 0, row.user_id, limits.weekly, lifetime ? limits.lifetime : NO_CAP).first();
}

// MARK: 관문 응답(8절 상태 코드 표). 모두 fallback:"on_device" — 앱은 오류 팝업 없이 기기 AI로 내려간다.

/** 주·평생 한도 소진: 429. 최상위 resetAt은 옛 앱이 읽는 칸이라 남긴다(평생 소진이면 null). */
export const quotaExceeded = (view) => json({
  error: "quota_exceeded", scope: view.scope, fallback: "on_device", plan: view.plan,
  resetAt: view.scope === "week" ? view.resetAt : null, daily: view.daily, monthly: view.monthly, quota: view,
}, 429);

/** 무료 체험 28일 종료: 403 pro_required(trial_expired). */
export const trialExpired = (view) => json({ error: "pro_required", code: "trial_expired", fallback: "on_device", plan: view.plan, quota: view }, 403);

/** 월 지출 임계: 503. 서버 사정을 사용자에게 설명하지 않는다. */
export const budgetPaused = () => json({ error: "budget_paused", code: "budget_paused", fallback: "on_device" }, 503);

/** 분당 상한·동시 1건: 429 rate_limited(Retry-After). */
export const rateLimited = (retryAfter) => tooMany("rate_limited", retryAfter, { fallback: "on_device" });

/** 무료의 외부 AI·서버 검색 접근: 403. */
export const proRequired = () => json({ error: "pro_required", code: "pro_required", message: "외부 AI 연결은 구매 후 사용할 수 있어요." }, 403);

const changes = (result) => result?.meta?.changes ?? result?.changes ?? 0;

/**
 * 외부 AI 연결(커넥터·/mcp·/mcp/<연결 키>·AI 연결 키·OAuth 토큰)의 접근 판정(4-1). 요청 하나에 한 번만 읽고 ctx에 둔다.
 * 레버 byo_agent_requires_pro가 꺼져 있으면 연다(배포 순서용). D1을 읽다 실패하면 막는다(열어 두는 쪽으로 실패하지 않는다).
 * D1 바인딩 자체가 없는 배치(옛 KV 전용 개발 환경)에는 플랜이 없으므로 판정하지 않는다 — 운영 wrangler.toml은 RELAY_DB를 늘 묶는다.
 */
export async function externalAiAccess(ctx) {
  if (ctx.externalAi) return ctx.externalAi;
  const db = ctx.env.RELAY_DB;
  if (!db) return (ctx.externalAi = { ok: true });
  try {
    const row = await ensureUser(db, ctx.master, ctx.now, null);
    const config = await readConfig(db);
    ctx.externalAi = !config.byo_agent_requires_pro || hasProAccess(row) ? { ok: true } : { ok: false, response: proRequired };
  } catch {
    ctx.externalAi = { ok: false, response: () => json({ error: "unavailable" }, 503) };
  }
  return ctx.externalAi;
}

/** 서버 의미 검색(/search/embed·/search/rerank·/search/index·/search/query, 18절)은 Pro·베타만. 막으면 응답, 통과면 null. */
export async function serverSearchDenied(ctx) {
  const db = ctx.env.RELAY_DB;
  if (!db) return json({ error: "unavailable" }, 503);
  try {
    return hasProAccess(await ensureUser(db, ctx.master, ctx.now, null)) ? null : json({ error: "pro_required", code: "pro_required" }, 403);
  } catch {
    return json({ error: "unavailable" }, 503);
  }
}

// MARK: 베타 종료 예고(4-4)

const BETA_END_PUSH = { payload: { aps: { "content-available": 1 }, k: "beta_end" }, pushType: "background", collapseId: "beta_end" };

/**
 * 베타 기기에 종료를 `beta_notice_days`일 전에 한 번 알린다(종류만 실은 조용한 푸시). 이미 알린 기기는 beta_notice_sent로 다시 보내지 않는다.
 * 조건부 UPDATE 한 번이라 동시에 와도 한 번만 간다. 문구·가격·구매 유도는 푸시에 없다(앱이 종류만 보고 정한다).
 */
export async function maybeBetaNotice(ctx, db, row, config, now) {
  if (row.beta_access !== 1 || !config.beta_end_at || row.beta_notice_sent) return false;
  if (now < config.beta_end_at - config.beta_notice_days * DAY_MS || now >= config.beta_end_at) return false;
  const sent = await db.prepare("UPDATE user_ai_quotas SET beta_notice_sent = ? WHERE user_id = ? AND beta_access = 1 AND beta_notice_sent = ''")
    .bind(iso(now).slice(0, 10), row.user_id).run();
  if (changes(sent) !== 1) return false;
  notifyOwner(ctx, BETA_END_PUSH);
  return true;
}

// MARK: 에이전트(Pro 다중 연결)

export const AGENT_LABEL_MAX = 40;

export async function activeAgents(db, userId) {
  const { results } = await db.prepare("SELECT agt_id, label, created_at, last_seen_at FROM agent_tokens WHERE user_id = ? AND revoked_at IS NULL ORDER BY created_at").bind(userId).all();
  return results;
}

/** 외부 에이전트를 등록한다. Pro·베타가 아니면 운영 레버(byo_agent_requires_pro, 기본 켬)로 막고, Pro·베타는 pro_max_agents까지. */
export async function registerAgent(db, row, config, label, now, keyRef = null) {
  const clean = typeof label === "string" ? label.normalize("NFC").replace(/\s+/g, " ").trim() : "";
  if (!clean || [...clean].length > AGENT_LABEL_MAX || /[\u0000-\u001f\u007f]/.test(clean)) return { error: "bad_label" };
  if (!hasProAccess(row) && config.byo_agent_requires_pro) return { error: "pro_required" };
  const current = await activeAgents(db, row.user_id);
  const cap = hasProAccess(row) ? config.pro_max_agents : 1;
  if (current.length >= cap) return { error: "too_many_agents", max: cap };
  const agtId = newId("agt");
  await db.prepare("INSERT INTO agent_tokens (agt_id, user_id, kind, label, key_ref, created_at) VALUES (?, ?, 'external', ?, ?, ?)").bind(agtId, row.user_id, clean, keyRef, now).run();
  return { value: { agtId, label: clean } };
}

export async function revokeAgent(db, userId, agtId, now) {
  if (!isId(agtId, "agt")) return false;
  return changes(await db.prepare("UPDATE agent_tokens SET revoked_at = ? WHERE agt_id = ? AND user_id = ? AND revoked_at IS NULL").bind(now, agtId, userId).run()) === 1;
}

// MARK: 작업 선점·끝내기(중복 방지 3대 안전장치)

/**
 * 작업을 만든다. 같은 req_id는 다시 생기지 않는다(UNIQUE). 외부 에이전트가 있고 외부 우선이면 pending_external로 기다린다.
 * 돌려주는 값: { created, reqId, status }
 */
export async function createTask(db, { userId, taskType, reqId = newId("req"), hasExternal, config, now }) {
  if (!isId(reqId, "req") || !/^[a-z][a-z0-9_]{1,31}$/.test(taskType ?? "")) return { error: "bad_task" };
  const waitExternal = hasExternal && config.external_first && config.fallback_minutes > 0;
  const status = waitExternal ? "pending_external" : "pending";
  const fallbackAt = waitExternal ? now + config.fallback_minutes * 60_000 : null;
  const result = await db.prepare("INSERT OR IGNORE INTO ai_tasks (req_id, user_id, task_type, status, fallback_at, created_at, updated_at) VALUES (?, ?, ?, ?, ?, ?, ?)")
    .bind(reqId, userId, taskType, status, fallbackAt, now, now).run();
  if (changes(result) === 1) return { created: true, reqId, status };
  const existing = await db.prepare("SELECT status FROM ai_tasks WHERE req_id = ?").bind(reqId).first();
  return { created: false, reqId, status: existing?.status ?? null };
}

/**
 * 한 작업을 맡는다. 조건부 UPDATE 한 번이라 둘이 동시에 와도 하나만 이긴다.
 * - 외부 에이전트: pending·pending_external, 또는 선점이 만료된 claimed
 * - 내장 AI: pending, 기다림이 끝난 pending_external, 또는 선점이 만료된 claimed
 * 이기면 { claimed: true, version }을 돌려준다(끝낼 때 이 version을 내야 한다).
 */
// SEC1124A01: userId를 주면 그 사용자의 작업일 때만 바꾼다(req_id만으로 남의 행을 건드리지 않게). 없으면 예전처럼 req_id만.
const ownerClause = (userId, slot) => (userId === undefined || userId === null ? "" : ` AND user_id = ?${slot}`);
const ownerArgs = (userId) => (userId === undefined || userId === null ? [] : [userId]);

export async function claimTask(db, { reqId, agtId, source, now, leaseMs, userId }) {
  if (!isId(reqId, "req") || !isId(agtId, "agt") || !["built_in_ai", "external_agent"].includes(source)) return { claimed: false, error: "bad_claim" };
  const open = source === "external_agent"
    ? "(status IN ('pending', 'pending_external') OR (status = 'claimed' AND claim_until < ?3))"
    : "(status = 'pending' OR (status = 'pending_external' AND fallback_at <= ?3) OR (status = 'claimed' AND claim_until < ?3))";
  const result = await db.prepare(
    `UPDATE ai_tasks SET status = 'claimed', owner_agt_id = ?2, source = ?4, claim_until = ?3 + ?5, version = version + 1, updated_at = ?3 WHERE req_id = ?1 AND ${open}${ownerClause(userId, 6)}`,
  ).bind(reqId, agtId, now, source, leaseMs, ...ownerArgs(userId)).run();
  if (changes(result) !== 1) {
    // SEC1130A01: 실패 이유를 고를 때도 같은 사용자 조건으로만 읽는다(남의 req_id 상태가 새지 않게).
    const row = await db.prepare(`SELECT status, owner_agt_id FROM ai_tasks WHERE req_id = ?1${ownerClause(userId, 2)}`).bind(reqId, ...ownerArgs(userId)).first();
    return { claimed: false, error: !row ? "no_task" : row.status === "pending_external" ? "waiting_external" : ["done", "failed"].includes(row.status) ? "already_finished" : "taken" };
  }
  const row = await db.prepare("SELECT version FROM ai_tasks WHERE req_id = ?").bind(reqId).first();
  return { claimed: true, version: row.version };
}

/** 이 AI가 맡을 수 있는 작업을 limit개까지 맡는다(각각 원자적으로). */
export async function claimDue(db, { userId, agtId, source, now, leaseMs, limit = 5 }) {
  const open = source === "external_agent"
    ? "(status IN ('pending', 'pending_external') OR (status = 'claimed' AND claim_until < ?2))"
    : "(status = 'pending' OR (status = 'pending_external' AND fallback_at <= ?2) OR (status = 'claimed' AND claim_until < ?2))";
  const { results } = await db.prepare(`SELECT req_id FROM ai_tasks WHERE user_id = ?1 AND ${open} ORDER BY created_at LIMIT ?3`).bind(userId, now, limit).all();
  const won = [];
  for (const { req_id: reqId } of results) {
    const outcome = await claimTask(db, { reqId, agtId, source, now, leaseMs, userId });
    if (outcome.claimed) won.push({ reqId, version: outcome.version });
  }
  return won;
}

/** 맡은 AI가 version을 맞춰 끝낸다. 다른 AI·옛 version·이미 끝난 작업은 바꾸지 못한다(완료 잠금 + 낙관적 락). */
export async function finishTask(db, { reqId, agtId, version, status, now, userId }) {
  if (!["done", "failed"].includes(status) || !Number.isInteger(version)) return { ok: false, error: "bad_finish" };
  const result = await db.prepare(
    "UPDATE ai_tasks SET status = ?1, version = version + 1, updated_by_agt_id = ?2, claim_until = NULL, updated_at = ?3 WHERE req_id = ?4 AND owner_agt_id = ?2 AND status = 'claimed' AND version = ?5" + ownerClause(userId, 6),
  ).bind(status, agtId, now, reqId, version, ...ownerArgs(userId)).run();
  if (changes(result) === 1) return { ok: true, version: version + 1 };
  const row = await db.prepare("SELECT status, owner_agt_id, version FROM ai_tasks WHERE req_id = ?").bind(reqId).first();
  if (!row) return { ok: false, error: "no_task" };
  if (["done", "failed"].includes(row.status)) return { ok: false, error: "already_finished" };
  if (row.owner_agt_id !== agtId) return { ok: false, error: "not_claimer" };
  return { ok: false, error: "version_conflict", version: row.version };
}

/** 사용자가 명시적으로 다시 해 달라고 할 때만, 끝난 작업을 다시 연다. */
export async function reopenTask(db, { reqId, userId, now }) {
  const result = await db.prepare("UPDATE ai_tasks SET status = 'pending', owner_agt_id = NULL, source = NULL, fallback_at = NULL, claim_until = NULL, version = version + 1, updated_at = ?1 WHERE req_id = ?2 AND user_id = ?3 AND status IN ('done', 'failed')")
    .bind(now, reqId, userId).run();
  return changes(result) === 1;
}

// MARK: 라우팅 카운터(5-3). 이름은 readDaily가 받는 모양(소문자·숫자·줄표)으로.

export const ROUTE_CODES = ["expense", "bubble", "plan", "classify", "short_summary", "parse", "normalize", "freeform", "travel", "long_context", "cross_app", "other"];
export const ROUTE_COUNTER = "global:ai-route";
export const routeCounter = (prefix, reason) => `${prefix}-${reason.replace(/_/g, "-")}`;
/** 앱이 실어 보낸 route.reason. 모르는 값·없는 값은 other. */
export const routeReason = (route) => (ROUTE_CODES.includes(route?.reason) ? route.reason : "other");

/** 서버로 온 요청(ai-route-…)·체험 종료로 막은 요청(ai-blocked-…)을 사유별로 하루 수에 1 더한다. 세지 못해도 요청은 막지 않는다. */
export async function countRoute(env, prefix, reason, now) {
  try {
    await userState(env, ROUTE_COUNTER).call("countDaily", { name: routeCounter(prefix, reason), limit: Number.MAX_SAFE_INTEGER, now });
  } catch { /* 감사 수는 답보다 덜 중요하다 */ }
}

// MARK: 운영자 보기(10-2·5-3·4-4)

const usd = (micros) => Math.round(micros / 10_000) / 100;

/** 이번 달 지출 한 줄. 크레딧 잔액은 대표가 넣은 값만 쓰고 짐작하지 않는다. */
function spendView(budget) {
  const spent = usd(budget.micros);
  const unknown = budget.unknownCalls ? ` · 확인 불가 ${budget.unknownCalls}회` : "";
  const state = budget.pauseReason === "month" ? " · 정지됨 · 대표 확인 필요"
    : budget.pauseReason === "day" ? ` · 오늘 상한 $${budget.dayCapUsd}에 닿아 정지(내일 UTC에 풀림)`
    : budget.pauseReason === "mode" ? " · 서버 AI 끔(개입 강도 on_device)"
    : budget.saver ? ` · 절약 모드 · 정지선 $${budget.capUsd}` : ` · 정지선 $${budget.capUsd}`;
  return {
    month: budget.month, usd: spent, micros: budget.micros, unknownCalls: budget.unknownCalls, capUsd: budget.capUsd, capSource: budget.capSource, paused: budget.paused,
    pauseReason: budget.pauseReason, level: budget.level, mode: budget.mode, dayUsd: usd(budget.dayMicros), dayCapUsd: budget.dayCapUsd,
    line: `이번 달 서버 AI 지출 $${spent.toFixed(2)}${unknown}${state}`,
  };
}

/**
 * 라우팅 감사(5-3): 지난 7일 기기 보고(기기에서 끝남·차단된 서버 요청, 사유별)와 서버가 끝낸 /ai/command 작업 수, 오늘 서버 카운터.
 * 「무료가 서버로 새는지」를 이 숫자로 본다. 표·카운터를 읽지 못하면 그 칸만 null이다.
 */
async function routeAudit(env, db, now) {
  const since = iso(now - 7 * DAY_MS).slice(0, 10);
  let device = null, server = null, today = null;
  try {
    const rows = (await db.prepare("SELECT route, reason, SUM(count) AS n FROM device_ai_route_daily WHERE day >= ? GROUP BY route, reason").bind(since).all()).results ?? [];
    device = { onDevice: {}, serverBlocked: {} };
    for (const row of rows) device[row.route === "on_device" ? "onDevice" : "serverBlocked"][row.reason] = Number(row.n);
  } catch { device = null; }
  try {
    const row = await db.prepare("SELECT COUNT(*) AS n FROM ai_tasks WHERE task_type IN ('command', 'command_answered', 'command_followup') AND status = 'done' AND updated_at >= ?").bind(now - 7 * DAY_MS).first();
    server = Number(row?.n ?? 0);
  } catch { server = null; }
  try {
    const counter = userState(env, ROUTE_COUNTER);
    const names = (prefix) => ROUTE_CODES.map((reason) => routeCounter(prefix, reason));
    const served = await counter.call("readDaily", { names: names("ai-route"), now });
    const blocked = await counter.call("readDaily", { names: names("ai-blocked"), now });
    if (served.ok && blocked.ok) {
      today = { served: {}, blocked: {} };
      for (const reason of ROUTE_CODES) {
        const a = served.counts[routeCounter("ai-route", reason)], b = blocked.counts[routeCounter("ai-blocked", reason)];
        if (a) today.served[reason] = a;
        if (b) today.blocked[reason] = b;
      }
    }
  } catch { today = null; }
  const sum = (object) => Object.values(object ?? {}).reduce((a, b) => a + b, 0);
  const blockedList = Object.entries(device?.serverBlocked ?? {}).map(([reason, n]) => `${reason} ${n}`).join(", ");
  const deviceCount = device ? sum(device.onDevice) : "?";
  const blockedCount = device ? sum(device.serverBlocked) : "?";
  return {
    since, device, server, today,
    line: `지난 7일: 기기 ${deviceCount}건 / 서버 ${server ?? "?"}건 / 차단된 서버 요청 ${blockedCount}건${blockedList ? `(${blockedList})` : ""}`,
  };
}

const OWNER_HASH = /^[0-9a-f]{8,64}$/;

/** GET: 베타 기기 수·불투명 ID 목록. POST {userId | ownerHash, on}: 베타 플래그 하나를 켜고 끈다. 사람 정보는 받지도 두지도 않는다. */
async function betaAdmin(request, db, now) {
  if (request.method === "GET") {
    const { results } = await db.prepare("SELECT user_id, beta_updated_at FROM user_ai_quotas WHERE beta_access = 1 ORDER BY beta_updated_at").bind().all();
    return json({ format: "bokki-ai-beta", version: 1, count: results.length, users: results.map((r) => ({ userId: r.user_id, updatedAt: r.beta_updated_at ? iso(r.beta_updated_at) : null })) }, 200, { "cache-control": "no-store" });
  }
  if (request.method !== "POST") return json({ error: "method_not_allowed" }, 405, { allow: "GET, POST" });
  const body = await readBody(request);
  if (body.error) return body.error;
  const { userId, ownerHash, on } = body.value ?? {};
  if (typeof on !== "boolean" || (userId === undefined) === (ownerHash === undefined)) return json({ error: "bad_beta" }, 422);
  if (userId !== undefined && !isId(userId, "usr")) return json({ error: "bad_beta" }, 422);
  if (ownerHash !== undefined && !(typeof ownerHash === "string" && OWNER_HASH.test(ownerHash))) return json({ error: "bad_beta" }, 422);
  let target = userId;
  if (ownerHash !== undefined) {
    // 앞 8자 이상이면 받는다. 둘 이상 맞으면 고르지 않는다.
    const { results } = await db.prepare("SELECT user_id FROM user_ai_quotas WHERE substr(owner_hash, 1, ?) = ? LIMIT 2").bind(ownerHash.length, ownerHash).all();
    if (results.length > 1) return json({ error: "ambiguous_owner" }, 409);
    target = results[0]?.user_id;
    if (!target) return json({ error: "no_user" }, 404);
  }
  // 켜고 끌 때마다 종료 예고 표시를 비운다(다시 켜면 다시 한 번 알린다). 판매 기록(plan·plan_source·pro_ref·lifetime_count)은 건드리지 않는다.
  const result = await db.prepare("UPDATE user_ai_quotas SET beta_access = ?, beta_updated_at = ?, beta_notice_sent = '' WHERE user_id = ?").bind(on ? 1 : 0, now, target).run();
  return changes(result) === 1 ? json({ ok: true, userId: target, beta: on }, 200) : json({ error: "no_user" }, 404);
}

// MARK: 라우트

const unavailable = () => json({ error: "unavailable" }, 503);

/** GET /ai/quota?tz=Asia/Seoul (주인 키): 앱 위젯의 출처(quotaView v2). 읽기 전용이라 카운터를 올리지 않는다. 처음 부르면 usr_ ID가 생긴다. */
export async function quotaRoute(request, ctx) {
  const db = ctx.env.RELAY_DB;
  if (!db) return unavailable();
  const tz = new URL(request.url).searchParams.get("tz");
  if (tz !== null && !validTimeZone(tz)) return json({ error: "bad_time_zone" }, 422);
  const row = await ensureUser(db, ctx.master, ctx.now, tz);
  const config = await readConfig(db);
  await maybeBetaNotice(ctx, db, row, config, ctx.now);
  return json(quotaView(row, config, ctx.now), 200, { "cache-control": "no-store" });
}

/** 구매 참조: SHA-256("pro|" + 거래 ID) 앞 32자. 원타임 구매는 복원해도 같은 originalTransactionId라 그것을 먼저 쓴다. 원문은 남기지 않는다. */
export async function purchaseRef(tx) {
  const id = tx?.originalTransactionId ?? tx?.transactionId;
  return typeof id === "string" && id || typeof id === "number" ? (await sha256Hex(`pro|${id}`)).slice(0, 32) : null;
}

/**
 * POST /ai/plan/app-store (주인 키) {signedTransaction}: StoreKit 2 서명 거래로 Pro를 켠다(PRO1123A01).
 * 서버가 Apple 인증서 사슬·서명·묶음 ID·상품 ID를 직접 확인한다. 환불된 거래면 App Store로 켠 Pro만 끈다(운영자가 켠 것은 두기).
 */
export async function appStorePlanRoute(request, ctx, verify = verifySignedTransaction) {
  const db = ctx.env.RELAY_DB;
  if (!db) return unavailable();
  const body = await readBody(request);
  if (body.error) return body.error;
  const verified = await verify(body.value?.signedTransaction, { now: ctx.now });
  if (!verified.ok) return json({ error: "bad_transaction", reason: verified.error }, 422);
  const row = await ensureUser(db, ctx.master, ctx.now, null);
  const tx = verified.transaction;
  if (tx?.bundleId !== "com.taption.plan" || tx?.productId !== "com.taption.plan.pro") return json({ error: "wrong_product" }, 422);
  if (grantsPro(tx)) {
    // QTA1124A01 7-5: 새 구매 참조면 평생 5,200회를 새로 시작한다(주 창도 비운다). 같은 참조의 재검증(앱 시작마다)은 아무것도 되돌리지 않는다.
    const ref = await purchaseRef(tx);
    if (ref && ref !== row.pro_ref) {
      await db.prepare("UPDATE user_ai_quotas SET plan = 'pro', plan_source = 'app_store', pro_ref = ?, lifetime_count = 0, week_count = 0, week_started_at = 0 WHERE user_id = ?").bind(ref, row.user_id).run();
    } else if (row.plan !== "pro") {
      await db.prepare("UPDATE user_ai_quotas SET plan = 'pro', plan_source = 'app_store' WHERE user_id = ?").bind(row.user_id).run();
    }
    const fresh = await db.prepare("SELECT * FROM user_ai_quotas WHERE user_id = ?").bind(row.user_id).first();
    return json(quotaView(fresh, await readConfig(db), ctx.now), 200);
  }
  // 환불: plan만 free로. pro_ref·lifetime_count는 그대로 둔다(다시 사면 새 참조라 그때 새로 시작한다).
  if (row.plan === "pro" && row.plan_source === "app_store") {
    await db.prepare("UPDATE user_ai_quotas SET plan = 'free' WHERE user_id = ? AND plan_source = 'app_store'").bind(row.user_id).run();
  }
  return json({ error: "revoked" }, 409);
}

/** /ai/agents (주인 키): GET 목록, POST {label} 등록, DELETE ?id=agt_… 해제. */
export async function agentsRoute(request, ctx) {
  const db = ctx.env.RELAY_DB;
  if (!db) return unavailable();
  const row = await ensureUser(db, ctx.master, ctx.now, null);
  if (request.method === "GET") {
    // 외부 AI 연결이 잠긴 사용자에게는 연결 이름·개수를 보이지 않는다(행은 지우지 않는다 — 다시 열면 그대로 보인다).
    const config = await readConfig(db);
    const locked = config.byo_agent_requires_pro && !hasProAccess(row);
    const agents = locked ? [] : await activeAgents(db, row.user_id);
    return json({ format: "bokki-ai-agents", version: 1, plan: hasProAccess(row) ? "pro" : row.plan, agents: agents.map((a) => ({ agtId: a.agt_id, label: a.label, createdAt: new Date(a.created_at).toISOString() })) }, 200);
  }
  if (request.method === "POST") {
    const body = await readBody(request);
    if (body.error) return body.error;
    const outcome = await registerAgent(db, row, await readConfig(db), body.value?.label, ctx.now);
    if (outcome.error === "pro_required") return json({ error: "pro_required", code: "pro_required", plan: row.plan, message: "외부 AI 연결은 구매 후 사용할 수 있어요." }, 403);
    if (outcome.error === "too_many_agents") return json({ error: "too_many_agents", max: outcome.max }, 409);
    if (outcome.error) return json({ error: outcome.error }, 422);
    return json({ ok: true, ...outcome.value }, 201);
  }
  if (request.method === "DELETE") {
    const id = new URL(request.url).searchParams.get("id");
    return (await revokeAgent(db, row.user_id, id, ctx.now)) ? json(null, 204) : json({ error: "no_agent" }, 404);
  }
  return json({ error: "method_not_allowed" }, 405);
}

/** 운영자 토큰 길: /ai/admin/config (GET·PUT), /ai/admin/plan (POST {userId, plan}), /ai/admin/usage (GET), /ai/admin/beta (GET·POST, QTA1124A01), /ai/admin/ping (GET, AIG1123A01). */
export async function adminRoute(request, env, url, now) {
  const token = env.CLASSIFIER_ADMIN_TOKEN;
  const db = env.RELAY_DB;
  if (typeof token !== "string" || token.length < 32 || !db) return unavailable();
  const given = /^Bearer (.+)$/.exec(request.headers.get("authorization") ?? "")?.[1];
  if (!sameText(given, token)) return json({ error: "unauthorized" }, 401);
  const path = url.pathname;
  if (path === "/ai/admin/config") {
    if (request.method === "GET") return json({ format: "bokki-ai-config", version: 1, config: await readConfig(db), defaults: AI_CONFIG_DEFAULTS }, 200);
    if (request.method === "PUT") {
      const body = await readBody(request);
      if (body.error) return body.error;
      const written = await writeConfig(db, body.value, now);
      return written.errors ? json({ error: "bad_config", errors: written.errors }, 422) : json({ ok: true, config: written.value }, 200);
    }
    return json({ error: "method_not_allowed" }, 405, { allow: "GET, PUT" });
  }
  if (path === "/ai/admin/plan") {
    if (request.method !== "POST") return json({ error: "method_not_allowed" }, 405, { allow: "POST" });
    const body = await readBody(request);
    if (body.error) return body.error;
    const { userId, plan } = body.value ?? {};
    if (!isId(userId, "usr") || !["free", "pro"].includes(plan)) return json({ error: "bad_plan" }, 422);
    const result = await db.prepare("UPDATE user_ai_quotas SET plan = ?, plan_source = 'manual' WHERE user_id = ?").bind(plan, userId).run();
    return changes(result) === 1 ? json({ ok: true, userId, plan }, 200) : json({ error: "no_user" }, 404);
  }
  if (path === "/ai/admin/usage") {
    if (request.method !== "GET") return json({ error: "method_not_allowed" }, 405, { allow: "GET" });
    const users = await db.prepare("SELECT plan, COUNT(*) AS n FROM user_ai_quotas GROUP BY plan").bind().all();
    const tasks = await db.prepare("SELECT status, COALESCE(source, '') AS source, COUNT(*) AS n FROM ai_tasks GROUP BY status, source").bind().all();
    const agents = await db.prepare("SELECT COUNT(*) AS n FROM agent_tokens WHERE revoked_at IS NULL").bind().first();
    const beta = await db.prepare("SELECT COUNT(*) AS n FROM user_ai_quotas WHERE beta_access = 1").bind().first();
    // 4-1: 지금 Free(베타 아님)인데 외부 에이전트가 연결된 사용자 수(개수만, 식별자 없이).
    const freeWithAgents = await db.prepare("SELECT COUNT(DISTINCT q.user_id) AS n FROM user_ai_quotas q JOIN agent_tokens a ON a.user_id = q.user_id WHERE a.revoked_at IS NULL AND q.plan <> 'pro' AND q.beta_access = 0").bind().first();
    const system = await readSystem(db);
    const budget = budgetState(system, system.config, now);
    return json({
      format: "bokki-ai-usage", version: 2,
      users: Object.fromEntries(users.results.map((r) => [r.plan, r.n])),
      beta: beta?.n ?? 0,
      freeWithAgents: freeWithAgents?.n ?? 0,
      tasks: tasks.results.map((r) => ({ status: r.status, source: r.source || null, count: r.n })),
      agents: agents?.n ?? 0,
      spend: spendView(budget),
      routes: await routeAudit(env, db, now),
    }, 200, { "cache-control": "no-store" });
  }
  if (path === "/ai/admin/beta") return betaAdmin(request, db, now);
  if (path === "/ai/admin/ping") {
    if (request.method !== "GET") return json({ error: "method_not_allowed" }, 405, { allow: "GET" });
    return json(await pingRoute(env, { now }), 200, { "cache-control": "no-store" });
  }
  const learning = await learningAdmin(request, env, url, now);
  return learning ?? json({ error: "not_found" }, 404);
}
