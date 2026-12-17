// RQY1123A01(브리지 20261123-1805·1810·1812·1822): 오늘 전체 기록·오늘/어제 요약·기록 질문 조건·2차 왕복. 값은 모두 가짜다.
import assert from "node:assert/strict";
import test from "node:test";
import { newId } from "../src/ai-core.js";
import { COMMAND_LIMITS, commandPrompt, readCommand, readRecordResult, readSummary, shapeRecordQuery, shapeSearch } from "../src/ai-gateway.js";
import { handle } from "../src/index.js";
import { FakeD1 } from "./fake-d1.mjs";
import { makeEnv } from "./fakes.mjs";

const ORIGIN = "https://relay.example.com";
const BEDROCK = { AWS_ACCESS_KEY_ID: "TESTKEYID0000000", AWS_SECRET_ACCESS_KEY: "test-secret-not-a-real-key", AWS_REGION: "ap-northeast-2" };
const randomKey = () => Buffer.from(crypto.getRandomValues(new Uint8Array(32))).toString("base64url");
const reply = (input) => ({ output: { message: { role: "assistant", content: [{ toolUse: { toolUseId: "t1", name: "bokki_reply", input: { intent: "question", confidence: 0.9, ...input } } }] } }, stopReason: "tool_use", usage: { inputTokens: 100, outputTokens: 30 } });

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
  return { env: made.env, clock: made.clock, key, calls };
}
const command = (text, extra = {}) => ({ format: "bokki-ai-command", version: 1, reqId: newId("req"), text, ...extra });
const ask = (o, body) => handle(new Request(`${ORIGIN}/ai/command`, { method: "POST", headers: { authorization: `Bearer ${o.key}`, "content-type": "application/json" }, body: JSON.stringify(body) }), o.env);
const used = async (o) => (await (await handle(new Request(`${ORIGIN}/ai/quota`, { headers: { authorization: `Bearer ${o.key}` } }), o.env)).json()).daily.used;
const found = { kind: "activity", aggregation: "max", total: 41, value: 18234, unit: "steps", from: "2026-01-02", to: "2026-11-22", items: [{ date: "2026-10-03", title: "steps", value: 18234, latitude: 37.1 }] };

test("오늘 활동은 30개까지 받는다(예전 12개)", () => {
  assert.equal(COMMAND_LIMITS.recent, 30);
  const recent = Array.from({ length: 40 }, (_, i) => ({ start: `${String(Math.floor(i / 2)).padStart(2, "0")}:${i % 2 ? "30" : "00"}`, kind: "visit", placeName: `가짜 장소 ${i}` }));
  const parsed = readCommand(command("오늘 어디 갔어?", { context: { recent } }));
  assert.equal(parsed.context.recent.length, 30);
  assert.equal(parsed.context.recent.at(-1).placeName, "가짜 장소 39", "가장 최근 것을 남긴다");
});

test("오늘·어제 요약: 숫자와 대분류 이름만, 범위 밖·모양이 틀린 값은 버린다", () => {
  assert.deepEqual(readSummary({ steps: 8123, sleepMinutes: 2000, expenseKRW: 12000.5, incomeKRW: 3000, latitude: 37.1,
    categories: [{ id: "meal", title: "식사", minutes: 40 }, { id: "bad id!", title: "x", minutes: 10 }, { id: "rest", title: "휴식", minutes: 0 }] }),
  { steps: 8123, incomeKRW: 3000, categories: [{ id: "meal", title: "식사", minutes: 40 }] });
  assert.equal(readSummary("x"), undefined);
  const parsed = readCommand(command("어제 몇 걸음?", { context: { todaySummary: { steps: 100 }, yesterdaySummary: { steps: 9000, expenseKRW: 23000 } } }));
  assert.deepEqual([parsed.context.todaySummary, parsed.context.yesterdaySummary], [{ steps: 100 }, { steps: 9000, expenseKRW: 23000 }]);
});

test("기록 결과: 정한 칸만 옮기고, 틀린 모양은 bad_record_query", () => {
  const read = readRecordResult(found);
  assert.equal(read.value.items[0].latitude, undefined, "좌표 칸은 옮기지 않는다");
  assert.deepEqual(read.value.items[0], { date: "2026-10-03", title: "steps", value: 18234 });
  assert.equal(readRecordResult({ ...found, kind: "web" }).error, "bad_record_query");
  assert.equal(readRecordResult({ ...found, items: Array.from({ length: 11 }, () => ({ date: "2026-10-03", title: "x" })) }).error, "bad_record_query");
  assert.equal(readRecordResult({ ...found, items: [{ date: "어제", title: "x" }] }).error, "bad_record_query");
  assert.deepEqual(readRecordResult(undefined), {});
  assert.equal(readCommand(command("x", { followUp: newId("req") })).error, "bad_follow_up", "결과 없는 2차는 받지 않는다");
});

test("search.record 조건: 정한 값만, records에만 붙는다", () => {
  assert.deepEqual(shapeRecordQuery({ kind: "ledger", aggregation: "sum", relative: "this_month", categoryId: "health", metric: "nope", from: "11월" }),
    { kind: "ledger", aggregation: "sum", relative: "this_month", categoryId: "health" });
  assert.deepEqual(shapeRecordQuery({ kind: "ledger", aggregation: "x", keyword: " 커피 ", amount: 7000 }), { kind: "ledger", aggregation: "list", keyword: "커피", amount: 7000 });
  assert.equal(shapeRecordQuery({ kind: "web" }), undefined);
  assert.deepEqual(shapeSearch({ scope: "records", query: "걸음", record: { kind: "activity", metric: "steps", aggregation: "max" } }),
    { scope: "records", query: "걸음", record: { kind: "activity", metric: "steps", aggregation: "max" } });
  assert.equal(shapeSearch({ scope: "places", query: "카페", record: { kind: "activity", aggregation: "max" } }).record, undefined);
});

test("프롬프트: 오늘 기록이 있으면 없다고 하지 말고, recordResult 안의 값만으로 답하라고 지시한다", () => {
  const system = commandPrompt({ recentNote: true });
  assert.match(system, /since midnight \(up to 30/);
  assert.match(system, /Never say there is no record when recent or a summary has data/);
  assert.match(system, /answer in one or two sentences using only its numbers/);
  assert.match(system, /never limit the period yourself/);
});

test("/ai/command 2차 왕복: 쿼터는 1회만, 같은 1차로 두 번은 409, 남의·오래된 1차는 못 쓴다", async () => {
  const o = await owner([
    reply({ reply: "찾아볼게요.", intent: "search", search: { scope: "records", query: "걸음", record: { kind: "activity", metric: "steps", aggregation: "max" } } }),
    reply({ reply: "가장 많이 걸은 날은 10월 3일, 18,234걸음이에요." }),
  ]);
  const first = command("내가 가장 많이 걸은 날 언제야?");
  const one = await (await ask(o, first)).json();
  assert.deepEqual(one.search.record, { kind: "activity", metric: "steps", aggregation: "max" });
  assert.equal(await used(o), 1);

  const second = command(first.text, { followUp: first.reqId, context: { recordResult: found } });
  const two = await ask(o, second);
  assert.equal(two.status, 200);
  assert.match((await two.json()).reply, /18,234걸음/);
  assert.equal(await used(o), 1, "2차는 쿼터를 깎지 않는다");
  const system = o.calls.at(-1).body.system[0].text;
  assert.match(system, /"recordResult":\{"kind":"activity"/);
  assert.equal(system.includes("37.1"), false, "좌표는 AI로 가지 않는다");

  const again = await ask(o, command(first.text, { followUp: first.reqId, context: { recordResult: found } }));
  assert.equal(again.status, 409, "같은 1차로 2차는 한 번만");
  assert.equal((await again.json()).error, "follow_up_unavailable");
  const unknown = await ask(o, command(first.text, { followUp: newId("req"), context: { recordResult: found } }));
  assert.equal(unknown.status, 409);
  const bad = await ask(o, command(first.text, { context: { recordResult: { ...found, kind: "web" } } }));
  assert.equal(bad.status, 422);
  assert.equal((await bad.json()).error, "bad_record_query");
});

test("/ai/command 2차 왕복: 상류가 실패하면 1차를 되살려 다시 2차를 보낼 수 있다, 10분 지나면 못 쓴다", async () => {
  const o = await owner([reply({ reply: "찾아볼게요.", intent: "search", search: { scope: "records", query: "천안" } }), 500, reply({ reply: "10월 3일에 다녀왔어요." })]);
  const first = command("천안 언제 갔지?");
  assert.equal((await ask(o, first)).status, 200);
  const failed = await ask(o, command(first.text, { followUp: first.reqId, context: { recordResult: found } }));
  assert.equal(failed.status, 502);
  const retried = await ask(o, command(first.text, { followUp: first.reqId, context: { recordResult: found } }));
  assert.equal(retried.status, 200, "실패한 2차는 1차를 다시 쓸 수 있게 돌려놓는다");
  assert.equal(await used(o), 1);

  const o2 = await owner([reply({ reply: "찾아볼게요.", intent: "search", search: { scope: "records", query: "천안" } })]);
  const old = command("천안 언제 갔지?");
  assert.equal((await ask(o2, old)).status, 200);
  o2.clock.now += 11 * 60_000;
  assert.equal((await ask(o2, command(old.text, { followUp: old.reqId, context: { recordResult: found } }))).status, 409);
});

test("모델이 검색 요청을 생략해도 방문일과 재질문은 기기 조회로 보낸다", async () => {
  const { shapeResult } = await import("../src/ai-gateway.js");
  for (const question of ["나 가람에 언제 갔어", "나 가람에 언제 갔냐고"]) {
    const result = shapeResult({ reply: "기록이 없습니다." }, undefined, question);
    assert.equal(result.search.scope, "records");
    assert.equal(result.search.record.keyword, "가람");
  }
});
