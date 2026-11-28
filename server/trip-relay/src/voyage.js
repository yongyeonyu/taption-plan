// VYG1124A01: 의미 검색(임베딩·리랭크) 중계. 상류는 MongoDB Atlas의 Voyage 엔드포인트 두 개뿐이다.
//   POST /search/embed   주인 키. {texts:[…≤128], inputType?: "query"|"document"} → {vectors:[[…]|null, …], model, dim, skipped, tokens, limits}
//   POST /search/rerank  주인 키. {query, documents:[…≤50], topK?} → {scores:[{index, score}, …], model, skipped, tokens, limits}
// - 키(VOYAGE_API_KEY)는 Worker 비밀값에만 둔다. 키·상류 본문·보낸 글은 응답·오류·로그에 쓰지 않는다(ai-models.js와 같은 원칙).
// - 글과 벡터는 D1·KV·R2에 남기지 않는다. D1에는 날짜·모델·종류별 토큰 수와 요청 수만 쌓는다(`voyage_usage`).
// - 좌표 꼴·네 자리 넘는 숫자·이메일·전화 꼴이 든 글은 상류로 보내지 않는다(앱이 먼저 거르고 서버가 한 번 더 본다). 그 자리는 null이다.
// - 실패는 오류가 아니라 저하다: 429·5xx·타임아웃은 한 번 다시 부르고, 그래도 안 되면 `{vectors:null}`·`{scores:null}`로 답한다.
//   앱은 그때 기기 안 검색 순서 그대로 답한다.
// - 무료 토큰은 모델마다이고 다시 차지 않아서 상한을 건다(CRD1128A02). 하루 상한(전체 합)은 임베딩만 멈춘다.
//   누적 상한은 모델마다다: 임베딩 모델이 닿으면 임베딩이, 리랭크 모델이 닿으면 리랭크가 멈춘다.
// - QTA1124A01 18절: 서버 의미 검색은 유료·베타 전용이다. 무료는 403 pro_required(기기 안 검색만). 판정은 ai-core.hasProAccess 하나.
import { serverSearchDenied } from "./ai-core.js";
import { VOYAGE_CAPS } from "./api-limits.js";
import { json } from "./http.js";

export const EMBED_URL = "https://ai.mongodb.com/v1/embeddings";
export const RERANK_URL = "https://ai.mongodb.com/v1/rerank";

export const VOYAGE_DEFAULTS = Object.freeze({
  embedModel: "voyage-4-lite",
  rerankModel: "rerank-3-lite",
  // 숫자는 한도 표(api-limits.js) 한 곳에만 적는다.
  rpm: VOYAGE_CAPS.rpm,
  tpm: VOYAGE_CAPS.tpm,
  dailyTokenCap: VOYAGE_CAPS.dailyTokens,
  totalTokenCap: VOYAGE_CAPS.totalTokens,
  rerankTotalTokenCap: VOYAGE_CAPS.rerankTotalTokens,
});

export const VOYAGE_LIMITS = Object.freeze({
  batch: 128,        // 한 요청의 글 수(상류 한 번에 보내는 수도 같다)
  textChars: 2_000,
  totalChars: 20_000,
  documents: 50,
  topK: 10,
  timeoutMs: 8_000,
  retryWaitMs: 10_000, // Retry-After가 이보다 길면 기다리지 않고 저하로 답한다(Worker가 오래 붙잡히지 않게)
});

const MODEL = /^[a-z0-9][a-z0-9.-]{1,63}$/;
const positive = (value, fallback) => {
  const number = Number(value);
  return Number.isInteger(number) && number > 0 ? number : fallback;
};
const model = (value, fallback) => (typeof value === "string" && MODEL.test(value.trim()) ? value.trim() : fallback);

/** 키가 있으면 설정, 없으면 null(기능 꺼짐). 모델·한도는 env로만 바꾼다. */
export function voyageConfig(env) {
  const key = typeof env.VOYAGE_API_KEY === "string" ? env.VOYAGE_API_KEY.trim() : "";
  if (!key) return null;
  return {
    key,
    embedModel: model(env.VOYAGE_EMBED_MODEL, VOYAGE_DEFAULTS.embedModel),
    rerankModel: model(env.VOYAGE_RERANK_MODEL, VOYAGE_DEFAULTS.rerankModel),
    rpm: positive(env.VOYAGE_RPM, VOYAGE_DEFAULTS.rpm),
    tpm: positive(env.VOYAGE_TPM, VOYAGE_DEFAULTS.tpm),
    dailyTokenCap: positive(env.VOYAGE_DAILY_TOKEN_CAP, VOYAGE_DEFAULTS.dailyTokenCap),
    totalTokenCap: positive(env.VOYAGE_TOTAL_TOKEN_CAP, VOYAGE_DEFAULTS.totalTokenCap),
    rerankTotalTokenCap: positive(env.VOYAGE_RERANK_TOTAL_TOKEN_CAP, VOYAGE_DEFAULTS.rerankTotalTokenCap),
    // input_type은 실측하지 못한 값이라 400이면 빼고 다시 부른다. 계속 400이면 env로 꺼 둔다.
    inputType: env.VOYAGE_INPUT_TYPE !== "off",
  };
}

// MARK: 보내기 전 거르기

const COORDINATE_PAIR = /-?\d{1,3}\.\d{3,}\s*[,/\s]\s*-?\d{1,3}\.\d{3,}/;
const LONG_DIGITS = /\d{5,}/;
const EMAIL = /[^\s@]+@[^\s@]+\.[^\s@]+/;
const PHONE = /\d{2,4}[-.\s]\d{3,4}[-.\s]\d{4}/;
const CARD = /\d{4}[\s-]\d{4}[\s-]\d{4}/;
const HYPHENED = /\d+(?:-\d+)+/g; // 줄표로 끊어 쓴 계좌·카드. 날짜(2026-11-24, 8자리)는 지나가고 9자리부터 막는다.

/** 상류로 보내도 되는 글인가. 좌표 쌍·네 자리 넘는 숫자(끊어 쓴 카드·계좌 포함)·이메일·전화 꼴이면 false. */
export function sendable(text) {
  if (typeof text !== "string" || !text.trim()) return false;
  if (COORDINATE_PAIR.test(text) || EMAIL.test(text) || PHONE.test(text) || CARD.test(text) || LONG_DIGITS.test(text)) return false;
  return !(text.match(HYPHENED) ?? []).some((run) => run.replace(/-/g, "").length >= 9);
}

// MARK: 상류 호출

const wait = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

/** 한 번 부른다. 본문은 성공했을 때만 읽는다(실패 본문에는 보낸 글이 섞여 올 수 있다). */
async function once(url, key, body, fetcher, timeoutMs) {
  let timer;
  const timeout = new Promise((resolve) => { timer = setTimeout(() => resolve({ timeout: true }), timeoutMs); });
  try {
    const response = await Promise.race([
      fetcher(url, {
        method: "POST",
        headers: { authorization: `Bearer ${key}`, "content-type": "application/json" },
        body: JSON.stringify(body),
        signal: AbortSignal.timeout(timeoutMs),
      }),
      timeout,
    ]);
    if (response.timeout) return { status: 0 };
    if (!response.ok) return { status: response.status, retryAfter: Number(response.headers.get("retry-after")) };
    return { status: 200, value: await response.json().catch(() => null) };
  } catch {
    return { status: 0 };
  } finally {
    clearTimeout(timer);
  }
}

/** 429·5xx·타임아웃만 한 번 다시 부른다. 실패하면 { failed, retryAfter? }. */
async function call(url, key, body, { fetcher = fetch, sleep = wait, timeoutMs = VOYAGE_LIMITS.timeoutMs } = {}) {
  let result = await once(url, key, body, fetcher, timeoutMs);
  const retryable = (status) => status === 0 || status === 429 || status >= 500;
  if (result.status !== 200 && retryable(result.status)) {
    const seconds = Number.isFinite(result.retryAfter) && result.retryAfter > 0 ? result.retryAfter : 0;
    if (seconds * 1000 > VOYAGE_LIMITS.retryWaitMs) return { failed: "rate_limited", retryAfter: Math.ceil(seconds) };
    await sleep(seconds > 0 ? seconds * 1000 : 1_000);
    result = await once(url, key, body, fetcher, timeoutMs);
  }
  if (result.status === 200 && result.value) return { value: result.value };
  if (result.status === 429) {
    const seconds = Number.isFinite(result.retryAfter) && result.retryAfter > 0 ? Math.ceil(result.retryAfter) : 60;
    return { failed: "rate_limited", retryAfter: seconds };
  }
  return { failed: result.status === 400 ? "rejected" : "upstream", status: result.status };
}

const chunks = (list, size) => Array.from({ length: Math.ceil(list.length / size) }, (_, i) => list.slice(i * size, (i + 1) * size));
const tokensOf = (value) => (Number.isFinite(value?.usage?.total_tokens) && value.usage.total_tokens > 0 ? Math.floor(value.usage.total_tokens) : 0);
const isVector = (value) => Array.isArray(value) && value.length > 0 && value.every((n) => typeof n === "number" && Number.isFinite(n));

/**
 * 글을 벡터로. 128개씩 나눠 부르고 결과는 입력 순서 그대로다. 거른 글·빈 글의 자리는 null.
 * 키가 없으면 null. 상류가 실패하면 { vectors: null, reason, tokens, requests }(이미 쓴 토큰은 센다).
 */
export async function embed(env, texts, { inputType, fetcher, sleep, timeoutMs } = {}) {
  const config = voyageConfig(env);
  if (!config) return null;
  const vectors = texts.map(() => null);
  const kept = texts.map((text, index) => ({ text, index })).filter((entry) => sendable(entry.text));
  const skipped = texts.length - kept.length;
  let tokens = 0, requests = 0, dim = null, useInputType = config.inputType && (inputType === "query" || inputType === "document");
  for (const part of chunks(kept, VOYAGE_LIMITS.batch)) {
    const body = { input: part.map((entry) => entry.text.trim()), model: config.embedModel };
    let result = await call(EMBED_URL, config.key, useInputType ? { ...body, input_type: inputType } : body, { fetcher, sleep, timeoutMs });
    requests++;
    if (result.failed === "rejected" && useInputType) {
      useInputType = false;
      result = await call(EMBED_URL, config.key, body, { fetcher, sleep, timeoutMs });
      requests++;
    }
    if (result.failed) return { vectors: null, reason: result.failed, retryAfter: result.retryAfter, model: config.embedModel, tokens, requests };
    tokens += tokensOf(result.value);
    const rows = Array.isArray(result.value.data) ? result.value.data : [];
    if (rows.length !== part.length) return { vectors: null, reason: "upstream", model: config.embedModel, tokens, requests };
    for (const [position, row] of rows.entries()) {
      const at = Number.isInteger(row?.index) && row.index >= 0 && row.index < part.length ? row.index : position;
      if (!isVector(row?.embedding) || (dim !== null && row.embedding.length !== dim)) return { vectors: null, reason: "upstream", model: config.embedModel, tokens, requests };
      dim = row.embedding.length; // 차원은 가정하지 않고 받은 길이를 읽는다
      vectors[part[at].index] = row.embedding;
    }
  }
  return { vectors, model: config.embedModel, dim, skipped, tokens, requests };
}

/**
 * 후보의 순서만 다시 매긴다. 돌려주는 index는 받은 documents의 자리이고, 후보에 없던 것은 만들지 않는다.
 * 키가 없으면 null. 질문이 걸러지거나 보낼 후보가 없으면 상류를 부르지 않는다.
 */
export async function rerank(env, query, documents, { topK = VOYAGE_LIMITS.topK, fetcher, sleep, timeoutMs } = {}) {
  const config = voyageConfig(env);
  if (!config) return null;
  const kept = documents.map((text, index) => ({ text, index })).filter((entry) => sendable(entry.text));
  const skipped = documents.length - kept.length;
  if (!sendable(query) || kept.length === 0) return { scores: null, reason: "filtered", model: config.rerankModel, skipped, tokens: 0, requests: 0 };
  const result = await call(RERANK_URL, config.key, {
    query: query.trim(), documents: kept.map((entry) => entry.text.trim()), model: config.rerankModel, top_k: Math.min(topK, kept.length),
  }, { fetcher, sleep, timeoutMs });
  if (result.failed) return { scores: null, reason: result.failed, retryAfter: result.retryAfter, model: config.rerankModel, skipped, tokens: 0, requests: 1 };
  const seen = new Set();
  const scores = (Array.isArray(result.value.data) ? result.value.data : [])
    .filter((row) => Number.isInteger(row?.index) && row.index >= 0 && row.index < kept.length && Number.isFinite(row.relevance_score) && !seen.has(row.index) && seen.add(row.index))
    .map((row) => ({ index: kept[row.index].index, score: row.relevance_score }))
    .sort((a, b) => b.score - a.score)
    .slice(0, topK);
  return { scores, model: config.rerankModel, skipped, tokens: tokensOf(result.value), requests: 1 };
}

// MARK: 토큰 계정(D1 `voyage_usage`)

export const usageDay = (now) => new Date(now).toISOString().slice(0, 10); // UTC 날짜(서버의 다른 하루 수와 같은 경계)

/** 오늘·누적 토큰 합과 모델별 누적(byModel). 표를 읽지 못하면 null(그때는 상류를 부르지 않는다). */
export async function readUsage(db, now) {
  try {
    const row = await db.prepare("SELECT COALESCE(SUM(tokens), 0) AS total, COALESCE(SUM(CASE WHEN day = ? THEN tokens ELSE 0 END), 0) AS today, COALESCE(SUM(CASE WHEN day = ? THEN requests ELSE 0 END), 0) AS requests FROM voyage_usage")
      .bind(usageDay(now), usageDay(now)).first();
    const models = (await db.prepare("SELECT model, SUM(tokens) AS tokens FROM voyage_usage GROUP BY model").bind().all()).results ?? [];
    const byModel = Object.fromEntries(models.map((entry) => [entry.model, Number(entry.tokens)]));
    return { today: Number(row?.today ?? 0), total: Number(row?.total ?? 0), requests: Number(row?.requests ?? 0), byModel };
  } catch {
    return null;
  }
}

async function record(db, now, modelName, kind, tokens, requests) {
  if (requests <= 0) return;
  try {
    await db.prepare("INSERT INTO voyage_usage(day, model, kind, tokens, requests) VALUES(?,?,?,?,?) ON CONFLICT(day, model, kind) DO UPDATE SET tokens = tokens + excluded.tokens, requests = requests + excluded.requests")
      .bind(usageDay(now), modelName, kind, tokens, requests).run();
  } catch { /* 계정 기록 실패는 응답을 막지 않는다. 다음 요청의 readUsage가 표 문제를 잡는다. */ }
}

// MARK: 라우트

const unprocessable = (error) => json({ error }, 422);
const unavailable = () => json({ error: "unavailable" }, 503);
const isText = (value) => typeof value === "string";
const limitsOf = (config) => ({ rpm: config.rpm, tpm: config.tpm, batch: VOYAGE_LIMITS.batch });

/** 글 목록 검증. 빈 글은 상류에 보내지 않지만 자리는 지킨다. 통과하면 null. */
function checkTexts(list, max) {
  if (!Array.isArray(list) || list.length === 0 || list.length > max || !list.every(isText)) return "bad_texts";
  if (list.some((text) => [...text].length > VOYAGE_LIMITS.textChars)) return "text_too_long";
  if (list.reduce((sum, text) => sum + [...text].length, 0) > VOYAGE_LIMITS.totalChars) return "texts_too_long";
  return list.some((text) => text.trim()) ? null : "bad_texts";
}

const options = (ctx) => ({ fetcher: ctx.env.FETCH ?? fetch, sleep: ctx.env.SLEEP });

/** POST /search/embed */
export async function embedRoute(ctx, body) {
  const config = voyageConfig(ctx.env), db = ctx.env.RELAY_DB;
  if (!config || !db) return unavailable();
  const denied = await serverSearchDenied(ctx);
  if (denied) return denied;
  const texts = body?.texts, inputType = body?.inputType;
  const problem = checkTexts(texts, VOYAGE_LIMITS.batch);
  if (problem) return unprocessable(problem);
  if (inputType !== undefined && inputType !== "query" && inputType !== "document") return unprocessable("bad_input_type");
  const degraded = (reason, extra = {}) => json({ format: "bokki-embed", version: 1, vectors: null, reason, model: config.embedModel, limits: limitsOf(config), ...extra }, 200);
  const usage = await readUsage(db, ctx.now);
  if (!usage) return degraded("accounting_unavailable");
  // 임베딩 상한에 닿으면 임베딩만 멈춘다. 앱은 「의미 색인을 잠시 멈췄어요」 한 줄만 보인다.
  if ((usage.byModel[config.embedModel] ?? 0) >= config.totalTokenCap) return degraded("token_cap", { cap: "total" });
  if (usage.today >= config.dailyTokenCap) return degraded("token_cap", { cap: "daily" });
  const result = await embed(ctx.env, texts, { inputType, ...options(ctx) });
  await record(db, ctx.now, config.embedModel, "embed", result.tokens, result.requests);
  if (!result.vectors) return degraded(result.reason, result.retryAfter ? { retryAfter: result.retryAfter } : {});
  return json({ format: "bokki-embed", version: 1, model: result.model, dim: result.dim, vectors: result.vectors, skipped: result.skipped, tokens: result.tokens, limits: limitsOf(config) }, 200);
}

/** POST /search/rerank */
export async function rerankRoute(ctx, body) {
  const config = voyageConfig(ctx.env), db = ctx.env.RELAY_DB;
  if (!config || !db) return unavailable();
  const denied = await serverSearchDenied(ctx);
  if (denied) return denied;
  const query = body?.query, documents = body?.documents, topK = body?.topK ?? VOYAGE_LIMITS.topK;
  if (!isText(query) || !query.trim() || [...query].length > VOYAGE_LIMITS.textChars) return unprocessable("bad_query");
  const problem = checkTexts(documents, VOYAGE_LIMITS.documents);
  if (problem) return unprocessable(problem === "bad_texts" ? "bad_documents" : problem);
  if (!Number.isInteger(topK) || topK < 1 || topK > VOYAGE_LIMITS.documents) return unprocessable("bad_top_k");
  const degraded = (reason, extra = {}) => json({ format: "bokki-rerank", version: 1, scores: null, reason, model: config.rerankModel, limits: limitsOf(config), ...extra }, 200);
  const usage = await readUsage(db, ctx.now);
  if (!usage) return degraded("accounting_unavailable");
  // 리랭크 모델의 누적 상한. 앱은 점수가 없으면 기기 순서를 그대로 쓴다.
  if ((usage.byModel[config.rerankModel] ?? 0) >= config.rerankTotalTokenCap) return degraded("token_cap", { cap: "total" });
  const result = await rerank(ctx.env, query, documents, { topK, ...options(ctx) });
  await record(db, ctx.now, config.rerankModel, "rerank", result.tokens, result.requests);
  if (!result.scores) return degraded(result.reason, result.retryAfter ? { retryAfter: result.retryAfter } : {});
  return json({ format: "bokki-rerank", version: 1, model: result.model, scores: result.scores, skipped: result.skipped, tokens: result.tokens, limits: limitsOf(config) }, 200);
}
