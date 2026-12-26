// CRD1128A01 2-3: AWS Billing 크레딧·Free Tier 실측 읽기(이 맥 전용, 읽기 전용 IAM 키만 사용).
// 계정 ID·ARN·키 원문은 결과에 절대 넣지 않고, 숫자(USD)만 돌려준다.
import { createHash, createHmac } from "node:crypto";

const sha256 = (data) => createHash("sha256").update(data).digest("hex");
const hmac = (key, data) => createHmac("sha256", key).update(data).digest();

/** 표준 AWS SigV4 서명 헤더(외부 패키지 없음). */
export function signAwsRequest({ method = "POST", url, headers = {}, body = "", service, region = "us-east-1", accessKeyId, secretAccessKey, sessionToken, now = Date.now() }) {
  const parsed = new URL(url);
  const iso = new Date(now).toISOString().replace(/[:-]|\.\d{3}/g, "");
  const amzDate = iso.slice(0, 15) + "Z";
  const dateStamp = iso.slice(0, 8);
  const payloadHash = sha256(body);
  const baseHeaders = {
    host: parsed.host,
    "x-amz-date": amzDate,
    "x-amz-content-sha256": payloadHash,
    ...(sessionToken ? { "x-amz-security-token": sessionToken } : {}),
  };
  for (const [k, v] of Object.entries(headers)) baseHeaders[k.toLowerCase()] = String(v).trim();
  const signedKeys = Object.keys(baseHeaders).sort();
  const canonicalHeaders = signedKeys.map((k) => `${k}:${baseHeaders[k]}\n`).join("");
  const signedHeaders = signedKeys.join(";");
  const canonicalRequest = [method.toUpperCase(), parsed.pathname || "/", parsed.searchParams.toString(), canonicalHeaders, signedHeaders, payloadHash].join("\n");
  const scope = `${dateStamp}/${region}/${service}/aws4_request`;
  const stringToSign = ["AWS4-HMAC-SHA256", amzDate, scope, sha256(canonicalRequest)].join("\n");
  const kDate = hmac(`AWS4${secretAccessKey}`, dateStamp);
  const kRegion = hmac(kDate, region);
  const kService = hmac(kRegion, service);
  const kSigning = hmac(kService, "aws4_request");
  const signature = createHmac("sha256", kSigning).update(stringToSign).digest("hex");
  return {
    ...baseHeaders,
    authorization: `AWS4-HMAC-SHA256 Credential=${accessKeyId}/${scope}, SignedHeaders=${signedHeaders}, Signature=${signature}`,
  };
}

const num = (v) => {
  const n = typeof v === "number" ? v : typeof v === "string" ? Number(v) : NaN;
  return Number.isFinite(n) && n >= 0 ? Number(n.toFixed(4)) : null;
};

/**
 * AWS Billing 응답 JSON에서 크레딧 남은 USD 금액을 읽어 등록된 `aws` grant에 매핑한다.
 * - 응답 모양: `{ credits: [{ name?, remainingAmount?: { amount }, remainingUsd? }] }` 또는 `{ remainingUsd }`
 * - 등록된 AWS grant가 여러 개면 id/label 키워드(free_tier/activate)로 매칭하고, 하나면 합계를 그 grant에 넣는다.
 */
export function mapAwsCredits(data, grants, day, now) {
  const usdGrants = (grants ?? []).filter((g) => g.service === "aws" && g.unit === "usd" && g.period === "total");
  if (!usdGrants.length) return [];
  const rawList = Array.isArray(data?.credits) ? data.credits
    : Array.isArray(data?.items) ? data.items
    : Number.isFinite(Number(data?.remainingUsd)) ? [{ name: "total", remainingUsd: Number(data.remainingUsd) }] : [];
  const entries = rawList.map((entry) => ({
    name: String(entry?.name ?? entry?.creditName ?? entry?.type ?? "").toLowerCase(),
    remaining: num(entry?.remainingUsd ?? entry?.remainingAmount?.amount ?? entry?.remaining ?? entry?.balance),
  })).filter((e) => e.remaining !== null);
  if (!entries.length) return [];

  if (usdGrants.length === 1) {
    const sum = Number(entries.reduce((acc, e) => acc + e.remaining, 0).toFixed(4));
    return [{ grantId: usdGrants[0].id, metric: "remaining", day, source: "provider", value: sum, unit: "usd", observedAt: now }];
  }
  const out = [];
  const usedEntries = new Set();
  for (const g of usdGrants) {
    const hint = `${g.id} ${g.label ?? ""}`.toLowerCase();
    const isFree = /free/.test(hint);
    const isActivate = /activate/.test(hint);
    let sum = 0, matched = false;
    for (const entry of entries) {
      if (usedEntries.has(entry)) continue;
      if (!(isFree && /free/.test(entry.name)) && !(isActivate && /activate/.test(entry.name))) continue;
      usedEntries.add(entry);
      matched = true;
      sum += entry.remaining;
    }
    if (matched) {
      out.push({ grantId: g.id, metric: "remaining", day, source: "provider", value: Number(sum.toFixed(4)), unit: "usd", observedAt: now });
    }
  }
  if (!out.length) {
    const sum = Number(entries.reduce((acc, e) => acc + e.remaining, 0).toFixed(4));
    out.push({ grantId: usdGrants[0].id, metric: "remaining", day, source: "provider", value: sum, unit: "usd", observedAt: now });
  }
  return out;
}

export const awsProvider = {
  id: "aws",
  label: "AWS Billing",
  async sync({ creds, grants, day, now, fetcher }) {
    const accessKeyId = creds("AWS_BILLING_ACCESS_KEY_ID");
    const secretAccessKey = creds("AWS_BILLING_SECRET_ACCESS_KEY");
    const sessionToken = creds("AWS_BILLING_SESSION_TOKEN") || undefined;
    if (!accessKeyId || !secretAccessKey) return { status: "skipped", items: [], message: "AWS_BILLING_ACCESS_KEY_ID / AWS_BILLING_SECRET_ACCESS_KEY 미설정" };
    const usdGrants = (grants ?? []).filter((g) => g.service === "aws" && g.unit === "usd" && g.period === "total");
    if (!usdGrants.length) return { status: "skipped", items: [], message: "등록된 AWS USD 크레딧 행 없음" };

    const endpoint = creds("AWS_BILLING_ENDPOINT") || "https://billing.us-east-1.amazonaws.com/";
    const body = JSON.stringify({});
    const headers = signAwsRequest({
      method: "POST", url: endpoint, service: "billing", region: "us-east-1",
      headers: { "content-type": "application/x-amz-json-1.0", "x-amz-target": "AWSBilling.ListCredits" },
      body, accessKeyId, secretAccessKey, sessionToken, now,
    });
    const res = await fetcher(endpoint, { method: "POST", headers, body });
    if (res.status === 403 || res.status === 401) return { status: "error", items: [], message: `AWS 인증·권한 거부(${res.status}) — 읽기 전용 billing 권한을 확인하세요` };
    if (!res.ok) return { status: "error", items: [], message: `AWS 응답 오류(${res.status})` };
    let data;
    try { data = await res.json(); } catch { return { status: "error", items: [], message: "AWS 응답을 해석하지 못했습니다" }; }
    const items = mapAwsCredits(data, grants, day, now);
    if (!items.length) return { status: "ok", items: [], message: "읽은 AWS 크레딧 잔액 없음" };
    return { status: "ok", items, message: `AWS 크레딧 ${items.length}건 동기화` };
  },
};
