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
// 접속(ATS1208A01): 비밀값 ATLAS_URI가 있을 때만 공식 `mongodb` 드라이버로 연다. 없으면 지금처럼 null → 503 search_unavailable
// (열어 두는 쪽으로 실패하지 않는다). 필요한 이름:
//   비밀값 ATLAS_URI(접속 문자열, wrangler secret) · 변수 ATLAS_DB · ATLAS_COLLECTION · ATLAS_VECTOR_INDEX
//   Atlas 벡터 인덱스: path "vector", numDimensions 1024, similarity "cosine", filter 필드 "owner_hash"
// 드라이버를 고른 까닭: Atlas Data API(HTTPS)는 종료됐고, Workers는 `nodejs_compat`에서 `mongodb` 드라이버를 지원한다.
//   Worker는 요청끼리 연결을 나눠 쓸 수 없어 요청마다 연결을 열고 닫는다(요청당 약 0.3초 더 걸린다). 라우트 코드는 그대로다.
//
// 돈이 언제 나가는가(대표 결정 없이는 바꾸지 않는다):
//   - 지금 Atlas는 무료 M0라 0원이고, 그래서 크레딧($500, 약 2027-11-20까지)도 줄지 않는다. 크레딧과 Voyage 무료 2억 토큰은
//     유료 사용·클러스터 등급 올리기를 덮을 때만 줄고, 다 닳으면 그 뒤 사용분은 등록된 카드로 넘어간다.
//   - M0 밖으로 올리는 변경(클러스터 등급)은 대표 결정 없이는 하지 않는다. 이 코드를 읽는 세션이 스스로 올리지 않는다.
//   - 넘으면 옮기지 않고 멈춘다: 문서 수 상한(SEARCH_CAPS)을 넘으면 새 색인을 거절하고 앱에 507 search_storage_full을 준다.
//   - 크레딧·토큰 잔량은 코드가 짐작하지 않는다. 콘솔에서 읽은 값만 쓰고, 못 읽으면 「미확인」이다.
// M0(512MB) 어림(추정): 1024차원 벡터를 숫자 배열로 두면 문서 1건이 약 14KB(BSON 배열 칸마다 약 14바이트) + 벡터 인덱스 몫으로
//   넉넉히 20KB → 약 25,000건에서 꽉 찬다. 사용자 1명이 하루 8건(하루 요약·메모·지출·일정)을 올리면 1년에 약 2,900건(약 58MB)이라
//   M0로는 「8명이 1년」쯤이다. 그래서 전체 20,000건·사용자당 3,000건에서 멈춘다. 그 이상은 유료 클러스터로 옮길지 대표가 정한다(이 일 밖).
import { sha256Hex } from "./crypto.js";
import { json } from "./http.js";
import { userState } from "./state.js";

export const SEARCH_DIM = 1024;           // voyage-4-lite 기본 차원(VYG1124A01). 인덱스 차원은 나중에 바꿀 수 없다
export const SEARCH_KINDS = ["activity", "ledger", "memos", "schedule", "trips"];
export const SEARCH_LIMITS = Object.freeze({ topK: 10, maxTopK: 20, docIdChars: 60 });
/** 문서 수 상한(무료 M0 안에서 멈추기). 변수 ATLAS_MAX_DOCS·ATLAS_MAX_DOCS_PER_USER로 낮출 수 있다(올리는 것은 대표 결정). */
export const SEARCH_CAPS = Object.freeze({ total: 20_000, perUser: 3_000 });
/** 503의 원인 네 가지(진단용). 접속 문자열·호스트 이름은 어디에도 쓰지 않는다. */
export const SEARCH_REASONS = ["uri_missing", "connect_failed", "index_missing", "auth_denied"];

class SearchStoreError extends Error {
  constructor(reason) { super(reason); this.reason = reason; }
}
const DOC_ID = /^[A-Za-z0-9_.-]{1,60}$/;
const DAY = /^\d{4}-\d{2}-\d{2}$/;

/** 검색 저장소의 소유자 해시. 다른 표의 해시와 이어지지 않게 접두어를 따로 쓴다. */
export const searchOwner = (master) => sha256Hex(`search|${master}`);

/**
 * Atlas 컬렉션 위의 어댑터. collection은 Mongo 드라이버 컬렉션과 같은 모양
 * (updateOne(filter, update, {upsert}) · deleteMany(filter) · aggregate(pipeline).toArray())이면 된다.
 * 모든 동작은 owner_hash를 조건에 넣는다(격리, S4). 벡터 ID = owner_hash + ":" + doc_id.
 */
export function atlasStore(collection, { index = "bokki_search_vector", caps = null, close = null } = {}) {
  const upsert = async (doc) => {
    const row = { _id: `${doc.ownerHash}:${doc.docId}`, owner_hash: doc.ownerHash, doc_id: doc.docId, kind: doc.kind, day: doc.day, vector: doc.vector, updated_at: doc.updatedAt };
    // 새 문서일 때만 상한을 본다(이미 있는 문서를 덮는 것은 자리를 더 쓰지 않는다). 넘으면 쓰지 않고 멈춘다.
    if (caps && !(await collection.findOne({ _id: row._id, owner_hash: doc.ownerHash }, { projection: { _id: 1 } }))) {
      if (await collection.countDocuments({ owner_hash: doc.ownerHash }) >= caps.perUser) return { ok: false, full: "user" };
      if (Number(await collection.estimatedDocumentCount()) >= caps.total) return { ok: false, full: "total" };
    }
    const written = await collection.updateOne({ _id: row._id, owner_hash: doc.ownerHash }, { $set: row }, { upsert: true });
    // 동시에 들어온 새 문서들이 같은 확인을 함께 지나갈 수 있다 → 쓴 뒤 한 번 더 세고, 넘었으면 방금 넣은 문서를 도로 뺀다.
    if (caps && Number(written?.upsertedCount ?? 0) > 0) {
      const full = await collection.countDocuments({ owner_hash: doc.ownerHash }) > caps.perUser ? "user"
        : Number(await collection.estimatedDocumentCount()) > caps.total ? "total" : null;
      if (full) {
        await collection.deleteOne({ _id: row._id, owner_hash: doc.ownerHash });
        return { ok: false, full };
      }
    }
    return { ok: true };
  };
  return {
    id: "atlas",
    async catalog(owner) {
      const rows = await collection.find({ owner_hash: owner }, { projection: { doc_id: 1 } }).limit(SEARCH_CAPS.perUser).toArray();
      return rows.map(row => row.doc_id);
    },
    async remove(owner, ids) {
      await collection.deleteMany({ owner_hash: owner, doc_id: { $in: ids } });
    },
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
      // 결과가 없을 때는 인덱스가 정말 있는지 한 번 본다(없는 인덱스는 오류 없이 빈 결과만 준다).
      if (!rows.length && typeof collection.listSearchIndexes === "function") {
        const found = await collection.listSearchIndexes(index).toArray();
        if (!found.some((item) => item?.queryable !== false)) throw new SearchStoreError("index_missing");
      }
      return { ok: true, hits: rows.map((row) => ({ docId: row.doc_id, kind: row.kind, day: row.day, score: row.score })) };
    },
    /** 요청이 끝나면 연결을 닫는다(Worker는 요청끼리 연결을 나눠 쓰지 못한다). */
    async close() { if (close) await close(); },
    // API1124B01: 색인된 문서 수(컬렉션 메타데이터의 추정값, 싸고 빠르다). 운영자 길 `GET /admin/api-usage`에서만 부른다.
    async count() {
      return Number(await collection.estimatedDocumentCount());
    },
  };
}

const NAME = /^[A-Za-z0-9_-]{1,60}$/;
const cap = (value, fallback) => { const n = Number(value); return Number.isInteger(n) && n > 0 && n <= fallback ? n : fallback; };

/** 접속 설정. ATLAS_URI가 없거나 이름 변수가 비었으면 null(→ uri_missing). 값은 어디에도 내보내지 않는다. */
export function atlasConfig(env) {
  const uri = typeof env?.ATLAS_URI === "string" ? env.ATLAS_URI.trim() : "";
  if (!/^mongodb(\+srv)?:\/\//.test(uri)) return null;
  const db = env.ATLAS_DB?.trim(), collection = env.ATLAS_COLLECTION?.trim(), index = env.ATLAS_VECTOR_INDEX?.trim();
  if (!NAME.test(db ?? "") || !NAME.test(collection ?? "") || !NAME.test(index ?? "")) return null;
  return { uri, db, collection, index, caps: { total: cap(env.ATLAS_MAX_DOCS, SEARCH_CAPS.total), perUser: cap(env.ATLAS_MAX_DOCS_PER_USER, SEARCH_CAPS.perUser) } };
}

/** 드라이버 오류 → 원인 이름. 오류 글에는 호스트 이름이 들어 있을 수 있어 이름·코드만 본다. */
export function searchFailure(error) {
  if (error instanceof SearchStoreError) return error.reason;
  const name = String(error?.name ?? ""), codeName = String(error?.codeName ?? ""), code = Number(error?.code);
  if (code === 18 || code === 13 || code === 8000 || /Authentication|Unauthorized|AtlasError/.test(codeName) || /Authentication/.test(name)) return "auth_denied";
  if (/SearchIndex|IndexNotFound/.test(codeName) || code === 27) return "index_missing";
  return "connect_failed";
}

/**
 * 운영 저장소를 연다. ATLAS_URI가 없으면 null(→ 503 search_unavailable, 지금과 같다).
 * 있으면 이 요청만의 연결을 열어 어댑터를 돌려준다. 다 쓴 뒤 store.close()로 닫는다. load는 시험에서만 바꾼다.
 */
export async function openSearchStore(env, load = () => import("mongodb")) {
  const config = atlasConfig(env);
  if (!config) return null;
  const { MongoClient } = await load();
  const client = new MongoClient(config.uri, { maxPoolSize: 1, minPoolSize: 0, serverSelectionTimeoutMS: 5000, connectTimeoutMS: 5000, socketTimeoutMS: 10_000, retryWrites: true });
  return atlasStore(client.db(config.db).collection(config.collection), {
    index: config.index, caps: config.caps,
    close: async () => { try { await client.close(); } catch { /* 닫기 실패는 답을 바꾸지 않는다 */ } },
  });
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

const closed = (reason) => {
  // 야간 진단: 원인 이름만 남긴다(접속 문자열·호스트 이름·상류 오류 글은 남기지 않는다).
  if (reason && reason !== "uri_missing") console.warn(JSON.stringify({ search: "unavailable", reason }));
  return json({ error: "search_unavailable", fallback: "on_device", ...(reason && reason !== "uri_missing" ? { reason } : {}) }, 503);
};
const full = (scope) => json({ error: "search_storage_full", scope, fallback: "on_device" }, 507);

/**
 * API1124B01: Atlas 호출 시도 수(서버 전체 하루 카운터 `global:atlas-*`). 한도가 없어 막지 않고 세기만 하며, 세기 실패는 요청을 막지 않는다.
 * 저장소를 실제로 부르기 직전에 센다(저장소가 없어 503이면 세지 않는다). 시도 수라 Atlas 호출이 실패해도 이미 올라가 있다.
 */
async function countAtlas(ctx, name, amount = 1) {
  try { await userState(ctx.env, "global:" + name).call("countDaily", { name, limit: Number.MAX_SAFE_INTEGER, amount, now: ctx.now }); } catch { /* 세지 못해도 요청은 한다 */ }
}

/** 저장소를 부르는 일을 감싼다: 저장소가 없거나 실패하면 503 search_unavailable(상류 오류 내용은 돌려주지 않는다). */
async function withStore(ctx, open, counter, run) {
  let store;
  try { store = await open(ctx.env); } catch (error) { return closed(searchFailure(error)); }
  if (!store) return closed("uri_missing");
  await countAtlas(ctx, counter.name, counter.amount);
  try { return await run(store); } catch (error) { return closed(searchFailure(error)); } finally { await store.close?.(); }
}

/** 계정 자료 지우기용: 저장소가 없으면 지울 것도 없다(true). 있으면 그 소유자 문서를 지운다. */
export async function eraseSearch(ctx, open = openSearchStore) {
  const store = await open(ctx.env);
  if (!store) return true;
  try {
    await countAtlas(ctx, "atlas-delete");
    await store.delete(await searchOwner(ctx.master));
    return true;
  } catch (error) {
    console.warn(JSON.stringify({ search: "erase_failed", reason: searchFailure(error) }));
    return false;
  } finally { await store.close?.(); }
}

// 색인 목록에는 해시만 돌려준다. 기기에서 없어진 문서만 소유자 범위에서 제거한다.
export async function catalogRoute(ctx, body, open = openSearchStore) {
  const remove = body?.remove;
  if (!Array.isArray(remove) || remove.length > 500 || !remove.every(id => typeof id === "string" && /^v1-[0-9a-f]{48}$/.test(id)))
    return json({ error: "bad_ids" }, 422);
  return withStore(ctx, open, { name: "atlas-catalog" }, async store => {
    const owner = await searchOwner(ctx.master);
    if (remove.length) await store.remove(owner, remove);
    return json({ ids: await store.catalog(owner) }, 200);
  });
}

// 한 번의 Voyage 요청과 Atlas 연결을 한 묶음이 공유한다. 원문은 저장소에 전달하지 않는다.
export async function batchRoute(ctx, body, embed, open = openSearchStore) {
  const rows = body?.documents;
  if (!Array.isArray(rows) || rows.length < 1 || rows.length > 32 || rows.some(r =>
    typeof r?.text !== "string" || r.text.length > 320 || typeof r.docId !== "string" ||
    !/^v1-[0-9a-f]{48}$/.test(r.docId) || !SEARCH_KINDS.includes(r.kind) || typeof r.day !== "string" || !DAY.test(r.day)))
    return json({ error: "bad_documents" }, 422);
  const response = await embed(ctx, { texts: rows.map(r => r.text), inputType: "document" });
  if (!response.ok) return response;
  const { vectors } = await response.json();
  if (!Array.isArray(vectors) || vectors.length !== rows.length) return closed();
  return withStore(ctx, open, { name: "atlas-index", amount: rows.length }, async store => {
    const ownerHash = await searchOwner(ctx.master);
    let indexed = 0;
    for (const [i, { docId, day, kind }] of rows.entries()) {
      if (vectors[i] === null) continue;
      if (!isVector(vectors[i])) return closed();
      const saved = await store.index({ docId, day, kind, ownerHash, vector: vectors[i], updatedAt: ctx.now });
      if (saved?.full) return full(saved.full);
      indexed++;
    }
    return json({ indexed }, 200);
  });
}

export async function indexRoute(ctx, body, open = openSearchStore) {
  const doc = readIndexDoc(body);
  if (doc.error) return json({ error: doc.error, ...(doc.dim ? { dim: doc.dim } : {}) }, 422);
  return withStore(ctx, open, { name: "atlas-index", amount: 1 }, async (store) => { // 요청 하나가 문서 1건이다
    const saved = await store.index({ ...doc.value, ownerHash: await searchOwner(ctx.master), updatedAt: ctx.now });
    // 상한을 넘으면 조용히 넘기지 않고 「저장 공간이 찼다」고 돌려준다(유료로 넘어가지 않는다).
    if (saved?.full) return full(saved.full);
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
