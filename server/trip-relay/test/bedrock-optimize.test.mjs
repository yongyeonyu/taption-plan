// BRK1208A01 1단계: 프롬프트 순서(고정부 먼저), 도구 호출 강제와 1회 재시도, 서버가 계산해 넣는 값. 값은 모두 가짜다.
import assert from "node:assert/strict";
import test from "node:test";
import { newId } from "../src/ai-core.js";
import { COMMAND_LIMITS, TOOLS, commandPrompt, computedFacts } from "../src/ai-gateway.js";
import { AGENT_TOOLS } from "../src/agent-core.js";
import { handle } from "../src/index.js";
import { FakeD1 } from "./fake-d1.mjs";
import { makeEnv } from "./fakes.mjs";

const ORIGIN = "https://relay.example.com";
const BEDROCK = { AWS_ACCESS_KEY_ID: "TESTKEYID0000000", AWS_SECRET_ACCESS_KEY: "test-secret-not-a-real-key", AWS_REGION: "ap-northeast-2" };
const randomKey = () => Buffer.from(crypto.getRandomValues(new Uint8Array(32))).toString("base64url");
const reply = (input) => ({ output: { message: { role: "assistant", content: [{ toolUse: { toolUseId: "t1", name: "bokki_reply", input: { intent: "question", confidence: 0.9, ...input } } }] } }, stopReason: "tool_use", usage: { inputTokens: 100, outputTokens: 30 } });
const plainText = (text, stopReason = "end_turn") => ({ output: { message: { role: "assistant", content: [{ text }] } }, stopReason, usage: { inputTokens: 100, outputTokens: 30 } });

async function owner(answers) {
  const calls = [];
  const queue = [...answers];
  const fetcher = async (url, init = {}) => {
    calls.push({ url: String(url), body: init.body ? JSON.parse(init.body) : null });
    const next = queue.shift();
    return next === undefined || typeof next === "number" ? new Response("{}", { status: next ?? 500 }) : new Response(JSON.stringify(next), { status: 200 });
  };
  const made = makeEnv({ ...BEDROCK, RELAY_DB: new FakeD1(), FETCH: fetcher });
  const key = randomKey();
  assert.equal((await handle(new Request(`${ORIGIN}/register`, { method: "POST", headers: { authorization: `Bearer ${key}` } }), { ...made.env, POST_LIMIT: undefined })).status, 201);
  return { env: made.env, key, calls };
}
const command = (text, extra = {}) => ({ format: "bokki-ai-command", version: 1, reqId: newId("req"), text, ...extra });
const ask = (o, body) => handle(new Request(`${ORIGIN}/ai/command`, { method: "POST", headers: { authorization: `Bearer ${o.key}`, "content-type": "application/json" }, body: JSON.stringify(body) }), o.env);
const used = async (o) => (await (await handle(new Request(`${ORIGIN}/ai/quota`, { headers: { authorization: `Bearer ${o.key}` } }), o.env)).json()).daily.used;

const MARK = "Context (the context.* fields above):";
const A = { today: "2026-12-08", recent: [{ start: "09:00", kind: "visit", placeName: "가짜 카페" }], todaySummary: { expenseKRW: 12000, incomeKRW: 3000, steps: 4000 } };
const B = { today: "2026-12-09", memos: [{ text: "가짜 메모" }] };

test("프롬프트 순서: 고정부가 앞이고 요청마다 바뀌는 것은 맨 뒤다", () => {
  const a = commandPrompt(A), b = commandPrompt(B);
  const cut = a.indexOf(MARK) + MARK.length;
  assert.ok(cut > 2000, "고정부가 충분히 길다");
  assert.equal(a.slice(0, cut), b.slice(0, cut), "문맥이 달라도 앞부분은 글자 하나까지 같다");
  assert.equal(a.slice(0, cut).includes("가짜 카페"), false);
  assert.equal(a.slice(0, cut).includes("2026-12-08"), false);
  assert.ok(a.indexOf("가짜 카페") > cut);
  assert.match(a.split("\n").at(-1), /^Server facts: \{/);
  // 세션 길도 같다: 안내 줄은 고정부에 있고 두 문맥의 앞부분이 같다.
  const sa = commandPrompt(A, { agent: true }), sb = commandPrompt(B, { agent: true });
  const scut = sa.indexOf(MARK) + MARK.length;
  assert.equal(sa.slice(0, scut), sb.slice(0, scut));
});

test("계산은 서버가: 건수·오늘 합계·기록 없음을 숫자로 넣는다", () => {
  assert.deepEqual(computedFacts(A), {
    recordsToday: 1, scheduleToday: 0, memos: 0, hasTodayData: true,
    today: { expenseKRW: 12000, incomeKRW: 3000, netKRW: -9000, steps: 4000 },
  });
  assert.deepEqual(computedFacts({ today: "2026-12-08" }), { recordsToday: 0, scheduleToday: 0, memos: 0, hasTodayData: false });
  const full = computedFacts({ recent: Array.from({ length: COMMAND_LIMITS.recent }, () => ({ start: "09:00", kind: "visit" })),
    yesterdaySummary: { categories: [{ id: "meal", title: "식사", minutes: 40 }, { id: "work", title: "일", minutes: 300 }] },
    recordResult: { kind: "ledger", aggregation: "sum", total: 7, value: 53000, unit: "KRW", items: [] } });
  assert.equal(full.recordsTodayCapped, true);
  assert.deepEqual(full.yesterday, { categoryMinutes: 340 });
  assert.deepEqual(full.found, { total: 7, value: 53000, unit: "KRW" });
  assert.equal(/[가-힣]/.test(JSON.stringify(computedFacts({ ...A, memos: [{ text: "가짜 메모" }] }))), false, "글은 담지 않는다");
  assert.match(commandPrompt({ today: "2026-12-08" }), /Server facts: \{"recordsToday":0,"scheduleToday":0,"memos":0,"hasTodayData":false\}$/);
});

/** JSON 스키마 한 덩어리: type이 있고, required는 properties 안에 있고, enum은 빈 값이 없는 글 목록이다. */
function checkSchema(schema, path) {
  assert.equal(typeof schema.type, "string", `${path} type`);
  if (schema.enum) assert.ok(schema.type === "string" && schema.enum.length > 0 && schema.enum.every((v) => typeof v === "string" && v), `${path} enum`);
  if (schema.type === "object" && schema.properties) {
    for (const name of schema.required ?? []) assert.ok(name in schema.properties, `${path}.${name} required`);
    for (const [name, child] of Object.entries(schema.properties)) checkSchema(child, `${path}.${name}`);
  }
  if (schema.type === "array") { assert.ok(schema.items, `${path} items`); checkSchema(schema.items, `${path}[]`); }
}

test("도구 호출 강제: toolConfig에 도구 스키마가 온전히 실리고 toolChoice는 any다", async () => {
  for (const tool of [...TOOLS, ...AGENT_TOOLS]) {
    assert.match(tool.name, /^[a-z_]{3,40}$/);
    assert.equal(tool.schema.type, "object");
    checkSchema(tool.schema, tool.name);
  }
  const o = await owner([reply({ reply: "네." })]);
  assert.equal((await ask(o, command("안녕"))).status, 200);
  const sent = o.calls[0].body;
  assert.deepEqual(sent.toolConfig.toolChoice, { any: {} });
  assert.deepEqual(sent.toolConfig.tools.map((t) => t.toolSpec.name), ["bokki_reply", "search_places"]);
  assert.deepEqual(sent.toolConfig.tools[0].toolSpec.inputSchema.json, TOOLS[0].schema);
  assert.equal(sent.system.length, 1);
  assert.ok(sent.system[0].text.startsWith("You are Bokki"));
});

test("도구 호출로 못 읽은 답은 한 번만 다시 받고, 두 번째에 되면 그 답을 쓴다", async () => {
  const o = await owner([plainText("{\"reply\":\"글로 온 답\"}"), reply({ reply: "다시 받은 답" })]);
  const response = await ask(o, command("오늘 어땠어?"));
  assert.equal(response.status, 200);
  assert.equal((await response.json()).reply, "다시 받은 답", "글 속 JSON을 찾아 쓰지 않는다");
  assert.equal(o.calls.length, 2);
  assert.equal(await used(o), 1);
});

test("두 번 다 못 읽으면 실패 사유를 그대로 주고, 더 부르지 않고, 횟수도 깎지 않는다", async () => {
  const o = await owner([plainText("그냥 글"), plainText("또 글", "max_tokens"), reply({ reply: "쓰이지 않는 답" })]);
  const response = await ask(o, command("오늘 어땠어?"));
  assert.equal(response.status, 502);
  assert.deepEqual(await response.json(), { error: "ai_no_reply", fallback: "on_device", reason: "truncated", retried: true });
  assert.equal(o.calls.length, 2, "재시도는 한 번뿐");
  assert.equal(await used(o), 0);
});

test("A/B 하네스: 20문항·유형 8가지·모델 4개, 문맥에 좌표가 없다", async () => {
  const { MODELS, PROMPTS } = await import("../scripts/ab-bedrock.mjs");
  assert.equal(PROMPTS.length, 20);
  assert.equal(new Set(PROMPTS.map((p) => p.type)).size, 8);
  assert.deepEqual(Object.keys(MODELS), ["nova-lite", "nova-2-lite", "haiku", "seoul"]);
  assert.equal(/"(lat|lng|latitude|longitude)"/.test(JSON.stringify(PROMPTS)), false);
  for (const p of PROMPTS) assert.ok(commandPrompt(p.context).includes("Server facts: "), p.text);
});
