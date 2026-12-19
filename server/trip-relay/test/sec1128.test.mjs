// SEC1128A01~: 처리한 명령 id 재사용(S1)·맡지 않은 일 끝내기(S9)·푸시 몫 돌려놓기(S11)·/ai/command 예외 뒤 잠금(S6). 키·값은 모두 가짜다.
import assert from "node:assert/strict";
import test from "node:test";
import { newId } from "../src/ai-core.js";
import { handle } from "../src/index.js";
import { LIMITS, userState } from "../src/state.js";
import { FakeD1 } from "./fake-d1.mjs";
import { makeEnv } from "./fakes.mjs";

const ORIGIN = "https://relay.example.com";
const randomKey = () => Buffer.from(crypto.getRandomValues(new Uint8Array(32))).toString("base64url");
const PIN = "135790";
const send = (env, path, method = "GET", body, key) => handle(new Request(`${ORIGIN}${path}`, {
  method,
  headers: { ...(key ? { authorization: `Bearer ${key}` } : {}), "content-type": "application/json" },
  body: body === undefined ? undefined : JSON.stringify(body),
}), env);

async function setup() {
  const { env, clock } = makeEnv();
  const master = randomKey();
  assert.equal((await send(env, "/register", "POST", {}, master)).status, 201);
  assert.equal((await send(env, "/pin", "POST", { pin: PIN }, master)).status < 300, true);
  const writer = async () => {
    const token = randomKey();
    assert.equal((await send(env, "/keys", "POST", { keys: [{ token, scope: "write", expiresAt: null }], pin: PIN }, master)).status, 201);
    return token;
  };
  return { env, clock, master, writer };
}

const memo = (id) => ({ format: "bokki-command", version: 1, id, action: "addMemo", text: "가짜 메모" });

test("SEC1128A02: 앱이 처리해 지운 명령 id를 다시 쓰면 409 id_used, 대기 중 교체와 전부 지우기 뒤는 받는다", async () => {
  const { env, master, writer } = await setup();
  const ai = await writer();
  assert.equal((await send(env, "/command", "POST", memo("m1"), ai)).status, 201);
  assert.equal((await send(env, "/command", "POST", memo("m1"), ai)).status, 201, "대기 중이면 교체");
  assert.equal((await send(env, "/command?ids=m1", "DELETE", undefined, master)).status, 204);
  const again = await send(env, "/command", "POST", memo("m1"), ai);
  assert.deepEqual([again.status, (await again.json()).error], [409, "id_used"]);
  assert.equal((await send(env, "/command", "GET", undefined, master)).status, 204, "큐에 들어가지 않는다");
  assert.equal((await send(env, "/command", "POST", memo("m2"), ai)).status, 201);
  assert.equal((await send(env, "/command", "DELETE", undefined, master)).status, 204);
  assert.equal((await send(env, "/command", "POST", memo("m2"), ai)).status, 201, "전부 지우기는 처리한 것이 아니다");
});

test("SEC1128A02: 기억하는 id는 usedCommandIds개까지만", async () => {
  const { env } = makeEnv();
  const state = userState(env, "ids");
  const keep = LIMITS.usedCommandIds;
  const now = Date.parse("2026-11-28T00:00:00Z");
  for (let i = 0; i <= keep; i++) {
    await state.call("enqueue", { tag: `t${i}`, keyId: "k", source: "rest", sealed: "x", now: now + i * 86_400_000 });
    await state.call("removeQueue", { tags: [`t${i}`] });
  }
  const later = now + (keep + 2) * 86_400_000;
  assert.equal((await state.call("enqueue", { tag: "t0", keyId: "k", source: "rest", sealed: "x", now: later })).ok, true, "가장 오래된 것은 잊는다");
  assert.equal((await state.call("enqueue", { tag: `t${keep}`, keyId: "k", source: "rest", sealed: "x", now: later })).error, "id_used");
});

const TASK = "A1B2C3D4-E5F6-4789-9ABC-DEF012345678";

test("SEC1128A03: 맡지 않은 연결은 일을 끝내지 못한다. 시간이 지나 돌아간 일은 전에 맡은 연결만 늦게 끝낼 수 있다", async () => {
  const { env, clock, master, writer } = await setup();
  const ai = await writer(), other = await writer();
  assert.equal((await send(env, "/tasks", "POST", { format: "bokki-tasks", version: 1, tasks: [{ id: TASK, kind: "other", text: "가짜 일" }] }, master)).status, 201);
  const done = (key) => send(env, "/tasks/result", "POST", { id: TASK, status: "done", result: "ok" }, key);
  const unclaimed = await done(ai);
  assert.deepEqual([unclaimed.status, (await unclaimed.json()).error], [409, "not_claimer"], "대기 중인 일");
  assert.equal((await send(env, "/tasks/claim", "POST", undefined, ai)).status, 200);
  assert.equal((await done(other)).status, 409);
  clock.now += LIMITS.taskClaimMs + 1000;
  assert.equal((await done(other)).status, 409, "돌아간 일도 남은 못 끝낸다");
  assert.equal((await done(ai)).status, 200, "늦은 결과");
});

test("SEC1128A04: 보내지 못한 푸시는 하루 몫과 간격을 돌려놓는다", async () => {
  const { env } = makeEnv();
  const state = userState(env, "push");
  const now = Date.parse("2026-11-28T00:00:00Z");
  await state.call("pushSet", { sealed: "x", sandbox: true, now });
  const first = await state.call("pushGate", { kind: "cmd", visible: false, now });
  assert.equal(first.ok, true);
  assert.equal((await state.call("pushGate", { kind: "cmd", visible: false, now: now + 1 })).error, "too_soon");
  await state.call("pushRefund", { kind: "cmd", visible: false, previous: first.previous, at: now });
  assert.equal((await state.call("pushGate", { kind: "cmd", visible: false, now: now + 1 })).ok, true);
  for (let i = 0; i < LIMITS.pushVisiblePerDay; i++) await state.call("pushGate", { kind: "q", visible: true, now });
  assert.equal((await state.call("pushGate", { kind: "q", visible: true, now })).error, "daily_push_limit");
  await state.call("pushRefund", { kind: "q", visible: true, previous: 0, at: now });
  assert.equal((await state.call("pushGate", { kind: "q", visible: true, now })).ok, true);
});

test("SEC1128A05: /ai/command가 답을 만들다 예외가 나면 503 + on_device, 같은 reqId를 바로 다시 보내면 처리한다", async () => {
  const db = new FakeD1();
  const answer = { output: { message: { role: "assistant", content: [{ toolUse: { toolUseId: "t1", name: "bokki_reply", input: { reply: "네", intent: "question", confidence: 0.9 } } }] } }, stopReason: "tool_use", usage: { inputTokens: 1, outputTokens: 1 } };
  const { env } = makeEnv({
    AWS_ACCESS_KEY_ID: "TESTKEYID0000000", AWS_SECRET_ACCESS_KEY: "test-secret-not-a-real-key", AWS_REGION: "ap-northeast-2",
    RELAY_DB: db, FETCH: async () => new Response(JSON.stringify(answer), { status: 200 }),
  });
  const master = randomKey();
  assert.equal((await send(env, "/register", "POST", {}, master)).status, 201);
  const body = { format: "bokki-ai-command", version: 1, reqId: newId("req"), text: "오늘 뭐 했지" };
  const prepare = db.prepare.bind(db);
  let broken = true;
  db.prepare = (sql) => {
    if (broken && /UPDATE user_ai_quotas/.test(sql)) { broken = false; throw new Error("d1 down"); }
    return prepare(sql);
  };
  const failed = await send(env, "/ai/command", "POST", body, master);
  assert.deepEqual([failed.status, (await failed.json()).fallback], [503, "on_device"]);
  assert.equal((await send(env, "/ai/command", "POST", body, master)).status, 200);
});

test("CID1219A01: 앱 조회 뒤 승인·결과 대기 중 같은 ID로 본문 교체 금지", async () => {
  const { env, master, writer, clock } = await setup();
  const ai = await writer();
  const post = (text) => send(env, "/command", "POST", { ...memo("pending"), text }, ai);
  const read = async () => (await (await send(env, "/command", "GET", undefined, master)).json()).commands;
  assert.equal((await post("첫 요청")).status, 201);
  assert.equal((await post("조회 전")).status, 201);
  const original = await read();
  assert.equal(original[0].text, "조회 전");
  const duplicate = await post("조회 후");
  assert.deepEqual([duplicate.status, (await duplicate.json()).error], [409, "id_used"]);
  assert.deepEqual(await read(), original);
  assert.equal((await send(env, "/command", "POST", memo("fresh"), ai)).status, 201);
  assert.equal((await send(env, "/command?ids=pending", "DELETE", undefined, master)).status, 204);
  assert.deepEqual((await read()).map((row) => row.id), ["fresh"]);
  clock.now += 8 * 86400_000;
  assert.equal((await send(env, "/command", "GET", undefined, master)).status, 204);
  const expired = await send(env, "/command", "POST", memo("fresh"), ai);
  assert.equal(expired.status, 409);
});

test("CID1219A01: 조회와 교체가 겹쳐도 앱이 받은 내용이 유지된다", async () => {
  const { env } = makeEnv();
  const state = userState(env, "overlap");
  const now = Date.now();
  const post = (sealed, keyId = "one") => state.call("enqueue", { tag: "change", keyId, source: "rest", sealed, now });
  await post("initial");
  const [read, write] = await Promise.all([state.call("listQueue", { now }), post("updated")]);
  assert.equal(read.commands[0].sealed, write.ok ? "updated" : "initial");
  assert.deepEqual((await state.call("listQueue", { now })).commands, read.commands);
  assert.equal((await post("third", "two")).error, "id_conflict");
  await state.call("removeQueue", { tags: null });
  assert.equal((await post("reset")).ok, true);
});

test("CID1219A01: 조회한 말풍선이 큐에서 밀려도 같은 ID로 바꾸지 않는다", async () => {
  const { env } = makeEnv();
  const state = userState(env, "bubble-retirement");
  const start = Date.now();
  const post = (tag, now) => state.call("enqueue", { tag, keyId: "one", source: "rest", sealed: "sample", now, bubble: true });
  await post("first", start);
  await state.call("listQueue", { now: start });
  const later = start + 86400_000;
  for (let i = 0; i < LIMITS.bubbleQueue; i++) {
    assert.equal((await post("bubble-" + i, later + i)).ok, true);
  }
  const now = later + 86400_000;
  const { commands } = await state.call("listQueue", { now });
  assert.equal(commands.some((row) => row.tag === "first"), false);
  assert.equal((await post("first", now)).error, "id_used");
});
