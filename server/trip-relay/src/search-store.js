// QTA1124A01 18절: 서버 의미 검색(개인 기록) 저장소 어댑터 경계. 유료·베타 전용이고, 스위치(기기, 기본 OFF)를 켠 기기만 쓴다.
//   POST   /search/index  {docId, kind, day, vector[1024]}  문서 1건 upsert
//   DELETE /search/index                                    그 소유자 문서 전부 삭제(스위치 끄기 = 삭제)
//   POST   /search/query  {vector[1024], topK?}              그 소유자 문서만 상위 K
// 저장하는 것: 벡터와 최소 메타데이터(owner_hash·doc_id·kind·day·updated_at)뿐이다. 원문·제목·장소 이름·좌표는 받지도 두지도 않는다.
// 결과에는 문서 ID·날짜·종류·점수만 준다. 문장은 기기가 자기 원문에서 다시 읽는다.
//
// 저장소는 MongoDB Atlas 무료 M0(대표 결정 2026-11-24 10:05) 하나다. 라우트는 이 파일의 어댑터 네 동작(index·upsert·delete·query)만 부른다.
// Cloudflare Vectorize는 백업 경로로만 적어 둔다: 옮길 때는 이 어댑터 한 곳 교체 + 기존 벡터 이관으로만 하고,
// 자동 전환·전환 스위치·이중 쓰기는 두지 않는다(저장소가 둘로 갈리면 「끄기 = 삭제」가 어긋난다).
//
// 지금 상태(배포 전): Atlas 접속(드라이버·자격 증명)은 아직 묶지 않았다. openSearchStore는 늘 null이라 /search/index·/search/query는
// Pro·베타에게도 503 search_unavailable로 닫힌다(열어 두는 쪽으로 실패하지 않는다). 묶을 때 필요한 이름:
//   비밀값 ATLAS_URI(접속 문자열, wrangler secret) · 변수 ATLAS_DB · ATLAS_COLLECTION · ATLAS_VECTOR_INDEX
//   Atlas 벡터 인덱스: path "vector", numDimensions 1024, similarity "cosine", filter 필드 "owner_hash"
import { sha256Hex } from "./crypto.js";
import { json } from "./http.js";
import { userState } from "./state.js";

export const SEARCH_DIM = 1024;           // voyage-4-lite 기본 차원(VYG1124A01). 인덱스 차원은 나중에 바꿀 수 없다
export const SEARCH_KINDS = ["activity", "ledger", "memos", "schedule", "trips"];
export const SEARCH_LIMITS = Object.freeze({ topK: 10, maxTopK: 20, docIdChars: 60 });
const DOC_ID = /^[A-Za-z0-9_.-]{1,60}$/;
const DAY = /^\d{4}-\d{2}-\d{2}$/;

/** 검색 저장소의 소유자 해시. 다른 표의 해시와 이어지지 않게 접두어를 따로 쓴다. */
export const searchOwner = (master) => sha256Hex(`search|${master}`);

/**
 * Atlas 컬렉션 위의 어댑터. collection은 Mongo 드라이버 컬렉션과 같은 모양
 * (updateOne(filter, update, {upsert}) · deleteMany(filter) · aggregate(pipeline).toArray())이면 된다.
 * 모든 동작은 owner_hash를 조건에 넣는다(격리, S4). 벡터 ID = owner_hash + ":" + doc_id.
 */
export function atlasStore(collection, { index = "bokki_search_vector" } = {}) {
  const upsert = async (doc) => {
    const row = { _id: `${doc.ownerHash}:${doc.docId}`, owner_hash: doc.ownerHash, doc_id: doc.docId, kind: doc.kind, day: doc.day, vector: doc.vector, updated_at: doc.updatedAt };
    await collection.updateOne({ _id: row._id, owner_hash: doc.ownerHash }, { $set: row }, { upsert: true });
    return { ok: true };
  };
  return {
    id: "atlas",
    index: upsert, // 문서 1건 색인 = upsert(같은 문서 ID면 덮는다)
    upsert,
    async delete(ownerHash) {
      const result = await collection.deleteMany({ owner_hash: ownerHash });
      return { ok: true, deleted: Number(result?.deletedCount ?? 0) };
    },
    async query(ownerHash, vector, topK) {
      const rows = await collection.aggregate([
        { $vectorSearch: { index, path: "vector", queryVector: vector, numCandidates: topK * 10, limit: topK, filter: { owner_hash: { $eq: ownerHash } } } },
        { $match: { owner_hash: ownerHash } }, // 인덱스 필터에 더해 한 번 더(다른 소유자 문서가 섞여 나오지 않게)
        { $project: { _id: 0, doc_id: 1, kind: 1, day: 1, score: { $meta: "vectorSearchScore" } } },
      ]).toArray();
      return { ok: true, hits: rows.map((row) => ({ docId: row.doc_id, kind: row.kind, day: row.day, score: row.score })) };
    },
    // API1124B01: 색인된 문서 수(컬렉션 메타데이터의 추정값, 싸고 빠르다). 운영자 길 `GET /admin/api-usage`에서만 부른다.
    async count() {
      return Number(await collection.estimatedDocumentCount());
    },
  };
}

/**
 * 운영 저장소를 연다. Atlas 접속을 아직 묶지 않았으므로 늘 null이다(→ 503 search_unavailable).
 * 묶을 때는 여기서만 드라이버로 컬렉션을 열어 atlasStore(collection, { index: env.ATLAS_VECTOR_INDEX })를 돌려준다.
 */
export function openSearchStore(env) {
  void env;
  return null;
}

// MARK: 검사

const isVector = (value) => Array.isArray(value) && value.length === SEARCH_DIM && value.every((n) => typeof n === "number" && Number.isFinite(n));

/** 색인 본문: 정한 칸만 옮긴다. 다른 칸(글·제목·좌표 등)이 오면 거절한다 — 원문을 서버에 두지 않는다는 약속을 모양으로 지킨다. */
export function readIndexDoc(body) {
  if (!body || typeof body !== "object" || Array.isArray(body)) return { error: "bad_document" };
  const extra = Object.keys(body).filter((key) => !["docId", "kind", "day", "vector"].includes(key));
  if (extra.length) return { error: "unexpected_fields" };
  if (!DOC_ID.test(body.docId ?? "") || !SEARCH_KINDS.includes(body.kind) || !DAY.test(body.day ?? "")) return { error: "bad_document" };
  if (!isVector(body.vector)) return { error: "bad_vector", dim: SEARCH_DIM };
  return { value: { docId: body.docId, kind: body.kind, day: body.day, vector: body.vector } };
}

export function readQuery(body) {
  if (!body || typeof body !== "object" || !isVector(body.vector)) return { error: "bad_vector", dim: SEARCH_DIM };
  const topK = body.topK ?? SEARCH_LIMITS.topK;
  if (!Number.isInteger(topK) || topK < 1 || topK > SEARCH_LIMITS.maxTopK) return { error: "bad_top_k" };
  return { value: { vector: body.vector, topK } };
}

// MARK: 라우트(Pro·베타 검사는 index.js에서 먼저 한다). open은 시험에서만 바꾼다(appStorePlanRoute의 verify와 같은 방식).

const closed = () => json({ error: "search_unavailable", fallback: "on_device" }, 503);

/**
 * API1124B01: Atlas 호출 시도 수(서버 전체 하루 카운터 `global:atlas-*`). 한도가 없어 막지 않고 세기만 하며, 세기 실패는 요청을 막지 않는다.
 * 저장소를 실제로 부르기 직전에 센다(저장소가 없어 503이면 세지 않는다). 시도 수라 Atlas 호출이 실패해도 이미 올라가 있다.
 */
async function countAtlas(ctx, name, amount = 1) {
  try { await userState(ctx.env, "global:" + name).call("countDaily", { name, limit: Number.MAX_SAFE_INTEGER, amount, now: ctx.now }); } catch { /* 세지 못해도 요청은 한다 */ }
}

/** 저장소를 부르는 일을 감싼다: 저장소가 없거나 실패하면 503 search_unavailable(상류 오류 내용은 돌려주지 않는다). */
async function withStore(ctx, open, counter, run) {
  const store = open(ctx.env);
  if (!store) return closed();
  await countAtlas(ctx, counter.name, counter.amount);
  try { return await run(store); } catch { return closed(); }
}

export async function indexRoute(ctx, body, open = openSearchStore) {
  const doc = readIndexDoc(body);
  if (doc.error) return json({ error: doc.error, ...(doc.dim ? { dim: doc.dim } : {}) }, 422);
  return withStore(ctx, open, { name: "atlas-index", amount: 1 }, async (store) => { // 요청 하나가 문서 1건이다
    await store.index({ ...doc.value, ownerHash: await searchOwner(ctx.master), updatedAt: ctx.now });
    return json({ ok: true, docId: doc.value.docId }, 200);
  });
}

export async function deleteIndexRoute(ctx, open = openSearchStore) {
  return withStore(ctx, open, { name: "atlas-delete" }, async (store) => {
    const result = await store.delete(await searchOwner(ctx.master));
    return json({ ok: true, deleted: result.deleted }, 200);
  });
}

export async function queryRoute(ctx, body, open = openSearchStore) {
  const query = readQuery(body);
  if (query.error) return json({ error: query.error, ...(query.dim ? { dim: query.dim } : {}) }, 422);
  return withStore(ctx, open, { name: "atlas-query" }, async (store) => {
    const result = await store.query(await searchOwner(ctx.master), query.value.vector, query.value.topK);
    return json({ format: "bokki-search-hits", version: 1, hits: result.hits }, 200);
  });
}
