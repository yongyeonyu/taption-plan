// CRD1128A01 1-2: 서버 AI 왕복을 날·공급자·모델·길별로 합친다(ai_usage_daily). 모델 이름·토큰 수는 시험용 값이다.
import test from "node:test";
import assert from "node:assert/strict";
import { FakeD1 } from "./fake-d1.mjs";
import { AI_USAGE_PATHS, CREDIT_KEEP_DAYS, providerOf, recordAiUsage, usageRows } from "../src/ai-usage.js";
import { settleFailure } from "../src/ai-gate.js";
import { cleanupJobs, runCleanup } from "../src/cleanup.js";
import { estimateMicros } from "../src/ai-pricing.js";

const NOW = Date.UTC(2026, 11, 14, 3, 0, 0);
const NOVA = "us.amazon.nova-lite-v1:0";
const round = (inputTokens, outputTokens, model = NOVA, provider) => ({ ...(provider ? { provider } : {}), model, usage: { inputTokens, outputTokens } });
const rows = (db) => db.db.prepare("SELECT * FROM ai_usage_daily ORDER BY provider, model, path").all().map((r) => ({ ...r }));

test("같은 날·공급자·모델·길은 한 줄로 더하고, 모르는 모델은 금액 없이 「확인 불가」로 센다", async () => {
  const db = new FakeD1();
  await recordAiUsage(db, NOW, { path: "command", rounds: [round(9_500, 500), round(1_000, 100)] });
  await recordAiUsage(db, NOW + 60_000, { path: "command", rounds: [round(500, 50), round(10, 10, "azure:gpt-test")] });
  const [azure, bedrock] = rows(db);
  assert.deepEqual([bedrock.day, bedrock.provider, bedrock.path, bedrock.calls, bedrock.failed], ["2026-12-14", "bedrock", "command", 3, 0]);
  assert.equal(bedrock.input_tokens, 11_000);
  assert.equal(bedrock.output_tokens, 650);
  assert.equal(bedrock.micros, estimateMicros(NOVA, { inputTokens: 9_500, outputTokens: 500 }) + estimateMicros(NOVA, { inputTokens: 1_000, outputTokens: 100 }) + estimateMicros(NOVA, { inputTokens: 500, outputTokens: 50 }));
  assert.deepEqual([azure.provider, azure.calls, azure.micros, azure.unpriced_calls], ["azure", 1, 0, 1]);
});

test("실패한 요청은 끝난 왕복을 세고 실패 1건을 더한다. 첫 왕복부터 실패하면 unknown 줄에 실패만", async () => {
  const db = new FakeD1();
  await settleFailure({ now: NOW }, db, [round(1_000, 100)], "fallback");
  await settleFailure({ now: NOW }, db, [], "fallback");
  const list = rows(db);
  assert.deepEqual(list.map((r) => [r.provider, r.path, r.calls, r.failed]), [["bedrock", "fallback", 1, 1], ["unknown", "fallback", 0, 1]]);
  // 관문 지출(spend_month)과 사용량 표의 금액 합이 같다.
  const spend = JSON.parse(db.db.prepare("SELECT value FROM system_ai_config WHERE key = 'spend_month'").get()?.value ?? "{}");
  assert.equal(spend.micros, list.reduce((sum, r) => sum + r.micros, 0));
});

test("모르는 길·빈 목록·DB 없음은 쓰지 않고, 표가 없어도 던지지 않는다", async () => {
  const db = new FakeD1();
  await recordAiUsage(db, NOW, { path: "other", rounds: [round(1, 1)] });
  await recordAiUsage(db, NOW, { path: "command", rounds: [] });
  await recordAiUsage(null, NOW, { path: "command", rounds: [round(1, 1)] });
  assert.equal(rows(db).length, 0);
  db.db.exec("DROP TABLE ai_usage_daily");
  await recordAiUsage(db, NOW, { path: "command", rounds: [round(1, 1)] });
  assert.deepEqual(AI_USAGE_PATHS, ["command", "converse", "fallback", "ping"]);
});

test("공급자는 왕복에 적힌 이름이 먼저이고, 없으면 모델 모양으로 가린다", () => {
  assert.equal(providerOf({ provider: "azure", model: NOVA }), "azure");
  assert.equal(providerOf({ model: NOVA }), "bedrock");
  assert.equal(providerOf({ model: "anthropic.claude-test" }), "bedrock");
  assert.equal(providerOf({ model: "azure:deploy" }), "azure");
  assert.equal(providerOf({ model: "mystery" }), "unknown");
  assert.equal(usageRows(NOW, "ping", [round(1, 1, "")]).at(0).model, "unknown");
});

test("800일 지난 사용량·스냅샷·경고를 지운다", async () => {
  const db = new FakeD1();
  const old = new Date(NOW - (CREDIT_KEEP_DAYS + 1) * 86_400_000).toISOString().slice(0, 10);
  const recent = new Date(NOW - (CREDIT_KEEP_DAYS - 1) * 86_400_000).toISOString().slice(0, 10);
  for (const day of [old, recent]) {
    db.db.prepare("INSERT INTO ai_usage_daily (day, provider, model, path, calls) VALUES (?, 'bedrock', 'm', 'command', 1)").run(day);
    db.db.prepare("INSERT INTO credit_snapshots (grant_id, metric, day, source, value, unit, observed_at) VALUES ('g', 'used', ?, 'server', 1, 'usd', 0)").run(day);
  }
  db.db.prepare("INSERT INTO credit_alerts (grant_id, period_key, level, first_at) VALUES ('g', 'total', 'warn', ?)").run(NOW - (CREDIT_KEEP_DAYS + 1) * 86_400_000);
  db.db.prepare("INSERT INTO credit_alerts (grant_id, period_key, level, first_at) VALUES ('g', 'd30', 'expiring', ?)").run(NOW);
  assert.ok(cleanupJobs(NOW).some((job) => job.table === "ai_usage_daily"));
  const result = await runCleanup({ RELAY_DB: db }, NOW);
  assert.equal(result.deleted.ai_usage_daily, 1);
  assert.equal(result.deleted.credit_snapshots, 1);
  assert.equal(result.deleted.credit_alerts, 1);
  assert.deepEqual(db.db.prepare("SELECT day FROM ai_usage_daily").all().map((r) => r.day), [recent]);
});
