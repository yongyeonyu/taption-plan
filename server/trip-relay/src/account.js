// ASR1124A01: 앱의 「모든 데이터 삭제」가 부르는 `DELETE /account/data`(주인 키만). App Store 심사 지침 5.1.1(v).
// 이 주인 키로 서버에 쌓인 것을 한 번에 지운다. 한 칸이 실패해도 나머지는 지우고, 실패한 칸 이름만 돌려준다(앱이 다음에 다시 부른다).
// 남기는 것: 주인 키 등록·PIN(앱이 같은 키를 계속 쓴다), 구매·체험 기록(user_ai_quotas — 지우기 화면이 「구매 내역과 체험 사용 여부는 유지」라고 알린다.
// 다만 그 줄의 시간대 칸은 비운다, 대표 결정 2026-11-24 ASR1124A02), 남용을 막는 하루·분 한도 수와 폐기 표시,
// 여행 공유 방(방은 주인 키와 이어 두지 않는다. 앱이 방 비밀로 만든 방은 지우고 들어간 방은 나간다, ASR1124A02).
import { revokeKeys } from "./keys.js";
import * as store from "./store.js";
import { deleteDeviceQueries } from "./device-query.js";
import { deleteToken } from "./apns.js";
import * as merchants from "./merchants.js";
import * as classifier from "./classifier.js";
import { userHash } from "./ai-core.js";
import { learningUserHash } from "./ai-learning.js";
import { ownerHash as usageOwner } from "./api-usage.js";
import { eraseSearch, openSearchStore } from "./search-store.js";
import { json } from "./http.js";

/** 이 사용자의 AI 행(일·에이전트·학습·오답 노트)과 기기 사용 수. 사용자 줄(user_ai_quotas)은 만들지도 지우지도 않고 시간대만 비운다. */
async function eraseAiRows(ctx) {
  const db = ctx.env.RELAY_DB;
  if (!db) return;
  const usage = await usageOwner(ctx.master);
  await db.prepare("DELETE FROM device_usage_daily WHERE owner_hash = ?").bind(usage).run();
  await db.prepare("DELETE FROM device_ai_route_daily WHERE owner_hash = ?").bind(usage).run();
  const row = await db.prepare("SELECT user_id FROM user_ai_quotas WHERE owner_hash = ?").bind(await userHash(ctx.master)).first();
  if (!row) return;
  // 시간대 칸은 NOT NULL이라 빈 글자로 둔다. 읽는 쪽은 기본 시간대로 보고, 앱이 다음에 시간대를 보내면 다시 채운다.
  await db.prepare("UPDATE user_ai_quotas SET time_zone = '' WHERE user_id = ?").bind(row.user_id).run();
  await db.prepare("DELETE FROM ai_tasks WHERE user_id = ?").bind(row.user_id).run();
  await db.prepare("DELETE FROM agent_tokens WHERE user_id = ?").bind(row.user_id).run();
  const learner = await learningUserHash(row.user_id);
  await db.prepare("DELETE FROM ai_learning_events WHERE user_hash = ?").bind(learner).run();
  await db.prepare("DELETE FROM ai_feedback_logs WHERE user_hash = ?").bind(learner).run();
}

// 응답을 돌려주는 지우기는 2xx만 성공. 서버 의미 검색 저장소가 아직 없으면(503 search_unavailable) 지울 것도 없다.
const ok = (response) => response.status < 300;
const STEPS = [
  ["keys", async (ctx) => { await revokeKeys(ctx, null); return true; }],
  ["commands", async (ctx) => ok(await store.deleteCommands(ctx, null))],
  ["results", async (ctx) => ok(await store.deleteResults(ctx))],
  ["activity", async (ctx) => ok(await store.deleteActivity(ctx))],
  ["plan", async (ctx) => ok(await store.deletePlan(ctx))],
  ["app", async (ctx) => ok(await store.deleteAppState(ctx))],
  ["polish", async (ctx) => ok(await store.deletePolish(ctx))],
  ["answers", async (ctx) => ok(await store.deleteAnswers(ctx))],
  ["deviceQueries", async (ctx) => ok(await deleteDeviceQueries(ctx))],
  ["tasks", async (ctx) => ok(await store.deleteFinishedTasks(ctx, true))],
  ["rules", async (ctx) => { await ctx.state.call("ruleClear", { now: ctx.now }); return true; }],
  ["push", async (ctx) => ok(await deleteToken(ctx))],
  ["merchants", async (ctx) => !ctx.env.RELAY_DB || ok(await merchants.erase(ctx))],
  ["classifier", async (ctx) => !ctx.env.RELAY_DB || ok(await classifier.erase(ctx))],
  ["ai", async (ctx) => { await eraseAiRows(ctx); return true; }],
  ["search", async (ctx, open) => eraseSearch(ctx, open)],
  ["traces", async (ctx) => { await ctx.state.call("eraseTraces"); return true; }],
];
export const ACCOUNT_ERASE_STEPS = STEPS.map(([name]) => name);

/** DELETE /account/data. 모두 지웠으면 200 {ok:true}, 일부가 실패하면 503 {error:"partial", failed:[…]}. */
export async function eraseAccountData(ctx, open = openSearchStore) {
  const failed = [];
  for (const [name, run] of STEPS) {
    try {
      if (!(await run(ctx, open))) failed.push(name);
    } catch {
      failed.push(name);
    }
  }
  return failed.length
    ? json({ error: "partial", failed }, 503, { "retry-after": "60" })
    : json({ ok: true, erased: ACCOUNT_ERASE_STEPS }, 200);
}
