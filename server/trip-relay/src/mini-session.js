import { deriveToken, openJson, randomToken, sealJson, sha256Hex, wrapCryptoKey } from "./crypto.js";
import { json, KEY_PATTERN, readBody, tooMany } from "./http.js";
import { chargeWrites, userState } from "./state.js";
import { registerRoute } from "./keys.js";

const TTL = 600;
const unavailable = () => json({ error: "toss_unavailable" }, 503);
const invalid = () => json({ error: "anon_invalid" }, 401);

function exchangeURL(env) {
  if (typeof env.TOSS_AIT_CERT?.fetch !== "function" ||
      typeof env.TOSS_MINI_OWNER_SECRET !== "string" || env.TOSS_MINI_OWNER_SECRET.length < 32) return null;
  try {
    const origin = new URL(env.TOSS_AIT_API_ORIGIN);
    if (origin.protocol !== "https:" || origin.origin !== env.TOSS_AIT_API_ORIGIN) return null;
    return new URL("/api-partner/v1/apps-in-toss/users/anon-key/exchange", origin);
  } catch { return null; }
}

export async function miniSession(request, env, now) {
  if (request.method !== "POST") return json({ error: "method_not_allowed" }, 405);
  const url = exchangeURL(env);
  if (!url) return unavailable();
  const body = await readBody(request);
  if (body.error) return body.error;
  const code = body.value?.code;
  if (typeof code !== "string" || !code.trim() || code.length > 4096) return invalid();
  let reply;
  try {
    const upstream = await env.TOSS_AIT_CERT.fetch(url.href, {
      method: "POST", redirect: "error", headers: { "content-type": "application/json" },
      body: JSON.stringify({ code }), signal: AbortSignal.timeout(5000),
    });
    if (upstream.status === 429) return tooMany();
    if (!upstream.ok) return unavailable();
    reply = await upstream.json();
  } catch { return unavailable(); }
  if (reply?.resultType === "FAIL" && reply.error?.errorCode === "4011") return invalid();
  if (reply?.resultType === "FAIL" && reply.error?.errorCode === "4095") return tooMany();
  const anonKey = reply?.success?.anonKey;
  if (reply?.resultType !== "SUCCESS" || typeof anonKey !== "string" || !anonKey.trim()) return unavailable();

  // 기기 주인 키와 독립된 미니앱 계정에 기존 등록 한도·사용량·암호화 저장을 적용한다.
  const owner = await deriveToken(env.TOSS_MINI_OWNER_SECRET, "toss-mini-owner", anonKey, 32);
  const headers = new Headers({ authorization: "Bearer " + owner });
  const ip = request.headers.get("cf-connecting-ip");
  if (ip) headers.set("cf-connecting-ip", ip);
  const registration = await registerRoute(new Request(request.url, { method: "POST", headers }), env, now);
  if (!registration.ok) return registration;
  const charge = await chargeWrites(env, userState(env, await sha256Hex(owner)), 1, now);
  if (!charge.ok) return tooMany(charge.error, charge.retryAfter);
  const sessionToken = "mini." + randomToken();
  const name = "mini-session:" + await sha256Hex(sessionToken);
  const record = await sealJson(await wrapCryptoKey(sessionToken), name, { owner, expiresAt: now + TTL * 1000 });
  await env.PLANS.put(name, record, { expirationTtl: TTL });
  return json({ sessionToken, expiresIn: TTL }, 200);
}

export async function miniSessionOwner(request, env, now) {
  const match = /^Bearer (mini\.[A-Za-z0-9_-]{43})$/.exec(request.headers.get("authorization") ?? "");
  if (!match || !exchangeURL(env)) return null;
  const name = "mini-session:" + await sha256Hex(match[1]);
  const record = await env.PLANS.get(name);
  if (!record) return null;
  const session = await openJson(await wrapCryptoKey(match[1]), name, record);
  return session?.expiresAt > now && KEY_PATTERN.test(session.owner) ? session.owner : null;
}
