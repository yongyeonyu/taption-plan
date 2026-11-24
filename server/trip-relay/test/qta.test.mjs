// QTA1124A01(브리지 20261124-0945): 서버 AI 주 한도·평생 상한·월 예산 차단·분당/동시 방어·라우팅 감사·외부 AI 연결 Pro 전용·베타·서버 의미 검색 경계.
// 15절 서버 시험 1~17, 베타 B1~B7, 서버 의미 검색 S1·S3·S4·S7·S8(서버 몫). 키·사람·거래는 모두 가짜다.
import assert from "node:assert/strict";
import test from "node:test";
import { AI_CONFIG_DEFAULTS, DAY_MS, FREE_TRIAL_DAYS, FREE_WEEKLY_LIMIT, PRO_LIFETIME_LIMIT, PRO_WEEKLY_LIMIT, SPEND_MONTH_CAP_USD, WEEK_MS, appStorePlanRoute, hasProAccess, limitsFor, newId } from "../src/ai-core.js";
import { AI_PRICING, estimateMicros, spendOf } from "../src/ai-pricing.js";
import { providers } from "../src/ai-models.js";
import { ADAPTERS, providerOrder } from "../src/ai-providers/index.js";
import { atlasStore, readIndexDoc, SEARCH_DIM } from "../src/search-store.js";
import { handle } from "../src/index.js";
import { FakeD1 } from "./fake-d1.mjs";
import { makeEnv } from "./fakes.mjs";

const ORIGIN = "https://relay.example.com";
const ADMIN = "q".repeat(40);
const PIN = "246810";
const BEDROCK = { AWS_ACCESS_KEY_ID: "TESTKEYID0000000", AWS_SECRET_ACCESS_KEY: "test-secret-not-a-real-key", AWS_REGION: "ap-northeast-2" };
const randomKey = () => Buffer.from(crypto.getRandomValues(new Uint8Array(32))).toString("base64url");
const toolReply = (input, usage = { inputTokens: 9500, outputTokens: 500 }) => ({ output: { message: { role: "assistant", content: [{ toolUse: { toolUseId: "t1", name: "bokki_reply", input: { reply: "네", intent: "question", confidence: 0.9, ...input } } }] } }, stopReason: "tool_use", usage });

/** 가짜 Bedrock: answer()가 Response나 숫자(상태)나 객체(본문)를 준다. 기본은 늘 같은 답. */
async function setup({ env = {}, answer } = {}) {
  const calls = [];
  const fetcher = async (url, init = {}) => {
    calls.push({ url: String(url), body: init.body ? JSON.parse(init.body) : null });
    const next = answer ? await answer(calls.length) : toolReply({});
    if (next instanceof Response) return next;
    if (typeof next === "number") return new Response("{}", { status: next });
    return new Response(JSON.stringify(next), { status: 200 });
  };
  const made = makeEnv({ ...BEDROCK, RELAY_DB: new FakeD1(), CLASSIFIER_ADMIN_TOKEN: ADMIN, FETCH: fetcher, ...env });
  const key = randomKey();
  assert.equal((await handle(new Request(`${ORIGIN}/register`, { method: "POST", headers: { authorization: `Bearer ${key}` } }), made.env)).status, 201);
  const o = { env: made.env, clock: made.clock, key, calls, db: made.env.RELAY_DB };
  o.userId = (await (await get(o, "/ai/quota")).json()).userId;
  return o;
}
const send = (o, method, path, { key = o.key, token, body } = {}) => handle(new Request(`${ORIGIN}${path}`, {
  method, headers: { authorization: `Bearer ${token ?? key}`, ...(body !== undefined ? { "content-type": "application/json" } : {}) },
  ...(body !== undefined ? { body: JSON.stringify(body) } : {}),
}), o.env);
const get = (o, path, extra) => send(o, "GET", path, extra);
const command = (text = "오늘 뭐 했지?", extra = {}) => ({ format: "bokki-ai-command", version: 1, reqId: newId("req"), text, ...extra });
const ask = (o, extra) => send(o, "POST", "/ai/command", { body: command(undefined, extra) });
const talk = (o) => send(o, "POST", "/ai/converse", { body: { messages: [{ role: "user", text: "안녕" }] } });
const row = (o) => o.db.db.prepare("SELECT * FROM user_ai_quotas WHERE user_id = ?").get(o.userId);
const setRow = (o, sql, ...args) => o.db.db.prepare(`UPDATE user_ai_quotas SET ${sql} WHERE user_id = ?`).run(...args, o.userId);
const bedrockCalls = (o) => o.calls.filter((c) => c.url.includes("bedrock-runtime")).length;
const nextMinute = (o) => { o.clock.now += 61_000; };
const storageHas = (o, key) => [...o.env.USER_STATE.instances.values()].some((instance) => instance.storage.map.has(key));
const counter = (o, name) => o.env.USER_STATE.instances.get("global:ai-route")?.storage.map.get("count:" + name)?.count ?? 0;

// MARK: 단가·어댑터

test("12. 지출 계산: 9,500/500 토큰 = 690 µ$, 단가표에 없는 모델은 null(0으로 채우지 않는다)", () => {
  assert.deepEqual(Object.keys(AI_PRICING), ["us.amazon.nova-lite-v1:0"]);
  assert.equal(estimateMicros("us.amazon.nova-lite-v1:0", { inputTokens: 9500, outputTokens: 500 }), 690);
  assert.equal(estimateMicros("apac.anthropic.fake-haiku-v1:0", { inputTokens: 9500, outputTokens: 500 }), null);
  assert.deepEqual(spendOf([{ model: "us.amazon.nova-lite-v1:0", usage: { inputTokens: 9500, outputTokens: 500 } }, { model: "azure:gpt-fake", usage: { inputTokens: 1, outputTokens: 1 } }]), { micros: 690, unknown: 1 });
  assert.equal(SPEND_MONTH_CAP_USD * 1_000_000, 50_000_000);
});

test("12절 어댑터: 순서는 AI_PROVIDER_ORDER로만, 없으면 bedrock → azure, workers-ai는 자리만 있고 꺼져 있다", () => {
  assert.deepEqual(ADAPTERS.map((a) => a.id), ["bedrock", "azure", "workers-ai"]);
  assert.deepEqual(providerOrder({}), ["bedrock", "azure"]);
  assert.deepEqual(providerOrder({ AI_PROVIDER_ORDER: "azure, bedrock,azure" }), ["azure", "bedrock"]);
  assert.deepEqual(providerOrder({ AI_PROVIDER_ORDER: "nope" }), ["bedrock", "azure"]);
  const azure = { AZURE_OPENAI_ENDPOINT: "https://fake-bokki.openai.azure.com", AZURE_OPENAI_API_KEY: "fake-azure-key", AZURE_OPENAI_DEPLOYMENT: "gpt-fake" };
  assert.deepEqual(providers({ ...BEDROCK, ...azure }).map((p) => p.name), ["bedrock", "azure"]);
  assert.deepEqual(providers({ ...BEDROCK, ...azure, AI_PROVIDER_ORDER: "azure,bedrock" }).map((p) => p.name), ["azure", "bedrock"]);
  assert.deepEqual(providers({ ...BEDROCK, AI_PROVIDER_ORDER: "workers-ai" }).map((p) => p.name), [], "workers-ai는 켜지지 않는다");
});

test("7-1 상수·레버 기본값", () => {
  assert.deepEqual([FREE_TRIAL_DAYS, FREE_WEEKLY_LIMIT, PRO_WEEKLY_LIMIT, PRO_LIFETIME_LIMIT, WEEK_MS], [28, 5, 100, 5200, 7 * DAY_MS]);
  const d = AI_CONFIG_DEFAULTS;
  assert.deepEqual([d.pro_weekly, d.pro_lifetime, d.spend_month_cap_usd, d.credit_remaining_usd, d.credit_floor_usd, d.beta_end_at, d.beta_notice_days, d.byo_agent_requires_pro], [100, 5200, 50, null, 50, 0, 7, true]);
  assert.equal("free_weekly" in d, false, "무료 주 한도는 레버가 아니다");
  for (const old of ["free_welcome_days", "free_welcome_daily", "free_daily", "free_monthly", "pro_monthly", "pro_daily"]) assert.ok(old in d, `옛 레버 ${old}는 남긴다`);
});

// MARK: 무료

test("1. 무료 체험 중(등록 0·14·27일): 5회까지 200, 6번째는 429 quota_exceeded·scope week·fallback on_device", async () => {
  for (const age of [0, 14, 27]) {
    const o = await setup();
    setRow(o, "created_at = ?", o.clock.now - age * DAY_MS);
    for (let i = 0; i < 5; i++) assert.equal((await ask(o)).status, 200, `${age}일째 #${i + 1}`);
    nextMinute(o);
    const over = await ask(o);
    assert.equal(over.status, 429);
    const body = await over.json();
    assert.deepEqual([body.error, body.scope, body.fallback, body.quota.limit, body.quota.remaining, typeof body.resetAt], ["quota_exceeded", "week", "on_device", 5, 0, "string"]);
    assert.equal(body.quota.trial.daysLeft, FREE_TRIAL_DAYS - age);
  }
});

test("2. 7일 창: 8일 전 창이면 다음 호출이 0부터, 창 경계 전후로 몰아 불러도 한 창에 5회를 넘지 않는다", async () => {
  const o = await setup();
  setRow(o, "week_started_at = ?, week_count = 5", o.clock.now - 8 * DAY_MS);
  const fresh = await (await ask(o)).json();
  assert.deepEqual([fresh.quota.used, fresh.quota.remaining, row(o).week_started_at], [1, 4, o.clock.now]);
  // 창 끝 직전에 4회 더 → 5회. 경계 직후 새 창에서 다시 5회. 각 창 안은 5회를 넘지 않는다.
  const start = o.clock.now;
  o.clock.now = start + WEEK_MS - 120_000;
  for (let i = 0; i < 4; i++) assert.equal((await ask(o)).status, 200);
  assert.equal((await ask(o)).status, 429);
  o.clock.now = start + WEEK_MS;
  for (let i = 0; i < 5; i++) assert.equal((await ask(o)).status, 200);
  nextMinute(o);
  assert.equal((await ask(o)).status, 429);
  assert.equal(row(o).week_count, 5);
});

test("3. 무료 체험 종료(29일째): 403 pro_required(trial_expired), 모델 0회·쿼터/분당 카운터 0회·ai_tasks 0행", async () => {
  const o = await setup();
  setRow(o, "created_at = ?", o.clock.now - 29 * DAY_MS);
  for (const response of [await ask(o, { route: { decided: "server", reason: "travel" } }), await talk(o)]) {
    assert.equal(response.status, 403);
    const body = await response.json();
    assert.deepEqual([body.error, body.code, body.fallback, body.plan, body.quota.serverAi], ["pro_required", "trial_expired", "on_device", "free", false]);
  }
  assert.equal(bedrockCalls(o), 0);
  assert.equal(o.db.db.prepare("SELECT COUNT(*) AS n FROM ai_tasks").get().n, 0);
  assert.equal(o.env.USER_STATE.instances.has("global:ai-command"), false, "서버 전체 하루 수도 쓰지 않는다");
  assert.equal(storageHas(o, "minute:ai-cmd"), false, "분당 카운터를 쓰지 않는다");
  assert.equal(storageHas(o, "lock:ai-call"), false, "락을 잡지 않는다");
  assert.deepEqual([row(o).week_count, row(o).spend_micros], [0, 0]);
  // 감사용 차단 수만 사유별로 센다(5-3). 사유가 없던 /ai/converse는 other.
  assert.deepEqual([counter(o, "ai-blocked-travel"), counter(o, "ai-blocked-other")], [1, 1]);
  const quota = await (await get(o, "/ai/quota")).json();
  assert.deepEqual([quota.serverAi, quota.reason, quota.limit, quota.remaining, quota.resetAt, quota.fallback], [false, "trial_expired", 0, 0, null, "on_device"]);
});

test("4. 무료 사용은 lifetime_count에 세지 않는다 → Pro로 바꾸면 평생 잔여 5,200 그대로", async () => {
  const o = await setup();
  for (let i = 0; i < 3; i++) assert.equal((await ask(o)).status, 200);
  assert.deepEqual([row(o).week_count, row(o).lifetime_count], [3, 0]);
  setRow(o, "plan = 'pro'");
  const pro = await (await get(o, "/ai/quota")).json();
  assert.deepEqual(pro.lifetime, { used: 0, limit: 5200, remaining: 5200 });
});

// MARK: 유료

test("5. 유료: 주 100회, 101번째 429(week). 평생 5,200을 다 쓰면 429 scope lifetime(리셋 날짜 없음)", async () => {
  const o = await setup();
  setRow(o, "plan = 'pro', week_started_at = ?, week_count = 99", o.clock.now - DAY_MS);
  assert.equal((await ask(o)).status, 200);
  const week = await (await ask(o)).json();
  assert.deepEqual([week.error, week.scope, week.quota.limit, week.quota.used], ["quota_exceeded", "week", 100, 100]);
  setRow(o, "week_count = 0, lifetime_count = 5200");
  const life = await ask(o);
  assert.equal(life.status, 429);
  const body = await life.json();
  assert.deepEqual([body.error, body.scope, body.resetAt, body.fallback, body.quota.lifetime.remaining], ["quota_exceeded", "lifetime", null, "on_device", 0]);
});

test("6. 평생 리셋(7-5): 같은 구매 참조 재검증은 그대로, 새 참조는 0부터, 환불은 plan만 free(평생 수 유지). 거래 ID 원문은 남지 않는다", async () => {
  const db = new FakeD1();
  const ctx = { env: { RELAY_DB: db }, master: "m".repeat(43), now: Date.UTC(2026, 10, 24, 1) };
  const request = () => new Request(`${ORIGIN}/ai/plan/app-store`, { method: "POST", headers: { "content-type": "application/json" }, body: JSON.stringify({ signedTransaction: "x" }) });
  const tx = (id, extra = {}) => async () => ({ ok: true, transaction: { bundleId: "com.taption.plan", productId: "com.taption.plan.pro", type: "Non-Consumable", transactionId: id, originalTransactionId: id, ...extra } });
  const first = await appStorePlanRoute(request(), ctx, tx("2000000000000777"));
  const text = await first.text();
  assert.equal(text.includes("2000000000000777"), false, "응답에 거래 ID가 없다");
  const read = () => db.db.prepare("SELECT plan, plan_source, pro_ref, lifetime_count, week_count FROM user_ai_quotas").get();
  const ref = read().pro_ref;
  assert.match(ref, /^[0-9a-f]{32}$/);
  db.db.prepare("UPDATE user_ai_quotas SET lifetime_count = 300, week_count = 7, week_started_at = ?").run(ctx.now);
  await appStorePlanRoute(request(), ctx, tx("2000000000000777"));
  assert.deepEqual([read().lifetime_count, read().week_count, read().pro_ref], [300, 7, ref], "앱 시작마다 오는 재검증은 되돌리지 않는다");
  assert.equal((await appStorePlanRoute(request(), ctx, tx("2000000000000777", { revocationDate: ctx.now }))).status, 409);
  assert.deepEqual([read().plan, read().lifetime_count, read().pro_ref], ["free", 300, ref], "환불: 평생 수·참조는 남긴다");
  await appStorePlanRoute(request(), ctx, tx("2000000000000888"));
  assert.deepEqual([read().plan, read().plan_source, read().lifetime_count, read().week_count], ["pro", "app_store", 0, 0], "새 구매 = 5,200회 새로");
  assert.notEqual(read().pro_ref, ref);
  const everything = JSON.stringify(db.db.prepare("SELECT * FROM user_ai_quotas").all()) + JSON.stringify(db.db.prepare("SELECT * FROM system_ai_config").all());
  for (const id of ["2000000000000777", "2000000000000888"]) assert.equal(everything.includes(id), false, "D1에 거래 ID 원문이 없다");
});

test("7. 동시성: 남은 1회에서 두 요청이 동시에 오면 한 건만 200, 다른 건 429, lifetime_count가 한도를 넘지 않는다", async () => {
  let release;
  const held = new Promise((resolve) => { release = resolve; });
  const o = await setup({ answer: async (n) => { if (n === 1) await held; return toolReply({}); } });
  setRow(o, "plan = 'pro', lifetime_count = 5199");
  const first = ask(o);
  while (bedrockCalls(o) === 0) await new Promise((resolve) => setImmediate(resolve));
  const second = await ask(o);
  release();
  assert.equal((await first).status, 200);
  assert.equal(second.status, 429);
  assert.equal((await second.json()).fallback, "on_device");
  assert.equal(row(o).lifetime_count, 5200);
});

test("8. 성공만 센다: 상류 429·5xx·타임아웃이면 주 수·지출 0", async () => {
  for (const failure of [429, 500, 503, () => { throw new Error("timeout"); }]) {
    const o = await setup({ answer: async () => { if (typeof failure === "function") failure(); return failure; } });
    const response = await ask(o);
    assert.ok([429, 502].includes(response.status), String(response.status));
    assert.equal((await response.json()).fallback, "on_device");
    assert.deepEqual([row(o).week_count, row(o).spend_micros], [0, 0]);
    assert.equal(o.db.db.prepare("SELECT COUNT(*) AS n FROM system_ai_config WHERE key = 'spend_month'").get().n, 0);
  }
});

test("10·14. /ai/converse도 같은 행에서 차감하고 같은 quota 숫자를 준다. GET /ai/quota는 읽기만(옛 앱 호환 칸 포함)", async () => {
  const o = await setup();
  const a = await (await ask(o)).json();
  const b = await (await talk(o)).json();
  assert.deepEqual([a.quota.used, b.quota.used, b.quota.remaining], [1, 2, 3]);
  const read = await get(o, "/ai/quota");
  assert.equal(read.headers.get("cache-control"), "no-store");
  const q1 = await read.json();
  const q2 = await (await get(o, "/ai/quota")).json();
  assert.deepEqual([q1.used, q2.used, row(o).week_count], [2, 2, 2], "부르는 것만으로 늘지 않는다");
  for (const field of ["resetAt", "daily", "monthly", "remaining"]) assert.ok(field in q1, field);
  assert.deepEqual([q1.format, q1.version, q1.scope, q1.limit], ["bokki-ai-quota", 2, "week", 5]);
  // converse도 주 한도에서 막힌다.
  for (let i = 0; i < 3; i++) assert.equal((await talk(o)).status, 200);
  nextMinute(o);
  const over = await talk(o);
  assert.deepEqual([over.status, (await over.json()).error], [429, "quota_exceeded"]);
});

test("11. 월 예산: 이번 달 지출이 임계 이상이면 두 길 모두 503 budget_paused·모델 0회, 알림 기록은 그 달 한 번", async () => {
  const o = await setup();
  const month = new Date(o.clock.now).toISOString().slice(0, 7);
  o.db.db.prepare("INSERT INTO system_ai_config (key, value, updated_at) VALUES ('spend_month', ?, 0)").run(JSON.stringify({ month, micros: 50_000_000, unknown: 0 }));
  const warned = [];
  const original = console.warn;
  console.warn = (line) => warned.push(String(line));
  try {
    for (const response of [await ask(o), await talk(o), await ask(o)]) {
      assert.equal(response.status, 503);
      assert.deepEqual(await response.json(), { error: "budget_paused", code: "budget_paused", fallback: "on_device" });
    }
  } finally { console.warn = original; }
  assert.equal(bedrockCalls(o), 0);
  assert.equal(warned.filter((line) => line.includes("budget_paused")).length, 1, "같은 달에 두 번 알리지 않는다");
  const usage = await (await get(o, "/ai/admin/usage", { token: ADMIN })).json();
  assert.deepEqual([usage.spend.paused, usage.spend.usd, usage.spend.capUsd], [true, 50, 50]);
  assert.match(usage.spend.line, /이번 달 서버 AI 지출 \$50\.00 · 정지됨 · 대표 확인 필요/);
  // 해제는 대표 손: 상한을 올리면 바로 풀린다. 크레딧 잔액 − 남길 몫이 더 낮으면 그것이 임계다.
  assert.equal((await send(o, "PUT", "/ai/admin/config", { token: ADMIN, body: { spend_month_cap_usd: 60 } })).status, 200);
  assert.equal((await ask(o)).status, 200);
  assert.equal((await send(o, "PUT", "/ai/admin/config", { token: ADMIN, body: { credit_remaining_usd: 90 } })).status, 200);
  assert.equal((await ask(o)).status, 503, "90 − 50 = $40 < 지출 $50");
  // 다음 달(UTC)이 되면 자동으로 0부터.
  o.clock.now = Date.UTC(2026, 11, 1, 0, 1);
  setRow(o, "created_at = ?", o.clock.now);
  assert.equal((await ask(o)).status, 200);
});

test("12. 지출 누적: 성공한 호출의 실제 토큰으로 사용자·서버 전체에 690 µ$, 모르는 모델은 「확인 불가」로만", async () => {
  const o = await setup();
  assert.equal((await ask(o)).status, 200);
  assert.deepEqual([row(o).spend_micros, row(o).spend_unknown_calls, row(o).spend_key], [690, 0, new Date(o.clock.now).toISOString().slice(0, 7)]);
  let usage = await (await get(o, "/ai/admin/usage", { token: ADMIN })).json();
  assert.deepEqual([usage.spend.micros, usage.spend.unknownCalls, usage.spend.paused], [690, 0, false]);
  const other = await setup({ env: { AWS_BEDROCK_MODEL_ID: "apac.anthropic.fake-haiku-v1:0" } });
  assert.equal((await talk(other)).status, 200);
  assert.deepEqual([row(other).spend_micros, row(other).spend_unknown_calls], [0, 1]);
  usage = await (await get(other, "/ai/admin/usage", { token: ADMIN })).json();
  assert.deepEqual([usage.spend.micros, usage.spend.unknownCalls], [0, 1]);
  assert.match(usage.spend.line, /확인 불가 1회/);
});

test("13. 분당 6회: 7번째는 429 rate_limited(상류 전). 동시 락: 두 번째는 429, 끝나면 락이 풀려 있다", async () => {
  const o = await setup();
  setRow(o, "plan = 'pro'");
  for (let i = 0; i < 6; i++) assert.equal((await ask(o)).status, 200);
  const before = bedrockCalls(o);
  const seventh = await ask(o);
  assert.equal(seventh.status, 429);
  const body = await seventh.json();
  assert.deepEqual([body.error, body.fallback, Number(seventh.headers.get("retry-after")) > 0], ["rate_limited", "on_device", true]);
  assert.equal(bedrockCalls(o), before);
  nextMinute(o);
  assert.equal((await ask(o)).status, 200, "다음 분에는 다시 된다");
  assert.equal(storageHas(o, "lock:ai-call"), false, "응답 뒤 락이 풀려 있다");
  // 상류가 실패해도 락은 풀린다.
  const failing = await setup({ answer: async () => 500 });
  assert.equal((await ask(failing)).status, 502);
  assert.equal(storageHas(failing, "lock:ai-call"), false);
});

// MARK: 외부 AI 연결

async function aiKey(o, scope = "write") {
  assert.equal((await send(o, "POST", "/pin", { body: { pin: PIN } })).status, 200);
  const token = randomKey();
  assert.equal((await send(o, "POST", "/keys", { body: { keys: [{ token, scope, expiresAt: null }], pin: PIN } })).status, 201);
  return token;
}
const rpc = (o, token, method, path = "/mcp") => send(o, "POST", path === "/mcp" ? "/mcp" : `/mcp/${token}`, { token, body: { jsonrpc: "2.0", id: 1, method, params: method === "tools/call" ? { name: "end_conversation", arguments: {} } : {} } });

test("15. 외부 AI 잠금: 무료는 /ai/agents POST·/mcp·/mcp/<연결 키>·REST 모두 403 pro_required(도구 0회), Pro는 그대로", async () => {
  const o = await setup();
  const token = await aiKey(o);
  const agents = await send(o, "POST", "/ai/agents", { body: { label: "피클" } });
  assert.deepEqual([agents.status, (await agents.json()).error], [403, "pro_required"]);
  for (const response of [await rpc(o, token, "tools/list"), await rpc(o, token, "tools/call"), await rpc(o, token, "tools/call", "key"), await get(o, "/activity", { token })]) {
    assert.equal(response.status, 403);
    assert.deepEqual(await response.json(), { error: "pro_required", code: "pro_required", message: "외부 AI 연결은 구매 후 사용할 수 있어요." });
  }
  assert.equal(storageHas(o, "aiEnded"), false, "도구를 하나도 실행하지 않았다");
  setRow(o, "plan = 'pro'");
  const list = await rpc(o, token, "tools/list");
  assert.equal(list.status, 200);
  assert.ok((await list.json()).result.tools.length > 0);
  assert.equal((await rpc(o, token, "tools/call", "key")).status, 200);
  assert.equal(storageHas(o, "aiEnded"), true, "Pro는 도구가 실행된다");
  assert.equal((await send(o, "POST", "/ai/agents", { body: { label: "피클" } })).status, 201);
  // 레버를 끄면(배포 순서용) 무료도 예전처럼 연결된다.
  setRow(o, "plan = 'free'");
  assert.equal((await rpc(o, token, "tools/list")).status, 403);
  assert.equal((await send(o, "PUT", "/ai/admin/config", { token: ADMIN, body: { byo_agent_requires_pro: false } })).status, 200);
  assert.equal((await rpc(o, token, "tools/list")).status, 200);
});

test("4-1: 무료가 되면 GET /ai/agents는 빈 목록이지만 agent_tokens 행은 지우지 않는다(다시 열면 그대로). 운영 화면에 개수만", async () => {
  const o = await setup();
  setRow(o, "plan = 'pro'");
  assert.equal((await send(o, "POST", "/ai/agents", { body: { label: "피클" } })).status, 201);
  setRow(o, "plan = 'free'");
  assert.deepEqual((await (await get(o, "/ai/agents")).json()).agents, []);
  assert.equal(o.db.db.prepare("SELECT COUNT(*) AS n FROM agent_tokens WHERE revoked_at IS NULL").get().n, 1);
  const usage = await (await get(o, "/ai/admin/usage", { token: ADMIN })).json();
  assert.equal(usage.freeWithAgents, 1);
  assert.equal(JSON.stringify(usage).includes(o.userId), false, "식별자 없이 개수만");
  setRow(o, "plan = 'pro'");
  assert.equal((await (await get(o, "/ai/agents")).json()).agents.length, 1);
});

// MARK: 라우팅 감사

test("16. 라우팅 기록: route.reason을 사유별로 세고 모르는 사유는 other. /usage/report aiRoutes는 upsert, 틀린 값은 422, 표에 문장이 없다", async () => {
  const o = await setup();
  await ask(o, { route: { decided: "server", reason: "travel" } });
  await ask(o, { route: { decided: "server", reason: "drop table" } });
  await ask(o);
  assert.deepEqual([counter(o, "ai-route-travel"), counter(o, "ai-route-other")], [1, 2]);
  const day = new Date(o.clock.now).toISOString().slice(0, 10);
  const report = (aiRoutes, items = []) => send(o, "POST", "/usage/report", { body: { format: "bokki-usage-report", version: 1, day, items, aiRoutes } });
  assert.equal((await report([{ route: "on_device", reason: "expense", count: 14 }, { route: "server_blocked", reason: "travel", count: 2 }], [{ api: "algolia_search", count: 12 }])).status, 204);
  assert.equal((await report([{ route: "on_device", reason: "expense", count: 15 }])).status, 204, "items 없이 aiRoutes만도 받는다");
  const rows = o.db.db.prepare("SELECT route, reason, count FROM device_ai_route_daily ORDER BY route").all().map((r) => ({ ...r }));
  assert.deepEqual(rows, [{ route: "on_device", reason: "expense", count: 15 }, { route: "server_blocked", reason: "travel", count: 2 }]);
  for (const bad of [[{ route: "cloud", reason: "expense", count: 1 }], [{ route: "on_device", reason: "아무 말", count: 1 }], [{ route: "on_device", reason: "expense", count: -1 }], Array.from({ length: 21 }, () => ({ route: "on_device", reason: "plan", count: 1 })), "x"]) {
    assert.equal((await report(bad)).status, 422, JSON.stringify(bad).slice(0, 60));
  }
  assert.equal((await report(undefined)).status, 422, "items도 aiRoutes도 없으면 422");
  assert.deepEqual(o.db.db.prepare("PRAGMA table_info(device_ai_route_daily)").all().map((c) => c.name), ["owner_hash", "day", "route", "reason", "count", "updated_at"]);
  const usage = await (await get(o, "/ai/admin/usage", { token: ADMIN })).json();
  assert.deepEqual(usage.routes.device, { onDevice: { expense: 15 }, serverBlocked: { travel: 2 } });
  assert.equal(usage.routes.server, 3);
  assert.deepEqual(usage.routes.today.served, { travel: 1, other: 2 });
  assert.equal(usage.routes.line, "지난 7일: 기기 15건 / 서버 3건 / 차단된 서버 요청 2건(travel 2)");
});

test("9. 2차 왕복은 주 수를 한 번 더 올리지 않는다(지출은 실제로 쓴 만큼 쌓는다)", async () => {
  const o = await setup();
  const first = await (await ask(o)).json();
  const found = { kind: "activity", aggregation: "count", total: 3, items: [] };
  const second = await send(o, "POST", "/ai/command", { body: command("몇 번?", { followUp: first.reqId, context: { recordResult: found } }) });
  assert.equal(second.status, 200);
  assert.deepEqual([(await second.json()).quota.used, row(o).week_count, row(o).spend_micros], [1, 1, 690]);
  const usage = await (await get(o, "/ai/admin/usage", { token: ADMIN })).json();
  assert.equal(usage.spend.micros, 1380);
});

// MARK: 베타(4-4)

test("B1·B3·B4. 베타: plan free + beta_access 1이면 주 100회·체험 무관·평생 축 없음, 판매 기록은 그대로. 끄면 곧바로 무료 정책", async () => {
  const o = await setup();
  setRow(o, "created_at = ?", o.clock.now - 29 * DAY_MS);
  assert.equal((await ask(o)).status, 403, "베타 전: 체험 종료");
  const on = await send(o, "POST", "/ai/admin/beta", { token: ADMIN, body: { userId: o.userId, on: true } });
  assert.deepEqual(await on.json(), { ok: true, userId: o.userId, beta: true });
  const ok = await ask(o);
  assert.equal(ok.status, 200, "29일째에도 trial_expired가 아니다");
  const quota = (await ok.json()).quota;
  assert.deepEqual([quota.plan, quota.beta, quota.limit, quota.trial, quota.lifetime], ["pro", true, 100, null, { used: null, limit: null, remaining: null }]);
  setRow(o, "week_started_at = ?, week_count = 100", o.clock.now);
  nextMinute(o);
  const over = await (await ask(o)).json();
  assert.deepEqual([over.error, over.scope], ["quota_exceeded", "week"], "101번째는 429");
  const r = row(o);
  assert.deepEqual([r.plan, r.plan_source, r.pro_ref, r.lifetime_count], ["free", null, null, 0], "판매 기록 불변");
  assert.equal(hasProAccess(r), true);
  assert.deepEqual(limitsFor(r, AI_CONFIG_DEFAULTS, o.clock.now).lifetime, null);
  assert.equal((await send(o, "POST", "/ai/admin/beta", { token: ADMIN, body: { userId: o.userId, on: false } })).status, 200);
  assert.equal((await ask(o)).status, 403, "끄면 다음 요청부터 trial_expired");
  const list = await (await get(o, "/ai/admin/beta", { token: ADMIN })).json();
  assert.equal(list.count, 0);
});

test("B2. 베타 외부 AI: /mcp 도구 200, 끄면 403·도구 0회, agent_tokens 행은 남는다. B5. 베타에도 예산·분당 상한", async () => {
  const o = await setup();
  const token = await aiKey(o);
  const ownerPrefix = o.db.db.prepare("SELECT owner_hash FROM user_ai_quotas WHERE user_id = ?").get(o.userId).owner_hash.slice(0, 8);
  assert.equal((await send(o, "POST", "/ai/admin/beta", { token: ADMIN, body: { ownerHash: ownerPrefix, on: true } })).status, 200, "owner_hash 앞 8자로도 켠다");
  assert.equal((await rpc(o, token, "tools/call", "key")).status, 200);
  assert.equal((await send(o, "POST", "/ai/agents", { body: { label: "피클" } })).status, 201);
  await send(o, "POST", "/ai/admin/beta", { token: ADMIN, body: { userId: o.userId, on: false } });
  o.env.USER_STATE.instances.forEach((instance) => instance.storage.map.delete("aiEnded"));
  assert.equal((await rpc(o, token, "tools/call", "key")).status, 403);
  assert.equal(storageHas(o, "aiEnded"), false);
  assert.equal(o.db.db.prepare("SELECT COUNT(*) AS n FROM agent_tokens WHERE revoked_at IS NULL").get().n, 1);
  await send(o, "POST", "/ai/admin/beta", { token: ADMIN, body: { userId: o.userId, on: true } });
  assert.equal((await rpc(o, token, "tools/list")).status, 200, "다시 켜면 그대로");
  // B5: 분당 7번째·예산 임계는 베타에도.
  for (let i = 0; i < 6; i++) assert.equal((await ask(o)).status, 200);
  assert.equal((await (await ask(o)).json()).error, "rate_limited");
  nextMinute(o);
  assert.equal((await send(o, "PUT", "/ai/admin/config", { token: ADMIN, body: { spend_month_cap_usd: 0 } })).status, 200);
  assert.equal((await (await ask(o)).json()).error, "budget_paused");
  for (const bad of [{ on: true }, { userId: o.userId }, { userId: "usr_x", on: true }, { ownerHash: "zz", on: true }, { userId: o.userId, ownerHash: ownerPrefix, on: true }]) {
    assert.equal((await send(o, "POST", "/ai/admin/beta", { token: ADMIN, body: bad })).status, 422);
  }
  assert.equal((await send(o, "POST", "/ai/admin/beta", { body: { userId: o.userId, on: true } })).status, 401, "운영자 토큰만");
});

test("B6. 베타 종료 예고: beta_end_at 7일 안이면 조용한 푸시(k만)가 기기당 한 번, 같은 날 다시 와도 두 번 가지 않는다", async () => {
  const pair = await crypto.subtle.generateKey({ name: "ECDSA", namedCurve: "P-256" }, true, ["sign", "verify"]);
  const der = Buffer.from(await crypto.subtle.exportKey("pkcs8", pair.privateKey)).toString("base64");
  const pem = `-----BEGIN PRIVATE KEY-----\n${der.match(/.{1,64}/g).join("\n")}\n-----END PRIVATE KEY-----\n`;
  const pushes = [];
  const o = await setup({
    env: { APNS_KEY_P8: pem, APNS_KEY_ID: "TESTKEY001", APNS_TEAM_ID: "TESTTEAM01" },
    answer: async () => toolReply({}),
  });
  const base = o.env.FETCH;
  o.env.FETCH = async (url, init) => { if (String(url).includes("push.apple.com")) { pushes.push(JSON.parse(init.body)); return new Response(null, { status: 200 }); } return base(url, init); };
  assert.equal((await send(o, "POST", "/push/token", { body: { token: "cd".repeat(32), env: "production", build: "400" } })).status, 200);
  await send(o, "POST", "/ai/admin/beta", { token: ADMIN, body: { userId: o.userId, on: true } });
  await send(o, "PUT", "/ai/admin/config", { token: ADMIN, body: { beta_end_at: o.clock.now + 20 * DAY_MS } });
  await get(o, "/ai/quota");
  assert.equal(pushes.length, 0, "아직 7일 밖");
  await send(o, "PUT", "/ai/admin/config", { token: ADMIN, body: { beta_end_at: o.clock.now + 6 * DAY_MS } });
  await get(o, "/ai/quota");
  await ask(o);
  await get(o, "/ai/quota");
  assert.equal(pushes.length, 1, "기기당 한 번");
  assert.deepEqual(pushes[0], { aps: { "content-available": 1 }, k: "beta_end" }, "종류만, 문구·가격 없음");
  assert.equal(row(o).beta_notice_sent, new Date(o.clock.now).toISOString().slice(0, 10));
});

test("B7·17. 응답·운영 화면·D1에 주인 키·이메일·거래 ID가 없다. 베타 판정은 owner_hash와 beta_access뿐", async () => {
  const o = await setup();
  await send(o, "POST", "/ai/admin/beta", { token: ADMIN, body: { userId: o.userId, on: true } });
  const texts = [
    await (await ask(o)).text(), await (await get(o, "/ai/quota")).text(), await (await get(o, "/ai/admin/usage", { token: ADMIN })).text(),
    await (await get(o, "/ai/admin/beta", { token: ADMIN })).text(),
    JSON.stringify(o.db.db.prepare("SELECT * FROM user_ai_quotas").all()), JSON.stringify(o.db.db.prepare("SELECT * FROM system_ai_config").all()),
  ];
  for (const text of texts) {
    assert.equal(text.includes(o.key), false, "주인 키 원문 없음");
    assert.equal(/@[a-z0-9.-]+\.[a-z]{2,}/i.test(text), false, "이메일 꼴 없음");
  }
  const columns = o.db.db.prepare("PRAGMA table_info(user_ai_quotas)").all().map((c) => c.name);
  for (const name of ["week_started_at", "week_count", "lifetime_count", "pro_ref", "spend_key", "spend_micros", "spend_unknown_calls", "beta_access", "beta_updated_at", "beta_notice_sent"]) assert.ok(columns.includes(name), name);
  for (const old of ["day_key", "daily_cloud_count", "month_key", "monthly_cloud_count"]) assert.ok(columns.includes(old), `옛 칸 ${old}는 남긴다`);
});

// MARK: 서버 의미 검색(18절)

const vector = (seed = 1) => Array.from({ length: SEARCH_DIM }, (_, i) => ((i * seed) % 7) / 7);

test("S1·S7·S8. 무료는 /search/index·/search/query·/search/embed가 403, Pro·베타는 저장소가 아직 묶이지 않아 503 search_unavailable(열어 두지 않는다)", async () => {
  const o = await setup({ env: { VOYAGE_API_KEY: "fake-voyage-key" } });
  const doc = { docId: "act-1", kind: "activity", day: "2026-11-24", vector: vector() };
  for (const [method, path, body] of [["POST", "/search/index", doc], ["DELETE", "/search/index", undefined], ["POST", "/search/query", { vector: vector() }], ["POST", "/search/embed", { texts: ["카페"] }], ["POST", "/search/rerank", { query: "카페", documents: ["가"] }]]) {
    const response = await send(o, method, path, { body });
    assert.deepEqual([response.status, (await response.json()).error], [403, "pro_required"], path);
  }
  assert.equal(o.calls.length, 0, "무료는 상류를 부르지 않는다");
  await send(o, "POST", "/ai/admin/beta", { token: ADMIN, body: { userId: o.userId, on: true } });
  for (const [method, path, body] of [["POST", "/search/index", doc], ["DELETE", "/search/index", undefined], ["POST", "/search/query", { vector: vector() }]]) {
    const response = await send(o, method, path, { body });
    assert.deepEqual([response.status, await response.json()], [503, { error: "search_unavailable", fallback: "on_device" }], path);
  }
  const bad = await send(o, "POST", "/search/index", { body: { ...doc, text: "기록 원문" } });
  assert.deepEqual([bad.status, (await bad.json()).error], [422, "unexpected_fields"], "원문 칸은 받지 않는다");
  await send(o, "POST", "/ai/admin/beta", { token: ADMIN, body: { userId: o.userId, on: false } });
  assert.equal((await send(o, "POST", "/search/index", { body: doc })).status, 403, "베타를 끄면 다음 요청부터 403");
});

test("S2·S3·S4. Atlas 어댑터: 벡터·문서 ID·날짜·종류·소유자 해시만 저장, 지우기는 그 소유자만, 검색은 소유자 필터", async () => {
  const docs = new Map();
  const pipelines = [];
  const collection = {
    async updateOne(filter, update, options) { assert.equal(options.upsert, true); docs.set(filter._id, { ...update.$set }); },
    async deleteMany(filter) { let n = 0; for (const [id, d] of docs) if (d.owner_hash === filter.owner_hash) { docs.delete(id); n++; } return { deletedCount: n }; },
    aggregate(pipeline) {
      pipelines.push(pipeline);
      const owner = pipeline[0].$vectorSearch.filter.owner_hash.$eq;
      return { toArray: async () => [...docs.values()].filter((d) => d.owner_hash === owner).map((d) => ({ doc_id: d.doc_id, kind: d.kind, day: d.day, score: 0.5 })) };
    },
  };
  const store = atlasStore(collection);
  const parsed = readIndexDoc({ docId: "memo-1", kind: "memos", day: "2026-11-24", vector: vector(2) });
  assert.ok(parsed.value);
  await store.index({ ...parsed.value, ownerHash: "a".repeat(64), updatedAt: 1 });
  await store.upsert({ ...parsed.value, ownerHash: "b".repeat(64), updatedAt: 1 });
  await store.upsert({ ...parsed.value, ownerHash: "a".repeat(64), updatedAt: 2 });
  assert.equal(docs.size, 2, "같은 소유자·같은 문서 ID는 덮는다");
  assert.deepEqual(Object.keys(docs.get(`${"a".repeat(64)}:memo-1`)).sort(), ["_id", "day", "doc_id", "kind", "owner_hash", "updated_at", "vector"]);
  const hits = await store.query("a".repeat(64), vector(2), 5);
  assert.deepEqual(hits.hits, [{ docId: "memo-1", kind: "memos", day: "2026-11-24", score: 0.5 }]);
  assert.deepEqual(pipelines[0][1], { $match: { owner_hash: "a".repeat(64) } }, "필터를 한 번 더 건다");
  assert.equal((await store.delete("a".repeat(64))).deleted, 1);
  assert.equal(docs.size, 1, "다른 소유자 문서는 남는다");
  for (const bad of [{ docId: "x", kind: "memos", day: "2026-11-24", vector: [1, 2] }, { docId: "x", kind: "photo", day: "2026-11-24", vector: vector() }, { docId: "x", kind: "memos", day: "2026-11-24", vector: vector(), lat: 1 }]) {
    assert.ok(readIndexDoc(bad).error);
  }
});
