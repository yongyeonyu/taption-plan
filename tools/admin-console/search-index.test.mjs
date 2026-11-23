import assert from "node:assert/strict";
import test from "node:test";
import { parseTargets, runIndex } from "./search-index.mjs";

const config = { host: "relay.example.com" };
const store = { keys: { CLASSIFIER_ADMIN_TOKEN: { value: "admin" } } };

test("parseTargets reads city:version and refuses other shapes", () => {
  assert.deepEqual(parseTargets(["tokyo:1", "osaka:12"]), [{ city: "tokyo", version: 1 }, { city: "osaka", version: 12 }]);
  assert.throws(() => parseTargets(["Tokyo:1"]));
  assert.throws(() => parseTargets(["tokyo"]));
});

test("runIndex applies settings first, then indexes each city with the operator token", async () => {
  const calls = [];
  const fetcher = async (url, init) => {
    calls.push({ path: new URL(url).pathname, auth: init.headers.authorization, body: init.body && JSON.parse(init.body) });
    return new Response(JSON.stringify({ ok: true, indexed: 3 }), { status: 200 });
  };
  const result = await runIndex({ config, store, targets: [{ city: "tokyo", version: 1 }], fetcher, log: () => {} });
  assert.equal(result.ok, true);
  assert.deepEqual(calls.map((c) => c.path), ["/search/admin/settings", "/search/admin/index"]);
  assert.ok(calls.every((c) => c.auth === "Bearer admin"));
  assert.deepEqual(calls[1].body, { city: "tokyo", version: 1 });
  assert.deepEqual(result.results, [{ city: "tokyo", version: 1, indexed: 3 }]);
});

test("runIndex stops without a token and reports a missing deploy", async () => {
  assert.equal((await runIndex({ config, store: { keys: {} }, targets: [], fetcher: async () => { throw new Error("no"); } })).reason, "no_token");
  const missing = await runIndex({ config, store, targets: [], fetcher: async () => new Response("", { status: 404 }), log: () => {} });
  assert.equal(missing.reason, "not_deployed");
});

test("public:<city>:<version> indexes the city summary through /search/admin/public", async () => {
  assert.deepEqual(parseTargets(["tokyo:1", "public:tokyo:1"]), [{ city: "tokyo", version: 1 }, { city: "tokyo", version: 1, public: true }]);
  assert.throws(() => parseTargets(["public:Tokyo:1"]));
  assert.throws(() => parseTargets(["guide:tokyo:1"]));
  const calls = [];
  const fetcher = async (url, init) => {
    calls.push({ path: new URL(url).pathname, auth: init.headers.authorization, body: init.body && JSON.parse(init.body) });
    return new Response(JSON.stringify({ ok: true, indexed: 1 }), { status: 200 });
  };
  const mixed = await runIndex({ config, store, targets: parseTargets(["tokyo:1", "public:tokyo:1"]), fetcher, log: () => {} });
  assert.equal(mixed.ok, true);
  assert.deepEqual(calls.map((c) => c.path), ["/search/admin/settings", "/search/admin/index", "/search/admin/public"]);
  assert.deepEqual(calls[2].body, { city: "tokyo", version: 1 });
  assert.ok(calls.every((c) => c.auth === "Bearer admin"));
  calls.length = 0;
  await runIndex({ config, store, targets: parseTargets(["public:osaka:2"]), fetcher, log: () => {} });
  assert.deepEqual(calls.map((c) => c.path), ["/search/admin/public"], "도시 요약만 넣을 때는 도시 팩 색인의 설정을 다시 쓰지 않는다");
});
