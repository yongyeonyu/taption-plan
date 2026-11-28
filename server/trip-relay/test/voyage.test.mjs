// VYG1124A01: 의미 검색(Voyage AI 임베딩·리랭크) 중계. 값은 모두 가짜다(진짜 키·글·좌표 없음). 상류는 가짜 fetch만 부른다.
import assert from "node:assert/strict";
import { readFileSync, readdirSync, statSync } from "node:fs";
import { fileURLToPath } from "node:url";
import test from "node:test";
import { EMBED_URL, RERANK_URL, VOYAGE_DEFAULTS, VOYAGE_LIMITS, embed, rerank, sendable, voyageConfig } from "../src/voyage.js";
import { handle } from "../src/index.js";
import { FakeD1 } from "./fake-d1.mjs";
import { makeEnv } from "./fakes.mjs";

const ORIGIN = "https://relay.example.com";
const KEY = "fake-voyage-key-for-tests-only";
const randomKey = () => Buffer.from(crypto.getRandomValues(new Uint8Array(32))).toString("base64url");
const req = (path, method = "GET", body, key) => new Request(`${ORIGIN}${path}`, {
  method,
  headers: { ...(key ? { authorization: `Bearer ${key}` } : {}), "content-type": "application/json" },
  body: body === undefined ? undefined : JSON.stringify(body),
});
const send = (env, ...args) => handle(req(...args), env);

/** 가짜 상류. 글마다 [글 길이, 순번] 두 칸짜리 벡터를 주고, 리랭크는 뒤 문서일수록 높은 점수를 준다. */
function upstream({ fail = [], tokens = 7, headers = {} } = {}) {
  const calls = [];
  const queue = [...fail];
  const fetcher = async (url, init) => {
    const body = JSON.parse(init.body);
    calls.push({ url: String(url), headers: init.headers, body });
    const status = queue.shift();
    if (status === "throw") throw new Error("network down: " + init.body);
    if (status) return new Response(JSON.stringify({ detail: "echo " + init.body + " " + init.headers.authorization }), { status, headers });
    if (String(url) === RERANK_URL) {
      const data = body.documents.map((_, index) => ({ index, relevance_score: (index + 1) / 100 })).reverse().slice(0, body.top_k);
      return new Response(JSON.stringify({ data, usage: { total_tokens: tokens } }), { status: 200 });
    }
    const data = body.input.map((text, index) => ({ index, embedding: [text.length, index] }));
    return new Response(JSON.stringify({ data, model: body.model, usage: { total_tokens: tokens } }), { status: 200 });
  };
  return { calls, fetcher };
}

const sleeps = () => { const waited = []; return { waited, sleep: async (ms) => { waited.push(ms); } }; };

async function setup(extra = {}, up = upstream()) {
  const pause = sleeps();
  const made = makeEnv({ VOYAGE_API_KEY: KEY, RELAY_DB: new FakeD1(), FETCH: up.fetcher, SLEEP: pause.sleep, ...extra });
  const owner = randomKey();
  await send(made.env, "/register", "POST", {}, owner);
  // QTA1124A01 18절: 서버 의미 검색은 유료·베타 전용이라 이 시험의 사용자는 Pro로 둔다(무료 403은 아래 따로 본다).
  if (made.env.RELAY_DB && !extra.free) {
    await send(made.env, "/ai/quota", "GET", undefined, owner);
    made.env.RELAY_DB.db.prepare("UPDATE user_ai_quotas SET plan = 'pro'").run();
  }
  return { ...made, owner, up, pause, db: made.env.RELAY_DB };
}
const usageRows = (db) => db.db.prepare("SELECT day, model, kind, tokens, requests FROM voyage_usage ORDER BY kind").all().map((row) => ({ ...row }));

// 7절 1
test("예전 Voyage 주소는 서버·콘솔·앱 소스 어디에도 없다", () => {
  const forbidden = ["api", "voyageai", "com"].join(".");
  const root = fileURLToPath(new URL("../../../", import.meta.url));
  const skip = new Set(["node_modules", ".git", ".wrangler", "build", "DerivedData", ".build"]);
  const hits = [];
  const walk = (dir) => {
    for (const name of readdirSync(dir)) {
      if (skip.has(name)) continue;
      const path = `${dir}/${name}`;
      const info = statSync(path, { throwIfNoEntry: false });
      if (!info) continue;
      if (info.isDirectory()) walk(path);
      else if (/\.(js|mjs|json|toml|sql|md|swift|plist|xcconfig|html|css|py|sh)$/.test(name) && info.size < 4_000_000 && readFileSync(path, "utf8").includes(forbidden)) hits.push(path);
    }
  };
  // 지시서 원문(pickle-bridge)은 「쓰지 말라」고 그 주소를 적어 둔 문서라 보지 않는다.
  for (const dir of ["server/trip-relay", "tools/admin-console", "TaptionPlan", "Packages", "docs"]) {
    if (statSync(root + dir, { throwIfNoEntry: false })) walk(root + dir);
  }
  assert.deepEqual(hits, []);
  assert.equal(new URL(EMBED_URL).host, "ai.mongodb.com");
  assert.equal(new URL(RERANK_URL).host, "ai.mongodb.com");
});

// 7절 2
test("128개를 넘으면 128개씩 나눠 부르고 결과 순서는 입력 순서와 같다", async () => {
  const up = upstream();
  const texts = Array.from({ length: 300 }, (_, i) => "가".repeat((i % 50) + 1) + ` 글 ${i % 7}`);
  const result = await embed({ VOYAGE_API_KEY: KEY }, texts, { inputType: "document", fetcher: up.fetcher });
  assert.deepEqual(up.calls.map((call) => call.body.input.length), [128, 128, 44]);
  assert.ok(up.calls.every((call) => call.url === EMBED_URL && call.body.model === VOYAGE_DEFAULTS.embedModel && call.body.input_type === "document"));
  assert.equal(result.vectors.length, 300);
  for (const [i, vector] of result.vectors.entries()) assert.deepEqual(vector, [texts[i].length, i % 128], `#${i}`);
  assert.deepEqual([result.dim, result.tokens, result.requests, result.skipped], [2, 21, 3, 0]);
});

test("상류가 순서를 섞어 줘도 index로 제자리에 놓고, 차원은 받은 길이를 읽는다", async () => {
  const fetcher = async (url, init) => {
    const input = JSON.parse(init.body).input;
    return new Response(JSON.stringify({ data: input.map((text, index) => ({ index, embedding: [text.length, 0, 0] })).reverse(), usage: { total_tokens: 3 } }), { status: 200 });
  };
  const result = await embed({ VOYAGE_API_KEY: KEY }, ["하나", "둘둘둘", "셋셋셋셋"], { fetcher });
  assert.deepEqual(result.vectors.map((v) => v[0]), [2, 3, 4]);
  assert.equal(result.dim, 3);
});

test("input_type을 상류가 400으로 거절하면 빼고 한 번 더 부른다", async () => {
  const up = upstream({ fail: [400] });
  const result = await embed({ VOYAGE_API_KEY: KEY }, ["조용한 카페"], { inputType: "query", fetcher: up.fetcher });
  assert.equal(up.calls.length, 2);
  assert.equal(up.calls[0].body.input_type, "query");
  assert.equal("input_type" in up.calls[1].body, false);
  assert.equal(result.vectors.length, 1);
  const off = upstream();
  await embed({ VOYAGE_API_KEY: KEY, VOYAGE_INPUT_TYPE: "off" }, ["조용한 카페"], { inputType: "query", fetcher: off.fetcher });
  assert.equal("input_type" in off.calls[0].body, false);
});

// 7절 3
test("글 2,000자 초과·합계 20,000자 초과·빈 배열·129개는 422이고 상류를 부르지 않는다", async () => {
  const { env, owner, up } = await setup();
  const post = (body) => send(env, "/search/embed", "POST", body, owner);
  for (const body of [
    {}, { texts: [] }, { texts: "글" }, { texts: [1, 2] }, { texts: ["", "   "] },
    { texts: ["가".repeat(VOYAGE_LIMITS.textChars + 1)] },
    { texts: Array.from({ length: 11 }, () => "가".repeat(1_900)) },
    { texts: Array.from({ length: VOYAGE_LIMITS.batch + 1 }, (_, i) => `글 ${i % 9}`) },
    { texts: ["글"], inputType: "other" },
  ]) assert.equal((await post(body)).status, 422, JSON.stringify(body).slice(0, 60));
  const rank = (body) => send(env, "/search/rerank", "POST", body, owner);
  for (const body of [
    { documents: ["가"] }, { query: "  ", documents: ["가"] }, { query: "질문", documents: [] },
    { query: "가".repeat(2_001), documents: ["가"] },
    { query: "질문", documents: Array.from({ length: VOYAGE_LIMITS.documents + 1 }, (_, i) => `후보 ${i % 9}`) },
    { query: "질문", documents: ["가".repeat(2_001)] },
    { query: "질문", documents: ["가"], topK: 0 }, { query: "질문", documents: ["가"], topK: 51 },
  ]) assert.equal((await rank(body)).status, 422, JSON.stringify(body).slice(0, 60));
  assert.equal(up.calls.length, 0);
  const ok = await post({ texts: ["가".repeat(VOYAGE_LIMITS.textChars), "나"], inputType: "document" });
  assert.equal(ok.status, 200);
  assert.equal(up.calls.length, 1);
});

// 7절 4
test("좌표 꼴·네 자리 넘는 숫자·이메일·전화 꼴이 든 글은 상류 본문에 없다", async () => {
  const blocked = ["집 근처 12.345678, 98.765432 카페", "계좌 000-111-222333 이체", "카드 1111 2222 3333 4444", "12345 번 결제", "someone@example.com 에게", "전화 000-0000-0000"];
  for (const text of blocked) assert.equal(sendable(text), false, text);
  for (const text of ["비 오는 날 갔던 조용한 카페", "2026-11-24 점심 12,000원", "3층 201호 회의", "커피 4500원"]) assert.equal(sendable(text), true, text);

  const { env, owner, up } = await setup();
  const texts = ["비 오는 날 카페", ...blocked, "", "저녁 산책"];
  const response = await send(env, "/search/embed", "POST", { texts, inputType: "document" }, owner);
  assert.equal(response.status, 200);
  const body = await response.json();
  assert.deepEqual(up.calls[0].body.input, ["비 오는 날 카페", "저녁 산책"]);
  assert.deepEqual(body.vectors.map((v) => v !== null), [true, false, false, false, false, false, false, false, true]);
  assert.equal(body.skipped, 7);
  const sentUp = JSON.stringify(up.calls.map((call) => call.body));
  for (const fragment of ["12.345678", "98.765432", "222333", "3333 4444", "12345", "example.com", "000-0000-0000"]) assert.equal(sentUp.includes(fragment), false, fragment);

  const ranked = await send(env, "/search/rerank", "POST", { query: "조용한 카페", documents: ["첫 후보", blocked[0], "셋째 후보", blocked[4]] }, owner);
  const scores = (await ranked.json()).scores;
  assert.deepEqual(up.calls[1].body.documents, ["첫 후보", "셋째 후보"]);
  assert.deepEqual(scores.map((row) => row.index), [2, 0], "점수의 index는 받은 documents의 자리이고, 거른 후보는 나오지 않는다");
  // 질문이 걸러지면 상류를 부르지 않고 저하로 답한다.
  const filtered = await send(env, "/search/rerank", "POST", { query: blocked[0], documents: ["첫 후보"] }, owner);
  assert.deepEqual([filtered.status, (await filtered.json()).scores], [200, null]);
  assert.equal(up.calls.length, 2);
});

test("리랭크는 순서만 바꾼다: 후보 밖 index·중복·점수 없는 줄은 버리고 topK만 준다", async () => {
  const fetcher = async () => new Response(JSON.stringify({
    data: [{ index: 1, relevance_score: 0.2 }, { index: 9, relevance_score: 0.99 }, { index: 0, relevance_score: 0.9 }, { index: 0, relevance_score: 0.5 }, { index: 2 }],
    usage: { total_tokens: 11 },
  }), { status: 200 });
  const result = await rerank({ VOYAGE_API_KEY: KEY }, "질문", ["가", "나", "다"], { topK: 2, fetcher });
  assert.deepEqual(result.scores, [{ index: 0, score: 0.9 }, { index: 1, score: 0.2 }]);
  assert.equal(result.tokens, 11);
});

// 7절 5
test("429는 Retry-After만큼 기다려 한 번만 다시 부르고, 계속 실패하면 저하로 답한다", async () => {
  const once = upstream({ fail: [429], headers: { "retry-after": "2" } });
  const pause = sleeps();
  const ok = await embed({ VOYAGE_API_KEY: KEY }, ["카페"], { fetcher: once.fetcher, sleep: pause.sleep });
  assert.equal(once.calls.length, 2);
  assert.deepEqual(pause.waited, [2_000]);
  assert.equal(ok.vectors.length, 1);

  // 연속 실패: 요청마다 두 번(첫 호출 + 재시도 1회)만 부르고 저하로 답한다. 세 번 이어져도 502가 아니다.
  const { env, owner, up } = await setup({}, upstream({ fail: [429, 429, 500, 503, "throw", "throw", 429, 500] }));
  for (const [path, body, field] of [
    ["/search/embed", { texts: ["카페"] }, "vectors"], ["/search/embed", { texts: ["카페"] }, "vectors"],
    ["/search/embed", { texts: ["카페"] }, "vectors"], ["/search/rerank", { query: "질문", documents: ["가", "나"] }, "scores"],
  ]) {
    const response = await send(env, path, "POST", body, owner);
    assert.equal(response.status, 200);
    const out = await response.json();
    assert.equal(out[field], null);
    assert.ok(["rate_limited", "upstream"].includes(out.reason));
  }
  assert.equal(up.calls.length, 8);

  // Retry-After가 길면 기다리지 않고 바로 저하로 답하며, 앱이 물러설 초를 알려 준다.
  const long = upstream({ fail: [429], headers: { "retry-after": "45" } });
  const waited = sleeps();
  const slow = await embed({ VOYAGE_API_KEY: KEY }, ["카페"], { fetcher: long.fetcher, sleep: waited.sleep });
  assert.deepEqual([slow.vectors, slow.reason, slow.retryAfter, long.calls.length, waited.waited.length], [null, "rate_limited", 45, 1, 0]);
});

test("상류가 답하지 않으면 타임아웃 뒤 한 번 더 부르고 저하로 답한다", async () => {
  let calls = 0;
  const fetcher = () => { calls++; return new Promise(() => {}); };
  const result = await rerank({ VOYAGE_API_KEY: KEY }, "질문", ["가"], { fetcher, sleep: async () => {}, timeoutMs: 20 });
  assert.deepEqual([result.scores, result.reason, calls], [null, "upstream", 2]);
  assert.equal(VOYAGE_LIMITS.timeoutMs, 8_000);
});

// 7절 6
test("키가 없으면 503 unavailable이고 상류를 부르지 않는다. 주인 키가 아니면 못 부른다", async () => {
  const up = upstream();
  const { env, owner } = await setup({ VOYAGE_API_KEY: undefined }, up);
  for (const [path, body] of [["/search/embed", { texts: ["카페"] }], ["/search/rerank", { query: "질문", documents: ["가"] }]]) {
    const response = await send(env, path, "POST", body, owner);
    assert.deepEqual([response.status, await response.json()], [503, { error: "unavailable" }]);
  }
  assert.equal(await embed({}, ["카페"], { fetcher: up.fetcher }), null);
  assert.equal(await rerank({ VOYAGE_API_KEY: "  " }, "질문", ["가"], { fetcher: up.fetcher }), null);
  assert.equal(voyageConfig({}), null);

  const keyed = await setup({}, up);
  assert.equal((await send(keyed.env, "/search/embed", "POST", { texts: ["카페"] })).status, 401);
  const search = randomKey();
  await send(keyed.env, "/register", "POST", { purpose: "search" }, search);
  assert.equal((await send(keyed.env, "/search/embed", "POST", { texts: ["카페"] }, search)).status, 403);
  assert.equal((await send(keyed.env, "/search/rerank", "POST", { query: "질문", documents: ["가"] }, search)).status, 403);
  assert.equal((await send(keyed.env, "/search/embed", "GET", undefined, keyed.owner)).status, 405);
  // D1이 없으면 토큰을 셀 수 없으므로 켜지 않는다.
  const noDb = await setup({ RELAY_DB: undefined }, up);
  assert.equal((await send(noDb.env, "/search/embed", "POST", { texts: ["카페"] }, noDb.owner)).status, 503);
  assert.equal(up.calls.length, 0);
});

// 7절 7
test("usage.total_tokens가 D1에 쌓이고, 하루·누적 상한에서는 임베딩만 멈추고 리랭크는 계속한다", async () => {
  const { env, clock, owner, up, db } = await setup({ VOYAGE_DAILY_TOKEN_CAP: "20", VOYAGE_TOTAL_TOKEN_CAP: "30" }, upstream({ tokens: 9 }));
  const embedOnce = () => send(env, "/search/embed", "POST", { texts: ["카페", "산책"] }, owner);
  const rankOnce = () => send(env, "/search/rerank", "POST", { query: "질문", documents: ["가", "나"] }, owner);
  assert.equal((await (await embedOnce()).json()).tokens, 9);
  await embedOnce();
  await rankOnce();
  const day = new Date(clock.now).toISOString().slice(0, 10);
  assert.deepEqual(usageRows(db), [
    { day, model: VOYAGE_DEFAULTS.embedModel, kind: "embed", tokens: 18, requests: 2 },
    { day, model: VOYAGE_DEFAULTS.rerankModel, kind: "rerank", tokens: 9, requests: 1 },
  ]);
  // 27 ≥ 20: 하루 상한. 임베딩은 상류를 부르지 않고 멈춘다.
  const before = up.calls.length;
  const capped = await embedOnce();
  assert.equal(capped.status, 200);
  assert.deepEqual((({ vectors, reason, cap }) => ({ vectors, reason, cap }))(await capped.json()), { vectors: null, reason: "token_cap", cap: "daily" });
  assert.equal(up.calls.length, before);
  const ranked = await rankOnce();
  assert.equal((await ranked.json()).scores.length, 2, "리랭크는 계속한다");
  assert.equal(up.calls.length, before + 1);
  // 다음 날: 하루 수는 0부터지만 임베딩 모델의 누적(36)이 30에 닿으면 다시 멈춘다. 리랭크 토큰은 이 상한에 넣지 않는다.
  clock.now += 86_400_000;
  assert.equal((await (await embedOnce()).json()).vectors.length, 2);
  assert.equal((await (await embedOnce()).json()).vectors.length, 2, "임베딩 누적 27 < 30(합계는 45)");
  const total = await embedOnce();
  assert.deepEqual((({ vectors, reason, cap }) => ({ vectors, reason, cap }))(await total.json()), { vectors: null, reason: "token_cap", cap: "total" });
  assert.equal((await (await rankOnce()).json()).scores.length, 2);
  // 표에는 글·벡터·사용자 칸이 없다.
  assert.deepEqual(db.db.prepare("PRAGMA table_info(voyage_usage)").all().map((column) => column.name), ["day", "model", "kind", "tokens", "requests"]);
});

test("표가 없으면(마이그레이션 전) 상류를 부르지 않고 저하로 답한다", async () => {
  const { env, owner, up, db } = await setup();
  db.db.exec("DROP TABLE voyage_usage");
  const response = await send(env, "/search/embed", "POST", { texts: ["카페"] }, owner);
  assert.deepEqual([response.status, (await response.json()).reason], [200, "accounting_unavailable"]);
  const ranked = await send(env, "/search/rerank", "POST", { query: "질문", documents: ["가"] }, owner);
  assert.deepEqual([ranked.status, (await ranked.json()).scores], [200, null]);
  assert.equal(up.calls.length, 0);
});

// 7절 8
test("응답·오류 본문·로그·저장소에 키와 보낸 글이 없다", async () => {
  const logged = [];
  const original = { log: console.log, warn: console.warn, error: console.error };
  for (const name of Object.keys(original)) console[name] = (...args) => logged.push(args.map(String).join(" "));
  try {
    const secret = "비밀스러운 메모 한 줄";
    const { env, owner, up, db } = await setup({}, upstream({ fail: [500, 500, 401, "throw", "throw"] }));
    const bodies = [];
    for (const [path, body] of [
      ["/search/embed", { texts: [secret] }], ["/search/embed", { texts: [secret] }], ["/search/rerank", { query: secret, documents: [secret] }],
      ["/search/embed", { texts: [secret] }], ["/search/rerank", { query: secret, documents: [secret, "다른 후보"] }],
    ]) {
      const response = await send(env, path, "POST", body, owner);
      assert.equal(response.status, 200);
      bodies.push(await response.text());
    }
    assert.ok(up.calls.every((call) => call.headers.authorization === `Bearer ${KEY}`), "키는 상류 헤더에만 간다");
    const stored = JSON.stringify(db.db.prepare("SELECT * FROM voyage_usage").all()) + JSON.stringify(db.rows());
    for (const text of [...bodies, ...logged, stored]) {
      assert.equal(text.includes(KEY), false);
      assert.equal(text.includes(secret), false);
    }
    assert.match(bodies.at(-1), /"scores":\[/);
  } finally {
    Object.assign(console, original);
  }
});

// CRD1128A02(G2): 리랭크 모델에도 누적 상한. 다른 모델의 토큰은 세지 않는다.
test("리랭크 누적 상한에 닿으면 상류를 부르지 않고 점수 없이 답하며, 임베딩은 계속한다", async () => {
  const { env, owner, up, db } = await setup({ VOYAGE_RERANK_TOTAL_TOKEN_CAP: "10" }, upstream({ tokens: 9 }));
  db.db.prepare("INSERT INTO voyage_usage(day, model, kind, tokens, requests) VALUES(?,?,?,?,?)").run("2026-11-01", "rerank-old", "rerank", 500, 1);
  const rankOnce = () => send(env, "/search/rerank", "POST", { query: "질문", documents: ["가", "나"] }, owner);
  assert.equal((await (await rankOnce()).json()).scores.length, 2);
  assert.equal((await (await rankOnce()).json()).scores.length, 2, "9 < 10");
  const before = up.calls.length;
  const capped = await rankOnce();
  assert.equal(capped.status, 200);
  assert.deepEqual((({ scores, reason, cap }) => ({ scores, reason, cap }))(await capped.json()), { scores: null, reason: "token_cap", cap: "total" });
  assert.equal(up.calls.length, before);
  assert.equal((await (await send(env, "/search/embed", "POST", { texts: ["카페"] }, owner)).json()).vectors.length, 1);
  assert.equal(voyageConfig({ VOYAGE_API_KEY: KEY }).rerankTotalTokenCap, 150_000_000);
});
