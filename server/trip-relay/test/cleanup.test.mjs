// CLN1124A01(리뷰 S7): 하루 한 번 cron이 만료 행·보관 기간이 지난 행만 지운다. 진짜 SQL(FakeD1) 위에서 돈다. 값은 모두 가짜다.
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import worker from "../src/index.js";
import { AI_TASK_KEEP_DAYS, CLEANUP_LIMITS, cleanupJobs, runCleanup } from "../src/cleanup.js";
import { CLASSIFIER_LIMITS } from "../src/classifier.js";
import { TOMBSTONE } from "../src/d1kv.js";
import { MERCHANT_LIMITS } from "../src/merchants.js";
import { REPORT_LIMITS } from "../src/api-usage.js";
import { FakeD1 } from "./fake-d1.mjs";
import { MemoryKV } from "./fakes.mjs";

const NOW = Date.parse("2026-11-24T18:17:00Z");
const DAY = 86_400_000;
const day = (ms) => new Date(ms).toISOString().slice(0, 10);
const keys = (db, table, column) => db.db.prepare(`SELECT ${column} AS k FROM ${table} ORDER BY ${column}`).all().map((row) => row.k);
const insert = (db, sql, ...args) => db.db.prepare(sql).run(...args);

function seed() {
  const db = new FakeD1();
  // kv_entries: 지난 만료·바로 지금 만료(읽기도 「없음」)·아직 남은 것·만료 없는 것·만료 없는 표식·지난 표식.
  for (const [key, value, at] of [["kv:gone", "v", NOW - 1], ["kv:edge", "v", NOW], ["kv:live", "v", NOW + 1], ["kv:forever", "v", null], ["kv:mark-forever", TOMBSTONE, null], ["kv:mark-gone", TOMBSTONE, NOW - DAY]]) {
    insert(db, "INSERT INTO kv_entries(key, value, expires_at) VALUES(?,?,?)", key, value, at);
  }
  const year = CLASSIFIER_LIMITS.retentionMs;
  for (const [id, at] of [["old", NOW - year - 1], ["edge", NOW - year], ["new", NOW - DAY]]) {
    insert(db, "INSERT INTO misclass_samples(id, owner, received_at, rule_version, body) VALUES(?,?,?,?,?)", id, "o".repeat(64), at, "r1", "{}");
  }
  for (const [name, at] of [["가짜가게오래", NOW - MERCHANT_LIMITS.retentionMs - 1], ["가짜가게최근", NOW - DAY]]) {
    insert(db, "INSERT INTO unknown_merchants(name, owner, hits, first_at, last_at) VALUES(?,?,?,?,?)", name, "o".repeat(64), 1, at, at);
  }
  const keep = REPORT_LIMITS.keepDays;
  for (const d of [day(NOW - (keep + 1) * DAY), day(NOW - keep * DAY), day(NOW)]) {
    insert(db, "INSERT INTO device_usage_daily(owner_hash, day, api, count, updated_at) VALUES(?,?,?,?,?)", "u".repeat(64), d, "algolia_search", 3, NOW);
    insert(db, "INSERT INTO device_ai_route_daily(owner_hash, day, route, reason, count, updated_at) VALUES(?,?,?,?,?,?)", "u".repeat(64), d, "on_device", "expense", 2, NOW);
  }
  const old = NOW - (AI_TASK_KEEP_DAYS + 1) * DAY, recent = NOW - (AI_TASK_KEEP_DAYS - 1) * DAY;
  for (const [id, status, at, claimUntil] of [
    ["req_doneOld000000001", "done", old, null], ["req_failOld000000001", "failed", old, null], ["req_doneNew000000001", "done", recent, null],
    ["req_pendOld000000001", "pending", old, null], ["req_claimExpired00001", "claimed", old, old + 60_000], ["req_claimLive0000001", "claimed", old, NOW + 60_000],
  ]) {
    insert(db, "INSERT INTO ai_tasks(req_id, user_id, task_type, status, claim_until, created_at, updated_at) VALUES(?,?,?,?,?,?,?)", id, "usr_FakeUser00000001", "command", status, claimUntil, at, at);
  }
  // 지우지 않는 표: 누적 토큰 상한의 근거·학습 기록.
  insert(db, "INSERT INTO voyage_usage(day, model, kind, tokens, requests) VALUES(?,?,?,?,?)", "2025-01-01", "voyage-4-lite", "embed", 100, 1);
  insert(db, "INSERT INTO ai_learning_events(id, user_hash, agt_id, source, task_type, sealed, created_at) VALUES(?,?,?,?,?,?,?)", "req_LearnOld00000001", "h", "agt_BokkiHouseAgent2", "built_in_ai", "command", "sealed", NOW - 3 * 365 * DAY);
  insert(db, "INSERT INTO ai_feedback_logs(user_hash, task_type, ai_output, user_corrected_output, created_at) VALUES(?,?,?,?,?)", "h", "expense", "a", "b", NOW - 3 * 365 * DAY);
  return db;
}

test("만료 행과 약속한 보관 기간이 지난 행만 지우고, 만료 전·보관 중·다른 표는 그대로 둔다", async () => {
  const db = seed();
  const result = await runCleanup({ RELAY_DB: db }, NOW);
  assert.deepEqual(result.failed, []);
  assert.deepEqual(result.deleted, { kv_entries: 3, misclass_samples: 1, unknown_merchants: 1, device_usage_daily: 1, device_ai_route_daily: 1, ai_tasks: 4, ai_usage_daily: 0, credit_snapshots: 0, credit_alerts: 0 });
  assert.equal(result.total, 11);
  assert.deepEqual(keys(db, "kv_entries", "key"), ["kv:forever", "kv:live", "kv:mark-forever"], "만료 없는 것과 아직 남은 것은 남는다");
  assert.deepEqual(keys(db, "misclass_samples", "id"), ["edge", "new"], "딱 1년은 아직 지우지 않는다(업로드 때 지우는 규칙과 같다)");
  assert.deepEqual(keys(db, "unknown_merchants", "name"), ["가짜가게최근"]);
  const keepFrom = day(NOW - REPORT_LIMITS.keepDays * DAY);
  assert.deepEqual(keys(db, "device_usage_daily", "day"), [keepFrom, day(NOW)], "35일 경계 날짜는 남는다");
  assert.deepEqual(keys(db, "device_ai_route_daily", "day"), [keepFrom, day(NOW)]);
  assert.deepEqual(keys(db, "ai_tasks", "req_id"), ["req_claimLive0000001", "req_doneNew000000001"], "선점이 살아 있는 줄과 30일 안의 줄은 남는다");
  assert.equal(keys(db, "voyage_usage", "day").length, 1, "누적 토큰 합은 지우지 않는다");
  assert.equal(keys(db, "ai_learning_events", "id").length, 1);
  assert.equal(keys(db, "ai_feedback_logs", "seq").length, 1);
  // 두 번째 실행은 지울 것이 없다(같은 날 다시 돌아도 안전).
  assert.equal((await runCleanup({ RELAY_DB: db }, NOW)).total, 0);
});

test("옛 KV가 묶여 있으면 만료된 삭제 표식만 지운다(값 행을 지우면 옛 값이 되살아날 수 있다)", async () => {
  const db = seed();
  insert(db, "INSERT INTO kv_entries(key,value,expires_at) VALUES(?,?,?)", "mini-session:expired", "sealed", NOW);
  const result = await runCleanup({ RELAY_DB: db, PLANS: new MemoryKV() }, NOW);
  assert.equal(result.deleted.kv_entries, 2);
  assert.deepEqual(keys(db, "kv_entries", "key"), ["kv:edge", "kv:forever", "kv:gone", "kv:live", "kv:mark-forever"]);
});

test("한 번에 지우는 양은 묶음·표당·전체 상한 안이고, 남은 것은 다음 실행이 이어서 지운다", async () => {
  const db = new FakeD1();
  for (let i = 0; i < 25; i++) insert(db, "INSERT INTO kv_entries(key, value, expires_at) VALUES(?,?,?)", `kv:${String(i).padStart(2, "0")}`, "v", NOW - 1);
  for (let i = 0; i < 5; i++) insert(db, "INSERT INTO misclass_samples(id, owner, received_at, rule_version, body) VALUES(?,?,?,?,?)", `s${i}`, "o", 1, "r1", "{}");
  const statements = [];
  const counting = { prepare(sql) { if (/^DELETE/.test(sql)) statements.push(sql); return db.prepare(sql); } };
  const limits = { batch: 4, perTable: 10, maxRows: 12 };
  const first = await runCleanup({ RELAY_DB: counting }, NOW, limits);
  assert.deepEqual([first.deleted.kv_entries, first.deleted.misclass_samples, first.total], [10, 2, 12], "표당 10, 전체 12에서 멈춘다");
  assert.ok(statements.every((sql) => /rowid IN \(SELECT rowid FROM \w+ WHERE .+ LIMIT \?\)/.test(sql)), "DELETE마다 LIMIT이 걸린 부분 질의다");
  assert.equal(statements.length, 4, "4+4+2 그리고 2");
  const second = await runCleanup({ RELAY_DB: db }, NOW, limits);
  assert.deepEqual([second.deleted.kv_entries, second.deleted.misclass_samples], [10, 2]);
  const third = await runCleanup({ RELAY_DB: db }, NOW, limits);
  assert.deepEqual([third.deleted.kv_entries, third.deleted.misclass_samples], [5, 1]);
  assert.deepEqual([keys(db, "kv_entries", "key").length, keys(db, "misclass_samples", "id").length], [0, 0]);
  assert.ok(CLEANUP_LIMITS.batch <= CLEANUP_LIMITS.perTable && CLEANUP_LIMITS.perTable <= CLEANUP_LIMITS.maxRows);
});

test("표가 아직 없으면(마이그레이션 전) 그 표만 건너뛰고 나머지는 지운다. D1이 없으면 아무것도 하지 않는다", async () => {
  const db = seed();
  db.db.exec("DROP TABLE device_ai_route_daily");
  const result = await runCleanup({ RELAY_DB: db }, NOW);
  assert.deepEqual(result.failed, ["device_ai_route_daily"]);
  assert.equal(result.deleted.ai_tasks, 4, "뒤의 표도 돈다");
  assert.deepEqual(await runCleanup({}, NOW), { deleted: {}, failed: [], total: 0 });
});

test("scheduled 내보내기: waitUntil로 정리를 넘기고, 시각은 cron 예정 시각을 쓴다", async () => {
  const db = seed();
  const waited = [];
  const result = await worker.scheduled({ scheduledTime: NOW, cron: "17 18 * * *" }, { RELAY_DB: db }, { waitUntil: (promise) => waited.push(promise) });
  assert.equal(waited.length, 1);
  assert.equal(result.total, 11);
  assert.equal(typeof worker.fetch, "function", "fetch는 그대로");
});

test("wrangler.toml에 정리·스냅샷 cron이 있고, 조건은 모두 고정 SQL과 바인딩 인자다", () => {
  const toml = readFileSync(new URL("../wrangler.toml", import.meta.url), "utf8");
  const crons = /^\[triggers\]\s*\ncrons = \[(.+)\]/m.exec(toml)?.[1];
  assert.equal(crons, '"17 18 * * *", "55 23 * * *"');
  for (const job of cleanupJobs(NOW)) {
    assert.match(job.table, /^[a-z_]+$/);
    assert.equal((job.where.match(/\?/g) ?? []).length, job.args.length, job.table);
  }
});
