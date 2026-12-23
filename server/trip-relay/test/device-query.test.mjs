// BYO1224A01: 깨우기 SQLite 전체 기간 조회(2-3 ①안) 서버 시험.
import assert from "node:assert/strict";
import test from "node:test";
import { ACCOUNT_ERASE_STEPS } from "../src/account.js";
import { handle } from "../src/index.js";
import { toolList } from "../src/mcp.js";
import { makeEnv } from "./fakes.mjs";

const BASE = "https://relay.example.com";
const randomKey = () => Buffer.from(crypto.getRandomValues(new Uint8Array(32))).toString("base64url");
const req = (path, method, body, token, extraHeaders = {}) => new Request(`${BASE}${path}`, {
  method,
  headers: {
    authorization: `Bearer ${token}`,
    "content-type": "application/json",
    ...extraHeaders,
  },
  body: body === undefined ? undefined : JSON.stringify(body),
});
const post = (path, body, token, extraHeaders) => req(path, "POST", body, token, extraHeaders);
const mcpCall = (token, name, args) => post("/mcp", {
  jsonrpc: "2.0", id: 1, method: "tools/call", params: { name, arguments: args },
}, token);
const day = (date) => ({
  date, timeZone: "Asia/Seoul", updatedAt: `${date}T12:00:00+09:00`,
  summary: { categories: [], recordedMinutes: 60, plansScheduled: 0, plansCompleted: 0 },
  records: [], memos: [],
});

async function setup() {
  const { env, clock } = makeEnv({ QUERY_WAIT_MS: "1200", QUERY_POLL_WAIT_MS: "50" });
  const master = randomKey();
  const readKey = randomKey();
  assert.equal((await handle(post("/register", {}, master), env)).status, 201);
  assert.equal((await handle(post("/pin", { pin: "123456" }, master), env)).status, 200);
  const expiresAt = new Date(clock.now + 30 * 86400_000).toISOString();
  assert.equal((await handle(post("/keys", { keys: [{ token: readKey, scope: "read", expiresAt }], pin: "123456" }, master), env)).status, 201);
  assert.equal((await handle(post("/activity", {
    format: "bokki-activity", version: 1, retentionDays: 7, days: [day("2026-12-23")],
  }, master, { "x-bokki-client": "iPhone17,1;431;summary" }), env)).status, 201);
  return { env, master, readKey };
}

test("query_device_records and get_device_query_result are readOnlyHint true", () => {
  const tools = Object.fromEntries(toolList().map((t) => [t.name, t]));
  assert.equal(tools.query_device_records.annotations.readOnlyHint, true);
  assert.equal(tools.query_device_records.annotations.destructiveHint, false);
  assert.equal(tools.get_device_query_result.annotations.readOnlyHint, true);
  assert.equal(tools.get_device_query_result.annotations.destructiveHint, false);
});

test("device query completes within wait window, wraps untrusted text, rejects coordinates, and supports erase", async () => {
  const { env, master, readKey } = await setup();

  const callPromise = handle(mcpCall(readKey, "query_device_records", {
    kind: "ledger", aggregation: "sum", from: "2026-01-01", to: "2026-03-31", limit: 50,
  }), env);

  let pending;
  for (let i = 0; i < 20; i++) {
    const res = await handle(req("/device-queries", "GET", undefined, master), env);
    if (res.status === 200) { pending = (await res.json()).queries; break; }
    await new Promise((r) => setTimeout(r, 20));
  }
  assert.equal(pending.length, 1);
  const qid = pending[0].id;
  assert.match(qid, /^dq-[0-9a-f]{16}$/);

  const bad = await handle(post("/device-queries/result", {
    id: qid, status: "completed",
    result: { kind: "ledger", aggregation: "sum", total: 1, items: [{ date: "2026-01-10", title: "가짜 카페", latitude: 37.5 }] },
  }, master), env);
  assert.equal(bad.status, 422);
  assert.equal((await bad.json()).error, "coordinates_forbidden");

  const good = await handle(post("/device-queries/result", {
    id: qid, status: "completed",
    result: {
      kind: "ledger", aggregation: "sum", from: "2026-01-01", to: "2026-03-31",
      total: 2, value: 15000, unit: "KRW",
      byMonth: { "2026-01": 5000, "2026-02": 10000 },
      byCategory: { food: 10000, cafe: 5000 },
      items: [{ date: "2026-02-01", time: "12:00", title: "가짜 식당", amountKRW: 10000 }],
    },
  }, master), env);
  assert.equal(good.status, 201);

  const response = await (await callPromise).json();
  const payload = response.result.structuredContent;
  assert.equal(payload.queryId, qid);
  assert.equal(payload.status, "completed");
  assert.equal(payload.value, 15000);
  assert.equal(payload.unit, "KRW");
  assert.deepEqual(payload.items[0].title, { untrusted_user_text: "가짜 식당" });

  assert.ok(ACCOUNT_ERASE_STEPS.includes("deviceQueries"));
  const erased = await handle(req("/account/data", "DELETE", undefined, master), env);
  assert.equal(erased.status, 200);
});

test("device query returns pending when device does not reply in time, and enforces shareLevel off", async () => {
  const { env, master, readKey } = await setup();
  env.QUERY_WAIT_MS = "0";
  const pendingRes = await (await handle(mcpCall(readKey, "query_device_records", {
    kind: "ledger", aggregation: "list", from: "2026-01-01", to: "2026-03-31",
  }), env)).json();
  const content = pendingRes.result.structuredContent;
  assert.equal(content.status, "pending");
  assert.equal(content.wokeDevice, true);

  assert.equal((await handle(post("/device-queries/result", {
    id: content.queryId, status: "locked", reason: "privacy_lock",
  }, master), env)).status, 201);
  const poll = await (await handle(mcpCall(readKey, "get_device_query_result", { queryId: content.queryId }), env)).json();
  assert.equal(poll.result.structuredContent.status, "locked");

  assert.equal((await handle(post("/activity", {
    format: "bokki-activity", version: 1, retentionDays: 7, days: [day("2026-12-23")],
  }, master, { "x-bokki-client": "iPhone17,1;431;off" }), env)).status, 201);
  const denied = await (await handle(mcpCall(readKey, "query_device_records", {
    kind: "ledger", aggregation: "sum", from: "2026-01-01", to: "2026-03-31",
  }), env)).json();
  assert.equal(denied.result.isError, true);
});
