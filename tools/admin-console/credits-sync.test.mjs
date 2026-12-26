// CRD1215A01: 2-3 맥 공급자 크레딧 동기화(6개 공급자·부분 실패 계속 실행·키 비노출) + 2-4 맥 알림 중복 방지 + launchd plist.
// 키·금액·프로젝트 ID는 모두 시험용 가짜 값이다.
import assert from "node:assert/strict";
import { mkdirSync, mkdtempSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import test from "node:test";
import { PROVIDERS, alertKey, launchdPlist, loadSyncConfig, notifyMac, pickMacAlerts, readNotified, syncCredits } from "./credits-sync.mjs";
import { mapAwsCredits, signAwsRequest } from "./providers/aws.mjs";

const ADMIN = "t".repeat(40);
const NOW = Date.parse("2026-12-15T00:10:00Z");
const SECRETS = {
  CLASSIFIER_ADMIN_TOKEN: { value: ADMIN },
  AWS_BILLING_ACCESS_KEY_ID: { value: "FAKE_AWS_BILLING_KEY_0001" },
  AWS_BILLING_SECRET_ACCESS_KEY: { value: "fake-aws-billing-secret-value-0001" },
  ELEVENLABS_API_KEY: { value: "fake-elevenlabs-key-0001" },
  DEEPGRAM_API_KEY: { value: "fake-deepgram-key-0001" },
  DEEPGRAM_PROJECT_ID: { value: "fake-dg-project-0001" },
  POSTHOG_BILLING_API_KEY: { value: "fake-posthog-billing-key-0001" },
  ATLAS_ORG_ID: { value: "fake-atlas-org-0001" },
  ATLAS_PUBLIC_KEY: { value: "fake-atlas-pub-0001" },
  ATLAS_PRIVATE_KEY: { value: "fake-atlas-priv-0001" },
  ALGOLIA_APP_ID: { value: "FAKEAPP123" },
  ALGOLIA_USAGE_API_KEY: { value: "fake-algolia-usage-key-0001" },
};

const FAKE_STATUS = {
  format: "bokki-credits-status",
  version: 1,
  cards: [
    { service: "aws", grants: [{ id: "aws_free_tier", label: "AWS Free Tier", unit: "usd", period: "total" }, { id: "aws_activate", label: "AWS Activate", unit: "usd", period: "total" }] },
    { service: "elevenlabs", grants: [{ id: "elevenlabs_monthly", label: "ElevenLabs", unit: "chars", period: "month" }] },
    { service: "deepgram", grants: [{ id: "deepgram_credit", label: "Deepgram", unit: "usd", period: "total" }] },
    { service: "posthog", grants: [{ id: "posthog_events", label: "PostHog", unit: "events", period: "month" }] },
    { service: "atlas", grants: [{ id: "atlas_credit", label: "Atlas", unit: "usd", period: "total" }] },
    { service: "algolia", grants: [{ id: "algolia_monthly", label: "Algolia", unit: "requests", period: "month" }] },
  ],
  alerts: [
    { grantId: "aws_free_tier", periodKey: "d30", level: "expiring", firstAt: "2026-12-15T00:00:00Z" },
    { grantId: "deepgram_credit", periodKey: "total", level: "warn", firstAt: "2026-12-15T00:00:00Z" },
  ],
};

test("AWS 크레딧은 중복 배정 없이 같은 종류를 합산하고 잔액 0도 보존한다", () => {
  const grants = ["free", "free_again", "activate"].map((id) => ({ id, service: "aws", unit: "usd", period: "total" }));
  const credits = [{ name: "Free", remainingUsd: 0.1 }, { name: "Free", remainingUsd: 0.2 }, { name: "Activate", remainingUsd: 0 }];
  const rows = mapAwsCredits({ credits }, grants, "2026-12-15", NOW);
  assert.deepEqual(rows.map(({ grantId, value }) => [grantId, value]), [["free", 0.3], ["activate", 0]]);
});

test("공급자 순서는 AWS → ElevenLabs → Deepgram → PostHog → Atlas → Algolia다", () => {
  assert.deepEqual(PROVIDERS.map((p) => p.id), ["aws", "elevenlabs", "deepgram", "posthog", "atlas", "algolia"]);
});

test("AWS SigV4 서명 헤더가 필수 필드를 만든다", () => {
  const signed = signAwsRequest({
    url: "https://billing.us-east-1.amazonaws.com/",
    service: "billing",
    accessKeyId: SECRETS.AWS_BILLING_ACCESS_KEY_ID.value,
    secretAccessKey: SECRETS.AWS_BILLING_SECRET_ACCESS_KEY.value,
    body: "{}",
    now: NOW,
  });
  assert.match(signed.authorization, /^AWS4-HMAC-SHA256 Credential=FAKE_AWS_BILLING_KEY_0001\/20261215\/us-east-1\/billing\/aws4_request, SignedHeaders=.*Signature=[0-9a-f]{64}$/);
  assert.equal(signed["x-amz-date"], "20261215T001000Z");
});

test("6개 공급자 동기화: Algolia 403 미지원·Atlas Digest 재시도 포함해 숫자만 전송하고 비밀값은 어디에도 없다", async () => {
  const posted = [];
  let atlasCalls = 0;
  const fetcher = async (url, init = {}) => {
    const href = String(url);
    if (href === "https://relay.test/admin/credits-status") return Response.json(FAKE_STATUS);
    if (href === "https://relay.test/admin/credits/snapshots") {
      posted.push(JSON.parse(init.body));
      return new Response(null, { status: 204 });
    }
    if (href.startsWith("https://billing.us-east-1.amazonaws.com")) {
      assert.match(init.headers.authorization, /^AWS4-HMAC-SHA256/);
      return Response.json({ credits: [{ name: "AWS Free Tier", remainingUsd: 120.5 }, { name: "AWS Activate", remainingUsd: 800 }] });
    }
    if (href === "https://api.elevenlabs.io/v1/user/subscription") {
      return Response.json({ character_count: 1500, character_limit: 10000 });
    }
    if (href.includes("api.deepgram.com/v1/projects/")) {
      return Response.json({ balances: [{ amount: 185.25 }] });
    }
    if (href === "https://us.posthog.com/api/billing/") {
      return Response.json({ products: [{ type: "product_analytics", current_usage: 42000 }] });
    }
    if (href.includes("cloud.mongodb.com/api/atlas/v2/orgs/")) {
      atlasCalls++;
      if (atlasCalls === 1) {
        return new Response("", { status: 401, headers: { "www-authenticate": 'Digest realm="MMS Public API", nonce="abc123", qop="auth"' } });
      }
      assert.match(init.headers.authorization, /^Digest username="fake-atlas-pub-0001"/);
      return Response.json({ subtotalCents: 1250 });
    }
    if (href.startsWith("https://usage.algolia.com/1/usage/")) {
      return new Response("", { status: 403 });
    }
    throw new Error(`unexpected ${href}`);
  };

  const out = await syncCredits({
    config: { host: "relay.test" },
    store: { keys: SECRETS },
    env: {},
    fetcher,
    now: () => NOW,
  });
  assert.equal(out.ok, true);
  assert.equal(out.sentCount, 7, "AWS 2 + ElevenLabs 2 + Deepgram 1 + PostHog 1 + Atlas 1");
  assert.equal(out.results.find((r) => r.provider === "algolia").status, "unsupported");
  assert.equal(posted.length, 1);
  assert.deepEqual([posted[0].format, posted[0].version], ["bokki-credit-snapshots", 1]);
  assert.ok(posted[0].items.every((item) => item.source === "provider" && typeof item.value === "number"));

  // 전송 본문과 결과 어디에도 어떤 키·토큰·계정 ID 원문도 없다.
  const dump = JSON.stringify({ out, posted });
  for (const [name, entry] of Object.entries(SECRETS)) {
    if (name === "ALGOLIA_APP_ID") continue;
    assert.equal(dump.includes(entry.value), false, `${name} 값이 노출됨`);
  }
});

test("한 공급자가 예외·500으로 실패해도 나머지 공급자를 계속 실행해 올린다", async () => {
  const posted = [];
  const fetcher = async (url, init = {}) => {
    const href = String(url);
    if (href === "https://relay.test/admin/credits-status") return Response.json(FAKE_STATUS);
    if (href === "https://relay.test/admin/credits/snapshots") { posted.push(JSON.parse(init.body)); return new Response(null, { status: 204 }); }
    if (href.startsWith("https://billing.us-east-1.amazonaws.com")) throw new Error(`boom ${SECRETS.AWS_BILLING_SECRET_ACCESS_KEY.value}`);
    if (href === "https://api.elevenlabs.io/v1/user/subscription") return new Response("", { status: 500 });
    if (href.includes("api.deepgram.com/v1/projects/")) return Response.json({ balances: [{ amount: 50 }] });
    return new Response("", { status: 403 });
  };
  const out = await syncCredits({ config: { host: "relay.test" }, store: { keys: SECRETS }, env: {}, fetcher, now: () => NOW });
  assert.equal(out.ok, true);
  assert.equal(out.results.find((r) => r.provider === "aws").status, "error");
  assert.equal(out.results.find((r) => r.provider === "aws").message.includes(SECRETS.AWS_BILLING_SECRET_ACCESS_KEY.value), false, "오류 문구에서도 비밀값 마스킹");
  assert.equal(out.results.find((r) => r.provider === "elevenlabs").status, "error");
  assert.equal(out.results.find((r) => r.provider === "deepgram").status, "ok");
  assert.equal(out.sentCount, 1);
  assert.equal(posted[0].items[0].grantId, "deepgram_credit");
});

test("2-4 맥 알림: D-30·80% 경고만 띄우고, 같은 경고는 다시 알리지 않는다", async () => {
  const dir = mkdtempSync(join(tmpdir(), "credits-notify-"));
  const notifiedFile = join(dir, "notified.json");
  const shown = [];
  const notifyRunner = async (title, body) => { shown.push({ title, body }); return true; };
  const fetcher = async (url) => {
    if (String(url).endsWith("/admin/credits-status")) return Response.json(FAKE_STATUS);
    return new Response(null, { status: 204 });
  };

  const first = await syncCredits({
    config: { host: "relay.test" }, store: { keys: { CLASSIFIER_ADMIN_TOKEN: { value: ADMIN } } },
    env: {}, fetcher, now: () => NOW, notify: true, notifiedFile, notifyRunner,
  });
  assert.equal(first.notified.length, 2);
  assert.equal(shown.length, 2);
  assert.match(shown[0].body, /만료 30일 안/);
  assert.equal(readNotified(notifiedFile).size, 2);

  // 같은 상태로 한 번 더 실행하면 이미 알린 키라 중복 알림 0건.
  const second = await syncCredits({
    config: { host: "relay.test" }, store: { keys: { CLASSIFIER_ADMIN_TOKEN: { value: ADMIN } } },
    env: {}, fetcher, now: () => NOW, notify: true, notifiedFile, notifyRunner,
  });
  assert.deepEqual(second.notified, []);
  assert.equal(shown.length, 2);

  // 순수 선택 함수도 중복 제외·알 수 없는 레벨 제외.
  const picked = pickMacAlerts({ alerts: [...FAKE_STATUS.alerts, { grantId: "x", periodKey: "total", level: "ok" }] }, new Set([alertKey(FAKE_STATUS.alerts[0])]));
  assert.deepEqual(picked.map((a) => a.grantId), ["deepgram_credit"]);
  assert.equal((await notifyMac(picked, async () => false)).length, 0);
});

test("launchd plist XML을 하루 1회 실행 형식으로 만들고 비밀값을 넣지 않는다", () => {
  const xml = launchdPlist({ repoRoot: "/tmp/test-repo", nodePath: "/opt/homebrew/bin/node", hour: 9, minute: 5 });
  assert.match(xml, /com\.bokki\.admin-console\.credits-sync/);
  assert.match(xml, /<string>--notify<\/string>/);
  assert.match(xml, /<integer>9<\/integer>/);
  assert.match(xml, /<integer>5<\/integer>/);
  assert.equal(xml.includes(ADMIN), false);
});

test("loadSyncConfig falls back to xcconfig TRIP_RELAY_HOST when config.local.json is missing", () => {
  const root = mkdtempSync(join(tmpdir(), "bokki-sync-cfg-"));
  mkdirSync(join(root, "TaptionPlan"), { recursive: true });
  writeFileSync(join(root, "TaptionPlan/AppSecrets.xcconfig"), "TRIP_RELAY_HOST = relay.example.invalid\n");
  assert.equal(loadSyncConfig({ repoRoot: root, configFile: join(root, "missing.json") }).host, "relay.example.invalid");
  writeFileSync(join(root, "TaptionPlan/AppSecrets.local.xcconfig"), "TRIP_RELAY_HOST = local.example.invalid\n");
  assert.equal(loadSyncConfig({ repoRoot: root, configFile: join(root, "missing.json") }).host, "local.example.invalid");
  writeFileSync(join(root, "custom.json"), JSON.stringify({ host: "override.example.invalid" }));
  assert.equal(loadSyncConfig({ repoRoot: root, configFile: join(root, "custom.json") }).host, "override.example.invalid");
});
