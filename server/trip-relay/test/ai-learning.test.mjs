// AIG1122A01 Step 5: 암호화 학습 루프 — 동의한 요청만 봉인해 남김, 키 없으면 남기지 않음, 숫자 가림, 오답 노트, 규칙 후보·승인·앱 1단 배포, 통계, 적극도 레버. 값은 모두 가짜다.
import assert from "node:assert/strict";
import test from "node:test";
import { webcrypto } from "node:crypto";
import { newId } from "../src/ai-core.js";
import { burnView, checkRule, commandPattern, feedbackAad, maskDigits } from "../src/ai-learning.js";
import { handle } from "../src/index.js";
import { FakeD1 } from "./fake-d1.mjs";
import { makeEnv } from "./fakes.mjs";

const ORIGIN = "https://relay.example.com";
const BEDROCK = { AWS_ACCESS_KEY_ID: "TESTKEYID0000000", AWS_SECRET_ACCESS_KEY: "test-secret-not-a-real-key", AWS_REGION: "ap-northeast-2" };
const ADMIN = "admin-token-for-tests-only-0123456789abcdef";
const LEARNING = "learning-key-for-tests-only-0123456789abcdef";
const randomKey = () => Buffer.from(crypto.getRandomValues(new Uint8Array(32))).toString("base64url");
const reply = (input) => ({ output: { message: { role: "assistant", content: [{ toolUse: { toolUseId: "t1", name: "bokki_reply", input } }] } }, stopReason: "tool_use", usage: { inputTokens: 10, outputTokens: 5 } });

async function setup({ env = {}, replies = [] } = {}) {
  const queue = [...replies];
  const fetcher = async (url) => {
    if (String(url).includes("bedrock-runtime")) return new Response(JSON.stringify(queue.shift() ?? {}), { status: queue.length >= 0 ? 200 : 500 });
    return new Response("{}", { status: 500 });
  };
  const made = makeEnv({ ...BEDROCK, CLASSIFIER_ADMIN_TOKEN: ADMIN, RELAY_DB: new FakeD1(), FETCH: fetcher, ...env });
  const key = randomKey();
  assert.equal((await handle(new Request(`${ORIGIN}/register`, { method: "POST", headers: { authorization: `Bearer ${key}` } }), { ...made.env, POST_LIMIT: undefined })).status, 201);
  return { env: made.env, key };
}
const call = (o, path, { method = "GET", token = o.key, body } = {}) => handle(new Request(`${ORIGIN}${path}`, {
  method, headers: { authorization: `Bearer ${token}`, ...(body ? { "content-type": "application/json" } : {}) }, body: body ? JSON.stringify(body) : undefined,
}), o.env);
const command = (text, learning) => ({ format: "bokki-ai-command", version: 1, reqId: newId("req"), text, context: { today: "2026-11-22", timeZone: "+09:00", language: "ko" }, consent: { learning } });
const expense = reply({ reply: "넣었어요", intent: "record", confidence: 0.95, commands: [{ action: "addExpense", amount: 2000, title: "가짜웰빙타운 주차장 B2", category: "transport" }] });

async function openSealed(secret, id, sealed, aad = `ai-learning|${id}`) {
  const enc = new TextEncoder();
  const material = await webcrypto.subtle.importKey("raw", enc.encode(secret), "HKDF", false, ["deriveKey"]);
  const key = await webcrypto.subtle.deriveKey({ name: "HKDF", hash: "SHA-256", salt: enc.encode("bokki-ai-learning-v1"), info: enc.encode("ai-learning") }, material, { name: "AES-GCM", length: 256 }, false, ["decrypt"]);
  const plain = await webcrypto.subtle.decrypt({ name: "AES-GCM", iv: Buffer.from(sealed.iv, "base64"), additionalData: enc.encode(aad) }, key, Buffer.from(sealed.ct, "base64"));
  return JSON.parse(new TextDecoder().decode(plain));
}

test("학습: 동의한 요청만 봉인해 남기고, 숫자는 #, 사용자 번호는 남지 않는다", async () => {
  const o = await setup({ env: { AI_LEARNING_KEY: LEARNING }, replies: [expense, expense] });
  const yes = command("아까 거기 주차비 2000원 010-1234-5678", true);
  assert.equal((await call(o, "/ai/command", { method: "POST", body: yes })).status, 200);
  assert.equal((await call(o, "/ai/command", { method: "POST", body: command("점심 9000원", false) })).status, 200);
  const exported = await (await call(o, "/ai/admin/learning", { token: ADMIN })).json();
  assert.equal(exported.events.length, 1, "동의하지 않은 요청은 남기지 않는다");
  const event = exported.events[0];
  assert.equal(event.id, yes.reqId);
  assert.equal(event.source, "built_in_ai");
  const flat = JSON.stringify(event);
  for (const bad of ["2000", "1234", "주차비", "usr_"]) assert.equal(flat.includes(bad), false, `${bad}는 평문으로 남으면 안 된다`);
  const pattern = await openSealed(LEARNING, event.id, event.sealed);
  assert.equal(pattern.text.includes("2000"), false);
  assert.equal(pattern.text.includes("####"), true);
  assert.deepEqual(pattern.actions, [{ action: "addExpense", title: "가짜웰빙타운 주차장 B#", category: "transport" }]);
});

test("학습 키가 없으면 동의해도 아무것도 남기지 않고 답은 그대로 준다", async () => {
  const o = await setup({ replies: [expense] });
  assert.equal((await call(o, "/ai/command", { method: "POST", body: command("주차비 2천 원", true) })).status, 200);
  const exported = await (await call(o, "/ai/admin/learning", { token: ADMIN })).json();
  assert.deepEqual([exported.keyConfigured, exported.events.length], [false, 0]);
});

test("오답 노트: 동의가 없으면 403, 있으면 가게 이름(숫자 가림)·분류만 봉인해 남긴다, 키가 없으면 남기지 않는다", async () => {
  const bare = await setup();
  const plainBody = { format: "bokki-ai-feedback", version: 1, taskType: "ledger_category", consent: { learning: true },
    aiOutput: { action: "addExpense", title: "가짜가게", category: "food" }, corrected: { title: "가짜가게", category: "cafe" } };
  assert.equal((await call(bare, "/ai/feedback", { method: "POST", body: plainBody })).status, 202);
  assert.equal((await (await call(bare, "/ai/admin/learning", { token: ADMIN })).json()).feedback.length, 0, "키가 없으면 평문으로도 남기지 않는다");
  const o = await setup({ env: { AI_LEARNING_KEY: LEARNING } });
  const feedback = (consent) => ({ format: "bokki-ai-feedback", version: 1, taskType: "ledger_category", consent: { learning: consent },
    aiOutput: { action: "addExpense", title: "가짜관리단 1588", category: "living", note: "버려야 함" }, corrected: { title: "가짜관리단 1588", category: "transport" } });
  assert.equal((await call(o, "/ai/feedback", { method: "POST", body: feedback(false) })).status, 403);
  assert.equal((await call(o, "/ai/feedback", { method: "POST", body: feedback(true) })).status, 201);
  const exported = await (await call(o, "/ai/admin/learning", { token: ADMIN })).json();
  const row = exported.feedback[0];
  assert.equal(JSON.stringify(row).includes("가짜관리단"), false, "가게 이름은 봉인된 채로만 나간다");
  const open = (field) => openSealed(LEARNING, null, row[field], feedbackAad(row.user_hash, row.created_at, field));
  assert.deepEqual(await open("ai_output"), { action: "addExpense", title: "가짜관리단 ####", category: "living" });
  assert.deepEqual(await open("user_corrected_output"), { title: "가짜관리단 ####", category: "transport" });
});

test("오답 노트(AIG1126A01): 이동 수단 교정은 노선, 음성 실패는 들은 말·다시 한 말(숫자 가림·80자)까지 봉인해 남긴다", async () => {
  const o = await setup({ env: { AI_LEARNING_KEY: LEARNING } });
  const travel = { format: "bokki-ai-feedback", version: 1, taskType: "travel_mode", consent: { learning: true },
    aiOutput: { mode: "car" }, corrected: { mode: "bus", line: "가짜22" } };
  assert.equal((await call(o, "/ai/feedback", { method: "POST", body: travel })).status, 201);
  const voice = { format: "bokki-ai-feedback", version: 1, taskType: "voice_retry", consent: { learning: true },
    aiOutput: { action: "unknown", text: "가짜 커피 사천오백 원 4500" }, corrected: { action: "addExpense", text: "가짜커피 4500원 " + "가".repeat(120) } };
  assert.equal((await call(o, "/ai/feedback", { method: "POST", body: voice })).status, 201);
  const rows = (await (await call(o, "/ai/admin/learning", { token: ADMIN })).json()).feedback;
  const open = (row, field) => openSealed(LEARNING, null, row[field], feedbackAad(row.user_hash, row.created_at, field));
  const byType = Object.fromEntries(rows.map((r) => [r.task_type, r]));
  assert.deepEqual(await open(byType.travel_mode, "user_corrected_output"), { mode: "bus", line: "가짜22" });
  assert.deepEqual(await open(byType.voice_retry, "ai_output"), { action: "unknown", text: "가짜 커피 사천오백 원 ####" });
  const corrected = await open(byType.voice_retry, "user_corrected_output");
  assert.equal(corrected.text.length, 80);
  assert.ok(corrected.text.startsWith("가짜커피 ####원"));
});

test("통계(AIG1126A01 [30]): 4주 추이·주 단위 사용량·1단 승격 비율·크레딧 소진 예측", async () => {
  const o = await setup();
  const db = o.env.RELAY_DB;
  const stats0 = await (await call(o, "/ai/admin/stats", { token: ADMIN })).json();
  assert.equal(stats0.trend.length, 4);
  const at = Date.parse(stats0.trend[3].from + "T12:00:00Z");
  db.db.prepare("INSERT INTO ai_feedback_logs (user_hash, task_type, ai_output, user_corrected_output, created_at) VALUES ('h', 'travel_mode', '{}', '{}', ?)").run(at);
  db.db.prepare("INSERT INTO ai_tasks (req_id, user_id, task_type, status, source, created_at, updated_at) VALUES (?, 'usr_x', 'bg_payment_text', 'done', 'external_agent', ?, ?)").run(newId("req"), at, at);
  db.db.prepare("INSERT INTO merchant_rules (pattern, normalized_title, category, confidence, source, status, hit_count, created_at, updated_at) VALUES ('가짜a', '가짜a', 'food', 0.9, 'manual', 'active', 0, 1, 1), ('가짜b', '가짜b', 'food', 0.9, 'manual', 'candidate', 0, 1, 1)").run();
  const stats = await (await call(o, "/ai/admin/stats", { token: ADMIN })).json();
  assert.deepEqual([stats.trend[3].feedback, stats.trend[3].external, stats.trend[3].builtIn], [1, 1, 0]);
  assert.deepEqual(stats.promotion, { active: 1, total: 2, ratio: 0.5 });
  db.db.prepare("INSERT INTO user_ai_quotas (user_id, owner_hash, plan, week_count, lifetime_count, created_at) VALUES ('usr_x', 'h', 'pro', 3, 9, 1)").run();
  const usage = (await (await call(o, "/ai/admin/stats", { token: ADMIN })).json()).usage;
  assert.deepEqual(usage.map((u) => ({ ...u })), [{ plan: "pro", users: 1, week: 3, lifetime: 9 }], "옛 하루·월 칸 대신 주·평생");
  assert.equal(stats.burn.creditDaysLeft, null, "잔액을 모르면 null");
  // 11월 10일까지 $20을 썼다면 하루 $2(10일 경과 기준 근사)·달 끝 $60, 크레딧 $50(바닥 $10) → 20일.
  const burn = burnView({ month: "2026-11", micros: 20_000_000, capUsd: 50 }, { credit_remaining_usd: 50, credit_floor_usd: 10 }, Date.parse("2026-11-11T00:00:00Z"));
  assert.deepEqual(burn, { month: "2026-11", spentUsd: 20, perDayUsd: 2, projectedMonthUsd: 60, capUsd: 50, creditLeftUsd: 40, creditDaysLeft: 20 });
});

test("규칙 적중 수는 배치가 보낸 만큼 더해 공개 순서에 쓰고, 내보내기는 같은 밀리초 줄도 (때, 번호) 커서로 빠짐없이 넘긴다", async () => {
  const o = await setup({ env: { AI_LEARNING_KEY: LEARNING } });
  const post = (body) => call(o, "/ai/admin/rules", { method: "POST", token: ADMIN, body });
  await post({ rules: [{ pattern: "가짜가게하나", title: "가짜가게 하나", category: "food" }, { pattern: "가짜가게둘", title: "가짜가게 둘", category: "cafe" }] });
  for (const pattern of ["가짜가게하나", "가짜가게둘"]) await call(o, "/ai/admin/rules/status", { method: "POST", token: ADMIN, body: { pattern, status: "active" } });
  const counted = await (await post({ rules: [], hits: [{ pattern: "가짜가게둘", hits: 5 }, { pattern: "없는패턴", hits: 1 }, { pattern: "가짜가게하나", hits: -3 }] })).json();
  assert.equal(counted.counted, 1);
  const pub = await (await call(o, "/ai/rules")).json();
  assert.deepEqual(pub.rules.map((r) => r.pattern), ["가짜가게둘", "가짜가게하나"], "많이 쓰인 규칙이 먼저");
  // 같은 때의 오답 노트 3줄을 한 줄씩 넘긴다.
  const db = o.env.RELAY_DB;
  for (let i = 0; i < 3; i++) db.db.prepare("INSERT INTO ai_feedback_logs (user_hash, task_type, ai_output, user_corrected_output, created_at) VALUES ('h', 'ledger_category', '{}', '{}', 999)").run();
  const seen = [];
  let after = "0:0";
  for (let page = 0; page < 5; page++) {
    const rows = (await (await call(o, `/ai/admin/learning?limit=1&feedbackAfter=${after}`, { token: ADMIN })).json()).feedback;
    if (!rows.length) break;
    seen.push(rows[0].seq);
    after = `${rows[0].created_at}:${rows[0].seq}`;
  }
  assert.equal(seen.length, 3, "같은 밀리초 줄도 빠지지 않는다");
});

test("규칙: 배치 후보는 승인해야 앱 1단(GET /ai/rules)으로 나가고, 승인된 규칙은 배치가 덮어쓰지 않는다", async () => {
  const o = await setup();
  const post = (rules) => call(o, "/ai/admin/rules", { method: "POST", token: ADMIN, body: { rules } });
  const added = await (await post([
    { pattern: "가짜웰빙타운관리단", title: "가짜웰빙타운 주차장", category: "transport", confidence: 0.9 },
    { pattern: "카드 1234 5678", title: "x", category: "transport" },
    { pattern: "가짜", title: "x", category: "nope" },
  ])).json();
  assert.deepEqual([added.added, added.rejected], [1, 2]);
  assert.equal((await (await call(o, "/ai/rules")).json()).rules.length, 0, "후보는 아직 나가지 않는다");
  assert.equal((await call(o, "/ai/admin/rules/status", { method: "POST", token: ADMIN, body: { pattern: "가짜웰빙타운관리단", status: "active" } })).status, 200);
  const live = await (await call(o, "/ai/rules")).json();
  assert.deepEqual(live.rules, [{ pattern: "가짜웰빙타운관리단", title: "가짜웰빙타운 주차장", category: "transport", confidence: 0.9 }]);
  await post([{ pattern: "가짜웰빙타운관리단", title: "다른 이름", category: "living" }]);
  assert.equal((await (await call(o, "/ai/rules")).json()).rules[0].title, "가짜웰빙타운 주차장");
  assert.equal((await call(o, "/ai/admin/rules", { token: o.key })).status, 401, "운영자 토큰만");
});

test("통계·적극도 레버: stats는 7일 처리량을 세고, auto_confidence를 낮추면 같은 답이 바로 반영된다", async () => {
  const half = reply({ reply: "넣었어요", intent: "record", confidence: 0.7, commands: [{ action: "addMemo", text: "우산" }] });
  const o = await setup({ replies: [half, half] });
  const first = await (await call(o, "/ai/command", { method: "POST", body: command("메모 우산", false) })).json();
  assert.equal(first.execution, "confirm");
  assert.equal((await call(o, "/ai/admin/config", { method: "PUT", token: ADMIN, body: { auto_confidence: 0.65 } })).status, 200);
  assert.equal((await call(o, "/ai/admin/config", { method: "PUT", token: ADMIN, body: { auto_confidence: 0.2 } })).status, 422);
  const second = await (await call(o, "/ai/command", { method: "POST", body: command("메모 우산", false) })).json();
  assert.equal(second.execution, "auto");
  const stats = await (await call(o, "/ai/admin/stats", { token: ADMIN })).json();
  assert.equal(stats.tasks.find((t) => t.status === "done")?.count, 2);
  assert.equal(stats.learningKey, false);
});

test("순수 함수: maskDigits·checkRule·commandPattern", () => {
  assert.equal(maskDigits("주차 2,000원  010-1111", 50), "주차 #,###원 ###-####");
  assert.equal(checkRule({ pattern: "a@b", title: "x", category: "food" }), null);
  assert.equal(checkRule({ pattern: "가게", title: "가게", category: "food", confidence: 3 }).confidence, 1);
  const p = commandPattern({ text: "일정 3시" }, { intent: "record", confidence: 0.9, execution: "auto", commands: [{ action: "addSchedule", title: "가짜 병원 진료" }] });
  assert.deepEqual(p.actions, [{ action: "addSchedule" }], "일정 제목은 남기지 않는다");
});
