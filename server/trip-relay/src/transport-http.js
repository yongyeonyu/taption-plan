import { json } from "./http.js";

export const USER_AGENT = "Mozilla/5.0 (compatible; TaptionTripRelay/1.0)";

export const upstreamFailed = () => json({ error: "upstream_failed" }, 502);

export const text = (value) => (typeof value === "string" ? value.trim() : typeof value === "number" ? String(value) : "");

export async function cached(cache, key) {
  if (!cache) return null;
  try { return (await cache.match(key)) ?? null; } catch { return null; }
}

export async function keep(cache, key, body, ttl) {
  if (!cache) return;
  const copy = new Response(JSON.stringify(body), { headers: { "content-type": "application/json; charset=utf-8", "cache-control": `max-age=${ttl}` } });
  try { await cache.put(key, copy); } catch { /* 캐시가 없어도 응답은 준다 */ }
}

export const methodOnlyGet = (request) => (request.method === "GET" ? null : json({ error: "method_not_allowed" }, 405));
