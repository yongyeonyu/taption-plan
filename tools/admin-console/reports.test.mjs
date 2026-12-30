import test from "node:test";
import assert from "node:assert/strict";
import { createHash, randomUUID } from "node:crypto";
import { mkdtempSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { readReports } from "./reports.mjs";

const dir = mkdtempSync(join(tmpdir(), "plan-reports-"));
process.env.ADMIN_CONSOLE_KEYS = join(dir, "keys", "test.json");
process.env.ADMIN_CONSOLE_CONFIG = join(dir, "config.json");
process.env.ADMIN_CONSOLE_KEYS_LEGACY = join(dir, "legacy.json");
const { createConsole } = await import("./server.mjs");
const id = randomUUID().toUpperCase();
const key = randomUUID();
const request = (params, fetcher, options) =>
  readReports(new URLSearchParams(params), { project: "123", key, host: "us.i.posthog.com", fetcher, ...options });
const respond = results => async () => Response.json({ results });
const chunk = (n, text, total = 3) => [n, total, Buffer.byteLength(text), createHash("sha256").update(text).digest("hex"), text];

test("연습·설정 전·잘못된 조회 조건·지정 리전 외 호스트는 요청하지 않는다", async () => {
  let calls = 0;
  const send = () => { calls++; };
  assert.equal((await request({}, send, { dryRun: true })).state, "practice");
  assert.equal((await request({}, send, { key: "" })).state, "setup");
  assert.equal((await request({}, send, { host: "us.posthog.com.example.org" })).status, 422);
  for (const params of [{ kind: "other" }, { kind: "toString" }, { days: 2 }, { id }, { kind: "log", id: "a' OR 1=1" }, { part: 1 }, { page: -1 }])
    assert.equal((await request(params, send)).status, 400);
  assert.equal(calls, 0);
});

test("목록은 Plan만 전송 단위로 묶고 식별자·원본·제보 본문 없이 40건씩 읽는다", async () => {
  const rows = [
    ["plan_diagnostics_log", id, 100, "1.0", "123", null, "기기", 3, 2],
    ["plan_icon_request", id, 90, "1.0", null, "124", ...Array(9).fill(null), "fix"],
    ["plan_diagnostics_raw_meta", id, 80, ...Array(6).fill(null), 750],
    ["feature_used", id, 70, ...Array(9).fill(null), "import"],
    ...Array.from({ length: 37 }, () => ["error", randomUUID(), 60]),
  ];
  const result = await request({ days: 30 }, async (url, options) => {
    assert.equal(url, "https://eu.posthog.com/api/projects/123/query/");
    assert.equal(options.redirect, "error");
    assert.equal(options.headers.authorization, "Bearer " + key);
    const { query } = JSON.parse(options.body);
    assert.equal(query.kind, "HogQLQuery");
    assert.match(query.query, /properties.app = 'bokki-plan'/);
    assert.match(query.query, /GROUP BY event, report_id/);
    assert.match(query.query, /INTERVAL 30 DAY/);
    assert.match(query.query, /LIMIT 41/);
    assert.doesNotMatch(query.query, /OFFSET|HAVING/);
    assert.doesNotMatch(query.query, /raw_batch|log_text|distinct_id|merchant|\.note|\.places|\.travel|latitude|longitude/);
    return Response.json({ results: rows });
  }, { host: "eu.i.posthog.com" });
  assert.equal(result.items.length, 40);
  assert.equal(result.next, [60, rows[39][1], "error"].join("."));
  assert.deepEqual(result.items.slice(0, 4).map(i => i.kind), ["log", "icon", "raw", "error"]);
  assert.equal(result.items[0].count, 2);
  assert.equal(result.items[1].build, "124");
  assert.equal(result.items[1].request, "fix");
  assert.equal(result.items[2].samples, 750);
  assert.equal(result.items[3].feature, "import");
});

test("같은 시각의 마지막 묶음 뒤에서 이어 읽고 위조된 조회 조건은 거절한다", async () => {
  const cursor = [100, id, "plan_diagnostics_log"].join(".");
  let sql;
  const data = await request({ cursor }, async (_, options) => {
    sql = JSON.parse(options.body).query.query;
    return Response.json({ results: [] });
  });
  assert.equal(data.next, null);
  assert.ok(sql.includes(`< (100, '${id}', 'plan_diagnostics_log')`));
  assert.match(sql, /HAVING .*report_id, event/);
  assert.doesNotMatch(sql, /OFFSET/);
  for (const bad of ["", cursor + ".extra", cursor + "'", "0.bad.error", "9999." + id + ".other"]) {
    assert.equal((await request({ cursor: bad }, respond([]))).status, 400);
  }
});

test("사용자 제보만 볼 때 자동 오류는 제외하고 개별 전송 자료에만 상세를 허용한다", async () => {
  let sql;
  const result = await request({ kind: "manual" }, async (_, options) => {
    sql = JSON.parse(options.body).query.query;
    return Response.json({ results: [] });
  });
  assert.equal(result.state, "ready");
  assert.match(sql, /plan_diagnostics_log/);
  assert.match(sql, /plan_icon_request/);
  assert.doesNotMatch(sql, /feature_used|event = 'error'/);
  assert.equal((await request({ kind: "manual", id }, respond([]))).status, 400);
});

test("90일 전의 아이콘 요청도 같은 기간의 상세에서 읽는다", async () => {
  const queries = [];
  const fetcher = async (_, options) => {
    queries.push(JSON.parse(options.body).query.query);
    return Response.json({ results: [] });
  };
  await request({ kind: "icon", days: 90 }, fetcher);
  await request({ kind: "icon", id }, fetcher);
  assert.match(queries[0], /INTERVAL 90 DAY/);
  assert.match(queries[1], /INTERVAL 91 DAY/);
  assert.equal((await request({ days: 91 }, fetcher)).status, 400);
});

test("역순·재전송·누락·8조각 뒤 한글 로그를 검증해 순서대로 보여 준다", async () => {
  const params = { kind: "log", id };
  const result = await request(params, respond([chunk(2, "끝"), chunk(0, "시작"), chunk(2, "끝")]));
  assert.deepEqual(result.parts, ["시작", null, "끝"]);
  const last = await request({ ...params, part: 8 }, respond([chunk(8, "완료", 9)]));
  assert.deepEqual(last.parts, ["완료"]);
  assert.deepEqual(await request({ ...params, part: 8 }, respond([])), { missing: true, part: 8 });
  for (const rows of [[chunk(0, "가"), chunk(0, "나")], [[0, 1, 3, "invalid", "가"]], [chunk(5, "오류")]]) {
    assert.equal((await request(params, respond(rows))).status, 502);
  }
});

test("원본 전송은 표본을 읽지 않고 기기 생략과 묶음 누락을 구분한다", async () => {
  const meta = ["plan_diagnostics_raw_meta", null, 2, 30, 2, "true", null, null, null, 300, null, null, null, 2];
  const batch = n => ["plan_diagnostics_raw_batch", n, null, null, null, null, 15, 2, 150, null, 1, 1, 1];
  const params = { kind: "raw", id };
  const raw = await request(params, async (_, options) => {
    const sql = JSON.parse(options.body).query.query;
    assert.match(sql, /GROUP BY event, toInt\(properties.batch\)/);
    assert.doesNotMatch(sql, /properties\.samples\b|distinct_id|\.places|\.travel|\.actuals|latitude|longitude/);
    return Response.json({ results: [meta, batch(0)] });
  });
  assert.equal(raw.fields[0][1], "표본 15개 미수신");
  assert.equal(raw.complete, false);
  assert.equal(raw.fields[1][1], "1 / 2");
  assert.equal(raw.fields[2][1], "15 / 30");
  assert.equal(raw.fields.at(-1)[1], "예");
  assert.equal((await request(params, respond([batch(1), meta, batch(0)]))).fields[0][1], "전송 수량 일치");
  assert.equal((await request(params, respond([meta.with(13, 1), batch(0), batch(1)]))).complete, false);
  assert.equal((await request(params, respond([meta.with(9, 301), batch(0), batch(1)]))).complete, false);
  assert.equal((await request(params, respond([meta, batch(0).with(10, 2)]))).status, 502);
  assert.equal((await request(params, respond([meta, batch(0), batch(0)]))).status, 502);
  assert.equal((await request(params, respond([meta, batch(2)]))).status, 502);
  assert.equal((await request(params, respond([batch(0)]))).status, 404);
});

test("상세는 종류별 필드만 반환하고 빈 응답과 잘못된 데이터는 구분한다", async () => {
  const icon = await request({ kind: "icon", id }, respond([["테스트", "none", "bag", "요청"]]));
  assert.deepEqual(icon.fields.at(-1), ["메모", "요청"]);
  assert.equal((await request({ kind: "error", id }, respond([]))).status, 404);
  assert.equal((await request({}, respond(null))).status, 502);
  assert.deepEqual((await request({}, respond([]))).items, []);
});

test("인증·권한·한도·통신 오류에 원격 응답과 키를 노출하지 않는다", async () => {
  for (const code of [401, 403, 404, 429, 500, 0]) {
    const result = await request({}, async () => {
      if (!code) throw Error(key);
      return new Response(key, { status: code });
    });
    assert.equal(result.status, 502);
    assert.ok(!JSON.stringify(result).includes(key));
    if (code === 403) assert.match(result.body.error, /Query Read/);
  }
});

test("관리자 인증·키 입력 검사·로컬 저장·조회·캐시 금지", async t => {
  const port = 18758, token = randomUUID(), url = `http://127.0.0.1:${port}`;
  const server = createConsole({ port, token, fetcher: respond([]) });
  await new Promise(resolve => server.listen(port, "127.0.0.1", resolve));
  t.after(() => server.close());
  const headers = { "x-admin-token": token, "content-type": "application/json" };
  const get = () => fetch(url + "/api/reports", { headers });
  const save = (name, value) => fetch(url + "/api/keys/set", { method: "POST", headers, body: JSON.stringify({ name, value }) });
  assert.equal((await fetch(url + "/api/reports")).status, 401);
  assert.equal((await (await get()).json()).state, "setup");
  assert.equal((await save("POSTHOG_PROJECT_ID", "bad")).status, 422);
  assert.equal((await save("POSTHOG_QUERY_API_KEY", "phc_" + key)).status, 422);
  assert.equal((await save("POSTHOG_PROJECT_ID", "123")).status, 200);
  const view = await (await save("POSTHOG_QUERY_API_KEY", key)).json();
  assert.ok(!JSON.stringify(view).includes(key));
  const credential = view.keys.find(k => k.name === "POSTHOG_QUERY_API_KEY");
  assert.equal(credential.where, "mac");
  assert.deepEqual(credential.apply.commands, []);
  const result = await get();
  assert.equal(result.headers.get("cache-control"), "no-store");
  assert.equal((await result.json()).state, "ready");
});
