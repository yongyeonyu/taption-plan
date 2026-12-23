// Independent grants. No Plan headers, cookies or full requests go upstream.
const talk = new Map([["talk_check", true], ["talk_tickets", true], ["talk_reply", false], ["talk_ticket_comment", false]]);
const sources = [
  { key: "TALK", prefix: "talk_", valid: /^btm_[a-f0-9-]{36}\.[a-f0-9]{64}$/ },
  { key: "BYOA", prefix: "byoa_", valid: /^[A-Za-z0-9_.~-]{32,8192}$/ },
];
function bind(request, env, source) {
  const token = request.headers.get("X-Bokki-" + source.key);
  const url = env?.["BOKKI_" + source.key + "_MCP_URL"];
  if (!token || !source.valid.test(token) || !url) return;
  if (source.key === "BYOA" && token.startsWith("btm_")) return;
  if (request.headers.get("authorization") === "Bearer " + token) return;
  const other = source.key === "TALK" ? env.BOKKI_BYOA_MCP_URL : env.BOKKI_TALK_MCP_URL;
  if (other && URL.canParse(other) && new URL(other).origin === new URL(url).origin) return;
  const target = new URL(url);
  if (target.protocol !== "https:" || target.username || target.password || target.search || target.hash ||
      !/^\/(?:r\/[a-f0-9-]{36}\/)?mcp$/.test(target.pathname) || target.origin === new URL(request.url).origin) return;
  return async (method, params) => {
    const id = crypto.randomUUID();
    const send = source.key === "TALK" && env.BOKKI_TALK_SERVICE
      ? (endpoint, init) => env.BOKKI_TALK_SERVICE.fetch(endpoint.href, init) : fetch;
    const response = await send(target, {
      method: "POST", redirect: "manual", signal: AbortSignal.timeout(8000),
      headers: { Authorization: "Bearer " + token, "Content-Type": "application/json", Accept: "application/json, text/event-stream", "MCP-Protocol-Version": "2025-11-25" },
      body: JSON.stringify({ jsonrpc: "2.0", id, method, params }),
    });
    if (!response.ok || !response.headers.get("content-type")?.includes("application/json")) throw Error();
    const raw = await response.text();
    if (raw.length > 1048576 || raw.includes(token)) throw Error();
    const msg = JSON.parse(raw);
    if (msg.id !== id || msg.jsonrpc !== "2.0" || msg.error || !msg.result) throw Error();
    return msg.result;
  };
}
function project(source, t, write) {
  if (!/^[a-z][a-z0-9_]{0,55}$/.test(t?.name) || t.inputSchema?.type !== "object") return;
  const isTalk = source.key === "TALK";
  if (isTalk && !talk.has(t.name)) return;
  const readOnlyHint = isTalk ? talk.get(t.name) : t.annotations?.readOnlyHint === true;
  if (!write && !readOnlyHint) return;
  return { name: isTalk ? t.name : source.prefix + t.name, description: String(t.description ?? "").slice(0,1024),
    inputSchema: t.inputSchema, annotations: { readOnlyHint, destructiveHint: !readOnlyHint } };
}
async function catalog(request, env, source, write) {
  const rpc = bind(request, env, source);
  if (!rpc) return [];
  const entries = [];
  let cursor, pages = 0;
  do {
    if (++pages > 8) throw Error();
    const page = await rpc("tools/list", cursor ? { cursor } : {});
    for (const t of page.tools) {
      const tool = project(source, t, write);
      if (tool) entries.push({ tool, rpc, original: t.name });
    }
    cursor = page.nextCursor;
    if (cursor && !page.tools.length) throw Error();
  } while (cursor && entries.length < 256);
  return entries;
}
export async function appTools(request, env, write) {
  const lists = await Promise.all(sources.map(s => catalog(request, env, s, write).catch(() => [])));
  return lists.flat().map(entry => entry.tool);
}
export async function appCall(request, env, write, params) {
  const source = sources.find(s => typeof params?.name === "string" && params.name.startsWith(s.prefix));
  if (!source) return;
  try {
    const found = (await catalog(request, env, source, write)).filter(e => e.tool.name === params.name);
    if (found.length !== 1) throw Error();
    const [{ rpc, original }] = found;
    const args = params.arguments ?? {};
    if (typeof args !== "object" || Array.isArray(args)) throw Error();
    const result = await rpc("tools/call", { name: original, arguments: args });
    if (!Array.isArray(result.content)) throw Error();
    return { content: result.content, isError: !!result.isError };
  } catch {
    return { isError: true, content: [{ type: "text", text: "App unavailable or permission denied. Check the separate app grant before retrying." }] };
  }
}
