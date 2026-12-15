// CRD1128A01 2-3: MongoDB Atlas 진행 중 청구서(pending invoice)에서 사용 USD·크레딧만 읽는다.
// Digest 인증(HTTP 401 챌린지 1회 재시도)과 Bearer 토큰을 모두 지원한다. 조직 ID·키는 결과에 넣지 않는다.
import { createHash, randomBytes } from "node:crypto";

const md5 = (text) => createHash("md5").update(text).digest("hex");

function digestHeader(challenge, { method, path, username, password }) {
  const param = (name) => new RegExp(`${name}="([^"]+)"`).exec(challenge)?.[1] ?? "";
  const realm = param("realm"), nonce = param("nonce"), opaque = param("opaque");
  if (!realm || !nonce) return null;
  const qop = param("qop").split(",").map((s) => s.trim()).includes("auth") ? "auth" : null;
  const nc = "00000001";
  const cnonce = randomBytes(8).toString("hex");
  const ha1 = md5(`${username}:${realm}:${password}`);
  const ha2 = md5(`${method}:${path}`);
  const response = qop ? md5(`${ha1}:${nonce}:${nc}:${cnonce}:${qop}:${ha2}`) : md5(`${ha1}:${nonce}:${ha2}`);
  return `Digest username="${username}", realm="${realm}", nonce="${nonce}", uri="${path}", response="${response}"`
    + (qop ? `, qop=${qop}, nc=${nc}, cnonce="${cnonce}"` : "") + (opaque ? `, opaque="${opaque}"` : "");
}

export const atlasProvider = {
  id: "atlas",
  label: "MongoDB Atlas",
  async sync({ creds, grants, day, now, fetcher }) {
    const orgId = creds("ATLAS_ORG_ID");
    const pub = creds("ATLAS_PUBLIC_KEY");
    const priv = creds("ATLAS_PRIVATE_KEY");
    const bearer = creds("ATLAS_BILLING_TOKEN");
    if (!orgId || (!bearer && (!pub || !priv))) return { status: "skipped", items: [], message: "ATLAS_ORG_ID 및 인증 키 미설정" };
    const matched = (grants ?? []).filter((g) => (g.service === "atlas" || g.service === "mongodb_atlas") && g.unit === "usd");
    if (!matched.length) return { status: "skipped", items: [], message: "등록된 Atlas USD 크레딧 행 없음" };

    const path = `/api/atlas/v2/orgs/${encodeURIComponent(orgId)}/invoices/pending`;
    const url = `https://cloud.mongodb.com${path}`;
    const accept = "application/vnd.atlas.2023-01-01+json";
    let res = await fetcher(url, { method: "GET", headers: { accept, ...(bearer ? { authorization: `Bearer ${bearer}` } : {}) } });
    if (res.status === 401 && !bearer && pub && priv) {
      const challenge = res.headers?.get?.("www-authenticate") ?? "";
      const auth = digestHeader(challenge, { method: "GET", path, username: pub, password: priv });
      if (auth) res = await fetcher(url, { method: "GET", headers: { accept, authorization: auth } });
    }
    if (res.status === 401 || res.status === 403) return { status: "error", items: [], message: `Atlas 인증 실패(${res.status})` };
    if (!res.ok) return { status: "error", items: [], message: `Atlas 응답 오류(${res.status})` };
    let data;
    try { data = await res.json(); } catch { return { status: "error", items: [], message: "Atlas 응답 해석 실패" }; }
    const cents = Number(data?.subtotalCents ?? data?.amountBilledCents);
    if (!Number.isFinite(cents) || cents < 0) return { status: "ok", items: [], message: "Atlas 청구 금액 없음" };
    const usd = Number((cents / 100).toFixed(4));
    const items = matched.map((g) => ({ grantId: g.id, metric: "used", day, source: "provider", value: usd, unit: "usd", observedAt: now }));
    return { status: "ok", items, message: `Atlas ${items.length}건 동기화` };
  },
};
