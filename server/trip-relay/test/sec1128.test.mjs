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
