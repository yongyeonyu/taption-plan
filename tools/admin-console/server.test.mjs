// ADM1120A01 운영 페이지 시험: node --test tools/admin-console/server.test.mjs
// 서버 쪽 읽기(공지·카탈로그)는 가짜 fetch로 돌려주고, 올리기는 연습 모드(--dry-run)로 명령만 기록한다.
import assert from "node:assert/strict";
import { mkdirSync, mkdtempSync, readFileSync, statSync, writeFileSync } from "node:fs";
import { request } from "node:http";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import { after, before, test } from "node:test";

const dir = mkdtempSync(join(tmpdir(), "admin-console-"));
process.env.ADMIN_CONSOLE_CONFIG = join(dir, "config.json");
process.env.ADMIN_CONSOLE_BUILD_ROOT = join(dir, "build");
process.env.ADMIN_CONSOLE_KEYS = join(dir, "keys", "secrets.local.json");
process.env.ADMIN_CONSOLE_KEYS_LEGACY = join(dir, "legacy", "keys.json");
writeFileSync(process.env.ADMIN_CONSOLE_CONFIG, JSON.stringify({ host: "relay.test", bucket: "test-bucket", wranglerConfig: join(dir, "wrangler.local.toml") }));

const { allowedHost, catalogHash, currentApiUsage, currentMerchants, checkSchedule, cleanItem, createConsole, createPackClient, localPacks, mainCheckout, planAnnouncements, planReset, putArgs, resetScopes, resolveResetDir, translateNotice, validateConfig, withSchedule, withoutPack } = await import("./server.mjs");

const KEYS = await import("./keys.mjs");
const { runPacks } = await import("./packs.mjs");

const { createRequire } = await import("node:module");
const UsageView = createRequire(import.meta.url)("./usage-view.js");
const { API_LIMITS, VOYAGE_TIER1, voyageTier1Text } = await import("../../server/trip-relay/src/api-limits.js");

const remote = {
  announcements: { version: 4, items: [{ id: "old-1", title: "예전", body: "예전 공지", kind: "info" }] },
  catalog: { format: "bokki-season-packs", schema: 1, packs: [] },
};
const realFetch = globalThis.fetch;
globalThis.fetch = async (url) => {
  const href = String(url);
  if (href === "https://relay.test/public/announcements") return Response.json(remote.announcements);
  if (href.startsWith("https://relay.test/public/assets/packs/season/index.json")) {
    assert.ok(new URL(href).searchParams.get("check"));
    return remote.catalog ? Response.json(remote.catalog) : new Response("", { status: 404 });
  }
  return realFetch(url);
};

const PORT = 18742;
const TOKEN = "t".repeat(32);
let server;
before(() => new Promise((resolve) => { server = createConsole({ port: PORT, token: TOKEN, dryRun: true }); server.listen(PORT, "127.0.0.1", resolve); }));
after(() => new Promise((resolve) => server.close(resolve)));

function call(method, path, { body, token = TOKEN, host = `127.0.0.1:${PORT}`, type = "application/json" } = {}) {
  return new Promise((resolve, reject) => {
    const req = request({ host: "127.0.0.1", port: PORT, method, path, headers: { host, ...(token ? { "x-admin-token": token } : {}), ...(body ? { "content-type": type } : {}) } }, (res) => {
      let text = ""; res.on("data", (c) => (text += c)); res.on("end", () => { let json; try { json = JSON.parse(text); } catch {} resolve({ status: res.statusCode, text, json, headers: res.headers }); });
    });
    req.on("error", reject);
    if (body) req.write(typeof body === "string" ? body : JSON.stringify(body));
    req.end();
  });
}

test("다른 Host 머리글은 거절한다(DNS 리바인딩)", async () => {
  assert.equal(allowedHost(`127.0.0.1:${PORT}`, PORT), true);
  assert.equal(allowedHost(`evil.example:${PORT}`, PORT), false);
  assert.equal((await call("GET", "/api/state", { host: `evil.example:${PORT}` })).status, 421);
});

test("토큰이 없거나 틀리면 페이지도 API도 열리지 않는다", async () => {
  assert.equal((await call("GET", "/", { token: null })).status, 401);
  assert.equal((await call("GET", "/?t=wrong", { token: null })).status, 401);
  assert.equal((await call("GET", "/api/state", { token: "x".repeat(32) })).status, 401);
  const page = await call("GET", `/?t=${TOKEN}`, { token: null });
  assert.equal(page.status, 200);
  assert.match(page.headers["content-security-policy"], /frame-ancestors 'none'/);
});

test("POST는 JSON만 받는다(폼 전송 CSRF 차단)", async () => {
  assert.equal((await call("POST", "/api/announcements/preview", { body: "a=1", type: "text/plain" })).status, 415);
});

test("폼 값 정리: 빈 칸은 빼고 빌드 번호는 숫자로", () => {
  assert.deepEqual(cleanItem({ id: " a ", title: "t", body: "b", kind: "info", link: "", minBuild: "355", titleByLang: { en: "" }, bodyByLang: { en: "Hi" } }),
    { id: "a", title: "t", body: "b", kind: "info", minBuild: 355, bodyByLang: { en: "Hi" } });
});

test("공지 계획은 announce.mjs와 같은 규칙으로 합치고 검사한다", () => {
  const plan = planAnnouncements(remote.announcements, { items: [{ id: "new-1", title: "새", body: "<b>x</b>", kind: "info" }], remove: ["old-1"] });
  assert.equal(plan.next.version, 5);
  assert.deepEqual(plan.next.items.map((i) => i.id), ["new-1"]);
  assert.ok(plan.errors.some((e) => e.includes("HTML")));
});

test("공지 올리기(연습): 서버 version이 바뀌었으면 막고, 맞으면 wrangler 명령을 기록한다", async () => {
  const stale = await call("POST", "/api/announcements/publish", { body: { items: [], remove: ["old-1"], baseVersion: 3 } });
  assert.equal(stale.status, 409);
  const ok = await call("POST", "/api/announcements/publish", { body: { items: [{ id: "hello-1", title: "안녕", body: "공지", kind: "update" }], remove: [], baseVersion: 4 } });
  assert.equal(ok.status, 200, ok.text);
  assert.equal(ok.json.next.version, 5);
  const state = await call("GET", "/api/state");
  assert.ok(state.json.logs.some((l) => l.includes("[연습] npx wrangler r2 object put test-bucket/announcements/latest.json")));
});

test("잘못된 공지는 올리지 않는다", async () => {
  const bad = await call("POST", "/api/announcements/publish", { body: { items: [{ id: "Bad Id", title: "", body: "x", kind: "nope" }], baseVersion: 4 } });
  assert.equal(bad.status, 422);
});

test("팩: 번들 시드 폴더를 찾고, 목록 밖 경로는 묶지 않는다", async () => {
  const packs = localPacks();
  assert.ok(packs.some((p) => p.id === "christmas" && p.version >= 1 && p.title === "크리스마스"));
  assert.equal((await call("POST", "/api/packs/build", { body: { dir: "../../etc" } })).status, 404);
});

test("앱 번들 밖의 대보름·벚꽃 원본을 미리 보고 운영에 쓰지 않고 묶는다", async () => {
  const packs = localPacks();
  const previewClient = createPackClient({ dryRun: true });
  for (const id of ["daeboreum", "blossom"]) {
    const pack = packs.find(p => p.id === id && p.version === 1);
    assert.equal(pack.dir, "seed/season/" + id + "/1");
    const view = pack.preview;
    assert.equal(view.stamp, "stamp.png");
    assert.deepEqual(view.burst, ["spark.png", "petal.png"]);
    assert.equal(new Set(view.cats.flatMap(c => [c.body, c.hat]).filter(Boolean)).size, 6);
    if (id === "blossom") {
      assert.deepEqual(view.phases.map(p => p.steps), [0, 3000, 6000]);
      assert.equal(new Set(view.phases.flatMap(p => [p.day, p.night])).size, 6);
      assert.equal(view.actor, "butterfly.png");
    } else {
      assert.equal(view.wish, true);
      assert.equal(view.actor, "lantern.png");
      assert.equal(pack.audio[0].seconds, 5);
    }
    const q = path => "/api/pack-file?dir=" + encodeURIComponent(pack.dir) + "&path=" + encodeURIComponent(path);
    for (const asset of pack.files) {
      const response = await call("GET", q(asset.path));
      assert.equal(response.status, 200, asset.path);
    }
    assert.equal((await call("GET", q("../manifest.json"))).status, 404);
    const result = await previewClient("packs/build", { dir: pack.dir });
    assert.equal(result.entry.id, id);
    assert.ok(result.entry.archive.bytes < 2 * 1024 * 1024);
  }
});

test("시즌 미리보기는 각 판의 집·날씨 장식·세 캐릭터 의상을 구분한다", async () => {
  const packs = localPacks();
  const view = (id, version) => packs.find(p => p.id === id && p.version === version).preview;
  const lunar = view("seollal", 2);
  assert.ok(lunar.cats.every(c => !c.neckOnRight));
  for (const [id, version] of [["christmas", 3], ["newyear", 5], ["seollal", 3], ["daeboreum", 1], ["blossom", 1]]) {
    const { cats } = view(id, version);
    assert.equal(new Set(cats.map(c => c.body)).size, 3, id);
    assert.ok(cats.every(c => c.hat && c.body && c.neckOnRight), id);
  }
  assert.equal(lunar.day, "day.png");
  assert.equal(lunar.night, "night.png");
  assert.equal(lunar.actor, "magpie.png");
  assert.equal(lunar.cats.length, 3);
  for (const cat of lunar.cats) {
    assert.equal(cat.hat, "hat-" + cat.id + ".png");
    assert.equal(cat.body, "hanbok-" + cat.id + ".png");
    for (const pose of ["Walk", "Run", "Rest"]) {
      const response = await call("GET", "/preview/" + cat.id + "-" + pose + ".png");
      assert.equal(response.headers["content-type"], "image/png");
      assert.equal(response.status, 200);
    }
  }
  for (const version of [3, 4]) {
    const newYear = view("newyear", version);
    assert.equal(newYear.actor, "lantern.png");
    assert.equal(newYear.year.content, "year");
    assert.ok(newYear.cats.every(c => c.hat === "sunrise.png"));
  }
  const homigot = view("newyear", 4);
  assert.equal(homigot.day, "day.png");
  assert.equal(homigot.night, "night.png");
  assert.equal(homigot.bulbs.length, 6);
  assert.match(homigot.phrase, /호미곶/);
  assert.ok(view("christmas", 2).cats.every(c => c.hat === "accessory-santa-hat.png"));
  assert.ok(view("seollal", 1).cats.every(c => !c.body && !c.hat));
  assert.equal((await call("GET", "/preview/white-Unknown.png")).status, 404);
});

test("팩 묶기 → 올리기(연습): 파일을 먼저, 카탈로그를 나중에", async () => {
  const pack = localPacks().find((p) => p.id === "christmas");
  const built = await call("POST", "/api/packs/build", { body: { dir: pack.dir } });
  assert.equal(built.status, 200, built.text);
  assert.equal(built.json.entry.archive.key, `packs/season/christmas/${pack.version}/christmas-${pack.version}.bpack`);
  assert.deepEqual(built.json.catalogAfter.packs.map((p) => p.id), ["christmas"]);
  const before = (await call("GET", "/api/state")).json.logs.length;
  const published = await call("POST", "/api/packs/publish", { body: { buildId: built.json.buildId } });
  assert.equal(published.status, 200, published.text);
  assert.equal(published.json.dryRun, true);
  assert.equal(published.json.catalogHash, catalogHash(built.json.catalogAfter));
  const listed = (await call("GET", "/api/packs")).json;
  assert.equal(listed.dryRun, true);
  assert.equal(listed.catalogHash, catalogHash(remote.catalog));
  assert.notEqual(listed.catalogHash, published.json.catalogHash);
  const lines = (await call("GET", "/api/state")).json.logs.slice(before).filter((l) => l.includes("[연습] npx wrangler"));
  assert.equal(lines.length, 2);
  assert.match(lines[0], /christmas-\d+\.bpack .*immutable/);
  assert.match(lines[1], /packs\/season\/index\.json/);
  assert.equal((await call("POST", "/api/packs/publish", { body: { buildId: built.json.buildId } })).status, 404);
});

test("팩 배포 단계는 해당 요청에만 표시하고 목록 변경으로 중단되면 비운다", async () => {
  const pack = localPacks().find(p => p.id === "seollal");
  const built = await call("POST", "/api/packs/build", { body: { dir: pack.dir } });
  assert.equal(built.status, 200, built.text);
  const progressId = crypto.randomUUID();
  const original = globalThis.fetch;
  const stages = [];
  globalThis.fetch = async (...args) => {
    stages.push((await call("GET", "/api/state")).json.packProgress);
    if (stages.length === 2) return Response.json({ ...remote.catalog, changed: true });
    return original(...args);
  };
  try {
    const result = await call("POST", "/api/packs/publish", { body: { buildId: built.json.buildId, progressId } });
    assert.equal(result.status, 409);
    assert.deepEqual(stages, [{ id: progressId, stage: "file" }, { id: progressId, stage: "catalog" }]);
    assert.equal((await call("GET", "/api/state")).json.packProgress, null);
  } finally {
    globalThis.fetch = original;
  }
});

test("서버에 같은 버전이 있으면 묶지 않는다(version을 올리라고 안내)", async () => {
  const pack = localPacks().find((p) => p.id === "christmas");
  remote.catalog = { format: "bokki-season-packs", schema: 1, packs: [{ id: "christmas", version: pack.version, archive: { key: "k", bytes: 1, sha256: "0".repeat(64) } }] };
  const built = await call("POST", "/api/packs/build", { body: { dir: pack.dir } });
  assert.equal(built.status, 422);
  assert.match(built.json.errors[0], /version/);
});

test("카탈로그에서 내리기", async () => {
  assert.deepEqual(withoutPack({ packs: [{ id: "a" }, { id: "b" }] }, "a").packs, [{ id: "b" }]);
  assert.equal((await call("POST", "/api/packs/withdraw", { body: { id: "christmas" } })).status, 200);
  assert.equal((await call("POST", "/api/packs/withdraw", { body: { id: "nope" } })).status, 404);
});

test("설정 검사와 wrangler 인자", () => {
  assert.deepEqual(validateConfig({ host: "relay.test", bucket: "b-1", wranglerConfig: "/x/wrangler.local.toml" }), []);
  assert.equal(validateConfig({ host: "https://x", bucket: "B", wranglerConfig: "x" }).length, 3);
  assert.deepEqual(putArgs({ bucket: "b", wranglerConfig: "/w.toml" }, "k", "/f", "t", "c"),
    ["wrangler", "r2", "object", "put", "b/k", "--file", "/f", "--content-type", "t", "--cache-control", "c", "--remote", "--config", "/w.toml"]);
});

const weekend = { from: "2026-11-21T00:00:00+09:00", to: "2026-11-23T00:00:00+09:00" };
const midweek = { from: "2026-11-25T00:00:00+09:00", to: "2026-11-30T00:00:00+09:00" };

test("한국 날짜는 실제로 있는 날의 00시만 받고 하루·연말·윤일 경계를 지킨다", () => {
  const midnight = (date) => date + "T00:00:00+09:00";
  const day = (a, b) => ({ from: midnight(a), to: midnight(b) });
  assert.deepEqual(checkSchedule([day("2026-12-31", "2027-01-01"), day("2027-01-01", "2027-01-02")]), []);
  assert.deepEqual(checkSchedule([day("2028-02-29", "2028-03-01")]), []);
  for (const from of ["2026-11-21T15:00:00+09:00", "2026-11-21T00:00:00Z", midnight("2026-02-29"), midnight("2026-04-31")]) {
    assert.match(checkSchedule([{ from, to: weekend.to }])[0], /00시/);
  }
  assert.match(checkSchedule([{ from: weekend.from, to: weekend.from }])[0], /끝이 시작보다/);
});

test("미리보기 후 운영 목록이 바뀌면 기간·판 올리기·내리기를 중단한다", async () => {
  const pack = localPacks().find(p => p.id === "newyear");
  const original = remote.catalog;
  try {
    remote.catalog = { ...original, packs: [] };
    const baseCatalogHash = catalogHash(remote.catalog);
    const built = await call("POST", "/api/packs/build", { body: { dir: pack.dir, schedule: [weekend], baseCatalogHash } });
    assert.equal(built.status, 200);
    remote.catalog = built.json.catalogAfter;
    for (const [route, body] of [["publish", { buildId: built.json.buildId }], ["build", { dir: pack.dir }],
                                  ["schedule", { id: pack.id, schedule: [] }], ["withdraw", { id: pack.id }]]) {
      const result = await call("POST", "/api/packs/" + route, { body: { ...body, baseCatalogHash } });
      assert.equal(result.status, 409, route);
    }
    const rejected = [{ from: "2026-12-29T15:00:00+09:00", to: "2027-01-03T00:00:00+09:00" }];
    assert.equal((await call("POST", "/api/packs/schedule", { body: { id: pack.id, schedule: rejected } })).status, 422);
    remote.catalog = { ...original, packs: [] };
    assert.equal((await call("POST", "/api/packs/build", { body: { dir: pack.dir, schedule: rejected } })).status, 422);
  } finally { remote.catalog = original; }
});

test("운영 기간 검사: 형식·순서·겹침", () => {
  assert.deepEqual(checkSchedule(null), []);
  assert.deepEqual(checkSchedule([]), []);
  assert.deepEqual(checkSchedule([midweek, weekend]), []);
  assert.equal(checkSchedule([{ from: "2026-11-21", to: "2026-11-23" }]).length, 1);
  assert.match(checkSchedule([{ from: weekend.to, to: weekend.from }])[0], /끝이 시작보다/);
  assert.match(checkSchedule([weekend, { from: "2026-11-22T00:00:00+09:00", to: "2026-11-24T00:00:00+09:00" }])[0], /겹칩니다/);
});

test("기간 바꾸기: 정렬해서 넣고, null이면 칸을 지운다", () => {
  const catalog = { packs: [{ id: "christmas", version: 1 }, { id: "other", version: 1 }] };
  const set = withSchedule(catalog, "christmas", [midweek, weekend]);
  assert.deepEqual(set.packs[0].schedule, [weekend, midweek]);
  assert.equal(set.packs[1].schedule, undefined);
  assert.equal("schedule" in withSchedule(set, "christmas", null).packs[0], false);
});

test("기간 배포(연습): 카탈로그만 올리고, 없는 팩·잘못된 기간은 막는다", async () => {
  remote.catalog = { format: "bokki-season-packs", schema: 1, packs: [{ id: "christmas", version: 1, archive: { key: "k", bytes: 1, sha256: "0".repeat(64) } }] };
  const before = (await call("GET", "/api/state")).json.logs.length;
  const ok = await call("POST", "/api/packs/schedule", { body: { id: "christmas", schedule: [midweek, weekend] } });
  assert.equal(ok.status, 200, ok.text);
  assert.deepEqual(ok.json.catalog.packs[0].schedule, [weekend, midweek]);
  const lines = (await call("GET", "/api/state")).json.logs.slice(before).filter((l) => l.includes("[연습] npx wrangler"));
  assert.equal(lines.length, 1);
  assert.match(lines[0], /packs\/season\/index\.json/);
  assert.equal((await call("POST", "/api/packs/schedule", { body: { id: "nope", schedule: [] } })).status, 404);
  assert.equal((await call("POST", "/api/packs/schedule", { body: { id: "christmas", schedule: [{ from: "x", to: "y" }] } })).status, 422);
});

test("새 버전 묶기: 보낸 기간을 카탈로그 항목에 넣고, 안 보내면 서버 기간을 이어 쓴다", async () => {
  const pack = localPacks().find((p) => p.id === "christmas");
  remote.catalog = { format: "bokki-season-packs", schema: 1, packs: [{ id: "christmas", version: pack.version - 1, schedule: [weekend], archive: { key: "k", bytes: 1, sha256: "0".repeat(64) } }] };
  const carried = await call("POST", "/api/packs/build", { body: { dir: pack.dir } });
  assert.equal(carried.status, 200, carried.text);
  assert.deepEqual(carried.json.entry.schedule, [weekend]);
  const given = await call("POST", "/api/packs/build", { body: { dir: pack.dir, schedule: [midweek] } });
  assert.deepEqual(given.json.entry.schedule, [midweek]);
  const manifestOnly = await call("POST", "/api/packs/build", { body: { dir: pack.dir, schedule: null } });
  assert.equal(manifestOnly.json.entry.schedule, undefined);
});

test("작업용 사본에서 실행해도 원래 저장소의 로컬 설정을 찾는다", () => {
  assert.equal(typeof mainCheckout(), "string");
  assert.ok(!mainCheckout().includes("/.git/"));
});

test("팩 내용 보기: 대표 아이콘·자산 목록을 주고, 목록 밖 파일·토큰 없는 요청은 막는다", async () => {
  const pack = localPacks().find((entry) => !entry.error);
  assert.ok(pack.cover && pack.files.length > 0 && Array.isArray(pack.audio));
  const q = (path, token = TOKEN) => `/api/pack-file?dir=${encodeURIComponent(pack.dir)}&path=${encodeURIComponent(path)}&t=${token}`;
  const ok = await call("GET", q(pack.cover), { token: null });
  assert.equal(ok.status, 200);
  assert.match(ok.headers["content-type"], /^image\//);
  assert.equal((await call("GET", q(pack.cover, "x".repeat(32)), { token: null })).status, 401);
  assert.equal((await call("GET", q("../../../../manifest.json"), { token: null })).status, 404);
});

// ---- ADM1120A03 초기화 ----

const ALL = { notices: true, packs: true, schedules: true };
const entryA = { id: "christmas", version: 2, archive: { key: "k", bytes: 1, sha256: "0".repeat(64) }, schedule: [{ from: "2026-12-19T00:00:00+09:00", to: "2026-12-30T00:00:00+09:00" }] };

test("초기화 미리보기: 셋 다 켜면 공지는 빈 목록+version+1, 카탈로그는 packs 비움", async () => {
  remote.announcements = { version: 4, items: [{ id: "old-1", title: "예전", body: "예전 공지", kind: "info" }] };
  remote.catalog = { format: "bokki-season-packs", schema: 1, packs: [entryA] };
  const preview = await call("POST", "/api/reset/preview", { body: { scopes: ALL } });
  assert.equal(preview.status, 200, preview.text);
  assert.deepEqual(preview.json.after.announcements.items, []);
  assert.equal(preview.json.after.announcements.version, 5);
  assert.deepEqual(preview.json.after.catalog.packs, []);
  assert.equal(preview.json.baseVersion, 4);
  assert.equal(preview.json.baseCatalogHash, catalogHash(remote.catalog));
  assert.deepEqual(preview.json.errors, []);
});

test("초기화: 기간만 지우면 팩은 남고 schedule 칸만 사라진다", () => {
  const plan = planReset({ version: 1, items: [] }, { packs: [entryA] }, { notices: false, packs: false, schedules: true });
  assert.equal(plan.after.catalog.packs.length, 1);
  assert.equal("schedule" in plan.after.catalog.packs[0], false);
  assert.equal(plan.after.announcements.version, 1, "공지는 그대로");
});

test("초기화: 범위가 모두 꺼졌거나 확인 글이 틀리면 422", async () => {
  assert.equal(resetScopes({}), null);
  assert.equal((await call("POST", "/api/reset/preview", { body: { scopes: {} } })).status, 422);
  const base = { scopes: ALL, baseVersion: 4, baseCatalogHash: catalogHash(remote.catalog) };
  assert.equal((await call("POST", "/api/reset/apply", { body: { ...base, confirm: "reset" } })).status, 422);
  assert.equal((await call("POST", "/api/reset/apply", { body: { ...base, scopes: {}, confirm: "초기화" } })).status, 422);
});

test("초기화: 그 사이 서버가 바뀌었으면 409이고 아무것도 올리지 않는다", async () => {
  const before = (await call("GET", "/api/state")).json.logs.length;
  const stale = await call("POST", "/api/reset/apply", { body: { scopes: ALL, baseVersion: 3, baseCatalogHash: catalogHash(remote.catalog), confirm: "초기화" } });
  assert.equal(stale.status, 409);
  const staleCatalog = await call("POST", "/api/reset/apply", { body: { scopes: ALL, baseVersion: 4, baseCatalogHash: "0000", confirm: "초기화" } });
  assert.equal(staleCatalog.status, 409);
  const logs = (await call("GET", "/api/state")).json.logs.slice(before);
  assert.equal(logs.some((l) => l.includes("wrangler")), false);
});

test("초기화 실행(연습) → 백업 파일이 있고 되돌리기가 그 내용을 그대로 올린다", async () => {
  const hash = catalogHash(remote.catalog);
  const before = (await call("GET", "/api/state")).json.logs.length;
  const done = await call("POST", "/api/reset/apply", { body: { scopes: ALL, baseVersion: 4, baseCatalogHash: hash, confirm: "초기화" } });
  assert.equal(done.status, 200, done.text);
  assert.equal(done.json.dryRun, true);
  const root = process.env.ADMIN_CONSOLE_BUILD_ROOT;
  const backup = join(root, done.json.dir);
  assert.match(done.json.dir, /^reset-\d{4}-\d{2}-\d{2}T[\d-]+$/);
  assert.deepEqual(JSON.parse(readFileSync(join(backup, "before-announcements.json"), "utf8")), remote.announcements);
  assert.deepEqual(JSON.parse(readFileSync(join(backup, "before-index.json"), "utf8")), remote.catalog);
  const uploads = (await call("GET", "/api/state")).json.logs.slice(before).filter((l) => l.includes("[연습] npx wrangler"));
  assert.equal(uploads.length, 2);
  assert.match(uploads[0], /announcements\/latest\.json --file .*after-announcements\.json/);
  assert.match(uploads[1], /packs\/season\/index\.json --file .*after-index\.json/);
  // 되돌리기: 기본은 마지막 초기화, 백업 파일을 그대로 올린다.
  const mark = (await call("GET", "/api/state")).json.logs.length;
  const restored = await call("POST", "/api/reset/restore", { body: {} });
  assert.equal(restored.status, 200, restored.text);
  assert.deepEqual(restored.json.restored, ["announcements", "catalog"]);
  const restoreLines = (await call("GET", "/api/state")).json.logs.slice(mark).filter((l) => l.includes("[연습] npx wrangler"));
  assert.equal(restoreLines.length, 2);
  assert.match(restoreLines[0], /before-announcements\.json/);
  assert.match(restoreLines[1], /before-index\.json/);
  const state = await call("GET", "/api/reset/state");
  assert.equal(state.json.lastReset.dir, done.json.dir);
});

test("초기화 되돌리기: dir이 모양 밖·.. ·절대경로면 400이고 BUILD_ROOT 밖을 읽지 않는다", async () => {
  const root = process.env.ADMIN_CONSOLE_BUILD_ROOT;
  // 밖 폴더에 before-* 가 아닌 파일을 둬서, 열렸다면 올리려 했을 상황을 만든다.
  mkdirSync(join(dir, "outside"), { recursive: true });
  writeFileSync(join(dir, "outside", "before-announcements.json"), "{}");
  writeFileSync(join(dir, "outside", "before-index.json"), "{}");
  for (const bad of ["../outside", "/etc", "reset-2026-11-20T00-00-00/../../outside", "reset-x", "", "reset-2026-11-20T00-00-00/sub"]) {
    const response = await call("POST", "/api/reset/restore", { body: { dir: bad } });
    assert.equal(response.status, 400, `${bad} → ${response.status}`);
  }
  assert.equal(resolveResetDir("../outside", root), null);
  assert.equal(resolveResetDir("reset-2026-11-20T00-00-00", root), join(root, "reset-2026-11-20T00-00-00"));
  assert.equal((await call("POST", "/api/reset/restore", { body: { dir: "reset-2099-01-01T00-00-00" } })).status, 404);
});

test("초기화 라우트도 토큰·Host 검사를 따른다", async () => {
  assert.equal((await call("GET", "/api/reset/state", { token: "x".repeat(32) })).status, 401);
  assert.equal((await call("POST", "/api/reset/apply", { token: null, body: { scopes: ALL } })).status, 401);
  assert.equal((await call("GET", "/api/reset/state", { host: `evil.example:${PORT}` })).status, 421);
});

// ---- API 키(KEY1121A01). 값은 모두 가짜. ----
const FAKE = "fake-test-key-0000000000AbCd";
const FAKE_P8 = "-----BEGIN PRIVATE KEY-----\nZmFrZS1wOC1mb3ItdGVzdHMtb25seQ==\n-----END PRIVATE KEY-----";

test("키 목록: 서버·앱이 쓰는 이름과 외부·AI·내부·앱으로 나뉘고 기능 설명·없을 때·사용량·만료 안내가 있다", async () => {
  const res = await call("GET", "/api/keys");
  assert.equal(res.status, 200);
  const names = res.json.keys.map((k) => k.name);
  for (const name of ["ICN_API_KEY", "KAC_API_KEY", "EX_API_KEY", "TAGO_SERVICE_KEY", "KAKAO_REST_API_KEY", "GOOGLE_PLACES_KEY", "POSTHOG_API_KEY", "KAKAO_NATIVE_APP_KEY"]) assert.ok(names.includes(name), name);
  const kindOf = Object.fromEntries(res.json.keys.map((k) => [k.name, k.kind]));
  for (const name of ["KAKAO_REST_API_KEY", "EX_API_KEY", "TAGO_SERVICE_KEY", "ICN_API_KEY", "KAC_API_KEY", "TOUR_API_KEY", "GOOGLE_PLACES_KEY", "UNSPLASH_ACCESS_KEY", "PEXELS_API_KEY", "MAPILLARY_TOKEN"]) assert.equal(kindOf[name], "external", name);
  for (const name of ["APNS_KEY_ID", "APNS_KEY_P8", "APNS_TEAM_ID", "APNS_TOPIC", "PIN_PEPPER", "CLASSIFIER_ADMIN_TOKEN", "SHARED_RULES_ADMIN_TOKEN", "SHARED_RULES_PUBLIC_KEY"]) assert.equal(kindOf[name], "internal", name);
  assert.equal(kindOf.KAKAO_NATIVE_APP_KEY, "app");
  assert.equal(kindOf.POSTHOG_API_KEY, "app");
  for (const name of ["ALGOLIA_APP_ID", "ALGOLIA_WRITE_KEY", "ALGOLIA_SEARCH_KEY", "AWS_ACCESS_KEY_ID", "AWS_SECRET_ACCESS_KEY", "AWS_REGION", "AWS_BEDROCK_MODEL_ID"]) assert.equal(kindOf[name], "ai", name);
  assert.equal(res.json.keys.filter((k) => k.kind === "external").length, 10);
  assert.ok(res.json.keys.find((k) => k.name === "PIN_PEPPER").danger);
  assert.match(res.json.keys.find((k) => k.name === "ALGOLIA_SEARCH_KEY").missing, /Secured Key/);
  assert.match(res.json.keys.find((k) => k.name === "ALGOLIA_APP_ID").missing, /로컬 검색으로 폴백/);
  assert.deepEqual(Object.keys(res.json.kinds), ["reports", "external", "ai", "internal", "app", "custom"]);
  // 사용량은 세 가지로만: 한도(코드에 적힌 값) / 확인 불가(콘솔 안내) / 관리 불필요
  const labels = new Set(res.json.keys.map((k) => k.usage.label));
  assert.deepEqual([...labels].sort(), ["관리 불필요", "한도", "확인 불가(콘솔 안내)"].sort());
  assert.equal(res.json.keys.find((k) => k.name === "AWS_REGION").usage.label, "관리 불필요");
  assert.equal(res.json.keys.find((k) => k.name === "EX_API_KEY").usage.label, "확인 불가(콘솔 안내)");
  for (const key of res.json.keys) {
    assert.ok(key.feature && key.missing && key.expiryHint && key.usage.reason && key.usage.where, key.name);
    assert.ok(["limit", "unavailable", "none"].includes(key.usage.kind), key.name);
    assert.equal(key.hasValue, false);
  }
});

test("서버 소스에 나오는 비밀값 이름은 모두 목록이나 내부 목록에 있다", () => {
  const src = ["index.js", "algolia.js", "bedrock.js", "flights.js", "expressway.js", "apns.js", "directions.js", "shared.js", "classifier.js", "keys.js", "crypto.js", "oauth.js"]
    .map((file) => { try { return readFileSync(new URL(`../../server/trip-relay/src/${file}`, import.meta.url), "utf8"); } catch { return ""; } }).join("\n");
  const used = new Set([...src.matchAll(/\benv\.([A-Z][A-Z0-9]*_(?:API_KEY|SERVICE_KEY|ACCESS_KEY|ACCESS_KEY_ID|SECRET_ACCESS_KEY|SESSION_TOKEN|TOKEN|KEY|KEY_P8|KEY_ID|TEAM_ID|TOPIC|PEPPER|PUBLIC_KEY|APP_ID|WRITE_KEY|SEARCH_KEY))\b/g)].map((m) => m[1]));
  // flights.js는 env[source.key]로 읽으므로 SOURCES의 key: "…" 문자열도 센다.
  for (const m of src.matchAll(/\bkey:\s*"([A-Z][A-Z0-9_]+_KEY)"/g)) used.add(m[1]);
  assert.ok(used.has("ICN_API_KEY") && used.has("KAC_API_KEY") && used.has("APNS_TOPIC"));
  const covered = new Set(KEYS.KEY_CATALOG.map((k) => k.name));
  assert.ok(used.size >= 10);
  for (const name of used) assert.ok(covered.has(name), `${name}이(가) 키 화면에 없습니다`);
});

test("키 저장: 파일은 600, 응답·기록에는 원문 없이 끝 4자리만", async () => {
  const res = await call("POST", "/api/keys/set", { body: { name: "ICN_API_KEY", value: `  ${FAKE}  ` } });
  assert.equal(res.status, 200);
  assert.ok(!res.text.includes(FAKE));
  const icn = res.json.keys.find((k) => k.name === "ICN_API_KEY");
  assert.equal(icn.hasValue, true);
  assert.equal(icn.masked, "••••AbCd");
  assert.equal(statSync(process.env.ADMIN_CONSOLE_KEYS).mode & 0o777, 0o600);
  assert.equal(statSync(join(dir, "keys")).mode & 0o777, 0o700);
  assert.equal(res.json.fileMode, "0600");
  assert.equal(JSON.parse(readFileSync(process.env.ADMIN_CONSOLE_KEYS, "utf8")).keys.ICN_API_KEY.value, FAKE); // 앞뒤 공백은 지움
  const list = await call("GET", "/api/keys");
  assert.ok(!list.text.includes(FAKE));
  const state = await call("GET", "/api/state");
  assert.ok(!state.text.includes(FAKE) && !state.text.includes("AbCd"));
  assert.ok(state.json.logs.some((line) => line.includes("ICN_API_KEY: 키를 저장했습니다")));
});

test("키 저장 검사: 목록 밖 이름 404, 공백 섞임·빈 값·너무 긴 값 422, 오류에도 값이 없다", async () => {
  assert.equal((await call("POST", "/api/keys/set", { body: { name: "NOT_A_KEY", value: FAKE } })).status, 404);
  const spaced = await call("POST", "/api/keys/set", { body: { name: "EX_API_KEY", value: "fake key\nwith-break" } });
  assert.equal(spaced.status, 422);
  assert.ok(!spaced.text.includes("with-break"));
  assert.equal((await call("POST", "/api/keys/set", { body: { name: "EX_API_KEY", value: "   " } })).status, 422);
  assert.equal((await call("POST", "/api/keys/set", { body: { name: "EX_API_KEY", value: "x".repeat(KEYS.MAX_VALUE + 1) } })).status, 422);
  assert.equal((await call("POST", "/api/keys/set", { body: { name: "APNS_KEY_P8", value: "not-a-pem" } })).status, 422);
  const p8 = await call("POST", "/api/keys/set", { body: { name: "APNS_KEY_P8", value: FAKE_P8.replace(/\n/g, "\r\n") } });
  assert.equal(p8.status, 200);
  assert.ok(!p8.text.includes("ZmFrZS1wOC"));
});

test("마스킹: 12자 미만은 끝 자리도 숨긴다", () => {
  assert.equal(KEYS.maskValue("ABCDEFGHIJ"), "••••");
  assert.equal(KEYS.maskValue("fake-abcdefgh-1234"), "••••1234");
  assert.equal(KEYS.maskValue(""), null);
});

test("키 삭제: 값만 지우고 만료일·메모는 남긴다, 없는 값은 404", async () => {
  await call("POST", "/api/keys/set", { body: { name: "KAC_API_KEY", value: FAKE } });
  assert.equal((await call("POST", "/api/keys/meta", { body: { name: "KAC_API_KEY", expiresAt: "2028-11-20", note: "2년마다 연장" } })).status, 200);
  const res = await call("POST", "/api/keys/delete", { body: { name: "KAC_API_KEY" } });
  assert.equal(res.status, 200);
  const kac = res.json.keys.find((k) => k.name === "KAC_API_KEY");
  assert.equal(kac.hasValue, false);
  assert.equal(kac.expiresAt, "2028-11-20");
  assert.equal(kac.note, "2년마다 연장");
  assert.equal((await call("POST", "/api/keys/delete", { body: { name: "KAC_API_KEY" } })).status, 404);
  assert.equal((await call("POST", "/api/keys/delete", { body: { name: "NOT_A_KEY" } })).status, 404);
});

test("만료일: 형식 검사, 지우기, 만료됨·7일·30일 구분", async () => {
  assert.equal((await call("POST", "/api/keys/meta", { body: { name: "EX_API_KEY", expiresAt: "2026-02-30" } })).status, 422);
  assert.equal((await call("POST", "/api/keys/meta", { body: { name: "EX_API_KEY", expiresAt: "내일" } })).status, 422);
  const cleared = await call("POST", "/api/keys/meta", { body: { name: "EX_API_KEY", expiresAt: null, note: "" } });
  assert.equal(cleared.json.keys.find((k) => k.name === "EX_API_KEY").expiry.state, "none");
  const now = new Date(2026, 10, 21, 15, 0);
  assert.deepEqual(KEYS.expiryState("2026-11-20", now), { state: "expired", days: -1 });
  assert.deepEqual(KEYS.expiryState("2026-11-21", now), { state: "soon7", days: 0 }); // 그날 끝까지 유효
  assert.equal(KEYS.expiryState("2026-11-28", now).state, "soon7");
  assert.equal(KEYS.expiryState("2026-11-29", now).state, "soon30");
  assert.equal(KEYS.expiryState("2026-12-21", now).state, "soon30");
  assert.equal(KEYS.expiryState("2026-12-22", now).state, "ok");
  assert.equal(KEYS.expiryState(null, now).state, "none");
});

test("반영 안내: 서버 키는 wrangler secret put 명령만, 앱 키는 xcconfig 줄(값 자리 비움)", async () => {
  const { json } = await call("GET", "/api/keys");
  const icn = json.keys.find((k) => k.name === "ICN_API_KEY");
  // 설정 탭의 wrangler 설정 파일 경로를 따옴표로 붙인다(경로에 공백이 있어도 됨).
  assert.equal(icn.apply.commands[0], `npx wrangler secret put ICN_API_KEY --config "${join(dir, "wrangler.local.toml")}"`);
  assert.ok(icn.apply.commands.every((c) => !c.includes(FAKE) && !c.includes("deploy")));
  const posthog = json.keys.find((k) => k.name === "POSTHOG_API_KEY");
  assert.deepEqual(posthog.apply.commands, ["POSTHOG_API_KEY = <키 값>"]);
  assert.equal(KEYS.appBuildValue("A = 1\nPOSTHOG_API_KEY = phc_fake // 메모\n", "POSTHOG_API_KEY"), "phc_fake");
  assert.equal(KEYS.appBuildValue("POSTHOG_API_KEY =\n", "POSTHOG_API_KEY"), null);
});

test("서버 시크릿 이름 읽기(연습): 명령만 기록하고 값을 넣거나 배포하지 않는다", async () => {
  const res = await call("POST", "/api/keys/server-list", { body: {} });
  assert.equal(res.status, 200);
  const state = await call("GET", "/api/state");
  const line = state.json.logs.find((l) => l.includes("wrangler secret list"));
  assert.ok(line && line.includes("[연습]"));
  assert.ok(!state.json.logs.some((l) => /secret put|wrangler deploy/.test(l)));
  assert.deepEqual([...KEYS.parseSecretList('⛅️ wrangler\n[{"name":"ICN_API_KEY","type":"secret_text"},{"name":"EX_API_KEY","type":"secret_text"}]')], ["ICN_API_KEY", "EX_API_KEY"]);
  assert.equal(KEYS.parseSecretList("오류"), null);
});

test("키 라우트도 토큰·Host·JSON 검사를 따른다", async () => {
  assert.equal((await call("GET", "/api/keys", { token: null })).status, 401);
  assert.equal((await call("POST", "/api/keys/set", { body: { name: "EX_API_KEY", value: FAKE }, token: "x".repeat(32) })).status, 401);
  assert.equal((await call("GET", "/api/keys", { host: `evil.example:${PORT}` })).status, 421);
  assert.equal((await call("POST", "/api/keys/set", { body: "name=EX_API_KEY", type: "text/plain" })).status, 415);
});

test("연동 예정 칸 직접 추가: 이름 검사, 값 저장·마스킹, 칸 지우면 값도 지운다", async () => {
  assert.equal((await call("POST", "/api/keys/custom", { body: { name: "aws_key" } })).status, 422);
  assert.equal((await call("POST", "/api/keys/custom", { body: { name: "EX_API_KEY" } })).status, 422);
  assert.equal((await call("POST", "/api/keys/set", { body: { name: "AWS_FAKE_ACCESS_KEY_ID", value: FAKE } })).status, 404);
  const added = await call("POST", "/api/keys/custom", { body: { name: "AWS_FAKE_ACCESS_KEY_ID", provider: "AWS", feature: "시험용 가짜 칸", where: "server" } });
  assert.equal(added.status, 200);
  const slot = added.json.keys.find((k) => k.name === "AWS_FAKE_ACCESS_KEY_ID");
  assert.equal(slot.kind, "custom");
  assert.equal(slot.custom, true);
  assert.equal(slot.usage.reason, "연동 전");
  const saved = await call("POST", "/api/keys/set", { body: { name: "AWS_FAKE_ACCESS_KEY_ID", value: FAKE } });
  assert.equal(saved.json.keys.find((k) => k.name === "AWS_FAKE_ACCESS_KEY_ID").masked, "••••AbCd");
  assert.ok(!saved.text.includes(FAKE));
  const removed = await call("POST", "/api/keys/custom-remove", { body: { name: "AWS_FAKE_ACCESS_KEY_ID" } });
  assert.ok(!removed.json.keys.some((k) => k.name === "AWS_FAKE_ACCESS_KEY_ID"));
  assert.equal(JSON.parse(readFileSync(process.env.ADMIN_CONSOLE_KEYS, "utf8")).keys.AWS_FAKE_ACCESS_KEY_ID, undefined);
  assert.equal((await call("POST", "/api/keys/custom-remove", { body: { name: "EX_API_KEY" } })).status, 404);
});

test("키 파일·로그 어디에도 다른 키의 원문이 새지 않고, 저장 파일은 저장소 밖 경로를 기본으로 쓴다", async () => {
  const state = await call("GET", "/api/state");
  assert.ok(!state.text.includes(FAKE) && !state.text.includes("ZmFrZS1wOC"));
  const { KEYS_FILE } = KEYS;
  assert.equal(KEYS_FILE, process.env.ADMIN_CONSOLE_KEYS); // 시험은 임시 파일
  const source = readFileSync(new URL("./keys.mjs", import.meta.url), "utf8");
  assert.match(source, /join\(mainRepo\(\), "tools\/admin-console\/secrets\.local\.json"\)/);
  const ignore = readFileSync(new URL("../../.gitignore", import.meta.url), "utf8");
  assert.match(ignore, /^tools\/admin-console\/secrets\.local\.json$/m);
});

test("secret put 명령: 경로를 큰따옴표로 감싸고 \\ \" $ ` 를 막는다, 값은 들어가지 않는다", () => {
  assert.equal(KEYS.secretCommands("EX_API_KEY", "/a b/wrangler.local.toml").put, 'npx wrangler secret put EX_API_KEY --config "/a b/wrangler.local.toml"');
  assert.equal(KEYS.shQuote('/x/$HOME/"q"/`id`'), '"/x/\\$HOME/\\"q\\"/\\`id\\`"');
  assert.match(KEYS.secretCommands("EX_API_KEY", "/w.toml").pipe, /--print-key EX_API_KEY \| npx wrangler secret put EX_API_KEY --config "\/w\.toml"$/);
});

test("옛 저장소 밖 키 파일에서 한 번 옮겨 온다: 있는 이름은 덮지 않고, 옛 파일은 남기며, 응답에 원문이 없다", async () => {
  const legacy = process.env.ADMIN_CONSOLE_KEYS_LEGACY;
  assert.equal((await call("POST", "/api/keys/migrate", { body: {} })).status, 404);
  mkdirSync(join(dir, "legacy"), { recursive: true });
  writeFileSync(legacy, JSON.stringify({ keys: { MAPILLARY_TOKEN: { value: "fake-legacy-0000LGCY", expiresAt: "2027-01-31" }, ICN_API_KEY: { value: "fake-legacy-should-not-win" } }, custom: { OLD_FAKE_SLOT: { provider: "가짜" } } }));
  await call("POST", "/api/keys/set", { body: { name: "ICN_API_KEY", value: FAKE } });
  const before = await call("GET", "/api/keys");
  assert.ok(before.json.legacyFile);
  const res = await call("POST", "/api/keys/migrate", { body: {} });
  assert.equal(res.status, 200);
  assert.equal(res.json.migrated, 2);
  assert.ok(!res.text.includes("fake-legacy"));
  const stored = JSON.parse(readFileSync(process.env.ADMIN_CONSOLE_KEYS, "utf8"));
  assert.equal(stored.keys.ICN_API_KEY.value, FAKE);
  assert.equal(stored.keys.MAPILLARY_TOKEN.expiresAt, "2027-01-31");
  assert.ok(stored.custom.OLD_FAKE_SLOT);
  assert.equal(statSync(process.env.ADMIN_CONSOLE_KEYS).mode & 0o777, 0o600);
  assert.ok(readFileSync(legacy, "utf8").includes("LGCY")); // 옛 파일은 대표가 확인 뒤 지운다
  const state = await call("GET", "/api/state");
  assert.ok(!state.text.includes("fake-legacy"));
});

// ---- 현황: 아이콘을 정하지 못한 가맹점(MER1121A01) ----

const MERCHANT_CONFIG = { host: "relay.test", bucket: "test-bucket", wranglerConfig: "/x/wrangler.local.toml" };
const merchantBody = { format: "bokki-merchants-admin", version: 1, totals: { names: 2, users: 2, hits: 8 },
  items: [{ name: "수리마블", hits: 7, users: 2, lastAt: "2026-11-21T10:00:00.000Z" }, { name: "다이소 부천점", hits: 1, users: 1, lastAt: "2026-11-20T10:00:00.000Z" }] };

test("현황: 운영자 토큰은 저장소에서 읽어 서버로만 보내고 결과에는 싣지 않는다", async () => {
  const calls = [];
  const fetcher = async (url, init) => { calls.push({ url: String(url), auth: init.headers.authorization }); return Response.json(merchantBody); };
  const store = { keys: { CLASSIFIER_ADMIN_TOKEN: { value: "z".repeat(40) } } };
  const result = await currentMerchants(MERCHANT_CONFIG, store, fetcher);
  assert.equal(result.ok, true);
  assert.deepEqual(result.items.map((item) => item.name), ["수리마블", "다이소 부천점"]);
  assert.deepEqual(result.totals, merchantBody.totals);
  assert.equal(calls[0].url, "https://relay.test/merchants/admin?limit=100");
  assert.equal(calls[0].auth, `Bearer ${"z".repeat(40)}`);
  assert.equal(JSON.stringify(result).includes("z".repeat(40)), false, "토큰 원문은 화면으로 가지 않는다");
});

test("현황: 토큰 없음·미배포·토큰 불일치·서버 오류·연결 실패를 알아듣게 말한다", async () => {
  const withToken = { keys: { CLASSIFIER_ADMIN_TOKEN: { value: "z".repeat(40) } } };
  assert.equal((await currentMerchants(MERCHANT_CONFIG, { keys: {} }, async () => { throw new Error("호출되면 안 된다"); })).reason, "no_token");
  const status = async (code) => (await currentMerchants(MERCHANT_CONFIG, withToken, async () => new Response("", { status: code })));
  assert.equal((await status(404)).reason, "not_deployed");
  assert.equal((await status(401)).reason, "unauthorized");
  assert.equal((await status(503)).reason, "unavailable");
  assert.equal((await status(500)).reason, "failed");
  const offline = await currentMerchants(MERCHANT_CONFIG, withToken, async () => { throw Object.assign(new Error("fetch failed"), { cause: { code: "ENOTFOUND" } }); });
  assert.equal(offline.reason, "offline");
  assert.match(offline.message, /ENOTFOUND/);
  const odd = await currentMerchants(MERCHANT_CONFIG, withToken, async () => Response.json({ hello: 1 }));
  assert.equal(odd.reason, "failed");
});

test("현황 라우트는 접속 토큰이 있어야 하고, 운영자 토큰이 없으면 안내를 준다", async () => {
  assert.equal((await call("GET", "/api/dashboard/merchants", { token: null })).status, 401);
  const response = await call("GET", "/api/dashboard/merchants");
  assert.equal(response.status, 200);
  assert.equal(response.json.ok, false);
  assert.equal(response.json.reason, "no_token");
});

test("브라우저 스크립트(app.js)는 문법 오류가 없다 — 오류가 있으면 버튼이 하나도 작동하지 않는다", async () => {
  const { spawnSync } = await import("node:child_process");
  const check = spawnSync(process.execPath, ["--check", fileURLToPath(new URL("./app.js", import.meta.url))], { encoding: "utf8" });
  assert.equal(check.status, 0, check.stderr);
});

test("공지 영어 번역: 제목·본문을 한 번에 번역하고, 코드 울타리·잘못된 답·빈 입력을 다룬다", async () => {
  const seen = [];
  const ok = async (input) => { seen.push(JSON.parse(input)); return '```json\n{"title":"New icons","body":"Ledger icons now have colors."}\n```'; };
  assert.deepEqual(await translateNotice({ title: " 새 아이콘 ", body: "가계부 아이콘에 색이 생겼어요." }, ok), { titleEn: "New icons", bodyEn: "Ledger icons now have colors." });
  assert.deepEqual(seen[0], { title: "새 아이콘", body: "가계부 아이콘에 색이 생겼어요." });
  assert.deepEqual(await translateNotice({ title: "", body: "  " }, async () => { throw new Error("부르면 안 됨"); }), { titleEn: "", bodyEn: "" });
  await assert.rejects(translateNotice({ title: "가", body: "나" }, async () => "번역할 수 없습니다"), /읽지 못했습니다/);
  await assert.rejects(translateNotice({ title: "가", body: "나" }, async () => { throw Object.assign(new Error("x"), { code: "ENOENT" }); }), /claude 명령을 찾지 못/);
});

test("번역 길은 토큰이 있어야 열린다", async () => {
  assert.equal((await call("POST", "/api/translate", { body: { title: "가", body: "나" }, token: "x".repeat(32) })).status, 401);
});

test("AI 현황·학습: 운영자 토큰·학습 키가 없으면 서버를 부르지 않고 무엇을 저장할지 알려 준다", async () => {
  const overview = await call("GET", "/api/ai/overview");
  assert.equal(overview.status, 200);
  assert.deepEqual([overview.json.ok, overview.json.reason], [false, "no_token"]);
  const learn = await call("POST", "/api/ai/learn", { body: { dryRun: true } });
  assert.equal(learn.status, 422);
  assert.match(learn.text, /AI_LEARNING_KEY/);
  const rule = await call("POST", "/api/ai/rule", { body: { pattern: "가짜", status: "nope" } });
  assert.notEqual(rule.status, 200);
});

// ---- API 사용량(API1124A01) ----
const USAGE_ADMIN = "u".repeat(40);

/** 서버 `/admin/api-usage`가 주는 모양의 가짜 응답: 한도 표의 모든 줄 + 경계값(79%·80%·100%)과 값 없는 줄. */
function fakeUsage() {
  const filled = {
    algolia: { used: 3, limit: 5000, status: "ok" }, kakao: { used: 8000, limit: 10000, status: "warn" }, google_places: { used: 30, limit: 30, status: "full" },
    tour: { used: 790, limit: 1000, status: "ok" }, cloudflare: { used: 12, limit: 80000, status: "ok" }, ex: { used: 41, limit: null, status: "unknown" },
  };
  const rows = API_LIMITS.map((entry) => {
    const hit = filled[entry.id];
    const absent = entry.id === "voyage" || entry.id === "mongodb_atlas"; // 저장소가 아직 없는 줄(API1124B01 1-4 모양)
    const status = hit?.status ?? (entry.source === "unconnected" ? "unconnected" : absent ? "absent" : "unknown");
    return {
      id: entry.id, label: entry.label, provider: entry.provider, unit: entry.unit, source: absent ? "absent" : entry.source,
      used: { today: hit?.used ?? null, month: null, total: null }, limit: { today: hit ? hit.limit : entry.today, month: null, total: entry.total },
      remaining: { today: hit && hit.limit !== null ? Math.max(0, hit.limit - hit.used) : null }, percent: hit && hit.limit ? hit.used / hit.limit : null,
      status, configured: entry.configured ? Boolean(hit) : null, ...(entry.badge ? { badge: entry.badge } : {}),
      ...(entry.id === "algolia" ? { parts: [{ label: "Secured Key 발급", source: "server", used: 2, limit: 3000 }, { label: "기기 보고", source: "device", used: 25, limit: null, devices: 2, reportedAt: "2026-11-24T00:00:00.000Z" }] } : {}),
      note: entry.note, where: entry.where,
    };
  });
  return { format: "bokki-api-usage", version: 1, day: "2026-11-24", fetchedAt: "2026-11-24T00:00:00.000Z", rows,
    counters: [{ name: "flights", day: 20000, count: 12, limit: 400 }, { name: "ex", day: 20000, count: 41, limit: null }, { name: "algolia-search", day: 20000, count: 3, limit: 5000 }],
    device: { day: "2026-11-24", reportedAt: "2026-11-24T00:00:00.000Z", devices: 2 }, adminToken: USAGE_ADMIN };
}

/** 가짜 fetch를 넣은 운영 페이지 하나(진짜 서버를 부르지 않는다). 운영자 토큰은 임시 키 파일에 잠깐 넣었다가 되돌린다. */
async function withUsageConsole(port, fetcher, work, { adminToken = USAGE_ADMIN, clock } = {}) {
  const before = KEYS.readStore();
  const store = KEYS.readStore();
  if (adminToken) store.keys.CLASSIFIER_ADMIN_TOKEN = { value: adminToken }; else delete store.keys.CLASSIFIER_ADMIN_TOKEN;
  KEYS.writeStore(store);
  const usageServer = createConsole({ port, token: TOKEN, dryRun: true, fetcher, ...(clock ? { now: () => new Date(clock.at) } : {}) });
  await new Promise((resolve) => usageServer.listen(port, "127.0.0.1", resolve));
  const get = (path) => new Promise((resolve, reject) => {
    const req = request({ host: "127.0.0.1", port, method: "GET", path, headers: { host: `127.0.0.1:${port}`, "x-admin-token": TOKEN } }, (res) => {
      let text = ""; res.on("data", (c) => (text += c)); res.on("end", () => { let json; try { json = JSON.parse(text); } catch {} resolve({ status: res.statusCode, text, json }); });
    });
    req.on("error", reject); req.end();
  });
  try { return await work(get); } finally { await new Promise((resolve) => usageServer.close(resolve)); KEYS.writeStore(before); }
}

// 8절 10
test("API 사용량: 가짜 응답으로 모든 카드가 그려지고, 80%는 주황·100%는 빨강이며 배지 글자가 함께 있다", async () => {
  const calls = [];
  const fetcher = async (url, init) => { calls.push({ url: String(url), auth: init.headers.authorization, method: init.method }); return Response.json(fakeUsage()); };
  await withUsageConsole(18743, fetcher, async (get) => {
    const response = await get("/api/api-usage");
    assert.equal(response.status, 200);
    assert.equal(response.json.ok, true);
    assert.deepEqual(calls, [{ url: "https://relay.test/admin/api-usage", auth: `Bearer ${USAGE_ADMIN}`, method: "GET" }], "읽기만 한다");
    const cards = response.json.rows.map(UsageView.cardModel);
    assert.equal(cards.length, API_LIMITS.length);
    assert.equal(cards.length, 12, "API1124B01: MongoDB Atlas 줄이 더해져 12장");
    for (const id of ["voyage", "mongodb_atlas", "algolia", "google_places", "google_maps_ios", "tour", "kakao", "ex", "tago", "cloudflare", "posthog"]) assert.ok(cards.some((card) => card.id === id), id);
    const by = Object.fromEntries(cards.map((card) => [card.id, card]));
    assert.deepEqual([by.algolia.usageText, by.algolia.remainingText, by.algolia.badge.text, by.algolia.bar.level], ["오늘 3 / 5,000 requests", "남은 4,997", "정상", "ok"]);
    assert.deepEqual(by.algolia.bar, { label: "Algolia 오늘 사용량", now: 3, min: 0, max: 5000, percent: 0.1, level: "ok" });
    assert.deepEqual([by.tour.bar.level, by.tour.badge.text], ["ok", "정상"], "79%는 아직 정상");
    assert.deepEqual([by.kakao.bar.level, by.kakao.bar.percent, by.kakao.badge.text, by.kakao.badge.level], ["warn", 80, "경고", "warn"]);
    assert.deepEqual([by.google_places.bar.level, by.google_places.bar.percent, by.google_places.badge.text, by.google_places.remainingText], ["full", 100, "소진", "남은 0"]);
    assert.deepEqual([by.ex.usageText, by.ex.bar, by.ex.badge.text], ["오늘 41(한도 미확인) requests", null, "확인 불가"], "한도를 모르면 막대가 없다");
    assert.deepEqual([by.voyage.badge.text, by.hotpepper.badge.text, by.posthog.badge.text, by.posthog.extraBadge], ["아직 없음", "미연결", "확인 불가", "잠금됨"]);
    assert.equal(by.google_maps_ios.usageText, "오늘 쓴 수: 확인 불가");
    assert.match(by.hotpepper.usageText, /확인 불가 · 한도 1,000/);
    for (const card of cards) {
      assert.ok(card.badge.text && card.where.length > "확인하는 곳: ".length, card.id);
      if (card.bar) assert.ok(card.bar.label && card.bar.min === 0 && card.bar.max > 0 && card.bar.now >= 0, `${card.id} 막대의 aria 값`);
    }
    assert.deepEqual(by.algolia.parts.map((part) => part.text), ["2 / 3,000", "25(한도 미확인) · 기기 2대 보고 · 마지막 2026-11-24T00:00:00.000Z"]);
    assert.equal(by.mongodb_atlas.badge.text, "아직 없음");
    const sum = UsageView.summary(response.json.rows);
    assert.equal(sum.text, "실측 6종 · 확인 불가 3종 · 미연결 3종");
    assert.equal(sum.measured + sum.unknown + sum.unconnected, 12, "요약 숫자가 12줄과 맞는다");
    // 「API 키」 탭의 「오늘 쓴 수」도 같은 응답에서 온다. 값이 없는 키는 null(지금 문구 유지).
    assert.equal(UsageView.keyUsageText({ counter: "flights" }, response.json), "12 / 400");
    assert.equal(UsageView.keyUsageText({ counter: "ex" }, response.json), "41(한도 미확인)");
    assert.equal(UsageView.keyUsageText({ api: "voyage" }, response.json), null);
    assert.equal(UsageView.keyUsageText({ counter: "tago" }, response.json), null);
    assert.equal(UsageView.keyUsageText({ counter: "flights" }, { ok: false, message: "x" }), null);
    assert.equal(UsageView.keyUsageText(null, response.json), null);
    // 60초 안에는 서버를 다시 부르지 않고, 「새로 읽기」(fresh=1)는 바로 다시 읽는다.
    assert.equal((await get("/api/api-usage")).json.cached, true);
    assert.equal(calls.length, 1);
    await get("/api/api-usage?fresh=1");
    assert.equal(calls.length, 2);
  });
  // 키 화면: 서버 카운터가 있는 키는 어느 값을 읽을지(usageRef)를 함께 준다.
  const keys = (await call("GET", "/api/keys")).json.keys;
  const ref = Object.fromEntries(keys.map((key) => [key.name, key.usageRef]));
  assert.deepEqual([ref.ICN_API_KEY, ref.KAC_API_KEY, ref.GOOGLE_PLACES_KEY, ref.VOYAGE_API_KEY, ref.PIN_PEPPER], [{ counter: "flights" }, { counter: "flights" }, { counter: "google-places" }, { api: "voyage" }, null]);
  assert.match(keys.find((key) => key.name === "ICN_API_KEY").usage.limit, /하루 400회/);
  // API1124B01 11: Voyage 키 문구의 조직 상한은 서버 한도 표의 VOYAGE_TIER1 한 곳에서 온다.
  const voyageLimit = keys.find((key) => key.name === "VOYAGE_API_KEY").usage.limit;
  assert.ok(voyageLimit.includes(voyageTier1Text()), voyageLimit);
  assert.ok(voyageLimit.includes(VOYAGE_TIER1.rpm.toLocaleString("en-US")) && voyageLimit.includes(VOYAGE_TIER1.tpm["voyage-4-lite"].toLocaleString("en-US")));
  assert.equal(/현재 3 RPM/.test(voyageLimit), false, "카드 등록 전 문구는 없다");
  assert.match(keys.find((key) => key.name === "ALGOLIA_SEARCH_KEY").usage.limit, /5,000회.*3,000회/);
});

// 8절 11
test("API 사용량: 엔드포인트가 실패하면 이유를 말하고 다른 탭은 그대로 동작한다", async () => {
  const config = { host: "relay.test", bucket: "b", wranglerConfig: "w" };
  const store = { keys: { CLASSIFIER_ADMIN_TOKEN: { value: USAGE_ADMIN } } };
  assert.deepEqual((({ ok, reason }) => [ok, reason])(await currentApiUsage(config, { keys: {} }, async () => { throw new Error("호출되면 안 된다"); })), [false, "no_token"]);
  const status = (code) => currentApiUsage(config, store, async () => new Response("", { status: code }));
  for (const [code, reason] of [[404, "not_deployed"], [401, "unauthorized"], [503, "unavailable"], [500, "failed"]]) {
    const result = await status(code);
    assert.deepEqual([result.ok, result.reason], [false, reason]);
    assert.ok(result.message.length > 5, reason);
  }
  assert.equal((await currentApiUsage(config, store, async () => { throw Object.assign(new Error("fetch failed"), { cause: { code: "ENOTFOUND" } }); })).reason, "offline");
  assert.equal((await currentApiUsage(config, store, async () => Response.json({ hello: 1 }))).reason, "failed");

  await withUsageConsole(18744, async () => new Response("", { status: 503 }), async (get) => {
    const failed = await get("/api/api-usage");
    assert.equal(failed.status, 200);
    assert.deepEqual([failed.json.ok, failed.json.reason], [false, "unavailable"]);
    assert.match(failed.json.message, /운영자 토큰/);
    assert.equal((await get("/api/keys")).status, 200, "키 탭은 그대로");
    assert.equal((await get("/api/state")).status, 200);
    assert.equal((await get("/api/announcements")).status, 200, "공지 탭도 그대로");
    assert.equal((await get("/usage-view.js")).status, 200);
  });
  // 운영자 토큰이 없으면 서버를 부르지 않고 무엇을 저장할지 알려 준다. 접속 토큰이 없으면 401.
  await withUsageConsole(18745, async () => { throw new Error("호출되면 안 된다"); }, async (get) => {
    const response = await get("/api/api-usage");
    assert.deepEqual([response.status, response.json.ok, response.json.reason], [200, false, "no_token"]);
  }, { adminToken: null });
  assert.equal((await call("GET", "/api/api-usage", { token: null })).status, 401);
});

// 8절 12
test("API 사용량: 응답 JSON에 운영자 토큰이 없다(서버가 섞어 줘도 아는 칸만 넘긴다)", async () => {
  await withUsageConsole(18746, async () => Response.json(fakeUsage()), async (get) => {
    const response = await get("/api/api-usage");
    assert.equal(response.json.ok, true);
    assert.equal(response.text.includes(USAGE_ADMIN), false);
    assert.equal("adminToken" in response.json, false);
    assert.deepEqual(Object.keys(response.json).sort(), ["counters", "day", "device", "fetchedAt", "ok", "rows"]);
    assert.equal((await get("/api/keys")).text.includes(USAGE_ADMIN), false);
    assert.equal((await get("/api/state")).text.includes(USAGE_ADMIN), false, "기록에도 없다");
  });
});

// 8절 13
test("API 사용량: 탭이 보일 때만 60초마다 다시 읽고, 숨거나 창이 비활성이면 멈춘다", () => {
  let visible = false, loads = 0, nextId = 1;
  const timers = new Map();
  const refresher = UsageView.createRefresher({
    load: () => { loads++; }, isVisible: () => visible,
    setTimer: (fn, ms) => { const id = nextId++; timers.set(id, { fn, ms }); return id; }, clearTimer: (id) => timers.delete(id),
  });
  const tick = () => { for (const timer of [...timers.values()]) timer.fn(); };
  refresher.sync();
  assert.deepEqual([loads, timers.size, refresher.running], [0, 0, false], "숨어 있으면 읽지도 타이머를 걸지도 않는다");
  visible = true;
  refresher.sync();
  assert.deepEqual([loads, timers.size, [...timers.values()][0].ms], [1, 1, 60_000], "보이면 바로 한 번 읽고 60초 타이머");
  refresher.sync();
  assert.deepEqual([loads, timers.size], [1, 1], "이미 돌고 있으면 겹쳐 걸지 않는다");
  tick(); tick();
  assert.equal(loads, 3);
  visible = false;
  refresher.sync();
  assert.deepEqual([timers.size, refresher.running], [0, false], "탭이 숨으면 멈춘다");
  tick();
  assert.equal(loads, 3);
  // sync가 불리지 않은 채 숨어도 다음 틱에서 읽지 않고 스스로 멈춘다.
  visible = true; refresher.sync();
  assert.equal(loads, 4);
  visible = false; tick();
  assert.deepEqual([loads, timers.size], [4, 0]);
});

test("API 사용량 탭: 관리 메뉴에서 크레딧 뒤에 있고, 읽기 전용이다(쓰는 단추·POST 길 없음)", () => {
  const html = readFileSync(new URL("./index.html", import.meta.url), "utf8");
  const tabs = [...html.matchAll(/data-tab="([a-zA-Z]+)"/g)].map((m) => m[1]);
  // CRD1128A01 1-4: 「크레딧·사용량」은 「API 사용량」 바로 앞(설계서 8절).
  assert.deepEqual(tabs, ["reports", "notices", "status", "ai", "credits", "usage", "keys", "settings", "reset", "packs", "tripPacks"]);
  assert.ok(html.indexOf("/credits-view.js") < html.indexOf("/app.js"), "크레딧 그리는 함수도 먼저 읽힌다");
  for (const tab of tabs) assert.match(html, new RegExp(`<section id="${tab}" class="panel"`), tab);
  const section = html.slice(html.indexOf('<section id="usage"'), html.indexOf('<section id="status"'));
  assert.deepEqual([...section.matchAll(/<button id="([A-Za-z]+)"/g)].map((m) => m[1]), ["reloadUsage"]);
  assert.match(section, /AI 현황/);
  assert.ok(html.indexOf("/usage-view.js") < html.indexOf("/app.js"), "그리는 함수가 먼저 읽힌다");
  const app = readFileSync(new URL("./app.js", import.meta.url), "utf8");
  assert.equal(/api\("POST", "\/api\/api-usage/.test(app), false);
  assert.match(app, /role", "progressbar"/);
  for (const name of ["aria-valuenow", "aria-valuemin", "aria-valuemax", "aria-label"]) assert.ok(app.includes(name), name);
  const server = readFileSync(new URL("./server.mjs", import.meta.url), "utf8");
  assert.equal(server.includes('"POST /api/api-usage'), false);
});

// API1124B01 10: Atlas 줄에 값이 있으면 숫자로, 문서 수를 못 읽으면 「확인 불가」로 그린다. Voyage 카드와 숫자가 섞이지 않는다.
test("API 사용량: MongoDB Atlas 카드는 호출 수·색인 문서 수를 그대로 쓰고, 값이 없으면 확인 불가다", () => {
  const atlas = (docs) => ({ id: "mongodb_atlas", label: "MongoDB Atlas (벡터 색인)", provider: "MongoDB Atlas", unit: "requests", source: "server",
    used: { today: 8, month: null, total: null }, limit: { today: null, month: null, total: null }, remaining: { today: null }, percent: null, status: "unknown", configured: true,
    parts: [{ label: "색인된 벡터 문서 수", source: "server", used: docs, limit: null }, { label: "저장 용량·연결", source: "provider", used: null, limit: null }], note: "n", where: "w" });
  const voyage = { id: "voyage", label: "Voyage AI", provider: "Voyage AI(MongoDB Atlas)", unit: "tokens", source: "server",
    used: { today: 500, month: null, total: 900 }, limit: { today: 1_000_000, month: null, total: 150_000_000 }, remaining: { today: 999_500 }, percent: 0.0005, status: "ok", configured: true, note: "n", where: "w" };
  const shown = UsageView.cardModel(atlas(12_345));
  assert.deepEqual([shown.usageText, shown.bar, shown.badge.text], ["오늘 8(한도 미확인) requests", null, "확인 불가"], "한도가 없어 막대가 없다");
  assert.deepEqual(shown.parts.map((part) => part.text), ["12,345(한도 미확인)", "확인 불가"]);
  assert.deepEqual(UsageView.cardModel(atlas(null)).parts.map((part) => part.text), ["확인 불가", "확인 불가"]);
  const v = UsageView.cardModel(voyage);
  assert.equal(v.usageText, "오늘 500 / 1,000,000 tokens");
  assert.equal(v.usageText.includes("8"), false, "Voyage 카드는 Atlas 호출 수를 쓰지 않는다");
});

// ---- 크레딧·사용량(CRD1128A01 1-4). 크레딧 이름·금액·날짜는 시험용 가짜 값이다 ----
const CreditsView = createRequire(import.meta.url)("./credits-view.js");
const CREDIT_ADMIN = "k".repeat(40);

function fakeCredits() {
  return {
    format: "bokki-credits-status", version: 1, fetchedAt: "2026-12-14T03:00:00.000Z",
    ai: { mode: "auto", effective: "normal", month: "2026-12", spendUsd: 41, capUsd: 50, percent: 0.82, capSource: "month_cap", unknownCalls: 0,
      today: { calls: 12, failed: 1, inputTokens: 100, outputTokens: 10, usd: 0.0123, unpricedCalls: 0 } },
    cards: [
      { service: "aws", title: "Test credit", status: "warn", flags: ["manual"], estimate: { used: 41, unit: "usd", period: "month", source: "server" },
        remainingPercent: 0.15, drift: null, forecast: { exhaustsOn: "2027-01-02", unusedAtExpiry: 0 },
        grants: [{ id: "test_credit", label: "Test credit", kind: "credit", amount: 100, unit: "usd", period: "total", verified: "stated", expiresOn: "2027-06-01", dDay: 169,
          zeroLock: "unknown", zeroLockCheckedOn: null, status: "warn", percent: 0.85, actual: { remaining: 15, used: null, source: "manual", asOf: "2026-12-14T02:00:00.000Z", stale: false } }] },
      { service: "voyage", title: "Test tokens", status: "expiring", flags: [], estimate: null, remainingPercent: null, drift: null, forecast: { exhaustsOn: null, unusedAtExpiry: null },
        grants: [{ id: "test_soon", label: "Test tokens", kind: "free_quota", amount: null, unit: "tokens", period: "total", verified: "docs", expiresOn: "2026-12-30", dDay: 16,
          zeroLock: "open", zeroLockCheckedOn: "2026-12-01", status: "expiring", percent: null, actual: { remaining: null, used: null, source: null, asOf: null, stale: false } }] },
    ],
    timeline: [{ grantId: "test_soon", expiresOn: "2026-12-30", dDay: 16, zeroLock: "open" }, { grantId: "test_credit", expiresOn: "2027-06-01", dDay: 169, zeroLock: "unknown" }],
    alerts: [{ grantId: "test_soon", periodKey: "d30", level: "expiring", firstAt: "2026-12-14T03:00:00.000Z" }],
  };
}

test("크레딧 그림 모델: 배지 글자·잔여율·만료 D-Day·모르는 값은 확인 불가", () => {
  const summary = CreditsView.summaryModel(fakeCredits().ai);
  assert.equal(summary.stateText, "주의(80%)");
  assert.equal(summary.bar.level, "warn");
  assert.match(summary.text, /2026-12 서버 AI \$41 \/ \$50/);
  assert.equal(CreditsView.summaryModel(null).bar, null);
  // 2-1: 서버가 준 수준을 그대로(절약·오늘 상한·레버).
  const ai = fakeCredits().ai;
  assert.equal(CreditsView.summaryModel({ ...ai, mode: "auto", effective: "saver", level: "saver" }).stateText, "절약 모드");
  assert.equal(CreditsView.summaryModel({ ...ai, mode: "auto", effective: "on_device", level: "paused", pauseReason: "day", dayUsd: 5, dayCapUsd: 5 }).stateText,
    "정지(오늘 상한) · 오늘 $5 / $5");
  assert.equal(CreditsView.summaryModel({ ...ai, mode: "normal", effective: "normal", level: "warn" }).stateText, "주의 · 개입 강도 normal");
  const [aws, voyage] = fakeCredits().cards.map(CreditsView.cardModel);
  assert.deepEqual([aws.badge.text, aws.remainingText, aws.flagsText], ["주의", "잔여 15%", "수동 입력 포함"]);
  assert.match(aws.estimateText, /D1 실시간/);
  assert.match(aws.grants[0].measuredText, /남은 \$15 · 수동 입력/);
  assert.equal(aws.grants[0].expiryText, "만료 2027-06-01 D-169");
  assert.deepEqual([voyage.badge.text, voyage.remainingText, voyage.estimateText], ["만료임박", "잔여율 확인 불가", null]);
  assert.equal(voyage.grants[0].percentText, "쓴 비율 확인 불가");
  assert.equal(voyage.grants[0].zeroLockText, "초과 과금 열림(2026-12-01)");
  assert.deepEqual(CreditsView.timelineModel(fakeCredits().timeline).map((t) => t.soon), [true, false]);
  assert.deepEqual([CreditsView.dDayText(0), CreditsView.dDayText(-2), CreditsView.dDayText(null)], ["D-Day", "D+2(지남)", ""]);
  assert.match(CreditsView.alertModel(fakeCredits().alerts[0]).text, /만료 30일 안/);
});

test("크레딧 입력 칸: 빈 금액은 null, 틀린 id·금액은 거절, 수동 실측은 manual 출처", () => {
  const ok = CreditsView.grantFromForm({ id: "test_credit", service: "aws", label: " 시험 ", kind: "credit", amount: "1,000", unit: "usd", period: "total", verified: "stated", expiresOn: "", zeroLock: "" });
  assert.deepEqual([ok.value.amount, ok.value.label, ok.value.expiresOn, ok.value.zeroLock], [1000, "시험", null, "unknown"]);
  assert.equal(CreditsView.grantFromForm({ id: "test", service: "aws", label: "x", amount: "" }).value.amount, null);
  assert.ok(CreditsView.grantFromForm({ id: "Bad Id", service: "aws", label: "x" }).error);
  assert.ok(CreditsView.grantFromForm({ id: "ok", service: "aws", label: "x", amount: "-1" }).error);
  const snap = CreditsView.snapshotFromForm({ grantId: "test_credit", metric: "used", value: "12.5", day: "2026-12-14", unit: "usd" }, 123);
  assert.deepEqual(snap.value, { grantId: "test_credit", metric: "used", day: "2026-12-14", source: "manual", value: 12.5, unit: "usd", observedAt: 123 });
  assert.ok(CreditsView.snapshotFromForm({ value: "", day: "2026-12-14" }, 1).error);
  assert.ok(CreditsView.snapshotFromForm({ value: "1", day: "14/12" }, 1).error);
});

test("크레딧 탭 중계: 이 맥의 토큰으로 서버를 부르고 토큰은 브라우저로 나가지 않는다", async () => {
  const calls = [];
  const fetcher = async (url, init) => {
    calls.push({ url: String(url), auth: init.headers.authorization, method: init.method, body: init.body ? JSON.parse(init.body) : undefined });
    if (String(url).endsWith("/admin/credits-status")) return Response.json({ ...fakeCredits(), adminToken: CREDIT_ADMIN });
    if (String(url).endsWith("/admin/credits/grants")) return init.body.includes("Bad") ? Response.json({ errors: [{ index: 0, field: "id" }] }, { status: 422 }) : Response.json({ ok: true, grants: [] });
    return new Response(null, { status: 204 });
  };
  const port = 18745;
  const before = KEYS.readStore();
  const store = KEYS.readStore();
  store.keys.CLASSIFIER_ADMIN_TOKEN = { value: CREDIT_ADMIN };
  KEYS.writeStore(store);
  const console2 = createConsole({ port, token: TOKEN, dryRun: true, fetcher });
  await new Promise((resolve) => console2.listen(port, "127.0.0.1", resolve));
  const send = (method, path, body) => new Promise((resolve, reject) => {
    const req = request({ host: "127.0.0.1", port, method, path, headers: { host: `127.0.0.1:${port}`, "x-admin-token": TOKEN, ...(body ? { "content-type": "application/json" } : {}) } }, (res) => {
      let text = ""; res.on("data", (c) => (text += c)); res.on("end", () => { let json; try { json = JSON.parse(text); } catch {} resolve({ status: res.statusCode, text, json }); });
    });
    req.on("error", reject); if (body) req.write(JSON.stringify(body)); req.end();
  });
  try {
    const read = await send("GET", "/api/credits");
    assert.equal(read.status, 200);
    assert.equal(read.json.ok, true);
    assert.equal(read.json.cards.length, 2);
    assert.ok(!read.text.includes(CREDIT_ADMIN), "토큰은 응답에 없다");
    assert.equal(read.json.adminToken, undefined, "모르는 칸은 넘기지 않는다");
    assert.equal((await send("POST", "/api/credits/grants", { grants: [{ id: "test_credit" }] })).status, 200);
    const bad = await send("POST", "/api/credits/grants", { grants: [{ id: "Bad" }] });
    assert.equal(bad.status, 422);
    assert.match(bad.text, /0:id/);
    assert.equal((await send("POST", "/api/credits/snapshots", { items: [{ grantId: "test_credit", metric: "remaining", day: "2026-12-14", source: "manual", value: 1, unit: "usd", observedAt: 1 }] })).status, 200);
    assert.equal((await send("POST", "/api/credits/ack", { grantId: "test_soon", periodKey: "d30", level: "expiring" })).status, 200);
    assert.deepEqual(calls.map((c) => [c.method, c.url.replace("https://relay.test", "")]), [
      ["GET", "/admin/credits-status"], ["PUT", "/admin/credits/grants"], ["PUT", "/admin/credits/grants"], ["POST", "/admin/credits/snapshots"], ["POST", "/admin/credits/alerts/ack"]]);
    assert.ok(calls.every((c) => c.auth === `Bearer ${CREDIT_ADMIN}`));
    assert.deepEqual([calls[3].body.format, calls[3].body.version], ["bokki-credit-snapshots", 1], "형식 머리는 맥 쪽이 붙인다");
    const page = await send("GET", "/credits-view.js");
    assert.equal(page.status, 200);
  } finally { await new Promise((resolve) => console2.close(resolve)); KEYS.writeStore(before); }
});

test("크레딧 2-1 레버·2-4 잔액 제안·2-3 동기화 라우트: 확인창 미리보기, auto_confidence 분리, 낡은 실측 차단, 토큰 비노출", async () => {
  const base = { server_ai_mode: "auto", guard_warn_ratio: 0.8, guard_saver_ratio: 0.95, spend_day_cap_usd: null, azure_fallback: true, spend_month_cap_usd: 50, credit_remaining_usd: 100, credit_floor_usd: 20 };
  const ok = CreditsView.leverFromForm({ ...base, server_ai_mode: "saver", spend_day_cap_usd: "5", azure_fallback: false }, base);
  assert.equal(ok.error, undefined);
  assert.deepEqual(ok.patch.server_ai_mode, "saver");
  assert.deepEqual(ok.patch.spend_day_cap_usd, 5);
  assert.deepEqual(ok.patch.azure_fallback, false);
  assert.deepEqual(ok.changes.map((c) => c.key), ["server_ai_mode", "spend_day_cap_usd", "azure_fallback"]);
  const confirmText = CreditsView.leverConfirmText(ok.changes);
  assert.match(confirmText, /개입 강도: 자동\(auto\) → 절약 고정\(saver\)/);
  assert.match(confirmText, /하루 지출 상한\(USD\): 없음\(비움\) → \$5/);
  assert.ok(CreditsView.leverFromForm({ ...base, guard_warn_ratio: "0.95", guard_saver_ratio: "0.9" }, base).error, "주의 기준 >= 절약 기준 거절");
  assert.ok(CreditsView.leverFromForm({ ...base, server_ai_mode: "turbo" }, base).error);

  // 2-4: 신선한 AWS 실측은 제안 버튼 열림, 48시간 넘은 낡은 실측은 차단(정지 해제 불가).
  const freshSug = CreditsView.suggestionModel({ creditRemainingUsd: 480, currentCreditRemainingUsd: 100, asOf: "2026-12-15T00:00:00Z", blockedByStale: false });
  assert.deepEqual([freshSug.available, freshSug.amount], [true, 480]);
  const staleSug = CreditsView.suggestionModel({ creditRemainingUsd: null, blockedByStale: true });
  assert.deepEqual([staleSug.available, staleSug.blockedByStale], [false, true]);
  assert.match(staleSug.text, /48시간/);

  // index.html에 개입 강도 레버·동기화 버튼·auto_confidence 별도 라벨이 있다.
  const html = readFileSync(new URL("./index.html", import.meta.url), "utf8");
  assert.match(html, /id="creditLevers"/);
  assert.match(html, /id="syncCredits"/);
  assert.match(html, /바로 반영 기준\(확신도\)/);

  // GET /api/ai/config 토큰·알 수 없는 키 비노출 + POST /api/credits/sync 연습 모드 동작.
  const fetcher = async (url) => {
    const href = String(url);
    if (href.endsWith("/ai/admin/config")) return Response.json({ config: { ...base, secretLeak: CREDIT_ADMIN } });
    if (href.endsWith("/admin/credits-status")) return Response.json(fakeCredits());
    return new Response(null, { status: 204 });
  };
  const port = 18747;
  const before = KEYS.readStore();
  const store = KEYS.readStore();
  store.keys.CLASSIFIER_ADMIN_TOKEN = { value: CREDIT_ADMIN };
  KEYS.writeStore(store);
  const console3 = createConsole({ port, token: TOKEN, dryRun: true, fetcher });
  await new Promise((resolve) => console3.listen(port, "127.0.0.1", resolve));
  const send = (method, path, body) => new Promise((resolve, reject) => {
    const req = request({ host: "127.0.0.1", port, method, path, headers: { host: `127.0.0.1:${port}`, "x-admin-token": TOKEN, ...(body ? { "content-type": "application/json" } : {}) } }, (res) => {
      let text = ""; res.on("data", (c) => (text += c)); res.on("end", () => { let json; try { json = JSON.parse(text); } catch {} resolve({ status: res.statusCode, text, json }); });
    });
    req.on("error", reject); if (body) req.write(JSON.stringify(body)); req.end();
  });
  try {
    const cfg = await send("GET", "/api/ai/config");
    assert.equal(cfg.status, 200);
    assert.equal(cfg.json.ok, true);
    assert.equal(cfg.json.config.server_ai_mode, "auto");
    assert.equal(cfg.json.config.secretLeak, undefined);
    assert.equal(cfg.text.includes(CREDIT_ADMIN), false);

    const synced = await send("POST", "/api/credits/sync", { dryRun: true });
    assert.equal(synced.status, 200);
    assert.equal(synced.json.ok, true);
    assert.equal(synced.json.dryRun, true);
    assert.equal(synced.text.includes(CREDIT_ADMIN), false);
  } finally { await new Promise((resolve) => console3.close(resolve)); KEYS.writeStore(before); }
});

test("도시 팩은 관리자 확인 후 한 번만 게시하고 연습에서는 전송하지 않는다", async () => {
  const make = "/api/trip-packs/build", post = "/api/trip-packs/publish";
  assert.equal((await call("POST", make, { body: {}, token: null })).status, 401);
  const response = await call("POST", make, { body: {} });
  assert.equal(response.status, 200, response.text);
  const { buildId, packs } = response.json;
  assert.ok(packs.length >= 3 && packs.every(p => !p.city.startsWith("_")));
  const body = { buildId, confirm: true };
  assert.equal((await call("POST", post, { body: { buildId } })).status, 409);
  assert.equal((await call("POST", post, { body: { ...body, buildId: "stale" } })).status, 409);
  assert.deepEqual((await call("POST", post, { body })).json, { count: packs.length, dryRun: true });
  assert.equal((await call("POST", post, { body })).status, 409);
});

test("도시 팩은 변조·역행·누락·파일 실패·동시 변경 때 공개 목록을 교체하지 않는다", async () => {
  const { inspectTripPacks, publishTripPacks, catalogKey } = await import("./trip-packs.mjs");
  const response = await call("POST", "/api/trip-packs/build", { body: {} });
  const build = inspectTripPacks(join(process.env.ADMIN_CONSOLE_BUILD_ROOT, "trip-" + response.json.buildId));
  const keys = [];
  const put = async file => keys.push(file.key);
  const empty = async () => null;
  const original = build.catalog;
  assert.equal(await publishTripPacks(build, empty, put), original.packs.length);
  assert.equal(keys.at(-1), catalogKey);
  assert.equal(keys.length, original.packs.length * 2 + 1);
  keys.length = 0;
  assert.equal(await publishTripPacks(build, async () => original, put), 0);
  for (const change of ["version", "missing", "hash"]) {
    const live = structuredClone(original);
    const old = live.packs[0];
    if (change === "version") {
      old.version++;
      old.archive.key = `packs/trip/${old.city}/${old.version}/items.json`;
    } else if (change === "missing") {
      old.city = "absent";
      old.archive.key = `packs/trip/absent/${old.version}/items.json`;
    } else old.archive.sha256 = "0".repeat(64);
    await assert.rejects(publishTripPacks(build, async () => live, put), /버전|기존 도시/);
  }
  assert.deepEqual(keys, []);
  await assert.rejects(publishTripPacks(build, empty, async file => {
    if (keys.length) throw new Error("중단");
    await put(file);
  }), /중단/);
  let reads = 0;
  await assert.rejects(publishTripPacks(build, async () => reads++ ? original : null, put), /서버 목록/);
  assert.ok(!keys.includes(catalogKey));
  keys.length = 0;
  writeFileSync(build.files.at(-2).file, "{}");
  await assert.rejects(publishTripPacks(build, empty, put), /변경/);
  assert.deepEqual(keys, []);
});

test("도시팩은 실제 폴더 한 곳만 골라 검사하고 모호한 선택과 오래된 목록을 거절한다", async () => {
  const list = await call("GET", "/api/trip-packs");
  const { local, catalogHash: baseCatalogHash } = list.json;
  assert.ok(local.length >= 3 && local.every(p => !p.city.startsWith("_")));
  const city = local[0].city;
  const build = body => call("POST", "/api/trip-packs/build", { body });
  for (const cities of [[], [city, city], ["../" + city], ["_fixture"], city]) {
    assert.equal((await build({ cities })).status, 422);
  }
  assert.equal((await build({ cities: [city], baseCatalogHash: "old" })).status, 409);
  const selected = await build({ cities: [city], baseCatalogHash });
  assert.deepEqual(selected.json.packs.map(p => p.city), [city]);
  assert.equal(selected.json.packs[0].count, local[0].count);
  assert.equal(selected.json.changes.length, 1);
});

test("선택 도시와 버전이 같은 운영 항목, Mac에 없는 도시 및 추가 필드는 원본대로 보존한다", async () => {
  const { inspectTripPacks, prepareTripPacks, publishTripPacks, catalogKey } = await import("./trip-packs.mjs");
  const api = createPackClient({ dryRun: true });
  const { local } = await api("trip-packs");
  const cities = local.slice(0, 2).map(p => p.city);
  const built = await api("trip-packs/build", { cities });
  const input = inspectTripPacks(join(process.env.ADMIN_CONSOLE_BUILD_ROOT, "trip-" + built.buildId));
  const [first, second] = built.packs;
  const other = { ...first, city: "remote", archive: { ...first.archive, key: `packs/trip/remote/${first.version}/items.json` } };
  const live = { ...input.catalog, extra: true, packs: [{ ...first, keep: true }, other] };
  const prepared = prepareTripPacks(input, live, cities);
  assert.deepEqual(prepared.changes, [second]);
  const keys = [];
  const upload = file => keys.push(file.key);
  await assert.rejects(publishTripPacks(prepared, async () => ({ ...live, extra: false }), upload), /목록이 변경/);
  assert.equal(keys.length, 0);
  assert.equal(await publishTripPacks(prepared, async () => live, upload), 1);
  assert.deepEqual(keys, [second.archive.key, `packs/trip/${second.city}/${second.version}/index.json`, catalogKey]);
  const output = JSON.parse(readFileSync(prepared.files.at(-1).file));
  assert.equal(output.extra, true);
  for (const pack of live.packs) assert.deepEqual(output.packs.find(p => p.city === pack.city), pack);
});

test("팩 명령은 기본 검사만 하고 선택·날짜·기준 목록이 달라진 확인값을 거절한다", async () => {
  const original = remote.catalog;
  const client = createPackClient({ dryRun: true });
  const commits = [];
  const api = (path, body) => {
    if (/\/(schedule|publish)$/.test(path)) commits.push(path);
    return client(path, body);
  };
  try {
    remote.catalog = { ...original, packs: [] };
    const list = await runPacks(["list"], api);
    const [one, two] = list.cities.local;
    const pack = list.events.local.find(p => p.version);
    const city = ["city", one.id];
    const event = ["event", pack.id, String(pack.version)];
    const dates = ["--from", "2026-12-29", "--until", "2027-01-03"];
    const check = await runPacks(city, api);
    const preview = await runPacks([...event, ...dates], api);
    assert.equal(preview.plan.schedule[0].to, "2027-01-03T00:00:00+09:00");
    await assert.rejects(runPacks(["city", two.id, "--publish", check.approval], api), /확인값/);
    await assert.rejects(runPacks([...event, "--manifest", "--publish", preview.approval], api), /확인값/);
    remote.catalog = { ...original, packs: [{ id: "other", version: 1 }] };
    await assert.rejects(runPacks([...event, ...dates, "--publish", preview.approval], api), /확인값/);
    assert.deepEqual(commits, []);
    remote.catalog = { ...original, packs: [] };
    assert.equal((await runPacks([...city, "--publish", check.approval], api)).status, "연습 완료");
    assert.equal((await runPacks([...event, ...dates, "--publish", preview.approval], api)).status, "연습 완료");
    assert.deepEqual(commits, ["trip-packs/publish", "packs/publish"]);
  } finally { remote.catalog = original; }
});

test("기간 명령은 운영 버전과 날짜를 검증하고 바뀌지 않은 기간은 보내지 않는다", async () => {
  const original = remote.catalog;
  const api = createPackClient({ dryRun: true });
  const args = ["period", "test", "2"];
  try {
    remote.catalog = { ...original, packs: [{ id: "test", version: 2 }] };
    assert.equal((await runPacks([...args, "--manifest"], api)).status, "변경 없음");
    const pause = await runPacks([...args, "--pause"], api);
    assert.deepEqual(pause.plan.schedule, []);
    assert.equal((await runPacks([...args, "--pause", "--publish", pause.approval], api)).status, "연습 완료");
    await assert.rejects(runPacks(["period", "test", "1", "--pause"], api), /버전/);
    for (const invalid of [[], ["--pause", "--pause"], ["--manifest", "--pause"],
      ["--from", "2026-02-30", "--until", "2026-03-10"], ["--from", "2026-12-29", "--until", "2026-12-29"]]) {
      await assert.rejects(runPacks([...args, ...invalid], api));
    }
  } finally { remote.catalog = original; }
});

test("팩 명령은 실제 전송 결과와 서버 목록이 일치할 때만 배포됨을 표시한다", async () => {
  const args = ["period", "demo", "1", "--pause"];
  const before = { packs: [{ id: "demo", version: 1 }] };
  const after = withSchedule(before, "demo", []);
  let current = before;
  const fake = async path => path === "packs/schedule" ? { catalogHash: catalogHash(after) }
    : { catalog: current, catalogHash: catalogHash(current) };
  const { approval } = await runPacks(args, fake);
  const publish = [...args, "--publish", approval];
  await assert.rejects(runPacks(publish, fake), /전송 후 서버 목록/);
  const result = await runPacks(publish, async path => {
    if (path === "packs/schedule") current = after;
    return fake(path);
  });
  assert.equal(result.status, "배포됨");
});
