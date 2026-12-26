#!/usr/bin/env node
// CRD1128A01 2-3·2-4: 맥 공급자 크레딧 실측 동기화 + D-30/80% 맥 알림 + launchd plist 생성기.
//
// - 순서: AWS → ElevenLabs → Deepgram → PostHog → Atlas → Algolia. 한 공급자가 실패해도 나머지를 계속 실행한다.
// - 서버(`POST /admin/credits/snapshots`)에는 숫자·단위·날짜만 보낸다(키·계정 ID·이메일 전송 금지).
// - 키는 이 맥의 `tools/admin-console/secrets.local.json`(store.keys) 또는 환경변수에서만 읽고 출력·로그에 찍지 않는다.
// - 쓰임:
//     node tools/admin-console/credits-sync.mjs              # 동기화 + 서버 전송
//     node tools/admin-console/credits-sync.mjs --dry-run    # 서버에 보내지 않고 결과만 출력
//     node tools/admin-console/credits-sync.mjs --notify     # 동기화 후 새 경고(D-30·80%↑)를 맥 알림으로 띄움
//     node tools/admin-console/credits-sync.mjs --print-plist # 하루 1회 launchd plist 출력
import { execFile } from "node:child_process";
import { chmodSync, existsSync, readFileSync, writeFileSync } from "node:fs";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { KEYS_FILE, readStore } from "./keys.mjs";
import { awsProvider } from "./providers/aws.mjs";
import { elevenlabsProvider } from "./providers/elevenlabs.mjs";
import { deepgramProvider } from "./providers/deepgram.mjs";
import { posthogProvider } from "./providers/posthog.mjs";
import { atlasProvider } from "./providers/atlas.mjs";
import { algoliaProvider } from "./providers/algolia.mjs";

const HERE = dirname(fileURLToPath(import.meta.url));
const REPO = resolve(HERE, "../..");
const CONFIG_FILE = process.env.ADMIN_CONSOLE_CONFIG ?? join(HERE, "config.local.json");
export const NOTIFIED_FILE = process.env.ADMIN_CONSOLE_CREDITS_NOTIFIED ?? join(HERE, "credits-notified.local.json");

export const PROVIDERS = Object.freeze([
  awsProvider,
  elevenlabsProvider,
  deepgramProvider,
  posthogProvider,
  atlasProvider,
  algoliaProvider,
]);

const ALERT_LEVEL_KO = { expiring: "만료 30일 안", warn: "80% 주의", saver: "95% 절약", blocked: "한도 정지" };
const NOTIFY_LEVELS = new Set(["expiring", "warn", "saver", "blocked"]);
const utcDay = (ms) => new Date(ms).toISOString().slice(0, 10);

/** 비밀값이 오류 문구에 섞이지 않게 치환한다. */
function sanitize(message, secretValues) {
  let out = String(message ?? "오류").replace(/[\r\n]+/g, " ").slice(0, 200);
  for (const secret of secretValues) {
    if (typeof secret === "string" && secret.length >= 6) out = out.split(secret).join("••••");
  }
  return out;
}

/** 등록된 모든 grant 목록을 `/admin/credits-status` 카드에서 평탄화한다. */
function flattenGrants(status) {
  const out = [];
  for (const card of status?.cards ?? []) {
    for (const grant of card.grants ?? []) out.push({ ...grant, service: card.service });
  }
  return out;
}

export const alertKey = (alert) => `${alert.grantId}|${alert.periodKey}|${alert.level}`;

/** 2-4: 아직 맥 알림을 띄우지 않은 D-30·80% 이상 경고만 추린다. */
export function pickMacAlerts(status, notifiedSet = new Set()) {
  const alerts = Array.isArray(status?.alerts) ? status.alerts : [];
  return alerts.filter((a) => a && NOTIFY_LEVELS.has(a.level) && !notifiedSet.has(alertKey(a)));
}

export function macAlertText(alert) {
  return {
    title: "BOKKI Plan 크레딧 경고",
    body: `${alert.grantId} · ${ALERT_LEVEL_KO[alert.level] ?? alert.level} (${alert.periodKey})`,
  };
}

const escapeAppleScript = (text) => String(text ?? "").replace(/\\/g, "\\\\").replace(/"/g, '\\"').replace(/[\r\n\u0000-\u001f]/g, " ");

export function defaultOsascript(title, body) {
  return new Promise((resolveRun) => {
    const script = `display notification "${escapeAppleScript(body)}" with title "${escapeAppleScript(title)}"`;
    execFile("osascript", ["-e", script], { timeout: 5_000 }, (error) => resolveRun(!error));
  });
}

/** 선택된 경고들을 맥 알림으로 띄우고(중복 제외), 실제 보낸 키 배열을 돌려준다. */
export async function notifyMac(alerts, runner = defaultOsascript) {
  const sent = [];
  for (const alert of alerts) {
    const { title, body } = macAlertText(alert);
    const ok = await runner(title, body, alert);
    if (ok !== false) sent.push(alertKey(alert));
  }
  return sent;
}

export function readNotified(file = NOTIFIED_FILE) {
  try {
    const doc = JSON.parse(readFileSync(file, "utf8"));
    return new Set(Array.isArray(doc?.keys) ? doc.keys.filter((k) => typeof k === "string") : []);
  } catch { return new Set(); }
}

export function writeNotified(keys, file = NOTIFIED_FILE) {
  const list = [...keys].slice(-500);
  writeFileSync(file, JSON.stringify({ keys: list }, null, 2) + "\n", { mode: 0o600 });
  try { chmodSync(file, 0o600); } catch { /* ignore */ }
}

/**
 * 6개 공급자에서 크레딧 실측을 읽어 서버 `POST /admin/credits/snapshots`에 올린다.
 * 한 공급자가 실패해도 나머지를 계속 실행한다.
 */
export async function syncCredits({
  config,
  store,
  env = process.env,
  fetcher = fetch,
  now = () => Date.now(),
  dryRun = false,
  notify = false,
  notifiedFile = null,
  notifyRunner = defaultOsascript,
  providers = PROVIDERS,
} = {}) {
  const adminToken = store?.keys?.CLASSIFIER_ADMIN_TOKEN?.value || env?.CLASSIFIER_ADMIN_TOKEN || "";
  if (!config?.host) return { ok: false, reason: "no_host", message: "중계 서버 주소(host)가 설정되지 않았습니다", results: [], sentCount: 0, notified: [] };
  if (adminToken.length < 32) return { ok: false, reason: "no_token", message: "CLASSIFIER_ADMIN_TOKEN(32자 이상)이 필요합니다", results: [], sentCount: 0, notified: [] };

  const stamp = typeof now === "function" ? now() : Number(now);
  const day = utcDay(stamp);
  const secretValues = [adminToken];
  const creds = (name) => {
    const v = store?.keys?.[name]?.value || env?.[name] || "";
    if (v) secretValues.push(v);
    return typeof v === "string" ? v.trim() : "";
  };

  const authHeaders = { authorization: `Bearer ${adminToken}`, accept: "application/json" };
  let status;
  try {
    const res = await fetcher(`https://${config.host}/admin/credits-status`, { method: "GET", headers: authHeaders });
    if (!res.ok) return { ok: false, reason: `status_${res.status}`, message: `서버 크레딧 상태 조회 실패(${res.status})`, results: [], sentCount: 0, notified: [] };
    status = await res.json();
  } catch (error) {
    return { ok: false, reason: "fetch_failed", message: `서버 연결 실패: ${sanitize(error?.message, secretValues)}`, results: [], sentCount: 0, notified: [] };
  }

  const grants = flattenGrants(status);
  const results = [];
  const allItems = [];
  for (const provider of providers) {
    try {
      const outcome = await provider.sync({ creds, grants, day, now: stamp, fetcher });
      const items = Array.isArray(outcome?.items) ? outcome.items : [];
      allItems.push(...items);
      results.push({
        provider: provider.id,
        label: provider.label,
        status: outcome?.status ?? "ok",
        count: items.length,
        message: sanitize(outcome?.message ?? "", secretValues),
      });
    } catch (error) {
      results.push({
        provider: provider.id,
        label: provider.label,
        status: "error",
        count: 0,
        message: sanitize(error?.message ?? "예외 발생", secretValues),
      });
    }
  }

  let uploaded = false, uploadError = null;
  if (allItems.length && !dryRun) {
    try {
      const res = await fetcher(`https://${config.host}/admin/credits/snapshots`, {
        method: "POST",
        headers: { ...authHeaders, "content-type": "application/json" },
        body: JSON.stringify({ format: "bokki-credit-snapshots", version: 1, items: allItems }),
      });
      if (res.ok) uploaded = true;
      else uploadError = `스냅샷 전송 실패(${res.status})`;
    } catch (error) {
      uploadError = `스냅샷 전송 오류: ${sanitize(error?.message, secretValues)}`;
    }
  }

  let latestStatus = status;
  if (uploaded) {
    try {
      const refreshed = await fetcher(`https://${config.host}/admin/credits-status`, { method: "GET", headers: authHeaders });
      if (refreshed.ok) latestStatus = await refreshed.json();
    } catch { /* 최신 상태 재조회가 실패해도 업로드 결과는 그대로 */ }
  }

  let notified = [];
  if (notify) {
    const seen = notifiedFile ? readNotified(notifiedFile) : new Set();
    const freshAlerts = pickMacAlerts(latestStatus, seen);
    notified = await notifyMac(freshAlerts, notifyRunner);
    if (notifiedFile && notified.length) {
      for (const k of notified) seen.add(k);
      writeNotified(seen, notifiedFile);
    }
  }

  return {
    ok: !uploadError,
    dryRun,
    day,
    syncedAt: new Date(stamp).toISOString(),
    results,
    sentCount: uploaded ? allItems.length : 0,
    collectedCount: allItems.length,
    ...(uploadError ? { message: uploadError } : {}),
    notified,
  };
}

/** 하루 1회 자동 실행용 macOS LaunchAgent plist XML. 비밀값·계정 정보는 넣지 않는다. */
export function launchdPlist({ repoRoot = REPO, nodePath = process.execPath, hour = 9, minute = 5 } = {}) {
  const esc = (s) => String(s).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
  const script = join(repoRoot, "tools/admin-console/credits-sync.mjs");
  const logOut = join(repoRoot, "tools/admin-console/credits-sync.log");
  return `<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>com.bokki.admin-console.credits-sync</string>
  <key>ProgramArguments</key>
  <array>
    <string>${esc(nodePath)}</string>
    <string>${esc(script)}</string>
    <string>--notify</string>
  </array>
  <key>WorkingDirectory</key>
  <string>${esc(repoRoot)}</string>
  <key>StartCalendarInterval</key>
  <dict>
    <key>Hour</key>
    <integer>${Number(hour)}</integer>
    <key>Minute</key>
    <integer>${Number(minute)}</integer>
  </dict>
  <key>StandardOutPath</key>
  <string>${esc(logOut)}</string>
  <key>StandardErrorPath</key>
  <string>${esc(logOut)}</string>
</dict>
</plist>
`;
}

/** 설정 파일이 없거나 host가 비면 앱 xcconfig의 TRIP_RELAY_HOST를 읽는다(ADM1226A01). */
export function loadSyncConfig({ repoRoot = REPO, configFile = CONFIG_FILE } = {}) {
  let saved = {};
  try { saved = existsSync(configFile) ? JSON.parse(readFileSync(configFile, "utf8")) : {}; } catch { saved = {}; }
  if (typeof saved.host === "string" && saved.host.trim()) return saved;
  for (const rel of ["TaptionPlan/AppSecrets.local.xcconfig", "TaptionPlan/AppSecrets.xcconfig"]) {
    try {
      const line = readFileSync(join(repoRoot, rel), "utf8").split("\n").find((l) => /^\s*TRIP_RELAY_HOST\s*=/.test(l));
      const host = line ? line.split("=").slice(1).join("=").replace(/\/\/.*$/, "").replace(/^https?:\$\(\)\/\//, "").replace(/^https?:\/\//, "").trim() : "";
      if (host) return { ...saved, host };
    } catch {}
  }
  return saved;
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const args = new Set(process.argv.slice(2));
  if (args.has("--print-plist")) {
    process.stdout.write(launchdPlist());
    process.exit(0);
  }
  const config = loadSyncConfig();
  const store = readStore(KEYS_FILE);
  const outcome = await syncCredits({
    config,
    store,
    dryRun: args.has("--dry-run"),
    notify: args.has("--notify"),
    notifiedFile: NOTIFIED_FILE,
  });
  process.stdout.write(JSON.stringify(outcome, null, 2) + "\n");
  process.exit(outcome.ok ? 0 : 1);
}
