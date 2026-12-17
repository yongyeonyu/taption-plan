// ASR1124A01: 「모든 데이터 삭제」의 서버 쪽 `DELETE /account/data`. 이 주인의 자료만 지우고, 등록·구매·체험 기록과 남의 자료는 둔다. 값은 모두 가짜다.
import assert from "node:assert/strict";
import test from "node:test";
import { ACCOUNT_ERASE_STEPS } from "../src/account.js";
import { learningUserHash } from "../src/ai-learning.js";
import { handle } from "../src/index.js";
import { FakeD1 } from "./fake-d1.mjs";
import { makeEnv } from "./fakes.mjs";

const ORIGIN = "https://relay.example.com";
const PIN = "135790";
const randomKey = () => Buffer.from(crypto.getRandomValues(new Uint8Array(32))).toString("base64url");
const req = (path, method = "GET", body, key) => new Request(`${ORIGIN}${path}`, {
  method, headers: { ...(key ? { authorization: `Bearer ${key}` } : {}), "content-type": "application/json" }, body: body === undefined ? undefined : JSON.stringify(body),
});
const send = (env, ...args) => handle(req(...args), env);

const plan = { format: "bokki-trip", version: 1, tripId: "trip-1", title: "가짜 여행", items: [{ id: "i1", type: "sight", title: "가짜 장소", start: "2026-12-02T09:00+09:00" }] };
const day = (date) => ({ date, timeZone: "Asia/Seoul", updatedAt: `${date}T12:00:00+09:00`, summary: { categories: [], recordedMinutes: 0, plansScheduled: 0, plansCompleted: 0 }, records: [], memos: [] });
const activity = { format: "bokki-activity", version: 1, retentionDays: 7, days: [day("2026-11-09"), day("2026-11-10")] };
const memo = { format: "bokki-polish", version: 1, memos: [{ id: "m1", text: "가짜 메모" }] };
const rule = { id: "u-1", type: "skip_word", match: { word: "가짜" } };
const DEVICE = "ab".repeat(32);

async function setup() {
  const db = new FakeD1();
  const { env, clock } = makeEnv({ RELAY_DB: db });
  const owner = randomKey(), other = randomKey(), writer = randomKey();
  const ids = new Map();
  for (const key of [owner, other]) assert.equal((await send(env, "/register", "POST", {}, key)).status, 201);
  assert.equal((await send(env, "/pin", "POST", { pin: PIN }, owner)).status, 200);
  assert.equal((await send(env, "/keys", "POST", { keys: [{ token: writer, scope: "write", expiresAt: null }], pin: PIN }, owner)).status, 201);
  const today = new Date(clock.now).toISOString().slice(0, 10);
  // 두 주인에게 같은 자료를 올린다.
  for (const key of [owner, other]) {
    assert.equal((await send(env, "/plan", "POST", plan, key)).status, 201);
    assert.equal((await send(env, "/activity", "POST", activity, key)).status, 201);
    assert.equal((await send(env, "/polish", "POST", memo, key)).status, 201);
    assert.equal((await send(env, "/command/result", "POST", { results: [{ id: "c1", status: "applied" }] }, key)).status, 201);
    assert.equal((await send(env, "/rules/ops", "POST", { ops: [{ op: "put", rule }] }, key)).status, 200);
    assert.equal((await send(env, "/push/token", "POST", { token: DEVICE, env: "production" }, key)).status, 200);
    assert.equal((await send(env, "/merchants/unknown", "POST", { format: "bokki-merchants", version: 1, items: [{ name: "가짜 가게", count: 1 }] }, key)).status, 201);
    const seen = new Set(db.db.prepare("SELECT owner_hash FROM device_usage_daily").all().map((row) => row.owner_hash));
    assert.equal((await send(env, "/usage/report", "POST", { format: "bokki-usage-report", version: 1, day: today, items: [{ api: "algolia_search", count: 2 }] }, key)).status, 204);
    const usage = db.db.prepare("SELECT owner_hash FROM device_usage_daily").all().map((row) => row.owner_hash).find((hash) => !seen.has(hash));
    const quota = await send(env, "/ai/quota", "GET", undefined, key);
    assert.equal(quota.status, 200, "사용자 줄(usr_)을 만든다");
    const { userId } = await quota.json();
    ids.set(key, { userId, usage });
    db.db.prepare("INSERT INTO ai_tasks (req_id, user_id, task_type, status, created_at, updated_at) VALUES (?, ?, 'command', 'done', ?, ?)").run(`req_${key.slice(0, 16)}`, userId, clock.now, clock.now);
    db.db.prepare("INSERT INTO agent_tokens (agt_id, user_id, kind, label, created_at) VALUES (?, ?, 'external', '가짜', ?)").run(`agt_${key.slice(0, 16)}`, userId, clock.now);
    const learner = await learningUserHash(userId);
    db.db.prepare("INSERT INTO ai_learning_events (id, user_hash, agt_id, source, task_type, sealed, created_at) VALUES (?, ?, 'agt_x', 'built_in_ai', 'command', '{}', ?)").run(`req_l${key.slice(0, 15)}`, learner, clock.now);
    db.db.prepare("INSERT INTO ai_feedback_logs (user_hash, task_type, ai_output, user_corrected_output, created_at) VALUES (?, 'expense', '{}', '{}', ?)").run(learner, clock.now);
  }
  db.db.prepare("UPDATE user_ai_quotas SET plan = 'pro', plan_source = 'app_store', pro_ref = 'ref-1' WHERE user_id = ?").run(ids.get(owner).userId);
  const counts = (key) => countsFor(db, ids.get(key));
  return { env, db, clock, owner, other, writer, ids, counts };
}

async function countsFor(db, { userId, usage }) {
  const learner = await learningUserHash(userId);
  const n = (sql, ...args) => db.db.prepare(sql).get(...args).n;
  return {
    tasks: n("SELECT COUNT(*) AS n FROM ai_tasks WHERE user_id = ?", userId),
    agents: n("SELECT COUNT(*) AS n FROM agent_tokens WHERE user_id = ?", userId),
    learning: n("SELECT COUNT(*) AS n FROM ai_learning_events WHERE user_hash = ?", learner),
    feedback: n("SELECT COUNT(*) AS n FROM ai_feedback_logs WHERE user_hash = ?", learner),
    usage: n("SELECT COUNT(*) AS n FROM device_usage_daily WHERE owner_hash = ?", usage),
  };
}

async function serverView(env, key) {
  const body = async (response) => (response.status === 204 ? null : response.json());
  return {
    plan: await body(await send(env, "/plan", "GET", undefined, key)),
    activity: await body(await send(env, "/activity", "GET", undefined, key)),
    polish: await body(await send(env, "/polish", "GET", undefined, key)),
    results: await body(await send(env, "/command/result", "GET", undefined, key)),
    rules: (await body(await send(env, "/rules", "GET", undefined, key))).rules.map((r) => r.id),
    keys: (await body(await send(env, "/keys", "GET", undefined, key))).keys.length,
  };
}

test("DELETE /account/data erases only this owner's server data and keeps registration, purchase and trial", async () => {
  const { env, db, owner, other, writer, ids, counts } = await setup();
  const before = await serverView(env, owner);
  assert.ok(before.plan && before.activity && before.polish && before.results);
  assert.deepEqual([before.rules, before.keys], [["u-1"], 1]);
  assert.deepEqual(await counts(owner), { tasks: 1, agents: 1, learning: 1, feedback: 1, usage: 1 });
  const otherBefore = await serverView(env, other);

  assert.equal((await send(env, "/account/data", "DELETE", undefined, writer)).status, 403, "AI 연결 키로는 못 지운다");
  assert.equal((await send(env, "/account/data", "DELETE")).status, 401);
  const response = await send(env, "/account/data", "DELETE", undefined, owner);
  assert.equal(response.status, 200);
  assert.deepEqual(await response.json(), { ok: true, erased: ACCOUNT_ERASE_STEPS });

  assert.deepEqual(await serverView(env, owner), { plan: null, activity: null, polish: null, results: null, rules: [], keys: 0 });
  assert.deepEqual(await counts(owner), { tasks: 0, agents: 0, learning: 0, feedback: 0, usage: 0 });
  assert.equal(db.db.prepare("SELECT COUNT(*) AS n FROM unknown_merchants").get().n, 1, "남의 가맹점 이름만 남는다");
  assert.equal((await send(env, "/activity", "GET", undefined, writer)).status, 401, "연결 키는 폐기된다");
  const quota = db.db.prepare("SELECT plan, plan_source, pro_ref FROM user_ai_quotas WHERE user_id = ?").get(ids.get(owner).userId);
  assert.deepEqual({ ...quota }, { plan: "pro", plan_source: "app_store", pro_ref: "ref-1" }, "구매·체험 기록은 둔다");
  const state = env.USER_STATE.instances;
  const ownerState = [...state.entries()].find(([, o]) => o.storage.map.has("registration") && !o.storage.map.has("push") && !o.storage.map.has("appUploaded"));
  assert.ok(ownerState, "등록은 남고 푸시 토큰·올린 흔적은 지운다");

  assert.deepEqual(await serverView(env, other), otherBefore, "남의 자료는 그대로");
  assert.deepEqual(await counts(other), { tasks: 1, agents: 1, learning: 1, feedback: 1, usage: 1 });

  // 같은 키로 계속 쓸 수 있고, 다시 지워도 된다.
  assert.equal((await send(env, "/activity", "POST", activity, owner)).status, 201);
  assert.equal((await send(env, "/account/data", "DELETE", undefined, owner)).status, 200);
  assert.equal((await send(env, "/activity", "GET", undefined, owner)).status, 204);
});

test("a failing step does not stop the others and is reported for a retry", async () => {
  const { env, db, owner, counts } = await setup();
  const prepare = db.prepare.bind(db);
  db.prepare = (sql) => {
    if (sql.startsWith("DELETE FROM ai_tasks")) throw new Error("down");
    return prepare(sql);
  };
  const response = await send(env, "/account/data", "DELETE", undefined, owner);
  assert.equal(response.status, 503);
  assert.deepEqual(await response.json(), { error: "partial", failed: ["ai"] });
  assert.equal((await send(env, "/plan", "GET", undefined, owner)).status, 204, "다른 칸은 지웠다");
  db.prepare = prepare;
  assert.equal((await send(env, "/account/data", "DELETE", undefined, owner)).status, 200, "다시 부르면 마저 지운다");
  assert.equal((await counts(owner)).tasks, 0);
});

// ASR1124A02(대표 결정 2026-11-24): 구매·체험 줄은 두고 시간대 칸만 비운다. 읽는 쪽은 기본 시간대로 보고, 앱이 시간대를 보내면 다시 채운다.
test("erasing keeps the purchase and trial row but blanks its time zone, and readers fall back to the default", async () => {
  const { env, db, owner, other, ids } = await setup();
  for (const key of [owner, other]) assert.equal((await send(env, "/ai/quota?tz=Europe/Paris", "GET", undefined, key)).status, 200);
  const zone = (key) => db.db.prepare("SELECT time_zone FROM user_ai_quotas WHERE user_id = ?").get(ids.get(key).userId).time_zone;
  assert.deepEqual([zone(owner), zone(other)], ["Europe/Paris", "Europe/Paris"]);
  const before = db.db.prepare("SELECT plan, plan_source, pro_ref, created_at FROM user_ai_quotas WHERE user_id = ?").get(ids.get(owner).userId);

  assert.equal((await send(env, "/account/data", "DELETE", undefined, owner)).status, 200);
  assert.equal(zone(owner), "", "시간대만 비운다");
  assert.equal(zone(other), "Europe/Paris", "남의 줄은 그대로");
  assert.deepEqual({ ...db.db.prepare("SELECT plan, plan_source, pro_ref, created_at FROM user_ai_quotas WHERE user_id = ?").get(ids.get(owner).userId) }, { ...before }, "구매·체험 기록은 그대로");

  const blank = await send(env, "/ai/quota", "GET", undefined, owner);
  assert.equal(blank.status, 200);
  const view = await blank.json();
  assert.equal(view.userId, ids.get(owner).userId, "같은 사용자 줄을 쓴다");
  assert.equal(view.timeZone, "Asia/Seoul", "빈 칸은 기본 시간대로 읽는다");
  assert.equal(zone(owner), "", "시간대 없이 읽기만 하면 비운 채로 둔다");

  assert.equal((await send(env, "/ai/quota?tz=Asia/Tokyo", "GET", undefined, owner)).status, 200);
  assert.equal(zone(owner), "Asia/Tokyo", "앱이 시간대를 보내면 다시 채운다");
});

test("공유 기록 검색은 REST와 MCP에서 같은 계정의 같은 결과만 반환한다", async () => {
  const { env, owner, writer, other } = await setup();
  const date = "2026-11-10";
  const row = { ...day(date), updatedAt: "2026-11-10T01:02:03Z", goals: [{ title: "가람 목표" }],
    moves: [{ from: "가람", to: "가상역" }], trips: [{ items: [{ title: "가람 여행" }, { title: "가람 제외", status: "skipped" }] }], memos: [{ id: "sample", text: "가람 일정" }] };
  assert.equal((await send(env, "/activity", "POST", { ...activity, days: [row] }, owner)).status, 201);
  const args = { from: date, to: date, query: "가람", kind: "memo" };
  const read = async key => (await send(env, "/activity/search", "POST", args, key)).json();
  const own = await read(writer);
  assert.equal(own.total, 1);
  assert.deepEqual(own.covered, [date]);
  assert.equal(own.updatedAt[date], row.updatedAt);
  const expanded = await (await send(env, "/activity/search", "POST", { ...args, from: "2026-11-08", kind: "all" }, writer)).json();
  assert.deepEqual(expanded.missing, ["2026-11-08"]);
  assert.deepEqual(expanded.items.map(i => i.kind).sort(), ["goal", "memo", "trip"]);
  assert.equal((await read(other)).total, 0);
  const call = { jsonrpc: "2.0", id: 1, method: "tools/call", params: { name: "search_records", arguments: args } };
  const rpc = await (await send(env, "/mcp", "POST", call, writer)).json();
  const [hit] = rpc.result.structuredContent.items;
  const usage = (await (await send(env, "/keys", "GET", undefined, owner)).json()).keys[0];
  assert.equal(usage.searchCount, 3);
  assert.ok(Number.isFinite(Date.parse(usage.searchedAt)));
  assert.equal(JSON.stringify(usage).includes(args.query), false);
  assert.equal(hit.date, own.items[0].date);
  assert.equal(hit.kind.untrusted_user_text, own.items[0].kind);
  assert.equal(hit.title.untrusted_user_text, own.items[0].title);
  assert.equal((await send(env, "/activity/search", "POST", { ...args, from: "2026-01-01" }, writer)).status, 400);
});
