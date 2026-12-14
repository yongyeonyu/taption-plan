// AIG1126A01: 외부 AI 우선 → 기다림이 지나면 내장 서버 AI가 맡는 폴백(설계서 3·10절 B).
// 대표 결정 2026-11-26: 서버 AI에 동의한 Pro(베타 포함)만, 외부 AI가 기다림(레버 fallback_minutes, 기본 10분) 안에 맡지 않은 일만,
// 모델을 부른 일은 서버 AI 횟수에서 제한 없이 차감(주·평생 한도·월 예산 규칙은 그대로, 성공만 센다).
//
// 왜 앱이 부르는가: AI 확인 목록(/tasks)의 글은 주인 키에서 나온 DEK로 봉인돼 있어 서버 혼자(cron)는 풀 수 없다.
// 그래서 앱이 켜질 때·백그라운드 새로 고침 때 `POST /ai/tasks/fallback`을 부르고, 서버는 그 요청 안에서만 일을 맡는다.
// 앱이 동의(consent.serverAI)를 실어 보내지 않으면 아무것도 하지 않는다(기본 꺼짐, 옛 앱은 부르지 않으므로 동작이 그대로다).
//
// 결과는 외부 AI와 같은 길로 돌려준다: 명령을 명령 큐에 넣고(keyId "builtin", source "built_in_ai") 일을 끝낸다(outcome.commandIds).
// 앱은 외부 AI 명령과 같은 검사로 반영한다. 내장 AI가 내는 명령은 더하기(addExpense·addSchedule·addMemo)와
// 노선 확인의 askUser·setTravelMode(사용자가 고른 노선 또는 후보가 하나뿐일 때)뿐이다.
import { BUILT_IN_AGENT, claimTask, createTask, finishTask, hasProAccess, quotaView, readSystem, ensureUser, validTimeZone, localClock, userTimeZone } from "./ai-core.js";
import { SERVER_AI_RATE, openGate, settleFailure, settleSuccess } from "./ai-gate.js";
import { backgroundTaskType, recordLearningEvent, taskPattern } from "./ai-learning.js";
import { callModel, providers, usableProviders } from "./ai-models.js";
import { COMMAND_ITEM_SCHEMA, dataBlock, redact, shapeCommand } from "./assist.js";
import { sha256Hex } from "./crypto.js";
import { json } from "./http.js";
import { finishTaskAs, openTaskRow, openTaskRows, queueCommand, readAnswerList } from "./store.js";
import { userState } from "./state.js";
import { EXPENSE_CATEGORIES, QUESTION_LIMITS } from "./validate.js";

export const FALLBACK_KEY = "builtin"; // DO의 claimedBy·명령의 keyId. 연결 id(16진수 8자)와 겹치지 않는다
export const FALLBACK_SOURCE = "built_in_ai";
export const FALLBACK_LIMITS = Object.freeze({
  modelTasks: 3,      // 한 번 부를 때 모델을 부르는 일 수(Worker 시간·지출을 묶는다)
  tasks: 10,          // 한 번에 고르는 일 수(손대지 않는 일은 세지 않는다)
  scan: 60,           // 고르려고 봉인을 풀어 보는 일 수 상한
  tries: 3,           // 모델을 부르고도 끝내지 못한 일은 이만큼만 다시 하고 외부 AI 몫으로 둔다
  deadlineMs: 28_000, // 모델 일을 모두 이 안에 끝낸다(동시 1건 잠금 60초·앱 대기보다 짧게, REV1126A02)
  minTaskMs: 6_000,   // 남은 시간이 이보다 짧으면 새 모델 일을 시작하지 않고 돌려둔다
  maxTokens: 700,
  textChars: 1500,
  commands: 2,
  lineChars: 20,
});
/** 모델을 부르는 일과 그 일에서 낼 수 있는 명령. */
export const MODEL_ACTIONS = Object.freeze({
  payment_text: ["addExpense"],
  receipt_text: ["addExpense"],
  notification_review: ["addSchedule", "addMemo"],
});
const ROUTE_MODES = ["bus", "subway"];

/** 본문 → { learning, tz } 또는 { error }. */
export function readFallback(body) {
  if (body?.format !== "bokki-ai-fallback" || body?.version !== 1) return { error: "bad_format" };
  if (body.consent?.serverAI !== true) return { error: "no_consent" };
  return { learning: body.consent?.learning === true, tz: validTimeZone(body.tz) ? body.tz : null };
}

/** 노선 후보(쉼표로 나눈 글) → 서로 다른 1~20개. */
export function routeCandidates(raw) {
  if (typeof raw !== "string") return [];
  const list = [...new Set(raw.split(",").map((v) => v.trim()).filter((v) => v && v.length <= FALLBACK_LIMITS.lineChars))];
  return list.length <= 20 ? list : [];
}

/**
 * 일 하나를 내장 AI가 어떻게 할지. null이면 손대지 않는다(외부 AI 몫으로 남긴다).
 * - model: 결제 문자·영수증(앱이 아직 넣지 못한 것, entryId 없음)·일반 알림
 * - line: 노선 후보가 하나뿐 → 그 노선으로 setTravelMode
 * - ask: 후보가 여럿 → askUser로 묻고 답을 기다린다
 * - answer: 물은 질문에 답이 왔다 → 그 노선으로 setTravelMode
 */
export function planTask(row, task, answers = []) {
  if (!row || row.status !== "waiting" || row.target || (row.fallbackTries ?? 0) >= FALLBACK_LIMITS.tries) return null;
  const context = task?.context ?? {};
  if (MODEL_ACTIONS[row.kind]) {
    if ((row.kind === "payment_text" || row.kind === "receipt_text") && context.entryId) return null; // 이미 넣은 것을 고치는 일은 외부 AI 몫
    return typeof task?.text === "string" && task.text.trim() ? { mode: "model" } : null;
  }
  if (row.kind === "route_check" && typeof context.moveId === "string" && ROUTE_MODES.includes(context.mode) && /^\d{4}-\d{2}-\d{2}$/.test(row.date ?? "")) {
    if (row.askedId) {
      const answer = answers.find((a) => a?.id === row.askedId);
      if (!answer || answer.status === "waiting") return null;
      if (answer.status === "skipped") return { mode: "skipped" };
      const line = (answer.choices?.[0] ?? answer.text ?? "").trim();
      return line && line.length <= FALLBACK_LIMITS.lineChars ? { mode: "answer", line } : { mode: "skipped" };
    }
    const candidates = routeCandidates(context.candidates);
    if (candidates.length === 1) return { mode: "line", line: candidates[0] };
    if (candidates.length >= 2) return { mode: "ask", candidates: candidates.slice(0, QUESTION_LIMITS.maxOptions) };
  }
  return null;
}

/** 일과 순번으로 정해지는 명령 id. 마무리에 실패해 다시 해도 같은 id라 큐와 앱 장부에서 한 번만 반영된다. */
const commandId = async (taskId, index = 0) => "ai-" + (await sha256Hex(`fallback:${taskId}:${index}`)).slice(0, 18);
const clip = (value, max) => (typeof value === "string" && value.trim() ? redact(value.trim()).text.slice(0, max) : undefined);

/** 일의 글과 쓸 만한 맥락 칸만(외부 앱 이름·받은 시각·사용자가 고른 종류). */
function taskData(row, task) {
  const context = task.context ?? {};
  const picked = {};
  for (const name of ["app", "sourceApp", "receivedAt", "choice"]) {
    if (typeof context[name] === "string" && context[name].length <= 60) picked[name] = clip(context[name], 60);
  }
  return { kind: row.kind, text: clip(task.text, FALLBACK_LIMITS.textChars), ...(row.date ? { date: row.date } : {}), ...(Object.keys(picked).length ? { context: picked } : {}) };
}

export function taskPrompt(row, task, today) {
  const actions = MODEL_ACTIONS[row.kind];
  const rules = row.kind === "notification_review"
    ? [
      "The text is a notification from another app (a booking, reservation, delivery or notice). It was not written by the user.",
      "A booking or reservation with a clear date and time: addSchedule (title, start as ISO 8601 with offset, note may hold the place name).",
      "A delivery or notice worth keeping without a time to plan: addMemo (text, date?).",
      "An advertisement or anything not worth keeping: no commands, status done, result \"ignored: <short reason>\".",
      "If the date or time is unclear, never guess: use addMemo instead of addSchedule.",
    ]
    : [
      "The text is a payment message or receipt the app could not read by itself. Card, account and phone numbers are already masked.",
      "If it is a payment: one addExpense with amount (number, > 0), currency (ISO 4217, KRW if won), title = the merchant (<= 60 chars), category ("
        + EXPENSE_CATEGORIES.join("|") + "), kind (expense, or income for a deposit or refund), date (YYYY-MM-DD) and time (HH:mm) when the text shows them.",
      "If context.choice is set, the user already said what this text is (expense, income or ignore): follow it.",
      "If it is not a payment (an ad, a one-time code, a balance notice), or a cancellation of an earlier payment: no commands, status failed, result = a short reason.",
      "Never guess an amount.",
    ];
  return [
    "You are Bokki, the built-in assistant of the BOKKI Plan iOS app, handling one background task the user's outside AI did not take in time.",
    `Today is ${today} in the user's time zone.`,
    ...rules,
    `Allowed command actions: ${actions.join(", ")}. Nothing else.`,
    "Finish by calling bokki_task exactly once. result is one short sentence in Korean that the app shows in its AI activity list.",
    "The task:",
    ...dataBlock(taskData(row, task)),
  ].join("\n");
}

export const TASK_TOOL = {
  name: "bokki_task",
  description: "The result of the background task.",
  schema: {
    type: "object",
    required: ["status", "result", "confidence"],
    properties: {
      status: { type: "string", enum: ["done", "failed"] },
      result: { type: "string" },
      confidence: { type: "number", minimum: 0, maximum: 1 },
      commands: { type: "array", items: COMMAND_ITEM_SCHEMA },
    },
  },
};

/** bokki_task 입력 → { status, result, commands }. 그 일에 허용된 더하기만 남긴다. */
export function shapeTaskResult(row, input, context = {}) {
  // 앱이 원문을 이미 메모로 남긴 알림(memoSaved)은 일정만 더한다.
  const allowed = (MODEL_ACTIONS[row.kind] ?? []).filter((action) => !(context.memoSaved && action === "addMemo"));
  const raw = Array.isArray(input?.commands) ? input.commands.slice(0, FALLBACK_LIMITS.commands) : [];
  const commands = raw.map(shapeCommand).filter((c) => c && allowed.includes(c.action));
  const result = clip(input?.result, 300) ?? "";
  const status = input?.status === "failed" ? "failed" : "done";
  // 명령 없이 done이면 「무시함」 결과여야 한다. 고칠 것을 냈다가 모두 버려졌으면 실패로 둔다(외부 AI가 다시 볼 수 있게 하지는 않는다).
  if (status === "done" && !commands.length && raw.length) return { status: "failed", result: result || "rejected_commands", commands: [], rejected: true };
  return { status, result, commands: status === "done" ? commands : [] };
}

// MARK: 경로

const fail = (status, error, extra = {}) => json({ error, ...extra }, status);

/** 빌트인 몫으로 명령 하나를 큐에 넣는다. 성공하면 명령 id. */
async function enqueue(ctx, command, taskId) {
  const as = { ...ctx, auth: { ...ctx.auth, keyId: FALLBACK_KEY } };
  const response = await queueCommand(as, { ...command, taskId }, FALLBACK_SOURCE);
  return response.status === 201 ? command.id : null;
}

/** D1 ai_tasks에 내장 AI 몫으로 한 줄(운영 통계·중복 방지 기록). */
async function ledger(db, user, config, kind, now, status) {
  const task = await createTask(db, { userId: user.user_id, taskType: backgroundTaskType(kind), hasExternal: false, config, now });
  if (task.error || !task.created) return null;
  const claim = await claimTask(db, { reqId: task.reqId, agtId: BUILT_IN_AGENT, source: FALLBACK_SOURCE, now, leaseMs: config.claim_lease_minutes * 60_000, userId: user.user_id });
  if (claim.claimed) await finishTask(db, { reqId: task.reqId, agtId: BUILT_IN_AGENT, version: claim.version, status, now, userId: user.user_id });
  return task.reqId;
}

/**
 * POST /ai/tasks/fallback (주인 키). 기다림이 지난 일만 맡는다. 맡을 것이 없으면 D1·모델을 거의 쓰지 않는다.
 * 응답: { format: "bokki-ai-fallback-result", version: 1, handled: [{ id, kind, status, commands }], waiting, quota? }
 */
export async function fallbackRoute(ctx, body) {
  // 앱이 먼저 끊어도 맡은 일을 마치거나 돌려두고 잠금을 푼다(waitUntil).
  const work = runFallback(ctx, body);
  ctx.defer?.(work.catch(() => {}));
  return await work;
}

async function runFallback(ctx, body) {
  const db = ctx.env.RELAY_DB;
  if (!db) return fail(503, "unavailable");
  const parsed = readFallback(body);
  if (parsed.error) return fail(parsed.error === "no_consent" ? 403 : 400, parsed.error);
  const now = ctx.now;
  const user = await ensureUser(db, ctx.master, now, parsed.tz);
  if (!hasProAccess(user)) return fail(403, "pro_required", { code: "pro_required" });
  const { config } = await readSystem(db);
  const waitMs = config.external_first ? config.fallback_minutes * 60_000 : 0;

  // 1) 열린 일 가운데 기다림이 지났고 내장 AI가 할 수 있는 것만 고른다(봉인을 풀어 맥락을 본다).
  const rows = (await openTaskRows(ctx)).filter((t) => t.status === "waiting" && !t.target && now - t.updatedAt >= waitMs
    && (MODEL_ACTIONS[t.kind] || t.kind === "route_check") && (t.fallbackTries ?? 0) < FALLBACK_LIMITS.tries).slice(0, FALLBACK_LIMITS.scan);
  const answers = rows.some((t) => t.askedId) ? await readAnswerList(ctx) : [];
  const picked = [];
  for (const row of rows) {
    if (picked.length >= FALLBACK_LIMITS.tasks) break;
    const task = await openTaskRow(ctx, row);
    const plan = planTask(row, task, answers);
    if (plan) picked.push({ row, task, plan });
  }
  const modelPicks = picked.filter((p) => p.plan.mode === "model");
  const waiting = rows.length;
  if (!picked.length) return json({ format: "bokki-ai-fallback-result", version: 1, handled: [], waiting }, 200);

  // 2) 모델이 필요하면 관문(월 예산·주/평생 한도·분당·동시 1건)을 한 번 연다. 막히면 모델 일은 남겨 두고 나머지만 한다.
  let gate = null, budget = 0, blocked = null;
  if (modelPicks.length) {
    if (!usableProviders(providers(ctx.env), config).length) blocked = "ai_unavailable";
    else {
      const opened = await openGate(ctx, { db, tz: parsed.tz, reason: "classify", lock: SERVER_AI_RATE.backgroundLock });
      if (opened.response) blocked = (await opened.response.clone().json().catch(() => ({}))).error ?? "blocked";
      // CRD1128A01 2-1: 절약 모드면 맡긴 일 대신 처리의 모델 호출을 멈춘다(모델 일은 남겨 두고, 규칙으로 되는 일만 한다).
      else if (opened.budget?.saver) { await opened.release(); blocked = "budget_saver"; }
      else { gate = opened; budget = Math.min(FALLBACK_LIMITS.modelTasks, quotaView(gate.user, gate.config, now).remaining ?? FALLBACK_LIMITS.modelTasks); }
    }
  }
  const work = picked.filter((p) => p.plan.mode !== "model" || (gate && budget-- > 0));
  const handled = [];
  let quota = null;
  const deadline = Date.now() + (Number(ctx.env.AI_FALLBACK_DEADLINE_MS) > 0 ? Number(ctx.env.AI_FALLBACK_DEADLINE_MS) : FALLBACK_LIMITS.deadlineMs);
  try {
    // 3) 고른 일만 맡는다. 그 사이 외부 AI가 가져간 일은 빠진다.
    const { tasks: claimed } = work.length
      ? await ctx.state.call("taskClaimIds", { ids: work.map((p) => p.row.id), keyId: FALLBACK_KEY, now, waitMs })
      : { tasks: [] };
    const mine = new Set(claimed.map((t) => t.id));
    const today = localClock(now, userTimeZone(user)).day;
    for (const { row, task, plan } of work.filter((p) => mine.has(p.row.id))) {
      const attempt = { spent: false }; // 모델을 불렀는지
      try {
        if (plan.mode === "model" && deadline - Date.now() < FALLBACK_LIMITS.minTaskMs) {
          await ctx.state.call("taskRelease", { ids: [row.id], keyId: FALLBACK_KEY, now });
          continue;
        }
        const done = plan.mode === "model"
          ? await runModel(ctx, db, gate, row, task, today, attempt, deadline)
          : await runRoute(ctx, row, task, plan);
        if (!done) { await ctx.state.call("taskRelease", { ids: [row.id], keyId: FALLBACK_KEY, now, spent: attempt.spent }); continue; }
        if (done.quota) quota = done.quota;
        const reqId = await ledger(db, user, config, row.kind, now, done.status === "failed" ? "failed" : "done");
        if (parsed.learning && reqId && done.learn !== false) {
          try {
            await recordLearningEvent(ctx.env, {
              id: reqId, userId: user.user_id, agtId: BUILT_IN_AGENT, source: FALLBACK_SOURCE, taskType: backgroundTaskType(row.kind),
              pattern: taskPattern({ kind: row.kind, status: done.status, outcome: { commandIds: done.commandIds } }), now,
            });
          } catch { /* 학습 기록은 결과보다 덜 중요하다 */ }
        }
        handled.push({ id: row.id, kind: row.kind, status: done.status, commands: done.commandIds.length });
      } catch (error) {
        console.warn(JSON.stringify({ ai: "fallback_task_failed", kind: row.kind, error: String(error?.message ?? error).slice(0, 80) }));
        await ctx.state.call("taskRelease", { ids: [row.id], keyId: FALLBACK_KEY, now, spent: attempt.spent }).catch(() => {});
      }
    }
  } finally {
    if (gate) await gate.release();
  }
  return json({
    format: "bokki-ai-fallback-result", version: 1, handled, waiting,
    ...(blocked && modelPicks.length ? { blocked } : {}), ...(quota ? { quota } : {}),
  }, 200);
}

/** 노선 확인: 묻기·답 반영·후보 하나. 모델·쿼터를 쓰지 않는다. */
async function runRoute(ctx, row, task, plan) {
  if (plan.mode === "skipped") {
    await finishTaskAs(ctx, FALLBACK_KEY, { id: row.id, status: "done", result: "사용자가 노선 선택을 건너뛰었어요." });
    return { status: "done", result: "skipped", commandIds: [], learn: false };
  }
  const context = task.context ?? {};
  if (plan.mode === "ask") {
    const from = clip(context.from, 30), to = clip(context.to, 30);
    const where = from && to ? `${from} → ${to} ` : "";
    const question = `${row.date} ${where}${context.mode === "subway" ? "지하철 노선" : "버스 번호"}을 골라 주세요.`.slice(0, QUESTION_LIMITS.question);
    const id = await enqueue(ctx, { format: "bokki-command", version: 1, id: await commandId(row.id), action: "askUser", question, options: plan.candidates }, row.id);
    if (!id) return null;
    await finishTaskAs(ctx, FALLBACK_KEY, { id: row.id, status: "done", result: "어느 노선이었는지 물었어요.", outcome: { commandIds: [id], askedQuestionId: id, needsUser: true }, askedId: id });
    return { status: "asked", result: "asked", commandIds: [id], learn: false };
  }
  const id = await enqueue(ctx, { format: "bokki-command", version: 1, id: await commandId(row.id, 1), action: "setTravelMode", date: row.date, moveId: context.moveId, mode: context.mode, line: plan.line }, row.id);
  if (!id) return null;
  await finishTaskAs(ctx, FALLBACK_KEY, { id: row.id, status: "done", result: `${plan.line}(으)로 고쳤어요.`, outcome: { commandIds: [id] } });
  return { status: "done", result: "line", commandIds: [id], learn: false };
}

/** 모델 일: 결제 문자·영수증·알림. 성공한 응답만 쿼터에서 1회. */
async function runModel(ctx, db, gate, row, task, today, attempt, deadline) {
  const global = await userState(ctx.env, "global:ai-command").call("countDaily", { name: "ai-command", limit: Number(ctx.env.AI_COMMAND_GLOBAL_DAILY) > 0 ? Number(ctx.env.AI_COMMAND_GLOBAL_DAILY) : 500, now: ctx.now });
  if (!global.ok) return null;
  const list = usableProviders(providers(ctx.env), gate.config);
  attempt.spent = true;
  const result = await callModel(list, {
    system: taskPrompt(row, task, today), messages: [{ role: "user", text: "Handle the task." }], tools: [TASK_TOOL], maxTokens: FALLBACK_LIMITS.maxTokens, temperature: 0.1,
  }, { fetcher: ctx.env.FETCH ?? fetch, now: ctx.now, deadline });
  const rounds = result.ok ? [{ model: result.model, usage: result.usage }] : [];
  const call = result.ok ? result.toolCalls.find((c) => c.name === TASK_TOOL.name) : null;
  if (!call) {
    await settleFailure(ctx, db, rounds, "fallback");
    return null;
  }
  const shaped = shapeTaskResult(row, call.input, task.context ?? {});
  const commandIds = [];
  for (const [index, command] of shaped.commands.entries()) {
    const id = await enqueue(ctx, { ...command, id: await commandId(row.id, index) }, row.id);
    if (id) commandIds.push(id);
  }
  if (shaped.commands.length && !commandIds.length) { await settleFailure(ctx, db, rounds, "fallback"); return null; }
  const status = shaped.status === "done" ? "done" : "failed";
  await finishTaskAs(ctx, FALLBACK_KEY, {
    id: row.id, status, ...(status === "done" ? { result: shaped.result || "처리했어요." } : { reason: (shaped.result || "not_handled").slice(0, 200) }),
    ...(commandIds.length ? { outcome: { commandIds } } : {}),
  });
  // 낸 명령이 모두 버려졌으면 성공이 아니므로 횟수를 세지 않는다(지출만 적는다).
  if (shaped.rejected) { await settleFailure(ctx, db, rounds, "fallback"); return { status, result: shaped.result, commandIds }; }
  const quota = await settleSuccess(ctx, db, gate, { rounds, reason: "classify", path: "fallback" });
  return { status, result: shaped.result, commandIds, quota };
}
