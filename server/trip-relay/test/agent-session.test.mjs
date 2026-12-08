// AGT1208A01: 여행 계획·자유 대화만 세션(Durable Object)으로 잇는다. 값은 모두 가짜다.
import assert from "node:assert/strict";
import test from "node:test";
import { newId } from "../src/ai-core.js";
import { AGENT_LIMITS, SESSION_ID, SESSION_OPS, agentEligible, agentToolbox, attempt, sessionIdFor, withoutCoordinates } from "../src/agent-core.js";
import { commandPrompt, readCommand } from "../src/ai-gateway.js";
import { handle } from "../src/index.js";
import { FakeD1 } from "./fake-d1.mjs";
import { MemoryStorage, makeEnv } from "./fakes.mjs";

const ORIGIN = "https://relay.example.com";
const BEDROCK = { AWS_ACCESS_KEY_ID: "TESTKEYID0000000", AWS_SECRET_ACCESS_KEY: "test-secret-not-a-real-key", AWS_REGION: "ap-northeast-2" };
const randomKey = () => Buffer.from(crypto.getRandomValues(new Uint8Array(32))).toString("base64url");
const uses = (...calls) => ({ output: { message: { role: "assistant", content: calls.map(([name, input], i) => ({ toolUse: { toolUseId: `t${i}`, name, input } })) } }, stopReason: "tool_use", usage: { inputTokens: 100, outputTokens: 30 } });
const answer = (input) => uses(["bokki_reply", { intent: "plan_trip", confidence: 0.9, ...input }]);
const trip = (title) => ({ title, startDate: "2026-12-12", endDate: "2026-12-13", items: [
  { id: "a", type: "activity", title: "가짜 시장 구경", start: "2026-12-12T10:00+09:00", place: { name: "가짜 시장", address: "가짜 도시 1" } },
] });

/** 진짜 연산(SESSION_OPS)을 메모리 저장소 위에서 돌리는 가짜 DO. 알람은 걸린 시각만 적는다. */
class FakeAgentSessions {
  constructor() { this.instances = new Map(); this.requests = 0; this.down = false; }
  idFromName(name) { return { name }; }
  get(id) {
    return { fetch: async (url, init) => {
      this.requests++;
      if (this.down) return new Response("down", { status: 500 });
      if (!this.instances.has(id.name)) this.instances.set(id.name, new MemoryStorage());
      const storage = this.instances.get(id.name);
      const op = SESSION_OPS[new URL(url).pathname.slice(1)];
      return Response.json(await op(storage, JSON.parse(init.body), (time) => storage.setAlarm(time)));
    } };
  }
}

async function owner(answers, extra = {}) {
  const calls = [];
  const queue = [...answers];
  const fetcher = async (url, init = {}) => {
    calls.push({ url: String(url), body: init.body ? JSON.parse(init.body) : null });
    const next = queue.shift();
    return next === undefined || typeof next === "number" ? new Response("{}", { status: next ?? 500 }) : new Response(JSON.stringify(next), { status: 200 });
  };
  const sessions = new FakeAgentSessions();
  const made = makeEnv({ ...BEDROCK, RELAY_DB: new FakeD1(), FETCH: fetcher, AGENT_SESSION: sessions, ...extra });
  const key = randomKey();
  assert.equal((await handle(new Request(`${ORIGIN}/register`, { method: "POST", headers: { authorization: `Bearer ${key}` } }), { ...made.env, POST_LIMIT: undefined })).status, 201);
  return { env: made.env, clock: made.clock, key, calls, sessions };
}
const command = (text, reason, extra = {}) => ({ format: "bokki-ai-command", version: 1, reqId: newId("req"), text, route: { decided: "server", reason }, ...extra });
const ask = (o, body) => handle(new Request(`${ORIGIN}/ai/command`, { method: "POST", headers: { authorization: `Bearer ${o.key}`, "content-type": "application/json" }, body: JSON.stringify(body) }), o.env);
const toolNames = (call) => call.body.toolConfig.tools.map((t) => t.toolSpec.name);

test("세션으로 가는 것은 여행 계획·자유 대화뿐이고, 바인딩이 없으면 지금 길이다", () => {
  const env = { AGENT_SESSION: {} };
  assert.deepEqual(["travel", "freeform"].map((r) => agentEligible(env, r)), [true, true]);
  for (const reason of ["expense", "plan", "classify", "short_summary", "parse", "normalize", "bubble", "long_context", "cross_app", "other"]) {
    assert.equal(agentEligible(env, reason), false, reason);
  }
  assert.equal(agentEligible({}, "travel"), false);
});

test("한 요청에 기록 조회 → 도시 팩 검색 → 초안 3개 → 답이 돌고, 응답에 세션 식별자가 붙는다", async () => {
  const o = await owner([
    uses(["get_day_records", {}], ["search_city_pack", { query: "시장", city: "tokyo" }]),
    uses(["draft_schedule", { trip: trip("가안 1") }], ["draft_schedule", { trip: trip("가안 2") }], ["draft_schedule", { trip: trip("가안 3") }]),
    answer({ reply: "주말 여행을 세 가지로 정리했어요." }),
  ]);
  const response = await ask(o, command("이번 주말 여행 정리해줘", "travel"));
  assert.equal(response.status, 200);
  const body = await response.json();
  assert.match(body.session.id, SESSION_ID);
  assert.deepEqual([body.session.saved, body.session.turns, body.session.resumed], [true, 1, false]);
  assert.deepEqual(body.tools, ["get_day_records", "search_city_pack", "draft_schedule"]);
  assert.equal(body.draft.trip.title, "가안 3", "답에 초안이 없으면 마지막으로 통과한 초안을 싣는다");
  assert.equal(body.execution, "confirm");
  assert.equal(body.partial, undefined);
  assert.deepEqual(toolNames(o.calls[0]), ["bokki_reply", "get_day_records", "search_city_pack", "draft_schedule"]);
  // 도구 결과는 모델에게 돌아간다: 기록이 없으면 없다고, 초안은 몇 번째인지.
  const second = JSON.stringify(o.calls[1].body.messages);
  assert.match(second, /no_records/);
  assert.match(JSON.stringify(o.calls[2].body.messages), /"draft":3/);
  // DO에는 봉인한 값만 있다(말한 글·답한 글이 그대로 보이지 않는다).
  const stored = JSON.stringify([...o.sessions.instances.values()].map((s) => [...s.map.values()]));
  assert.equal(stored.includes("주말"), false);
  assert.equal([...o.sessions.instances.values()][0].alarm, o.clock.now + AGENT_LIMITS.idleMs);
});

test("같은 세션으로 다시 물으면 앞 대화를 이어받는다", async () => {
  const o = await owner([answer({ reply: "가짜 도시 1박 2일로 잡았어요." }), answer({ reply: "둘째 날 오후를 비웠어요." })]);
  const first = await (await ask(o, command("가짜 도시 여행 짜 줘", "travel"))).json();
  const next = await (await ask(o, command("둘째 날은 좀 여유 있게", "freeform", { sessionId: first.session.id }))).json();
  assert.equal(next.session.id, first.session.id);
  assert.deepEqual([next.session.resumed, next.session.turns, next.session.saved], [true, 2, true]);
  const messages = o.calls[1].body.messages.map((m) => m.content.map((c) => c.text).join(""));
  assert.deepEqual(messages, ["가짜 도시 여행 짜 줘", "가짜 도시 1박 2일로 잡았어요.", "둘째 날은 좀 여유 있게"]);
  assert.equal(o.sessions.instances.size, 1);
});

test("같은 요청을 두 번 보내도 세션은 하나다", async () => {
  const o = await owner([answer({ reply: "정리했어요." })]);
  const body = command("주말 여행 정리해줘", "travel");
  const first = await (await ask(o, body)).json();
  const again = await ask(o, body);
  assert.equal(again.status, 200);
  assert.deepEqual((await again.json()).session, first.session, "끝낸 답을 그대로 준다");
  assert.equal(o.sessions.instances.size, 1);
  assert.equal(o.calls.length, 1, "모델은 한 번만 부른다");
  assert.equal(await sessionIdFor("m", body.reqId), await sessionIdFor("m", body.reqId));
  assert.notEqual(await sessionIdFor("m", body.reqId), await sessionIdFor("n", body.reqId));
});

test("정형 요청은 세션을 만들지 않고 지금 길 그대로다", async () => {
  const o = await owner([answer({ reply: "적었어요.", intent: "record" })]);
  const body = await (await ask(o, command("커피 4500원", "expense"))).json();
  assert.equal(body.session, undefined);
  assert.equal(o.sessions.requests, 0);
  assert.deepEqual(toolNames(o.calls[0]), ["bokki_reply", "search_places"]);
});

test("세션 저장소가 죽어도 답은 주고, 저장하지 못한 것을 그대로 알린다", async () => {
  const o = await owner([answer({ reply: "정리했어요." })]);
  o.sessions.down = true;
  const body = await (await ask(o, command("아무 얘기나 하자", "freeform"))).json();
  assert.equal(body.reply, "정리했어요.");
  assert.deepEqual([body.session.saved, body.session.error], [false, "session_unreadable"]);
});

test("세션 식별자 모양이 틀리면 400", async () => {
  assert.equal(readCommand(command("x", "travel", { sessionId: "ses-1" })).error, "bad_session_id");
  assert.equal(readCommand(command("x", "travel")).sessionId, null);
});

test("도구 실패: 한 번만 다시 해 보고, 그래도 실패하면 사유를 남긴다", async () => {
  let tries = 0;
  const box = agentToolbox({ readDay: async () => null, searchPack: async () => { tries++; throw new Error("down"); } });
  assert.deepEqual(await box.run({ name: "search_city_pack", input: { query: "시장" } }), { error: "tool_failed" });
  assert.equal(tries, 2);
  assert.deepEqual(box.failures, [{ tool: "search_city_pack", error: "tool_failed", tries: 2 }]);
  // 두 번째에 되면 실패가 아니다.
  let flaky = 0;
  const ok = await attempt(async () => (flaky++ ? { fine: true } : { error: "busy" }));
  assert.deepEqual(ok, { value: { fine: true }, tries: 2 });
  assert.deepEqual(await box.run({ name: "nope", input: {} }), { error: "unknown_tool" });
});

test("도구 실패가 응답에 부분 결과로 실린다", async () => {
  const o = await owner([uses(["search_city_pack", { query: "" }]), answer({ reply: "장소는 찾지 못했어요." })]);
  const body = await (await ask(o, command("여행 코스 추천", "travel"))).json();
  assert.equal(body.partial, true);
  assert.deepEqual(body.toolFailures, [{ tool: "search_city_pack", error: "bad_query", tries: 2 }]);
  assert.equal(body.reply, "장소는 찾지 못했어요.");
});

test("기록 조회 도구: 좌표·주소 칸을 빼고, 초안은 3개까지", async () => {
  const day = { date: "2026-12-05", records: [{ title: "가짜 카페", latitude: 1.5, longitude: 2.5, place: { name: "가짜 카페", address: "가짜 길 1", lat: 1 } }] };
  assert.deepEqual(withoutCoordinates(day), { date: "2026-12-05", records: [{ title: "가짜 카페", place: { name: "가짜 카페" } }] });
  const asked = [];
  const box = agentToolbox({ readDay: async (date) => { asked.push(date); return day; }, searchPack: async () => ({ source: "algolia", places: [{ name: "가짜 시장", lat: 1, lng: 2 }] }) });
  const read = await box.run({ name: "get_day_records", input: { date: "2026-12-05" } });
  assert.equal(read.found, true);
  assert.equal(typeof read.records.untrusted_user_text, "string");
  assert.equal(/latitude|가짜 길/.test(read.records.untrusted_user_text), false);
  await box.run({ name: "get_day_records", input: { date: "어제" } });
  assert.deepEqual(asked, ["2026-12-05", null]);
  assert.deepEqual(await box.run({ name: "search_city_pack", input: { query: "시장" } }), { source: "algolia", places: [{ name: "가짜 시장" }] });
  for (let i = 1; i <= 3; i++) assert.deepEqual(await box.run({ name: "draft_schedule", input: { trip: trip(`가안 ${i}`) } }), { ok: true, draft: i, items: 1 });
  assert.deepEqual(await box.run({ name: "draft_schedule", input: { trip: trip("가안 4") } }), { error: "too_many_drafts" });
  assert.deepEqual(await box.run({ name: "draft_schedule", input: { trip: { title: "x" } } }), { error: "too_many_drafts" });
  assert.equal(box.drafts.length, 3);
});

test("세션 연산: 판 번호가 다르면 쓰지 않고, 만료 알람은 끝난 세션만 지운다", async () => {
  const s = new MemoryStorage();
  assert.deepEqual(await SESSION_OPS.load(s, { now: 1000 }), { sealed: null, version: 0 });
  assert.deepEqual(await SESSION_OPS.save(s, { sealed: "a", turns: 2, expiresAt: 5000, version: 0 }), { ok: true, version: 1 });
  assert.deepEqual(await SESSION_OPS.save(s, { sealed: "b", turns: 2, expiresAt: 5000, version: 0 }), { ok: false, error: "conflict" });
  assert.deepEqual(await SESSION_OPS.load(s, { now: 1000 }), { sealed: "a", version: 1, turns: 2 });
  assert.deepEqual(await SESSION_OPS.expire(s, { now: 4000 }), { gone: false, expiresAt: 5000 });
  assert.deepEqual(await SESSION_OPS.load(s, { now: 5000 }), { sealed: null, version: 1 }, "끝난 세션은 읽히지 않는다");
  assert.deepEqual(await SESSION_OPS.expire(s, { now: 5000 }), { gone: true });
  assert.equal(s.map.size, 0);
});

test("세션 안내 줄은 프롬프트 고정부에 있고 문맥보다 앞이다", () => {
  const plain = commandPrompt({ today: "2026-12-08" });
  const agent = commandPrompt({ today: "2026-12-08" }, { agent: true });
  assert.equal(plain.includes("get_day_records"), false);
  assert.ok(agent.indexOf("get_day_records") < agent.indexOf("Context (the context.* fields above):"));
});

test("기록에서 읽은 글은 검색어로 나가지 않는다(바깥 검색 제공자로 새지 않게)", async () => {
  const day = { date: "2026-12-05", memos: [{ text: "가짜 메모: 비밀 약속 장소는 가짜 골목 식당" }] };
  const sent = [];
  const box = agentToolbox({ readDay: async () => day, searchPack: async (q) => { sent.push(q.query); return { source: "algolia", places: [] }; } });
  await box.run({ name: "get_day_records", input: {} });
  assert.deepEqual(await box.run({ name: "search_city_pack", input: { query: "비밀 약속 장소는 가짜 골목" } }), { error: "query_from_records" });
  assert.deepEqual(await box.run({ name: "search_city_pack", input: { query: "도쿄 라멘" } }), { source: "algolia", places: [] });
  assert.deepEqual(sent, ["도쿄 라멘"]);
});
