// AIG1122A01 Step 5: 암호화 학습 루프(설계서 4·10절 C·11절).
//   - 학습은 사용자가 「비식별 패턴 학습」을 켠 요청만(앱이 consent.learning=true로 보냄, 기본 꺼짐).
//   - 남기는 것: 의도·확신도·실행 단계·명령 종류, 지출이면 가게 이름(숫자는 #)·분류, 숫자를 #로 바꾼 짧은 발화. 사용자 번호 대신 학습 전용 해시.
//   - 본문은 AES-256-GCM으로 봉인(키: 비밀값 AI_LEARNING_KEY에서 HKDF). 키가 없으면 아무것도 남기지 않는다(평문 저장 없음).
//   - 풀기는 운영자 맥의 야간 배치(tools/admin-console/ai-learning-nightly.mjs)가 같은 키로 한다. Worker는 봉인한 채 넘긴다.
//   - 배치가 만든 가맹점 규칙 후보(merchant_rules)는 운영 페이지에서 승인(active)해야 앱의 1단(GET /ai/rules)으로 나간다.
import { budgetState, ensureUser, isId, newId, readSystem } from "./ai-core.js";
import { encryptBytes, sha256Hex } from "./crypto.js";
import { EXPENSE_CATEGORIES } from "./validate.js";
import { json, readBody } from "./http.js";

export const LEARNING_LIMITS = {
  textChars: 200,
  titleChars: 40,
  actions: 10,
  exportMax: 500,
  rulesPerPost: 200,
  publicRules: 2000,
  patternChars: 40,
  feedbackTextChars: 80,
  trendWeeks: 4,
};
export const RULE_CATEGORIES = EXPENSE_CATEGORIES; // 앱 가계부 분류와 같은 값
const RULE_SOURCES = ["claude_nightly", "manual", "external_agent"];
const RULE_STATUSES = ["candidate", "active", "retired"];
const encoder = new TextEncoder();

/** 숫자는 #로(금액·번호·시각이 학습에 남지 않게), 길이는 자른다. */
export const maskDigits = (text, max) => (typeof text === "string" ? text.replace(/\d/g, "#").replace(/\s+/g, " ").trim().slice(0, max) : undefined);

export const learningConfigured = (env) => typeof env.AI_LEARNING_KEY === "string" && env.AI_LEARNING_KEY.length >= 32;

async function learningKey(secret) {
  const material = await crypto.subtle.importKey("raw", encoder.encode(secret), "HKDF", false, ["deriveKey"]);
  return crypto.subtle.deriveKey(
    { name: "HKDF", hash: "SHA-256", salt: encoder.encode("bokki-ai-learning-v1"), info: encoder.encode("ai-learning") },
    material, { name: "AES-GCM", length: 256 }, false, ["encrypt", "decrypt"],
  );
}

/** 사용자 번호(usr_)와 이어지지 않는 학습 전용 해시. */
export const learningUserHash = async (userId) => (await sha256Hex(`ai-learning|${userId}`)).slice(0, 32);

/** /ai/command 결과에서 비식별 패턴만 뽑는다. */
export function commandPattern(parsed, shaped) {
  const actions = (shaped.commands ?? []).slice(0, LEARNING_LIMITS.actions).map((c) => {
    const out = { action: c.action };
    if (c.action === "addExpense") {
      const title = maskDigits(c.title, LEARNING_LIMITS.titleChars);
      if (title) out.title = title;
      if (typeof c.category === "string") out.category = c.category;
      if (typeof c.kind === "string") out.kind = c.kind;
    }
    return out;
  });
  return {
    v: 1, kind: "command",
    text: maskDigits(parsed.text, LEARNING_LIMITS.textChars),
    intent: shaped.intent, confidence: shaped.confidence, execution: shaped.execution,
    actions, draft: Boolean(shaped.draft),
  };
}

/** 봉인해 한 번만 넣는다(같은 id는 무시). 키가 없으면 false. */
export async function recordLearningEvent(env, { id, userId, agtId, source, taskType, pattern, now }) {
  const db = env.RELAY_DB;
  if (!db || !learningConfigured(env) || !isId(id, "req")) return false;
  const key = await learningKey(env.AI_LEARNING_KEY);
  const sealed = await encryptBytes(key, `ai-learning|${id}`, encoder.encode(JSON.stringify(pattern)));
  const result = await db.prepare(
    "INSERT OR IGNORE INTO ai_learning_events (id, user_hash, agt_id, source, task_type, sealed, created_at) VALUES (?, ?, ?, ?, ?, ?, ?)",
  ).bind(id, await learningUserHash(userId), agtId, source, taskType, JSON.stringify(sealed), now).run();
  return (result?.meta?.changes ?? 0) === 1;
}

// MARK: 외부 AI가 끝낸 일(AIG1126A01, 설계서 10절 C)

/** 학습에 남길 글이 있는 일 종류. 나머지(노선·병합·체류)는 종류·결과만 남긴다. */
export const TASK_TEXT_KINDS = ["payment_text", "receipt_text", "payment_rule", "notification_review"];
export const EXTERNAL_AGENT = "agt_RemoteAgentsXYZ2"; // 외부 AI 몫을 한데 묶는 표시(연결별 id는 남기지 않는다)

/** 앱 일(AI 확인 목록)의 비식별 패턴. 글·결과는 숫자를 #로 바꿔 짧게, 명령은 개수만. */
export function taskPattern({ kind, status, text, result, outcome }) {
  return {
    v: 1, kind: "task", taskKind: kind, status,
    ...(TASK_TEXT_KINDS.includes(kind) && maskDigits(text, LEARNING_LIMITS.textChars) ? { text: maskDigits(text, LEARNING_LIMITS.textChars) } : {}),
    ...(maskDigits(result, LEARNING_LIMITS.textChars) ? { result: maskDigits(result, LEARNING_LIMITS.textChars) } : {}),
    commands: outcome?.commandIds?.length ?? 0, ...(outcome?.needsUser ? { needsUser: true } : {}),
  };
}

/** /ai/tasks 종류 이름을 ai_tasks.task_type으로(bg_ 접두사). */
export const backgroundTaskType = (kind) => "bg_" + (typeof kind === "string" && /^[a-z_]{1,24}$/.test(kind) ? kind : "other");

/**
 * 외부 AI가 /tasks/result로 끝낸 일. ai_tasks에 한 줄(운영 통계의 외부 몫)을 남기고, 앱이 학습 동의를 실어 올린 일이면
 * 비식별 패턴을 봉인해 남긴다. D1이 없으면 아무것도 하지 않는다.
 */
export async function noteExternalTask(ctx, { kind, status, learn, text, result, outcome }) {
  const db = ctx.env.RELAY_DB;
  if (!db || !kind || (status !== "done" && status !== "failed" && status !== "asked")) return;
  const user = await ensureUser(db, ctx.master, ctx.now);
  const reqId = newId("req");
  const finished = status === "failed" ? "failed" : "done";
  await db.prepare(
    "INSERT OR IGNORE INTO ai_tasks (req_id, user_id, task_type, status, source, owner_agt_id, updated_by_agt_id, created_at, updated_at) VALUES (?, ?, ?, ?, 'external_agent', ?, ?, ?, ?)",
  ).bind(reqId, user.user_id, backgroundTaskType(kind), finished, EXTERNAL_AGENT, EXTERNAL_AGENT, ctx.now, ctx.now).run();
  if (learn) {
    await recordLearningEvent(ctx.env, {
      id: reqId, userId: user.user_id, agtId: EXTERNAL_AGENT, source: "external_agent", taskType: backgroundTaskType(kind),
      pattern: taskPattern({ kind, status, text, result, outcome }), now: ctx.now,
    });
  }
}

// MARK: 오답 노트(사용자가 AI 결과를 고침)

const FEEDBACK_FIELDS = (value) => {
  if (!value || typeof value !== "object") return null;
  const out = {};
  if (typeof value.action === "string" && /^[a-zA-Z]{1,32}$/.test(value.action)) out.action = value.action;
  const title = maskDigits(value.title, LEARNING_LIMITS.titleChars);
  if (title) out.title = title;
  if (typeof value.category === "string" && /^[a-z_]{1,24}$/.test(value.category)) out.category = value.category;
  if (typeof value.mode === "string" && /^[a-z_]{1,24}$/.test(value.mode)) out.mode = value.mode;
  // AIG1126A01: 이동 수단 교정의 노선(버스 번호·호선)과 음성 실패의 들은 말·다시 한 말. 숫자는 노선만 남기고 글에서는 가린다.
  if (typeof value.line === "string" && value.line.trim() && value.line.length <= 20) out.line = value.line.trim();
  const text = maskDigits(value.text, LEARNING_LIMITS.feedbackTextChars);
  if (text) out.text = text;
  return Object.keys(out).length ? out : null;
};

/** 오답 노트 칸 하나의 봉인 AAD. 야간 배치(tools/admin-console/ai-learning.mjs)가 같은 값으로 푼다. */
export const feedbackAad = (userHash, createdAt, field) => `ai-feedback|${userHash}|${createdAt}|${field}`;

/** POST /ai/feedback (주인 키). 학습 동의가 있을 때만 앱이 보낸다. 가게 이름·분류·이동 수단만 받는다. */
export async function feedbackRoute(ctx, body) {
  const db = ctx.env.RELAY_DB;
  if (!db) return json({ error: "unavailable" }, 503);
  if (body?.format !== "bokki-ai-feedback" || body?.version !== 1) return json({ error: "bad_format" }, 400);
  if (body.consent?.learning !== true) return json({ error: "no_consent" }, 403);
  const taskType = typeof body.taskType === "string" && /^[a-z_]{1,24}$/.test(body.taskType) ? body.taskType : null;
  const before = FEEDBACK_FIELDS(body.aiOutput);
  const after = FEEDBACK_FIELDS(body.corrected);
  if (!taskType || !before || !after) return json({ error: "bad_feedback" }, 422);
  // 학습 이벤트와 같이 봉인해서만 남긴다. 키가 없으면 받기만 하고 남기지 않는다(평문 저장 없음).
  if (!learningConfigured(ctx.env)) return json({ ok: true, stored: false }, 202);
  const user = await ensureUser(db, ctx.master, ctx.now);
  const userHash = await learningUserHash(user.user_id);
  const key = await learningKey(ctx.env.AI_LEARNING_KEY);
  const sealField = async (field, value) => JSON.stringify(await encryptBytes(key, feedbackAad(userHash, ctx.now, field), encoder.encode(JSON.stringify(value))));
  await db.prepare(
    "INSERT INTO ai_feedback_logs (user_hash, task_type, ai_output, user_corrected_output, anonymized_context, created_at) VALUES (?, ?, ?, ?, NULL, ?)",
  ).bind(userHash, taskType, await sealField("ai_output", before), await sealField("user_corrected_output", after), ctx.now).run();
  return json({ ok: true, stored: true }, 201);
}

// MARK: 앱 1단 규칙

/** GET /ai/rules (검색 범위). 승인된 가맹점 규칙만. 앱은 이 사전으로 서버 AI 없이 바로 분류한다. */
export async function publicRules(env) {
  const db = env.RELAY_DB;
  if (!db) return json({ error: "unavailable" }, 503);
  const { results } = await db.prepare(
    "SELECT pattern, normalized_title, category, confidence, updated_at FROM merchant_rules WHERE status = 'active' ORDER BY hit_count DESC, pattern LIMIT ?",
  ).bind(LEARNING_LIMITS.publicRules).all();
  return json({
    format: "bokki-merchant-rules", version: 1,
    rules: results.map((r) => ({ pattern: r.pattern, title: r.normalized_title, category: r.category, confidence: r.confidence })),
    updatedAt: results.reduce((max, r) => Math.max(max, r.updated_at), 0),
  }, 200, { "cache-control": "public, max-age=3600" });
}

// MARK: 운영자 경로

export function checkRule(raw, now) {
  const pattern = typeof raw?.pattern === "string" ? raw.pattern.trim().toLowerCase() : "";
  const title = typeof raw?.title === "string" ? raw.title.trim() : "";
  if (!pattern || pattern.length > LEARNING_LIMITS.patternChars || /\d{3,}|@|\*/.test(pattern)) return null;
  if (!title || title.length > LEARNING_LIMITS.titleChars || /\d{4,}/.test(title)) return null;
  if (!RULE_CATEGORIES.includes(raw.category)) return null;
  const confidence = Number.isFinite(raw.confidence) ? Math.min(1, Math.max(0, raw.confidence)) : 0.5;
  const source = RULE_SOURCES.includes(raw.source) ? raw.source : "claude_nightly";
  return { pattern, title, category: raw.category, confidence, source, now };
}

function sinceParam(url) {
  const value = Number(url.searchParams.get("since") ?? 0);
  return Number.isFinite(value) && value >= 0 ? value : 0;
}

/** `때:번호` 커서. 모양이 틀리면 null. */
function cursorParam(url, name, readKey) {
  const raw = url.searchParams.get(name);
  const match = raw ? /^(\d{1,15}):(.+)$/.exec(raw) : null;
  if (!match) return null;
  const key = readKey(match[2]);
  return key === null ? null : { at: Number(match[1]), key };
}

/** /ai/admin/learning·/ai/admin/rules·/ai/admin/stats. 운영자 토큰은 ai-core adminRoute가 이미 확인했다. */
export async function learningAdmin(request, env, url, now) {
  const db = env.RELAY_DB;
  const path = url.pathname;
  if (path === "/ai/admin/learning") {
    if (request.method !== "GET") return json({ error: "method_not_allowed" }, 405, { allow: "GET" });
    const since = sinceParam(url);
    const limit = Math.min(LEARNING_LIMITS.exportMax, Math.max(1, Number(url.searchParams.get("limit") ?? 200) || 200));
    // 목록마다 (때, 번호) 복합 커서: 같은 밀리초의 줄이 페이지 경계에 걸려도 건너뛰지 않는다. 없으면 since(그 때 다음부터).
    const eventsAfter = cursorParam(url, "eventsAfter", (v) => (isId(v, "req") ? v : null)) ?? { at: since, key: "~" };
    const feedbackAfter = cursorParam(url, "feedbackAfter", (v) => (/^\d{1,15}$/.test(v) ? Number(v) : null)) ?? { at: since, key: Number.MAX_SAFE_INTEGER };
    const events = await db.prepare(
      "SELECT id, user_hash, agt_id, source, task_type, sealed, created_at FROM ai_learning_events WHERE created_at > ?1 OR (created_at = ?1 AND id > ?2) ORDER BY created_at, id LIMIT ?3",
    ).bind(eventsAfter.at, eventsAfter.key, limit).all();
    const feedback = await db.prepare(
      "SELECT seq, user_hash, task_type, ai_output, user_corrected_output, created_at FROM ai_feedback_logs WHERE created_at > ?1 OR (created_at = ?1 AND seq > ?2) ORDER BY created_at, seq LIMIT ?3",
    ).bind(feedbackAfter.at, feedbackAfter.key, limit).all();
    return json({
      format: "bokki-ai-learning-export", version: 1, keyConfigured: learningConfigured(env),
      events: events.results.map((r) => ({ ...r, sealed: safeJSON(r.sealed) })),
      feedback: feedback.results.map((r) => ({ ...r, ai_output: safeJSON(r.ai_output), user_corrected_output: safeJSON(r.user_corrected_output) })),
    }, 200);
  }
  if (path === "/ai/admin/rules") {
    if (request.method === "GET") {
      const status = url.searchParams.get("status");
      const statement = RULE_STATUSES.includes(status)
        ? db.prepare("SELECT * FROM merchant_rules WHERE status = ? ORDER BY updated_at DESC LIMIT 500").bind(status)
        : db.prepare("SELECT * FROM merchant_rules ORDER BY updated_at DESC LIMIT 500").bind();
      return json({ format: "bokki-merchant-rules-admin", version: 1, rules: (await statement.all()).results }, 200);
    }
    if (request.method === "POST") {
      const body = await readBody(request);
      if (body.error) return body.error;
      const list = Array.isArray(body.value?.rules) ? body.value.rules.slice(0, LEARNING_LIMITS.rulesPerPost) : [];
      let added = 0, rejected = 0;
      for (const raw of list) {
        const rule = checkRule(raw, now);
        if (!rule) { rejected++; continue; }
        // 이미 승인·폐기한 규칙은 배치가 덮어쓰지 않는다. 후보만 새로 고친다.
        const result = await db.prepare(
          `INSERT INTO merchant_rules (pattern, normalized_title, category, confidence, source, status, hit_count, created_at, updated_at)
           VALUES (?1, ?2, ?3, ?4, ?5, 'candidate', 0, ?6, ?6)
           ON CONFLICT(pattern) DO UPDATE SET normalized_title = ?2, category = ?3, confidence = ?4, source = ?5, updated_at = ?6
           WHERE merchant_rules.status = 'candidate'`,
        ).bind(rule.pattern, rule.title, rule.category, rule.confidence, rule.source, now).run();
        if ((result?.meta?.changes ?? 0) > 0) added++;
      }
      // 야간 배치가 센 적중 수(그 밤 학습 기록 속 가게 이름에 패턴이 든 횟수)를 더한다. 앱 1단 규칙 순서와 운영 통계에 쓴다.
      let counted = 0;
      const hits = Array.isArray(body.value?.hits) ? body.value.hits.slice(0, LEARNING_LIMITS.publicRules) : [];
      for (const item of hits) {
        const pattern = typeof item?.pattern === "string" ? item.pattern.trim().toLowerCase() : "";
        if (!pattern || pattern.length > LEARNING_LIMITS.patternChars || !Number.isInteger(item.hits) || item.hits < 1 || item.hits > 1_000_000) continue;
        const result = await db.prepare("UPDATE merchant_rules SET hit_count = hit_count + ? WHERE pattern = ?").bind(item.hits, pattern).run();
        counted += result?.meta?.changes ?? 0;
      }
      return json({ ok: true, added, rejected, counted }, 200);
    }
    return json({ error: "method_not_allowed" }, 405, { allow: "GET, POST" });
  }
  if (path === "/ai/admin/rules/status") {
    if (request.method !== "POST") return json({ error: "method_not_allowed" }, 405, { allow: "POST" });
    const body = await readBody(request);
    if (body.error) return body.error;
    const { pattern, status } = body.value ?? {};
    if (typeof pattern !== "string" || !RULE_STATUSES.includes(status)) return json({ error: "bad_status" }, 422);
    const result = await db.prepare("UPDATE merchant_rules SET status = ?, updated_at = ? WHERE pattern = ?").bind(status, now, pattern.trim().toLowerCase()).run();
    return (result?.meta?.changes ?? 0) === 1 ? json({ ok: true, pattern, status }, 200) : json({ error: "no_rule" }, 404);
  }
  if (path === "/ai/admin/stats") {
    if (request.method !== "GET") return json({ error: "method_not_allowed" }, 405, { allow: "GET" });
    const weekAgo = now - 7 * 86_400_000;
    const tasks = await db.prepare(
      "SELECT COALESCE(source, '') AS source, status, COUNT(*) AS n FROM ai_tasks WHERE created_at > ? GROUP BY source, status",
    ).bind(weekAgo).all();
    const events = await db.prepare("SELECT source, COUNT(*) AS n FROM ai_learning_events WHERE created_at > ? GROUP BY source").bind(weekAgo).all();
    const feedback = await db.prepare("SELECT COUNT(*) AS n FROM ai_feedback_logs WHERE created_at > ?").bind(weekAgo).first();
    const rules = await db.prepare("SELECT status, COUNT(*) AS n, COALESCE(SUM(hit_count), 0) AS hits FROM merchant_rules GROUP BY status").bind().all();
    // QTA1124A01: 한도는 주 단위(+Pro 평생). 옛 하루·월 칸은 더 세지 않는다.
    const usage = await db.prepare(
      "SELECT plan, COUNT(*) AS users, COALESCE(SUM(week_count), 0) AS week, COALESCE(SUM(lifetime_count), 0) AS lifetime FROM user_ai_quotas GROUP BY plan",
    ).bind().all();
    const trend = await weeklyTrend(db, now);
    const system = await readSystem(db);
    const burn = burnView(budgetState(system, system.config, now), system.config, now);
    const ruleRows = Object.fromEntries(rules.results.map((r) => [r.status, r.n]));
    const ruleTotal = (ruleRows.active ?? 0) + (ruleRows.candidate ?? 0) + (ruleRows.retired ?? 0);
    return json({
      format: "bokki-ai-stats", version: 1, windowDays: 7, learningKey: learningConfigured(env),
      tasks: tasks.results.map((r) => ({ source: r.source || null, status: r.status, count: r.n })),
      learningEvents: Object.fromEntries(events.results.map((r) => [r.source, r.n])),
      feedback: feedback?.n ?? 0,
      rules: Object.fromEntries(rules.results.map((r) => [r.status, { count: r.n, hits: r.hits }])),
      usage: usage.results,
      // AIG1126A01 [30]: 4주 추이·크레딧 소진 속도·1단 규칙 승격 비율.
      trend, burn,
      promotion: { active: ruleRows.active ?? 0, total: ruleTotal, ratio: ruleTotal ? Math.round(((ruleRows.active ?? 0) / ruleTotal) * 1000) / 1000 : null },
    }, 200);
  }
  return null;
}

const WEEK_MS = 7 * 86_400_000;

/** 지난 4주(오래된 주부터) 주마다 오답 노트·학습 기록·백그라운드 일(내장/외부) 수. 주는 지금부터 7일씩 끊는다. */
async function weeklyTrend(db, now) {
  const start = now - LEARNING_LIMITS.trendWeeks * WEEK_MS;
  const bucket = (at) => Math.min(LEARNING_LIMITS.trendWeeks - 1, Math.floor((at - start) / WEEK_MS));
  const weeks = Array.from({ length: LEARNING_LIMITS.trendWeeks }, (_, i) => ({
    from: new Date(start + i * WEEK_MS).toISOString().slice(0, 10), feedback: 0, events: 0, builtIn: 0, external: 0,
  }));
  const feedback = await db.prepare("SELECT created_at FROM ai_feedback_logs WHERE created_at > ?").bind(start).all();
  for (const r of feedback.results) weeks[bucket(r.created_at)].feedback++;
  const events = await db.prepare("SELECT created_at FROM ai_learning_events WHERE created_at > ?").bind(start).all();
  for (const r of events.results) weeks[bucket(r.created_at)].events++;
  const tasks = await db.prepare("SELECT source, created_at FROM ai_tasks WHERE created_at > ? AND substr(task_type, 1, 3) = 'bg_'").bind(start).all();
  for (const r of tasks.results) weeks[bucket(r.created_at)][r.source === "built_in_ai" ? "builtIn" : "external"]++;
  return weeks;
}

/** 이번 달 지출 속도(하루 평균)로 달 끝 예상과, 대표가 넣은 크레딧 잔액(바닥 제외)이 며칠 버티는지. 모르면 null. */
export function burnView(budget, config, now) {
  const day = new Date(now);
  const monthStart = Date.UTC(day.getUTCFullYear(), day.getUTCMonth(), 1);
  const monthDays = new Date(Date.UTC(day.getUTCFullYear(), day.getUTCMonth() + 1, 0)).getUTCDate();
  const elapsedDays = Math.max(1 / 24, (now - monthStart) / 86_400_000);
  const spentUsd = budget.micros / 1_000_000;
  const perDayUsd = spentUsd / elapsedDays;
  const round = (n) => Math.round(n * 100) / 100;
  const credit = typeof config.credit_remaining_usd === "number" ? config.credit_remaining_usd - config.credit_floor_usd : null;
  return {
    month: budget.month, spentUsd: round(spentUsd), perDayUsd: round(perDayUsd), projectedMonthUsd: round(perDayUsd * monthDays),
    capUsd: budget.capUsd, creditLeftUsd: credit === null ? null : round(credit),
    creditDaysLeft: credit === null || perDayUsd <= 0 ? null : Math.max(0, Math.floor(credit / perDayUsd)),
  };
}

function safeJSON(text) {
  try { return JSON.parse(text); } catch { return null; }
}

