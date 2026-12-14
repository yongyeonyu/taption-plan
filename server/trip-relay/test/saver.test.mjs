// CRD1128A01 2-1: 개입 강도(server_ai_mode)·절약 모드(95%)·하루 지출 상한. 키·사람은 모두 가짜다.
// 확인하는 것: 94/95/100% 경계, 달이 바뀌면 절약이 스스로 풀림, 사용자 주 한도는 그대로, on_device·하루 상한은 그 달 정지 알림을 먹지 않음.
import assert from "node:assert/strict";
import test from "node:test";
import { AI_CONFIG_DEFAULTS, SAVER_LIMITS, budgetState, checkConfigPatch, newId } from "../src/ai-core.js";
import { handle } from "../src/index.js";
import { FakeD1 } from "./fake-d1.mjs";
import { makeEnv } from "./fakes.mjs";

const ORIGIN = "https://relay.example.com";
const ADMIN = "s".repeat(40);
const BEDROCK = { AWS_ACCESS_KEY_ID: "TESTKEYID0000000", AWS_SECRET_ACCESS_KEY: "test-secret-not-a-real-key", AWS_REGION: "ap-northeast-2" };
const MONTH = "2026-11";
const randomKey = () => Buffer.from(crypto.getRandomValues(new Uint8Array(32))).toString("base64url");
const reply = { output: { message: { role: "assistant", content: [{ toolUse: { toolUseId: "t1", name: "bokki_reply", input: { reply: "네", intent: "question" } } }] } },
  stopReason: "tool_use", usage: { inputTokens: 9500, outputTokens: 500 } };

async function setup() {
  const calls = [];
  const fetcher = async (url, init = {}) => {
    calls.push({ url: String(url), body: init.body ? JSON.parse(init.body) : null });
    return new Response(JSON.stringify(reply), { status: 200 });
  };
  const made = makeEnv({ ...BEDROCK, RELAY_DB: new FakeD1(), CLASSIFIER_ADMIN_TOKEN: ADMIN, FETCH: fetcher });
  const key = randomKey();
  assert.equal((await handle(new Request(`${ORIGIN}/register`, { method: "POST", headers: { authorization: `Bearer ${key}` } }), made.env)).status, 201);
  return { env: made.env, clock: made.clock, key, calls, db: made.env.RELAY_DB };
}
const send = (o, method, path, { token, body } = {}) => handle(new Request(`${ORIGIN}${path}`, {
  method, headers: { authorization: `Bearer ${token ?? o.key}`, ...(body !== undefined ? { "content-type": "application/json" } : {}) },
  ...(body !== undefined ? { body: JSON.stringify(body) } : {}),
}), o.env);
const ask = (o) => send(o, "POST", "/ai/command", { body: { format: "bokki-ai-command", version: 1, reqId: newId("req"), text: "근처 카페 찾아줘" } });
const talk = (o) => send(o, "POST", "/ai/converse", { body: { messages: [{ role: "user", text: "안녕" }] } });
const lever = (o, body) => send(o, "PUT", "/ai/admin/config", { token: ADMIN, body });
const spent = (o, micros, extra = {}) => o.db.db.prepare("INSERT INTO system_ai_config (key, value, updated_at) VALUES ('spend_month', ?, 0) ON CONFLICT(key) DO UPDATE SET value = excluded.value")
  .run(JSON.stringify({ month: MONTH, micros, unknown: 0, ...extra }));
const bedrock = (o) => o.calls.filter((c) => c.url.includes("bedrock-runtime"));
const usage = async (o) => (await (await send(o, "GET", "/ai/admin/usage", { token: ADMIN })).json()).spend;
const system = (micros, config = {}, extra = {}) => ({ config: { ...AI_CONFIG_DEFAULTS, ...config }, spend: { month: MONTH, micros, unknown: 0, day: "", dayMicros: 0, ...extra }, pausedNotified: "" });
const NOW = Date.parse("2026-11-10T03:00:00Z");

test("2-1 레버: 기본값과 받는 값·거절하는 값", () => {
  assert.deepEqual([AI_CONFIG_DEFAULTS.server_ai_mode, AI_CONFIG_DEFAULTS.guard_warn_ratio, AI_CONFIG_DEFAULTS.guard_saver_ratio, AI_CONFIG_DEFAULTS.spend_day_cap_usd], ["auto", 0.8, 0.95, null]);
  assert.deepEqual(checkConfigPatch({ server_ai_mode: "saver", guard_warn_ratio: 0.701, guard_saver_ratio: 1, spend_day_cap_usd: 2.5 }).value,
    { server_ai_mode: "saver", guard_warn_ratio: 0.7, guard_saver_ratio: 1, spend_day_cap_usd: 2.5 });
  assert.deepEqual(checkConfigPatch({ spend_day_cap_usd: null }).value, { spend_day_cap_usd: null }, "null은 상한 없음");
  for (const bad of [{ server_ai_mode: "off" }, { guard_warn_ratio: 0.4 }, { guard_saver_ratio: 0.7 }, { spend_day_cap_usd: 1001 }, { spend_day_cap_usd: "5" }]) {
    assert.ok(checkConfigPatch(bad).errors, JSON.stringify(bad));
  }
  assert.deepEqual([SAVER_LIMITS.maxTokens, SAVER_LIMITS.toolRounds], [800, 0]);
});

test("2-1 판정: 94%는 주의, 95%는 절약, 100%는 정지(월), 달이 바뀌면 스스로 풀림", () => {
  const at = (micros, config, extra) => budgetState(system(micros, config, extra), { ...AI_CONFIG_DEFAULTS, ...config }, NOW);
  assert.deepEqual([at(39_000_000).level, at(40_000_000).level], ["normal", "warn"], "80% = $40");
  const nearly = at(47_000_000);
  assert.deepEqual([nearly.level, nearly.saver, nearly.paused], ["warn", false, false], "94%");
  const saver = at(47_500_000);
  assert.deepEqual([saver.level, saver.saver, saver.paused], ["saver", true, false], "95% = $47.5");
  const full = at(50_000_000);
  assert.deepEqual([full.level, full.saver, full.paused, full.pauseReason], ["paused", false, true, "month"]);
  const nextMonth = budgetState(system(47_500_000), AI_CONFIG_DEFAULTS, Date.parse("2026-12-01T00:01:00Z"));
  assert.deepEqual([nextMonth.level, nextMonth.saver, nextMonth.micros], ["normal", false, 0], "절약은 저장하지 않아 다음 달 0부터");
  // 레버: normal은 절약 없음(정지선은 그대로), saver는 늘 절약, on_device는 바로 정지, 절약 비율 1.0이면 사실상 끔.
  assert.deepEqual([at(49_000_000, { server_ai_mode: "normal" }).level, at(50_000_000, { server_ai_mode: "normal" }).pauseReason], ["warn", "month"]);
  assert.equal(at(0, { server_ai_mode: "saver" }).level, "saver");
  assert.deepEqual([at(0, { server_ai_mode: "on_device" }).paused, at(0, { server_ai_mode: "on_device" }).pauseReason], [true, "mode"]);
  assert.equal(at(49_000_000, { guard_saver_ratio: 1 }).level, "warn");
  // 하루 상한: 오늘(UTC) 몫만 본다. 어제 몫은 세지 않는다.
  assert.equal(at(1_000_000, { spend_day_cap_usd: 1 }, { day: "2026-11-10", dayMicros: 1_000_000 }).pauseReason, "day");
  assert.equal(at(1_000_000, { spend_day_cap_usd: 1 }, { day: "2026-11-09", dayMicros: 1_000_000 }).paused, false);
});

test("2-1 절약 모드: 명령은 장소 도구 없이 답 800토큰, 대화도 800 이하, 사용자 주 한도는 그대로", async () => {
  const o = await setup();
  assert.equal((await ask(o)).status, 200);
  const normal = bedrock(o).at(-1).body;
  assert.equal(normal.inferenceConfig.maxTokens, 1500);
  assert.ok(normal.toolConfig.tools.length > 1, "보통 때는 장소 도구도 준다");
  const before = await (await send(o, "GET", "/ai/quota")).json();

  spent(o, 47_500_000);
  assert.equal((await ask(o)).status, 200, "절약은 막지 않는다");
  const saving = bedrock(o).at(-1).body;
  assert.equal(saving.inferenceConfig.maxTokens, 800);
  assert.equal(saving.toolConfig.tools.length, 1, "장소 도구 왕복 0: 답 도구 하나만");
  assert.equal((await talk(o)).status, 200);
  assert.ok(bedrock(o).at(-1).body.inferenceConfig.maxTokens <= 800);
  const after = await (await send(o, "GET", "/ai/quota")).json();
  assert.equal(after.limit, before.limit, "주 한도 숫자는 그대로");
  assert.equal(after.used, before.used + 2, "명령·대화 한 번씩, 보통 때처럼 센다");
  const view = await usage(o);
  assert.deepEqual([view.level, view.mode, view.paused], ["saver", "auto", false]);
  assert.match(view.line, /절약 모드/);
  // 대표가 normal로 고정하면 95%여도 절약하지 않는다.
  assert.equal((await lever(o, { server_ai_mode: "normal" })).status, 200);
  assert.equal((await ask(o)).status, 200);
  assert.equal(bedrock(o).at(-1).body.inferenceConfig.maxTokens, 1500);
});

test("2-1 on_device·하루 상한: 503 budget_paused, 모델 0회, 그 달 정지 알림 표시는 남기지 않음", async () => {
  const o = await setup();
  const warned = [];
  const original = console.warn;
  console.warn = (line) => warned.push(String(line));
  try {
    assert.equal((await lever(o, { server_ai_mode: "on_device" })).status, 200);
    for (const response of [await ask(o), await talk(o)]) {
      assert.equal(response.status, 503);
      assert.deepEqual(await response.json(), { error: "budget_paused", code: "budget_paused", fallback: "on_device" }, "앱이 아는 모양 그대로");
    }
    assert.equal(bedrock(o).length, 0);
    assert.match((await usage(o)).line, /서버 AI 끔/);
    // 하루 상한은 센트 단위로 받는다. 오늘 $0.9995를 이미 썼다고 두고 $1 상한을 건다.
    assert.equal((await lever(o, { server_ai_mode: "auto", spend_day_cap_usd: 1 })).status, 200);
    spent(o, 999_500, { day: "2026-11-10", dayMicros: 999_500 });
    assert.equal((await ask(o)).status, 200, "아직 $1 아래");
    assert.equal((await ask(o)).status, 503, "오늘 $1.00019 ≥ $1");
    const view = await usage(o);
    assert.deepEqual([view.pauseReason, view.dayCapUsd, view.paused], ["day", 1, true]);
    assert.equal(o.db.db.prepare("SELECT COUNT(*) AS n FROM system_ai_config WHERE key = 'spend_paused_notified'").get().n, 0, "월 정지 알림 표시를 먹지 않는다");
    o.clock.now += 24 * 60 * 60 * 1000;
    assert.equal((await ask(o)).status, 200, "다음 날(UTC) 오늘 몫은 0부터");
  } finally { console.warn = original; }
  assert.equal(warned.filter((line) => line.includes("budget_paused")).length, 0);
});
