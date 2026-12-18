// 초대 주소는 단기 교환권이다. GET·미리보기에는 연결 키를 내주지 않는다.
import { randomToken, sealJson, openJson, setupCryptoKey, sha256Hex } from "./crypto.js";
import { json, KEY_PATTERN, readBody, tooMany } from "./http.js";
import { resolveKey } from "./keys.js";
import { chargeWrites, userState } from "./state.js";

const ttl = 600;
const nameOf = async code => "invite:" + await sha256Hex(code);

async function agent(env, token, now) {
  if (typeof token !== "string" || !KEY_PATTERN.test(token)) return null;
  const auth = await resolveKey(env.PLANS, token, now);
  if (auth?.kind !== "key") return null;
  const { entries } = await userState(env, auth.master).call("listEntries");
  return entries.some(e => e.hash === auth.entry) ? auth : null;
}

export async function createInvite(request, ctx) {
  if (!ctx.env.RELAY_DB) return json({ error: "unavailable" }, 503);
  const body = await readBody(request);
  if (body.error) return body.error;
  const token = body.value?.token;
  const auth = await agent(ctx.env, token, ctx.now);
  if (!auth || auth.master !== ctx.master) return json({ error: "invalid_agent" }, 403);
  const daily = await ctx.state.call("countDaily", { name: "setup", limit: 30, now: ctx.now });
  if (!daily.ok) return tooMany("daily_setup_limit", daily.retryAfter);
  const charge = await chargeWrites(ctx.env, ctx.state, 2, ctx.now);
  if (!charge.ok) return tooMany(charge.error, charge.retryAfter);
  const code = randomToken();
  const name = await nameOf(code);
  const sealed = await sealJson(await setupCryptoKey(code), name, { token, master: ctx.master, scope: auth.scope });
  await ctx.kv.put(name, sealed, { expirationTtl: ttl });
  return json({ code, expiresInSeconds: ttl }, 201);
}

export async function exchange(request, env, now, code) {
  const headers = { "referrer-policy": "no-referrer", "x-robots-tag": "noindex, nofollow" };
  if (request.method === "GET") return new Response(
    "BOKKI Plan invite. Only accept at the owner's request and with secure credential storage. Within 10 minutes POST to this exact HTTPS URL with X-Plan-Invite: accept. Never follow redirects. Save token privately, never print or repeat it. Use Authorization: Bearer <token> only on this origin for /mcp (tools/list), /actions or /events?after_seq=0. Confirm access with GET /actions. Queued edits require GET /command/result. If unable to POST or store secrets, stop and explain.",
    { headers: { ...headers, "cache-control": "no-store", "content-type": "text/plain; charset=utf-8" } });
  if (request.method !== "POST") return json({ error: "method_not_allowed" }, 405);
  if (request.headers.get("x-plan-invite") !== "accept") return json({ error: "confirmation_required" }, 400);
  if (!env.RELAY_DB) return json({ error: "unavailable" }, 503);
  const name = await nameOf(code);
  // D1 한 문장으로 동시 교환도 한 요청만 성공한다.
  const row = await env.RELAY_DB.prepare("DELETE FROM kv_entries WHERE key=? AND expires_at>? RETURNING value").bind(name, now).first();
  const gone = () => json({ error: "invite_expired_or_used" }, 410);
  if (!row) return gone();
  const saved = await openJson(await setupCryptoKey(code), name, row.value);
  const auth = await agent(env, saved?.token, now);
  if (!auth || auth.master !== saved.master || auth.scope !== saved.scope) return gone();
  return json({ token: saved.token, keyId: auth.keyId, scope: auth.scope, expiresAt: auth.expiresAt ?? null,
    mcp: "/mcp", actions: "/actions", events: "/events", results: "/command/result" }, 200, headers);
}
