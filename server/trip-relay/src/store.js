// 저장소 읽기·쓰기. HTTP 경로와 MCP 도구가 같은 함수를 부른다(AIR1110A02).
// ctx = { kv, store: 암호화 KV, state: 주인 DO, ring, auth, master: 주인 해시, now: 밀리초, legacy: DO의 이전 표시 }
// SEC1110A02: 하루 기록 이름은 `act:<주인>:<HMAC(날짜)>`이고 날짜 목록은 DO가 잠근 채 가진다(KV list를 쓰지 않는다).
// 명령 큐와 24시간 한도는 DO가 가진다. 여행 계획·명령 결과·추가 칸(goals·trips·placeBook)은 KV에 잠가 둔다.
import { DAY_MS } from "./time-units.js";
import { publish } from "./realtime.js";
import { noteExternalTask } from "./ai-learning.js";
import { registry } from "./actions.js";
import { notify, pushForCommand, pushForTask } from "./apns.js";
import { nameKey, openJson, sealJson, tagOf } from "./crypto.js";
import { json, stored, tooMany } from "./http.js";
import { LIMITS, chargeWrites } from "./state.js";
import { ACTIVITY_EXTRAS, RESULT_LIMIT, cleanCommand, commandReason, isActivityUpload, isAnswerList, cleanAnswers, isAppState, cleanAppState, isCommand, isCommandResults, isDate, isPolishList, isTaskResult, isTaskUpload, isTripPlan, cleanTaskOutcome, typedCommandValue } from "./validate.js";

const DAY = 24 * 60 * 60;
export const PLAN_TTL_SECONDS = 3 * DAY;
export const QUEUE_TTL_SECONDS = 7 * DAY;
// 주인 이름마다 24시간 동안 받은 명령 100개까지(CLN1110A01, 대표 지시 2026-11-14로 30 → 100). 세는 곳은 DO다.
export const DAILY_COMMAND_LIMIT = LIMITS.commandsPerDay;
// 말풍선은 따로 24시간 48개(BUB1110A01). 명령 한도에 세지 않는다.
export const DAILY_BUBBLE_LIMIT = LIMITS.bubblesPerDay;

const planName = (ctx) => "plan:" + ctx.master;
const dayPrefix = (ctx) => `act:${ctx.master}:`;
const legacyQueueName = (ctx) => "cmd:" + ctx.master;
const resultName = (ctx) => "cmdres:" + ctx.master;
const extrasName = (ctx) => "ext:" + ctx.master;
const polishName = (ctx) => "polish:" + ctx.master;
export const POLISH_TTL_SECONDS = 7 * DAY;
const iso = (ms) => new Date(ms).toISOString();

function parse(text, fallback) {
  try { return JSON.parse(text) ?? fallback; } catch { return fallback; }
}

const names = (ctx) => (ctx.names ??= ctx.ring.dekBytes().then(nameKey));
export const dayName = async (ctx, date) => dayPrefix(ctx) + (await tagOf(await names(ctx), "day|" + date));
const commandTag = async (ctx, id) => tagOf(await names(ctx), "cmd|" + id);
const sealDate = async (ctx, name, date) => sealJson(await ctx.ring.dek(), "day|" + name, date);
// 하루 내용의 표시(updatedAt 제외). 같은 내용을 다시 올리면 KV에 쓰지 않는다(N1).
const contentTag = async (ctx, day) => tagOf(await names(ctx), "content|" + JSON.stringify({ ...day, updatedAt: undefined }));
const overBudget = (charge) => tooMany(charge.error, charge.retryAfter);
const sealCommand = async (ctx, tag, command) => sealJson(await ctx.ring.dek(), `cmd|${ctx.master}|${tag}`, command);

export async function listNames(kv, prefix) {
  const out = [];
  let cursor;
  do {
    const page = await kv.list({ prefix, cursor });
    out.push(...page.keys.map((key) => ({ name: key.name, expiration: key.expiration })));
    cursor = page.list_complete ? undefined : page.cursor;
  } while (cursor);
  return out;
}

// MARK: plan

export async function savePlan(ctx, value) {
  if (!isTripPlan(value)) return json({ error: "not_trip_plan" }, 422);
  // TAR1215A01: baseRevision이 있으면 앱의 최신 판과 대조해 낡은 계획 덮어쓰기를 막는다.
  if (value.baseRevision) {
    const state = await appState(ctx);
    const current = (state?.tripPlans ?? []).find((item) => item.tripId === value.tripId);
    if (current && current.revision !== value.baseRevision) {
      return json({ error: "stale_revision", revision: current.revision }, 409);
    }
  }
  const charge = await chargeWrites(ctx.env, ctx.state, 1, ctx.now);
  if (!charge.ok) return overBudget(charge);
  await ctx.store.put(planName(ctx), JSON.stringify(value), { expirationTtl: PLAN_TTL_SECONDS });
  publish(ctx, { type: "patch", entity: "plan" });
  return json({ ok: true, tripId: value.tripId, expiresInSeconds: PLAN_TTL_SECONDS }, 201);
}

export async function readPlan(ctx) {
  const text = await ctx.store.get(planName(ctx));
  return text ? stored(text) : json(null, 204);
}

// 없으면 지우지 않는다(KV 지우기 한도를 아낀다).
export async function deletePlan(ctx) {
  if ((await ctx.kv.get(planName(ctx))) != null) await ctx.kv.delete(planName(ctx));
  return json(null, 204);
}

// MARK: 다듬어 줄 메모 (MEM1110A02)

// 앱이 목록 전체를 바꿔 쓴다. AI는 읽기만 하고, 다듬은 글은 updateMemo 명령으로 보낸다.
export async function savePolish(ctx, value) {
  if (!isPolishList(value)) return json({ error: "not_polish_list" }, 422);
  const charge = await chargeWrites(ctx.env, ctx.state, 1, ctx.now);
  if (!charge.ok) return overBudget(charge);
  const memos = value.memos.map(({ id, text, date }) => (date ? { id, text, date } : { id, text }));
  await ctx.store.put(polishName(ctx), JSON.stringify({ format: "bokki-polish", version: 1, memos }), { expirationTtl: POLISH_TTL_SECONDS });
  publish(ctx, { type: "patch", entity: "memo" });
  return json({ ok: true, count: memos.length, expiresInSeconds: POLISH_TTL_SECONDS }, 201);
}

export async function readPolish(ctx) {
  const text = await ctx.store.get(polishName(ctx));
  return text ? stored(text) : json(null, 204);
}

export async function deletePolish(ctx) {
  if ((await ctx.kv.get(polishName(ctx))) != null) await ctx.kv.delete(polishName(ctx));
  return json(null, 204);
}

// MARK: 질문과 답 (ASK1112A01)

// AI가 askUser 명령으로 물은 것과 사용자의 답. 앱이 목록 전체를 바꿔 쓰고 AI는 읽기만 한다. 7일 뒤 사라진다.
const answersName = (ctx) => "answers:" + ctx.master;
export async function saveAnswers(ctx, value) {
  if (!isAnswerList(value)) return json({ error: "not_answer_list" }, 422);
  const charge = await chargeWrites(ctx.env, ctx.state, 1, ctx.now);
  if (!charge.ok) return overBudget(charge);
  const answers = cleanAnswers(value);
  await ctx.store.put(answersName(ctx), JSON.stringify({ format: "bokki-answers", version: 1, answers }), { expirationTtl: POLISH_TTL_SECONDS });
  // 답이 온 질문을 기다리던 AI 일은 다시 대기로 돌린다(AIX1114A01 P2).
  const settled = answers.filter((answer) => answer.status !== "waiting").map((answer) => answer.id);
  if (settled.length) await ctx.state.call("taskAnswered", { ids: settled, now: ctx.now });
  return json({ ok: true, count: answers.length, expiresInSeconds: POLISH_TTL_SECONDS }, 201);
}

export async function readAnswers(ctx) {
  const text = await ctx.store.get(answersName(ctx));
  return text ? stored(text) : json(null, 204);
}

export async function deleteAnswers(ctx) {
  if ((await ctx.kv.get(answersName(ctx))) != null) await ctx.kv.delete(answersName(ctx));
  return json(null, 204);
}

// MARK: 앱 상태 (ACX1112A01)

// 앱이 통째로 바꿔 쓴다. AI는 읽기만 한다. 하루 기록과 같은 보관 기간 뒤 사라진다.
const appName = (ctx) => "app:" + ctx.master;
export async function saveAppState(ctx, value) {
  if (!isAppState(value)) return json({ error: "not_app_state" }, 422);
  const charge = await chargeWrites(ctx.env, ctx.state, 1, ctx.now);
  if (!charge.ok) return overBudget(charge);
  const ttl = value.retentionDays * DAY;
  await ctx.store.put(appName(ctx), JSON.stringify(cleanAppState(value)), { expirationTtl: ttl });
  publish(ctx, { type: "patch", entity: "app" });
  return json({ ok: true, expiresInSeconds: ttl }, 201);
}

export async function readAppState(ctx) {
  const text = await ctx.store.get(appName(ctx));
  return text ? stored(text) : json(null, 204);
}

// 여행 읽기(TAR1204A01). 앱 상태에서 고른다: 목록은 여행·여행 장부 요약, 하나는 그 여행의 전체 계획.
// get_app_state는 계획을 빼고 준다(여행이 많으면 응답이 너무 커진다).
async function appState(ctx) {
  const text = await ctx.store.get(appName(ctx));
  return text ? JSON.parse(text) : null;
}
export async function readAppStateLight(ctx) {
  const state = await appState(ctx);
  if (!state) return json(null, 204);
  const { tripPlans, ...rest } = state;
  return json(rest, 200);
}
export async function readTrips(ctx) {
  const state = await appState(ctx);
  const trips = state?.trips ?? [];
  if (!trips.length) return json(null, 204);
  const planned = new Set((state.tripPlans ?? []).map((plan) => plan.tripId));
  const ledgers = new Map((state.ledger?.trips ?? []).map((trip) => [trip.id, trip]));
  return json({
    updatedAt: state.updatedAt, timeZone: state.timeZone,
    trips: trips.map((trip) => ({ ...trip, hasPlan: planned.has(trip.id), ...(ledgers.has(trip.id) ? { ledger: ledgers.get(trip.id) } : {}) })),
  }, 200);
}
export async function readTrip(ctx, tripId) {
  const state = await appState(ctx);
  const trip = (state?.trips ?? []).find((item) => item.id === tripId);
  const plan = (state?.tripPlans ?? []).find((item) => item.tripId === tripId);
  if (!trip && !plan) return json(null, 204);
  const ledger = (state.ledger?.trips ?? []).find((item) => item.id === tripId);
  return json({ updatedAt: state.updatedAt, timeZone: state.timeZone, ...(trip ? { trip } : {}), ...(plan ? { plan } : {}), ...(ledger ? { ledger } : {}) }, 200);
}
// TAR1215A02: 여행 계획 vs 실제 비교 읽기(일정별 matched·late·skipped·modeDiffers, 계획에 없던 방문, 일정 미연결 지출).
export async function readTripCompare(ctx, tripId, date = null) {
  if (date != null && date !== "" && !isDate(date)) return json({ error: "invalid_date" }, 400);
  const state = await appState(ctx);
  const plan = (state?.tripPlans ?? []).find((item) => item.tripId === tripId);
  if (!plan) return json(null, 204);
  const day = date || null;
  const items = (plan.items ?? [])
    .filter((item) => !day || String(item.start ?? "").slice(0, 10) === day)
    .map((item) => ({
      itemId: item.itemId,
      title: item.title,
      start: item.start,
      end: item.end,
      status: item.result === "done" ? "matched" : (item.result ?? "pending"),
      ...(item.modeDiffers ? { modeDiffers: true } : {}),
      ...(item.mode ? { plannedMode: item.mode } : {}),
    }));
  const unplanned = (plan.unplanned ?? []).filter((visit) => !day || visit.date === day);
  const unlinkedExpenses = (plan.unlinkedExpenses ?? []).filter((e) => !day || e.date === day);
  return json({
    updatedAt: state.updatedAt, timeZone: state.timeZone, tripId, ...(day ? { date: day } : {}),
    items, unplanned, unlinkedExpenses,
  }, 200);
}

export async function deleteAppState(ctx) {
  if ((await ctx.kv.get(appName(ctx))) != null) await ctx.kv.delete(appName(ctx));
  return json(null, 204);
}

// MARK: AI 확인 목록 (AIQ1111A01, AIX1114A01 P2)

// 앱(주인)이 올리고, AI가 가져가면 처리중, 결과를 내면 완료·실패. 끝난 항목은 원문을 지운다(대표 결정: 처리되면 지움, 길어도 7일).
// 목록은 Durable Object에 일 하나씩 둔다: 쓰기가 차례로 일어나 동시에 끝내도 서로 덮어쓰지 않는다(AIR1114A01).
// 글·맥락·결과는 Worker가 봉인해 넘긴다. 예전 KV 문서(`tasks:<주인>`)는 처음 닿을 때 한 번 옮긴다.
const tasksName = (ctx) => "tasks:" + ctx.master;
export const TASKS_TTL_SECONDS = 7 * DAY;
const taskAad = (ctx, id) => `task|${ctx.master}|${id}`;
const sealTask = async (ctx, id, body) => sealJson(await ctx.ring.dek(), taskAad(ctx, id), body);
const tasksReply = (tasks) => (tasks.length ? json({ format: "bokki-tasks", version: 1, tasks }) : json(null, 204));
// 예전 앱(338까지)은 새 상태를 모르면 목록 전체를 못 읽는다. `?v=2`가 아니면 아는 상태로 바꿔 준다.
const LEGACY_STATUS = { asked: "processing", expired: "failed" };

async function ensureTasks(ctx) {
  if (ctx.tasksReady) return;
  ctx.tasksReady = true;
  const text = await ctx.store.get(tasksName(ctx));
  if (text === null) return;
  const doc = parse(text, null);
  const items = [];
  for (const t of Array.isArray(doc?.tasks) ? doc.tasks : []) {
    if (typeof t?.id !== "string") continue;
    const { text: body, context, result, reason } = t;
    const created = Date.parse(t.createdAt) || ctx.now, updated = Date.parse(t.updatedAt) || ctx.now;
    items.push({
      id: t.id, kind: t.kind, ...(t.date ? { date: t.date } : {}), status: t.status, attempts: t.status === "waiting" ? 0 : 1,
      ...(t.claimedBy ? { claimedBy: t.claimedBy } : {}), createdAt: created, updatedAt: updated,
      sealed: await sealTask(ctx, t.id, { ...(body ? { text: body } : {}), ...(context ? { context } : {}), ...(result ? { result } : {}), ...(reason ? { reason } : {}) }),
    });
  }
  await ctx.state.call("taskImport", { items, gone: Array.isArray(doc?.gone) ? doc.gone : [], now: ctx.now });
  await ctx.kv.delete(tasksName(ctx));
}

// DO의 줄을 밖으로 내는 모양으로. 봉인을 풀어 글·맥락·결과를 붙인다.
async function openTask(ctx, row) {
  const body = row.sealed ? await openJson(await ctx.ring.dek(), taskAad(ctx, row.id), row.sealed) : {};
  return {
    id: row.id, kind: row.kind, ...(body?.text ? { text: body.text } : {}), ...(row.date ? { date: row.date } : {}),
    ...(body?.context ? { context: body.context } : {}), status: row.status, createdAt: iso(row.createdAt), updatedAt: iso(row.updatedAt),
    ...(row.claimedBy ? { claimedBy: row.claimedBy } : {}), ...(row.target ? { target: row.target } : {}), ...(row.attempts ? { attempts: row.attempts } : {}),
    ...(body?.result ? { result: body.result } : {}),
    ...(body?.reason ? { reason: body.reason } : row.code === "timeout" ? { reason: "timeout" } : row.code === "overflow" ? { reason: "overflow" } : row.status === "expired" ? { reason: "expired" } : {}),
    ...(body?.outcome ? { outcome: body.outcome } : {}),
  };
}

export async function saveTasks(ctx, value) {
  if (!isTaskUpload(value)) return json({ error: "not_task_list" }, 422);
  await ensureTasks(ctx);
  const items = [];
  for (const { id, kind, text, date, context, target, learn } of value.tasks) {
    // 337 앱이 지난 기록 전체의 노선 확인을 올린다(RDX1114A01). 사흘 넘은 날짜의 것은 받지 않는다.
    if (kind === "route_check" && context?.moveId && date && ctx.now - Date.parse(date + "T00:00:00Z") > 3 * DAY_MS) continue;
    items.push({ id, kind, ...(date ? { date } : {}), ...(target ? { target } : {}), ...(learn === true ? { learn: true } : {}), sealed: await sealTask(ctx, id, { text, ...(context ? { context } : {}) }) });
  }
  const { added } = items.length ? await ctx.state.call("taskAdd", { items, now: ctx.now }) : { added: 0 };
  publish(ctx, { type: "patch", entity: "tasks" });
  return json({ ok: true, added, expiresInSeconds: TASKS_TTL_SECONDS }, 201);
}

export async function forgetTaskLearning(ctx) {
  await ensureTasks(ctx);
  const { cleared } = await ctx.state.call("taskForgetLearning", {});
  return json({ ok: true, cleared });
}

export async function readTasks(ctx, request) {
  await ensureTasks(ctx);
  const { tasks } = await ctx.state.call("taskList", { now: ctx.now });
  const modern = request ? new URL(request.url).searchParams.get("v") === "2" : false;
  const out = [];
  for (const row of tasks) {
    const task = await openTask(ctx, row);
    if (!modern) {
      task.status = LEGACY_STATUS[task.status] ?? task.status;
      delete task.outcome;
      delete task.attempts;
    }
    out.push(task);
  }
  return tasksReply(out);
}

// AI가 가져간다. 대기 중인 것을 처리중으로 바꾸고 이 연결이 맡은 것만 돌려준다(AIM1114A01). 한 번에 `limit`개까지.
// 읽기 연결은 맡지 못한다: `claim`이 false면 열린 일을 보기만 하고 `claimable: false`를 붙인다(AIP1114A05).
export const TASK_READ_ONLY_HINT = "This connection is read-only, so these tasks were not taken. The user must connect with record edits allowed (a write connection) for you to handle and complete them.";

export async function claimTasks(ctx, limit, claim = true) {
  await ensureTasks(ctx);
  const { tasks } = await ctx.state.call("taskClaim", { keyId: ctx.auth?.keyId ?? null, now: ctx.now, claim, ...(Number.isInteger(limit) ? { limit } : {}) });
  const out = [];
  for (const row of tasks) {
    const { id, kind, text, date, context, status, attempts } = await openTask(ctx, row);
    out.push({ id, kind, text, ...(date ? { date } : {}), ...(context ? { context } : {}), status, ...(attempts > 1 ? { attempts } : {}) });
  }
  if (!claim && out.length) return json({ format: "bokki-tasks", version: 1, tasks: out, claimable: false, hint: TASK_READ_ONLY_HINT });
  return tasksReply(out);
}

export async function finishTask(ctx, value) {
  if (!isTaskResult(value)) return json({ error: "not_task_result" }, 422);
  await ensureTasks(ctx);
  const outcome = cleanTaskOutcome(value.outcome);
  const body = { ...(value.result ? { result: value.result } : {}), ...(value.reason ? { reason: value.reason } : {}), ...(outcome ? { outcome } : {}) };
  const result = await ctx.state.call("taskFinish", {
    id: value.id, keyId: ctx.auth?.keyId ?? null, status: value.status, sealed: await sealTask(ctx, value.id, body), now: ctx.now,
    ...(value.status === "done" && outcome?.askedQuestionId ? { askedId: outcome.askedQuestionId } : {}),
  });
  if (result.error === "no_task") return json({ error: "no_task" }, 404);
  if (result.error === "not_claimer" || result.error === "already_finished") return json({ error: result.error }, 409);
  notify(ctx, pushForTask(outcome));
  publish(ctx, { type: "patch", entity: "tasks" });
  // AIG1126A01: 외부 AI가 끝낸 일을 운영 통계에 세고, 학습 동의한 일이면 비식별 패턴을 봉인해 남긴다. 실패해도 답은 그대로.
  try {
    const original = result.before ? await openJson(await ctx.ring.dek(), taskAad(ctx, value.id), result.before) : null;
    await noteExternalTask(ctx, { kind: result.kind, status: result.status, learn: result.learn === true, text: original?.text, result: value.result ?? value.reason, outcome });
  } catch { /* 통계·학습은 답보다 덜 중요하다 */ }
  return json({ ok: true, id: result.id, status: result.status });
}

// MARK: 내장 AI 폴백이 쓰는 도구(AIG1126A01, ai-fallback.js)

/** DO 줄 → 봉인을 푼 일 하나. */
export const openTaskRow = (ctx, row) => openTask(ctx, row);
/** 열린 일 목록(만료 정리 포함). 예전 KV 문서도 먼저 옮긴다. */
export async function openTaskRows(ctx) {
  await ensureTasks(ctx);
  return (await ctx.state.call("taskList", { now: ctx.now })).tasks;
}
/** keyId로 맡은 일을 끝낸다(외부 AI의 /tasks/result와 같은 봉인·같은 DO 규칙). */
export async function finishTaskAs(ctx, keyId, { id, status, result, reason, outcome, askedId }) {
  const clean = cleanTaskOutcome(outcome);
  const body = { ...(result ? { result } : {}), ...(reason ? { reason } : {}), ...(clean ? { outcome: clean } : {}) };
  return ctx.state.call("taskFinish", { id, keyId, status, sealed: await sealTask(ctx, id, body), now: ctx.now, ...(askedId ? { askedId } : {}) });
}
/** 사용자 답 목록(없으면 빈 배열). */
export async function readAnswerList(ctx) {
  const text = await ctx.store.get(answersName(ctx));
  const doc = text ? parse(text, null) : null;
  return Array.isArray(doc?.answers) ? doc.answers : [];
}

// 앱이 끝난 항목(완료·실패·만료)을 지운다. `all`이면 열린 일도 지운다(공유를 끄거나 잠갔을 때, REV1117A02).
export async function deleteFinishedTasks(ctx, all = false) {
  await ensureTasks(ctx);
  await ctx.state.call("taskRemoveFinished", all ? { all: true } : {});
  return json(null, 204);
}

// MARK: 예전 하루 기록 옮기기 (SEC1110A02)

// `act:<주인>:YYYY-MM-DD`(v1·v2·평문)를 HMAC 이름으로 옮기고 DO 목록에 넣는다. 남은 TTL은 지킨다. 지우지 않고 옮긴다.
// 범위 키는 v1을 풀 수 없으므로 한 번만 해 보고(daysScopedTried), 나머지는 주인(앱)이 다음 요청에서 마친다.
// N11: 한 번에 한 요청만 옮기고(DO 잠금), 새 이름이 이미 있는지는 KV가 아니라 DO 목록으로 보고, 요청 하나에 10일씩 옮긴다.
// 돌려주는 값: 다른 요청이 옮기는 중이면 false.
const MIGRATE_DAYS_PER_REQUEST = 10;

export async function ensureDays(ctx) {
  if (ctx.legacy.days || (!ctx.ring.owner && ctx.legacy.daysScopedTried)) return true;
  if (!(await ctx.state.call("claim", { name: "days", now: ctx.now })).ok) return false;
  try {
    const prefix = dayPrefix(ctx);
    const nowSeconds = Math.floor(ctx.now / 1000);
    const indexed = new Set((await ctx.state.call("listDays")).days.map((d) => d.name));
    const index = [];
    let blocked = false;
    let more = false;
    for (const { name, expiration } of await listNames(ctx.kv, prefix)) {
      const left = expiration ? expiration - nowSeconds : 7 * DAY;
      if (left < 60 || indexed.has(name)) continue;
      if (index.length >= MIGRATE_DAYS_PER_REQUEST) { more = true; break; }
      const suffix = name.slice(prefix.length);
      const text = await ctx.store.get(name, { reseal: false });
      if (text === null) { if (!ctx.ring.owner) blocked = true; continue; }
      const day = parse(text, null);
      if (isDate(suffix)) {
        const target = await dayName(ctx, suffix);
        // 새 이름이 목록에 있으면 그것이 더 새롭다.
        if (!indexed.has(target)) {
          await ctx.store.put(target, text, { expirationTtl: left });
          index.push({ name: target, date: await sealDate(ctx, target, suffix), exp: ctx.now + left * 1000 });
        }
        await ctx.kv.delete(name);
      } else if (isDate(day?.date)) {
        index.push({ name, date: await sealDate(ctx, name, day.date), exp: ctx.now + left * 1000 });
      }
    }
    if (index.length) await ctx.state.call("putDays", { days: index, now: ctx.now });
    const flags = more ? {} : blocked ? { daysScopedTried: true } : { days: true };
    if (!more) await ctx.state.call("markLegacy", flags);
    Object.assign(ctx.legacy, flags);
    return true;
  } finally {
    await ctx.state.call("release", { name: "days", at: ctx.now });
  }
}

// 저장된 날 [{name, date}] 날짜순. 만료된 이름표는 정리한다.
async function storedDays(ctx, searchEntry = null) {
  await ensureDays(ctx);
  const { days, revoked } = await ctx.state.call("listDays", { searchEntry, now: ctx.now });
  if (revoked) return null;
  const dek = await ctx.ring.dek();
  const live = [];
  const stale = [];
  for (const d of days) {
    const date = d.exp > ctx.now ? await openJson(dek, "day|" + d.name, d.date) : null;
    if (isDate(date)) live.push({ name: d.name, date });
    else stale.push(d.name);
  }
  if (stale.length) await ctx.state.call("removeDays", { names: stale });
  return live.sort((a, b) => a.date.localeCompare(b.date));
}

async function readDay(ctx, date) {
  const text = await ctx.store.get(await dayName(ctx, date));
  if (text || ctx.legacy.days) return text;
  // 아직 옮기지 못한 예전 이름(범위 키가 먼저 온 경우).
  return ctx.store.get(dayPrefix(ctx) + date, { reseal: false });
}

// S5: KV 읽기-수정-쓰기를 주인 DO의 잠금(`claim`/`release`)으로 차례로 한다. 잠금은 1분 뒤 저절로 풀린다(LIMITS.lockMs).
// 잡지 못하면 잠깐 기다려 다시 해 보고, 그래도 안 되면 false(호출한 쪽이 503으로 앱이 다시 시도하게 한다).
async function withLock(ctx, name, work, { tries = 20, waitMs = 40 } = {}) {
  for (let attempt = 0; attempt < tries; attempt++) {
    if ((await ctx.state.call("claim", { name, now: Date.now() })).ok) {
      try { return { ok: true, value: await work() }; } finally { await ctx.state.call("release", { name }); }
    }
    await new Promise((resolve) => setTimeout(resolve, waitMs));
  }
  return { ok: false };
}

// MARK: activity

async function saveExtras(ctx, value, ttl) {
  const provided = ACTIVITY_EXTRAS.filter((name) => value[name] !== undefined);
  if (!provided.length) return true;
  return (await withLock(ctx, "extras", () => mergeExtras(ctx, value, ttl, provided))).ok;
}

async function mergeExtras(ctx, value, ttl, provided) {
  const extras = parse((await ctx.store.get(extrasName(ctx))) ?? "{}", {});
  for (const name of provided) {
    if (value[name] === null) delete extras[name];
    else extras[name] = value[name];
  }
  if (Object.keys(extras).length) await ctx.store.put(extrasName(ctx), JSON.stringify(extras), { expirationTtl: ttl });
  else if ((await ctx.kv.get(extrasName(ctx))) != null) await ctx.kv.delete(extrasName(ctx));
}

// 올린 뒤 보관 기간의 3/4 넘게 남아 있고 내용이 같으면 다시 쓰지 않는다.
const unchanged = (row, hash, ttl, now) => !!row && row.hash === hash && row.exp - now <= ttl * 1000 && row.exp - now > ttl * 750;

export async function saveActivity(ctx, value) {
  if (!isActivityUpload(value)) return json({ error: "not_activity" }, 422);
  if (!(await ensureDays(ctx))) return json({ error: "migrating", retryAfter: 60 }, 503, { "retry-after": "60" });
  const ttl = value.retentionDays * DAY;
  const known = new Map((await ctx.state.call("listDays")).days.map((d) => [d.name, d]));
  const changed = [];
  for (const day of value.days) {
    const name = await dayName(ctx, day.date);
    const hash = await contentTag(ctx, day);
    if (!unchanged(known.get(name), hash, ttl, ctx.now)) changed.push({ day, name, hash });
  }
  const extras = ACTIVITY_EXTRAS.some((name) => value[name] !== undefined);
  const charge = await chargeWrites(ctx.env, ctx.state, changed.length + (extras ? 1 : 0), ctx.now);
  if (!charge.ok) return overBudget(charge);
  const index = [];
  for (const { day, name, hash } of changed) {
    await ctx.store.put(name, JSON.stringify(day), { expirationTtl: ttl });
    index.push({ name, date: await sealDate(ctx, name, day.date), exp: ctx.now + ttl * 1000, hash });
  }
  if (index.length) {
    const { dropped } = await ctx.state.call("putDays", { days: index, now: ctx.now });
    for (const name of dropped ?? []) await ctx.kv.delete(name);
  }
  // S5: 합치는 칸을 차례로 쓰지 못하면(다른 요청이 쓰는 중) 503. 하루 기록은 이미 올라가 있고 같은 내용은 다시 쓰지 않으므로 앱이 다시 올려도 된다.
  if (!(await saveExtras(ctx, value, ttl))) return json({ error: "busy" }, 503, { "retry-after": "2" });
  publish(ctx, { type: "patch", entity: "day" });
  return json({ ok: true, dates: value.days.map((day) => day.date), expiresInSeconds: ttl, written: changed.length }, 201);
}

// 이 연결이 어느 기기 것이고 얼마나 새것인지(AIC1112A01). 앱이 한 번도 오지 않았으면 null.
export async function readSync(ctx) {
  const { seenAt, uploadedAt, client } = await ctx.state.call("syncInfo");
  if (seenAt === null && uploadedAt === null) return null;
  return { ...(seenAt === null ? {} : { appLastSeenAt: iso(seenAt) }), ...(uploadedAt === null ? {} : { lastUploadAt: iso(uploadedAt) }), ...(client ?? {}) };
}
const withSync = async (ctx, value) => {
  const sync = await readSync(ctx);
  return sync ? { ...value, sync } : value;
};

// MCP에서 필요 없는 칸과 날을 덜 읽는다. 기존 REST 호출은 옵션 없이 같은 응답을 받는다.
export const ACTIVITY_READ_FIELDS = ["summary", "records", "memos", "plans", "visits", "moves", "goals", "trips",
  "sleep", "expenses", "budget", "unconfirmed", "categoryIds", "placeBook"];

export async function readActivity(ctx, date, { since, fields, days: limit } = {}) {
  if (since !== undefined && !isDate(since)) return json({ error: "bad_since" }, 400);
  if (limit !== undefined && (!Number.isInteger(limit) || limit < 1 || limit > 7)) return json({ error: "bad_days" }, 400);
  if (fields !== undefined && (!Array.isArray(fields) || !fields.length || fields.length > ACTIVITY_READ_FIELDS.length
    || !fields.every((field) => ACTIVITY_READ_FIELDS.includes(field)) || new Set(fields).size !== fields.length)) {
    return json({ error: "bad_fields" }, 400);
  }
  const project = (value, metadata = []) => fields
    ? Object.fromEntries(Object.entries(value ?? {}).filter(([name]) => metadata.includes(name) || fields.includes(name)))
    : value;
  const projectDay = (day) => project(day, ["date", "timeZone", "updatedAt"]);
  if (date !== null && date !== undefined) {
    if (!isDate(date)) return json({ error: "bad_date" }, 400);
    if (since !== undefined || limit !== undefined) return json({ error: "conflicting_dates" }, 400);
    await ensureDays(ctx);
    const day = parse((await readDay(ctx, date)) ?? "null", null);
    return day && typeof day === "object" ? json(await withSync(ctx, projectDay(day)), 200) : json(null, 204);
  }
  const newest = (await storedDays(ctx)).filter((d) => since === undefined || d.date >= since).reverse().slice(0, limit ?? 7);
  if (!newest.length) return json(null, 204);
  const days = [];
  // SEC1124A01: 날마다 하나씩 읽지 않고 한 번에 읽는다(D1이면 SELECT 한 번).
  const includeExtras = !fields || ACTIVITY_EXTRAS.some((name) => fields.includes(name));
  const texts = await ctx.store.getMany([...(includeExtras ? [extrasName(ctx)] : []), ...newest.map((d) => d.name)]);
  const extraText = includeExtras ? texts.shift() : null;
  for (const text of texts) {
    const day = parse(text ?? "null", null);
    if (day) days.push(projectDay(day));
  }
  const extras = project(parse(extraText ?? "{}", {}));
  return days.length ? json(await withSync(ctx, { days, ...extras }), 200) : json(null, 204);
}

// 이 주인의 모든 날과 추가 칸을 지운다. 아무것도 없으면 KV를 건드리지 않는다.
export async function deleteActivity(ctx) {
  const { days } = await ctx.state.call("listDays");
  const all = new Set(days.map((d) => d.name));
  if (!ctx.legacy.days) for (const { name } of await listNames(ctx.kv, dayPrefix(ctx))) all.add(name);
  const extras = (await ctx.kv.get(extrasName(ctx))) != null;
  if (!all.size && !extras && ctx.legacy.days) return json(null, 204);
  for (const name of all) await ctx.kv.delete(name);
  if (extras) await ctx.kv.delete(extrasName(ctx));
  if (days.length) await ctx.state.call("removeDays", { names: null });
  if (!ctx.legacy.days) await ctx.state.call("markLegacy", { days: true });
  return json(null, 204);
}

// MARK: summary (AIR1110A02)

const RANGE_DAYS = { week: 7, month: 30 };
const utcDate = (ms) => new Date(ms).toISOString().slice(0, 10);
const number = (v) => (typeof v === "number" && Number.isFinite(v) ? v : 0);

// 서버에 있는 날들을 모아 분류별 분·기록 분·걸음·계획 수를 더한다.
export function summarize(days, range, start, end) {
  const categories = new Map();
  const total = { recordedMinutes: 0, steps: 0, plansScheduled: 0, plansCompleted: 0 };
  let stepDays = 0;
  for (const day of [...days].sort((a, b) => a.date.localeCompare(b.date))) {
    const s = day.summary ?? {};
    total.recordedMinutes += number(s.recordedMinutes);
    total.plansScheduled += number(s.plansScheduled);
    total.plansCompleted += number(s.plansCompleted);
    if (typeof s.steps === "number") { total.steps += number(s.steps); stepDays++; }
    for (const c of Array.isArray(s.categories) ? s.categories : []) {
      if (typeof c?.id !== "string") continue;
      const entry = categories.get(c.id) ?? { id: c.id, title: c.title ?? c.id, minutes: 0 };
      entry.minutes += number(c.minutes);
      if (typeof c.title === "string") entry.title = c.title; // 최신 날의 이름
      categories.set(c.id, entry);
    }
  }
  return {
    range, start, end,
    daysCovered: days.length,
    dates: days.map((d) => d.date).sort(),
    ...total,
    stepDays,
    categories: [...categories.values()].sort((a, b) => b.minutes - a.minutes || a.id.localeCompare(b.id)),
  };
}

export async function readSummary(ctx, range, end) {
  const length = RANGE_DAYS[range];
  if (!length) return json({ error: "bad_range" }, 400);
  if (end !== null && end !== undefined && !isDate(end)) return json({ error: "bad_date" }, 400);
  const all = await storedDays(ctx);
  // 끝 날짜가 없으면 오늘(UTC)과 가장 최근에 올린 날 중 늦은 날. 동쪽 시간대의 '오늘'을 놓치지 않는다.
  const last = end ?? [utcDate(ctx.now), all.at(-1)?.date ?? ""].sort().at(-1);
  const start = utcDate(Date.parse(last + "T00:00:00Z") - (length - 1) * DAY_MS);
  const days = [];
  const wanted = all.filter((d) => d.date >= start && d.date <= last);
  const texts = await ctx.store.getMany(wanted.map((d) => d.name)); // SEC1124A01: 한 번에 읽기
  wanted.forEach(({ date }, i) => {
    const day = parse(texts[i] ?? "null", null);
    if (isDate(day?.date)) days.push(day);
    else if (day) days.push({ ...day, date });
  });
  return days.length ? json(await withSync(ctx, summarize(days, range, start, last)), 200) : json(null, 204);
}

// MARK: commands (finding 6, 8, 14)

// 예전 KV 큐(`cmd:<주인>`, 배열 또는 {commands, sent})를 DO로 한 번 옮긴다. keyId는 null, source는 "legacy"가 된다.
export async function ensureQueue(ctx) {
  if (ctx.legacy.queue) return;
  const name = legacyQueueName(ctx);
  if ((await ctx.kv.get(name)) != null) {
    const text = await ctx.store.get(name, { reseal: false });
    if (text === null && !ctx.ring.owner) return; // v1: 주인이 옮긴다.
    const value = parse(text ?? "null", null);
    const commands = Array.isArray(value) ? value : Array.isArray(value?.commands) ? value.commands : [];
    const sent = Array.isArray(value?.sent) ? value.sent.filter((t) => typeof t === "number") : [];
    const items = [];
    for (const command of commands) {
      if (typeof command?.id !== "string") continue;
      const tag = await commandTag(ctx, command.id);
      const { keyId, source, ...rest } = command;
      items.push({ tag, sealed: await sealCommand(ctx, tag, rest), receivedAt: Date.parse(command.receivedAt) || ctx.now });
    }
    await ctx.state.call("importQueue", { items, sent });
    await ctx.kv.delete(name);
  }
  await ctx.state.call("markLegacy", { queue: true });
  ctx.legacy.queue = true;
}

// source: rest(REST 연결 키·주인) | mcp(MCP에 연결 키) | oauth(MCP에 OAuth 토큰).
export async function queueCommand(ctx, raw, source = "rest") {
  const value = typedCommandValue(raw);
  const command = isCommand(value) ? cleanCommand(value) : null;
  if (!command) {
    const reason = commandReason(value);
    return json({ error: "not_command", ...(reason ? { reason } : {}) }, 422);
  }
  // 앱 빌드가 낮아 아직 못 하는 동작은 큐에 넣지 않고 알려 준다(AIX1114A01).
  if (registry.spec(command.action)?.since) {
    const needsBuild = registry.needsBuild(command.action, (await readSync(ctx))?.appBuild);
    if (needsBuild) return json({ error: "app_too_old", needsBuild }, 422);
  }
  await ensureQueue(ctx);
  const tag = await commandTag(ctx, command.id);
  const entry = { ...command, keyId: ctx.auth.keyId, source, receivedAt: iso(ctx.now) };
  const bubble = command.action === "setBubble";
  const result = await ctx.state.call("enqueue", { tag, keyId: ctx.auth.keyId, source, sealed: await sealCommand(ctx, tag, entry), now: ctx.now, bubble });
  if (result.error === "id_conflict" || result.error === "id_used") return json({ error: result.error }, 409);
  // 앱이 가져가지 않아 큐가 꽉 찼다. 오래된 명령을 지우지 않고 새 것을 받지 않는다(AIP1114A05).
  if (result.error === "queue_full") return json({ error: "queue_full", limit: LIMITS.queue }, 429);
  if (!result.ok) {
    const retry = result.retryAfter;
    const limit = bubble ? DAILY_BUBBLE_LIMIT : DAILY_COMMAND_LIMIT;
    return json({ error: result.error, limit, retryAfter: retry, retryAfterSeconds: retry }, 429, { "retry-after": String(retry) });
  }
  notify(ctx, pushForCommand(command));
  publish(ctx, { type: "cmd", id: command.id, kind: command.action });
  return json({ ok: true, id: command.id, queued: result.queued, remainingToday: result.remaining, expiresInSeconds: QUEUE_TTL_SECONDS }, 201);
}

export async function readCommands(ctx) {
  await ensureQueue(ctx);
  const { commands, aiSeen, aiEnded } = await ctx.state.call("listQueue", { now: ctx.now });
  // 앱이 확인 간격을 정하게 AI가 마지막으로 온 지 몇 초인지(온 적 없으면 -1), 그 뒤 대화를 마쳤는지 알린다(SYN1111A03).
  const headers = {
    "x-ai-seen-ago": String(aiSeen ? Math.max(0, Math.floor((ctx.now - aiSeen) / 1000)) : -1),
    "x-ai-ended": aiEnded && (!aiSeen || aiEnded >= aiSeen) ? "1" : "0",
  };
  const dek = await ctx.ring.dek();
  const out = [];
  for (const item of commands) {
    const command = await openJson(dek, `cmd|${ctx.master}|${item.tag}`, item.sealed);
    if (command) out.push({ ...command, keyId: item.keyId, source: item.source, receivedAt: command.receivedAt ?? iso(item.receivedAt) });
  }
  return out.length ? json({ commands: out }, 200, headers) : json(null, 204, headers);
}

// AI가 대화를 마쳤다(SYN1111A03). 읽기 키도 부를 수 있다.
export async function endConversation(ctx) {
  await ctx.state.call("endSession", { now: ctx.now });
  return json({ ok: true }, 200);
}

// 지워도 24시간 받은 수는 남긴다. 그래야 앱이 큐를 비울 때마다 한도가 풀리지 않는다.
export async function deleteCommands(ctx, ids) {
  const maxIDs = LIMITS.queue + LIMITS.bubbleQueue;
  const requested = ids ? ids.split(",", maxIDs + 1) : null;
  if (requested && requested.length > maxIDs) return json({ error: "too_many_ids" }, 422);
  await ensureQueue(ctx);
  // 예전에 받은 id는 앞뒤 공백이 있을 수 있어 그대로와 다듬은 것을 모두 지운다(N10).
  const list = requested ? [...new Set(requested.flatMap((id) => [id, id.trim()]).filter(Boolean))] : null;
  const tags = list ? await Promise.all(list.map((id) => commandTag(ctx, id))) : null;
  await ctx.state.call("removeQueue", { tags });
  return json(null, 204);
}

// MARK: command results

export async function saveResults(ctx, value) {
  if (!isCommandResults(value)) return json({ error: "not_results" }, 422);
  const charge = await chargeWrites(ctx.env, ctx.state, 1, ctx.now);
  if (!charge.ok) return overBudget(charge);
  const at = iso(ctx.now);
  const entries = value.results.map(({ id, status, reason }) => ({ id, status, ...(reason ? { reason } : {}), at }));
  const ids = new Set(entries.map((e) => e.id));
  const merged = await withLock(ctx, "results", async () => {
    const old = parse((await ctx.store.get(resultName(ctx))) ?? "[]", []);
    const items = (Array.isArray(old) ? old : []).filter((e) => !ids.has(e.id)).concat(entries).slice(-RESULT_LIMIT);
    await ctx.store.put(resultName(ctx), JSON.stringify(items), { expirationTtl: QUEUE_TTL_SECONDS });
  });
  return merged.ok ? json({ ok: true }, 201) : json({ error: "busy" }, 503, { "retry-after": "2" });
}

// ASR1124A01: 「모든 데이터 지우기」(`DELETE /account/data`)가 명령 결과 목록도 지운다.
export async function deleteResults(ctx) {
  if ((await ctx.kv.get(resultName(ctx))) != null) await ctx.kv.delete(resultName(ctx));
  return json(null, 204);
}

export async function readResults(ctx) {
  const results = parse((await ctx.store.get(resultName(ctx))) ?? "[]", []);
  return Array.isArray(results) && results.length ? json({ results }, 200) : json(null, 204);
}

// 공유받은 일자만 한 번에 읽는다. 좌표나 원본 센서, 비공유 날짜는 검색하지 않는다.
export async function searchRecords(ctx, args) {
  const { from, to, query = "", kind = "all", minimumKRW = 0, offset = 0 } = args ?? {};
  if (!isDate(from) || !isDate(to) || from > to || Date.parse(to) - Date.parse(from) > 30 * DAY_MS ||
      typeof query !== "string" || query.length > 80 || !["all", "visit", "memo", "schedule", "expense", "activity", "goal", "trip", "move"].includes(kind) ||
      !Number.isFinite(minimumKRW) || minimumKRW < 0 || !Number.isSafeInteger(offset) || offset < 0)
    return json({ error: "bad_search" }, 400);
  const sync = await readSync(ctx);
  if (sync?.shareLevel === "off") return json({ error: "sharing_off" }, 403);
  const available = await storedDays(ctx, ctx.auth?.entry);
  if (!available) return json({ error: "revoked" }, 403);
  const wanted = available.filter(d => d.date >= from && d.date <= to).reverse();
  const texts = await ctx.store.getMany(wanted.map(d => d.name));
  const terms = query.trim().normalize("NFC").toLowerCase().split(/\s+/);
  const hits = [], covered = [], updatedAt = {};
  for (const [i, text] of texts.entries()) {
    const day = parse(text ?? "null", null), date = wanted[i].date;
    if (!day || day.date !== date) continue;
    covered.push(date);
    if (typeof day.updatedAt === "string" && Number.isFinite(Date.parse(day.updatedAt))) updatedAt[date] = day.updatedAt;
    for (const field of ["expenses", "goals", "trips", "moves", "visits", "memos", "plans", "records"]) {
      day[field] = Array.isArray(day[field]) ? day[field].filter(row => row && typeof row === "object") : [];
    }
    const expenses = (day.expenses ?? []).filter(e => e.kind === "expense");
    const amount = e => e.amountKRW ?? (e.currency === "KRW" ? e.amount : null);
    const total = expenses.reduce((sum, e) => sum + (amount(e) ?? 0), 0);
    if (total < minimumKRW) continue;
    function add(type, title, time, extra = {}) {
      if ((kind !== "all" && type !== kind) || typeof title !== "string") return;
      const flat = title.normalize("NFC").toLowerCase().replace(/\s/g, "");
      if (terms.every(term => flat.includes(term))) hits.push({ date, kind: type, title: title.slice(0, 160), time, ...extra });
    }
    if (sync?.shareLevel === "visits") for (const v of day.visits ?? []) add("visit", v.place, v.start);
    if (sync?.shareLevel === "visits") for (const move of day.moves) {
      const title = [move.from, move.to].filter(v => typeof v === "string" && v).join(" → ");
      if (title) add("move", title, move.start);
    }
    for (const goal of day.goals) add("goal", goal.title, goal.start);
    for (const trip of day.trips) if (Array.isArray(trip.items)) {
      for (const item of trip.items) if (item && item.status !== "skipped") add("trip", item.title, item.start);
    }
    for (const m of day.memos ?? []) add("memo", m.text, m.time);
    for (const p of day.plans ?? []) add("schedule", p.title, p.start);
    for (const r of day.records ?? []) add("activity", r.title, r.start);
    for (const e of expenses) add("expense", e.title, e.time, { amountKRW: amount(e), dayTotalKRW: total });
  }
  const missing = [];
  for (let t = Date.parse(from); t <= Date.parse(to); t += DAY_MS) {
    const date = new Date(t).toISOString().slice(0, 10);
    if (!covered.includes(date)) missing.push(date);
  }
  return json({ covered, missing, updatedAt, sync, total: hits.length, items: hits.slice(offset, offset + 50),
    nextOffset: hits.length > offset + 50 ? offset + 50 : null }, 200);
}
