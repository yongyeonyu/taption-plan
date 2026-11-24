// API1124B01: 「API 사용량」 표의 MongoDB Atlas 줄·Atlas 호출 카운터·색인 문서 수, Voyage Tier 1 문구.
// 진짜 Atlas·Voyage를 부르지 않는다. 저장소는 가짜 어댑터, 값은 모두 가짜다.
import assert from "node:assert/strict";
import test from "node:test";
import { API_LIMITS, COUNTERS, VOYAGE_CAPS, VOYAGE_TIER1, voyageTier1Text } from "../src/api-limits.js";
import { adminUsageRoute } from "../src/api-usage.js";
import { atlasStore, deleteIndexRoute, indexRoute, queryRoute, SEARCH_DIM } from "../src/search-store.js";
import { userState } from "../src/state.js";
import { makeEnv } from "./fakes.mjs";

const ADMIN = "c".repeat(40);
const MASTER = "m".repeat(43);
const vector = () => Array.from({ length: SEARCH_DIM }, (_, i) => (i % 7) / 7);
const doc = (id) => ({ docId: id, kind: "memos", day: "2026-11-24", vector: vector() });
const usage = async (env, open) => {
  const response = await adminUsageRoute(new Request("https://relay.example.com/admin/api-usage", { headers: { authorization: `Bearer ${ADMIN}` } }), env, env.NOW(), open);
  return { status: response.status, raw: await response.clone().text(), body: await response.json() };
};
const counted = async (env, name) => (await userState(env, "global:" + name).call("readDaily", { names: [name], now: env.NOW() })).counts[name];

/** 부른 동작을 적어 두는 가짜 저장소. fail이면 저장소 호출이 던진다(상류 실패). */
function fakeStore({ fail = false, count } = {}) {
  const calls = [];
  const step = (name) => async (...args) => { calls.push(name); if (fail) throw new Error("upstream down"); return name === "delete" ? { ok: true, deleted: 2 } : name === "query" ? { ok: true, hits: [] } : { ok: true, args }; };
  return { calls, store: { id: "fake", index: step("index"), upsert: step("upsert"), delete: step("delete"), query: step("query"), ...(count ? { count } : {}) } };
}

test("1·2·8. 표 순서는 voyage → mongodb_atlas → algolia, Atlas 한도는 모두 null, Voyage 문구는 Tier 1이고 VOYAGE_CAPS는 그대로", () => {
  const ids = API_LIMITS.map((entry) => entry.id);
  assert.deepEqual(ids.slice(0, 3), ["voyage", "mongodb_atlas", "algolia"]);
  assert.equal(new Set(ids).size, ids.length);
  const atlas = API_LIMITS.find((entry) => entry.id === "mongodb_atlas");
  assert.deepEqual([atlas.today, atlas.month, atlas.total], [null, null, null], "요청/일 쿼터가 없다");
  assert.match(atlas.where, /Logical Size/);
  assert.deepEqual([atlas.counter, atlas.also, atlas.configured], ["atlas-query", ["atlas-index", "atlas-delete"], [["ATLAS_URI"]]]);
  for (const name of ["atlas-index", "atlas-query", "atlas-delete"]) assert.deepEqual(COUNTERS.find((c) => c.name === name), { name, env: null, limit: null });
  const voyage = API_LIMITS.find((entry) => entry.id === "voyage");
  assert.ok(voyage.note.includes("2,000") && voyage.note.includes("16,000,000"), voyage.note);
  assert.equal(voyage.note.includes("카드 등록 전"), false);
  assert.ok(voyage.note.includes(voyageTier1Text()));
  assert.deepEqual([VOYAGE_CAPS.rpm, VOYAGE_CAPS.tpm], [3, 10_000], "서버 기본 속도는 그대로");
  assert.deepEqual([VOYAGE_TIER1.rpm, VOYAGE_TIER1.tpm["voyage-4-lite"], VOYAGE_TIER1.tpm["voyage-4"], VOYAGE_TIER1.tpm["voyage-4-large"], VOYAGE_TIER1.tpm.rerank], [2_000, 16_000_000, 8_000_000, 3_000_000, 4_000_000]);
});

test("3·7. 저장소가 아직 묶이지 않았으면(지금 상태) Atlas 줄은 미연결·문서 수 null로 200, 12줄과 atlas-* 카운터 3개, 비밀 없음", async () => {
  const { env } = makeEnv({ CLASSIFIER_ADMIN_TOKEN: ADMIN });
  const { status, raw, body } = await usage(env);
  assert.equal(status, 200);
  assert.equal(body.rows.length, 12);
  const atlas = body.rows.find((row) => row.id === "mongodb_atlas");
  assert.deepEqual([atlas.source, atlas.status, atlas.configured, atlas.used.today, atlas.limit.today, atlas.percent], ["server", "unconnected", false, 0, null, null]);
  assert.deepEqual(atlas.parts, [{ label: "색인된 벡터 문서 수", source: "server", used: null, limit: null }, { label: "저장 용량·연결", source: "provider", used: null, limit: null }]);
  for (const name of ["atlas-index", "atlas-query", "atlas-delete"]) assert.ok(body.counters.some((c) => c.name === name), name);
  for (const secret of [ADMIN, env.PIN_PEPPER, "owner_hash", "ATLAS_URI="]) assert.equal(raw.includes(secret), false, secret);
});

test("4·5. 어댑터 count()가 12,345면 parts에 그 수, used.today는 카운터 합. count()가 던지거나 없으면 null이고 200", async () => {
  const { env } = makeEnv({ CLASSIFIER_ADMIN_TOKEN: ADMIN, ATLAS_URI: "fake-uri-for-test" });
  for (const [name, n] of [["atlas-query", 4], ["atlas-index", 3], ["atlas-delete", 1]]) await userState(env, "global:" + name).call("countDaily", { name, limit: Number.MAX_SAFE_INTEGER, amount: n, now: env.NOW() });
  const good = await usage(env, () => fakeStore({ count: async () => 12_345 }).store);
  const atlas = good.body.rows.find((row) => row.id === "mongodb_atlas");
  assert.deepEqual([atlas.parts[0].label, atlas.parts[0].used], ["색인된 벡터 문서 수", 12_345]);
  assert.deepEqual([atlas.used.today, atlas.configured, atlas.status], [8, true, "unknown"], "한도가 없어 비율은 없다");
  assert.equal(good.raw.includes("fake-uri-for-test"), false, "접속 문자열은 내보내지 않는다");
  for (const open of [() => fakeStore({ count: async () => { throw new Error("down"); } }).store, () => fakeStore().store, () => { throw new Error("open failed"); }]) {
    const bad = await usage(env, open);
    assert.equal(bad.status, 200);
    assert.equal(bad.body.rows.find((row) => row.id === "mongodb_atlas").parts[0].used, null);
  }
});

test("6. /search/query 1회 → atlas-query 1, 색인 3건 → atlas-index 3, 삭제 1회 → atlas-delete 1. 상류가 실패해도 이미 올라가 있다", async () => {
  const { env } = makeEnv();
  const ctx = { env, now: env.NOW(), master: MASTER };
  const ok = fakeStore();
  assert.equal((await queryRoute(ctx, { vector: vector() }, () => ok.store)).status, 200);
  for (const id of ["a", "b", "c"]) assert.equal((await indexRoute(ctx, doc(id), () => ok.store)).status, 200);
  assert.equal((await deleteIndexRoute(ctx, () => ok.store)).status, 200);
  assert.deepEqual(ok.calls, ["query", "index", "index", "index", "delete"]);
  assert.deepEqual([await counted(env, "atlas-query"), await counted(env, "atlas-index"), await counted(env, "atlas-delete")], [1, 3, 1]);

  const down = fakeStore({ fail: true });
  assert.equal((await queryRoute(ctx, { vector: vector() }, () => down.store)).status, 503);
  assert.equal((await indexRoute(ctx, doc("d"), () => down.store)).status, 503);
  assert.equal((await deleteIndexRoute(ctx, () => down.store)).status, 503);
  assert.deepEqual([await counted(env, "atlas-query"), await counted(env, "atlas-index"), await counted(env, "atlas-delete")], [2, 4, 2], "시도 수를 센다");

  // 저장소가 없거나(지금 상태) 검사에서 걸리면 Atlas를 부르지 않으므로 세지 않는다.
  assert.equal((await queryRoute(ctx, { vector: vector() }, () => null)).status, 503);
  assert.equal((await indexRoute(ctx, { ...doc("e"), text: "원문" }, () => ok.store)).status, 422);
  assert.equal((await queryRoute(ctx, { vector: [1] }, () => ok.store)).status, 422);
  assert.deepEqual([await counted(env, "atlas-query"), await counted(env, "atlas-index")], [2, 4]);
});

test("어댑터 count()는 estimatedDocumentCount를 쓴다(countDocuments가 아니다)", async () => {
  const used = [];
  const store = atlasStore({ estimatedDocumentCount: async () => { used.push("estimated"); return 7; }, countDocuments: async () => { used.push("exact"); return 7; } });
  assert.equal(await store.count(), 7);
  assert.deepEqual(used, ["estimated"]);
});
