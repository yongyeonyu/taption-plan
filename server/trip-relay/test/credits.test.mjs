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

// MARK: CRD1128A01 1-3 — 판정과 운영자 API. 크레딧 이름·금액·날짜는 시험용 가짜 값이다.
import { CREDIT_LIMITS, SNAPSHOT_CRON, SNAPSHOT_REF, awsSuggestion, creditsStatus, dDay, evaluate, periodKey, runCreditSnapshot } from "../src/credits.js";
import { counterResetZone, msUntilZoneMidnight, zoneDayNumber, zoneDayString } from "../src/api-limits.js";
import worker, { handle } from "../src/index.js";
import { userState } from "../src/state.js";
import { makeEnv } from "./fakes.mjs";

const ADMIN = "c".repeat(40);
const DAY_MS = 86_400_000;
const ORIGIN = "https://relay.example.com";
const call = (env, path, method = "GET", body, key = ADMIN) => handle(new Request(`${ORIGIN}${path}`, {
  method, headers: { ...(key ? { authorization: `Bearer ${key}` } : {}), "content-type": "application/json" },
  body: body === undefined ? undefined : JSON.stringify(body),
}), env);
const CLOCK = Date.parse("2026-12-14T03:00:00Z"); // KST 2026-12-14 12:00
const grant = (over = {}) => ({ id: "test_credit", service: "aws", label: "Test credit", kind: "credit", amount: 100, unit: "usd", period: "total", verified: "stated", ...over });
function adminEnv() {
  const db = new FakeD1();
  const made = makeEnv({ CLASSIFIER_ADMIN_TOKEN: ADMIN, RELAY_DB: db });
  made.clock.now = CLOCK;
  return { ...made, db };
}

test("D-Day는 KST 날짜 차이고, 만료일이 없거나 틀리면 null", () => {
  assert.equal(dDay("2026-12-14", CLOCK), 0);
  assert.equal(dDay("2027-01-13", CLOCK), 30);
  assert.equal(dDay("2026-12-13", CLOCK), -1);
  assert.equal(dDay("2026-02-30", CLOCK), null);
  assert.equal(dDay(null, CLOCK), null);
  // UTC로는 13일 16시지만 KST로는 14일이다.
  assert.equal(dDay("2026-12-14", Date.parse("2026-12-13T16:00:00Z")), 0);
  assert.equal(periodKey("month", CLOCK), "2026-12");
  assert.equal(periodKey("day", CLOCK), "2026-12-14");
  assert.equal(periodKey("total", CLOCK), "total");
});

test("상태 우선순위: 다 씀 > 만료 임박(D-30 이하) > 95% > 80% > 정상, 모르면 unknown", () => {
  const g = { amount: 100, expiresOn: "2027-06-01" };
  assert.equal(evaluate(g, { used: 100 }, CLOCK).status, "blocked");
  assert.equal(evaluate({ ...g, expiresOn: "2027-01-13" }, { used: 100 }, CLOCK).status, "blocked");
  assert.equal(evaluate({ ...g, expiresOn: "2027-01-13" }, { used: 10 }, CLOCK).status, "expiring", "D-30이면 임박");
  assert.equal(evaluate({ ...g, expiresOn: "2027-01-14" }, { used: 10 }, CLOCK).status, "ok", "D-31은 아직");
  assert.equal(evaluate(g, { used: 95 }, CLOCK).status, "saver");
  assert.equal(evaluate(g, { remaining: 20 }, CLOCK).status, "warn");
  assert.equal(evaluate(g, { used: 79.9 }, CLOCK).status, "ok");
  assert.equal(evaluate({ amount: null }, { used: 5 }, CLOCK).status, "unknown");
  assert.equal(evaluate(g, {}, CLOCK).percent, null, "사용량을 모르면 0으로 채우지 않는다");
  assert.equal(evaluate({ amount: null, expiresOn: "2026-12-20" }, {}, CLOCK).status, "expiring", "금액을 몰라도 만료 임박은 알린다");
  assert.deepEqual([CREDIT_LIMITS.warnRatio, CREDIT_LIMITS.saverRatio, CREDIT_LIMITS.expiringDays], [0.8, 0.95, 30]);
});

test("운영자 토큰이 없거나 틀리면 401, 서버 토큰이 짧으면 503, 표가 없으면 그 부분만 null로 200", async () => {
  const { env, db } = adminEnv();
  assert.equal((await call(env, "/admin/credits-status", "GET", undefined, null)).status, 401);
  assert.equal((await call(env, "/admin/credits-status", "GET", undefined, "d".repeat(40))).status, 401);
  assert.equal((await call({ ...env, CLASSIFIER_ADMIN_TOKEN: "short" }, "/admin/credits-status")).status, 503);
  assert.equal((await call(env, "/admin/credits-status", "POST", {})).status, 405);
  const empty = await call(env, "/admin/credits-status");
  assert.equal(empty.status, 200);
  assert.equal(empty.headers.get("cache-control"), "no-store");
  const body = await empty.json();
  assert.deepEqual([body.format, body.cards, body.timeline, body.alerts], ["bokki-credits-status", [], [], []]);
  assert.equal(body.ai.capUsd, 50);
  assert.deepEqual(body.ai.today, { calls: 0, failed: 0, inputTokens: 0, outputTokens: 0, usd: 0, unpricedCalls: 0 });
  for (const table of ["credit_grants", "credit_alerts", "ai_usage_daily"]) db.db.exec(`DROP TABLE ${table}`);
  const old = await (await call(env, "/admin/credits-status")).json();
  assert.deepEqual([old.cards, old.timeline, old.alerts, old.ai.today], [null, null, null, null]);
  assert.equal(old.ai.spendUsd, 0, "관문 지출은 그대로 읽는다");
  const none = await creditsStatus(null, CLOCK);
  assert.equal(none.ai, null);
});

test("크레딧 등록·실측 입력·상태·경고·확인이 한 바퀴 돈다", async () => {
  const { env, db } = adminEnv();
  const bad = await call(env, "/admin/credits/grants", "PUT", { grants: [grant({ kind: "gift" }), grant({ id: "Bad ID" })] });
  assert.equal(bad.status, 422);
  assert.deepEqual((await bad.json()).errors, [{ index: 0, field: "kind" }, { index: 1, field: "id" }]);
  assert.equal((await call(env, "/admin/credits/grants", "PUT", { grants: [grant(), grant()] })).status, 422, "같은 id 두 번");
  const put = await call(env, "/admin/credits/grants", "PUT", { grants: [grant({ expiresOn: "2027-06-01" }), grant({ id: "test_soon", service: "voyage", amount: null, unit: "tokens", expiresOn: "2026-12-30", zeroLock: "open" })] });
  assert.equal(put.status, 200);
  assert.deepEqual((await put.json()).grants.map((g) => [g.id, g.zeroLock]), [["test_credit", "unknown"], ["test_soon", "open"]]);

  const snap = (over) => ({ grantId: "test_credit", metric: "remaining", day: "2026-12-14", source: "manual", value: 15, unit: "usd", observedAt: CLOCK - 1000, ...over });
  const refused = await call(env, "/admin/credits/snapshots", "POST", { format: "bokki-credit-snapshots", version: 1, items: [snap({ source: "server" }), snap({ grantId: "nope" }), snap({ observedAt: CLOCK + 2 * DAY_MS })] });
  assert.equal(refused.status, 422);
  assert.deepEqual((await refused.json()).errors.map((e) => e.field), ["source", "grantId", "observedAt"]);
  assert.equal((await call(env, "/admin/credits/snapshots", "POST", { format: "other", version: 1, items: [snap()] })).status, 422);
  assert.equal((await call(env, "/admin/credits/snapshots", "POST", { format: "bokki-credit-snapshots", version: 1, items: [snap({ day: "2026-12-13", value: 40, observedAt: CLOCK - DAY_MS }), snap()] })).status, 204);

  // 서버 AI 지출 $0.5(이번 달)를 넣어 AWS 카드의 추산을 본다.
  db.db.prepare("INSERT INTO system_ai_config (key, value, updated_at) VALUES ('spend_month', json_object('month', '2026-12', 'micros', 500000, 'unknown', 0), 0)").run();
  const status = await (await call(env, "/admin/credits-status")).json();
  const aws = status.cards.find((c) => c.service === "aws");
  assert.equal(aws.status, "warn", "남은 15/100 → 85% 씀");
  assert.equal(aws.grants[0].actual.remaining, 15, "가장 새로운 날의 값");
  assert.equal(aws.remainingPercent, 0.15);
  assert.deepEqual(aws.estimate.used, 0.5);
  assert.deepEqual(aws.flags, ["manual"]);
  assert.deepEqual(aws.forecast, { exhaustsOn: "2028-02-07", unusedAtExpiry: 8.96 }, "하루 $0.5/14 속도면 $15는 420일, 만료(D-169) 때 $8.96 남음");
  const voyage = status.cards.find((c) => c.service === "voyage");
  assert.deepEqual([voyage.status, voyage.remainingPercent, voyage.estimate], ["expiring", null, null]);
  assert.deepEqual(status.timeline.map((t) => [t.grantId, t.dDay]), [["test_soon", 16], ["test_credit", 169]]);
  assert.deepEqual(status.alerts.map((a) => [a.grantId, a.periodKey, a.level]).sort(), [["test_credit", "total", "warn"], ["test_soon", "d30", "expiring"]]);
  assert.equal(status.ai.spendUsd, 0.5);
  assert.equal(status.ai.percent, 0.01);

  // 다시 읽어도 경고는 한 줄, 확인하면 목록에서 빠진다.
  await call(env, "/admin/credits-status");
  assert.equal(db.db.prepare("SELECT COUNT(*) AS n FROM credit_alerts").get().n, 2);
  assert.equal((await call(env, "/admin/credits/alerts/ack", "POST", { grantId: "test_soon", periodKey: "d30", level: "expiring" })).status, 204);
  assert.equal((await call(env, "/admin/credits/alerts/ack", "POST", { grantId: "test_soon", periodKey: "d30", level: "expiring" })).status, 404);
  assert.equal((await call(env, "/admin/credits/alerts/ack", "POST", { grantId: "test_soon", periodKey: "d30", level: "loud" })).status, 422);
  const after = await (await call(env, "/admin/credits-status")).json();
  assert.deepEqual(after.alerts.map((a) => a.grantId), ["test_credit"]);

  // 이력은 날짜순, 서버 AI 사용량도 같은 창으로.
  await recordAiUsage(db, CLOCK, { path: "command", rounds: [round(1_000, 100)] });
  const hist = await (await call(env, "/admin/credits/history?grantId=test_credit&days=7")).json();
  assert.deepEqual(hist.rows.map((r) => [r.day, r.value]), [["2026-12-13", 40], ["2026-12-14", 15]]);
  assert.equal(hist.from, "2026-12-08");
  assert.deepEqual(hist.aiUsage.map((r) => [r.day, r.calls]), [["2026-12-14", 1]]);
  assert.equal((await call(env, "/admin/credits/history?grantId=../x")).status, 400);
  assert.equal((await call(env, "/admin/credits/nothing")).status, 404);
});

test("기간이 있는 크레딧은 이번 기간의 실측만 보고, 일주일 넘은 실측은 stale로 표시한다", async () => {
  const db = new FakeD1();
  db.db.prepare("INSERT INTO credit_grants (id, service, label, kind, amount, unit, period, verified, updated_at) VALUES ('m', 'algolia', 'Monthly', 'free_quota', 1000, 'requests', 'month', 'docs', 0)").run();
  db.db.prepare("INSERT INTO credit_snapshots (grant_id, metric, day, source, value, unit, observed_at) VALUES ('m', 'used', '2026-11-30', 'provider', 990, 'requests', ?)").run(CLOCK - 14 * DAY_MS);
  let card = (await creditsStatus(db, CLOCK)).cards[0];
  assert.deepEqual([card.status, card.grants[0].actual.used], ["unknown", null], "지난달 값으로 이번 달을 판정하지 않는다");
  db.db.prepare("INSERT INTO credit_snapshots (grant_id, metric, day, source, value, unit, observed_at) VALUES ('m', 'used', '2026-12-01', 'provider', 960, 'requests', ?)").run(CLOCK - 13 * DAY_MS);
  card = (await creditsStatus(db, CLOCK)).cards[0];
  assert.deepEqual([card.status, card.flags], ["saver", ["stale"]]);
});

// MARK: CRD1215A01 — 2-2(스냅샷 cron·G4 리셋 시간대), 2-3(48시간 낡음), 2-4(AWS 잔액 제안·복수 크레딧 소진 예상)

test("2-2 G4: Google Places는 태평양 자정(서머타임 반영), 카카오는 KST 자정에 리셋된다", async () => {
  assert.equal(counterResetZone("google-places"), "America/Los_Angeles");
  assert.equal(counterResetZone("kakao"), "Asia/Seoul");
  assert.equal(counterResetZone("writes"), "UTC");
  // 겨울(PST = UTC-8): 2026-12-14 07:59 UTC는 태평양 12-13 23:59, 08:00 UTC는 태평양 12-14 00:00.
  const beforePst = Date.parse("2026-12-14T07:59:00Z");
  const afterPst = Date.parse("2026-12-14T08:00:00Z");
  assert.equal(zoneDayString(beforePst, "America/Los_Angeles"), "2026-12-13");
  assert.equal(zoneDayString(afterPst, "America/Los_Angeles"), "2026-12-14");
  assert.equal(zoneDayNumber(afterPst, "America/Los_Angeles") - zoneDayNumber(beforePst, "America/Los_Angeles"), 1);
  assert.ok(msUntilZoneMidnight(beforePst, "America/Los_Angeles") <= 61_000);
  // 여름(PDT = UTC-7): 2026-07-14 06:59 UTC는 태평양 07-13 23:59, 07:00 UTC는 태평양 07-14 00:00.
  assert.equal(zoneDayString(Date.parse("2026-07-14T06:59:00Z"), "America/Los_Angeles"), "2026-07-13");
  assert.equal(zoneDayString(Date.parse("2026-07-14T07:00:00Z"), "America/Los_Angeles"), "2026-07-14");
  // KST(UTC+9): 2026-12-14 14:59 UTC는 KST 12-14 23:59, 15:00 UTC는 KST 12-15 00:00.
  const beforeKst = Date.parse("2026-12-14T14:59:00Z");
  const afterKst = Date.parse("2026-12-14T15:00:00Z");
  assert.equal(zoneDayString(beforeKst, "Asia/Seoul"), "2026-12-14");
  assert.equal(zoneDayString(afterKst, "Asia/Seoul"), "2026-12-15");

  // 실제 DO 카운터 리셋 검증: 태평양 자정을 넘기면 google-places가 0으로 리셋되고, KST 자정을 넘기면 kakao가 리셋된다.
  const { env } = makeEnv();
  const gp = userState(env, "global:google-places");
  assert.equal((await gp.call("countDaily", { name: "google-places", limit: 30, amount: 25, now: beforePst })).ok, true);
  assert.equal((await gp.call("readDaily", { names: ["google-places"], now: beforePst })).counts["google-places"], 25);
  assert.equal((await gp.call("readDaily", { names: ["google-places"], now: afterPst })).counts["google-places"], 0);
  const kk = userState(env, "global:kakao");
  assert.equal((await kk.call("countDaily", { name: "kakao", limit: 100, amount: 12, now: beforeKst })).ok, true);
  assert.equal((await kk.call("readDaily", { names: ["kakao"], now: afterKst })).counts.kakao, 0);
});

test("2-2 cron(55 23 * * *): DO 카운터·AI 지출을 source='server' 스냅샷으로 저장하고 경고를 1회만 남긴다", async () => {
  const { env, db } = adminEnv();
  const snapTime = Date.parse("2026-12-14T23:55:00Z");
  env.NOW = () => snapTime;
  await call(env, "/admin/credits/grants", "PUT", { grants: [
    grant({ id: "gp_daily", service: "google_places", label: "Places daily", kind: "hard_cap", amount: 30, unit: "requests", period: "day", resetZone: "America/Los_Angeles", verified: "code" }),
    grant({ id: "kakao_daily", service: "kakao", label: "Kakao daily", kind: "free_quota", amount: 100, unit: "requests", period: "day", resetZone: "Asia/Seoul", verified: "code" }),
  ] });
  await userState(env, "global:google-places").call("countDaily", { name: "google-places", limit: 30, amount: 26, now: snapTime });
  await userState(env, "global:kakao").call("countDaily", { name: "kakao", limit: 100, amount: 15, now: snapTime });

  const waited = [];
  const res = await worker.scheduled({ cron: SNAPSHOT_CRON, scheduledTime: snapTime }, env, { waitUntil: (p) => waited.push(p) });
  assert.equal(waited.length, 1);
  assert.deepEqual([res.ok, res.day, res.written, res.alerts], [true, "2026-12-14", 2, 1]);
  // 다시 돌려도 UPSERT로 행이 늘지 않고 경고도 1건 유지.
  const again = await runCreditSnapshot(env, snapTime);
  assert.equal(again.written, 2);
  assert.equal(db.db.prepare("SELECT COUNT(*) AS n FROM credit_snapshots WHERE source = 'server'").get().n, 2);
  assert.equal(db.db.prepare("SELECT COUNT(*) AS n FROM credit_alerts").get().n, 1);
  const status = await creditsStatus(db, snapTime);
  assert.equal(status.snapshotRef, SNAPSHOT_REF);
  const gpCard = status.cards.find((c) => c.service === "google_places");
  assert.equal(gpCard.status, "warn", "26/30 = 86.7% → warn");
  assert.deepEqual(gpCard.flags, ["server"]);
  assert.equal(gpCard.grants[0].actual.snapshotRef, SNAPSHOT_REF);
});

test("2-3·2-4: 공급자 실측은 48시간 넘으면 stale이고, 낡은 AWS 실측은 잔액 제안·정지 해제에 쓰지 않는다", async () => {
  const { env, db } = adminEnv();
  await call(env, "/admin/credits/grants", "PUT", { grants: [
    grant({ id: "aws_a", service: "aws", label: "Credit A", amount: 200, expiresOn: "2027-01-13" }),
    grant({ id: "aws_b", service: "aws", label: "Credit B", amount: 500, expiresOn: "2027-06-01" }),
  ] });
  const freshAt = CLOCK - 24 * 3_600_000; // 24시간 전 (신선)
  const staleAt = CLOCK - 49 * 3_600_000; // 49시간 전 (48시간 초과 → stale)
  await call(env, "/admin/credits/snapshots", "POST", { format: "bokki-credit-snapshots", version: 1, items: [
    { grantId: "aws_a", metric: "remaining", day: "2026-12-14", source: "provider", value: 80, unit: "usd", observedAt: freshAt },
    { grantId: "aws_b", metric: "remaining", day: "2026-12-14", source: "provider", value: 400, unit: "usd", observedAt: freshAt },
  ] });
  // 이번 달 서버 AI 지출 $14 → 하루 $1
  db.db.prepare("INSERT INTO system_ai_config (key, value, updated_at) VALUES ('spend_month', json_object('month', '2026-12', 'micros', 14000000, 'unknown', 0), 0)").run();
  const fresh = await creditsStatus(db, CLOCK);
  assert.equal(fresh.suggestion.creditRemainingUsd, 480);
  assert.equal(fresh.suggestion.blockedByStale, false);
  assert.deepEqual(fresh.suggestion.grantIds, ["aws_a", "aws_b"]);
  // 복수 크레딧 소진 예상: A($80, D-30)은 하루 $1로 30일 만에 $30만 쓰고 $50 남아 만료; B($400, D-169)는 남은 139일 동안 $139 쓰고 $261 남아 만료 → 합계 $311.
  const awsCard = fresh.cards.find((c) => c.service === "aws");
  assert.equal(awsCard.forecast.unusedAtExpiry, 311);
  assert.equal(awsCard.forecast.exhaustsOn, "2027-06-01");

  // 한 크레딧이라도 48시간 넘은 공급자 실측이면 stale이고, 잔액 제안을 비워 정지를 풀지 않는다.
  await call(env, "/admin/credits/snapshots", "POST", { format: "bokki-credit-snapshots", version: 1, items: [
    { grantId: "aws_a", metric: "remaining", day: "2026-12-14", source: "provider", value: 80, unit: "usd", observedAt: staleAt },
  ] });
  const stale = await creditsStatus(db, CLOCK);
  assert.equal(stale.cards.find((c) => c.service === "aws").grants[0].actual.stale, true);
  assert.equal(stale.suggestion.creditRemainingUsd, null);
  assert.equal(stale.suggestion.blockedByStale, true);
  assert.equal(awsSuggestion([], null).creditRemainingUsd, null);
});
