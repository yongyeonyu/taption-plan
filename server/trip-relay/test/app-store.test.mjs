// PRO1123A01: StoreKit 2 서명 거래 검증. 인증서 사슬은 시험 안에서 만든 가짜(뿌리 지문을 바꿔 넣는다).
import assert from "node:assert/strict";
import test from "node:test";
import { derSignatureToRaw, grantsPro, parseCertificate, verifySignedTransaction } from "../src/app-store.js";
import { appStorePlanRoute } from "../src/ai-core.js";
import { FakeD1 } from "./fake-d1.mjs";

// MARK: 아주 작은 DER 만들기

const len = (n) => (n < 128 ? [n] : n < 256 ? [0x81, n] : [0x82, n >> 8, n & 255]);
const tlv = (tag, body) => Uint8Array.from([tag, ...len(body.length), ...body]);
const cat = (...parts) => Uint8Array.from(parts.flatMap((p) => [...p]));
const seq = (...parts) => tlv(0x30, cat(...parts));
const oidBytes = (text) => {
  const [a, b, ...rest] = text.split(".").map(Number);
  const out = [a * 40 + b];
  for (const n of rest) {
    const stack = [n & 0x7f];
    for (let v = n >> 7; v > 0; v >>= 7) stack.unshift((v & 0x7f) | 0x80);
    out.push(...stack);
  }
  return tlv(0x06, out);
};
const utc = (ms) => {
  const d = new Date(ms), p = (n) => String(n).padStart(2, "0");
  return tlv(0x17, [...new TextEncoder().encode(`${p(d.getUTCFullYear() % 100)}${p(d.getUTCMonth() + 1)}${p(d.getUTCDate())}${p(d.getUTCHours())}${p(d.getUTCMinutes())}${p(d.getUTCSeconds())}Z`)]);
};
const int = (bytes) => tlv(0x02, bytes[0] & 0x80 ? [0, ...bytes] : [...bytes]);
const rawToDer = (raw) => {
  const half = raw.length / 2;
  const trim = (b) => { let i = 0; while (i < b.length - 1 && b[i] === 0) i++; return b.subarray(i); };
  return seq(int(trim(raw.subarray(0, half))), int(trim(raw.subarray(half))));
};
const b64 = (bytes) => Buffer.from(bytes).toString("base64");
const b64url = (bytes) => Buffer.from(bytes).toString("base64url");

const NOW = Date.UTC(2026, 10, 23, 5, 0);
const YEAR = 365 * 86_400_000;
const curve = (name) => ({ name: "ECDSA", namedCurve: name });

async function certificate({ subjectKey, issuerKey, issuerCurve, marker, from = NOW - YEAR, to = NOW + YEAR }) {
  const sigOid = issuerCurve === "P-384" ? "1.2.840.10045.4.3.3" : "1.2.840.10045.4.3.2";
  const hash = issuerCurve === "P-384" ? "SHA-384" : "SHA-256";
  const spki = new Uint8Array(await crypto.subtle.exportKey("spki", subjectKey.publicKey));
  const extensions = marker ? [tlv(0xa3, seq(seq(oidBytes(marker), tlv(0x04, [0x05, 0x00]))))] : [];
  const tbs = seq(tlv(0xa0, int([2])), int([7]), seq(oidBytes(sigOid)), seq(), seq(utc(from), utc(to)), seq(), spki, ...extensions);
  const raw = new Uint8Array(await crypto.subtle.sign({ name: "ECDSA", hash }, issuerKey.privateKey, tbs));
  return seq(tbs, seq(oidBytes(sigOid)), tlv(0x03, cat([0], rawToDer(raw))));
}

async function chain(options = {}) {
  const root = await crypto.subtle.generateKey(curve("P-384"), true, ["sign", "verify"]);
  const middle = await crypto.subtle.generateKey(curve("P-384"), true, ["sign", "verify"]);
  const leaf = await crypto.subtle.generateKey(curve("P-256"), true, ["sign", "verify"]);
  const rootCert = await certificate({ subjectKey: root, issuerKey: root, issuerCurve: "P-384" });
  const middleCert = await certificate({ subjectKey: middle, issuerKey: root, issuerCurve: "P-384", marker: options.middleMarker ?? "1.2.840.113635.100.6.2.1" });
  const leafCert = await certificate({ subjectKey: leaf, issuerKey: options.leafIssuer === "root" ? root : middle, issuerCurve: "P-384", marker: options.leafMarker ?? "1.2.840.113635.100.6.11.1", to: options.leafUntil });
  const rootSha256 = Buffer.from(await crypto.subtle.digest("SHA-256", rootCert)).toString("hex");
  return { leaf, x5c: [leafCert, middleCert, rootCert].map(b64), rootSha256 };
}

async function jws(made, payload, { signWith } = {}) {
  const head = b64url(new TextEncoder().encode(JSON.stringify({ alg: "ES256", x5c: made.x5c })));
  const body = b64url(new TextEncoder().encode(JSON.stringify(payload)));
  const key = signWith ?? made.leaf;
  const sig = new Uint8Array(await crypto.subtle.sign({ name: "ECDSA", hash: "SHA-256" }, key.privateKey, new TextEncoder().encode(`${head}.${body}`)));
  return `${head}.${body}.${b64url(sig)}`;
}

const PRO = { bundleId: "com.taption.plan", productId: "com.taption.plan.pro", type: "Non-Consumable", transactionId: "2000000000000001", environment: "Sandbox" };

test("DER 읽기: 인증서 칸과 ECDSA 서명 변환", async () => {
  const made = await chain();
  const cert = parseCertificate(Buffer.from(made.x5c[0], "base64"));
  assert.equal(cert.curve[0], "P-256");
  assert.equal(cert.hash, "SHA-384");
  assert.ok(cert.extensions.includes("1.2.840.113635.100.6.11.1"));
  assert.ok(cert.notAfter > NOW && cert.notBefore < NOW);
  const raw = derSignatureToRaw(seq(int([0, 0, 1]), int([0xff])), 4);
  assert.deepEqual([...raw], [0, 0, 0, 1, 0, 0, 0, 0xff]);
});

test("서명 거래: 맞는 사슬·서명이면 본문을 돌려주고 Pro로 본다", async () => {
  const made = await chain();
  const result = await verifySignedTransaction(await jws(made, PRO), { now: NOW, rootSha256: made.rootSha256 });
  assert.equal(result.ok, true);
  assert.equal(grantsPro(result.transaction), true);
  assert.equal(grantsPro({ ...PRO, revocationDate: NOW }), false, "환불된 거래");
  assert.equal(grantsPro({ ...PRO, productId: "other" }), false);
  assert.equal(grantsPro({ ...PRO, bundleId: "com.other.app" }), false);
});

test("서명 거래: 뿌리 지문·Apple 표시·사슬·서명·기간이 하나라도 틀리면 거절", async () => {
  const made = await chain();
  const good = await jws(made, PRO);
  assert.equal((await verifySignedTransaction(good, { now: NOW })).error, "untrusted_root", "진짜 Apple 뿌리가 아니면");
  assert.equal((await verifySignedTransaction(good, { now: NOW + 2 * YEAR, rootSha256: made.rootSha256 })).error, "cert_expired");
  const other = await crypto.subtle.generateKey(curve("P-256"), true, ["sign", "verify"]);
  assert.equal((await verifySignedTransaction(await jws(made, PRO, { signWith: other }), { now: NOW, rootSha256: made.rootSha256 })).error, "bad_signature");
  const [head, , sig] = good.split(".");
  const forged = `${head}.${b64url(new TextEncoder().encode(JSON.stringify({ ...PRO, productId: "x" })))}.${sig}`;
  assert.equal((await verifySignedTransaction(forged, { now: NOW, rootSha256: made.rootSha256 })).error, "bad_signature", "본문을 바꾸면");
  const noMarker = await chain({ leafMarker: "1.2.3.4" });
  assert.equal((await verifySignedTransaction(await jws(noMarker, PRO), { now: NOW, rootSha256: noMarker.rootSha256 })).error, "not_apple_cert");
  const skipped = await chain({ leafIssuer: "root" });
  assert.equal((await verifySignedTransaction(await jws(skipped, PRO), { now: NOW, rootSha256: skipped.rootSha256 })).error, "bad_chain", "중간 인증서를 건너뛴 잎");
  for (const bad of [null, "a.b", "x".repeat(20_000), "e30.e30.e30"]) assert.equal((await verifySignedTransaction(bad, { now: NOW })).ok, false);
});

test("POST /ai/plan/app-store: 확인된 구매로 Pro, 환불이면 App Store로 켠 Pro만 끈다", async () => {
  const db = new FakeD1();
  const ctx = { env: { RELAY_DB: db }, master: "m".repeat(43), now: NOW };
  const request = (body) => new Request("https://relay.example.com/ai/plan/app-store", { method: "POST", headers: { "content-type": "application/json" }, body: JSON.stringify(body) });
  const accept = async (tx) => ({ ok: true, transaction: tx });
  assert.equal((await appStorePlanRoute(request({ signedTransaction: "x" }), ctx, async () => ({ ok: false, error: "bad_chain" }))).status, 422);
  assert.equal((await appStorePlanRoute(request({ signedTransaction: "x" }), ctx, () => accept({ ...PRO, productId: "other" }))).status, 422);
  const granted = await appStorePlanRoute(request({ signedTransaction: "x" }), ctx, () => accept(PRO));
  assert.equal(granted.status, 200);
  assert.equal((await granted.json()).plan, "pro");
  const row = await db.prepare("SELECT plan, plan_source FROM user_ai_quotas").bind().first();
  assert.deepEqual([row.plan, row.plan_source], ["pro", "app_store"]);
  const revoked = await appStorePlanRoute(request({ signedTransaction: "x" }), ctx, () => accept({ ...PRO, revocationDate: NOW }));
  assert.equal(revoked.status, 409);
  assert.equal((await db.prepare("SELECT plan FROM user_ai_quotas").bind().first()).plan, "free");
});
