// Azure OpenAI 어댑터(보조·이중화, AIG1122A01 Step 2 → QTA1124A01 12절에서 ai-models.js에서 옮김). 모양은 ai-providers/index.js 머리말.
// 단가표(ai-pricing.js)에 배포 이름이 없으므로 지출은 「확인 불가」로 센다(추측 단가 없음).
export const AZURE_API_VERSION = "2024-10-21";
const AZURE_HOST = /^https:\/\/[a-z0-9-]{2,64}\.(openai\.azure\.com|cognitiveservices\.azure\.com)$/;
const DEPLOYMENT = /^[A-Za-z0-9._-]{1,64}$/;
const count = (v) => (Number.isFinite(v) && v >= 0 ? Math.round(v) : 0);

/** Azure 비밀이 다 있고 모양이 맞으면 설정, 아니면 null. */
export function azureConfig(env) {
  const endpoint = env.AZURE_OPENAI_ENDPOINT?.trim().replace(/\/+$/, "");
  const apiKey = env.AZURE_OPENAI_API_KEY?.trim();
  const deployment = env.AZURE_OPENAI_DEPLOYMENT?.trim();
  if (!endpoint || !AZURE_HOST.test(endpoint) || !apiKey || !deployment || !DEPLOYMENT.test(deployment)) return null;
  return { endpoint, apiKey, deployment };
}

function toAzureMessages(system, messages) {
  const out = [{ role: "system", content: system }];
  for (const m of messages) {
    if (m.role === "user") out.push({ role: "user", content: m.text });
    else if (m.role === "assistant") out.push({ role: "assistant", content: m.text ?? null, ...(m.toolCalls?.length ? { tool_calls: m.toolCalls.map((c) => ({ id: c.id, type: "function", function: { name: c.name, arguments: JSON.stringify(c.input) } })) } : {}) });
    else if (m.role === "tool") for (const r of m.results) out.push({ role: "tool", tool_call_id: r.id, content: JSON.stringify(r.output) });
  }
  return out;
}

async function callAzure(config, { system, messages, tools, maxTokens, temperature }, { fetcher = fetch, timeoutMs = 25_000 } = {}) {
  const url = `${config.endpoint}/openai/deployments/${encodeURIComponent(config.deployment)}/chat/completions?api-version=${AZURE_API_VERSION}`;
  const body = JSON.stringify({
    messages: toAzureMessages(system, messages), max_tokens: maxTokens, temperature,
    tools: tools.map((t) => ({ type: "function", function: { name: t.name, description: t.description, parameters: t.schema } })), tool_choice: "required",
  });
  let response;
  try { response = await fetcher(url, { method: "POST", headers: { "api-key": config.apiKey, "content-type": "application/json" }, body, signal: AbortSignal.timeout?.(timeoutMs) }); }
  catch { return { ok: false, status: 502, error: "upstream_failed" }; }
  if (!response.ok) {
    try { await response.body?.cancel(); } catch { /* 읽지 않는다 */ }
    if (response.status === 429) return { ok: false, status: 429, error: "upstream_throttled" };
    if (response.status === 401 || response.status === 403) return { ok: false, status: 502, error: "upstream_denied" };
    return { ok: false, status: 502, error: "upstream", upstreamStatus: response.status };
  }
  let output;
  try { output = await response.json(); } catch { return { ok: false, status: 502, error: "upstream_bad_json" }; }
  const message = output?.choices?.[0]?.message ?? {};
  const toolCalls = (Array.isArray(message.tool_calls) ? message.tool_calls : []).map((c) => {
    let input = null;
    try { input = JSON.parse(c?.function?.arguments ?? "null"); } catch { input = null; }
    return { id: String(c?.id ?? ""), name: String(c?.function?.name ?? ""), input };
  }).filter((c) => c.input && typeof c.input === "object");
  const usage = output?.usage ?? {};
  return { ok: true, toolCalls, text: typeof message.content === "string" ? message.content.trim() : "", stopReason: String(output?.choices?.[0]?.finish_reason ?? ""), usage: { inputTokens: count(usage.prompt_tokens), outputTokens: count(usage.completion_tokens) } };
}

export const azureAdapter = Object.freeze({
  id: "azure",
  label: "Azure OpenAI",
  configured: azureConfig,
  model: (config) => `azure:${config.deployment}`,
  call: callAzure,
});
