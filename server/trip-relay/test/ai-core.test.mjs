// AIG1122A01 Step 1: 16자리 ID, 쿼터(QTA1124A01: 무료 28일 주 5회·Pro 주 100회/평생 5,200회), 에이전트 등록 게이트, 작업 선점·끝내기·외부 우선 폴백. 값은 전부 가짜다.
import assert from "node:assert/strict";
import test from "node:test";
import {
  AI_CONFIG_DEFAULTS, BUILT_IN_AGENT, ID_ALPHABET, chargeQuota, checkConfigPatch, claimDue, claimTask, createTask, ensureUser, finishTask,
  isId, localClock, newId, quotaView, readConfig, registerAgent, reopenTask, writeConfig,
} from "../src/ai-core.js";
import { handle } from "../src/index.js";
import { FakeD1 } from "./fake-d1.mjs";
import { makeEnv } from "./fakes.mjs";

const DAY = 86_400_000;
const T0 = Date.UTC(2026, 10, 21, 3, 0); // 2026-11-21 12:00 KST
const randomKey = () => Buffer.from(crypto.getRandomValues(new Uint8Array(32))).toString("base64url");
const ADMIN = "b".repeat(40);
const ORIGIN = "https://relay.example.com";
const config = { ...AI_CONFIG_DEFAULTS };

test("16자리 ID: 접두사·길이·혼동 문자 없음·충돌 없음", () => {
  assert.equal(ID_ALPHABET.length, 57);
  for (const bad of ["0", "O", "1", "l", "I"]) assert.equal(ID_ALPHABET.includes(bad), false, bad);
  const seen = new Set();
  for (let i = 0; i < 5000; i++) {
    const id = newId(["usr", "agt", "req"][i % 3]);
    assert.match(id, /^(usr|agt|req)_[2-9A-HJ-NP-Za-km-z]{16}$/);
    seen.add(id);
  }
  assert.equal(seen.size, 5000);
  assert.equal(isId(BUILT_IN_AGENT, "agt"), true, "내장 AI 고정 ID도 같은 규칙");
  assert.equal(isId("usr_abc", "usr"), false);
  assert.equal(isId(newId("req"), "usr"), false);
  assert.throws(() => newId("xyz"));
  // 치우침 없음: 228 이상 바이트는 버린다.
  assert.equal(newId("usr", (n) => new Uint8Array(n).fill(255).map((v, i) => (i % 2 ? 255 : 0))), "usr_" + "2".repeat(16));
});

test("현지 날짜·다음 현지 자정", () => {
  const seoul = localClock(T0, "Asia/Seoul");
  assert.deepEqual([seoul.day, seoul.month], ["2026-11-21", "2026-11"]);
  assert.equal(new Date(seoul.resetAt).toISOString(), "2026-11-21T15:00:00.000Z", "KST 자정 = 15:00Z");
  const lateUtc = Date.UTC(2026, 10, 21, 16, 0); // KST 11-22 01:00
  assert.equal(localClock(lateUtc, "Asia/Seoul").day, "2026-11-22");
  assert.equal(localClock(lateUtc, "America/Los_Angeles").day, "2026-11-21");
  // 서머타임이 끝나는 날(2026-11-01 LA)에도 자정을 맞힌다.
  const dst = localClock(Date.UTC(2026, 10, 1, 12, 0), "America/Los_Angeles");
  assert.equal(new Date(dst.resetAt).toISOString(), "2026-11-02T08:00:00.000Z");
});

async function user(db, now = T0, tz = "Asia/Seoul") { return ensureUser(db, randomKey(), now, tz); }

// QTA1124A01: 예전 계약(무료 웰컴 7일 하루 15회 → 하루 5회·월 30회, Pro 월 100회)은 대표 결정 2026-11-24로 바뀌었다.
// 아래 다섯 시험은 같은 자리(차감·리셋·시간대·Pro 레버·동시성)를 새 계약(무료 28일 주 5회, Pro 주 100회·평생 5,200회)으로 본다.
test("무료 체험 중: 주 5회, 6번째는 막히고 평생 수에는 세지 않는다", async () => {
  const db = new FakeD1();
  const row = await user(db);
  assert.match(row.user_id, /^usr_/);
  for (let i = 0; i < 5; i++) assert.ok(await chargeQuota(db, row, config, T0 + i), `#${i + 1}`);
  assert.equal(await chargeQuota(db, row, config, T0 + 100), null, "6번째는 막힌다");
  const fresh = await db.prepare("SELECT * FROM user_ai_quotas WHERE user_id = ?").bind(row.user_id).first();
  const view = quotaView(fresh, config, T0 + 100);
  assert.deepEqual([view.version, view.plan, view.scope, view.limit, view.used, view.remaining, view.fallback], [2, "free", "week", 5, 5, 0, "on_device"]);
  assert.deepEqual(view.lifetime, { used: null, limit: null, remaining: null });
  assert.deepEqual(view.trial, { endsAt: new Date(T0 + 28 * DAY).toISOString(), daysLeft: 28 });
  assert.equal(view.resetAt, new Date(T0 + 7 * DAY).toISOString(), "창은 첫 호출 시각부터 7일");
  assert.equal(fresh.lifetime_count, 0, "무료 사용분은 평생 수에 세지 않는다");
  // 옛 앱 호환 칸: daily = 이번 주, monthly = 평생.
  assert.deepEqual([view.daily, view.monthly, view.welcome], [{ used: 5, limit: 5 }, { used: 0, limit: null }, null]);
});

test("7일 창은 epoch 밀리초라 시간대를 앞뒤로 바꿔 보내도 다시 차지 않는다", async () => {
  const db = new FakeD1();
  const owner = randomKey();
  let row = await ensureUser(db, owner, T0, "Pacific/Kiritimati");
  for (let i = 0; i < 5; i++) assert.ok(await chargeQuota(db, row, config, T0));
  assert.equal(await chargeQuota(db, row, config, T0), null);
  row = await ensureUser(db, owner, T0, "Pacific/Pago_Pago");
  assert.equal(await chargeQuota(db, row, config, T0), null, "시간대를 바꿔도 리셋되지 않는다");
  assert.equal(quotaView(row, config, T0).remaining, 0);
});

test("7일 창이 지나면 그 호출에서 0부터, 체험 28일이 지나면 서버 AI가 잠긴다(trial_expired)", async () => {
  const db = new FakeD1();
  const row = await user(db, T0 - 10 * DAY);
  db.db.prepare("UPDATE user_ai_quotas SET week_started_at = ?, week_count = 5 WHERE user_id = ?").run(T0 - 8 * DAY, row.user_id);
  const old = await db.prepare("SELECT * FROM user_ai_quotas WHERE user_id = ?").bind(row.user_id).first();
  assert.equal(quotaView(old, config, T0).remaining, 5, "8일 전 창은 끝났다");
  const charged = await chargeQuota(db, old, config, T0);
  assert.deepEqual([charged.week_count, charged.week_started_at], [1, T0], "새 창은 지금부터");
  assert.equal(quotaView(charged, config, T0).remaining, 4);
  // 등록 28일 뒤: 서버 AI 잠김. 차감도 하지 않는다.
  const late = T0 + 18 * DAY;
  const expired = quotaView(charged, config, late);
  assert.deepEqual([expired.serverAi, expired.reason, expired.limit, expired.remaining, expired.resetAt, expired.trial.daysLeft], [false, "trial_expired", 0, 0, null, 0]);
  assert.equal(await chargeQuota(db, charged, config, late), null);
});

test("Pro 원타임: 주 100회, 운영 레버(pro_weekly)를 따르고 평생 5,200회를 다 쓰면 scope lifetime", async () => {
  const db = new FakeD1();
  const row = { ...(await user(db, T0 - 30 * DAY)), plan: "pro" };
  await db.prepare("UPDATE user_ai_quotas SET plan = 'pro' WHERE user_id = ?").bind(row.user_id).run();
  for (let i = 0; i < 100; i++) assert.ok(await chargeQuota(db, row, config, T0));
  assert.equal(await chargeQuota(db, row, config, T0), null);
  const promo = (await writeConfig(db, { pro_weekly: 120 }, T0)).value;
  assert.equal(promo.pro_weekly, 120);
  const fresh = await chargeQuota(db, row, await readConfig(db), T0);
  assert.equal(fresh.lifetime_count, 101, "운영 레버로 올리면 바로 반영, 평생 수도 같이 오른다");
  const view = quotaView(fresh, promo, T0);
  assert.deepEqual([view.plan, view.trial, view.lifetime], ["pro", null, { used: 101, limit: 5200, remaining: 5099 }]);
  db.db.prepare("UPDATE user_ai_quotas SET lifetime_count = 5200, week_count = 0 WHERE user_id = ?").run(row.user_id);
  const spent = await db.prepare("SELECT * FROM user_ai_quotas WHERE user_id = ?").bind(row.user_id).first();
  const done = quotaView(spent, config, T0);
  assert.deepEqual([done.scope, done.remaining, done.fallback], ["lifetime", 0, "on_device"]);
  assert.equal(await chargeQuota(db, spent, config, T0), null, "평생 상한에서 막힌다");
});

test("동시에 와도 상한을 넘지 않는다(조건부 UPDATE 한 번)", async () => {
  const db = new FakeD1();
  const row = await user(db, T0 - 8 * DAY);
  const results = await Promise.all(Array.from({ length: 12 }, () => chargeQuota(db, row, config, T0)));
  assert.equal(results.filter(Boolean).length, 5);
});

test("운영 레버 검사: 폴백은 0/3/10/30분만, 모르는 항목·범위 밖은 거절, 깨진 값은 기본값", async () => {
  assert.deepEqual(checkConfigPatch({ fallback_minutes: 3, external_first: false }).value, { fallback_minutes: 3, external_first: false });
  assert.ok(checkConfigPatch({ fallback_minutes: 7 }).errors);
  assert.ok(checkConfigPatch({ free_daily: -1 }).errors);
  assert.ok(checkConfigPatch({ secret: 1 }).errors);
  assert.ok(checkConfigPatch([1]).errors);
  const db = new FakeD1();
  db.db.prepare("INSERT INTO system_ai_config (key, value, updated_at) VALUES ('free_daily', '\"x\"', 0), ('unknown', '1', 0)").run();
  assert.deepEqual(await readConfig(db), AI_CONFIG_DEFAULTS);
});

test("에이전트 등록: 기본은 Pro·베타 전용(QTA1124A01), 레버를 끄면 Free 1개, Pro는 다중·상한, 해제", async () => {
  const db = new FakeD1();
  assert.equal(config.byo_agent_requires_pro, true, "대표 결정 2026-11-24: 기본 켬");
  assert.equal((await registerAgent(db, await user(db), config, "피클", T0)).error, "pro_required");
  const free = await user(db);
  const open = { ...config, byo_agent_requires_pro: false }; // 배포 순서용으로 레버를 끈 경우(예전 동작)
  const one = await registerAgent(db, free, open, " 피클 ", T0);
  assert.match(one.value.agtId, /^agt_/);
  assert.equal(one.value.label, "피클");
  assert.equal((await registerAgent(db, free, open, "클로드", T0)).error, "too_many_agents");
  const pro = { ...(await user(db)), plan: "pro" };
  for (let i = 0; i < config.pro_max_agents; i++) assert.ok((await registerAgent(db, pro, config, `봇${i}`, T0)).value);
  assert.equal((await registerAgent(db, pro, config, "하나 더", T0)).error, "too_many_agents");
  assert.equal((await registerAgent(db, pro, config, "", T0)).error, "bad_label");
});

test("외부 우선 대기 → 10분 무응답이면 내장 AI 폴백, 선점은 하나만", async () => {
  const db = new FakeD1();
  const owner = await user(db);
  const external = newId("agt"), second = newId("agt");
  const task = await createTask(db, { userId: owner.user_id, taskType: "route_check", hasExternal: true, config, now: T0 });
  assert.equal(task.status, "pending_external");
  assert.deepEqual(await createTask(db, { userId: owner.user_id, taskType: "route_check", reqId: task.reqId, hasExternal: true, config, now: T0 }),
    { created: false, reqId: task.reqId, status: "pending_external" }, "같은 req_id는 다시 생기지 않는다");
  const lease = 30 * 60_000;
  assert.equal((await claimTask(db, { reqId: task.reqId, agtId: BUILT_IN_AGENT, source: "built_in_ai", now: T0 + 9 * 60_000, leaseMs: lease })).error, "waiting_external");
  // 10분이 지나면 내장 AI가 맡고, 늦게 온 외부 에이전트는 못 맡는다.
  const won = await claimTask(db, { reqId: task.reqId, agtId: BUILT_IN_AGENT, source: "built_in_ai", now: T0 + 10 * 60_000, leaseMs: lease });
  assert.equal(won.claimed, true);
  assert.equal((await claimTask(db, { reqId: task.reqId, agtId: external, source: "external_agent", now: T0 + 11 * 60_000, leaseMs: lease })).error, "taken");
  // 끝내기: 맡은 AI + version 일치만.
  assert.equal((await finishTask(db, { reqId: task.reqId, agtId: external, version: won.version, status: "done", now: T0 })).error, "not_claimer");
  assert.equal((await finishTask(db, { reqId: task.reqId, agtId: BUILT_IN_AGENT, version: won.version - 1, status: "done", now: T0 })).error, "version_conflict");
  const done = await finishTask(db, { reqId: task.reqId, agtId: BUILT_IN_AGENT, version: won.version, status: "done", now: T0 });
  assert.equal(done.ok, true);
  assert.equal((await finishTask(db, { reqId: task.reqId, agtId: BUILT_IN_AGENT, version: done.version, status: "done", now: T0 })).error, "already_finished", "완료 잠금");
  assert.equal((await claimTask(db, { reqId: task.reqId, agtId: second, source: "external_agent", now: T0 + DAY, leaseMs: lease })).error, "already_finished");
  // 사용자가 명시적으로 다시 요청하면 다시 열린다.
  assert.equal(await reopenTask(db, { reqId: task.reqId, userId: owner.user_id, now: T0 + DAY }), true);
  assert.equal((await claimTask(db, { reqId: task.reqId, agtId: second, source: "external_agent", now: T0 + DAY, leaseMs: lease })).claimed, true);
});

test("외부 에이전트가 먼저 오면 바로 맡고, 동시에 와도 하나만 이긴다. 선점이 만료되면 다시 맡을 수 있다", async () => {
  const db = new FakeD1();
  const owner = await user(db);
  const a = newId("agt"), b = newId("agt");
  const task = await createTask(db, { userId: owner.user_id, taskType: "payment_text", hasExternal: true, config, now: T0 });
  const outcomes = await Promise.all([a, b, BUILT_IN_AGENT].map((agtId, i) => claimTask(db, { reqId: task.reqId, agtId, source: i < 2 ? "external_agent" : "built_in_ai", now: T0 + 60_000, leaseMs: 60_000 })));
  assert.equal(outcomes.filter((o) => o.claimed).length, 1);
  assert.equal(outcomes[0].claimed, true);
  const late = await claimTask(db, { reqId: task.reqId, agtId: BUILT_IN_AGENT, source: "built_in_ai", now: T0 + 3 * 60_000, leaseMs: 60_000 });
  assert.equal(late.claimed, true, "선점이 만료되면 다른 AI가 맡는다");
  assert.equal((await finishTask(db, { reqId: task.reqId, agtId: a, version: outcomes[0].version, status: "done", now: T0 })).error, "not_claimer", "만료된 옛 주인은 끝내지 못한다");
});

test("외부 에이전트가 없거나 「내장 AI 즉시 우선」(0분)이면 바로 pending, claimDue는 맡을 수 있는 것만", async () => {
  const db = new FakeD1();
  const owner = await user(db);
  const plain = await createTask(db, { userId: owner.user_id, taskType: "memo_polish", hasExternal: false, config, now: T0 });
  const now0 = await createTask(db, { userId: owner.user_id, taskType: "memo_polish", hasExternal: true, config: { ...config, fallback_minutes: 0 }, now: T0 });
  const waiting = await createTask(db, { userId: owner.user_id, taskType: "memo_polish", hasExternal: true, config, now: T0 });
  assert.deepEqual([plain.status, now0.status, waiting.status], ["pending", "pending", "pending_external"]);
  const won = await claimDue(db, { userId: owner.user_id, agtId: BUILT_IN_AGENT, source: "built_in_ai", now: T0 + 1000, leaseMs: 60_000 });
  assert.deepEqual(won.map((w) => w.reqId).sort(), [plain.reqId, now0.reqId].sort());
  assert.equal((await createTask(db, { userId: owner.user_id, taskType: "Bad Type", hasExternal: false, config, now: T0 })).error, "bad_task");
});

async function fresh() {
  const { env, clock } = makeEnv({ RELAY_DB: new FakeD1(), CLASSIFIER_ADMIN_TOKEN: ADMIN });
  const key = randomKey();
  const response = await handle(new Request(`${ORIGIN}/register`, { method: "POST", headers: { authorization: `Bearer ${key}` } }), { ...env, POST_LIMIT: undefined });
  assert.equal(response.status, 201);
  return { env, clock, key };
}
const call = (env, method, path, { key, token, body } = {}) => handle(new Request(`${ORIGIN}${path}`, {
  method, headers: { ...(key ? { authorization: `Bearer ${key}` } : {}), ...(token ? { authorization: `Bearer ${token}` } : {}), ...(body ? { "content-type": "application/json" } : {}) },
  ...(body ? { body: JSON.stringify(body) } : {}),
}), env);

test("라우트: /ai/quota는 주인 키로 usr_를 만들고 시간대를 받으며, /ai/agents는 등록·목록·해제", async () => {
  const { env, key } = await fresh();
  assert.equal((await call(env, "GET", "/ai/quota")).status, 401);
  assert.equal((await call(env, "GET", "/ai/quota?tz=Mars/Base", { key })).status, 422);
  const quota = await (await call(env, "GET", "/ai/quota?tz=Asia/Seoul", { key })).json();
  assert.match(quota.userId, /^usr_/);
  assert.deepEqual([quota.plan, quota.limit, quota.daily.limit, quota.timeZone], ["free", 5, 5, "Asia/Seoul"]);
  const again = await (await call(env, "GET", "/ai/quota", { key })).json();
  assert.equal(again.userId, quota.userId, "같은 주인 키는 같은 usr_");
  // QTA1124A01: 외부 AI 연결은 Pro·베타 전용이라 무료는 403, 목록은 비어 보인다.
  assert.equal((await call(env, "POST", "/ai/agents", { key, body: { label: "피클" } })).status, 403);
  assert.equal((await call(env, "POST", "/ai/admin/plan", { token: ADMIN, body: { userId: quota.userId, plan: "pro" } })).status, 200);
  const created = await call(env, "POST", "/ai/agents", { key, body: { label: "피클" } });
  assert.equal(created.status, 201);
  const { agtId } = await created.json();
  const list = await (await call(env, "GET", "/ai/agents", { key })).json();
  assert.deepEqual(list.agents.map((a) => a.agtId), [agtId]);
  assert.equal((await call(env, "DELETE", `/ai/agents?id=${agtId}`, { key })).status, 204);
  assert.equal((await call(env, "DELETE", `/ai/agents?id=${agtId}`, { key })).status, 404);
  const rows = env.RELAY_DB.db.prepare("SELECT * FROM user_ai_quotas").all();
  assert.equal(JSON.stringify(rows).includes(key), false, "주인 키 원문은 저장하지 않는다");
});

test("운영자 길: 토큰 없으면 401, 설정 읽기·바꾸기, 플랜 바꾸기, 사용 현황", async () => {
  const { env, key } = await fresh();
  assert.equal((await call(env, "GET", "/ai/admin/config")).status, 401);
  assert.equal((await call(env, "GET", "/ai/admin/config", { token: "c".repeat(40) })).status, 401);
  const read = await (await call(env, "GET", "/ai/admin/config", { token: ADMIN })).json();
  assert.equal(read.config.fallback_minutes, 10);
  assert.equal((await call(env, "PUT", "/ai/admin/config", { token: ADMIN, body: { fallback_minutes: 7 } })).status, 422);
  const put = await (await call(env, "PUT", "/ai/admin/config", { token: ADMIN, body: { fallback_minutes: 3, pro_weekly: 120 } })).json();
  assert.deepEqual([put.config.fallback_minutes, put.config.pro_weekly], [3, 120]);
  const { userId } = await (await call(env, "GET", "/ai/quota", { key })).json();
  assert.equal((await call(env, "POST", "/ai/admin/plan", { token: ADMIN, body: { userId, plan: "gold" } })).status, 422);
  assert.equal((await call(env, "POST", "/ai/admin/plan", { token: ADMIN, body: { userId: newId("usr"), plan: "pro" } })).status, 404);
  assert.equal((await call(env, "POST", "/ai/admin/plan", { token: ADMIN, body: { userId, plan: "pro" } })).status, 200);
  const pro = await (await call(env, "GET", "/ai/quota", { key })).json();
  assert.deepEqual([pro.plan, pro.limit, pro.lifetime.limit, pro.monthly.limit, pro.daily.limit], ["pro", 120, 5200, 5200, 120], "운영 레버(pro_weekly)가 바로 앱 응답에 반영");
  const usage = await (await call(env, "GET", "/ai/admin/usage", { token: ADMIN })).json();
  assert.deepEqual(usage.users, { pro: 1 });
});

test("운영 점검 /ai/admin/ping: 운영자 토큰만, 공급자·TourAPI 성공 여부와 키 출처 이름만 돌려준다(AIG1123A01)", async () => {
  const seen = [];
  const fetcher = async (target) => {
    const url = new URL(String(target.url ?? target));
    seen.push(url);
    if (url.hostname.startsWith("bedrock-runtime.")) {
      return Response.json({ output: { message: { role: "assistant", content: [{ toolUse: { toolUseId: "t1", name: "pong", input: { ok: true } } }] } }, stopReason: "tool_use", usage: { inputTokens: 5, outputTokens: 3 } });
    }
    if (url.hostname === "apis.data.go.kr") return Response.json({ response: { header: { resultCode: "0000" }, body: { items: { item: [{ title: "가짜 궁" }] } } } });
    return new Response("no", { status: 404 });
  };
  const { env } = makeEnv({
    RELAY_DB: new FakeD1(), CLASSIFIER_ADMIN_TOKEN: ADMIN, FETCH: fetcher,
    AWS_ACCESS_KEY_ID: "AKIAFAKEFAKEFAKE0000", AWS_SECRET_ACCESS_KEY: "fake-secret-value-fake-secret-value-0000", TAGO_SERVICE_KEY: "fake-tago-key",
  });
  assert.equal((await call(env, "GET", "/ai/admin/ping")).status, 401);
  assert.equal((await call(env, "POST", "/ai/admin/ping", { token: ADMIN })).status, 405);
  const response = await call(env, "GET", "/ai/admin/ping", { token: ADMIN });
  assert.equal(response.status, 200);
  const text = await response.text();
  for (const secret of ["AKIAFAKEFAKEFAKE0000", "fake-secret-value", "fake-tago-key", "가짜 궁"]) assert.equal(text.includes(secret), false, "키·상류 내용은 돌려주지 않는다: " + secret);
  const body = JSON.parse(text);
  assert.deepEqual(body.configured, { bedrock: true, azure: false });
  assert.equal(body.models.length, 1);
  assert.deepEqual([body.models[0].provider, body.models[0].ok, body.models[0].toolCalled, body.models[0].region, body.models[0].model], ["bedrock", true, true, "us-east-1", "us.amazon.nova-lite-v1:0"]);
  assert.deepEqual([body.tour.ok, body.tour.keySource, body.tour.results], [true, "TAGO_SERVICE_KEY", 1], "TourAPI 키가 없으면 TAGO_SERVICE_KEY로");
  assert.equal(seen.find((u) => u.hostname === "apis.data.go.kr").searchParams.get("serviceKey"), "fake-tago-key");
});

test("운영 점검: 상류 실패는 상태 코드만, 공공데이터포털이 활용 신청 안 된 키에 주는 비 JSON 답은 upstream_not_json", async () => {
  const fetcher = async (target) => {
    const url = new URL(String(target.url ?? target));
    if (url.hostname.startsWith("bedrock-runtime.")) return Response.json({ message: "You don't have access to the model" }, { status: 403 });
    return new Response("SERVICE_KEY_IS_NOT_REGISTERED_ERROR", { status: 401 });
  };
  const { env } = makeEnv({
    RELAY_DB: new FakeD1(), CLASSIFIER_ADMIN_TOKEN: ADMIN, FETCH: fetcher,
    AWS_ACCESS_KEY_ID: "AKIAFAKEFAKEFAKE0000", AWS_SECRET_ACCESS_KEY: "fake-secret-value-fake-secret-value-0000", TOUR_API_KEY: "own-tour-key", TAGO_SERVICE_KEY: "fake-tago-key",
  });
  const body = await (await call(env, "GET", "/ai/admin/ping", { token: ADMIN })).json();
  assert.equal(body.models[0].ok, false);
  assert.equal(typeof body.models[0].status, "number");
  assert.equal(typeof body.models[0].error, "string");
  assert.equal(JSON.stringify(body).includes("access to the model"), false, "상류 본문은 버린다");
  assert.deepEqual([body.tour.ok, body.tour.keySource, body.tour.status, body.tour.error], [false, "TOUR_API_KEY", 401, "upstream_not_json"]);
});
