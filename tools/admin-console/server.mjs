// ADM1120A01: 이 맥에서만 여는 운영 페이지. 공지(`announcements/latest.json`)와 시즌 팩(`.bpack` + `packs/season/index.json`)을 R2에 올린다.
//
//   node tools/admin-console/server.mjs            # 127.0.0.1 에서 열고, 접속 주소(일회용 토큰 포함)를 출력하고 브라우저를 연다
//   node tools/admin-console/server.mjs --dry-run  # 올리기 명령을 실행하지 않고 기록만 한다(연습·시험용)
//
// - 외부로 열지 않는다: 127.0.0.1 에만 묶고, Host 머리글이 127.0.0.1·localhost 가 아니면 거절한다(DNS 리바인딩 차단).
// - 로그인 대신 실행할 때마다 새로 만드는 토큰을 쓴다. 토큰은 이 맥 터미널에만 찍히고, API는 `X-Admin-Token` 머리글이 맞아야 답한다
//   (다른 사이트의 스크립트는 사용자 머리글을 붙이면 사전 요청이 필요한데 이 서버는 CORS에 답하지 않는다).
// - 올리는 길은 기존과 같다: `npx wrangler r2 object put … --remote --config <wrangler.local.toml>`. 비밀값은 다루지 않는다(wrangler 로그인 그대로).
// - 공지 검사·합치기는 `server/trip-relay/scripts/announce.mjs`, 팩 묶기는 `scripts/season-pack/build_bpack.py`를 그대로 부른다.
import { catalogKey, inspectTripPacks, prepareTripPacks, publishTripPacks, tripEntries } from "./trip-packs.mjs";
import { execFile } from "node:child_process";
import { tmpdir } from "node:os";
import { createHash, randomBytes, timingSafeEqual } from "node:crypto";
import { existsSync, mkdirSync, readdirSync, readFileSync, realpathSync, statSync, writeFileSync } from "node:fs";
import { createServer } from "node:http";
import { dirname, isAbsolute, join, relative, resolve, sep } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";
import { adminCall as aiAdmin, runClaudeRules, runNightly } from "./ai-learning.mjs";
import { NOTIFIED_FILE, syncCredits } from "./credits-sync.mjs";
import { readReports } from "./reports.mjs";
import { appBuildValue, KEYS_FILE, KIND_LABEL, LEGACY_KEYS_FILE, checkCustom, migrateLegacy, checkMeta, checkValue, knownKey, parseSecretList, publicView, readStore, storeMode, writeStore } from "./keys.mjs";

const HERE = dirname(fileURLToPath(import.meta.url));
export const REPO = resolve(HERE, "../..");
const ANNOUNCE = await import(pathToFileURL(join(REPO, "server/trip-relay/scripts/announce.mjs")).href);
const SEED_ROOT = join(REPO, "Packages/SeasonPackKit/Sources/SeasonPackKit/Resources/seed");
const SEASON_ROOT = join(REPO, "seed/season");
// 시험은 이 두 경로를 임시 폴더로 바꾼다.
const BUILD_ROOT = process.env.ADMIN_CONSOLE_BUILD_ROOT ?? join(REPO, "build/admin-console");
const CONFIG_FILE = process.env.ADMIN_CONSOLE_CONFIG ?? join(HERE, "config.local.json");
const CATALOG_KEY = "packs/season/index.json";
const ANNOUNCE_KEY = "announcements/latest.json";
const MAX_BODY = 256 * 1024;

/** 작업용 사본(git worktree)이면 원래 저장소 폴더. git 제외 파일(xcconfig·wrangler.local.toml)은 거기에만 있다. */
export function mainCheckout(repo = REPO) {
  try {
    const text = readFileSync(join(repo, ".git"), "utf8"); // worktree에서는 파일: "gitdir: <main>/.git/worktrees/<name>"
    const gitdir = /^gitdir:\s*(.+)$/m.exec(text)?.[1]?.trim();
    const marker = gitdir ? gitdir.lastIndexOf(`${sep}.git${sep}worktrees${sep}`) : -1;
    return marker > 0 ? gitdir.slice(0, marker) : repo;
  } catch { return repo; }
}

const firstExisting = (paths) => paths.find((path) => existsSync(path)) ?? paths[0];

/** 기본 설정. 호스트는 앱 빌드 설정(`TRIP_RELAY_HOST`)에서 읽는다(공개 저장소에 적지 않음). */
export function defaultConfig(repo = REPO) {
  const roots = [...new Set([repo, mainCheckout(repo)])];
  let host = "";
  const candidates = [
    ...roots.map((root) => join(root, "TaptionPlan/AppSecrets.local.xcconfig")),
    ...roots.map((root) => join(root, "TaptionPlan/AppSecrets.xcconfig")),
  ];
  for (const file of candidates) {
    try {
      const line = readFileSync(file, "utf8").split("\n").find((l) => /^\s*TRIP_RELAY_HOST\s*=/.test(l));
      const found = line ? line.split("=").slice(1).join("=").replace(/\/\/.*$/, "").replace(/^https?:\$\(\)\/\//, "").replace(/^https?:\/\//, "").trim() : "";
      if (found) { host = found; break; }
    } catch {}
  }
  let bucket = "";
  try {
    const toml = readFileSync(join(repo, "server/trip-relay/wrangler.toml"), "utf8");
    bucket = /binding\s*=\s*"PUBLIC_BUCKET"\s*\n\s*bucket_name\s*=\s*"([^"]+)"/.exec(toml)?.[1] ?? "";
  } catch {}
  return { host, bucket, wranglerConfig: firstExisting(roots.map((root) => join(root, "server/trip-relay/wrangler.local.toml"))) };
}

export function loadConfig() {
  const base = defaultConfig();
  try { return { ...base, ...JSON.parse(readFileSync(CONFIG_FILE, "utf8")) }; } catch { return base; }
}

const HOST_NAME = /^[A-Za-z0-9.-]{1,253}(:\d{1,5})?$/;
const BUCKET_NAME = /^[a-z0-9][a-z0-9-]{1,62}$/;

export function validateConfig(config) {
  const errors = [];
  if (!HOST_NAME.test(config.host ?? "")) errors.push("서버 주소는 호스트 이름만(https:// 없이)");
  if (!BUCKET_NAME.test(config.bucket ?? "")) errors.push("버킷 이름은 소문자·숫자·-");
  if (typeof config.wranglerConfig !== "string" || !config.wranglerConfig.endsWith(".toml")) errors.push("wrangler 설정은 .toml 파일 경로");
  return errors;
}

// ---- 서버에서 읽기(공개 GET만) ----

async function fetchJSON(url, fallback) {
  let response;
  try { response = await fetch(url, { headers: { "cache-control": "no-cache" } }); }
  catch (error) { throw new Error(`${url} 에 연결하지 못했습니다(${error.cause?.code ?? error.message}). 설정의 서버 주소와 인터넷 연결을 확인하세요.`); }
  if (response.status === 404 && fallback !== undefined) return fallback;
  if (!response.ok) throw new Error(`${url} 읽기 실패(${response.status})`);
  return response.json();
}

/** 현황(MER1121A01): 앱이 아이콘을 정하지 못한 가맹점 이름 모음을 서버의 운영자 길로 읽는다. 토큰은 이 맥의 키 저장소에서 읽고 화면에는 주지 않는다. */
export async function currentMerchants(config, store, fetcher = fetch) {
  needHost(config);
  const token = store.keys?.CLASSIFIER_ADMIN_TOKEN?.value;
  if (!token) return { ok: false, reason: "no_token", message: "API 키 탭에 CLASSIFIER_ADMIN_TOKEN(서버 운영자 토큰)을 저장하면 읽을 수 있습니다." };
  let response;
  try { response = await fetcher(`https://${config.host}/merchants/admin?limit=100`, { headers: { authorization: `Bearer ${token}`, "cache-control": "no-cache" } }); }
  catch (error) { return { ok: false, reason: "offline", message: `서버에 연결하지 못했습니다(${error.cause?.code ?? error.message}).` }; }
  if (response.status === 404) return { ok: false, reason: "not_deployed", message: "서버에 이 기능이 아직 배포되지 않았습니다(배포와 D1 마이그레이션 0003 뒤에 보입니다)." };
  if (response.status === 401) return { ok: false, reason: "unauthorized", message: "서버의 운영자 토큰과 저장한 값이 다릅니다. API 키 탭에서 다시 넣으세요." };
  if (response.status === 503) return { ok: false, reason: "unavailable", message: "서버에 운영자 토큰이나 D1 저장소가 아직 없습니다." };
  if (!response.ok) return { ok: false, reason: "failed", message: `서버가 ${response.status}로 답했습니다.` };
  const body = await response.json().catch(() => null);
  if (body?.format !== "bokki-merchants-admin" || !Array.isArray(body.items)) return { ok: false, reason: "failed", message: "서버 응답 모양이 다릅니다." };
  return { ok: true, totals: body.totals, items: body.items };
}

/**
 * API 사용량(API1124A01): 서버의 운영자 길 `/admin/api-usage`를 이 맥의 토큰으로 대신 부른다. 읽기만 한다.
 * 토큰은 브라우저로 내보내지 않고, 서버 응답에서도 아는 칸(날짜·줄·카운터·기기 보고)만 골라 넘긴다.
 */
export async function currentApiUsage(config, store, fetcher = fetch) {
  const result = await aiAdmin(config, store, "/admin/api-usage", {}, fetcher);
  if (!result.ok) {
    const message = result.reason === "not_deployed" ? "서버에 이 기능이 아직 배포되지 않았습니다(서버 배포 뒤에 보입니다)."
      : result.reason === "unavailable" ? "서버에 운영자 토큰(CLASSIFIER_ADMIN_TOKEN, 32자 이상)이 아직 없습니다." : result.message;
    return { ok: false, reason: result.reason, message };
  }
  const data = result.data;
  if (data?.format !== "bokki-api-usage" || !Array.isArray(data.rows) || !Array.isArray(data.counters)) return { ok: false, reason: "failed", message: "서버 응답 모양이 다릅니다." };
  return { ok: true, day: data.day ?? null, fetchedAt: data.fetchedAt ?? null, rows: data.rows, counters: data.counters, device: data.device ?? null };
}

/**
 * 크레딧·사용량(CRD1128A01 1-4): 서버 `/admin/credits-status`를 이 맥의 토큰으로 대신 읽는다.
 * 토큰은 브라우저로 내보내지 않고, 응답에서 아는 칸만 넘긴다.
 */
export async function currentCredits(config, store, fetcher = fetch) {
  const result = await aiAdmin(config, store, "/admin/credits-status", {}, fetcher);
  if (!result.ok) {
    const message = result.reason === "not_deployed" ? "서버에 이 기능이 아직 배포되지 않았습니다(서버 배포 뒤에 보입니다)."
      : result.reason === "unavailable" ? "서버에 운영자 토큰(CLASSIFIER_ADMIN_TOKEN, 32자 이상)이 아직 없습니다." : result.message;
    return { ok: false, reason: result.reason, message };
  }
  const data = result.data;
  if (data?.format !== "bokki-credits-status") return { ok: false, reason: "failed", message: "서버 응답 모양이 다릅니다." };
  return {
    ok: true, fetchedAt: data.fetchedAt ?? null, snapshotRef: data.snapshotRef ?? null,
    ai: data.ai ?? null, cards: data.cards ?? null, timeline: data.timeline ?? null, alerts: data.alerts ?? null, suggestion: data.suggestion ?? null,
  };
}

const SAFE_AI_CONFIG_KEYS = [
  "server_ai_mode", "guard_warn_ratio", "guard_saver_ratio", "spend_day_cap_usd", "azure_fallback",
  "spend_month_cap_usd", "credit_remaining_usd", "credit_floor_usd",
  "pro_weekly", "pro_lifetime", "fallback_minutes", "auto_confidence", "external_first",
];

/** AI 운영 레버 읽기(토큰·미지원 칸 제외, 아는 레버 키만 화이트리스트로 넘긴다). */
export async function currentAiConfig(config, store, fetcher = fetch) {
  const result = await aiAdmin(config, store, "/ai/admin/config", {}, fetcher);
  if (!result.ok) return { ok: false, reason: result.reason, message: result.message };
  const raw = result.data?.config ?? {};
  const picked = {};
  for (const key of SAFE_AI_CONFIG_KEYS) if (key in raw) picked[key] = raw[key];
  return { ok: true, config: picked };
}

/** 크레딧 쓰기 세 길. 서버가 422로 답하면 칸 이름을 그대로 보여 준다. */
async function creditsWrite(config, store, path, method, body, fetcher) {
  const result = await aiAdmin(config, store, path, { method, body }, fetcher);
  if (!result.ok) throw Object.assign(new Error(result.message), { status: 422 });
  return result.data ?? { ok: true };
}

// ---- 복희 AI 학습 상태(AIG1122A01 Step 5) ----
const LEARNING_STATE = process.env.ADMIN_CONSOLE_LEARNING_STATE ?? join(dirname(fileURLToPath(import.meta.url)), "ai-learning.state.json");
function readLearningState() {
  try { return JSON.parse(readFileSync(LEARNING_STATE, "utf8")); } catch { return { since: 0 }; }
}
function writeLearningState(value) { writeFileSync(LEARNING_STATE, JSON.stringify(value) + "\n", { mode: 0o600 }); }

// ---- 공지 영어 번역(대표 지시 2026-11-22) ----
// 이 맥의 `claude` 명령(구독 로그인)으로 번역한다. API 키가 따로 필요 없고, 보내는 글은 어차피 공개할 공지 제목·본문뿐이다.
// 프로젝트 폴더가 아닌 임시 폴더에서, 도구 없이, 세션을 남기지 않고 부른다.
const TRANSLATE_PROMPT = "You are a translation function for a mobile app named BOKKI Plan. Translate the Korean string values of the JSON on stdin into natural, concise, friendly English suitable for an in-app notice. Keep the keys and any line breaks. Terms: 가계부 = ledger, 기록 = log, 여행 = trip, 설정 = Settings. Output only the JSON object, with no code fences or commentary.";

export function runClaudeTranslate(input) {
  return new Promise((resolveRun, reject) => {
    const child = execFile("claude", ["-p", "--model", "haiku", "--tools", "", "--no-session-persistence", "--system-prompt", TRANSLATE_PROMPT],
      { cwd: tmpdir(), timeout: 90_000, maxBuffer: 1 << 20 },
      (error, stdout) => (error ? reject(error) : resolveRun(stdout)));
    child.stdin.end(input);
  });
}

/** 제목·본문(한국어)을 영어로. 어느 한쪽이 비어 있으면 그 칸은 비워서 돌려준다. */
export async function translateNotice({ title = "", body = "" }, runner = runClaudeTranslate) {
  const source = { title: String(title).trim(), body: String(body).trim() };
  if (!source.title && !source.body) return { titleEn: "", bodyEn: "" };
  let raw;
  try { raw = await runner(JSON.stringify(source)); }
  catch (error) { throw Object.assign(new Error(error.code === "ENOENT" ? "이 맥에서 claude 명령을 찾지 못했습니다" : `번역하지 못했습니다(${error.killed ? "시간 초과" : error.message})`), { status: 502 }); }
  let parsed;
  try { parsed = JSON.parse(String(raw).trim().replace(/^```(?:json)?\s*|\s*```$/g, "")); } catch { parsed = null; }
  if (!parsed || typeof parsed.title !== "string" || typeof parsed.body !== "string") throw Object.assign(new Error("번역 결과를 읽지 못했습니다. 다시 눌러 보세요"), { status: 502 });
  return { titleEn: parsed.title.trim().slice(0, 100), bodyEn: parsed.body.trim().slice(0, 2000) };
}

const emptyCatalog = () => ({ format: "bokki-season-packs", schema: 1, packs: [] });
const needHost = (config) => { if (validateConfig(config).length) throw Object.assign(new Error("설정 탭에서 서버 주소·버킷·wrangler 설정을 먼저 채우세요"), { status: 422 }); };
const currentAnnouncements = (config) => needHost(config) ?? fetchJSON(`https://${config.host}/public/announcements`);
// 방금 올린 목록과 다음 편집의 기준을 같은 공개 경로에서 캐시 없이 확인한다.
async function currentCatalog(config, expectedHash) {
  needHost(config);
  const catalog = await fetchJSON(`https://${config.host}/public/assets/${CATALOG_KEY}?check=${randomBytes(8).toString("hex")}`, emptyCatalog());
  if (!Array.isArray(catalog?.packs)) throw new Error("시즌 팩 목록을 확인할 수 없습니다.");
  if (expectedHash !== undefined && expectedHash !== catalogHash(catalog)) {
    throw Object.assign(new Error("서버 목록이 바뀌었습니다. 새로 읽고 다시 확인해 주세요."), { status: 409 });
  }
  return catalog;
}

// ---- 올리기(wrangler) ----

function run(command, args, options) {
  return new Promise((resolvePromise) => {
    execFile(command, args, { maxBuffer: 8 * 1024 * 1024, timeout: 10 * 60 * 1000, ...options }, (error, stdout, stderr) => {
      resolvePromise({ ok: !error, code: error?.code ?? 0, output: `${stdout}${stderr}`.trim() });
    });
  });
}

export function putArgs(config, key, file, contentType, cacheControl) {
  return ["wrangler", "r2", "object", "put", `${config.bucket}/${key}`, "--file", file, "--content-type", contentType,
    "--cache-control", cacheControl, "--remote", "--config", config.wranglerConfig];
}

async function upload(ctx, key, file, contentType, cacheControl) {
  const args = putArgs(ctx.config, key, file, contentType, cacheControl);
  const line = `npx ${args.join(" ")}`;
  if (ctx.dryRun) { ctx.log(`[연습] ${line}`); return; }
  if (!existsSync(ctx.config.wranglerConfig)) throw new Error(`wrangler 설정 파일이 없습니다: ${ctx.config.wranglerConfig}`);
  ctx.log(`$ ${line}`);
  const result = await run("npx", args, { cwd: dirname(ctx.config.wranglerConfig) });
  ctx.log(result.output);
  if (!result.ok) throw new Error(`올리기 실패: ${key}`);
}

// ---- 공지 ----

function specOf(body) {
  const items = Array.isArray(body?.items) ? body.items : [];
  const remove = Array.isArray(body?.remove) ? body.remove.filter((id) => typeof id === "string") : [];
  return { items: items.map(cleanItem), remove };
}

/** 빈 칸은 빼고, 숫자 칸은 숫자로. 화면 폼이 보낸 값을 announce.mjs 모양으로 맞춘다. */
export function cleanItem(raw) {
  const item = {};
  for (const [key, value] of Object.entries(raw ?? {})) {
    if (value === "" || value === null || value === undefined) continue;
    if (key === "minBuild" || key === "maxBuild") item[key] = Number(value);
    else if (key === "titleByLang" || key === "bodyByLang") {
      const table = Object.fromEntries(Object.entries(value ?? {}).filter(([, text]) => typeof text === "string" && text.trim()));
      if (Object.keys(table).length) item[key] = table;
    } else item[key] = typeof value === "string" ? value.trim() : value;
  }
  return item;
}

export function planAnnouncements(current, spec) {
  const next = ANNOUNCE.merge(current, spec);
  return { next, errors: ANNOUNCE.check(next), preview: ANNOUNCE.preview(current, next) };
}

// ---- 시즌 팩 ----

const ko = (text) => (text && typeof text === "object" ? text.ko ?? text.en ?? "" : text ?? "");

const cats = ["white", "calico", "mackerel"];

// 미리보기에는 해당 판에서 실제로 선언한 그림만 연결한다.
export function packPreview(manifest, files) {
  const { house, accessory, costume, effects, bubbles } = manifest.slots ?? {};
  const image = layer => {
    const file = files.get(layer?.asset ?? layer);
    return file?.kind === "image" ? file.path : null;
  };
  const actor = manifest.actors?.[0];
  const phases = (manifest.preview?.phases ?? []).map(p => ({
    steps: p.steps, day: image(p.day), night: image(p.night),
  })).filter(p => p.day && p.night && Number.isSafeInteger(p.steps) && p.steps >= 0);
  return {
    phases, wish: manifest.preview?.wish === true, stamp: image(manifest.preview?.stamp),
    burst: (actor?.tap?.burst?.images ?? []).map(image).filter(Boolean),
    day: image(house?.base), night: image(house?.lit), glow: image(house?.glow),
    year: manifest.textSlots?.find(slot => slot.content === "year") ?? null,
    bulbs: house?.bulbs?.points ?? [], snow: effects?.snow?.count ?? 0,
    actor: image(actor?.image), flight: actor?.flight, phrase: ko(bubbles?.pool?.[0]),
    costume,
    cats: cats.map(id => {
      const outfit = accessory?.wardrobe?.[id];
      return { id, hat: image(outfit?.hat ?? accessory?.hat), body: image(outfit?.body), neckOnRight: outfit?.neckEdge === "right",
        scarf: image(accessory?.scarf), ribbon: image(accessory?.ribbon) };
    }),
  };
}

/** 카드에 보여 줄 팩 내용: 자산 목록, 대표 아이콘, 안내 글, 음원, 가사 줄 수, 슬롯 이름. */
export function packDetails(manifest) {
  const files = (manifest.assets ?? []).map((a) => ({ id: a.id, path: a.path, kind: a.kind, bytes: a.bytes ?? 0 }));
  const byId = new Map(files.map((f) => [f.id, f]));
  const coverId = manifest.menuIcons?.[0]?.icon;
  const cover = (byId.get(coverId) ?? files.find((f) => f.kind === "image"))?.path ?? null;
  const intro = (manifest.menuIcons ?? []).flatMap((icon) => (icon.menu?.sections ?? []).flatMap((section) => (section.items ?? [])
    .filter((item) => item.kind === "text").map((item) => ({ title: ko(section.title), text: ko(item.text) }))));
  return {
    files, cover, intro, preview: packPreview(manifest, byId),
    audio: (manifest.audio ?? []).map((a) => ({ id: a.id, asset: byId.get(a.asset)?.path ?? null, seconds: Math.round((a.durationMs ?? 0) / 1000), title: a.license?.title ?? a.id })),
    lyricLines: (manifest.lyrics ?? []).reduce((n, l) => n + (l.cues?.length ?? 0), 0),
    slots: Object.keys(manifest.slots ?? {}), actors: (manifest.actors ?? []).map((a) => a.id),
    menuIcons: (manifest.menuIcons ?? []).map((icon) => ko(icon.label)), credits: (manifest.credits ?? []).map(ko),
    priority: manifest.priority ?? null,
  };
}

const FILE_TYPES = { png: "image/png", jpg: "image/jpeg", jpeg: "image/jpeg", webp: "image/webp", gif: "image/gif", m4a: "audio/mp4", mp3: "audio/mpeg", wav: "audio/wav" };

/** 앱 번들과 별도로 둔 시즌 원본도 동일한 검사·묶기 절차를 따른다. */
export function localPacks(root, requestedDir = null) {
  if (root === undefined) {
    return [SEED_ROOT, SEASON_ROOT].flatMap(folder => localPacks(folder, requestedDir));
  }
  const out = [];
  if (!existsSync(root)) return out;
  for (const id of readdirSync(root).sort()) {
    const idDir = join(root, id);
    if (!statSync(idDir).isDirectory()) continue;
    for (const version of readdirSync(idDir).sort()) {
      if (requestedDir !== null && relative(REPO, join(idDir, version)) !== requestedDir) continue;
      const file = join(idDir, version, "manifest.json");
      if (!existsSync(file)) continue;
      try {
        const manifest = JSON.parse(readFileSync(file, "utf8"));
        if (manifest.id !== id || String(manifest.version) !== version || !Number.isSafeInteger(manifest.version) || manifest.version < 1 ||
            !/^[A-Za-z0-9][A-Za-z0-9._-]*$/.test(id)) throw new Error("팩 폴더와 ID·버전을 맞춰 주세요.");
        const size = (manifest.assets ?? []).reduce((sum, asset) => sum + (asset.bytes ?? 0), 0);
        out.push({ dir: relative(REPO, join(idDir, version)), id: manifest.id, version: manifest.version,
          title: manifest.event?.title?.ko ?? manifest.event?.title?.en ?? manifest.id, windows: manifest.event?.windows ?? [],
          requiresAppBuild: manifest.requiresAppBuild ?? null, assets: (manifest.assets ?? []).length, bytes: size, ...packDetails(manifest) });
      } catch (error) {
        out.push({ dir: relative(REPO, join(idDir, version)), error: `매니페스트를 읽지 못함: ${error.message}` });
      }
    }
  }
  return out;
}

function isMidnight(value) {
  if (typeof value !== "string" || !/^\d{4}-\d{2}-\d{2}T00:00:00\+09:00$/.test(value)) return false;
  const day = value.slice(0, 10);
  const time = Date.parse(day);
  return Number.isFinite(time) && new Date(time).toISOString().startsWith(day + "T");
}
export const MAX_SPANS = 24;

/** 운영 기간 검사. null = 매니페스트 기간 그대로, [] = 꺼 둠. 칸은 [from, to), 겹치면 안 된다. */
export function checkSchedule(schedule) {
  if (schedule === null) return [];
  if (!Array.isArray(schedule)) return ["기간은 목록이어야 합니다"];
  if (schedule.length > MAX_SPANS) return [`기간은 ${MAX_SPANS}칸까지`];
  const errors = [];
  const spans = schedule.map((span, i) => {
    const ok = isMidnight(span?.from) && isMidnight(span?.to);
    const from = ok ? Date.parse(span.from) : NaN, to = ok ? Date.parse(span.to) : NaN;
    if (!ok) errors.push(`${i + 1}번째 기간의 두 날짜를 한국 시간 00시 기준으로 지정해 주세요.`);
    else if (to <= from) errors.push(`${i + 1}번째 기간: 끝이 시작보다 늦어야 합니다`);
    return { from, to, i };
  }).filter((span) => span.to > span.from).sort((a, b) => a.from - b.from);
  for (let k = 1; k < spans.length; k++) if (spans[k].from < spans[k - 1].to) errors.push(`${spans[k - 1].i + 1}번째와 ${spans[k].i + 1}번째 기간이 겹칩니다`);
  return errors;
}

/** 카탈로그 항목의 기간을 바꾼다(null이면 칸을 지워 매니페스트 기간으로 돌아간다). 시작 순으로 정렬한다. */
export function withSchedule(catalog, id, schedule) {
  return { ...catalog, packs: (catalog.packs ?? []).map((entry) => {
    if (entry.id !== id) return entry;
    const next = { ...entry };
    if (schedule === null) delete next.schedule;
    else next.schedule = [...schedule].map(({ from, to }) => ({ from, to })).sort((a, b) => Date.parse(a.from) - Date.parse(b.from));
    return next;
  }) };
}

export function withoutPack(catalog, id) {
  return { ...catalog, packs: (catalog.packs ?? []).filter((entry) => entry.id !== id) };
}

// ---- 초기화(ADM1120A03) ----

export const RESET_DIR = /^reset-\d{4}-\d{2}-\d{2}T[\d-]+$/;
const BEFORE_FILES = { announcements: "before-announcements.json", catalog: "before-index.json" };
export const catalogHash = (catalog) => createHash("sha256").update(JSON.stringify(catalog)).digest("hex").slice(0, 16);

/** 되돌릴 범위. 모두 꺼져 있으면 오류. */
export function resetScopes(raw) {
  const scopes = { notices: raw?.notices === true, packs: raw?.packs === true, schedules: raw?.schedules === true };
  return Object.values(scopes).some(Boolean) ? scopes : null;
}

/** 초기화 뒤의 두 문서. 공지는 항목을 비우고 version을 하나 올리며(안 올리면 앱이 304로 바뀐 줄 모른다), 팩은 카탈로그를 비우거나 기간 칸만 지운다. */
export function planReset(announcements, catalog, scopes) {
  const nextAnnouncements = scopes.notices ? { ...announcements, version: (announcements.version ?? 0) + 1, items: [] } : announcements;
  let nextCatalog = catalog;
  if (scopes.packs) nextCatalog = { ...catalog, packs: [] };
  else if (scopes.schedules) nextCatalog = { ...catalog, packs: (catalog.packs ?? []).map((entry) => { const { schedule, ...rest } = entry; return rest; }) };
  const errors = scopes.notices ? ANNOUNCE.check(nextAnnouncements) : [];
  return { after: { announcements: nextAnnouncements, catalog: nextCatalog }, errors };
}

/** `restore`가 받은 dir을 믿지 않는다: 모양 검사 → BUILD_ROOT 안인지 → 정해진 두 파일만 읽는다. 아니면 null. */
export function resolveResetDir(dir, root = BUILD_ROOT) {
  if (typeof dir !== "string" || !RESET_DIR.test(dir)) return null;
  const full = resolve(root, dir);
  const rel = relative(resolve(root), full);
  if (!rel || rel.startsWith("..") || isAbsolute(rel) || rel.includes(sep)) return null;
  return full;
}

export function lastResetDir(root = BUILD_ROOT) {
  if (!existsSync(root)) return null;
  const names = readdirSync(root).filter((name) => RESET_DIR.test(name) && existsSync(join(root, name, BEFORE_FILES.catalog))).sort();
  return names.at(-1) ?? null;
}

// ---- API 키(KEY1121A01) ----

/** 앱 빌드 설정 파일 내용(값을 화면에 내보내지 않고 저장한 값과 같은지만 본다). 작업용 사본이면 원래 저장소의 것. */
function appSecretsText(repo = REPO) {
  const roots = [...new Set([repo, mainCheckout(repo)])];
  try { return readFileSync(firstExisting(roots.map((root) => join(root, "TaptionPlan/AppSecrets.local.xcconfig"))), "utf8"); } catch { return null; }
}

const shortHome = (path) => (process.env.HOME && path.startsWith(process.env.HOME) ? `~${path.slice(process.env.HOME.length)}` : path);

// ---- HTTP ----

const JSON_HEADERS = { "content-type": "application/json; charset=utf-8", "cache-control": "no-store" };
const SECURITY_HEADERS = {
  "x-content-type-options": "nosniff", "x-frame-options": "DENY", "referrer-policy": "no-referrer",
  "content-security-policy": "default-src 'self'; script-src 'self'; style-src 'self'; img-src 'self' data:; connect-src 'self'; frame-ancestors 'none'; base-uri 'none'; form-action 'none'",
};

function send(res, status, body, headers = JSON_HEADERS) {
  res.writeHead(status, { ...SECURITY_HEADERS, ...headers });
  res.end(typeof body === "string" || Buffer.isBuffer(body) ? body : JSON.stringify(body));
}

function readBody(req) {
  return new Promise((resolvePromise, reject) => {
    let size = 0; const chunks = [];
    req.on("data", (chunk) => { size += chunk.length; if (size > MAX_BODY) { reject(new Error("본문이 너무 큽니다")); req.destroy(); } else chunks.push(chunk); });
    req.on("end", () => { try { resolvePromise(chunks.length ? JSON.parse(Buffer.concat(chunks).toString("utf8")) : {}); } catch { reject(new Error("JSON이 아닙니다")); } });
    req.on("error", reject);
  });
}

const sameToken = (given, token) => {
  const a = Buffer.from(String(given ?? "")); const b = Buffer.from(token);
  return a.length === b.length && timingSafeEqual(a, b);
};

export function allowedHost(header, port) {
  return header === `127.0.0.1:${port}` || header === `localhost:${port}`;
}

const STATIC = { "/reports-view.js": ["reports-view.js", "text/javascript; charset=utf-8"], "/app.js": ["app.js", "text/javascript; charset=utf-8"], "/usage-view.js": ["usage-view.js", "text/javascript; charset=utf-8"], "/credits-view.js": ["credits-view.js", "text/javascript; charset=utf-8"], "/app.css": ["app.css", "text/css; charset=utf-8"] };
STATIC["/pack-preview.js"] = ["pack-preview.js", "text/javascript; charset=utf-8"];
STATIC["/pack-preview.css"] = ["pack-preview.css", "text/css; charset=utf-8"];
STATIC["/preview-map.svg"] = ["preview-map.svg", "image/svg+xml"];
for (const cat of cats) {
  for (const pose of ["Walk", "Run", "Rest"]) {
    STATIC[`/preview/${cat}-${pose}.png`] = [`../../TaptionPlanWatch/Assets.xcassets/WatchCat-${cat}-${pose}.imageset/cat.png`, "image/png"];
  }
}
for (const name of ["Wallet", "Walk", "Check", "Calendar", "Note", "Inbox", "Buddy", "Sun", "Cloud"]) {
  STATIC[`/preview/${name}.svg`] = [`../../TaptionPlan/Assets.xcassets/DayIcons/Day${name}.imageset/Day${name}.svg`, "image/svg+xml"];
}
export const USAGE_CACHE_MS = 60_000;

function createOperations({ dryRun = false, now = () => new Date(), translator = runClaudeTranslate, learner = runClaudeRules, fetcher = fetch }) {
  const logs = [];
  let busy = null;
  let packProgress = null;
  function packStep({ progressId }, stage) {
    if (typeof progressId === "string" && /^[0-9a-f-]{36}$/i.test(progressId)) {
      packProgress = { id: progressId, stage };
    }
  }
  const log = (line) => { if (!line) return; for (const part of String(line).split("\n")) logs.push(`${now().toLocaleTimeString("ko-KR", { hour12: false })} ${part}`); while (logs.length > 400) logs.shift(); };
  let tripBuild;
  const tripRoot = join(REPO, "seed/trip");
  const cityFolders = () => readdirSync(tripRoot, { withFileTypes: true })
    .filter(d => d.isDirectory() && /^[a-z0-9][a-z0-9-]{1,39}$/.test(d.name)).map(d => d.name).sort();
  async function readCities(config) {
    if (dryRun) return null;
    needHost(config);
    const live = await fetchJSON(`https://${config.host}/public/assets/${catalogKey}?check=${randomBytes(8).toString("hex")}`, null);
    if (live !== null) tripEntries(live);
    return live;
  }

  const builds = new Map();
  let lastReset = null;
  let usageCache = null; // { at, value } — 서버의 운영자 길을 60초에 한 번만 부른다(「새로 읽기」는 바로 다시 읽는다)
  let serverSecrets = null; // { names: Set, at } — `wrangler secret list`로 읽은 이름만(값은 wrangler도 주지 않는다)

  const keysView = () => {
    const mode = storeMode();
    const { wranglerConfig } = loadConfig();
    return {
      file: shortHome(KEYS_FILE), fileMode: mode === null ? null : `0${mode.toString(8)}`,
      legacyFile: existsSync(LEGACY_KEYS_FILE) && LEGACY_KEYS_FILE !== KEYS_FILE ? shortHome(LEGACY_KEYS_FILE) : null,
      wranglerConfig,
      keys: publicView(readStore(), { now: now(), xcconfigText: appSecretsText(), serverNames: serverSecrets?.names ?? null, wranglerConfig }),
      serverCheckedAt: serverSecrets?.at ?? null, kinds: KIND_LABEL,
    };
  };
  const keyError = (text, status = 422) => ({ status, body: { errors: [text] } });

  async function exclusive(label, work) {
    if (busy) throw Object.assign(new Error(`다른 작업(${busy}) 중입니다`), { status: 409 });
    busy = label;
    try { return await work(); } finally { busy = null; packProgress = null; }
  }

  const routes = {
    "GET /api/state": async () => ({ config: loadConfig(), configErrors: validateConfig(loadConfig()), dryRun, busy, packProgress, logs: logs.slice(-200) }),
    "POST /api/config": async (body) => {
      const next = { host: String(body.host ?? "").trim(), bucket: String(body.bucket ?? "").trim(), wranglerConfig: String(body.wranglerConfig ?? "").trim() };
      const errors = validateConfig(next);
      if (errors.length) return { status: 422, body: { errors } };
      writeFileSync(CONFIG_FILE, JSON.stringify(next, null, 2) + "\n");
      log("설정을 저장했습니다");
      return { config: next };
    },
    "GET /api/dashboard/merchants": async () => currentMerchants(loadConfig(), readStore()),
    // API1124A01: [API 사용량] 탭과 [API 키] 탭의 「오늘 쓴 수」가 같은 값을 읽는다. 읽기만 하므로 exclusive로 감싸지 않는다.
    "GET /api/api-usage": async (body, url) => {
      const fresh = url?.searchParams.get("fresh") === "1";
      if (!fresh && usageCache && now().getTime() - usageCache.at < USAGE_CACHE_MS) return { ...usageCache.value, cached: true };
      const value = await currentApiUsage(loadConfig(), readStore(), fetcher);
      usageCache = value.ok ? { at: now().getTime(), value } : null;
      return value;
    },
    // CRD1128A01 1-4: [크레딧·사용량] 탭. 읽기는 그대로 넘기고, 쓰기는 기록에 남긴다(값은 남기지 않고 무엇을 바꿨는지만).
    "GET /api/credits": async () => currentCredits(loadConfig(), readStore(), fetcher),
    "POST /api/credits/grants": async (body) => {
      const grants = Array.isArray(body?.grants) ? body.grants : [];
      const data = await creditsWrite(loadConfig(), readStore(), "/admin/credits/grants", "PUT", { grants }, fetcher);
      log(`크레딧 등록·고침: ${grants.map((g) => g?.id).join(", ")}`);
      return data;
    },
    "POST /api/credits/snapshots": async (body) => {
      const items = Array.isArray(body?.items) ? body.items : [];
      await creditsWrite(loadConfig(), readStore(), "/admin/credits/snapshots", "POST", { format: "bokki-credit-snapshots", version: 1, items }, fetcher);
      log(`크레딧 실측 수동 입력: ${items.map((i) => `${i?.grantId}/${i?.metric}`).join(", ")}`);
      return { ok: true };
    },
    "POST /api/credits/ack": async (body) => {
      await creditsWrite(loadConfig(), readStore(), "/admin/credits/alerts/ack", "POST", { grantId: body?.grantId, periodKey: body?.periodKey, level: body?.level }, fetcher);
      log(`크레딧 경고 확인: ${body?.grantId} ${body?.level}`);
      return { ok: true };
    },
    "POST /api/credits/sync": (body) => exclusive("크레딧 동기화", async () => {
      const result = await syncCredits({
        config: loadConfig(), store: readStore(), fetcher, now: () => now().getTime(),
        dryRun: dryRun || body?.dryRun === true, notify: body?.notify === true, notifiedFile: NOTIFIED_FILE,
      });
      log(`크레딧 공급자 동기화: ${result.ok ? `전송 ${result.sentCount}건` : result.message ?? result.reason}`);
      return result;
    }),
    "GET /api/ai/config": async () => currentAiConfig(loadConfig(), readStore(), fetcher),
    // AIG1122A01 Step 5: [AI 현황 · 학습] 탭. 서버 운영자 길(/ai/admin/*)을 이 맥의 토큰으로 대신 부른다.
    "GET /api/ai/overview": async () => {
      const config = loadConfig(), store = readStore();
      const [stats, settings, rules, usage] = await Promise.all([
        aiAdmin(config, store, "/ai/admin/stats", {}, fetcher), aiAdmin(config, store, "/ai/admin/config", {}, fetcher),
        aiAdmin(config, store, "/ai/admin/rules", {}, fetcher), aiAdmin(config, store, "/ai/admin/usage", {}, fetcher),
      ]);
      if (!stats.ok) return stats;
      // QTA1124A01: 지출·라우팅 감사 한 줄씩(서버가 만든 문장 그대로). 옛 서버면 없다.
      const lines = usage.ok ? { spend: usage.data.spend?.line ?? null, routes: usage.data.routes?.line ?? null } : null;
      return { ok: true, stats: stats.data, config: settings.ok ? settings.data.config : null, defaults: settings.ok ? settings.data.defaults : null,
        rules: rules.ok ? rules.data.rules : [], lines, localLearningKey: Boolean(store.keys?.AI_LEARNING_KEY?.value) };
    },
    "POST /api/ai/config": async (body) => {
      const result = await aiAdmin(loadConfig(), readStore(), "/ai/admin/config", { method: "PUT", body: body?.patch ?? {} }, fetcher);
      if (!result.ok) throw Object.assign(new Error(result.message), { status: 422 });
      log(`AI 운영 레버 바꿈: ${Object.keys(body?.patch ?? {}).join(", ")}`);
      return result.data;
    },
    "POST /api/ai/rule": async (body) => {
      const result = await aiAdmin(loadConfig(), readStore(), "/ai/admin/rules/status", { method: "POST", body: { pattern: body?.pattern, status: body?.status } }, fetcher);
      if (!result.ok) throw Object.assign(new Error(result.message), { status: 422 });
      log(`가맹점 규칙 ${body?.pattern} → ${body?.status}`);
      return result.data;
    },
    "POST /api/ai/learn": (body) => exclusive("야간 학습", async () => {
      const state = readLearningState();
      const result = await runNightly({ config: loadConfig(), store: readStore(), since: state.since ?? 0, cursors: state.cursors ?? null, dryRun: dryRun || body?.dryRun === true, fetcher, runner: learner, log });
      if (!result.ok) throw Object.assign(new Error(result.message), { status: 422 });
      if (!result.dryRun) writeLearningState({ since: result.since, cursors: result.cursors, at: now().toISOString() });
      return result;
    }),
    "GET /api/announcements": async () => currentAnnouncements(loadConfig()),
    "POST /api/translate": (body) => translateNotice(body, translator),
    "POST /api/announcements/preview": async (body) => planAnnouncements(await currentAnnouncements(loadConfig()), specOf(body)),
    "POST /api/announcements/publish": (body) => exclusive("공지 올리기", async () => {
      const config = loadConfig();
      const current = await currentAnnouncements(config);
      if (Number.isInteger(body.baseVersion) && body.baseVersion !== (current.version ?? 0)) {
        return { status: 409, body: { errors: [`그 사이 서버 공지가 바뀌었습니다(version ${body.baseVersion} → ${current.version}). 새로 읽고 다시 해 주세요.`] } };
      }
      const plan = planAnnouncements(current, specOf(body));
      if (plan.errors.length) return { status: 422, body: plan };
      const dir = join(BUILD_ROOT, `announce-${now().toISOString().replace(/[:.]/g, "-")}`);
      mkdirSync(dir, { recursive: true });
      const file = join(dir, "latest.json");
      writeFileSync(file, JSON.stringify(plan.next, null, 2) + "\n");
      log(`공지 version ${current.version ?? 0} → ${plan.next.version}`);
      await upload({ config, dryRun, log }, ANNOUNCE_KEY, file, "application/json", "public, max-age=300");
      log("공지를 올렸습니다. 앱은 최대 5분(엣지 캐시)+30분(앱 확인 간격) 안에 받습니다.");
      return { ...plan, file: relative(REPO, file), dryRun };
    }),
    "GET /api/trip-packs": async () => {
      const live = await readCities(loadConfig());
      const local = cityFolders().map(city => {
        try {
          const seed = JSON.parse(readFileSync(join(tripRoot, city, "seed.json"), "utf8"));
          if (seed.city !== city || !Number.isInteger(seed.version) || seed.version < 1 || !Array.isArray(seed.items)) throw new Error();
          return { city, version: seed.version, nameKo: seed.nameKo || city, count: seed.items.length };
        } catch { return { city, error: "도시 원본을 확인하세요." }; }
      });
      return { local, packs: live?.packs ?? [], catalogHash: catalogHash(live), dryRun };
    },
    "POST /api/trip-packs/build": body => exclusive("도시 팩 생성", async () => {
      tripBuild = null;
      const folders = cityFolders();
      const selected = body.cities === undefined ? folders : body.cities;
      if (!Array.isArray(selected) || !selected.length || new Set(selected).size !== selected.length ||
          !selected.every(id => folders.includes(id))) return keyError("목록에서 도시를 중복 없이 선택하세요.");
      const config = loadConfig();
      const live = await readCities(config);
      if (body.baseCatalogHash !== undefined && body.baseCatalogHash !== catalogHash(live)) {
        return keyError("서버 목록이 바뀌었습니다. 새로 읽어 주세요.", 409);
      }
      const cities = selected.map(id => join(tripRoot, id));
      const buildId = randomBytes(16).toString("hex");
      const dir = join(BUILD_ROOT, "trip-" + buildId);
      const result = await run("python3", ["-B", join(REPO, "scripts/trip-pack/build_trip_pack.py"), "--catalog", ...cities, "--out", dir]);
      if (!result.ok) return keyError("도시 팩 생성 실패 · " + result.output.slice(-300));
      const build = inspectTripPacks(dir);
      tripBuild = { ...prepareTripPacks(build, live, selected), buildId, config: JSON.stringify(config) };
      const changed = new Set(tripBuild.changes.map(p => p.city));
      const digests = tripBuild.files.filter(f => !f.city || changed.has(f.city)).map(f => [f.key, f.digest]);
      return { buildId, packs: build.catalog.packs, changes: tripBuild.changes, filesHash: catalogHash(digests),
        baseCatalogHash: catalogHash(live), catalogHash: catalogHash(tripBuild.catalog), dryRun };
    }),
    "POST /api/trip-packs/publish": body => exclusive("도시 팩 게시", async () => {
      const config = loadConfig();
      if (!tripBuild || body?.confirm !== true || body.buildId !== tripBuild.buildId ||
          tripBuild.config !== JSON.stringify(config)) return keyError("도시 팩을 다시 만들고 게시를 확인하세요.", 409);
      const build = tripBuild;
      tripBuild = null;
      const readLive = () => readCities(config);
      const count = await publishTripPacks(build, readLive, ({ key, file }) =>
        upload({ config, dryRun, log }, key, file, "application/json",
          key === catalogKey ? "public, max-age=300" : "public, max-age=31536000, immutable"));
      if (dryRun) return { count, dryRun };
      return { count, dryRun, catalogHash: count ? catalogHash(build.catalog) : catalogHash(JSON.parse(build.baseline)) };
    }),
    "GET /api/packs": async () => {
      let catalog = null, catalogError = null;
      try { catalog = await currentCatalog(loadConfig()); } catch (error) { catalogError = error.message; }
      return { local: localPacks(), catalog, catalogError, dryRun, catalogHash: catalog && catalogHash(catalog) };
    },
    "POST /api/packs/build": (body) => exclusive("팩 묶기", async () => {
      const pack = localPacks().find((entry) => entry.dir === body.dir && !entry.error);
      if (!pack) return { status: 404, body: { errors: ["목록에 없는 팩 폴더입니다"] } };
      const config = loadConfig();
      const catalog = await currentCatalog(config, body.baseCatalogHash);
      const live = catalog.packs.find((entry) => entry.id === pack.id);
      if (live && live.version >= pack.version) {
        return { status: 422, body: { errors: [`서버에 이미 ${pack.id} ${live.version}이(가) 있습니다. 고쳐 올리려면 manifest.json의 version을 ${live.version + 1} 이상으로 올리세요.`] } };
      }
      // 기간: 보내지 않으면 서버의 지금 기간을 이어 쓰고, null이면 매니페스트 기간, 목록이면 그 기간.
      const schedule = body.schedule === undefined ? (live?.schedule ?? null) : body.schedule;
      const scheduleErrors = checkSchedule(schedule);
      if (scheduleErrors.length) return { status: 422, body: { errors: scheduleErrors } };
      const buildId = `${pack.id}-${pack.version}-${now().toISOString().replace(/[:.]/g, "-")}`;
      const dir = join(BUILD_ROOT, buildId);
      mkdirSync(dir, { recursive: true });
      const index = join(dir, "index.json");
      writeFileSync(index, JSON.stringify(catalog, null, 2) + "\n");
      const result = await run("python3", [join(REPO, "scripts/season-pack/build_bpack.py"), join(REPO, pack.dir), "--out", dir, "--index", index], { cwd: REPO });
      log(`$ build_bpack.py ${pack.dir}`);
      log(result.output.split("\n[대표가 직접 실행]")[0]);
      if (!result.ok) return { status: 422, body: { errors: ["묶기 실패 — 기록을 보세요"], output: result.output } };
      const next = withSchedule(JSON.parse(readFileSync(index, "utf8")), pack.id, schedule);
      writeFileSync(index, JSON.stringify(next, null, 2) + "\n");
      const entry = next.packs.find((e) => e.id === pack.id);
      if (builds.size >= 32) builds.delete(builds.keys().next().value);
      builds.set(buildId, { entry, index, config: JSON.stringify(config), file: join(dir, `${pack.id}-${pack.version}.bpack`),
        baseCatalogHash: catalogHash(catalog), catalogHash: catalogHash(next) });
      return { buildId, entry, catalogBefore: catalog, catalogAfter: next };
    }),
    "POST /api/packs/publish": (body) => exclusive("팩 올리기", async () => {
      const build = builds.get(body.buildId);
      if (!build) return { status: 404, body: { errors: ["묶은 결과가 없습니다. 다시 묶어 주세요."] } };
      const config = loadConfig();
      if (build.config !== JSON.stringify(config) ||
          createHash("sha256").update(readFileSync(build.file)).digest("hex") !== build.entry.archive.sha256 ||
          catalogHash(JSON.parse(readFileSync(build.index, "utf8"))) !== build.catalogHash) {
        return keyError("검사 뒤 설정이나 파일이 변경됐습니다. 다시 검사하세요.", 409);
      }
      packStep(body, "file");
      await currentCatalog(config, build.baseCatalogHash);
      // 파일을 먼저, 카탈로그를 나중에: 앱이 아직 없는 파일을 가리키지 않게.
      await upload({ config, dryRun, log }, build.entry.archive.key, build.file, "application/octet-stream", "public, max-age=31536000, immutable");
      packStep(body, "catalog");
      await currentCatalog(config, build.baseCatalogHash);
      await upload({ config, dryRun, log }, CATALOG_KEY, build.index, "application/json", "public, max-age=300");
      builds.delete(body.buildId);
      if (!dryRun) packStep(body, "download");
      const check = dryRun ? { skipped: true } : await rangeCheck(config, build.entry.archive.key);
      log(dryRun ? "[연습] 확인 생략" : `이어받기 확인: ${check.ok ? "206 통과" : `실패(${check.status})`}`);
      return { entry: build.entry, check, dryRun, catalogHash: build.catalogHash };
    }),
    "POST /api/packs/schedule": (body) => exclusive("기간 배포", async () => {
      const schedule = body.schedule === undefined ? null : body.schedule;
      const errors = checkSchedule(schedule);
      if (errors.length) return { status: 422, body: { errors } };
      const config = loadConfig();
      const catalog = await currentCatalog(config, body.baseCatalogHash);
      if (!(catalog.packs ?? []).some((entry) => entry.id === body.id)) return { status: 404, body: { errors: ["서버 카탈로그에 없는 팩입니다. 먼저 팩을 올리세요."] } };
      const next = withSchedule(catalog, body.id, schedule);
      const dir = join(BUILD_ROOT, `schedule-${body.id}-${now().toISOString().replace(/[:.]/g, "-")}`);
      mkdirSync(dir, { recursive: true });
      const index = join(dir, "index.json");
      writeFileSync(index, JSON.stringify(next, null, 2) + "\n");
      packStep(body, "catalog");
      await upload({ config, dryRun, log }, CATALOG_KEY, index, "application/json", "public, max-age=300");
      const spans = next.packs.find((entry) => entry.id === body.id).schedule;
      log(`${body.id} 기간: ${spans === undefined ? "매니페스트 기간 그대로" : spans.length ? spans.map((s) => `${s.from} ~ ${s.to}`).join(", ") : "꺼 둠"}`);
      if (!dryRun) log("앱은 다음 목록 갱신 때 새 기간을 따릅니다.");
      return { catalog: next, dryRun, catalogHash: catalogHash(next) };
    }),
    "GET /api/reset/state": async () => {
      const config = loadConfig();
      const [announcements, catalog] = await Promise.all([currentAnnouncements(config), currentCatalog(config)]);
      const name = lastReset?.dir ?? lastResetDir();
      return {
        announcements: { version: announcements.version ?? 0, count: (announcements.items ?? []).length,
          items: (announcements.items ?? []).map((item) => ({ id: item.id, title: item.title, updatedAt: item.updatedAt ?? null })) },
        catalog: { hash: catalogHash(catalog), updatedAt: catalog.updatedAt ?? null,
          packs: (catalog.packs ?? []).map((entry) => ({ id: entry.id, version: entry.version, schedule: entry.schedule ?? null })) },
        lastReset: name ? { dir: name, at: lastReset?.at ?? null, scopes: lastReset?.scopes ?? null } : null,
        dryRun,
      };
    },
    "POST /api/reset/preview": async (body) => {
      const scopes = resetScopes(body.scopes);
      if (!scopes) return { status: 422, body: { errors: ["되돌릴 범위를 하나 이상 고르세요"] } };
      const config = loadConfig();
      const [announcements, catalog] = await Promise.all([currentAnnouncements(config), currentCatalog(config)]);
      const plan = planReset(announcements, catalog, scopes);
      return { before: { announcements, catalog }, after: plan.after, errors: plan.errors,
        baseVersion: announcements.version ?? 0, baseCatalogHash: catalogHash(catalog) };
    },
    "POST /api/reset/apply": (body) => exclusive("초기화", async () => {
      const scopes = resetScopes(body.scopes);
      if (!scopes) return { status: 422, body: { errors: ["되돌릴 범위를 하나 이상 고르세요"] } };
      if (body.confirm !== "초기화") return { status: 422, body: { errors: ["확인 칸에 「초기화」를 그대로 입력하세요"] } };
      if (!Number.isInteger(body.baseVersion) || typeof body.baseCatalogHash !== "string") return { status: 422, body: { errors: ["미리보기 때 읽은 값이 없습니다. 미리보기를 다시 하세요"] } };
      const config = loadConfig();
      const [announcements, catalog] = await Promise.all([currentAnnouncements(config), currentCatalog(config)]);
      if (body.baseVersion !== (announcements.version ?? 0) || body.baseCatalogHash !== catalogHash(catalog)) {
        return { status: 409, body: { errors: ["그 사이 서버의 공지 또는 팩 카탈로그가 바뀌었습니다. 새로 읽고 다시 미리보기 해 주세요."] } };
      }
      const plan = planReset(announcements, catalog, scopes);
      if (plan.errors.length) return { status: 422, body: { errors: plan.errors } };
      // ① 백업(먼저) → ② 공지 → ③ 카탈로그. 백업 폴더는 git에 넣지 않는다(build/ 아래).
      const stamp = now().toISOString().slice(0, 19).replace(/:/g, "-");
      let name = `reset-${stamp}`;
      for (let n = 2; existsSync(join(BUILD_ROOT, name)); n++) name = `reset-${stamp}-${n}`;
      const dir = join(BUILD_ROOT, name);
      mkdirSync(dir, { recursive: true });
      const write = (file, doc) => writeFileSync(join(dir, file), JSON.stringify(doc, null, 2) + "\n");
      write(BEFORE_FILES.announcements, announcements);
      write(BEFORE_FILES.catalog, catalog);
      write("after-announcements.json", plan.after.announcements);
      write("after-index.json", plan.after.catalog);
      lastReset = { dir: name, at: now().toISOString(), scopes };
      log(`초기화 백업: ${relative(REPO, dir)}`);
      const ctx = { config, dryRun, log };
      const catalogChanges = scopes.packs || scopes.schedules;
      if (scopes.notices) {
        await upload(ctx, ANNOUNCE_KEY, join(dir, "after-announcements.json"), "application/json", "public, max-age=300");
        log(`공지를 비웠습니다(version ${announcements.version ?? 0} → ${plan.after.announcements.version})`);
      }
      if (catalogChanges) {
        try { await upload(ctx, CATALOG_KEY, join(dir, "after-index.json"), "application/json", "public, max-age=300"); }
        catch (error) {
          if (scopes.notices) log("공지가 먼저 비워졌습니다. 「방금 초기화 되돌리기」로 복구하십시오.");
          throw error;
        }
        log(scopes.packs ? "팩 카탈로그를 비웠습니다(R2의 팩 파일은 그대로)" : "팩 운영 기간을 지웠습니다(매니페스트 기간으로 돌아감)");
      }
      log("초기화를 마쳤습니다. 앱은 최대 5분(엣지 캐시)+30분(앱 확인 간격) 안에 받습니다. 기기에 이미 받은 팩은 앱의 설정 › 모든 데이터 삭제로 지웁니다.");
      return { dir: name, announcements: { version: plan.after.announcements.version }, catalog: { packs: (plan.after.catalog.packs ?? []).length }, dryRun };
    }),
    "POST /api/reset/restore": (body) => exclusive("초기화 되돌리기", async () => {
      const name = body.dir === undefined ? (lastReset?.dir ?? lastResetDir()) : body.dir;
      if (name === null || name === undefined) return { status: 404, body: { errors: ["되돌릴 초기화 기록이 없습니다"] } };
      const dir = resolveResetDir(name);
      if (!dir) return { status: 400, body: { errors: ["올바르지 않은 백업 폴더 이름입니다"] } };
      const files = { announcements: join(dir, BEFORE_FILES.announcements), catalog: join(dir, BEFORE_FILES.catalog) };
      if (!existsSync(files.announcements) || !existsSync(files.catalog)) return { status: 404, body: { errors: ["그 백업 폴더에 되돌릴 파일이 없습니다"] } };
      const config = loadConfig();
      const ctx = { config, dryRun, log };
      // 백업 그대로 다시 올린다(다시 계산하지 않는다).
      await upload(ctx, ANNOUNCE_KEY, files.announcements, "application/json", "public, max-age=300");
      await upload(ctx, CATALOG_KEY, files.catalog, "application/json", "public, max-age=300");
      log(`초기화를 되돌렸습니다(${name}). 공지 version은 백업 때 값으로 돌아갑니다.`);
      return { restored: ["announcements", "catalog"], dir: name, dryRun };
    }),
    "GET /api/reports": async (_, url) => {
      const { keys } = readStore();
      return readReports(url.searchParams, {
        project: keys.POSTHOG_PROJECT_ID?.value, key: keys.POSTHOG_QUERY_API_KEY?.value,
        host: appBuildValue(appSecretsText(), "POSTHOG_HOST"), dryRun, fetcher,
      });
    },
    "GET /api/keys": async () => keysView(),
    "POST /api/keys/set": async (body) => {
      const name = String(body.name ?? "");
      const store = readStore();
      const checked = checkValue(name, body.value, store);
      if (checked.error) return keyError(checked.error, knownKey(name, store) ? 422 : 404);
      store.keys[name] = { ...(store.keys[name] ?? {}), value: checked.value, savedAt: now().toISOString() };
      writeStore(store);
      log(`${name}: 키를 저장했습니다(이 맥에만). 서버·앱 반영은 안내 명령으로 따로 합니다.`);
      return keysView();
    },
    "POST /api/keys/delete": async (body) => {
      const name = String(body.name ?? "");
      const store = readStore();
      if (!knownKey(name, store)) return keyError("목록에 없는 키 이름입니다", 404);
      const saved = store.keys[name];
      if (!saved?.value) return keyError("저장된 값이 없습니다", 404);
      const { value, savedAt, ...rest } = saved;
      if (Object.keys(rest).length) store.keys[name] = rest; else delete store.keys[name];
      writeStore(store);
      log(`${name}: 이 맥에 저장한 값을 지웠습니다(Cloudflare 시크릿·앱 빌드 설정은 그대로)`);
      return keysView();
    },
    "POST /api/keys/meta": async (body) => {
      const name = String(body.name ?? "");
      const store = readStore();
      if (!knownKey(name, store)) return keyError("목록에 없는 키 이름입니다", 404);
      const { errors, meta } = checkMeta(body);
      if (errors.length) return { status: 422, body: { errors } };
      const next = { ...(store.keys[name] ?? {}) };
      if (meta.expiresAt) next.expiresAt = meta.expiresAt; else delete next.expiresAt;
      if (meta.note) next.note = meta.note; else delete next.note;
      if (Object.keys(next).length) store.keys[name] = next; else delete store.keys[name];
      writeStore(store);
      log(`${name}: 만료일 ${meta.expiresAt ?? "없음"}${meta.note ? " · 메모 저장" : ""}`);
      return keysView();
    },
    "POST /api/keys/migrate": async () => {
      const result = migrateLegacy();
      if (!result.legacy) return keyError("옮겨 올 옛 파일이 없습니다", 404);
      log(`옛 키 파일에서 ${result.migrated}칸을 옮겼습니다(이미 있던 이름은 덮지 않음). 확인 뒤 옛 파일(${shortHome(result.legacy)})을 직접 지우세요.`);
      return { ...keysView(), migrated: result.migrated };
    },
    "POST /api/keys/custom": async (body) => {
      // 연동 예정 칸 직접 추가·고치기(예: AWS). 이름·공급자·설명만 받는다. 값은 /api/keys/set으로 따로.
      const { errors, name, def } = checkCustom(body);
      if (errors.length) return { status: 422, body: { errors } };
      const store = readStore();
      if (!store.custom[name] && Object.keys(store.custom).length >= 40) return keyError("직접 추가는 40칸까지");
      store.custom[name] = def;
      writeStore(store);
      log(`${name}: 연동 예정 칸을 저장했습니다`);
      return keysView();
    },
    "POST /api/keys/custom-remove": async (body) => {
      const name = String(body.name ?? "");
      const store = readStore();
      if (!store.custom[name]) return keyError("직접 추가한 칸이 아닙니다", 404);
      delete store.custom[name];
      delete store.keys[name]; // 칸을 없애면 그 값·만료일도 함께 지운다
      writeStore(store);
      log(`${name}: 직접 추가한 칸과 저장한 값을 지웠습니다`);
      return keysView();
    },
    "POST /api/keys/server-list": () => exclusive("서버 시크릿 이름 읽기", async () => {
      const config = loadConfig();
      // 읽기만 한다(`wrangler secret list`: 이름만 나오고 값은 나오지 않음). 넣기·배포는 하지 않는다.
      const args = ["wrangler", "secret", "list", "--format", "json", "--config", config.wranglerConfig];
      if (dryRun) { log(`[연습] npx ${args.join(" ")}`); return keysView(); }
      if (!existsSync(config.wranglerConfig)) throw new Error(`wrangler 설정 파일이 없습니다: ${config.wranglerConfig}`);
      log(`$ npx ${args.join(" ")}`);
      const result = await run("npx", args, { cwd: dirname(config.wranglerConfig), timeout: 60 * 1000 });
      const names = result.ok ? parseSecretList(result.output) : null;
      if (!names) { log("서버 시크릿 이름을 읽지 못했습니다(wrangler 로그인·설정을 확인하세요)"); throw new Error("서버 시크릿 이름을 읽지 못했습니다"); }
      serverSecrets = { names, at: now().toISOString() };
      log(`서버 시크릿 ${names.size}개 이름을 읽었습니다`);
      return keysView();
    }),
    "POST /api/packs/withdraw": (body) => exclusive("팩 내리기", async () => {
      const config = loadConfig();
      const catalog = await currentCatalog(config, body.baseCatalogHash);
      if (!(catalog.packs ?? []).some((entry) => entry.id === body.id)) return { status: 404, body: { errors: ["서버 카탈로그에 없는 팩입니다"] } };
      const next = withoutPack(catalog, body.id);
      const dir = join(BUILD_ROOT, `withdraw-${body.id}-${now().toISOString().replace(/[:.]/g, "-")}`);
      mkdirSync(dir, { recursive: true });
      const index = join(dir, "index.json");
      writeFileSync(index, JSON.stringify(next, null, 2) + "\n");
      await upload({ config, dryRun, log }, CATALOG_KEY, index, "application/json", "public, max-age=300");
      if (!dryRun) log(`카탈로그에서 ${body.id}을(를) 뺐습니다. 이미 받은 기기는 그 팩을 계속 갖고, 번들 시드가 있으면 그것을 씁니다.`);
      return { catalog: next, dryRun, catalogHash: catalogHash(next) };
    }),
  };

  async function rangeCheck(config, key) {
    try {
      const response = await fetch(`https://${config.host}/public/assets/${key}`, {
        headers: { range: "bytes=0-99" }, signal: AbortSignal.timeout(15000),
      });
      if (response.status !== 206 || !/^bytes 0-99\//.test(response.headers.get("content-range") ?? "")) {
        await response.body?.cancel();
        return { ok: false, status: response.status };
      }
      return { ok: (await response.arrayBuffer()).byteLength === 100, status: response.status };
    } catch (error) { return { ok: false, status: error.message }; }
  }

  return { routes, log };
}

// 로컬 명령은 브라우저와 동일한 검사·게시 코드를 사용하되 HTTP 창은 열지 않는다.
export function createPackClient({ dryRun = false } = {}) {
  const { routes } = createOperations({ dryRun });
  return async (endpoint, body) => {
    if (!/^(trip-)?packs(\/(build|publish|schedule))?$/.test(endpoint)) throw new Error("팩 작업을 확인하세요.");
    const route = routes[(body ? "POST" : "GET") + " /api/" + endpoint];
    if (!route) throw new Error("지원하지 않는 팩 작업입니다.");
    const result = await route(body);
    if (result.status >= 400) throw new Error(result.body.errors?.join(" ") || result.body.error || "팩 작업에 실패했습니다.");
    if (result.catalogError) throw new Error(result.catalogError);
    return result;
  };
}

export function createConsole({ port, token, ...options }) {
  const { routes, log } = createOperations(options);
  return createServer(async (req, res) => {
    if (!allowedHost(req.headers.host, port)) return send(res, 421, { error: "이 맥의 127.0.0.1 주소로만 엽니다" });
    const url = new URL(req.url, `http://127.0.0.1:${port}`);
    if (req.method === "GET" && url.pathname === "/") {
      if (!sameToken(url.searchParams.get("t"), token)) return send(res, 401, "터미널에 찍힌 주소(토큰 포함)로 여세요.", { "content-type": "text/plain; charset=utf-8" });
      const html = readFileSync(join(HERE, "index.html"), "utf8").replace("__TOKEN__", token);
      return send(res, 200, html, { "content-type": "text/html; charset=utf-8", "cache-control": "no-store" });
    }
    if (req.method === "GET" && Object.hasOwn(STATIC, url.pathname)) {
      const [file, type] = STATIC[url.pathname];
      return send(res, 200, readFileSync(join(HERE, file)), { "content-type": type, "cache-control": "no-store" });
    }
    if (req.method === "GET" && url.pathname === "/api/pack-file") {
      // <img>·<audio>는 머리글을 못 붙이므로 이 길만 ?t= 토큰도 받는다. 목록에 있는 팩 폴더의 매니페스트 자산만 내준다.
      if (!sameToken(req.headers["x-admin-token"] ?? url.searchParams.get("t"), token)) return send(res, 401, { error: "토큰이 맞지 않습니다" });
      const dir = url.searchParams.get("dir");
      const root = dir?.startsWith("seed/season/") ? SEASON_ROOT : SEED_ROOT;
      const pack = localPacks(root, dir).find((entry) => entry.dir === dir && !entry.error);
      const file = pack?.files.find((entry) => entry.path === url.searchParams.get("path"));
      if (!file) return send(res, 404, { error: "not_found" });
      const type = FILE_TYPES[file.path.split(".").pop().toLowerCase()] ?? "application/octet-stream";
      try {
        const folder = realpathSync(join(REPO, pack.dir));
        const path = realpathSync(join(folder, file.path));
        if (folder.startsWith(realpathSync(root) + sep) && path.startsWith(folder + sep) && statSync(path).isFile()) {
          return send(res, 200, readFileSync(path), { "content-type": type, "cache-control": "no-store" });
        }
      } catch { /* 팩 편집 중 사라진 그림은 미리보기에서 누락으로 표시한다. */ }
      return send(res, 404, { error: "not_found" });
    }
    const route = routes[`${req.method} ${url.pathname}`];
    if (!route) return send(res, 404, { error: "not_found" });
    if (!sameToken(req.headers["x-admin-token"], token)) return send(res, 401, { error: "토큰이 맞지 않습니다" });
    if (req.method === "POST" && !(req.headers["content-type"] ?? "").startsWith("application/json")) return send(res, 415, { error: "JSON만 받습니다" });
    try {
      const body = req.method === "POST" ? await readBody(req) : {};
      // 설정(호스트·버킷)이 없어도 키 관리는 된다. 서버 시크릿 이름 읽기만 wrangler 설정이 필요하다.
      if (req.method === "POST" && !url.pathname.startsWith("/api/config") && url.pathname !== "/api/translate" && url.pathname !== "/api/trip-packs/build" && !(url.pathname.startsWith("/api/keys/") && url.pathname !== "/api/keys/server-list")) {
        const errors = validateConfig(loadConfig());
        if (errors.length) return send(res, 422, { errors: ["먼저 설정을 채우세요", ...errors] });
      }
      const result = await route(body, url);
      if (result && typeof result.status === "number" && result.body) return send(res, result.status, result.body);
      return send(res, 200, result);
    } catch (error) {
      log(`오류: ${error.message}`);
      return send(res, error.status ?? 500, { errors: [error.message] });
    }
  });
}

if (process.argv[1] === fileURLToPath(import.meta.url) && process.argv.includes("--print-key")) {
  // 터미널에서 wrangler로 넘길 때만 원문을 꺼낸다: `… --print-key NAME | npx wrangler secret put NAME …`. 줄바꿈 없이 값만.
  const name = process.argv[process.argv.indexOf("--print-key") + 1];
  const store = readStore();
  const value = knownKey(name, store) ? store.keys[name]?.value : null;
  if (!value) { console.error(knownKey(name, store) ? `${name}: 저장된 값이 없습니다` : "목록에 없는 키 이름입니다"); process.exit(1); }
  if (process.stdout.isTTY) { console.error("화면에 키를 찍지 않습니다. 파이프(|)로 wrangler에 넘기세요."); process.exit(1); }
  process.stdout.write(value);
} else if (process.argv[1] === fileURLToPath(import.meta.url)) {
  const dryRun = process.argv.includes("--dry-run");
  const portFlag = process.argv.indexOf("--port");
  const port = portFlag > 0 ? Number(process.argv[portFlag + 1]) : 8742;
  const token = randomBytes(24).toString("base64url");
  // 처음 판의 저장소 밖 키 파일이 있으면 한 번 옮겨 온다(원문은 출력하지 않음).
  const moved = migrateLegacy();
  if (moved.migrated) console.log(`옛 키 파일에서 ${moved.migrated}칸을 ${shortHome(KEYS_FILE)}으로 옮겼습니다. 확인 뒤 옛 파일을 지우세요: ${shortHome(moved.legacy)}`);
  const server = createConsole({ port, token, dryRun });
  server.listen(port, "127.0.0.1", () => {
    const address = `http://127.0.0.1:${port}/?t=${token}` + (process.argv.includes("--reports") ? "#reports" : process.argv.includes("--packs") ? "#packs" : "");
    console.log(`BOKKI 운영 페이지${dryRun ? " (연습 모드: 올리지 않음)" : ""}\n  ${address}\n  이 맥에서만 열립니다. 끄려면 Ctrl+C.`);
    if (!process.argv.includes("--no-open")) execFile("open", [address], () => {});
  });
}
