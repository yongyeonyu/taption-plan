// QTA1124A01 7-3·7-4·10-4: 서버 AI 두 길(`POST /ai/command`·`POST /ai/converse`)이 같이 타는 관문.
// 순서: 사용자·레버 읽기(D1 두 번, 전과 같음) → 체험 종료(403) → 월 예산(503) → 주·평생 한도(429) → 분당 6회·동시 1건(429, 대화와 맡긴 일 대신 처리는 따로 센다).
// 앞에서 걸리면 모델을 부르지 않고, 쿼터·분당 카운터도 쓰지 않고, ai_tasks 행도 만들지 않는다. 체험 종료만 감사용 사유 수(ai-blocked-…)를 센다.
// 통과하면 동시 1건 락을 쥔 채 돌려준다. 부른 쪽이 반드시 finally에서 release()를 부른다(만료 60초라 죽어도 스스로 풀린다).
import {
  addSpend, budgetPaused, budgetState, chargeQuota, countRoute, ensureUser, maybeBetaNotice, notePause, quotaExceeded, quotaView,
  rateLimited, readSystem, trialExpired,
} from "./ai-core.js";
import { spendOf } from "./ai-pricing.js";
import { recordAiUsage } from "./ai-usage.js";

export const SERVER_AI_RATE = Object.freeze({
  perMinute: 6,            // 기기별 분당 상한(두 길 합쳐서)
  minuteCounter: "ai-cmd",
  lock: "ai-call",         // 기존 claim/release(LIMITS.lockMs = 60초)를 AI 이름으로만 쓴다
  backgroundLock: "ai-fallback", // 맡긴 일 대신 처리(대표 결정 2026-11-26: 대화를 막지 않게 따로 1건)
  busyRetrySeconds: 5,
});

/**
 * 관문을 연다. 막히면 { response }. 통과하면 { user, config, budget, release }.
 * counted가 false면(2차 왕복) 주·평생 한도를 보지 않는다 — 1차에서 이미 셌다. 체험·예산·분당·락은 똑같이 본다.
 */
export async function openGate(ctx, { db, tz = null, reason = "other", counted = true, lock: lockName = SERVER_AI_RATE.lock }) {
  const now = ctx.now;
  const user = await ensureUser(db, ctx.master, now, tz);
  const system = await readSystem(db);
  const { config } = system;
  const view = quotaView(user, config, now);
  if (!view.serverAi) {
    await countRoute(ctx.env, "ai-blocked", reason, now);
    return { response: trialExpired(view) };
  }
  const budget = budgetState(system, config, now);
  if (budget.paused) {
    // 그 달 알림 표시는 월 임계로 멈출 때만 쓴다(하루 상한·on_device가 먼저 쓰면 정작 월 정지 때 알림이 빠진다).
    if (budget.pauseReason === "month" && !budget.notified) await notePause(db, budget, now);
    return { response: budgetPaused() };
  }
  if (counted && view.remaining === 0) return { response: quotaExceeded(view) };
  const minute = await ctx.state.call("countMinute", { name: SERVER_AI_RATE.minuteCounter, limit: SERVER_AI_RATE.perMinute, now });
  if (!minute.ok) return { response: rateLimited(minute.retryAfter) };
  const lock = await ctx.state.call("claim", { name: lockName, now });
  if (!lock.ok) return { response: rateLimited(SERVER_AI_RATE.busyRetrySeconds) };
  try { await maybeBetaNotice(ctx, db, user, config, now); } catch { /* 예고는 답을 막지 않는다 */ }
  return { user, config, budget, release: () => ctx.state.call("release", { name: lockName, at: now }).catch(() => {}) };
}

/**
 * 성공한 응답 뒤: (counted면) 쿼터 1회 차감 + 지출 누적 + 서버 라우팅 사유 수. 돌려주는 값은 응답에 실을 quota 블록.
 * 경합으로 차감이 막혀도 이미 한 일은 돌려준다(그때는 행을 다시 읽어 보여 준다).
 */
export async function settleSuccess(ctx, db, gate, { rounds, counted = true, reason = "other", path = "command" }) {
  const now = ctx.now;
  const spend = spendOf(rounds);
  const charged = counted ? await chargeQuota(db, gate.user, gate.config, now, spend) : null;
  await addSpend(db, now, spend);
  await recordAiUsage(db, now, { path, rounds });
  await countRoute(ctx.env, "ai-route", reason, now);
  const row = charged ?? await db.prepare("SELECT * FROM user_ai_quotas WHERE user_id = ?").bind(gate.user.user_id).first() ?? gate.user;
  return quotaView(row, gate.config, now);
}

/** 실패한 응답 뒤: 쿼터는 세지 않는다. 도구 왕복 가운데 앞선 왕복이 이미 토큰을 썼으면 그 몫만 서버 전체 지출에 넣는다. */
export async function settleFailure(ctx, db, rounds, path = "command") {
  await addSpend(db, ctx.now, spendOf(rounds));
  await recordAiUsage(db, ctx.now, { path, rounds, failed: true });
}
