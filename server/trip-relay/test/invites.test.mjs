import assert from "node:assert/strict";
import test from "node:test";
import { handle } from "../src/index.js";
import { randomToken, sha256Hex } from "../src/crypto.js";
import { ensureUser } from "../src/ai-core.js";
import { makeRealtimeEnv } from "./fakes.mjs";
import { FakeD1 } from "./fake-d1.mjs";

async function setup(scope = "read") {
  const db = new FakeD1();
  const { env, clock, rooms } = makeRealtimeEnv({ RELAY_DB: db });
  const master = randomToken(), token = randomToken();
  const call = (path, key, body, headers = {}, method = body ? "POST" : "GET") => handle(new Request("https://relay.example" + path, {
    method, headers: { "content-type": "application/json", ...(key ? { authorization: "Bearer " + key } : {}), ...headers },
    body: body ? JSON.stringify(body) : undefined,
  }), env);
  assert.equal((await call("/register", master, {})).status, 201);
  await ensureUser(db, await sha256Hex(master), clock.now, null);
  db.db.exec("UPDATE user_ai_quotas SET beta_access=1");
  const pin = "135790";
  assert.equal((await call("/pin", master, { pin })).status, 200);
  assert.equal((await call("/keys", master, { pin, keys: [{ token, scope, expiresAt: null }] })).status, 201);
  const invite = async () => {
    const response = await call("/invites", master, { token });
    assert.equal(response.status, 201);
    return "/invite/" + (await response.json()).code;
  };
  const accept = path => call(path, null, {}, { "x-plan-invite": "accept" });
  return { master, token, clock, call, invite, accept, db, rooms };
}

test("초대는 주인만 발급, 미리보기 비공개, 동시 교환 1회, 읽기 권한 유지", async () => {
  const { master, token, call, invite, accept, db } = await setup();
  assert.equal((await call("/invites", token, { token })).status, 403);
  assert.equal((await call("/invites", master, { token: master })).status, 403);
  const path = await invite();
  assert.ok(!JSON.stringify(db.rows()).includes(token));
  assert.ok(!(await (await call(path)).text()).includes(token));
  assert.equal((await call(path, null, {})).status, 400);
  const responses = await Promise.all([accept(path), accept(path)]);
  assert.deepEqual(responses.map(r => r.status).sort(), [200, 410]);
  const key = await responses.find(r => r.ok).json();
  assert.ok(key.token === token);
  assert.equal(key.scope, "read");
  assert.ok((await (await call("/actions", token)).json()).actions.length > 20);
  assert.equal((await call("/command", token, {})).status, 403);
});

test("초대 만료와 회수", async () => {
  const { master, token, call, clock, invite, accept } = await setup();
  const old = await invite();
  clock.now += 601000;
  assert.equal((await accept(old)).status, 410);
  const path = await invite();
  const { keyId } = await (await call("/actions", token)).json();
  assert.equal((await call("/keys?id=" + keyId, master, null, {}, "DELETE")).status, 204);
  assert.equal((await accept(path)).status, 410);
  assert.equal((await call("/events", token)).status, 401);
});

test("앱 결과 저장 뒤 변경만 순서대로 전달, 본문 제외, 커서 오류와 304", async () => {
  const { master, token, call } = await setup();
  for (let i = 0; i < 3; i++) {
    const result = await call("/command/result", master, { results: [{ id: crypto.randomUUID(), status: "rejected", reason: "private" }] });
    assert.equal(result.status, 201);
  }
  const first = await (await call("/events?limit=2", token)).json();
  assert.deepEqual(first.events.map(e => e.seq), [1,2]);
  assert.ok(first.has_more && first.next_cursor === 2 && first.last_seq === 3);
  assert.ok(!JSON.stringify(first).includes("private"));
  const next = await (await call("/events?after_seq=2", token)).json();
  assert.equal(next.events[0].seq, 3);
  assert.equal((await call("/events?after_seq=4", token)).status, 409);
  const path = "/events?after_seq=3";
  const tag = (await call(path, token)).headers.get("etag");
  assert.equal((await call(path, token, null, { "if-none-match": tag })).status, 304);
});

test("쓰기 초대에서 MCP 명령, 기기 소켓 신호, 실행 결과, 변경 조회까지", async () => {
  const { master, call, invite, accept, rooms } = await setup("write");
  const key = await (await accept(await invite())).json();
  const rpc = (name, args) => call("/mcp", key.token, { jsonrpc: "2.0", id: 1, method: "tools/call", params: { name, arguments: args } });
  assert.ok((await call("/rt/ws", master, null, { upgrade: "websocket" })).ok);
  const ws = rooms.pairs[0][1];
  const id = crypto.randomUUID();
  const response = await (await rpc("add_memo", { id, text: "시험" })).json();
  assert.ok(!response.result.isError);
  assert.ok(ws.sent.some(e => e.type === "cmd" && e.id === id));
  const queued = await (await call("/command", master)).json();
  assert.equal(queued.commands[0].keyId, key.keyId);
  assert.equal((await call("/command/result", master, { results: [{ id, status: "applied" }] })).status, 201);
  assert.match(JSON.stringify(await (await rpc("list_changes", { after_seq: 0 })).json()), /next_cursor/);
  assert.match(JSON.stringify(await (await rpc("get_command_results", {})).json()), /applied/);
});
