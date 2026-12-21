// AIX1114A01 P3: 규칙 저장소. 기한 없이 두고, 바뀔 때마다 버전이 오르고, 앱과 서버가 같은 버전을 본다.
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import { handle } from "../src/index.js";
import { RULE_TYPES, cleanRule, patternRisk, safePattern } from "../src/rules.js";
import { LIMITS } from "../src/state.js";
import { makeEnv } from "./fakes.mjs";

const fixtures = JSON.parse(readFileSync(new URL("./fixtures/rules.json", import.meta.url), "utf8"));
const ORIGIN = "https://relay.example.com";
const PIN = "135790";
const randomKey = () => Buffer.from(crypto.getRandomValues(new Uint8Array(32))).toString("base64url");
const req = (path, method = "GET", body, key) => new Request(`${ORIGIN}${path}`, {
  method, headers: { ...(key ? { authorization: `Bearer ${key}` } : {}), "content-type": "application/json" }, body: body === undefined ? undefined : JSON.stringify(body),
});
const send = (env, ...args) => handle(req(...args), env);
const mcp = (env, key, name, args = {}) => send(env, "/mcp", "POST", { jsonrpc: "2.0", id: 1, method: "tools/call", params: { name, arguments: args } }, key);

async function setup() {
  const { env } = makeEnv();
  const master = randomKey(), writer = randomKey(), reader = randomKey(), secondWriter = randomKey();
  assert.equal((await send(env, "/register", "POST", {}, master)).status, 201);
  assert.equal((await send(env, "/pin", "POST", { pin: PIN }, master)).status, 200);
  assert.equal((await send(env, "/keys", "POST", { keys: [{ token: writer, scope: "write", expiresAt: null }, { token: reader, scope: "read", expiresAt: null }, { token: secondWriter, scope: "write", expiresAt: null }], pin: PIN }, master)).status, 201);
  return { env, master, writer, reader, secondWriter };
}
const cafe = { type: "merchant_category", match: { contains: ["빵집"] }, result: { category: "cafe" } };

test("rule shapes: the shared fixtures (the app's evaluator reads the same file)", () => {
  assert.deepEqual([...new Set(fixtures.valid.map((r) => r.type))].sort(), Object.keys(RULE_TYPES).sort(), "every rule type has a valid example");
  for (const rule of fixtures.valid) assert.ok(cleanRule(rule), JSON.stringify(rule));
  for (const { why, rule } of fixtures.invalid) assert.equal(cleanRule(rule), null, why);
  assert.deepEqual(cleanRule({ ...cafe, extra: 1, match: { ...cafe.match, junk: true } }), { type: "merchant_category", appliesTo: 1, match: { contains: ["빵집"] }, result: { category: "cafe" } }, "unknown fields are dropped");
  assert.equal(safePattern("(?<amount>[\\d,]+)원"), true);
  assert.equal(safePattern("x".repeat(301)), false);
  // SEC1124A01: 몇 겹으로 감싸도, `|`로 겹쳐도 지수 시간 정규식은 받지 않는다.
  for (const bad of ["(a+)+", "((a+))+", "(a|aa)+$", "(?<merchant>(\\S+ ?)+) (?<amount>[0-9,]+)원", "(\\d+,?)+원", "(?:(?:x*)y)*", "(a+){2,}"]) {
    assert.equal(safePattern(bad), false, bad);
  }
  for (const good of ["(?<amount>[\\d,]+)원", "삼성\\d{4}승인 (?<merchant>.+?) (?<amount>[\\d,]+)원", "(?:원|won)", "[+*]+(?<amount>\\d+)", "(체크|신용) (?<amount>[\\d,]+)원", "(a+)?b", "\\(a+\\)+"]) {
    assert.equal(safePattern(good), true, good);
  }
});

// S4: 앱(LedgerRegexGuard)과 같은 견본. 정상 규칙은 통과하고, 위험한 꼴은 까닭까지 같다.
test("payment regex guard: shared fixture with the app, ICU-only syntax and polynomial repeats", () => {
  const guard = JSON.parse(readFileSync(new URL("./fixtures/regex-guard.json", import.meta.url), "utf8"));
  for (const good of guard.good) assert.equal(patternRisk(good), null, good);
  for (const { pattern, why } of guard.bad) assert.equal(patternRisk(pattern), why, pattern);
  for (const rule of fixtures.valid.filter((r) => r.type === "payment_text")) assert.equal(safePattern(rule.match.pattern), true, rule.match.pattern);
  // 규칙 저장소(rules 동기화)로도 같은 검사를 거친다.
  const payment = (pattern) => ({ type: "payment_text", match: { pattern, sample: "가게 1,000원 승인" }, result: { kind: "expense" } });
  assert.ok(cleanRule(payment("(?<merchant>.+) (?<amount>[\\d,]+)원 승인")));
  for (const { pattern } of guard.bad) assert.equal(cleanRule(payment(pattern)), null, pattern);
});

test("rules: AI saves, version rises, 304 when unchanged, bodies are not readable in storage", async () => {
  const { env, master, writer, reader } = await setup();
  const empty = await (await send(env, "/rules", "GET", undefined, reader)).json();
  assert.deepEqual([empty.format, empty.version, empty.rules], ["bokki-rules", 0, []]);
  assert.equal((await send(env, "/rules", "POST", { rules: [cafe] }, reader)).status, 403, "a read key cannot save");
  assert.equal((await send(env, "/rules", "POST", { rules: [{ type: "own_account", match: { name: "110123456789" } }] }, writer)).status, 422);
  const saved = await (await send(env, "/rules", "POST", { rules: [cafe, { ...fixtures.valid[0], taskId: "task-1" }] }, writer)).json();
  assert.equal(saved.version, 1);
  assert.equal(saved.ids.length, 2);
  const listed = await (await send(env, "/rules", "GET", undefined, master)).json();
  assert.deepEqual(listed.rules.map((r) => [r.type, r.enabled, r.source.by, r.source.taskId]), [["merchant_category", true, "ai", undefined], ["payment_text", true, "ai", "task-1"]]);
  assert.equal((await send(env, "/rules?since=1", "GET", undefined, master)).status, 304);
  assert.equal((await send(env, "/rules?since=0", "GET", undefined, master)).status, 200);
  const dump = JSON.stringify([...env.USER_STATE.instances.values()].map((i) => [...i.storage.map.entries()]));
  assert.equal(dump.includes("빵집"), false, "rule bodies are sealed");
});

test("rules: the user's edits win — disable survives a re-save, a deleted id is refused, AI cannot touch user rules", async () => {
  const { env, master, writer } = await setup();
  const { ids: [id] } = await (await send(env, "/rules", "POST", { rules: [cafe] }, writer)).json();
  const off = await (await send(env, "/rules/ops", "POST", { baseVersion: 1, ops: [{ op: "disable", id }] }, master)).json();
  assert.deepEqual([off.version, off.stale], [2, false]);
  await send(env, "/rules", "POST", { rules: [{ ...cafe, id }] }, writer);
  let listed = await (await send(env, "/rules", "GET", undefined, master)).json();
  assert.deepEqual(listed.rules.map((r) => r.enabled), [false], "still off after the AI saved it again");
  assert.equal((await send(env, "/rules/ops", "POST", { ops: [{ op: "enable", id }] }, writer)).status, 403, "ops are the app's");
  const gone = await (await send(env, "/rules/ops", "POST", { baseVersion: 1, ops: [{ op: "delete", id }] }, master)).json();
  assert.equal(gone.stale, true, "the app was behind and should fetch again");
  const again = await (await send(env, "/rules", "POST", { rules: [{ ...cafe, id }] }, writer)).json();
  assert.deepEqual([again.ids, again.refused], [[], [id]]);
  // 사용자가 만든 규칙.
  const mine = await (await send(env, "/rules/ops", "POST", { ops: [{ op: "put", rule: { id: "u-1", type: "skip_word", match: { word: "광고" } } }] }, master)).json();
  assert.ok(mine.ok);
  assert.equal((await (await send(env, "/rules?ids=u-1", "DELETE", undefined, writer)).json()).removed, 0, "an AI cannot delete a user rule");
  const overwrite = await (await send(env, "/rules", "POST", { rules: [{ id: "u-1", type: "skip_word", match: { word: "이벤트" } }] }, writer)).json();
  assert.deepEqual(overwrite.refused, ["u-1"]);
  listed = await (await send(env, "/rules", "GET", undefined, master)).json();
  assert.deepEqual(listed.rules.map((r) => [r.id, r.source.by, r.match.word]), [["u-1", "user", "광고"]]);
});

test("rules strictVersion: parallel operations with the same base commit only once", async () => {
  const { env, master } = await setup();
  const put = (id) => ({ op: "put", rule: { id, type: "skip_word", match: { word: "가짜 단어" } } });
  const missingVersion = await send(env, "/rules/ops", "POST", { strictVersion: true, ops: [put("missing")] }, master);
  assert.equal(missingVersion.status, 422);
  const replies = await Promise.all(["strict-a", "strict-b"].map((id) => send(env, "/rules/ops", "POST", { strictVersion: true, baseVersion: 0, ops: [put(id)] }, master)));
  assert.deepEqual(replies.map((reply) => reply.status).sort(), [200, 409]);
  assert.deepEqual(await replies.find((reply) => reply.status === 409).json(), { error: "stale_version", version: 1 });
  const listed = await (await send(env, "/rules", "GET", undefined, master)).json();
  assert.equal(listed.rules.length, 1);
  assert.equal(listed.version, 1);
  const retried = await send(env, "/rules/ops", "POST", { strictVersion: true, baseVersion: listed.version, ops: [put("strict-retry")] }, master);
  assert.deepEqual(await retried.json(), { ok: true, version: 2, stale: false });
  const legacy = await send(env, "/rules/ops", "POST", { baseVersion: 0, ops: [put("legacy")] }, master);
  assert.deepEqual(await legacy.json(), { ok: true, version: 3, stale: true });
});

test("rules ops: exceeding the rule cap leaves earlier operations and version untouched", async () => {
  const { env, master } = await setup();
  const put = (id) => ({ op: "put", rule: { id, type: "skip_word", match: { word: "가짜 단어" } } });
  const existing = Array.from({ length: LIMITS.rules - 1 }, (_, i) => put(`seed-${i}`));
  let version = 0;
  for (let offset = 0; offset < existing.length; offset += 50) {
    const response = await send(env, "/rules/ops", "POST", { strictVersion: true, baseVersion: version, ops: existing.slice(offset, offset + 50) }, master);
    assert.equal(response.status, 200);
    version = (await response.json()).version;
  }
  const refused = await send(env, "/rules/ops", "POST", {
    baseVersion: version, strictVersion: true,
    ops: [{ op: "disable", id: "seed-0" }, put("new-a"), put("new-b")],
  }, master);
  assert.equal(refused.status, 409);
  assert.deepEqual(await refused.json(), { error: "too_many_rules" });
  const listed = await (await send(env, "/rules", "GET", undefined, master)).json();
  assert.equal(listed.version, version);
  assert.equal(listed.rules.length, LIMITS.rules - 1);
  assert.equal(listed.rules.find((rule) => rule.id === "seed-0").enabled, true);
  assert.ok(!listed.rules.some((rule) => rule.id.startsWith("new-")));
  const fits = await send(env, "/rules/ops", "POST", { strictVersion: true, baseVersion: version, ops: [{ op: "delete", id: "seed-0" }, put("new-a"), put("new-b")] }, master);
  assert.equal(fits.status, 200);
  const final = await (await send(env, "/rules", "GET", undefined, master)).json();
  assert.equal(final.rules.length, LIMITS.rules);
  assert.equal(final.version, version + 1);
});

test("rules: another writer cannot replace, delete or toggle an AI-owned rule", async () => {
  const { env, master, writer, secondWriter } = await setup();
  const { ids: [id] } = await (await send(env, "/rules", "POST", { rules: [cafe] }, writer)).json();
  const overwrite = await (await send(env, "/rules", "POST", { rules: [{ ...cafe, id }] }, secondWriter)).json();
  assert.deepEqual(overwrite.refused, [id]);
  const removed = await (await send(env, `/rules?ids=${id}`, "DELETE", undefined, secondWriter)).json();
  assert.equal(removed.removed, 0);
  const toggled = await (await mcp(env, secondWriter, "set_rule_enabled", { id, enabled: false })).json();
  assert.equal(toggled.result.isError ?? false, true);
  const listed = await (await send(env, "/rules", "GET", undefined, master)).json();
  assert.ok(listed.rules[0].enabled);
  assert.equal((await (await send(env, `/rules?ids=${id}`, "DELETE", undefined, writer)).json()).removed, 1);
});

test("rules: the app acks the version it applied and what it skipped; MCP tools", async () => {
  const { env, master, writer, reader } = await setup();
  const put = await (await mcp(env, writer, "put_rules", { rules: [cafe] })).json();
  assert.match(put.result.content[0].text, /"version":1/);
  assert.equal((await send(env, "/rules/ack", "POST", { version: 1, engine: 1, skipped: ["r_x"] }, writer)).status, 403);
  assert.equal((await send(env, "/rules/ack", "POST", { version: 1, engine: 1, skipped: ["r_x"] }, master)).status, 200);
  const got = JSON.stringify(await (await mcp(env, reader, "get_rules")).json());
  assert.match(got, /merchant_category/);
  assert.match(got, /skipped/);
  const tools = (await (await send(env, "/mcp", "POST", { jsonrpc: "2.0", id: 1, method: "tools/list" }, reader)).json()).result.tools.map((t) => t.name);
  assert.ok(tools.includes("get_rules") && !tools.includes("put_rules"), "a read key sees only the read tool");
});
