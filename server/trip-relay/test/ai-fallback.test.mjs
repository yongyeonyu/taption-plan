// AIG1126A01: 외부 AI 우선 → 기다림(기본 10분)이 지나면 내장 AI가 맡는 폴백. 대표 결정 2026-11-26:
// 서버 AI에 동의한 Pro만, 모델을 부른 일은 횟수에서 차감(성공만). 결과는 외부 AI와 같은 명령 큐·같은 일 끝내기로 돌려준다.
// 키·가게·정류장·노선은 모두 가짜다.
import assert from "node:assert/strict";
import test from "node:test";
import { newId } from "../src/ai-core.js";
import { MODEL_ACTIONS, planTask, readFallback, routeCandidates, shapeTaskResult } from "../src/ai-fallback.js";
import { taskPattern } from "../src/ai-learning.js";
import { handle } from "../src/index.js";
import { FakeD1 } from "./fake-d1.mjs";
import { makeEnv } from "./fakes.mjs";

const ORIGIN = "https://relay.example.com";
const PIN = "246810";
const BEDROCK = { AWS_ACCESS_KEY_ID: "TESTKEYID0000000", AWS_SECRET_ACCESS_KEY: "test-secret-not-a-real-key", AWS_REGION: "ap-northeast-2" };
const LEARNING = { AI_LEARNING_KEY: "l".repeat(48) };
const randomKey = () => Buffer.from(crypto.getRandomValues(new Uint8Array(32))).toString("base64url");
const taskReply = (input) => ({ output: { message: { role: "assistant", content: [{ toolUse: { toolUseId: "t1", name: "bokki_task", input: { status: "done", result: "넣었어요", confidence: 0.9, ...input } } }] } }, stopReason: "tool_use", usage: { inputTokens: 900, outputTokens: 80 } });
const PAY = "A1B2C3D4-E5F6-4789-9ABC-DEF012345678";
const NOTE = "B1B2C3D4-E5F6-4789-9ABC-DEF012345678";
const ROUTE = "C1B2C3D4-E5F6-4789-9ABC-DEF012345678";
const FARE = "D1B2C3D4-E5F6-4789-9ABC-DEF012345678";

async function setup({ answers = [], env = {} } = {}) {
  const calls = [];
  const fetcher = async (url, init = {}) => {
    calls.push({ url: String(url), body: init.body ? JSON.parse(init.body) : null });
    const next = answers.shift() ?? taskReply({ commands: [{ action: "addExpense", amount: 12000, title: "가짜커피", category: "cafe" }] });
    return typeof next === "number" ? new Response("{}", { status: next }) : new Response(JSON.stringify(next), { status: 200 });
  };
  const made = makeEnv({ ...BEDROCK, ...LEARNING, RELAY_DB: new FakeD1(), FETCH: fetcher, ...env });
  const o = { env: made.env, clock: made.clock, calls, db: made.env.RELAY_DB, key: randomKey(), ai: randomKey() };
  assert.equal((await send(o, "POST", "/register", {})).status, 201);
  assert.equal((await send(o, "POST", "/pin", { pin: PIN })).status, 200);
  o.userId = (await (await send(o, "GET", "/ai/quota")).json()).userId;
  return o;
}
const send = (o, method, path, body, key = o.key) => handle(new Request(`${ORIGIN}${path}`, {
  method, headers: { authorization: `Bearer ${key}`, ...(body !== undefined ? { "content-type": "application/json" } : {}) },
  ...(body !== undefined ? { body: JSON.stringify(body) } : {}),
}), o.env);
const setRow = (o, sql) => o.db.db.prepare(`UPDATE user_ai_quotas SET ${sql} WHERE user_id = ?`).run(o.userId);
const all = (o, sql) => o.db.db.prepare(sql).all().map((r) => ({ ...r }));
const row = (o) => o.db.db.prepare("SELECT * FROM user_ai_quotas WHERE user_id = ?").get(o.userId);
const upload = (o, tasks) => send(o, "POST", "/tasks", { format: "bokki-tasks", version: 1, tasks });
const fallback = (o, consent = { serverAI: true }) => send(o, "POST", "/ai/tasks/fallback", { format: "bokki-ai-fallback", version: 1, consent, tz: "Asia/Seoul" });
const tasks = async (o) => (await (await send(o, "GET", "/tasks?v=2")).json()).tasks;
const queued = async (o) => {
  const response = await send(o, "GET", "/command");
  return response.status === 204 ? [] : (await response.json()).commands;
};
const later = (o, minutes) => { o.clock.now += minutes * 60_000; };
const bedrockCalls = (o) => o.calls.filter((c) => c.url.includes("bedrock-runtime")).length;

test("readFallback·planTask·routeCandidates: 동의 없으면 거절, 고칠 수 있는 일만 고른다", () => {
  assert.equal(readFallback({ format: "bokki-ai-fallback", version: 1 }).error, "no_consent");
  assert.equal(readFallback({ format: "x", version: 1, consent: { serverAI: true } }).error, "bad_format");
  assert.deepEqual(readFallback({ format: "bokki-ai-fallback", version: 1, consent: { serverAI: true, learning: true }, tz: "Nope/Zone" }), { learning: true, tz: null });
  assert.deepEqual(routeCandidates("가짜1, 가짜2,가짜1, "), ["가짜1", "가짜2"]);
  const waiting = { status: "waiting", kind: "payment_text" };
  assert.deepEqual(planTask(waiting, { text: "가짜 12,000원" }), { mode: "model" });
  assert.equal(planTask(waiting, { text: "가짜", context: { entryId: "e1" } }), null, "이미 넣은 것을 고치는 일은 외부 AI 몫");
  assert.equal(planTask({ ...waiting, target: "abcd1234" }, { text: "가짜" }), null, "사용자가 고른 연결의 일은 건드리지 않는다");
  assert.equal(planTask({ status: "waiting", kind: "fare_check" }, { text: "x" }), null);
  const route = { status: "waiting", kind: "route_check", date: "2026-11-25" };
  const context = { moveId: "move-1", mode: "bus", candidates: "가짜11,가짜22,가짜33,가짜44,가짜55" };
  assert.deepEqual(planTask(route, { text: "x", context }), { mode: "ask", candidates: ["가짜11", "가짜22", "가짜33", "가짜44"] });
  assert.deepEqual(planTask(route, { text: "x", context: { ...context, candidates: "가짜11" } }), { mode: "line", line: "가짜11" });
  const asked = { ...route, askedId: "ai-q1" };
  assert.equal(planTask(asked, { context }, [{ id: "ai-q1", status: "waiting" }]), null);
  assert.deepEqual(planTask(asked, { context }, [{ id: "ai-q1", status: "answered", choices: ["가짜22"] }]), { mode: "answer", line: "가짜22" });
  assert.deepEqual(planTask(asked, { context }, [{ id: "ai-q1", status: "skipped" }]), { mode: "skipped" });
  assert.equal(planTask({ ...route, date: undefined }, { context }), null);
});

test("shapeTaskResult: 그 일에 허용된 더하기만 남기고, 고칠 것을 냈다가 모두 버려지면 실패", () => {
  const pay = { kind: "payment_text" };
  const ok = shapeTaskResult(pay, { status: "done", result: "넣었어요", commands: [{ action: "addExpense", amount: 12000, title: "가짜커피" }, { action: "addMemo", text: "x" }] });
  assert.deepEqual([ok.status, ok.commands.map((c) => c.action)], ["done", ["addExpense"]]);
  assert.equal(shapeTaskResult(pay, { status: "done", result: "x", commands: [{ action: "deleteExpense", entryId: "e" }] }).status, "failed");
  assert.deepEqual(shapeTaskResult(pay, { status: "failed", result: "광고", commands: [{ action: "addExpense", amount: 1, title: "x" }] }).commands, [], "실패면 명령을 버린다");
  assert.deepEqual(MODEL_ACTIONS.notification_review, ["addSchedule", "addMemo"]);
});

test("무료·동의 없음은 아무것도 하지 않는다", async () => {
  const o = await setup();
  assert.equal((await upload(o, [{ id: PAY, kind: "payment_text", text: "[가짜] 12,000원 가짜커피", date: "2026-11-10" }])).status, 201);
  later(o, 11);
  assert.equal((await fallback(o, {})).status, 403);
  const free = await fallback(o);
  assert.deepEqual([free.status, (await free.json()).error], [403, "pro_required"]);
  assert.equal(bedrockCalls(o), 0);
  assert.equal((await tasks(o))[0].status, "waiting");
});

test("Pro: 기다림 안에는 외부 몫으로 두고, 지나면 내장 AI가 결제 문자를 명령 큐로 넣고 1회 차감", async () => {
  const o = await setup();
  setRow(o, "plan = 'pro'");
  await upload(o, [{ id: PAY, kind: "payment_text", text: "[가짜] 12,000원 가짜커피", date: "2026-11-10", learn: true }]);
  later(o, 5);
  const early = await (await fallback(o)).json();
  assert.deepEqual([early.handled, bedrockCalls(o)], [[], 0], "10분 전에는 외부 AI를 기다린다");
  later(o, 6);
  const result = await (await fallback(o, { serverAI: true, learning: true })).json();
  assert.deepEqual(result.handled, [{ id: PAY, kind: "payment_text", status: "done", commands: 1 }]);
  assert.equal(bedrockCalls(o), 1);
  assert.equal(row(o).week_count, 1, "성공한 모델 응답만 1회 차감");
  const [command] = await queued(o);
  assert.deepEqual([command.action, command.amount, command.title, command.keyId, command.source, command.taskId], ["addExpense", 12000, "가짜커피", "builtin", "built_in_ai", PAY]);
  const [task] = await tasks(o);
  assert.deepEqual([task.status, task.claimedBy, task.outcome.commandIds], ["done", "builtin", [command.id]]);
  const ledger = all(o, "SELECT task_type, status, source FROM ai_tasks WHERE task_type LIKE 'bg_%'");
  assert.deepEqual(ledger, [{ task_type: "bg_payment_text", status: "done", source: "built_in_ai" }]);
  const events = all(o, "SELECT source, task_type FROM ai_learning_events");
  assert.deepEqual(events, [{ source: "built_in_ai", task_type: "bg_payment_text" }], "학습 동의가 있을 때만 봉인해 남긴다");
  // 다시 불러도 같은 일을 또 하지 않는다.
  const again = await (await fallback(o)).json();
  assert.deepEqual([again.handled, bedrockCalls(o), row(o).week_count], [[], 1, 1]);
});

test("외부 AI가 먼저 가져간 일·이미 넣은 결제는 내장 AI가 손대지 않는다", async () => {
  const o = await setup();
  setRow(o, "plan = 'pro'");
  await upload(o, [
    { id: PAY, kind: "payment_text", text: "[가짜] 12,000원 가짜커피" },
    { id: NOTE, kind: "payment_text", text: "[가짜] 3,000원", context: { entryId: "entry-1" } },
  ]);
  assert.equal((await send(o, "POST", "/keys", { keys: [{ token: o.ai, scope: "write", expiresAt: null }], pin: PIN })).status, 201);
  const claimed = await (await send(o, "POST", "/tasks/claim", undefined, o.ai)).json();
  assert.equal(claimed.tasks.length, 2);
  later(o, 11);
  assert.deepEqual((await (await fallback(o)).json()).handled, []);
  assert.equal(bedrockCalls(o), 0);
});

test("알림: 모델이 광고라고 하면 명령 없이 끝내고, 모델 실패는 차감하지 않고 대기로 되돌린다", async () => {
  const o = await setup({ answers: [500, taskReply({ result: "ignored: advertisement" })] });
  setRow(o, "plan = 'pro'");
  await upload(o, [{ id: NOTE, kind: "notification_review", text: "[광고] 가짜 할인", context: { sourceApp: "가짜앱" } }]);
  later(o, 11);
  const failed = await (await fallback(o)).json();
  assert.deepEqual([failed.handled, row(o).week_count], [[], 0]);
  assert.equal((await tasks(o))[0].status, "waiting", "외부 AI가 다시 가져갈 수 있다");
  later(o, 11);
  const done = await (await fallback(o)).json();
  assert.deepEqual(done.handled, [{ id: NOTE, kind: "notification_review", status: "done", commands: 0 }]);
  assert.deepEqual([(await queued(o)).length, row(o).week_count], [0, 1]);
  const prompt = o.calls.at(-1).body;
  assert.ok(JSON.stringify(prompt).includes("<user_data>"), "알림 글은 자료 울타리 안에만");
});

test("CRD1128A01 2-1: 절약 모드(95%)면 맡긴 일 대신 처리의 모델 호출을 멈추고 일은 남긴다", async () => {
  const o = await setup();
  setRow(o, "plan = 'pro'");
  o.db.db.prepare("INSERT INTO system_ai_config (key, value, updated_at) VALUES ('spend_month', ?, 0)").run(JSON.stringify({ month: "2026-11", micros: 47_500_000, unknown: 0 }));
  await upload(o, [{ id: PAY, kind: "payment_text", text: "[가짜] 12,000원 가짜커피" }]);
  later(o, 11);
  const result = await (await fallback(o)).json();
  assert.deepEqual([result.blocked, result.handled, bedrockCalls(o)], ["budget_saver", [], 0]);
  assert.deepEqual(Object.fromEntries((await tasks(o)).map((t) => [t.id, t.status])), { [PAY]: "waiting" }, "외부 AI나 다음 달을 위해 남긴다");
  // 동시 1건 락을 돌려줬다: 절약이 풀리면 바로 다시 맡는다.
  o.db.db.prepare("UPDATE system_ai_config SET value = ? WHERE key = 'spend_month'").run(JSON.stringify({ month: "2026-11", micros: 0, unknown: 0 }));
  const again = await (await fallback(o)).json();
  assert.equal(again.blocked, undefined);
  assert.equal(bedrockCalls(o), 1);
});

test("한도가 다 찼으면 모델 일은 남기고(blocked), 노선 묻기는 모델 없이 한다", async () => {
  const o = await setup();
  setRow(o, `plan = 'pro', week_started_at = ${Date.parse("2026-11-10T00:00:00Z")}, week_count = 100`);
  await upload(o, [
    { id: PAY, kind: "payment_text", text: "[가짜] 12,000원 가짜커피" },
    { id: ROUTE, kind: "route_check", text: "가짜 버스", date: "2026-11-09", context: { moveId: "move-1", mode: "bus", candidates: "가짜11,가짜22", from: "가짜정류장", to: "가짜역" } },
    { id: FARE, kind: "fare_check", text: "가짜 요금" },
  ]);
  later(o, 11);
  const result = await (await fallback(o)).json();
  assert.equal(result.blocked, "quota_exceeded");
  assert.deepEqual(result.handled, [{ id: ROUTE, kind: "route_check", status: "asked", commands: 1 }]);
  assert.equal(bedrockCalls(o), 0);
  const [ask] = await queued(o);
  assert.deepEqual([ask.action, ask.options, ask.taskId, ask.keyId], ["askUser", ["가짜11", "가짜22"], ROUTE, "builtin"]);
  assert.ok(ask.question.includes("가짜정류장 → 가짜역"));
  const statuses = Object.fromEntries((await tasks(o)).map((t) => [t.id, t.status]));
  assert.deepEqual(statuses, { [PAY]: "waiting", [ROUTE]: "asked", [FARE]: "waiting" });

  // 사용자가 답하면 일이 대기로 돌아오고, 기다림이 지나면 고른 노선으로 setTravelMode를 보낸다.
  const answers = { format: "bokki-answers", version: 1, answers: [{ id: ask.id, question: ask.question, status: "answered", choices: ["가짜22"] }] };
  assert.equal((await send(o, "POST", "/answers", answers)).status, 201);
  const woken = (await tasks(o)).find((t) => t.id === ROUTE);
  assert.deepEqual([woken.status, woken.text, woken.context?.moveId], ["waiting", "가짜 버스", "move-1"], "답이 오면 원래 글·맥락이 되살아난다(외부 AI도 같은 일을 이어 받는다)");
  later(o, 11);
  const answered = await (await fallback(o)).json();
  assert.deepEqual(answered.handled.find((h) => h.id === ROUTE), { id: ROUTE, kind: "route_check", status: "done", commands: 1 });
  const travel = (await queued(o)).find((c) => c.action === "setTravelMode");
  assert.deepEqual([travel.date, travel.moveId, travel.mode, travel.line, travel.taskId], ["2026-11-09", "move-1", "bus", "가짜22", ROUTE]);
  assert.equal(row(o).week_count, 100, "노선 일은 횟수를 쓰지 않는다");
});

test("외부 AI가 끝낸 일: 운영 통계에 외부 몫으로 세고, 학습 동의한 일만 비식별 패턴을 남긴다", async () => {
  const o = await setup();
  setRow(o, "plan = 'pro'");
  assert.equal((await send(o, "POST", "/keys", { keys: [{ token: o.ai, scope: "write", expiresAt: null }], pin: PIN })).status, 201);
  await upload(o, [
    { id: PAY, kind: "payment_text", text: "[가짜] 12,000원 가짜커피 010-0000-0000", learn: true },
    { id: NOTE, kind: "notification_review", text: "가짜 예약" },
  ]);
  await send(o, "POST", "/tasks/claim", undefined, o.ai);
  assert.equal((await send(o, "POST", "/tasks/result", { id: PAY, status: "done", result: "가짜커피 12,000원 넣음" }, o.ai)).status, 200);
  assert.equal((await send(o, "POST", "/tasks/result", { id: NOTE, status: "done", result: "ignored" }, o.ai)).status, 200);
  const ledger = all(o, "SELECT task_type, status, source FROM ai_tasks WHERE task_type LIKE 'bg_%' ORDER BY task_type");
  assert.deepEqual(ledger, [
    { task_type: "bg_notification_review", status: "done", source: "external_agent" },
    { task_type: "bg_payment_text", status: "done", source: "external_agent" },
  ]);
  const events = all(o, "SELECT source, task_type, sealed FROM ai_learning_events");
  assert.deepEqual(events.map((e) => [e.source, e.task_type]), [["external_agent", "bg_payment_text"]]);
  assert.equal(events[0].sealed.includes("가짜커피"), false, "봉인해서만 남긴다");
  const pattern = taskPattern({ kind: "payment_text", status: "done", text: "가짜커피 12,000원", result: "넣음", outcome: { commandIds: ["a", "b"] } });
  assert.deepEqual(pattern, { v: 1, kind: "task", taskKind: "payment_text", status: "done", commands: 2 }, "원문과 결과 글은 남기지 않는다");
  assert.ok(newId("req"));
});

test("모델을 부르고도 끝내지 못한 일은 세 번만 하고 외부 AI 몫으로 둔다", async () => {
  const o = await setup({ answers: Array(40).fill(500) });
  setRow(o, "plan = 'pro'");
  await upload(o, [{ id: PAY, kind: "payment_text", text: "[가짜] 12,000원 가짜커피", date: "2026-11-10" }]);
  for (let i = 0; i < 6; i++) { later(o, 11); assert.equal((await fallback(o)).status, 200); }
  assert.equal(bedrockCalls(o), 3);
  assert.equal((await tasks(o))[0].status, "waiting");
});

test("손대지 않는 오래된 일이 많아도 새 결제 문자를 고른다", async () => {
  const o = await setup();
  setRow(o, "plan = 'pro'");
  const uuid = (n) => `A1B2C3D4-E5F6-4789-9ABC-${String(n).padStart(12, "0")}`;
  await upload(o, Array.from({ length: 12 }, (_, i) => ({ id: uuid(i + 1), kind: "payment_text", text: "[가짜] 이미 넣음", date: "2026-11-10", context: { entryId: "e" + i } })));
  later(o, 1);
  await upload(o, [{ id: PAY, kind: "payment_text", text: "[가짜] 12,000원 가짜커피", date: "2026-11-10" }]);
  later(o, 11);
  assert.deepEqual((await (await fallback(o)).json()).handled.map((h) => h.id), [PAY]);
});

test("같은 일을 다시 해도 명령 id가 같아 큐에는 하나만 남는다", async () => {
  const o = await setup();
  setRow(o, "plan = 'pro'");
  await upload(o, [{ id: PAY, kind: "payment_text", text: "[가짜] 12,000원 가짜커피", date: "2026-11-10" }]);
  later(o, 11);
  await fallback(o);
  const [first] = await queued(o);
  assert.match(first.id, /^ai-[0-9a-f]{18}$/);
  const { sha256Hex } = await import("../src/crypto.js");
  assert.equal(first.id, "ai-" + (await sha256Hex(`fallback:${PAY}:0`)).slice(0, 18));
});

test("이미 메모로 남긴 알림은 메모를 또 만들지 않는다", () => {
  const input = { status: "done", result: "x", commands: [{ action: "addMemo", text: "가짜" }] };
  assert.deepEqual(shapeTaskResult({ kind: "notification_review" }, input, { memoSaved: "1" }).commands, []);
  assert.equal(shapeTaskResult({ kind: "notification_review" }, input).commands.length, 1);
});

test("학습 동의를 거두면 올라온 일의 표시를 지워, 외부 AI가 나중에 끝내도 학습하지 않는다", async () => {
  const o = await setup();
  setRow(o, "plan = 'pro'");
  assert.equal((await send(o, "POST", "/keys", { keys: [{ token: o.ai, scope: "write", expiresAt: null }], pin: PIN })).status, 201);
  await upload(o, [{ id: PAY, kind: "payment_text", text: "[가짜] 12,000원 가짜커피", learn: true }]);
  assert.equal((await send(o, "POST", "/tasks/learning-off", undefined, o.ai)).status === 200, false, "주인 키만");
  assert.deepEqual(await (await send(o, "POST", "/tasks/learning-off")).json(), { ok: true, cleared: 1 });
  await send(o, "POST", "/tasks/claim", undefined, o.ai);
  assert.equal((await send(o, "POST", "/tasks/result", { id: PAY, status: "done", result: "넣음" }, o.ai)).status, 200);
  assert.equal(all(o, "SELECT 1 FROM ai_learning_events").length, 0);
});

test("낸 명령이 모두 버려진 일은 실패로 끝내고 횟수를 세지 않는다", async () => {
  const o = await setup({ answers: [taskReply({ commands: [{ action: "deleteMemo", id: "x" }] })] });
  setRow(o, "plan = 'pro'");
  await upload(o, [{ id: PAY, kind: "payment_text", text: "[가짜] 12,000원 가짜커피", date: "2026-11-10" }]);
  later(o, 11);
  const result = await (await fallback(o)).json();
  assert.deepEqual(result.handled, [{ id: PAY, kind: "payment_text", status: "failed", commands: 0 }]);
  assert.equal(row(o).week_count, 0);
});

test("남은 시간이 모자라면 새 모델 일을 시작하지 않고 횟수 없이 돌려둔다", async () => {
  const o = await setup({ env: { AI_FALLBACK_DEADLINE_MS: "1000" } });
  setRow(o, "plan = 'pro'");
  await upload(o, [{ id: PAY, kind: "payment_text", text: "[가짜] 12,000원 가짜커피", date: "2026-11-10" }]);
  later(o, 11);
  assert.deepEqual((await (await fallback(o)).json()).handled, []);
  assert.equal(bedrockCalls(o), 0);
  assert.equal((await tasks(o))[0].status, "waiting");
});

test("대화 잠금이 걸려 있어도 맡긴 일은 따로 처리한다", async () => {
  const o = await setup();
  setRow(o, "plan = 'pro'");
  await upload(o, [{ id: PAY, kind: "payment_text", text: "[가짜] 12,000원 가짜커피", date: "2026-11-10" }]);
  later(o, 11);
  for (const [name, instance] of o.env.USER_STATE.instances) if (!name.includes(":")) await instance.storage.put("lock:ai-call", o.clock.now);
  const result = await (await fallback(o)).json();
  assert.equal(result.handled.length, 1);
});

test("Azure뿐이고 azure_fallback이 꺼져 있으면 모델 일은 남기고 blocked ai_unavailable, 상류를 부르지 않는다", async () => {
  const o = await setup({ env: {
    AWS_ACCESS_KEY_ID: undefined, AWS_SECRET_ACCESS_KEY: undefined,
    AZURE_OPENAI_ENDPOINT: "https://fake-bokki.openai.azure.com", AZURE_OPENAI_API_KEY: "fake-azure-key", AZURE_OPENAI_DEPLOYMENT: "gpt-fake",
  } });
  setRow(o, "plan = 'pro'");
  await upload(o, [{ id: PAY, kind: "payment_text", text: "[가짜] 12,000원 가짜커피", date: "2026-11-10" }]);
  later(o, 11);
  const result = await (await fallback(o)).json();
  assert.deepEqual([result.handled, result.blocked, o.calls.length], [[], "ai_unavailable", 0]);
});
