// AIG1122A01 Step 5: 야간 학습(운영자 맥) — 봉인을 풀어 모으고, claude 후보를 걸러 올린다. 값은 모두 가짜다.
import assert from "node:assert/strict";
import { webcrypto } from "node:crypto";
import test from "node:test";
import { adminCall, aggregate, cleanCandidates, NIGHTLY_LIMITS, runNightly, utterancePatterns, utteranceShape } from "./ai-learning.mjs";

const enc = new TextEncoder();
const SECRET = "learning-key-for-tests-only-0123456789abcdef";
const config = { host: "relay.test" };
const store = { keys: { CLASSIFIER_ADMIN_TOKEN: { value: "admin" }, AI_LEARNING_KEY: { value: SECRET } } };

async function seal(secret, id, value, aad = `ai-learning|${id}`) {
  const material = await webcrypto.subtle.importKey("raw", enc.encode(secret), "HKDF", false, ["deriveKey"]);
  const key = await webcrypto.subtle.deriveKey({ name: "HKDF", hash: "SHA-256", salt: enc.encode("bokki-ai-learning-v1"), info: enc.encode("ai-learning") }, material, { name: "AES-GCM", length: 256 }, false, ["encrypt"]);
  const iv = webcrypto.getRandomValues(new Uint8Array(12));
  const ct = await webcrypto.subtle.encrypt({ name: "AES-GCM", iv, additionalData: enc.encode(aad) }, key, enc.encode(JSON.stringify(value)));
  return { iv: Buffer.from(iv).toString("base64"), ct: Buffer.from(ct).toString("base64") };
}
const expense = (title, category) => ({ intent: "record", execution: "auto", actions: [{ action: "addExpense", title, category }] });

function fakeServer(events, feedback) {
  const calls = [];
  const fetcher = async (url, init) => {
    calls.push({ url: String(url), method: init.method, body: init.body ? JSON.parse(init.body) : null });
    const u = new URL(url);
    if (u.pathname === "/ai/admin/learning") {
      // 서버와 같은 (때, 번호) 복합 커서.
      const limit = Number(u.searchParams.get("limit"));
      const [eAt, eId] = u.searchParams.get("eventsAfter").split(/:(.*)/s);
      const [fAt, fSeq] = u.searchParams.get("feedbackAfter").split(/:(.*)/s);
      const byEvent = (a, b) => a.created_at - b.created_at || (a.id < b.id ? -1 : a.id > b.id ? 1 : 0);
      const after = (row, at, key, field) => row.created_at > Number(at) || (row.created_at === Number(at) && (field === "seq" ? row.seq > Number(key) : row.id > key));
      return Response.json({
        events: events.filter((e) => after(e, eAt, eId, "id")).sort(byEvent).slice(0, limit),
        feedback: feedback.filter((f) => after(f, fAt, fSeq, "seq")).sort((a, b) => a.created_at - b.created_at || a.seq - b.seq).slice(0, limit),
      });
    }
    if (u.pathname === "/ai/admin/rules") {
      if (init.method === "POST") return Response.json({ added: JSON.parse(init.body).rules.length });
      return Response.json({ rules: [{ pattern: "가짜관리단", status: "active" }] });
    }
    return new Response("", { status: 404 });
  };
  return { fetcher, calls };
}

test("야간 학습: 봉인을 풀어 가게별로 세고, 후보만 올린다(시험 실행은 올리지 않음)", async () => {
  const events = [];
  for (const [i, [title, category]] of [["가짜웰빙타운 주차장", "transport"], ["가짜웰빙타운 주차장", "transport"], ["가짜 한번", "food"]].entries()) {
    const id = `req_${i}`;
    events.push({ id, created_at: 100 + i, sealed: await seal(SECRET, id, expense(title, category)) });
  }
  events.push({ id: "req_bad", created_at: 200, sealed: await seal("other-key-for-tests-only-0123456789abcdef", "req_bad", expense("x", "food")) });
  // 서버처럼 칸마다 봉인한 오답 노트(AAD: ai-feedback|user_hash|created_at|칸).
  const sealNote = (field, value) => seal(SECRET, null, value, `ai-feedback|uh_test|150|${field}`);
  const feedback = [{ seq: 1, user_hash: "uh_test", created_at: 150, ai_output: await sealNote("ai_output", { title: "가짜관리단" }),
    user_corrected_output: await sealNote("user_corrected_output", { title: "가짜관리단", category: "living" }) }];
  let asked = null;
  const runner = async (input) => { asked = JSON.parse(input); return '```json\n{"rules":[{"pattern":"가짜웰빙타운","title":"가짜웰빙타운 주차장","category":"transport","confidence":0.9},{"pattern":"카드 1234","title":"x","category":"food"}]}\n```'; };

  const dry = fakeServer(events, feedback);
  const first = await runNightly({ config, store, dryRun: true, fetcher: dry.fetcher, runner });
  assert.equal(first.ok, true);
  assert.deepEqual([first.summary.events, first.unreadable, first.summary.corrections, first.cursors.events, first.cursors.feedback], [3, 1, 1, { at: 200, id: "req_bad" }, { at: 150, seq: 1 }]);
  assert.deepEqual(asked.merchants.map((m) => m.title).sort(), ["가짜관리단", "가짜웰빙타운 주차장"], "한 번만 나온 가게는 묻지 않는다(오답 노트는 3배)");
  assert.deepEqual(first.candidates.map((c) => c.pattern), ["가짜웰빙타운"]);
  assert.equal(dry.calls.some((c) => c.method === "POST"), false);

  const live = fakeServer(events, feedback);
  const second = await runNightly({ config, store, fetcher: live.fetcher, runner });
  assert.equal(second.uploaded.added, 1);
  assert.equal(live.calls.at(-1).body.rules[0].source, "claude_nightly");
  // 적중 수: 이미 있는 규칙(가짜관리단, 오답 노트 3배)과 새 후보(가짜웰빙타운, 2번)를 함께 올린다.
  assert.deepEqual(live.calls.at(-1).body.hits.sort((a, b) => a.pattern.localeCompare(b.pattern)), [{ pattern: "가짜관리단", hits: 3 }, { pattern: "가짜웰빙타운", hits: 2 }]);
});

test("야간 학습: 키가 없으면 풀지 않고, 한쪽 목록만 꽉 차도 사이 기록을 건너뛰지 않는다", async () => {
  assert.equal((await runNightly({ config, store: { keys: {} } })).reason, "no_key");
  const events = [];
  for (let i = 0; i < NIGHTLY_LIMITS.perPage + 3; i++) events.push({ id: `req_${i}`, created_at: 10 + i, sealed: await seal(SECRET, `req_${i}`, expense("가짜가게", "food")) });
  const feedback = [{ seq: 9, created_at: 5000, user_corrected_output: { title: "가짜가게", category: "food" } }];
  const { fetcher } = fakeServer(events, feedback);
  const result = await runNightly({ config, store, dryRun: true, fetcher, runner: async () => '{"rules":[]}' });
  assert.deepEqual([result.summary.events, result.summary.corrections, result.unreadable], [events.length, 1, 0]);
});

test("야간 학습: 같은 밀리초의 기록이 페이지 경계에 걸려도 하나도 건너뛰지 않고, 다음 밤에는 다시 읽지 않는다", async () => {
  const events = [];
  for (let i = 0; i < NIGHTLY_LIMITS.perPage + 7; i++) {
    const id = `req_${String(i).padStart(4, "0")}`;
    events.push({ id, created_at: 777, sealed: await seal(SECRET, id, expense("가짜가게", "food")) });
  }
  const { fetcher } = fakeServer(events, []);
  const first = await runNightly({ config, store, dryRun: true, fetcher, runner: async () => '{"rules":[]}' });
  assert.equal(first.summary.events, events.length);
  const again = await runNightly({ config, store, cursors: first.cursors, dryRun: true, fetcher, runner: async () => '{"rules":[]}' });
  assert.equal(again.summary.events, 0);
});

test("후보 거르기·집계·운영자 호출 실패 안내", async () => {
  assert.deepEqual(cleanCandidates("not json"), []);
  const cleaned = cleanCandidates(JSON.stringify({ rules: [{ pattern: " AB ", title: "가게", category: "food", confidence: 9 }, { pattern: "ab", title: "중복", category: "food" }, { pattern: "a@b", title: "x", category: "food" }, { pattern: "가게", title: "x", category: "nope" }] }));
  assert.deepEqual(cleaned, [{ pattern: "ab", title: "가게", category: "food", confidence: 1, source: "claude_nightly" }]);
  const agg = aggregate([expense("A", "food"), expense("A", "cafe"), expense("B", "bogus")], []);
  assert.deepEqual(agg.merchants, [{ title: "A", hits: 2, categories: { food: 1, cafe: 1 } }]);
  assert.equal((await adminCall(config, { keys: {} }, "/ai/admin/stats")).reason, "no_token");
  assert.equal((await adminCall(config, store, "/ai/admin/stats", {}, async () => new Response("", { status: 404 }))).reason, "not_deployed");
  assert.equal((await adminCall(config, store, "/ai/admin/stats", {}, async () => { throw new Error("down"); })).reason, "offline");
});

test("처리 못 한 말 꼴(AIG1126A01 [29]): 뜻 못 잡음·실행 없음·음성 다시 말하기를 꼴별로 묶고, 두 번 넘는 것만 프롬프트 후보로", () => {
  const patterns = [
    { kind: "command", text: "가짜 커피 ####원 넣어", intent: "unknown", actions: [] },
    { kind: "command", text: "가짜 커피, 어제 거", intent: "record", execution: "none", actions: [] },
    { kind: "command", text: "점심 ####원", intent: "record", execution: "auto", actions: [{ action: "addExpense" }] },
    { kind: "task", text: "x" },
  ];
  const feedback = [
    { task_type: "voice_retry", ai_output: { text: "가짜 커피 사천" }, user_corrected_output: { action: "addExpense", text: "가짜커피 ####원" } },
    { task_type: "travel_mode", ai_output: { mode: "car" }, user_corrected_output: { mode: "bus" } },
  ];
  const { groups, prompts } = utterancePatterns(patterns, feedback);
  assert.deepEqual(groups.map((g) => [g.shape, g.count]), [["가짜 커피", 3]]);
  assert.deepEqual(groups[0].reasons, { intent: 1, no_action: 1, voice_retry: 1 });
  assert.equal(prompts.length, 1);
  assert.ok(prompts[0].includes("addExpense"));
  assert.equal(utteranceShape("  가짜!  커피~ 줘 "), "가짜 커피");
});
