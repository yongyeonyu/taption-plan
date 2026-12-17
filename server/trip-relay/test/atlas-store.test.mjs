// ATS1208A01: Atlas 검색 저장소 연결. 진짜 Atlas·드라이버를 부르지 않는다(가짜 클라이언트). 접속 문자열·값은 모두 가짜다.
import assert from "node:assert/strict";
import test from "node:test";
import { SEARCH_CAPS, SEARCH_DIM, atlasConfig, atlasStore, deleteIndexRoute, eraseSearch, indexRoute, openSearchStore, queryRoute, searchFailure, searchOwner } from "../src/search-store.js";
import { makeEnv } from "./fakes.mjs";

const URI = "mongodb+srv://fake-user:fake-pass@cluster.example.invalid/";
const ATLAS = { ATLAS_URI: URI, ATLAS_DB: "bokki", ATLAS_COLLECTION: "search_docs", ATLAS_VECTOR_INDEX: "bokki_search_vector" };
const vector = (seed = 1) => Array.from({ length: SEARCH_DIM }, (_, i) => ((i + seed) % 7) / 7);
const doc = (id) => ({ docId: id, kind: "memos", day: "2026-12-08", vector: vector() });

/** 드라이버 컬렉션 가운데 어댑터가 쓰는 동작만 흉내 낸다. */
class FakeCollection {
  constructor() { this.rows = new Map(); this.indexes = [{ name: "bokki_search_vector", queryable: true }]; this.fail = null; this.ops = []; }
  step(name) { this.ops.push(name); if (this.fail) throw this.fail; }
  async findOne(filter) { this.step("findOne"); const row = this.rows.get(filter._id); return row && row.owner_hash === filter.owner_hash ? { _id: row._id } : null; }
  async countDocuments(filter) { this.step("countDocuments"); return [...this.rows.values()].filter((r) => r.owner_hash === filter.owner_hash).length; }
  async estimatedDocumentCount() { this.step("estimatedDocumentCount"); return this.rows.size; }
  async updateOne(filter, update) { this.step("updateOne"); const fresh = !this.rows.has(filter._id); this.rows.set(filter._id, { ...update.$set }); return { upsertedCount: fresh ? 1 : 0 }; }
  async deleteOne(filter) { this.step("deleteOne"); return { deletedCount: this.rows.delete(filter._id) ? 1 : 0 }; }
  async deleteMany(filter) {
    this.step("deleteMany");
    let deleted = 0;
    for (const [id, row] of this.rows) if (row.owner_hash === filter.owner_hash) { this.rows.delete(id); deleted++; }
    return { deletedCount: deleted };
  }
  aggregate(pipeline) {
    return { toArray: async () => {
      this.step("aggregate");
      const search = pipeline[0].$vectorSearch;
      if (!this.indexes.some((i) => i.name === search.index)) return [];
      return [...this.rows.values()].filter((r) => r.owner_hash === search.filter.owner_hash.$eq).slice(0, search.limit).map((r) => ({ doc_id: r.doc_id, kind: r.kind, day: r.day, score: 0.9 }));
    } };
  }
  listSearchIndexes(name) { return { toArray: async () => this.indexes.filter((i) => i.name === name) }; }
}

/** 가짜 드라이버. 만든 클라이언트와 닫은 횟수를 적는다. */
function fakeDriver(collection = new FakeCollection()) {
  const state = { collection, clients: 0, closed: 0, uris: [], names: [], loads: 0 };
  class MongoClient {
    constructor(uri, options) { state.clients++; state.uris.push(uri); state.options = options; }
    db(name) { state.names.push(name); return { collection: (c) => { state.names.push(c); return collection; } }; }
    async close() { state.closed++; }
  }
  state.open = (env) => openSearchStore(env, async () => { state.loads++; return { MongoClient }; });
  return state;
}
const context = (extra = {}, master = "m".repeat(43)) => { const made = makeEnv({ ...ATLAS, ...extra }); return { env: made.env, master, now: made.env.NOW() }; };
const body = async (response) => [response.status, await response.json()];

test("ATLAS_URI가 없으면 지금과 같다: 저장소를 열지 않고 드라이버도 읽지 않는다(503)", async () => {
  const driver = fakeDriver();
  assert.equal(atlasConfig({}), null);
  assert.equal(atlasConfig({ ...ATLAS, ATLAS_URI: "https://not-mongo.example.invalid" }), null);
  assert.equal(atlasConfig({ ...ATLAS, ATLAS_VECTOR_INDEX: "" }), null, "이름 변수가 비면 열지 않는다");
  assert.equal(await driver.open({ ATLAS_DB: "bokki" }), null);
  assert.equal(driver.loads, 0);
  const ctx = context({ ATLAS_URI: undefined });
  assert.deepEqual(await body(await indexRoute(ctx, doc("a"), driver.open)), [503, { error: "search_unavailable", fallback: "on_device" }]);
  assert.deepEqual(await body(await queryRoute(ctx, { vector: vector() }, driver.open)), [503, { error: "search_unavailable", fallback: "on_device" }]);
  assert.equal(await eraseSearch(ctx, driver.open), true, "저장소가 없으면 지울 것도 없다");
  assert.equal(driver.clients, 0);
});

test("ATLAS_URI가 있으면 색인·조회가 200이고, 같은 문서는 한 건으로 남고, 요청마다 연결을 닫는다", async () => {
  const driver = fakeDriver();
  const ctx = context();
  assert.deepEqual(await body(await indexRoute(ctx, doc("memo-1"), driver.open)), [200, { ok: true, docId: "memo-1" }]);
  assert.deepEqual(await body(await indexRoute(ctx, doc("memo-1"), driver.open)), [200, { ok: true, docId: "memo-1" }]);
  assert.equal(driver.collection.rows.size, 1);
  const [status, found] = await body(await queryRoute(ctx, { vector: vector(), topK: 5 }, driver.open));
  assert.equal(status, 200);
  assert.deepEqual(found.hits, [{ docId: "memo-1", kind: "memos", day: "2026-12-08", score: 0.9 }]);
  assert.deepEqual([driver.clients, driver.closed], [3, 3]);
  assert.deepEqual(driver.names.slice(0, 2), ["bokki", "search_docs"]);
  assert.deepEqual([driver.options.maxPoolSize, driver.options.serverSelectionTimeoutMS], [1, 5000]);
});

test("저장된 문서에는 벡터와 최소 칸뿐이다(원문·제목·장소 이름·좌표 없음)", async () => {
  const driver = fakeDriver();
  const ctx = context();
  await indexRoute(ctx, doc("memo-1"), driver.open);
  const [row] = [...driver.collection.rows.values()];
  assert.deepEqual(Object.keys(row).sort(), ["_id", "day", "doc_id", "kind", "owner_hash", "updated_at", "vector"]);
  assert.equal(row.owner_hash, await searchOwner(ctx.master));
  assert.equal(row.owner_hash.includes(ctx.master), false);
  assert.deepEqual(await body(await indexRoute(ctx, { ...doc("memo-2"), text: "가짜 메모 원문" }, driver.open)), [422, { error: "unexpected_fields" }]);
  assert.equal(driver.collection.rows.size, 1);
});

test("지우기는 그 소유자 문서만 지운다", async () => {
  const driver = fakeDriver();
  const mine = context(), other = context({}, "n".repeat(43));
  await indexRoute(mine, doc("a"), driver.open);
  await indexRoute(mine, doc("b"), driver.open);
  await indexRoute(other, doc("a"), driver.open);
  assert.deepEqual(await body(await deleteIndexRoute(mine, driver.open)), [200, { ok: true, deleted: 2 }]);
  assert.deepEqual([...driver.collection.rows.values()].map((r) => r.owner_hash), [await searchOwner(other.master)]);
  assert.equal(await eraseSearch(other, driver.open), true);
  assert.equal(driver.collection.rows.size, 0);
});

test("문서 수 상한: 넘으면 새 색인을 거절하고 507로 알린다(이미 있는 문서는 덮을 수 있다)", async () => {
  assert.deepEqual(SEARCH_CAPS, { total: 20_000, perUser: 3_000 });
  assert.deepEqual(atlasConfig({ ...ATLAS, ATLAS_MAX_DOCS: "999999", ATLAS_MAX_DOCS_PER_USER: "2" }).caps, { total: 20_000, perUser: 2 }, "변수로는 낮출 수만 있다");
  const driver = fakeDriver();
  const ctx = context({ ATLAS_MAX_DOCS_PER_USER: "2" });
  await indexRoute(ctx, doc("a"), driver.open);
  await indexRoute(ctx, doc("b"), driver.open);
  assert.deepEqual(await body(await indexRoute(ctx, doc("c"), driver.open)), [507, { error: "search_storage_full", scope: "user", fallback: "on_device" }]);
  assert.equal(driver.collection.rows.size, 2);
  assert.equal((await indexRoute(ctx, doc("a"), driver.open)).status, 200);
  const all = context({ ATLAS_MAX_DOCS: "2" }, "n".repeat(43));
  assert.deepEqual(await body(await indexRoute(all, doc("z"), driver.open)), [507, { error: "search_storage_full", scope: "total", fallback: "on_device" }]);
});

test("503의 원인을 넷으로 나눠 남기고, 접속 문자열·호스트 이름은 응답·로그에 없다", async () => {
  const logs = [];
  const warn = console.warn;
  console.warn = (line) => logs.push(String(line));
  try {
    const down = Object.assign(new Error(`getaddrinfo ENOTFOUND cluster.example.invalid ${URI}`), { name: "MongoServerSelectionError" });
    const denied = Object.assign(new Error("bad auth"), { name: "MongoServerError", code: 18, codeName: "AuthenticationFailed" });
    const cases = [["connect_failed", (c) => { c.fail = down; }], ["auth_denied", (c) => { c.fail = denied; }], ["index_missing", (c) => { c.indexes = []; }]];
    for (const [reason, arrange] of cases) {
      const driver = fakeDriver();
      arrange(driver.collection);
      const [status, answer] = await body(await queryRoute(context(), { vector: vector() }, driver.open));
      assert.deepEqual([status, answer], [503, { error: "search_unavailable", fallback: "on_device", reason }]);
      assert.equal(driver.closed, 1, "실패해도 연결은 닫는다");
    }
    assert.equal(searchFailure(new Error("anything")), "connect_failed");
    assert.deepEqual(logs.map((l) => JSON.parse(l).reason), ["connect_failed", "auth_denied", "index_missing"]);
    assert.equal(logs.join("").includes("example.invalid") || logs.join("").includes("fake-pass"), false);
    // 드라이버를 읽지 못해도(배포 묶음에 없음) 열어 두지 않는다.
    const broken = await queryRoute(context(), { vector: vector() }, (env) => openSearchStore(env, async () => { throw new Error("no driver"); }));
    assert.deepEqual(await body(broken), [503, { error: "search_unavailable", fallback: "on_device", reason: "connect_failed" }]);
    // 색인은 있는데 결과가 없을 뿐이면 빈 결과다.
    const empty = fakeDriver();
    assert.deepEqual(await body(await queryRoute(context(), { vector: vector() }, empty.open)), [200, { format: "bokki-search-hits", version: 1, hits: [] }]);
  } finally { console.warn = warn; }
});

test("문서 수 상한: 동시에 들어온 새 문서가 확인을 함께 지나가도 상한을 넘겨 남지 않는다", async () => {
  const collection = new FakeCollection();
  const store = atlasStore(collection, { caps: { total: 100, perUser: 2 } });
  const one = (id) => ({ ownerHash: "o1", docId: id, kind: "memos", day: "2026-12-08", vector: [0], updatedAt: 1 });
  assert.deepEqual(await store.upsert(one("a")), { ok: true });
  // 확인(findOne·count) 사이에 다른 요청의 쓰기가 끼어들게 한다.
  const count = collection.countDocuments.bind(collection);
  let raced = false;
  collection.countDocuments = async (filter) => {
    const n = await count(filter);
    if (!raced) { raced = true; collection.rows.set("o1:x", { _id: "o1:x", owner_hash: "o1" }); }
    return n;
  };
  assert.deepEqual(await store.upsert(one("b")), { ok: false, full: "user" });
  assert.equal(collection.rows.has("o1:b"), false);
  assert.equal(collection.rows.size, 2);
});

test("묶음 색인에서 원문은 저장하지 않고 소유자가 다른 문서는 건드리지 않는다", async () => {
  const { batchRoute, catalogRoute } = await import("../src/search-store.js");
  const rows = [], ctx = { env: {}, master: "owner", now: 123 };
  const open = async () => ({
    index: async row => rows.push(row),
    catalog: async owner => rows.filter(r => r.ownerHash === owner).map(r => r.docId),
    remove: async (owner, ids) => { for (const r of rows) if (r.ownerHash === owner && ids.includes(r.docId)) rows.splice(rows.indexOf(r), 1); },
  });
  const id = "v1-" + "a".repeat(48);
  const body = { documents: [{ docId: id, day: "2026-11-11", kind: "memos", text: "가상 자료" }] };
  let calls = 0;
  const embed = async () => { calls++; return Response.json({ vectors: [vector()] }); };
  assert.equal((await batchRoute(ctx, body, embed, open)).status, 200);
  assert.equal(calls, 1);
  assert.equal(rows[0].text, undefined);
  await catalogRoute({ ...ctx, master: "other" }, { remove: [id] }, open);
  assert.equal(rows.length, 1);
  await catalogRoute(ctx, { remove: [id] }, open);
  assert.equal(rows.length, 0);
  assert.equal((await batchRoute(ctx, { documents: Array(33).fill(body.documents[0]) }, embed, open)).status, 422);
  assert.equal(calls, 1);
});
